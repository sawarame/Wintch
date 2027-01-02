import AppKit
import CoreGraphics
import Foundation
import os
import OSLog
@preconcurrency import ScreenCaptureKit

/// ScreenCaptureKit を用いてウィンドウサムネイルを非同期取得し、上限付き LRU メモリキャッシュを管理するサービス実装
@MainActor
public final class WindowCaptureService: WindowCaptureServicing {
    /// 診断ログ出力用ロガー（ウィンドウ ID・件数・エラーコードのみ出力し、画像内容やタイトルは出力しない）
    private static let logger = Logger(subsystem: "dev.wintch.Wintch", category: "WindowCaptureService")

    /// スレッド境界を跨いで SCWindow 参照を受け渡すための Sendable ラッパー
    private struct SendableSCWindow: @unchecked Sendable {
        let value: SCWindow
    }

    /// 単一ウィンドウの非同期キャプチャ結果を表す Sendable 列挙型
    enum SingleCaptureResult: Sendable {
        /// サムネイル画像の取得成功（正常撮影時のウィンドウ矩形サイズを併せて保持）
        case captured(UInt32, CGImage, frameSize: CGSize = .zero)
        /// 画面収録権限の拒否・不足による失敗
        case permissionDenied(windowID: UInt32, errorCode: Int)
        /// 権限以外の一時的失敗またはタイムアウト
        case failed(windowID: UInt32, isOnScreen: Bool, reason: String)

        /// この結果が対応する CoreGraphics ウィンドウ ID
        var windowID: UInt32 {
            switch self {
            case let .captured(windowID, _, _),
                 let .permissionDenied(windowID, _),
                 let .failed(windowID, _, _):
                return windowID
            }
        }
    }

    /// SCShareableContent から抽出したキャプチャ対象ウィンドウ群とステージマネージャ判定用スナップショット
    private struct ShareableCaptureSnapshot: Sendable {
        /// リクエスト対象ウィンドウ ID をキーとした SendableSCWindow 辞書
        let windowsByID: [UInt32: SendableSCWindow]
        /// `com.apple.WindowManager` のサムネイル枠矩形一覧
        let windowManagerThumbnailFrames: [CGRect]
        /// 接続中ディスプレイの矩形一覧
        let displayFrames: [CGRect]
    }

    /// 取得済み CGImage の独立ビットマップ化および可視ピクセル検証結果を表す Sendable 列挙型
    enum CapturedImageValidationResult: Sendable {
        /// OS 管理バッファから切り離された有効なサムネイル画像
        case valid(CGImage)
        /// サイズ不正・描画失敗・全面透明等による無効フレーム
        case invalid(reason: String)
    }

    /// SCShareableContent 取得後のキャプチャ対象選定結果を表す値型
    struct ShareableCaptureTargetSelection: Equatable, Sendable {
        /// 実行対象として優先順（表示中→未キャッシュ画面外）に並べた CGWindow ID 配列
        let orderedWindowIDs: [UInt32]
        /// 実行対象のうち画面表示中（isOnScreen == true）の件数
        let onScreenCount: Int
        /// 実行対象のうち画面外未キャッシュ（isOnScreen == false）の件数
        let offScreenCount: Int
        /// SCShareableContent に存在しなかったリクエスト ID の件数
        let missingCount: Int
        /// オフスクリーン化済みかつ既キャッシュのため再取得をスキップした件数
        let skippedCachedOffScreenCount: Int
        /// `onScreenOnly` 指定により未キャッシュのオフスクリーンウィンドウをスキップした件数
        let skippedUncachedOffScreenCount: Int
        /// macOS ステージマネージャ左側サムネイル列への退避・縮小を撮影前に検知しスキップした件数
        let skippedStageManagerShelfCount: Int
        /// キャプチャ除外ルールに一致したため撮影前にスキップした件数
        let skippedExcludedCount: Int
    }

    /// 実質的な可視ピクセルが存在するとみなす最小アルファ値（0〜7 は全面透明・微細ノイズとみなして除外）
    nonisolated static let minimumVisibleAlphaThreshold: UInt8 = 8

    /// ステージマネージャ 3D 傾き（台形）検知時に周囲の半透明ドロップシャドウを除外して
    /// ウィンドウ本体の実質不透明輪郭のみを計測するためのアルファ閾値
    nonisolated static let stageManagerOpaqueAlphaThreshold: UInt8 = 200

    /// 全面透明（空）フレーム検知時に用いる失敗理由識別子
    nonisolated static let transparentImageFailureReason = "transparentImage"

    /// クロスフェード途中などウィンドウ全体が半透明なフレーム検知時に用いる失敗理由識別子
    nonisolated static let translucentFadeFailureReason = "translucentFade"

    /// 画面外クリップ・部分見切れフレーム検知時に用いる失敗理由識別子
    nonisolated static let partiallyClippedFailureReason = "partiallyClipped"

    /// macOS ステージマネージャ左側サムネイル（3D 傾き・縮小）検知時に用いる失敗理由識別子
    nonisolated static let stageManagerThumbnailFailureReason = "stageManagerThumbnail"

    /// タイムアウト付き非同期レースの状態管理構造体
    private struct TimeoutRaceState: Sendable {
        var didResume = false
        var isCancelled = false
        var operationTask: Task<Void, Never>?
        var timeoutTask: Task<Void, Never>?
    }

    /// メモリ内サムネイルキャッシュのデフォルト最大保持件数（FR-003）
    public static let defaultMaxCacheCount = 100

    /// 非同期キャプチャの最大同時実行数
    private static let maxConcurrentCaptures = 4

    /// 1 ウィンドウあたりのキャプチャタイムアウト時間（秒）
    private static let captureTimeoutSeconds: TimeInterval = 1.5

    /// 画面収録権限状態を共有するためのサービス（省略時は内部状態と CGPreflight のみ使用）
    private let screenRecordingPermissionService: (any ScreenRecordingPermissionServicing)?

    /// メモリ内サムネイルキャッシュの最大保持件数
    private let maxCacheCount: Int

    /// macOS のステージマネージャ機能が現在有効かどうかを返すプロバイダ（テスト差し替え可能）
    private let isSystemStageManagerEnabledProvider: @MainActor () -> Bool

    /// 実行中プロセス内で ScreenCaptureKit による権限拒否エラーを検知したかどうか
    private var isAccessDeniedInSession = false

    /// ウィンドウ ID ごとのサムネイル画像キャッシュ（メモリ限定・ディスク非保存）
    private var thumbnailCache: [UInt32: NSImage] = [:]

    /// ウィンドウ ID ごとの直近正常撮影時の `SCWindow.frame.size` 記録（ステージマネージャ左列への極端縮小検知用）
    private var lastKnownNormalFrameSizeByWindowID: [UInt32: CGSize] = [:]

    /// LRU 順序管理配列（末尾ほど最近利用されたエントリ）
    private(set) var cacheOrder: [UInt32] = []

    /// キャッシュ全消去の世代カウンタ（非同期取得中のクリア後に古い結果が再混入するのを防ぐ）
    private var cacheEpoch: Int = 0

    /// 進行中の非同期キャプチャセッション中に明示無効化されたウィンドウ ID 集合
    private var invalidatedWindowIDsDuringCapture: Set<UInt32> = []

    /// 撮影前の二段構え判定に使用する現在のキャプチャ除外ルール一覧
    private var exclusionRules: [CaptureExclusionRule]

    /// 撮影前の二段構え判定に使用するコンパイル済みキャプチャ除外マッチャー
    private var exclusionMatcher: CaptureExclusionMatcher

    /// サービスを初期化する
    /// - Parameters:
    ///   - screenRecordingPermissionService: 画面収録権限状態を共有するサービス
    ///   - maxCacheCount: メモリ内サムネイルキャッシュの最大保持件数（1 未満は 1 に正規化）
    ///   - exclusionRules: 初期適用するキャプチャ除外ルール一覧（既定値は空配列）
    ///   - isSystemStageManagerEnabledProvider: macOS のステージマネージャ有効状態を返すプロバイダ（省略時は公開 API `UserDefaults` を参照）
    public init(
        screenRecordingPermissionService: (any ScreenRecordingPermissionServicing)? = nil,
        maxCacheCount: Int = defaultMaxCacheCount,
        exclusionRules: [CaptureExclusionRule] = [],
        isSystemStageManagerEnabledProvider: (@MainActor () -> Bool)? = nil
    ) {
        self.screenRecordingPermissionService = screenRecordingPermissionService
        self.maxCacheCount = max(maxCacheCount, 1)
        self.exclusionRules = exclusionRules
        self.exclusionMatcher = CaptureExclusionMatcher(rules: exclusionRules)
        self.isSystemStageManagerEnabledProvider = isSystemStageManagerEnabledProvider ?? {
            Self.readSystemStageManagerEnabled()
        }
    }

    /// 公開 API（`UserDefaults`）経由で macOS のステージマネージャが現在有効かどうかを読み取る
    /// - Returns: OS のステージマネージャが ON の場合は true
    nonisolated static func readSystemStageManagerEnabled() -> Bool {
        UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") ?? false
    }

    /// 現在のセッションで macOS のステージマネージャが有効かどうかを返す
    /// - Returns: OS のステージマネージャが ON の場合は true
    func isSystemStageManagerEnabled() -> Bool {
        isSystemStageManagerEnabledProvider()
    }

    /// メモリ上のキャッシュから指定ウィンドウのサムネイルを同期取得する
    /// - Parameter cgWindowID: 対象の CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュ済みのサムネイル画像（未保持の場合は nil）
    public func cachedThumbnail(for cgWindowID: UInt32) -> NSImage? {
        guard let image = thumbnailCache[cgWindowID] else { return nil }
        touchCacheOrder(for: cgWindowID)
        return image
    }

    /// 指定ウィンドウのサムネイルがメモリキャッシュに存在するかを確認する（LRU 順序は変更しない）
    /// - Parameter cgWindowID: 確認対象の CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュに保持されていれば true
    public func hasCachedThumbnail(for cgWindowID: UInt32) -> Bool {
        thumbnailCache[cgWindowID] != nil
    }

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、完了したものから順次通知する
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onCaptured: 1 件取得完了するたびに呼ばれるメインアクター上の通知クロージャ
    public func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onCaptured: onCaptured,
            onAttemptFinished: nil
        )
    }

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、成功時および各ウィンドウの試行完了時に順次通知する
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    public func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onScreenOnly: false,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished
        )
    }

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、現在画面表示中ウィンドウ限定モードを指定可能とする
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: `SCShareableContent` 取得時点で `isOnScreen == true` のウィンドウのみに限定する場合は true
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    public func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onScreenOnly: onScreenOnly,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished,
            onPartialClipDetected: nil
        )
    }

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、現在画面表示中ウィンドウ限定モードおよび異常フレーム検知通知を指定可能とする
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: `SCShareableContent` 取得時点で `isOnScreen == true` のウィンドウのみに限定する場合は true
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    ///   - onPartialClipDetected: 画面表示中ウィンドウで部分見切れ・フェード途中半透明・全面透明・ステージマネージャ傾き等の異常フレームを検知し破棄した際に呼ばれるメインアクター上の通知クロージャ
    public func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?,
        onPartialClipDetected: (@MainActor (UInt32) -> Void)?
    ) async {
        // 防御的チェック: 権限未許可・セッション内失効時は OS ダイアログを誘発する ScreenCaptureKit API を呼ばない
        guard !cgWindowIDs.isEmpty, hasScreenRecordingPermission() else {
            return
        }

        let targetIDSet = Set(cgWindowIDs)
        let snapshot: ShareableCaptureSnapshot
        do {
            snapshot = try await Self.fetchShareableCaptureSnapshot(for: targetIDSet)
        } catch {
            let nsError = error as NSError
            let isDenied = Self.isPermissionDeniedError(error)
            Self.logger.info(
                "SCShareableContent 取得失敗: domain=\(nsError.domain, privacy: .public) code=\(nsError.code) permissionDenied=\(isDenied)"
            )
            // 再ビルドや権限変更で TCC が拒否を返した場合はセッション内失効として記録し、次回以降の OS ダイアログ再発を防ぐ
            if isDenied {
                handlePermissionDenied()
            }
            return
        }

        guard !Task.isCancelled else { return }

        let shareableWindowsByID = snapshot.windowsByID
        // 二段構えの除外判定: SCShareableContent から得たアプリ名・生ウィンドウタイトルに除外ルールを適用し、
        // フォーカス遷移キャプチャ等の cgWindowID 指定経路でも撮影前に漏れなく抑止する
        let currentExclusionMatcher = exclusionMatcher
        let excludedWindowIDs: Set<UInt32>
        if currentExclusionMatcher.hasActiveRules {
            let metadataByID: [UInt32: (applicationName: String, windowTitle: String)] = shareableWindowsByID.mapValues { wrapped in
                (
                    applicationName: wrapped.value.owningApplication?.applicationName ?? "",
                    windowTitle: wrapped.value.title ?? ""
                )
            }
            excludedWindowIDs = Self.excludedWindowIDs(
                from: metadataByID,
                matcher: currentExclusionMatcher
            )
            if !excludedWindowIDs.isEmpty {
                Self.logger.debug(
                    "除外ルールに一致したウィンドウを撮影前に除外: excludedCount=\(excludedWindowIDs.count)"
                )
            }
        } else {
            excludedWindowIDs = []
        }

        // macOS のステージマネージャ ON 時は起動中の切り替えにも即時追従しつつ、
        // 左側サムネイル列へ退避したウィンドウを WindowManager 枠照合・画面外判定・極端縮小判定で撮影前に除外し、
        // 撮影後も影除外ベースの 3D 傾きサムネイル検知を有効化する
        let isStageManagerEnabled = isSystemStageManagerEnabled()
        let effectiveOnScreenOnly = onScreenOnly || isStageManagerEnabled
        var stageManagerShelfWindowIDs: Set<UInt32> = []
        if isStageManagerEnabled {
            for (windowID, wrapped) in shareableWindowsByID {
                if WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                    windowFrame: wrapped.value.frame,
                    windowManagerThumbnailFrames: snapshot.windowManagerThumbnailFrames,
                    displayFrames: snapshot.displayFrames,
                    lastKnownNormalFrameSize: lastKnownNormalFrameSizeByWindowID[windowID]
                ) {
                    stageManagerShelfWindowIDs.insert(windowID)
                }
            }
            if !stageManagerShelfWindowIDs.isEmpty {
                Self.logger.info(
                    "ステージマネージャ左側サムネイル枠を撮影前検知しスキップ（既存キャッシュ保護）: skippedCount=\(stageManagerShelfWindowIDs.count) wmFrameCount=\(snapshot.windowManagerThumbnailFrames.count)"
                )
            }
        }

        // 画面表示中（isOnScreen）のウィンドウを優先し、SCShareableContent 取得時点でオフスクリーン化済みの
        // 既キャッシュウィンドウ（および effectiveOnScreenOnly 指定時は未キャッシュオフスクリーン・ステージマネージャ左列枠・除外対象も）はスキップする
        let isOnScreenByID = shareableWindowsByID.mapValues(\.value.isOnScreen)
        let selection = Self.selectShareableCaptureTargets(
            requestedWindowIDs: cgWindowIDs,
            isOnScreenByID: isOnScreenByID,
            isCached: { hasCachedThumbnail(for: $0) },
            onScreenOnly: effectiveOnScreenOnly,
            stageManagerShelfWindowIDs: stageManagerShelfWindowIDs,
            excludedWindowIDs: excludedWindowIDs
        )
        let selectedIDSet = Set(selection.orderedWindowIDs)
        if let onAttemptFinished {
            var notifiedSkipped: Set<UInt32> = []
            for windowID in cgWindowIDs
            where !selectedIDSet.contains(windowID) && notifiedSkipped.insert(windowID).inserted {
                onAttemptFinished(windowID)
            }
        }
        let orderedTargets = selection.orderedWindowIDs.compactMap { shareableWindowsByID[$0] }
        Self.logger.debug(
            "キャプチャ開始: requested=\(cgWindowIDs.count) matched=\(orderedTargets.count) onScreen=\(selection.onScreenCount) offScreen=\(selection.offScreenCount) onScreenOnly=\(effectiveOnScreenOnly) stageManager=\(isStageManagerEnabled) skippedExcluded=\(selection.skippedExcludedCount) skippedShelf=\(selection.skippedStageManagerShelfCount) skippedCachedOffScreen=\(selection.skippedCachedOffScreenCount) skippedUncachedOffScreen=\(selection.skippedUncachedOffScreenCount) missing=\(selection.missingCount)"
        )
        guard !orderedTargets.isEmpty else { return }

        let capturedEpoch = cacheEpoch
        invalidatedWindowIDsDuringCapture.removeAll()
        var succeededCount = 0
        var failedOnScreenCount = 0
        var failedOffScreenCount = 0

        await withTaskGroup(of: SingleCaptureResult.self) { group in
            var nextIndex = 0
            let initialBatch = min(Self.maxConcurrentCaptures, orderedTargets.count)

            for _ in 0..<initialBatch {
                let target = orderedTargets[nextIndex]
                nextIndex += 1
                group.addTask {
                    await Self.captureSingleWindow(
                        target,
                        maxPixelSize: maxPixelSize,
                        detectStageManagerPerspective: isStageManagerEnabled
                    )
                }
            }

            while let result = await group.next() {
                if Task.isCancelled || cacheEpoch != capturedEpoch {
                    group.cancelAll()
                    break
                }

                if case let .permissionDenied(windowID, errorCode) = result {
                    Self.logger.info(
                        "キャプチャ中に画面収録権限拒否を検知: windowID=\(windowID) code=\(errorCode)"
                    )
                    // 実行中の権限取り消しを検知した時点で残りのキャプチャを中断する
                    handlePermissionDenied()
                    group.cancelAll()
                    onAttemptFinished?(windowID)
                    return
                }

                if nextIndex < orderedTargets.count {
                    let target = orderedTargets[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await Self.captureSingleWindow(
                            target,
                            maxPixelSize: maxPixelSize,
                            detectStageManagerPerspective: isStageManagerEnabled
                        )
                    }
                }

                applySingleCaptureResult(
                    result,
                    succeededCount: &succeededCount,
                    failedOnScreenCount: &failedOnScreenCount,
                    failedOffScreenCount: &failedOffScreenCount,
                    onCaptured: onCaptured,
                    onPartialClipDetected: onPartialClipDetected
                )
                onAttemptFinished?(result.windowID)
            }
        }

        Self.logger.debug(
            "キャプチャ完了: succeeded=\(succeededCount) failedOnScreen=\(failedOnScreenCount) failedOffScreen=\(failedOffScreenCount) cacheCount=\(self.thumbnailCache.count)"
        )
    }

    /// 指定ウィンドウのキャッシュを削除する
    /// - Parameter cgWindowID: 削除対象の CoreGraphics ウィンドウ ID
    public func invalidateThumbnail(for cgWindowID: UInt32) {
        invalidatedWindowIDsDuringCapture.insert(cgWindowID)
        let hadEntry = thumbnailCache.removeValue(forKey: cgWindowID) != nil
        lastKnownNormalFrameSizeByWindowID.removeValue(forKey: cgWindowID)
        cacheOrder.removeAll { $0 == cgWindowID }
        if hadEntry {
            Self.logger.debug("単一キャッシュ無効化: windowID=\(cgWindowID) remaining=\(self.thumbnailCache.count)")
        }
    }

    /// 現在開いている有効ウィンドウ ID 集合に含まれない閉じ済みウィンドウのキャッシュを破棄する
    /// - Parameter activeCGWindowIDs: 現在生存しているウィンドウの CoreGraphics ウィンドウ ID 集合
    public func pruneCache(keeping activeCGWindowIDs: Set<UInt32>) {
        let staleIDs = thumbnailCache.keys.filter { !activeCGWindowIDs.contains($0) }
        let staleFrameIDs = lastKnownNormalFrameSizeByWindowID.keys.filter { !activeCGWindowIDs.contains($0) }
        for windowID in staleFrameIDs {
            lastKnownNormalFrameSizeByWindowID.removeValue(forKey: windowID)
        }
        guard !staleIDs.isEmpty else { return }
        for windowID in staleIDs {
            thumbnailCache.removeValue(forKey: windowID)
            invalidatedWindowIDsDuringCapture.insert(windowID)
        }
        cacheOrder.removeAll { !activeCGWindowIDs.contains($0) }
        Self.logger.info(
            "キャッシュ整理で破棄: pruned=\(staleIDs.count) keepingSetCount=\(activeCGWindowIDs.count) remaining=\(self.thumbnailCache.count)"
        )
    }

    /// 保持している全サムネイルキャッシュをメモリから破棄する
    public func clearCache() {
        let previousCount = thumbnailCache.count
        cacheEpoch += 1
        invalidatedWindowIDsDuringCapture.removeAll()
        thumbnailCache.removeAll()
        lastKnownNormalFrameSizeByWindowID.removeAll()
        cacheOrder.removeAll()
        if previousCount > 0 {
            Self.logger.info("キャッシュ全破棄: cleared=\(previousCount)")
        }
    }

    /// キャプチャ除外ルール一覧を更新し、過去に取得済みの対象ウィンドウ画像が残留しないようメモリキャッシュを破棄する
    /// - Parameter rules: 適用するキャプチャ除外ルール一覧
    public func updateExclusionRules(_ rules: [CaptureExclusionRule]) {
        guard exclusionRules != rules else { return }
        exclusionRules = rules
        exclusionMatcher = CaptureExclusionMatcher(rules: rules)
        clearCache()
        let enabledCount = rules.filter(\.isEnabled).count
        Self.logger.info(
            "キャプチャ除外ルール更新: totalRules=\(rules.count) enabledRules=\(enabledCount)"
        )
    }

    /// ウィンドウのメタデータ辞書（アプリ名・生ウィンドウタイトル）に対して除外マッチャーを適用し、除外すべき CGWindow ID 集合を返す
    /// - Parameters:
    ///   - windowMetadataByID: CGWindow ID をキーとするアプリ名・生ウィンドウタイトル辞書
    ///   - matcher: 評価に使用するコンパイル済みキャプチャ除外マッチャー
    /// - Returns: 除外ルールに一致した CGWindow ID 集合
    nonisolated static func excludedWindowIDs(
        from windowMetadataByID: [UInt32: (applicationName: String, windowTitle: String)],
        matcher: CaptureExclusionMatcher
    ) -> Set<UInt32> {
        guard matcher.hasActiveRules else { return [] }
        var excluded: Set<UInt32> = []
        for (windowID, metadata) in windowMetadataByID {
            if matcher.isExcluded(
                applicationName: metadata.applicationName,
                windowTitle: metadata.windowTitle
            ) {
                excluded.insert(windowID)
            }
        }
        return excluded
    }

    /// 指定されたウィンドウ ID 集合に該当する SCWindow と、ステージマネージャ左側サムネイル判定用の
    /// `WindowManager` 枠矩形およびディスプレイ矩形一覧を非同期で取得して返す
    /// - Parameter targetIDSet: 取得対象の CoreGraphics ウィンドウ ID 集合
    /// - Returns: 対象ウィンドウ辞書・WindowManager 枠矩形一覧・ディスプレイ矩形一覧を含むスナップショット
    private nonisolated static func fetchShareableCaptureSnapshot(
        for targetIDSet: Set<UInt32>
    ) async throws -> ShareableCaptureSnapshot {
        // Xcode 16.4 (macOS 15.5 SDK) では SCShareableContent が非 Sendable のため、
        // async 境界を跨がずにコールバック内で Sendable な値型へ変換する
        try await withCheckedThrowingContinuation { continuation in
            SCShareableContent.getExcludingDesktopWindows(
                true,
                onScreenWindowsOnly: false
            ) { content, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var mapping: [UInt32: SendableSCWindow] = [:]
                var wmThumbnailFrames: [CGRect] = []
                var displayFrames: [CGRect] = []
                if let content {
                    displayFrames = content.displays.map(\.frame)
                    for window in content.windows {
                        if targetIDSet.contains(window.windowID) {
                            mapping[window.windowID] = SendableSCWindow(value: window)
                        }
                        if window.windowLayer == 0,
                           let owner = window.owningApplication,
                           (owner.bundleIdentifier == "com.apple.WindowManager" || owner.applicationName == "WindowManager"),
                           WindowCaptureValidationPolicy.isStageManagerWindowManagerThumbnailFrame(window.frame) {
                            wmThumbnailFrames.append(window.frame)
                        }
                    }
                }
                continuation.resume(
                    returning: ShareableCaptureSnapshot(
                        windowsByID: mapping,
                        windowManagerThumbnailFrames: wmThumbnailFrames,
                        displayFrames: displayFrames
                    )
                )
            }
        }
    }

    /// 単一ウィンドウのサムネイル画像を ScreenCaptureKit でタイムアウト保護付き非同期キャプチャする
    /// - Parameters:
    ///   - target: 対象ウィンドウのラッパー
    ///   - maxPixelSize: 出力上限ピクセルサイズ
    ///   - detectStageManagerPerspective: macOS ステージマネージャの 3D 傾きサムネイル検知を有効にする場合は true
    /// - Returns: 取得結果（成功時は `.captured`、権限拒否時は `.permissionDenied`、失敗・タイムアウト時は `.failed`）
    private nonisolated static func captureSingleWindow(
        _ target: SendableSCWindow,
        maxPixelSize: CGSize,
        detectStageManagerPerspective: Bool = false
    ) async -> SingleCaptureResult {
        let windowID = target.value.windowID
        let isOnScreen = target.value.isOnScreen
        guard !Task.isCancelled else {
            return .failed(windowID: windowID, isOnScreen: isOnScreen, reason: "cancelled")
        }

        let captureResult = await runWithTimeout(seconds: captureTimeoutSeconds) {
            let filter = SCContentFilter(desktopIndependentWindow: target.value)
            let frameSize = target.value.frame.size
            let contentRectSize = filter.contentRect.size
            // スペース切替アニメーション中等で contentRect 自体が本来のウィンドウサイズより著しく欠損している場合は撮影前に拒否する
            if WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: contentRectSize,
                windowFrameSize: frameSize
            ) {
                return SingleCaptureResult.failed(
                    windowID: windowID,
                    isOnScreen: isOnScreen,
                    reason: Self.partiallyClippedFailureReason
                )
            }
            let config = SCStreamConfiguration()
            // 単一ウィンドウキャプチャから OS ドロップシャドウ領域と画面端クリップを除外し、
            // ウィンドウ本体の正確な矩形とアスペクト比で取得する
            config.ignoreShadowsSingleWindow = true
            config.ignoreGlobalClipSingleWindow = true
            let sourceSize = (contentRectSize.width > 1 && contentRectSize.height > 1)
                ? contentRectSize
                : frameSize
            let targetSize = scaledPixelSize(for: sourceSize, maxPixelSize: maxPixelSize)
            let expectedWindowSize: CGSize? = (frameSize.width > 1 && frameSize.height > 1)
                ? frameSize
                : nil
            let expectedPixelSize = CGSize(width: targetSize.width, height: targetSize.height)
            config.width = targetSize.width
            config.height = targetSize.height
            config.scalesToFit = true
            config.showsCursor = false
            do {
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                switch Self.materializeAndValidateCapturedImage(
                    image,
                    expectedWindowSize: expectedWindowSize,
                    expectedPixelSize: expectedPixelSize,
                    detectStageManagerPerspective: detectStageManagerPerspective
                ) {
                case let .valid(detachedImage):
                    return SingleCaptureResult.captured(windowID, detachedImage, frameSize: frameSize)
                case let .invalid(reason):
                    return SingleCaptureResult.failed(
                        windowID: windowID,
                        isOnScreen: isOnScreen,
                        reason: reason
                    )
                }
            } catch {
                let nsError = error as NSError
                if Self.isPermissionDeniedError(error) {
                    return .permissionDenied(windowID: windowID, errorCode: nsError.code)
                }
                return .failed(
                    windowID: windowID,
                    isOnScreen: isOnScreen,
                    reason: "\(nsError.domain):\(nsError.code)"
                )
            }
        }
        guard !Task.isCancelled else {
            return .failed(windowID: windowID, isOnScreen: isOnScreen, reason: "cancelled")
        }
        guard let captureResult else {
            return .failed(windowID: windowID, isOnScreen: isOnScreen, reason: "timeout")
        }
        return captureResult
    }

    /// 現在のセッションで ScreenCaptureKit を安全に呼び出せる権限状態かどうかを確認する
    /// - Returns: 許可されており未失効であれば true
    func hasScreenRecordingPermission() -> Bool {
        guard !isAccessDeniedInSession else { return false }
        if let screenRecordingPermissionService {
            return screenRecordingPermissionService.currentStatus() == .granted
        }
        return CGPreflightScreenCaptureAccess()
    }

    /// 実行中プロセス内で検知した画面収録権限の拒否状態をリセットし、キャプチャ処理を再開可能にする
    public func resetPermissionDeniedState() {
        guard isAccessDeniedInSession else { return }
        isAccessDeniedInSession = false
        Self.logger.info("画面収録権限の復帰に伴いセッション内の拒否状態をリセットしました")
    }

    /// ScreenCaptureKit 呼び出しによる権限拒否を検知した際、セッション内失効の記録とキャッシュ破棄を行う
    func handlePermissionDenied() {
        isAccessDeniedInSession = true
        clearCache()
        screenRecordingPermissionService?.markAccessRevoked()
    }

    /// 渡されたエラーが ScreenCaptureKit の画面収録権限拒否・不足に起因するものか判定する
    /// - Parameter error: ScreenCaptureKit から返されたエラー
    /// - Returns: 権限拒否（`userDeclined`）またはエンタイトルメント不足（`missingEntitlements`）であれば true
    nonisolated static func isPermissionDeniedError(_ error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == SCStreamError.errorDomain else { return false }
        return nsError.code == SCStreamError.userDeclined.rawValue
            || nsError.code == SCStreamError.missingEntitlements.rawValue
    }

    /// キャプチャ結果画像のピクセルサイズが有効（幅・高さともに 1px 以上）かを判定する
    /// - Parameter size: 検証対象の画像ピクセルサイズ
    /// - Returns: 有効なサイズであれば true
    nonisolated static func isValidCapturedImageSize(_ size: CGSize) -> Bool {
        size.width > 0 && size.height > 0
    }

    /// 取得済み CGImage を OS 管理バッファ（IOSurface 等）から切り離した独立 RGBA ビットマップへ複製し、
    /// 実質的な可視ピクセルが存在する有効画像かどうか・フェード途中半透明・部分見切れ・ステージマネージャ 3D 傾きを起こしていないかを検証する
    /// - Parameters:
    ///   - sourceImage: ScreenCaptureKit 等から返却された元の CGImage
    ///   - expectedWindowSize: 本来のウィンドウサイズ（`SCWindow.frame.size` 等。省略時は部分見切れ検証を行わない）
    ///   - expectedPixelSize: 期待出力ピクセルサイズ（任意）
    ///   - detectStageManagerPerspective: macOS ステージマネージャの 3D 傾き（台形）サムネイル検知を有効にする場合は true（既定値は false）
    /// - Returns: 有効な独立 CGImage（`.valid`）またはサイズ不正・複製失敗・全面透明・フェード途中半透明・部分見切れ・ステージマネージャ傾きによる失敗理由（`.invalid`）
    nonisolated static func materializeAndValidateCapturedImage(
        _ sourceImage: CGImage,
        expectedWindowSize: CGSize? = nil,
        expectedPixelSize: CGSize? = nil,
        detectStageManagerPerspective: Bool = false
    ) -> CapturedImageValidationResult {
        let width = sourceImage.width
        let height = sourceImage.height
        guard isValidCapturedImageSize(CGSize(width: width, height: height)) else {
            return .invalid(reason: "emptyImageSize")
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        // ビッグエンディアン 32-bit RGBA（メモリ上のバイト順が常に R, G, B, A）で独立ビットマップを確保する
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return .invalid(reason: "bitmapCreationFailed")
        }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(rect)
        context.interpolationQuality = .none
        context.draw(sourceImage, in: rect)

        guard let rawData = context.data else {
            return .invalid(reason: "bitmapCreationFailed")
        }

        let bytesPerRow = context.bytesPerRow
        let buffer = rawData.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        var opaqueMinX = width
        var opaqueMaxX = -1
        var opaqueMinY = height
        var opaqueMaxY = -1
        var maxAlpha: UInt8 = 0

        // 全ピクセルのアルファバイト（オフセット +3）を走査し、可視ピクセルの有無・最大アルファ値・外周の透明帯を除いた最小矩形を算出する
        // ステージマネージャ傾き検知時は、周囲の半透明ドロップシャドウを除外した実質不透明本体（alpha >= 200）の矩形も同時に算出する
        for y in 0..<height {
            let rowStart = y * bytesPerRow
            var rowMinX = width
            var rowMaxX = -1
            var rowOpaqueMinX = width
            var rowOpaqueMaxX = -1
            var offset = rowStart + 3
            for x in 0..<width {
                let alpha = buffer[offset]
                if alpha > maxAlpha {
                    maxAlpha = alpha
                }
                if alpha >= minimumVisibleAlphaThreshold {
                    if rowMinX == width {
                        rowMinX = x
                    }
                    rowMaxX = x
                    if detectStageManagerPerspective && alpha >= stageManagerOpaqueAlphaThreshold {
                        if rowOpaqueMinX == width {
                            rowOpaqueMinX = x
                        }
                        rowOpaqueMaxX = x
                    }
                }
                offset += 4
            }
            if rowMaxX >= 0 {
                if minY == height {
                    minY = y
                }
                maxY = y
                if rowMinX < minX {
                    minX = rowMinX
                }
                if rowMaxX > maxX {
                    maxX = rowMaxX
                }
            }
            if rowOpaqueMaxX >= 0 {
                if opaqueMinY == height {
                    opaqueMinY = y
                }
                opaqueMaxY = y
                if rowOpaqueMinX < opaqueMinX {
                    opaqueMinX = rowOpaqueMinX
                }
                if rowOpaqueMaxX > opaqueMaxX {
                    opaqueMaxX = rowOpaqueMaxX
                }
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return .invalid(reason: transparentImageFailureReason)
        }

        // 操作スペース切替のクロスフェード（フェードイン／フェードアウト）途中のように、
        // ウィンドウ全体に低い乗算アルファが掛かった半透明フレームは正常画像として確定させず拒否する
        if WindowCaptureValidationPolicy.isTranslucentFadeFrame(maxAlpha: maxAlpha) {
            return .invalid(reason: translucentFadeFailureReason)
        }

        let trimmedWidth = maxX - minX + 1
        let trimmedHeight = maxY - minY + 1

        // macOS ステージマネージャ ON 時のみ、周囲の半透明ドロップシャドウを除いた不透明本体領域内の
        // 3 列（左・中央・右）の可視上下端スパンから 3D 台形傾きを検知する
        if detectStageManagerPerspective,
           opaqueMaxX >= opaqueMinX,
           opaqueMaxY >= opaqueMinY {
            let opaqueWidth = opaqueMaxX - opaqueMinX + 1
            let opaqueHeight = opaqueMaxY - opaqueMinY + 1
            if let offsets = WindowCaptureValidationPolicy.stageManagerSampleColumnOffsets(
                forTrimmedWidth: opaqueWidth
            ) {
                let leftSpan = measureVerticalOpaqueSpan(
                    in: buffer,
                    bytesPerRow: bytesPerRow,
                    columnX: opaqueMinX + offsets.left,
                    minY: opaqueMinY,
                    maxY: opaqueMaxY,
                    alphaThreshold: stageManagerOpaqueAlphaThreshold
                )
                let centerSpan = measureVerticalOpaqueSpan(
                    in: buffer,
                    bytesPerRow: bytesPerRow,
                    columnX: opaqueMinX + offsets.center,
                    minY: opaqueMinY,
                    maxY: opaqueMaxY,
                    alphaThreshold: stageManagerOpaqueAlphaThreshold
                )
                let rightSpan = measureVerticalOpaqueSpan(
                    in: buffer,
                    bytesPerRow: bytesPerRow,
                    columnX: opaqueMinX + offsets.right,
                    minY: opaqueMinY,
                    maxY: opaqueMaxY,
                    alphaThreshold: stageManagerOpaqueAlphaThreshold
                )
                if WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                    trimmedWidth: opaqueWidth,
                    trimmedHeight: opaqueHeight,
                    leftSpan: leftSpan,
                    centerSpan: centerSpan,
                    rightSpan: rightSpan
                ) {
                    return .invalid(reason: stageManagerThumbnailFailureReason)
                }
            }
        }

        guard let detachedImage = context.makeImage() else {
            return .invalid(reason: "bitmapCreationFailed")
        }

        // 外周に完全透明な帯（レターボックスや影余白）が含まれる場合は可視領域へ正確にトリミングする
        let finalImage: CGImage
        if minX > 0 || minY > 0 || maxX < width - 1 || maxY < height - 1 {
            let cropRect = CGRect(
                x: minX,
                y: minY,
                width: trimmedWidth,
                height: trimmedHeight
            )
            finalImage = detachedImage.cropping(to: cropRect) ?? detachedImage
        } else {
            finalImage = detachedImage
        }

        // 本来のウィンドウサイズに対して幅・高さやアスペクト比が大きく欠損している場合は部分見切れとして拒否する
        if let expectedWindowSize,
           WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped(
               trimmedSize: CGSize(width: finalImage.width, height: finalImage.height),
               expectedWindowSize: expectedWindowSize,
               expectedPixelSize: expectedPixelSize
           ) {
            return .invalid(reason: partiallyClippedFailureReason)
        }
        return .valid(finalImage)
    }

    /// 指定された RGBA ビットマップバッファの単一列（`columnX`）における可視ピクセルの上下端スパンを計測する
    /// - Parameters:
    ///   - buffer: ビッグエンディアン 32-bit RGBA バッファ先頭ポインタ
    ///   - bytesPerRow: 1 行あたりのバイト数
    ///   - columnX: 走査対象の列 X 座標（元ビットマップ座標系）
    ///   - minY: 走査開始行 Y 座標（外接矩形の上端）
    ///   - maxY: 走査終了行 Y 座標（外接矩形の下端）
    ///   - alphaThreshold: 可視・不透明とみなす最小アルファ値
    /// - Returns: 可視ピクセルが存在する場合は外接矩形基準（0 起点）の上下端スパン、存在しない場合は nil
    private nonisolated static func measureVerticalOpaqueSpan(
        in buffer: UnsafeMutablePointer<UInt8>,
        bytesPerRow: Int,
        columnX: Int,
        minY: Int,
        maxY: Int,
        alphaThreshold: UInt8
    ) -> VerticalOpaqueSpan? {
        var topY = -1
        var bottomY = -1
        let alphaColumnOffset = columnX * 4 + 3
        for y in minY...maxY {
            let alpha = buffer[y * bytesPerRow + alphaColumnOffset]
            if alpha >= alphaThreshold {
                if topY < 0 {
                    topY = y - minY
                }
                bottomY = y - minY
            }
        }
        guard topY >= 0, bottomY >= topY else {
            return nil
        }
        return VerticalOpaqueSpan(minY: topY, maxY: bottomY)
    }

    /// リクエストされた CGWindow ID 配列と SCShareableContent 上の可視状態・キャッシュ保持状況から、
    /// 再キャプチャすべき対象を優先順で選定する
    ///
    /// - キャプチャ除外ルールに一致したウィンドウ（`excludedWindowIDs`）は最優先で除外する
    /// - macOS ステージマネージャの左側サムネイル列に退避中のウィンドウ（`stageManagerShelfWindowIDs`）を次に除外する
    /// - 画面表示中（`isOnScreen == true`）のウィンドウを最優先し、未キャッシュの画面外ウィンドウを後続に配置する
    /// - `SCShareableContent` 取得時点で既に画面外（`isOnScreen == false`）へ退避しており、かつ有効キャッシュを
    ///   保持済みのウィンドウは、スペース切替レースによる既存キャッシュ上書きを防ぐためスキップする
    /// - `onScreenOnly == true` の場合は未キャッシュ・既キャッシュを問わず `isOnScreen == false` のウィンドウをすべてスキップする
    /// - Parameters:
    ///   - requestedWindowIDs: 呼び出し元が要求した CGWindow ID 配列（優先順）
    ///   - isOnScreenByID: SCShareableContent から得たウィンドウ ID ごとの画面表示中フラグ辞書
    ///   - isCached: 指定ウィンドウ ID の有効サムネイルがメモリキャッシュ済みかを返すクロージャ
    ///   - onScreenOnly: 画面表示中（`isOnScreen == true`）のウィンドウのみに限定する場合は true（既定値は false）
    ///   - stageManagerShelfWindowIDs: ステージマネージャ左側サムネイル列へ退避中と判定された CGWindow ID 集合（既定値は空）
    ///   - excludedWindowIDs: キャプチャ除外ルールに一致した CGWindow ID 集合（既定値は空）
    /// - Returns: 選定済み対象 ID 配列および診断用カウント情報
    nonisolated static func selectShareableCaptureTargets(
        requestedWindowIDs: [UInt32],
        isOnScreenByID: [UInt32: Bool],
        isCached: (UInt32) -> Bool,
        onScreenOnly: Bool = false,
        stageManagerShelfWindowIDs: Set<UInt32> = [],
        excludedWindowIDs: Set<UInt32> = []
    ) -> ShareableCaptureTargetSelection {
        var seen: Set<UInt32> = []
        var onScreenIDs: [UInt32] = []
        var offScreenIDs: [UInt32] = []
        var missingCount = 0
        var skippedCachedOffScreenCount = 0
        var skippedUncachedOffScreenCount = 0
        var skippedStageManagerShelfCount = 0
        var skippedExcludedCount = 0

        for windowID in requestedWindowIDs {
            guard seen.insert(windowID).inserted else { continue }
            guard let isOnScreen = isOnScreenByID[windowID] else {
                missingCount += 1
                continue
            }

            if excludedWindowIDs.contains(windowID) {
                skippedExcludedCount += 1
            } else if stageManagerShelfWindowIDs.contains(windowID) {
                skippedStageManagerShelfCount += 1
            } else if isOnScreen {
                onScreenIDs.append(windowID)
            } else if isCached(windowID) {
                skippedCachedOffScreenCount += 1
            } else if onScreenOnly {
                skippedUncachedOffScreenCount += 1
            } else {
                offScreenIDs.append(windowID)
            }
        }

        return ShareableCaptureTargetSelection(
            orderedWindowIDs: onScreenIDs + offScreenIDs,
            onScreenCount: onScreenIDs.count,
            offScreenCount: offScreenIDs.count,
            missingCount: missingCount,
            skippedCachedOffScreenCount: skippedCachedOffScreenCount,
            skippedUncachedOffScreenCount: skippedUncachedOffScreenCount,
            skippedStageManagerShelfCount: skippedStageManagerShelfCount,
            skippedExcludedCount: skippedExcludedCount
        )
    }

    /// 単一ウィンドウのキャプチャ結果をキャッシュおよびコールバックへ反映し、失敗時は既存キャッシュを保護する
    /// - Parameters:
    ///   - result: 完了した単一ウィンドウのキャプチャ結果
    ///   - succeededCount: 成功件数カウンタ
    ///   - failedOnScreenCount: 画面表示中ウィンドウの失敗件数カウンタ
    ///   - failedOffScreenCount: 画面外ウィンドウの失敗件数カウンタ
    ///   - onCaptured: 有効画像格納後に呼ばれる通知クロージャ
    ///   - onPartialClipDetected: 画面表示中ウィンドウで部分見切れ・フェード途中半透明・全面透明・ステージマネージャ傾き等の異常フレームを検知した際に呼ばれる通知クロージャ
    func applySingleCaptureResult(
        _ result: SingleCaptureResult,
        succeededCount: inout Int,
        failedOnScreenCount: inout Int,
        failedOffScreenCount: inout Int,
        onCaptured: @MainActor (UInt32, NSImage) -> Void,
        onPartialClipDetected: (@MainActor (UInt32) -> Void)? = nil
    ) {
        switch result {
        case let .captured(windowID, cgImage, frameSize):
            if !invalidatedWindowIDsDuringCapture.contains(windowID) {
                let nsImage = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
                storeInCache(nsImage, for: windowID)
                if frameSize.width > 1, frameSize.height > 1 {
                    lastKnownNormalFrameSizeByWindowID[windowID] = frameSize
                }
                succeededCount += 1
                onCaptured(windowID, nsImage)
            }
        case let .failed(windowID, isOnScreen, reason):
            if isOnScreen {
                failedOnScreenCount += 1
            } else {
                failedOffScreenCount += 1
            }
            if reason == Self.transparentImageFailureReason {
                Self.logger.info(
                    "全面透明フレームを検知し破棄（既存キャッシュ保護）: windowID=\(windowID) isOnScreen=\(isOnScreen) reason=\(reason, privacy: .public)"
                )
                if isOnScreen {
                    onPartialClipDetected?(windowID)
                }
            } else if reason == Self.translucentFadeFailureReason {
                Self.logger.info(
                    "フェード途中（半透明）フレームを検知し破棄（既存キャッシュ保護）: windowID=\(windowID) isOnScreen=\(isOnScreen) reason=\(reason, privacy: .public)"
                )
                if isOnScreen {
                    onPartialClipDetected?(windowID)
                }
            } else if reason == Self.partiallyClippedFailureReason {
                Self.logger.info(
                    "部分見切れフレームを検知し破棄（既存キャッシュ保護）: windowID=\(windowID) isOnScreen=\(isOnScreen) reason=\(reason, privacy: .public)"
                )
                if isOnScreen {
                    onPartialClipDetected?(windowID)
                }
            } else if reason == Self.stageManagerThumbnailFailureReason {
                Self.logger.info(
                    "ステージマネージャ傾きサムネイルを検知し破棄（既存キャッシュ保護）: windowID=\(windowID) isOnScreen=\(isOnScreen) reason=\(reason, privacy: .public)"
                )
                if isOnScreen {
                    onPartialClipDetected?(windowID)
                }
            } else {
                Self.logger.debug(
                    "単一キャプチャ失敗: windowID=\(windowID) isOnScreen=\(isOnScreen) reason=\(reason, privacy: .public)"
                )
            }
        case .permissionDenied:
            break
        }
    }

    /// キャンセル非対応になり得る非同期 I/O を指定秒数のタイムアウトおよび親キャンセルから隔離して実行する
    /// - Parameters:
    ///   - seconds: タイムアウト時間（秒）
    ///   - operation: 実行する非同期処理
    /// - Returns: 期限内に完了した場合は結果、タイムアウトまたはキャンセル時は `nil`
    nonisolated static func runWithTimeout<T: Sendable>(
        seconds: TimeInterval,
        operation: @escaping @Sendable () async -> T?
    ) async -> T? {
        guard !Task.isCancelled else { return nil }
        let state = OSAllocatedUnfairLock<TimeoutRaceState>(initialState: TimeoutRaceState())

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let finish: @Sendable (T?) -> Void = { value in
                    let tasksToCancel: (Task<Void, Never>?, Task<Void, Never>?)? = state.withLock { current in
                        guard !current.didResume else { return nil }
                        current.didResume = true
                        let pair = (current.operationTask, current.timeoutTask)
                        current.operationTask = nil
                        current.timeoutTask = nil
                        return pair
                    }
                    guard let tasksToCancel else { return }
                    tasksToCancel.0?.cancel()
                    tasksToCancel.1?.cancel()
                    continuation.resume(returning: value)
                }

                let opTask = Task {
                    let value = await operation()
                    finish(value)
                }
                let sleepTask = Task {
                    try? await Task.sleep(for: .seconds(seconds))
                    finish(nil)
                }

                let shouldAbortImmediately: Bool = state.withLock { current in
                    if current.isCancelled || current.didResume || Task.isCancelled {
                        return true
                    }
                    current.operationTask = opTask
                    current.timeoutTask = sleepTask
                    return false
                }

                if shouldAbortImmediately {
                    opTask.cancel()
                    sleepTask.cancel()
                    finish(nil)
                }
            }
        } onCancel: {
            let tasksToCancel: (Task<Void, Never>?, Task<Void, Never>?) = state.withLock { current in
                current.isCancelled = true
                return (current.operationTask, current.timeoutTask)
            }
            tasksToCancel.0?.cancel()
            tasksToCancel.1?.cancel()
        }
    }

    /// 元のウィンドウアスペクト比を維持したまま上限ピクセル枠内に収まる出力サイズを算出する
    /// - Parameters:
    ///   - sourceSize: 元ウィンドウのサイズ（ポイント）
    ///   - maxPixelSize: 上限ピクセルサイズ
    /// - Returns: 2px 以上の偶数丸め済みピクセル幅・高さ
    nonisolated static func scaledPixelSize(
        for sourceSize: CGSize,
        maxPixelSize: CGSize
    ) -> (width: Int, height: Int) {
        let safeMaxW = max(maxPixelSize.width, 64)
        let safeMaxH = max(maxPixelSize.height, 64)
        guard sourceSize.width > 1, sourceSize.height > 1 else {
            return (Int(safeMaxW), Int(safeMaxH))
        }

        let scale = min(safeMaxW / sourceSize.width, safeMaxH / sourceSize.height, 2.0)
        let rawW = max(Int(round(sourceSize.width * scale)), 2)
        let rawH = max(Int(round(sourceSize.height * scale)), 2)
        // CoreVideo/ScreenCaptureKit での不要なパディングを避けるため偶数に丸める
        let evenW = rawW % 2 == 0 ? rawW : rawW + 1
        let evenH = rawH % 2 == 0 ? rawH : rawH + 1
        return (evenW, evenH)
    }

    /// 画像を LRU キャッシュへ格納し、上限件数を超えた最古エントリを破棄する
    /// - Parameters:
    ///   - image: 格納するサムネイル画像
    ///   - cgWindowID: 対象の CoreGraphics ウィンドウ ID
    func storeInCache(_ image: NSImage, for cgWindowID: UInt32) {
        thumbnailCache[cgWindowID] = image
        touchCacheOrder(for: cgWindowID)

        while cacheOrder.count > maxCacheCount {
            let evictedID = cacheOrder.removeFirst()
            thumbnailCache.removeValue(forKey: evictedID)
        }
    }

    /// 指定ウィンドウ ID のアクセス順を最新（末尾）へ更新する
    /// - Parameter cgWindowID: 対象の CoreGraphics ウィンドウ ID
    private func touchCacheOrder(for cgWindowID: UInt32) {
        cacheOrder.removeAll { $0 == cgWindowID }
        cacheOrder.append(cgWindowID)
    }
}
