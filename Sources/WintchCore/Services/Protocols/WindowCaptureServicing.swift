import AppKit
import Foundation

/// ウィンドウのキャプチャサムネイル取得およびメモリ内一時キャッシュを管理するサービス契約
@MainActor
public protocol WindowCaptureServicing: AnyObject {
    /// メモリ上のキャッシュから指定ウィンドウのサムネイルを同期取得する
    /// - Parameter cgWindowID: 対象の CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュ済みのサムネイル画像（未保持の場合は nil）
    func cachedThumbnail(for cgWindowID: UInt32) -> NSImage?

    /// 指定ウィンドウのサムネイルがメモリキャッシュに存在するかを確認する（LRU 順序は変更しない）
    /// - Parameter cgWindowID: 確認対象の CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュに保持されていれば true
    func hasCachedThumbnail(for cgWindowID: UInt32) -> Bool

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、完了したものから順次通知する
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onCaptured: 1 件取得完了するたびに呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void
    ) async

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、成功時および各ウィンドウの試行完了時に順次通知する
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、現在画面表示中ウィンドウ限定モードを指定可能とする
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: `SCShareableContent` 取得時点で `isOnScreen == true` のウィンドウのみに限定する場合は true
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async

    /// 指定ウィンドウ群の最新サムネイルを非同期取得し、現在画面表示中ウィンドウ限定モードおよび異常フレーム検知通知を指定可能とする
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: `SCShareableContent` 取得時点で `isOnScreen == true` のウィンドウのみに限定する場合は true
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了（成功・失敗・スキップ・不在）した際に呼ばれるメインアクター上の通知クロージャ
    ///   - onPartialClipDetected: 画面表示中ウィンドウで部分見切れ・フェード途中半透明・全面透明・ステージマネージャ傾き等の異常フレームを検知し破棄した際に呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?,
        onPartialClipDetected: (@MainActor (UInt32) -> Void)?
    ) async

    /// 指定ウィンドウのキャッシュを削除する（ウィンドウクローズ時など）
    /// - Parameter cgWindowID: 削除対象の CoreGraphics ウィンドウ ID
    func invalidateThumbnail(for cgWindowID: UInt32)

    /// 現在開いている有効ウィンドウ ID 集合に含まれない閉じ済みウィンドウのキャッシュを破棄する
    /// - Parameter activeCGWindowIDs: 現在生存しているウィンドウの CoreGraphics ウィンドウ ID 集合
    func pruneCache(keeping activeCGWindowIDs: Set<UInt32>)

    /// 保持している全サムネイルキャッシュをメモリから破棄する（リスト型への復帰時など）
    func clearCache()

    /// キャプチャ除外ルール一覧を更新する（更新時は既存キャッシュも破棄して残留を防ぐ）
    /// - Parameter rules: 適用するキャプチャ除外ルール一覧
    func updateExclusionRules(_ rules: [CaptureExclusionRule])

    /// 実行中プロセス内で検知した画面収録権限の拒否状態をリセットし、キャプチャ処理を再開可能にする
    func resetPermissionDeniedState()
}

public extension WindowCaptureServicing {
    /// デフォルト実装としてキャッシュ取得結果の有無を返す（テストモック互換用）
    /// - Parameter cgWindowID: 確認対象の CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュに保持されていれば true
    func hasCachedThumbnail(for cgWindowID: UInt32) -> Bool {
        cachedThumbnail(for: cgWindowID) != nil
    }

    /// デフォルト実装として既存の 3 引数版へ委譲し、成功通知および全件終了時に各ウィンドウの試行完了を通知する
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了した際に呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        var notifiedWindowIDs: Set<UInt32> = []
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize
        ) { windowID, image in
            onCaptured(windowID, image)
            if notifiedWindowIDs.insert(windowID).inserted {
                onAttemptFinished?(windowID)
            }
        }
        guard !Task.isCancelled else { return }
        for windowID in cgWindowIDs where notifiedWindowIDs.insert(windowID).inserted {
            onAttemptFinished?(windowID)
        }
    }

    /// デフォルト実装として 4 引数版へ委譲する（テストモック互換用）
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: 現在画面表示中ウィンドウのみに限定するか
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了した際に呼ばれるメインアクター上の通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished
        )
    }

    /// デフォルト実装として 5 引数版へ委譲する（テストモック互換用）
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象の CoreGraphics ウィンドウ ID 配列
    ///   - maxPixelSize: 出力サムネイルの上限ピクセルサイズ
    ///   - onScreenOnly: 現在画面表示中ウィンドウのみに限定するか
    ///   - onCaptured: 1 件取得成功するたびに呼ばれるメインアクター上の通知クロージャ
    ///   - onAttemptFinished: 各ウィンドウの取得試行が完了した際に呼ばれるメインアクター上の通知クロージャ
    ///   - onPartialClipDetected: 画面表示中ウィンドウで部分見切れ・フェード途中半透明・全面透明・ステージマネージャ傾き等の異常フレームを検知した際に呼ばれる通知クロージャ
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?,
        onPartialClipDetected: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onScreenOnly: onScreenOnly,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished
        )
    }

    /// デフォルト実装として除外ルール更新を何もしない（テストモック互換用）
    /// - Parameter rules: 適用するキャプチャ除外ルール一覧
    func updateExclusionRules(_ rules: [CaptureExclusionRule]) {}

    /// デフォルト実装として権限拒否状態リセットを何もしない（テストモック互換用）
    func resetPermissionDeniedState() {}
}
