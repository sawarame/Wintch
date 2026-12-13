import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import os

/// keyDown イベントに対する判定結果（通知イベント有無とイベント消費有無）
public struct HotKeyKeyDownDecision: Equatable, Sendable {
    /// MainActor のイベントハンドラへ通知するイベント（無視または素通しの場合は nil）
    public let event: HotKeyEvent?
    /// OS および背面/キーウィンドウへのイベント伝播を遮断して消費する場合は true
    public let shouldConsume: Bool

    /// キー押下判定結果を初期化する
    /// - Parameters:
    ///   - event: 通知する HotKeyEvent（通知しない場合は nil）
    ///   - shouldConsume: イベントを消費して伝播を止める場合は true
    public init(event: HotKeyEvent?, shouldConsume: Bool) {
        self.event = event
        self.shouldConsume = shouldConsume
    }
}

/// CGEventTap のタイムアウト等で無効化された際の復帰アクション
public enum TapRecoveryAction: Equatable, Sendable {
    /// 即座にタップを再有効化する
    case reenableImmediately
    /// 指定秒数のクールダウン後に再有効化を試行する
    case reenableAfterCooldown(seconds: TimeInterval)
    /// 上限超過のため自動再有効化を停止する（サーキットブレーカー）
    case stopAutoReenable
}

/// CGEventTap の無効化通知に対する対処方針
public enum TapDisableDisposition: Equatable, Sendable {
    /// 一時的なタイムアウトであり、指定のリカバリーアクションに従って再有効化を試行する
    case attemptRecovery(TapRecoveryAction)
    /// 権限剥奪・ユーザー／システムによる無効化・上限超過のため即座にタップを破棄し監視を停止する
    case terminateAndNotify
}

/// CGEventTap のタイムアウト／システム無効化回数を監視し、無限再有効化ループを防ぐ状態トラッカー
public struct TapTimeoutRecoveryTracker: Sendable {
    /// 短時間バースト判定のウィンドウ幅（秒）
    public let burstWindowSeconds: TimeInterval
    /// バーストウィンドウ内で即時再有効化を許可する最大回数
    public let maxImmediateRetriesInWindow: Int
    /// バースト超過時のクールダウン待機時間（秒）
    public let cooldownSeconds: TimeInterval
    /// 長期サーキットブレーカー判定のウィンドウ幅（秒）
    public let longWindowSeconds: TimeInterval
    /// 長期ウィンドウ内で自動再有効化を許可する最大合計回数
    public let maxTotalRetriesInLongWindow: Int

    /// 記録された無効化イベントの単調増加タイムスタンプ履歴（秒）
    private var disableTimestamps: [TimeInterval] = []

    /// 復帰トラッカーを初期化する
    /// - Parameters:
    ///   - burstWindowSeconds: 短時間バースト判定ウィンドウ（秒）
    ///   - maxImmediateRetriesInWindow: 即時再有効化の上限回数
    ///   - cooldownSeconds: バースト超過時のクールダウン秒数
    ///   - longWindowSeconds: 長期判定ウィンドウ（秒）
    ///   - maxTotalRetriesInLongWindow: 長期ウィンドウ内の再有効化上限回数
    public init(
        burstWindowSeconds: TimeInterval = 10.0,
        maxImmediateRetriesInWindow: Int = 3,
        cooldownSeconds: TimeInterval = 5.0,
        longWindowSeconds: TimeInterval = 60.0,
        maxTotalRetriesInLongWindow: Int = 6
    ) {
        self.burstWindowSeconds = burstWindowSeconds
        self.maxImmediateRetriesInWindow = maxImmediateRetriesInWindow
        self.cooldownSeconds = cooldownSeconds
        self.longWindowSeconds = longWindowSeconds
        self.maxTotalRetriesInLongWindow = maxTotalRetriesInLongWindow
    }

    /// 記録済みの無効化履歴をすべてリセットする
    public mutating func reset() {
        disableTimestamps.removeAll()
    }

    /// 無効化イベントを記録し、今回の試行で行うべき復帰アクションを返す
    /// - Parameter timestamp: イベント発生時の単調増加時刻（秒）
    /// - Returns: 実行すべき TapRecoveryAction
    public mutating func recordDisableEvent(at timestamp: TimeInterval) -> TapRecoveryAction {
        let longCutoff = timestamp - longWindowSeconds
        disableTimestamps.removeAll { $0 < longCutoff }

        if disableTimestamps.count >= maxTotalRetriesInLongWindow {
            return .stopAutoReenable
        }

        disableTimestamps.append(timestamp)

        let burstCutoff = timestamp - burstWindowSeconds
        let burstCount = disableTimestamps.count { $0 >= burstCutoff }
        if burstCount <= maxImmediateRetriesInWindow {
            return .reenableImmediately
        }

        return .reenableAfterCooldown(seconds: cooldownSeconds)
    }
}

/// CGEventTap を用いてグローバルショートカットおよびスイッチャー表示中のキー操作を監視・横取りするサービス
@MainActor
public final class HotKeyMonitorService: HotKeyMonitoring {
    /// 非 Sendable な CoreFoundation / Foundation 参照をロック境界外へ安全に受け渡すラッパー
    private struct UncheckedSendable<Value>: @unchecked Sendable {
        let value: Value
    }

    /// スレッドセーフに共有する監視状態（C コールバックからの同期判定用）
    private struct TapState: Sendable {
        var shortcut: ShortcutPreference = .default
        var launcherShortcut: LauncherShortcutPreference = .default
        /// ファイルドラッグ中の Tab キー単独起動機能が有効かどうか
        var isDragTabSwitcherEnabled: Bool = true
        var activeMode: HotKeyMonitorMode = .inactive
        var isSuspendedForRecording: Bool = false
        /// 非同期ディスパッチ待ちの通常モード起動トリガーが存在するかどうか
        var pendingNormalTrigger: Bool = false
        /// 非同期ディスパッチ待ちのドラッグ起動モードトリガーが存在するかどうか
        var pendingDragNormalTrigger: Bool = false
        /// 通常スイッチャー表示時に一時アプリアクティブ化が必要かどうか
        var requiresAppActivationOnPresentation: Bool = false
        /// 現在の通常スイッチャー表示セッションで既に修飾キー解放イベントを送出済みか
        var hasDispatchedNormalRelease: Bool = false
        /// 現在のドラッグ起動セッションで既にドラッグ終了イベントを送出済みか
        var hasDispatchedDragSessionEnd: Bool = false
        /// 左マウスボタンが現在押下中かどうか
        var isLeftMouseDown: Bool = false
        /// 左マウスボタン押下開始時点のドラッグペーストボード変更カウンタ
        var dragStartChangeCount: Int?
        /// 非ブロッキングマウス監視により現在のドラッグがファイルドラッグとして確定済みかどうか
        var isFileDragConfirmed: Bool = false
        /// ドラッグ中のペーストボード確認を最後に実施した単調増加時刻（秒）
        var lastDragPasteboardCheckUptime: TimeInterval?
        /// CGEventTap と Carbon 代替経路間の二重発火防止トラッカー
        var triggerDeduplicator = HotKeyTriggerDeduplicator()
    }

    /// バックグラウンド監視スレッドおよびイベントタップのランタイム参照
    private struct TapRuntime: @unchecked Sendable {
        var eventTap: CFMachPort?
        var runLoopSource: CFRunLoopSource?
        var runLoop: CFRunLoop?
        var thread: Thread?
        /// 監視セッション全体が論理的に稼働中かどうか（権限変更通知による一時退避中も true を維持）
        var isSessionActive: Bool = false
        /// 現在 CGEventTap 専用 RunLoop スレッドが稼働中かどうか
        var isTapRunning: Bool = false
        var pendingCooldownWorkItem: DispatchWorkItem?
    }

    /// Carbon RegisterEventHotKey・ローカル NSEvent モニタ・非ブロッキングマウス監視・権限通知のランタイム参照
    private struct FallbackRuntime: Sendable {
        var eventHandlerRef: UncheckedSendable<EventHandlerRef>?
        var registeredHotKeys: [UInt32: UncheckedSendable<EventHotKeyRef>] = [:]
        var localEventMonitor: UncheckedSendable<Any>?
        var modifierWatchdogTask: Task<Void, Never>?
        var globalMouseMonitor: UncheckedSendable<Any>?
        var localMouseMonitor: UncheckedSendable<Any>?
        var accessibilityNotificationObserver: UncheckedSendable<NSObjectProtocol>?
        var permissionRevalidationTask: Task<Void, Never>?
    }

    /// 同期フィルタリング用 CGEventTap（.defaultTap）で監視するイベントマスク
    /// 左マウスボタン（leftMouseDown / leftMouseUp）は入力ロック防止のため意図的に除外し、非ブロッキング監視へ分離する
    public nonisolated static let defaultTapEventMask: CGEventMask = CGEventMask(
        (1 << CGEventType.keyDown.rawValue)
        | (1 << CGEventType.flagsChanged.rawValue)
    )

    /// ドラッグ中のペーストボード再確認を間引く最小間隔（秒）
    internal nonisolated static let dragPasteboardCheckIntervalSeconds: TimeInterval = 0.04

    /// 専用 RunLoop でのタップ生存・権限定期ヘルスチェック間隔（秒）
    private nonisolated static let healthCheckIntervalSeconds: TimeInterval = 0.2

    /// Carbon ホットキー識別署名 ("WNTC")
    private nonisolated static let carbonHotKeySignature: OSType = 0x574E_5443

    /// 修飾キー解放ウォッチドッグのポーリング間隔（ミリ秒）
    private nonisolated static let modifierWatchdogIntervalMilliseconds: Int = 20

    /// CGEventTap の C コールバック関数（バックグラウンド RunLoop スレッドで非分離実行するため static nonisolated で定義）
    private nonisolated static let eventTapCallback: CGEventTapCallBack = { proxy, type, event, refcon in
        guard let refcon else {
            return Unmanaged.passUnretained(event)
        }
        let monitor = Unmanaged<HotKeyMonitorService>.fromOpaque(refcon).takeUnretainedValue()
        return monitor.handleCGEvent(proxy: proxy, type: type, event: event)
    }

    /// Carbon RegisterEventHotKey の C イベントハンドラ（メインスレッド上で非分離呼び出しされる）
    private nonisolated static let carbonHotKeyHandler: EventHandlerUPP = { _, eventRef, userData in
        guard let eventRef, let userData else {
            return OSStatus(eventNotHandledErr)
        }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            eventRef,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == HotKeyMonitorService.carbonHotKeySignature else {
            return OSStatus(eventNotHandledErr)
        }

        let monitor = Unmanaged<HotKeyMonitorService>.fromOpaque(userData).takeUnretainedValue()
        let capturedID = hotKeyID.id
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                monitor.handleCarbonHotKeyPressed(id: capturedID)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    monitor.handleCarbonHotKeyPressed(id: capturedID)
                }
            }
        }
        return noErr
    }

    /// サービス用ロガー
    private nonisolated static let logger = Logger(
        subsystem: "dev.wintch",
        category: "HotKeyMonitorService"
    )

    /// イベント発生時の通知ハンドラ
    public var onEvent: ((HotKeyEvent) -> Void)?

    /// 権限剥奪やシステム無効化等によりグローバル監視が意図せず中断された際の通知ハンドラ
    public var onMonitoringInterrupted: (() -> Void)?

    /// 直近の起動トリガーにより通常スイッチャー表示時の一時アプリアクティブ化が必要かどうか
    public var requiresAppActivationOnPresentation: Bool {
        sharedState.withLock { $0.requiresAppActivationOnPresentation }
    }

    /// 現在のスイッチャー監視モード
    public var activeMode: HotKeyMonitorMode {
        get { sharedState.withLock { $0.activeMode } }
        set {
            let shouldEnableFallbackSession = sharedState.withLock { state -> Bool in
                state.activeMode = newValue
                state.pendingNormalTrigger = false
                state.pendingDragNormalTrigger = false
                state.hasDispatchedNormalRelease = false
                state.hasDispatchedDragSessionEnd = false
                switch newValue {
                case .inactive:
                    state.requiresAppActivationOnPresentation = false
                    return false
                case .normal:
                    return state.requiresAppActivationOnPresentation
                case .dragNormal:
                    state.requiresAppActivationOnPresentation = false
                    return false
                case .launcher:
                    return false
                }
            }

            if shouldEnableFallbackSession {
                startFallbackNormalSessionHelpers()
            } else {
                stopFallbackNormalSessionHelpers()
            }
        }
    }

    /// スイッチャーが現在表示中かどうか（activeMode と同期）
    public var isSwitcherActive: Bool {
        get { sharedState.withLock { $0.activeMode != .inactive } }
        set {
            if newValue {
                if activeMode == .inactive {
                    activeMode = .normal
                }
            } else {
                activeMode = .inactive
            }
        }
    }

    /// 設定画面でショートカット記録中のためグローバル監視を一時停止するか
    public var isSuspendedForRecording: Bool {
        get { sharedState.withLock { $0.isSuspendedForRecording } }
        set {
            let didChange = sharedState.withLock { state -> Bool in
                guard state.isSuspendedForRecording != newValue else { return false }
                state.isSuspendedForRecording = newValue
                return true
            }
            if didChange && runtimeLock.withLock({ $0.isSessionActive }) {
                syncCarbonHotKeys()
            }
        }
    }

    /// 非同期イベントタップコールバックと同期的に共有するロック付き状態
    private nonisolated let sharedState = OSAllocatedUnfairLock(initialState: TapState())

    /// バックグラウンド監視スレッドとイベントタップのライフサイクルを保護するロック
    private nonisolated let runtimeLock = OSAllocatedUnfairLock(initialState: TapRuntime())

    /// Carbon ホットキーおよびフォールバックセッション補助機能のライフサイクルを保護するロック
    private nonisolated let fallbackRuntimeLock = OSAllocatedUnfairLock(initialState: FallbackRuntime())

    /// タイムアウト無効化からの復帰回数・クールダウンを管理するロック付きトラッカー
    private nonisolated let recoveryTracker = OSAllocatedUnfairLock(initialState: TapTimeoutRecoveryTracker())

    /// ドラッグペーストボードの最新スナップショットを取得するクロージャ（テスト時に差し替え可能）
    private nonisolated let dragPasteboardSnapshotProvider: @Sendable () -> FileDragPasteboardSnapshot

    /// 実効的なアクセシビリティ権限状態を確認するクロージャ（テスト時に差し替え可能）
    private nonisolated let permissionTrustChecker: @Sendable () -> Bool

    /// アクセシビリティ権限変更通知を購読する通知センター（既定値は `DistributedNotificationCenter.default()`）
    private nonisolated let accessibilityNotificationCenter: UncheckedSendable<NotificationCenter>

    /// 権限変更通知受信後に実権限およびタップ健全性を再検証する遅延間隔リスト
    private let permissionRevalidationDelays: [Duration]

    /// テスト時に実 OS の CGEventTap 起動を差し替えるための内部フック（本番時は nil）
    private let eventTapSessionStarterOverride: (@MainActor () -> Bool)?

    /// テスト時に実 OS の CGEventTap 退避を観測・差し替えするための内部フック（本番時は nil）
    private nonisolated let eventTapEvacuatorOverride: (@Sendable () -> Void)?

    /// テスト時に稼働中タップの健全性確認を差し替えるための内部フック（本番時は nil）
    private nonisolated let liveTapHealthCheckerOverride: (@Sendable () -> Bool)?

    /// 実 OS の Carbon ホットキー・NSEvent マウスモニターを登録するかどうか（ユニットテストでのみ false 指定可能）
    private let shouldInstallSystemFallbackMonitors: Bool

    /// システムのドラッグペーストボード（`NSPasteboard(name: .drag)`）から現在のスナップショットを取得する
    /// - Returns: 変更カウンタと格納型識別子集合のスナップショット
    public nonisolated static func currentDragPasteboardSnapshot() -> FileDragPasteboardSnapshot {
        let pasteboard = NSPasteboard(name: .drag)
        let typeIdentifiers = Set(pasteboard.types?.map(\.rawValue) ?? [])
        return FileDragPasteboardSnapshot(
            changeCount: pasteboard.changeCount,
            typeIdentifiers: typeIdentifiers
        )
    }

    /// HotKeyMonitorService を初期化する
    /// - Parameters:
    ///   - dragPasteboardSnapshotProvider: ドラッグペーストボード参照クロージャ（既定値はシステム `.drag` ペーストボード）
    ///   - permissionTrustChecker: 実効的なアクセシビリティ権限確認クロージャ（既定値は `AccessibilityPermissionService.isProcessTrusted`）
    ///   - notificationCenter: アクセシビリティ権限変更通知センター（既定値は `DistributedNotificationCenter.default()`）
    ///   - permissionRevalidationDelays: 権限変更通知後の再検証遅延間隔（既定値は 80ms・300ms）
    public init(
        dragPasteboardSnapshotProvider: @escaping @Sendable () -> FileDragPasteboardSnapshot = HotKeyMonitorService.currentDragPasteboardSnapshot,
        permissionTrustChecker: @escaping @Sendable () -> Bool = AccessibilityPermissionService.isProcessTrusted,
        notificationCenter: NotificationCenter = DistributedNotificationCenter.default(),
        permissionRevalidationDelays: [Duration] = [.milliseconds(80), .milliseconds(300)]
    ) {
        self.dragPasteboardSnapshotProvider = dragPasteboardSnapshotProvider
        self.permissionTrustChecker = permissionTrustChecker
        self.accessibilityNotificationCenter = UncheckedSendable(value: notificationCenter)
        self.permissionRevalidationDelays = permissionRevalidationDelays
        self.eventTapSessionStarterOverride = nil
        self.eventTapEvacuatorOverride = nil
        self.liveTapHealthCheckerOverride = nil
        self.shouldInstallSystemFallbackMonitors = true
    }

    /// ユニットテスト向けに OS 依存のタップ起動・退避・監視登録を差し替えて初期化する
    /// - Parameters:
    ///   - dragPasteboardSnapshotProvider: ドラッグペーストボード参照クロージャ
    ///   - permissionTrustChecker: 実効的なアクセシビリティ権限確認クロージャ
    ///   - notificationCenter: アクセシビリティ権限変更通知センター
    ///   - permissionRevalidationDelays: 権限変更通知後の再検証遅延間隔
    ///   - eventTapSessionStarter: タップ起動処理のテスト差し替えクロージャ
    ///   - eventTapEvacuator: タップ即時退避のテスト差し替えクロージャ
    ///   - liveTapHealthChecker: 稼働中タップ健全性判定のテスト差し替えクロージャ
    ///   - shouldInstallSystemFallbackMonitors: 実 OS の Carbon/NSEvent モニタ登録を行うか
    internal init(
        dragPasteboardSnapshotProvider: @escaping @Sendable () -> FileDragPasteboardSnapshot = HotKeyMonitorService.currentDragPasteboardSnapshot,
        permissionTrustChecker: @escaping @Sendable () -> Bool,
        notificationCenter: NotificationCenter,
        permissionRevalidationDelays: [Duration],
        eventTapSessionStarter: @escaping @MainActor () -> Bool,
        eventTapEvacuator: @escaping @Sendable () -> Void,
        liveTapHealthChecker: @escaping @Sendable () -> Bool = { true },
        shouldInstallSystemFallbackMonitors: Bool = false
    ) {
        self.dragPasteboardSnapshotProvider = dragPasteboardSnapshotProvider
        self.permissionTrustChecker = permissionTrustChecker
        self.accessibilityNotificationCenter = UncheckedSendable(value: notificationCenter)
        self.permissionRevalidationDelays = permissionRevalidationDelays
        self.eventTapSessionStarterOverride = eventTapSessionStarter
        self.eventTapEvacuatorOverride = eventTapEvacuator
        self.liveTapHealthCheckerOverride = liveTapHealthChecker
        self.shouldInstallSystemFallbackMonitors = shouldInstallSystemFallbackMonitors
    }

    /// インスタンス破棄時にバックグラウンドのイベントタップと監視スレッド、マウス監視、Carbon ホットキー、権限通知を確実に停止する
    deinit {
        cleanupTapRuntime()
        cleanupFallbackRuntimeSafely()
    }

    /// 通常スイッチャーの監視対象ショートカット設定を更新する
    /// - Parameter preference: 新しいショートカット設定
    public func updateShortcut(_ preference: ShortcutPreference) {
        sharedState.withLock { state in
            state.shortcut = preference
        }
        if runtimeLock.withLock({ $0.isSessionActive }) {
            syncCarbonHotKeys()
        }
    }

    /// ランチャーモードの監視対象ショートカット設定を更新する
    /// - Parameter preference: 新しいランチャーショートカット設定
    public func updateLauncherShortcut(_ preference: LauncherShortcutPreference) {
        sharedState.withLock { state in
            state.launcherShortcut = preference
        }
        if runtimeLock.withLock({ $0.isSessionActive }) {
            syncCarbonHotKeys()
        }
    }

    /// ファイルドラッグ中の Tab キー単独起動機能の有効・無効を更新する
    /// - Parameter enabled: 有効にする場合は true
    public func updateDragTabSwitcherEnabled(_ enabled: Bool) {
        sharedState.withLock { state in
            state.isDragTabSwitcherEnabled = enabled
            if !enabled {
                state.isLeftMouseDown = false
                state.dragStartChangeCount = nil
                state.isFileDragConfirmed = false
                state.lastDragPasteboardCheckUptime = nil
            }
        }
        if runtimeLock.withLock({ $0.isSessionActive }) {
            syncNonBlockingMouseMonitors()
        }
    }

    /// グローバルイベント監視を専用バックグラウンドスレッドで開始する（アクセシビリティ権限が必要）
    /// - Returns: イベントタップの作成・有効化に成功した場合は true
    @discardableResult
    public func startMonitoring() -> Bool {
        if runtimeLock.withLock({ $0.isSessionActive }) {
            return true
        }

        // 未許可状態で CGEventTap を開始しないよう事前検証する
        guard permissionTrustChecker() else {
            Self.logger.warning("アクセシビリティ権限が確認できないため CGEventTap の開始を見送りました")
            return false
        }

        runtimeLock.withLock { state in
            state.isSessionActive = true
        }

        guard startEventTapSession() else {
            cleanupTapRuntime()
            return false
        }

        Self.logger.notice("CGEventTap グローバルキーボード監視を開始しました")
        installAccessibilityNotificationObserverIfNeeded()
        if shouldInstallSystemFallbackMonitors {
            installCarbonHotKeyHandlerIfNeeded()
            syncCarbonHotKeys()
            syncNonBlockingMouseMonitors()
        }
        return true
    }

    /// CGEventTap の作成・専用 RunLoop スレッド起動・起動後健全性チェックを行う
    /// - Returns: タップが健全に起動できた場合は true
    private func startEventTapSession() -> Bool {
        if let starterOverride = eventTapSessionStarterOverride {
            let started = starterOverride()
            runtimeLock.withLock { state in
                state.isTapRunning = started
            }
            return started
        }

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.defaultTapEventMask,
            callback: Self.eventTapCallback,
            userInfo: selfPtr
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            return false
        }

        recoveryTracker.withLock { $0.reset() }

        let boxedTap = UncheckedSendable(value: tap)
        let boxedSource = UncheckedSendable(value: source)
        let readySemaphore = DispatchSemaphore(value: 0)
        let startupLock = OSAllocatedUnfairLock(initialState: false)
        let thread = Thread { [weak self] in
            guard let self else {
                readySemaphore.signal()
                return
            }

            let currentRunLoop = UncheckedSendable(value: CFRunLoopGetCurrent())
            let initialShouldRun = self.runtimeLock.withLock { state -> Bool in
                guard state.isSessionActive, state.isTapRunning else { return false }
                state.runLoop = currentRunLoop.value
                CFRunLoopAddSource(currentRunLoop.value, boxedSource.value, .commonModes)
                CGEvent.tapEnable(tap: boxedTap.value, enable: true)
                return CFMachPortIsValid(boxedTap.value)
                    && CGEvent.tapIsEnabled(tap: boxedTap.value)
                    && self.permissionTrustChecker()
            }
            startupLock.withLock { $0 = initialShouldRun }
            readySemaphore.signal()

            var shouldRun = initialShouldRun

            // stopMonitoring() による停止指示またはヘルスチェック異常まで専用 RunLoop でイベントタップを処理する
            while shouldRun {
                let result = CFRunLoopRunInMode(.defaultMode, Self.healthCheckIntervalSeconds, false)
                if result == .stopped || result == .finished {
                    break
                }
                shouldRun = self.evaluateActiveTapHealthOnRunLoopThread()
            }
        }
        thread.name = "dev.wintch.HotKeyMonitor.EventTap"
        thread.qualityOfService = .userInteractive

        let boxedThread = UncheckedSendable(value: thread)
        runtimeLock.withLock { state in
            state.eventTap = boxedTap.value
            state.runLoopSource = boxedSource.value
            state.thread = boxedThread.value
            state.isTapRunning = true
        }

        thread.start()
        readySemaphore.wait()

        let didStartHealthy = startupLock.withLock { $0 }
        if !didStartHealthy {
            Self.logger.warning("CGEventTap の起動後健全性チェックに失敗したため即時破棄しました")
            evacuateEventTapOnly()
            return false
        }
        return true
    }

    /// グローバルイベント監視を停止し、専用スレッドとリソースを解放する
    public func stopMonitoring() {
        cleanupTapRuntime()
        cleanupFallbackRuntimeOnMainActor()
        resetSharedMonitoringState()
    }

    /// 論理的な監視セッションは維持したまま、現在稼働中の CGEventTap だけを安全順序で即座に退避・破棄する
    /// - Parameter calledFromEventTapCallback: CGEventTap コールバック実行中から呼び出される場合は true
    private nonisolated func evacuateEventTapOnly(calledFromEventTapCallback: Bool = false) {
        let extracted = runtimeLock.withLock { state -> TapRuntime in
            let snapshot = state
            state.eventTap = nil
            state.runLoopSource = nil
            state.runLoop = nil
            state.thread = nil
            state.isTapRunning = false
            state.pendingCooldownWorkItem = nil
            return snapshot
        }

        if let evacuatorOverride = eventTapEvacuatorOverride, extracted.isTapRunning {
            evacuatorOverride()
        }
        disposeExtractedTapResources(extracted, calledFromEventTapCallback: calledFromEventTapCallback)
    }

    /// イベントタップ・RunLoop ソース・クールダウン予約および監視セッション状態をスレッドセーフに停止・破棄する
    /// - Parameter calledFromEventTapCallback: CGEventTap コールバック実行中から呼び出される場合は true
    /// - Returns: 実際に監視セッション稼働中だったランタイムを破棄した場合は true
    @discardableResult
    private nonisolated func cleanupTapRuntime(calledFromEventTapCallback: Bool = false) -> Bool {
        let extracted = runtimeLock.withLock { state -> TapRuntime in
            let snapshot = state
            state = TapRuntime()
            return snapshot
        }

        if let evacuatorOverride = eventTapEvacuatorOverride, extracted.isTapRunning {
            evacuatorOverride()
        }
        disposeExtractedTapResources(extracted, calledFromEventTapCallback: calledFromEventTapCallback)
        return extracted.isSessionActive
    }

    /// 取り出したイベントタップ関連リソースを安全な順序（tapEnable(false) -> RunLoopRemoveSource -> RunLoopStop -> MachPortInvalidate）で解放する
    /// - Parameters:
    ///   - extracted: 解放対象のランタイムスナップショット
    ///   - calledFromEventTapCallback: CGEventTap コールバック実行中スレッドから呼ばれた場合は true
    private nonisolated func disposeExtractedTapResources(
        _ extracted: TapRuntime,
        calledFromEventTapCallback: Bool
    ) {
        extracted.pendingCooldownWorkItem?.cancel()
        if let tap = extracted.eventTap {
            // 1. 最優先でタップを無効化し、OS のイベント配信を即座に素通しへ戻す
            CGEvent.tapEnable(tap: tap, enable: false)
        }

        let disposeSourceAndPort: @Sendable () -> Void = {
            if let runLoop = extracted.runLoop {
                if let source = extracted.runLoopSource {
                    // 2. RunLoop からソースを除去する
                    CFRunLoopRemoveSource(runLoop, source, .commonModes)
                }
                // 3. 専用 RunLoop を停止する
                CFRunLoopStop(runLoop)
            }
            if let tap = extracted.eventTap {
                // 4. 無効化および RunLoop 除去完了後に MachPort を無効化する
                CFMachPortInvalidate(tap)
            }
        }

        if calledFromEventTapCallback {
            // コールバック自身をブロックせず即座に WindowServer へ制御を返すため、RunLoop 停止のみ指示して後始末を非同期化する
            if let runLoop = extracted.runLoop {
                CFRunLoopStop(runLoop)
            }
            DispatchQueue.global(qos: .userInteractive).async {
                disposeSourceAndPort()
            }
        } else {
            disposeSourceAndPort()
        }
    }

    /// 共有中のアクティブモードと保留トリガー状態を初期化する
    private nonisolated func resetSharedMonitoringState() {
        sharedState.withLock { state in
            state.activeMode = .inactive
            state.pendingNormalTrigger = false
            state.pendingDragNormalTrigger = false
            state.requiresAppActivationOnPresentation = false
            state.hasDispatchedNormalRelease = false
            state.hasDispatchedDragSessionEnd = false
            state.isLeftMouseDown = false
            state.dragStartChangeCount = nil
            state.isFileDragConfirmed = false
            state.lastDragPasteboardCheckUptime = nil
            state.triggerDeduplicator.reset()
        }
    }

    // MARK: - イベントコールバック処理（nonisolated）

    /// CGEventTap のコールバックから直接呼び出される軽量なイベント判定・消費処理
    /// - Parameters:
    ///   - proxy: イベントタッププロキシ
    ///   - type: イベント種別
    ///   - event: 受信した CGEvent
    /// - Returns: イベントをそのまま通過させる場合は非 nil、横取り消費する場合は nil
    private nonisolated func handleCGEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // OS のタイムアウト等でタップが無効化された場合は理由と実権限を確認し、即時破棄または制限付き復帰を行う
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            handleTapDisabled(reason: type, calledFromEventTapCallback: true)
            return Unmanaged.passUnretained(event)
        }

        // 設定画面のショートカット記録待機中はすべてのキー入力を通過させる
        if sharedState.withLock({ $0.isSuspendedForRecording }) {
            return Unmanaged.passUnretained(event)
        }

        let currentModifiers = extractShortcutModifiers(from: event.flags)

        if type == .flagsChanged {
            attemptDispatchNormalModifierRelease(
                currentModifiers: currentModifiers,
                dispatchSynchronouslyOnMain: false
            )
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let shouldConsume = processKeyDown(
            keyCode: keyCode,
            modifiers: currentModifiers,
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: false
        )
        return shouldConsume ? nil : Unmanaged.passUnretained(event)
    }

    /// 専用 RunLoop 上で現在のイベントタップと権限の健全性を検証し、異常時は即座に破棄する
    /// - Returns: 監視を継続可能な場合は true、停止または異常検知で終了すべき場合は false
    private nonisolated func evaluateActiveTapHealthOnRunLoopThread() -> Bool {
        let snapshot = runtimeLock.withLock { state -> (isSessionActive: Bool, isTapRunning: Bool, tap: UncheckedSendable<CFMachPort>?, isCoolingDown: Bool) in
            (
                state.isSessionActive,
                state.isTapRunning,
                state.eventTap.map { UncheckedSendable(value: $0) },
                state.pendingCooldownWorkItem != nil
            )
        }

        guard snapshot.isSessionActive, snapshot.isTapRunning, let tap = snapshot.tap?.value else {
            return false
        }

        let isPortValid = CFMachPortIsValid(tap)
        // クールダウン待機中は一時的に無効化されているため、ポート生存とライブ権限のみを検証する
        let isTapEnabled = snapshot.isCoolingDown ? true : CGEvent.tapIsEnabled(tap: tap)
        let isTrusted = permissionTrustChecker()

        if !Self.isTapHealthy(
            isMachPortValid: isPortValid,
            isTapEnabled: isTapEnabled,
            isPermissionTrusted: isTrusted
        ) {
            terminateMonitoringFromSystem(
                reason: "ヘルスチェック失敗 (valid=\(isPortValid), enabled=\(isTapEnabled), trusted=\(isTrusted))",
                calledFromEventTapCallback: false
            )
            return false
        }
        return true
    }

    /// 現在稼働中タップのライブ健全性を MainActor 側（遅延再確認タスク等）から確認する
    /// - Returns: セッション・タップ・実権限がすべて健全な場合は true
    private nonisolated func checkCurrentTapHealth() -> Bool {
        if let healthOverride = liveTapHealthCheckerOverride {
            let isRunning = runtimeLock.withLock { $0.isSessionActive && $0.isTapRunning }
            return isRunning && healthOverride() && permissionTrustChecker()
        }

        let snapshot = runtimeLock.withLock { state -> (isSessionActive: Bool, isTapRunning: Bool, tap: UncheckedSendable<CFMachPort>?, isCoolingDown: Bool) in
            (
                state.isSessionActive,
                state.isTapRunning,
                state.eventTap.map { UncheckedSendable(value: $0) },
                state.pendingCooldownWorkItem != nil
            )
        }
        guard snapshot.isSessionActive, snapshot.isTapRunning, let tap = snapshot.tap?.value else {
            return false
        }
        let isPortValid = CFMachPortIsValid(tap)
        let isTapEnabled = snapshot.isCoolingDown ? true : CGEvent.tapIsEnabled(tap: tap)
        return Self.isTapHealthy(
            isMachPortValid: isPortValid,
            isTapEnabled: isTapEnabled,
            isPermissionTrusted: permissionTrustChecker()
        )
    }

    /// 権限剥奪やシステム無効化により監視継続不能になった際、タップを安全破棄して MainActor へ通知する
    /// - Parameters:
    ///   - reason: 停止理由の説明文字列
    ///   - calledFromEventTapCallback: CGEventTap コールバック実行中から呼び出される場合は true
    private nonisolated func terminateMonitoringFromSystem(
        reason: String,
        calledFromEventTapCallback: Bool = false
    ) {
        let didCleanup = cleanupTapRuntime(calledFromEventTapCallback: calledFromEventTapCallback)
        guard didCleanup else { return }
        cleanupFallbackRuntimeSafely()
        resetSharedMonitoringState()
        Self.logger.warning("キーボード入力保護のため CGEventTap 監視を自動停止しました: \(reason, privacy: .public)")
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.onMonitoringInterrupted?()
            }
        }
    }

    /// タイムアウト等でタップが無効化された際に理由と権限を確認し、復帰または即時破棄を行う
    /// - Parameters:
    ///   - reason: 無効化理由の CGEventType
    ///   - calledFromEventTapCallback: CGEventTap コールバック実行中から呼び出される場合は true
    private nonisolated func handleTapDisabled(
        reason: CGEventType,
        calledFromEventTapCallback: Bool = false
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        let isTrusted = permissionTrustChecker()
        let disposition = recoveryTracker.withLock { tracker in
            Self.resolveTapDisableDisposition(
                reason: reason,
                isPermissionTrusted: isTrusted,
                tracker: &tracker,
                at: now
            )
        }

        switch disposition {
        case .terminateAndNotify:
            terminateMonitoringFromSystem(
                reason: "OS無効化通知 (reason=\(reason.rawValue), trusted=\(isTrusted))",
                calledFromEventTapCallback: calledFromEventTapCallback
            )
        case let .attemptRecovery(action):
            switch action {
            case .reenableImmediately:
                scheduleImmediateTapReenable()
            case let .reenableAfterCooldown(seconds):
                Self.logger.warning(
                    "CGEventTap が短時間に繰り返し無効化されたため \(seconds, format: .fixed(precision: 1)) 秒後に再有効化します (reason: \(reason.rawValue))"
                )
                scheduleDelayedTapReenable(after: seconds)
            case .stopAutoReenable:
                terminateMonitoringFromSystem(
                    reason: "自動再有効化上限に到達 (reason=\(reason.rawValue))",
                    calledFromEventTapCallback: calledFromEventTapCallback
                )
            }
        }
    }

    /// 専用 RunLoop 上で即座にタップを再有効化し、健全性を検証する
    private nonisolated func scheduleImmediateTapReenable() {
        let snapshot = runtimeLock.withLock { state -> TapRuntime in
            let previous = state.pendingCooldownWorkItem
            state.pendingCooldownWorkItem = nil
            previous?.cancel()
            return state
        }

        guard snapshot.isSessionActive, snapshot.isTapRunning, let tap = snapshot.eventTap else { return }
        let boxedTap = UncheckedSendable(value: tap)
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                self?.enableTapAndVerifyHealth(boxedTap.value, context: "即時再有効化")
            }
            CFRunLoopWakeUp(runLoop)
        } else {
            enableTapAndVerifyHealth(boxedTap.value, context: "即時再有効化")
        }
    }

    /// 指定秒数のクールダウン経過後にタップを再有効化し、健全性を検証する
    /// - Parameter seconds: 待機秒数
    private nonisolated func scheduleDelayedTapReenable(after seconds: TimeInterval) {
        let boxedWorkItem = UncheckedSendable(value: DispatchWorkItem { [weak self] in
            guard let self else { return }
            let boxedTap = self.runtimeLock.withLock { state -> UncheckedSendable<CFMachPort>? in
                state.pendingCooldownWorkItem = nil
                guard state.isSessionActive, state.isTapRunning, let tap = state.eventTap else { return nil }
                return UncheckedSendable(value: tap)
            }
            if let tap = boxedTap?.value {
                self.enableTapAndVerifyHealth(tap, context: "クールダウン後再有効化")
            }
        })

        let previousWorkItem = runtimeLock.withLock { state -> UncheckedSendable<DispatchWorkItem>? in
            let prev = state.pendingCooldownWorkItem.map { UncheckedSendable(value: $0) }
            guard state.isSessionActive, state.isTapRunning else {
                state.pendingCooldownWorkItem = nil
                return prev
            }
            state.pendingCooldownWorkItem = boxedWorkItem.value
            return prev
        }
        previousWorkItem?.value.cancel()

        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + seconds,
            execute: boxedWorkItem.value
        )
    }

    /// タップを再有効化し、直後に権限およびポートの健全性を検証する（失敗時は即座に破棄して上位へ通知する）
    /// - Parameters:
    ///   - tap: 再有効化対象の CFMachPort
    ///   - context: ログ出力用のコンテキスト文字列
    private nonisolated func enableTapAndVerifyHealth(_ tap: CFMachPort, context: String) {
        let boxedTap = UncheckedSendable(value: tap)
        let isStillTargetTap = runtimeLock.withLock { state in
            state.isSessionActive
                && state.isTapRunning
                && state.eventTap.map { CFEqual($0, boxedTap.value) } == true
        }
        guard isStillTargetTap else { return }

        guard permissionTrustChecker() else {
            terminateMonitoringFromSystem(reason: "\(context): 権限喪失を検知")
            return
        }

        CGEvent.tapEnable(tap: tap, enable: true)

        let isHealthy = Self.isTapHealthy(
            isMachPortValid: CFMachPortIsValid(tap),
            isTapEnabled: CGEvent.tapIsEnabled(tap: tap),
            isPermissionTrusted: permissionTrustChecker()
        )
        if !isHealthy {
            terminateMonitoringFromSystem(reason: "\(context): 再有効化後のタップ健全性確認に失敗")
        }
    }

    /// CGEventTap の無効化イベントに対する対処方針を決定する純粋判定関数
    /// - Parameters:
    ///   - reason: OS から受信した無効化理由の CGEventType
    ///   - isPermissionTrusted: 現在のアクセシビリティ権限が有効であるか
    ///   - tracker: タイムアウト復帰回数トラッカー
    ///   - timestamp: イベント発生時の単調増加時刻（秒）
    /// - Returns: 実行すべき TapDisableDisposition
    public nonisolated static func resolveTapDisableDisposition(
        reason: CGEventType,
        isPermissionTrusted: Bool,
        tracker: inout TapTimeoutRecoveryTracker,
        at timestamp: TimeInterval
    ) -> TapDisableDisposition {
        // ユーザー操作・権限剥奪・権限未許可状態での無効化は絶対に再有効化せず即座に破棄する
        guard reason == .tapDisabledByTimeout, isPermissionTrusted else {
            return .terminateAndNotify
        }
        let recoveryAction = tracker.recordDisableEvent(at: timestamp)
        switch recoveryAction {
        case .reenableImmediately, .reenableAfterCooldown:
            return .attemptRecovery(recoveryAction)
        case .stopAutoReenable:
            return .terminateAndNotify
        }
    }

    /// タップの生存状態と権限状態から監視を継続可能か判定する純粋判定関数
    /// - Parameters:
    ///   - isMachPortValid: CFMachPortIsValid の結果
    ///   - isTapEnabled: CGEvent.tapIsEnabled の結果
    ///   - isPermissionTrusted: 現在のライブアクセシビリティ権限状態
    /// - Returns: 継続可能な場合は true、即座にタップを破棄すべき場合は false
    public nonisolated static func isTapHealthy(
        isMachPortValid: Bool,
        isTapEnabled: Bool,
        isPermissionTrusted: Bool
    ) -> Bool {
        isMachPortValid && isTapEnabled && isPermissionTrusted
    }

    /// 選択中ウィンドウを閉じる操作に割り当てる Q キーの仮想キーコード (ANSI kVK_ANSI_Q)
    public nonisolated static let closeWindowKeyCode: UInt16 = 12

    /// ファイルドラッグ中の単独起動および移動に使用する Tab キーの仮想キーコード (kVK_Tab)
    public nonisolated static let tabKeyCode: UInt16 = 48

    /// ドラッグ起動セッションの確定に使用する Space キーの仮想キーコード (kVK_Space)
    public nonisolated static let spaceKeyCode: UInt16 = 49

    /// ドラッグ起動セッションの確定に使用する Return キーの仮想キーコード (kVK_Return)
    public nonisolated static let returnKeyCode: UInt16 = 36

    /// ドラッグ起動セッションの確定に使用するテンキー Enter の仮想キーコード (kVK_ANSI_KeypadEnter)
    public nonisolated static let keypadEnterKeyCode: UInt16 = 76

    /// 現在の監視モードとキー入力から通知イベントおよび消費有無を判定する純粋関数
    /// - Parameters:
    ///   - mode: 現在の監視モード
    ///   - keyCode: 押下されたキーの仮想キーコード
    ///   - modifiers: 現在押されている修飾キー集合
    ///   - shortcut: 通常スイッチャーのショートカット設定
    ///   - launcherShortcut: 検索ランチャーのショートカット設定
    ///   - isFileDragActive: 現在ファイルドラッグ中と判定されているか（既定値は false）
    /// - Returns: 通知イベントと消費判定を含む HotKeyKeyDownDecision
    public nonisolated static func resolveKeyDown(
        mode: HotKeyMonitorMode,
        keyCode: UInt16,
        modifiers: ShortcutModifiers,
        shortcut: ShortcutPreference,
        launcherShortcut: LauncherShortcutPreference,
        isFileDragActive: Bool = false
    ) -> HotKeyKeyDownDecision {
        // 通常スイッチャーは Shift の併用を逆順移動として許容するため Shift 以外の修飾キー一致で判定する
        let isNormalMatch = keyCode == shortcut.keyCode
            && modifiers.subtracting(.shift) == shortcut.modifiers
        let isLauncherMatch = keyCode == launcherShortcut.keyCode
            && modifiers == launcherShortcut.modifiers
        // ウィンドウ終了操作（修飾キー + Q）は逆順移動直後の Shift 残存も許容して判定する
        let isCloseWindowMatch = keyCode == closeWindowKeyCode
            && modifiers.subtracting(.shift) == shortcut.modifiers
        // ファイルドラッグ中トリガーは Tab または Shift + Tab（他の修飾キーなし）に限定する
        let isDragTabMatch = keyCode == tabKeyCode
            && modifiers.subtracting(.shift).isEmpty
        // ドラッグ起動セッションの確定キー（Space / Return / テンキー Enter）は Shift 残存を許容しつつ他修飾キーなしに限定する
        let isDragConfirmMatch = (keyCode == spaceKeyCode || keyCode == returnKeyCode || keyCode == keypadEnterKeyCode)
            && modifiers.subtracting(.shift).isEmpty
        let isShiftPressed = modifiers.contains(.shift)

        switch mode {
        case .inactive:
            if isNormalMatch {
                return HotKeyKeyDownDecision(
                    event: .triggerPressed(isShiftPressed: isShiftPressed),
                    shouldConsume: true
                )
            }
            if isLauncherMatch {
                return HotKeyKeyDownDecision(
                    event: .launcherTriggerPressed,
                    shouldConsume: true
                )
            }
            if isFileDragActive && isDragTabMatch {
                return HotKeyKeyDownDecision(
                    event: .dragTriggerPressed(isShiftPressed: isShiftPressed),
                    shouldConsume: true
                )
            }
            return HotKeyKeyDownDecision(event: nil, shouldConsume: false)

        case .normal:
            // 通常モード表示中は Esc および上下左右矢印キーを横取り消費する
            switch keyCode {
            case 53: // Esc キー
                return HotKeyKeyDownDecision(event: .escapePressed, shouldConsume: true)
            case 126: // 上矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .up), shouldConsume: true)
            case 125: // 下矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .down), shouldConsume: true)
            case 123: // 左矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .left), shouldConsume: true)
            case 124: // 右矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .right), shouldConsume: true)
            default:
                break
            }

            if isNormalMatch {
                return HotKeyKeyDownDecision(
                    event: .triggerPressed(isShiftPressed: isShiftPressed),
                    shouldConsume: true
                )
            }
            // 通常モード表示中のランチャーショートカットは無視し、裏アプリへ漏らさないよう消費する
            if isLauncherMatch {
                return HotKeyKeyDownDecision(event: nil, shouldConsume: true)
            }
            // 通常スイッチャー必須修飾キー + Q で選択ウィンドウ終了イベントを通知して消費する
            if isCloseWindowMatch {
                return HotKeyKeyDownDecision(
                    event: .closeSelectedWindowPressed,
                    shouldConsume: true
                )
            }
            return HotKeyKeyDownDecision(event: nil, shouldConsume: false)

        case .dragNormal:
            // ドラッグ起動セッション中は Esc および上下左右矢印キーを横取り消費する
            switch keyCode {
            case 53: // Esc キー
                return HotKeyKeyDownDecision(event: .escapePressed, shouldConsume: true)
            case 126: // 上矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .up), shouldConsume: true)
            case 125: // 下矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .down), shouldConsume: true)
            case 123: // 左矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .left), shouldConsume: true)
            case 124: // 右矢印キー
                return HotKeyKeyDownDecision(event: .arrowPressed(direction: .right), shouldConsume: true)
            default:
                break
            }

            // Space / Return / テンキー Enter で選択ウィンドウを確定切り替えし消費する
            if isDragConfirmMatch {
                return HotKeyKeyDownDecision(
                    event: .confirmSelectionPressed,
                    shouldConsume: true
                )
            }
            // Tab / Shift + Tab で候補移動し消費する
            if isDragTabMatch {
                return HotKeyKeyDownDecision(
                    event: .dragTriggerPressed(isShiftPressed: isShiftPressed),
                    shouldConsume: true
                )
            }
            // ドラッグ起動セッション中のランチャーショートカットは無視し、裏アプリへ漏らさないよう消費する
            if isLauncherMatch {
                return HotKeyKeyDownDecision(event: nil, shouldConsume: true)
            }
            // 誤操作防止のため修飾キー + Q を含むその他キーは発火させない
            return HotKeyKeyDownDecision(event: nil, shouldConsume: false)

        case .launcher:
            // ランチャー再押下はトグル終了として検知・消費する（設定重複時も最優先）
            if isLauncherMatch {
                return HotKeyKeyDownDecision(
                    event: .launcherTriggerPressed,
                    shouldConsume: true
                )
            }
            // ランチャー表示中の通常ショートカットは候補移動（次へ/前へ）として通知し消費する
            if isNormalMatch {
                return HotKeyKeyDownDecision(
                    event: .triggerPressed(isShiftPressed: isShiftPressed),
                    shouldConsume: true
                )
            }
            // 通常スイッチャー必須修飾キー + Q は選択ウィンドウ終了として通知し、特殊文字入力等を防ぐため消費する
            if isCloseWindowMatch {
                return HotKeyKeyDownDecision(
                    event: .closeSelectedWindowPressed,
                    shouldConsume: true
                )
            }
            // Esc / 上下矢印 / 単体 Q や Shift + Q を含む文字入力 / IME 変換操作はキーウィンドウへ通過させる
            return HotKeyKeyDownDecision(event: nil, shouldConsume: false)
        }
    }

    /// 検出されたキーイベントを MainActor 上のハンドラへ発生順を保って非同期配送する
    /// - Parameter event: 配送する HotKeyEvent
    private nonisolated func dispatchEvent(_ event: HotKeyEvent) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.emitEventOnMainActor(event)
            }
        }
    }

    /// MainActor 上でイベントハンドラを呼び出し、非表示のまま終了した場合は保留状態を初期化する
    /// - Parameter event: 配送する HotKeyEvent
    private func emitEventOnMainActor(_ event: HotKeyEvent) {
        onEvent?(event)
        if activeMode == .inactive {
            sharedState.withLock { state in
                state.pendingNormalTrigger = false
                state.pendingDragNormalTrigger = false
                state.requiresAppActivationOnPresentation = false
                state.hasDispatchedNormalRelease = false
                state.hasDispatchedDragSessionEnd = false
            }
        }
    }

    /// 左マウスボタン押下を処理し、機能有効時のみドラッグ開始基準のペーストボード変更カウンタを記録する
    internal nonisolated func processLeftMouseDown() {
        let shouldTrack = sharedState.withLock { state in
            !state.isSuspendedForRecording && state.isDragTabSwitcherEnabled
        }
        guard shouldTrack else { return }

        // スピンロック保持中の IPC を避けるためロック外（メインスレッド非ブロッキング経路）で変更カウンタを取得する
        let startChangeCount = dragPasteboardSnapshotProvider().changeCount
        sharedState.withLock { state in
            guard state.isDragTabSwitcherEnabled, !state.isSuspendedForRecording else {
                state.isLeftMouseDown = false
                state.dragStartChangeCount = nil
                state.isFileDragConfirmed = false
                state.lastDragPasteboardCheckUptime = nil
                return
            }
            state.isLeftMouseDown = true
            state.dragStartChangeCount = startChangeCount
            state.isFileDragConfirmed = false
            state.lastDragPasteboardCheckUptime = nil
        }
    }

    /// 左マウスボタンドラッグを処理し、非ブロッキング経路上でファイルドラッグ成立を確定してキャッシュする
    /// - Parameter uptime: 現在時刻の単調増加タイムスタンプ（秒・テスト時に差し替え可能）
    internal nonisolated func processLeftMouseDragged(
        at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        let checkContext = sharedState.withLock { state -> (enabled: Bool, startChangeCount: Int)? in
            guard !state.isSuspendedForRecording,
                  state.isDragTabSwitcherEnabled,
                  state.isLeftMouseDown,
                  !state.isFileDragConfirmed,
                  let startChangeCount = state.dragStartChangeCount else {
                return nil
            }
            if let lastCheck = state.lastDragPasteboardCheckUptime,
               uptime - lastCheck < Self.dragPasteboardCheckIntervalSeconds {
                return nil
            }
            state.lastDragPasteboardCheckUptime = uptime
            return (state.isDragTabSwitcherEnabled, startChangeCount)
        }
        guard let checkContext else { return }

        // CGEventTap コールバックではなく非ブロッキングマウス監視側でのみドラッグペーストボードを参照する
        let snapshot = dragPasteboardSnapshotProvider()
        let isFileDrag = FileDragDetection.isFileDragActive(
            isFeatureEnabled: checkContext.enabled,
            isLeftMouseDown: true,
            dragStartChangeCount: checkContext.startChangeCount,
            currentSnapshot: snapshot
        )
        guard isFileDrag else { return }

        sharedState.withLock { state in
            guard state.isDragTabSwitcherEnabled,
                  !state.isSuspendedForRecording,
                  state.isLeftMouseDown,
                  state.dragStartChangeCount == checkContext.startChangeCount else {
                return
            }
            state.isFileDragConfirmed = true
        }
    }

    /// 左マウスボタン解放を処理し、ドラッグ追跡状態のリセットおよびドラッグ起動セッション中の終了通知を行う
    /// - Parameter dispatchSynchronouslyOnMain: すでに MainActor 上で同期配送する場合は true
    internal nonisolated func processLeftMouseUp(dispatchSynchronouslyOnMain: Bool) {
        let shouldDispatchDragEnd = sharedState.withLock { state -> Bool in
            state.isLeftMouseDown = false
            state.dragStartChangeCount = nil
            state.isFileDragConfirmed = false
            state.lastDragPasteboardCheckUptime = nil
            guard !state.hasDispatchedDragSessionEnd else { return false }
            if state.activeMode == .dragNormal {
                state.hasDispatchedDragSessionEnd = true
                return true
            }
            if state.pendingDragNormalTrigger {
                state.pendingDragNormalTrigger = false
                state.hasDispatchedDragSessionEnd = true
                return true
            }
            return false
        }

        guard shouldDispatchDragEnd else { return }
        if dispatchSynchronouslyOnMain {
            MainActor.assumeIsolated {
                self.emitEventOnMainActor(.dragSessionEnded)
            }
        } else {
            dispatchEvent(.dragSessionEnded)
        }
    }

    /// keyDown イベントを共通ロジックで判定・重複排除し、必要に応じてイベントを配送する
    /// - Parameters:
    ///   - keyCode: 仮想キーコード
    ///   - modifiers: 押下中の修飾キー集合
    ///   - source: 検知元の入力経路
    ///   - dispatchSynchronouslyOnMain: すでに MainActor 上で同期配送する場合は true
    /// - Returns: イベントを消費して伝播を止める場合は true
    internal nonisolated func processKeyDown(
        keyCode: UInt16,
        modifiers: ShortcutModifiers,
        source: HotKeyTriggerSource,
        dispatchSynchronouslyOnMain: Bool
    ) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let resolved: (eventToDispatch: HotKeyEvent?, shouldConsume: Bool) = sharedState.withLock { state in
            guard !state.isSuspendedForRecording else {
                return (nil, false)
            }
            // CGEventTap コールバック内では NSPasteboard への同期 IPC を行わず、
            // 非ブロッキングマウス監視が確定済みのキャッシュ状態のみを O(1) で参照する
            let isFileDragActive = state.isDragTabSwitcherEnabled
                && state.isLeftMouseDown
                && state.isFileDragConfirmed
            let decision = Self.resolveKeyDown(
                mode: state.activeMode,
                keyCode: keyCode,
                modifiers: modifiers,
                shortcut: state.shortcut,
                launcherShortcut: state.launcherShortcut,
                isFileDragActive: isFileDragActive
            )
            guard let hotKeyEvent = decision.event else {
                return (nil, decision.shouldConsume)
            }
            if let triggerKind = HotKeyTriggerKind.from(event: hotKeyEvent) {
                guard state.triggerDeduplicator.shouldAccept(source: source, kind: triggerKind, at: now) else {
                    // 異種経路から直近に同トリガーを受理済みのため二重発火のみ抑止し、消費状態は維持する
                    return (nil, decision.shouldConsume)
                }
                if case .triggerPressed = hotKeyEvent, state.activeMode == .inactive {
                    state.pendingNormalTrigger = true
                    state.hasDispatchedNormalRelease = false
                    state.requiresAppActivationOnPresentation = false
                }
            } else if case .dragTriggerPressed = hotKeyEvent, state.activeMode == .inactive {
                state.pendingDragNormalTrigger = true
                state.hasDispatchedDragSessionEnd = false
                state.requiresAppActivationOnPresentation = false
            }
            return (hotKeyEvent, decision.shouldConsume)
        }

        if let hotKeyEvent = resolved.eventToDispatch {
            if dispatchSynchronouslyOnMain {
                MainActor.assumeIsolated {
                    self.emitEventOnMainActor(hotKeyEvent)
                }
            } else {
                dispatchEvent(hotKeyEvent)
            }
        }
        return resolved.shouldConsume
    }

    /// 通常スイッチャー維持に必要な修飾キー解放を重複なく1回だけ通知する
    /// - Parameters:
    ///   - currentModifiers: 現在押されている修飾キー集合
    ///   - dispatchSynchronouslyOnMain: すでに MainActor 上で同期配送する場合は true
    private nonisolated func attemptDispatchNormalModifierRelease(
        currentModifiers: ShortcutModifiers,
        dispatchSynchronouslyOnMain: Bool
    ) {
        let shouldDispatchRelease = sharedState.withLock { state -> Bool in
            let isReleased = !state.shortcut.modifiers.isSubset(of: currentModifiers)
            guard isReleased, !state.hasDispatchedNormalRelease else { return false }
            if state.activeMode == .normal {
                state.hasDispatchedNormalRelease = true
                return true
            }
            if state.pendingNormalTrigger {
                state.pendingNormalTrigger = false
                state.hasDispatchedNormalRelease = true
                return true
            }
            return false
        }

        guard shouldDispatchRelease else { return }
        if dispatchSynchronouslyOnMain {
            MainActor.assumeIsolated {
                self.emitEventOnMainActor(.modifierReleased)
            }
        } else {
            dispatchEvent(.modifierReleased)
        }
    }

    // MARK: - 非ブロッキングマウス監視およびアクセシビリティ権限変更通知

    /// ファイルドラッグ中の Tab 起動設定に応じて、入力を消費しない非ブロッキングマウス監視を同期する
    private func syncNonBlockingMouseMonitors() {
        guard shouldInstallSystemFallbackMonitors else { return }
        let shouldMonitorMouse = runtimeLock.withLock { $0.isSessionActive }
            && sharedState.withLock { $0.isDragTabSwitcherEnabled }

        guard shouldMonitorMouse else {
            removeNonBlockingMouseMonitors()
            return
        }

        let alreadyInstalled = fallbackRuntimeLock.withLock {
            $0.globalMouseMonitor != nil && $0.localMouseMonitor != nil
        }
        guard !alreadyInstalled else { return }

        removeNonBlockingMouseMonitors()

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        // グローバルマウスモニターは読み取り専用（非ブロッキング）のため OS のクリック入力を絶対に阻害しない
        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleNonBlockingMouseEvent(event)
            }
        }
        // 自アプリウィンドウ上の左クリック・解放も取りこぼさないよう、常に素通しするローカルモニターを併用する
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleNonBlockingMouseEvent(event)
            }
            return event
        }

        let boxedGlobal = globalMonitor.map { UncheckedSendable(value: $0) }
        let boxedLocal = localMonitor.map { UncheckedSendable(value: $0) }
        fallbackRuntimeLock.withLock { state in
            state.globalMouseMonitor = boxedGlobal
            state.localMouseMonitor = boxedLocal
        }
    }

    /// 登録済みの非ブロッキングマウスモニター（グローバル・ローカル）を解除する
    private func removeNonBlockingMouseMonitors() {
        let extracted = fallbackRuntimeLock.withLock { state -> (global: UncheckedSendable<Any>?, local: UncheckedSendable<Any>?) in
            let currentGlobal = state.globalMouseMonitor
            let currentLocal = state.localMouseMonitor
            state.globalMouseMonitor = nil
            state.localMouseMonitor = nil
            return (currentGlobal, currentLocal)
        }
        if let global = extracted.global?.value {
            NSEvent.removeMonitor(global)
        }
        if let local = extracted.local?.value {
            NSEvent.removeMonitor(local)
        }
    }

    /// 非ブロッキングマウスモニターで受信した左マウスボタンイベントをメインスレッド上で処理する
    /// - Parameter event: 受信した NSEvent
    private func handleNonBlockingMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            processLeftMouseDown()
        case .leftMouseDragged:
            processLeftMouseDragged()
        case .leftMouseUp:
            processLeftMouseUp(dispatchSynchronouslyOnMain: true)
        default:
            break
        }
    }

    /// macOS のアクセシビリティ権限変更通知（`com.apple.accessibility.api`）の即時購読を開始する
    private func installAccessibilityNotificationObserverIfNeeded() {
        let alreadyInstalled = fallbackRuntimeLock.withLock { $0.accessibilityNotificationObserver != nil }
        guard !alreadyInstalled else { return }

        let center = accessibilityNotificationCenter.value
        let observer = center.addObserver(
            forName: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            // メインスレッドの遅延を待たず、通知受信スレッド上で即座に CGEventTap をイベントストリームから退避させる
            if self.runtimeLock.withLock({ $0.isSessionActive }) {
                self.evacuateEventTapOnly(calledFromEventTapCallback: false)
            }
            Task { @MainActor [weak self] in
                self?.handleAccessibilityAPIChangedNotification()
            }
        }
        let boxedObserver = UncheckedSendable(value: observer)
        fallbackRuntimeLock.withLock { state in
            state.accessibilityNotificationObserver = boxedObserver
        }
    }

    /// アクセシビリティ権限変更通知の購読および進行中の再検証タスクを停止する
    private func removeAccessibilityNotificationObserver() {
        let extracted = fallbackRuntimeLock.withLock { state -> (observer: UncheckedSendable<NSObjectProtocol>?, task: Task<Void, Never>?) in
            let currentObserver = state.accessibilityNotificationObserver
            let currentTask = state.permissionRevalidationTask
            state.accessibilityNotificationObserver = nil
            state.permissionRevalidationTask = nil
            return (currentObserver, currentTask)
        }
        extracted.task?.cancel()
        if let observer = extracted.observer?.value {
            accessibilityNotificationCenter.value.removeObserver(observer)
        }
    }

    /// OS からアクセシビリティ権限変更通知を受信した際、即座にタップを安全退避して実権限と再構築可否を再検証する
    internal func handleAccessibilityAPIChangedNotification() {
        let isSessionActive = runtimeLock.withLock { $0.isSessionActive }
        let disposition = AccessibilityPermissionTrustEvaluator.dispositionForPermissionChangeNotification(
            isSessionActive: isSessionActive
        )
        guard disposition == .evacuateAndRevalidate else { return }

        // キャッシュ遅延による入力ロックを防ぐため、再検証に先立ち稼働中 CGEventTap を無条件で即時退避・破棄する
        evacuateEventTapOnly(calledFromEventTapCallback: false)

        let delays = permissionRevalidationDelays
        let initialDelay = delays.first ?? .zero
        let followUpDelays = Array(delays.dropFirst())

        let revalidationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if initialDelay > .zero {
                try? await Task.sleep(for: initialDelay)
            }
            guard !Task.isCancelled, self.runtimeLock.withLock({ $0.isSessionActive }) else { return }

            let isTrusted = self.permissionTrustChecker()
            let didRestartTap = isTrusted ? self.startEventTapSession() : false
            let outcome = AccessibilityPermissionTrustEvaluator.evaluateRevalidation(
                isPermissionTrusted: isTrusted,
                didRestartEventTap: didRestartTap
            )

            switch outcome {
            case .interruptMonitoring:
                self.terminateMonitoringFromSystem(
                    reason: "アクセシビリティ権限変更通知後の再検証で権限喪失またはタップ再構築失敗を検知 (trusted=\(isTrusted), restarted=\(didRestartTap))",
                    calledFromEventTapCallback: false
                )
                return
            case .keepMonitoring:
                // TCC の非同期更新遅延に備え、短時間後に追加のライブ健全性確認を行う
                for followUpDelay in followUpDelays {
                    try? await Task.sleep(for: followUpDelay)
                    guard !Task.isCancelled, self.runtimeLock.withLock({ $0.isSessionActive }) else { return }
                    if !self.checkCurrentTapHealth() {
                        self.terminateMonitoringFromSystem(
                            reason: "アクセシビリティ権限変更通知後の遅延再確認で権限喪失またはタップ異常を検知",
                            calledFromEventTapCallback: false
                        )
                        return
                    }
                }
            }
        }

        let previousTask = fallbackRuntimeLock.withLock { state -> Task<Void, Never>? in
            let previous = state.permissionRevalidationTask
            state.permissionRevalidationTask = revalidationTask
            return previous
        }
        previousTask?.cancel()
    }

    // MARK: - Carbon 代替起動経路およびフォールバックセッション補助

    /// Carbon ApplicationEventTarget へホットキー押下ハンドラを登録する
    private func installCarbonHotKeyHandlerIfNeeded() {
        let alreadyInstalled = fallbackRuntimeLock.withLock { $0.eventHandlerRef != nil }
        guard !alreadyInstalled else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handlerRef: EventHandlerRef?
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.carbonHotKeyHandler,
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )
        if status == noErr, let handlerRef {
            let boxedHandler = UncheckedSendable(value: handlerRef)
            fallbackRuntimeLock.withLock { $0.eventHandlerRef = boxedHandler }
        } else {
            Self.logger.warning("Carbon イベントハンドラの登録に失敗しました (status=\(status))")
        }
    }

    /// 現在のショートカット設定および記録サスペンド状態に合わせて Carbon ホットキーを同期登録する
    private func syncCarbonHotKeys() {
        guard shouldInstallSystemFallbackMonitors else { return }
        unregisterAllCarbonHotKeys()

        let snapshot = sharedState.withLock { state in
            (state.shortcut, state.launcherShortcut, state.isSuspendedForRecording)
        }
        let specs = CarbonHotKeyRegistrationPlan.build(
            shortcut: snapshot.0,
            launcherShortcut: snapshot.1,
            isSuspendedForRecording: snapshot.2
        )
        guard !specs.isEmpty else { return }

        var newRegistrations: [UInt32: UncheckedSendable<EventHotKeyRef>] = [:]
        for spec in specs {
            let hotKeyID = EventHotKeyID(signature: Self.carbonHotKeySignature, id: spec.id)
            var hotKeyRef: EventHotKeyRef?
            let status = RegisterEventHotKey(
                spec.keyCode,
                spec.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let hotKeyRef {
                newRegistrations[spec.id] = UncheckedSendable(value: hotKeyRef)
            } else {
                // Command + Tab 等の OS 予約キー衝突時でも監視全体は継続させる
                Self.logger.warning(
                    "Carbon ホットキー登録がスキップされました (id=\(spec.id), keyCode=\(spec.keyCode), status=\(status))"
                )
            }
        }
        let boxedRegistrations = newRegistrations
        fallbackRuntimeLock.withLock { $0.registeredHotKeys = boxedRegistrations }
    }

    /// 登録済みの全 Carbon ホットキーを解除する
    private func unregisterAllCarbonHotKeys() {
        let refs = fallbackRuntimeLock.withLock { state -> [UncheckedSendable<EventHotKeyRef>] in
            let current = Array(state.registeredHotKeys.values)
            state.registeredHotKeys.removeAll()
            return current
        }
        for boxedRef in refs {
            UnregisterEventHotKey(boxedRef.value)
        }
    }

    /// MainActor 上で Carbon ホットキー・非ブロッキングマウス監視・権限変更通知およびフォールバック補助機能をすべて解放する
    private func cleanupFallbackRuntimeOnMainActor() {
        stopFallbackNormalSessionHelpers()
        removeNonBlockingMouseMonitors()
        removeAccessibilityNotificationObserver()
        unregisterAllCarbonHotKeys()
        if let boxedHandler = fallbackRuntimeLock.withLock({ state -> UncheckedSendable<EventHandlerRef>? in
            let ref = state.eventHandlerRef
            state.eventHandlerRef = nil
            return ref
        }) {
            RemoveEventHandler(boxedHandler.value)
        }
    }

    /// deinit またはバックグラウンドスレッドからフォールバックランタイムを安全に破棄する
    private nonisolated func cleanupFallbackRuntimeSafely() {
        let extracted = fallbackRuntimeLock.withLock { state -> FallbackRuntime in
            let snapshot = state
            state = FallbackRuntime()
            return snapshot
        }
        extracted.modifierWatchdogTask?.cancel()
        extracted.permissionRevalidationTask?.cancel()
        if let observer = extracted.accessibilityNotificationObserver?.value {
            accessibilityNotificationCenter.value.removeObserver(observer)
        }

        let hasMainActorHandles = extracted.localEventMonitor != nil
            || extracted.globalMouseMonitor != nil
            || extracted.localMouseMonitor != nil
            || !extracted.registeredHotKeys.isEmpty
            || extracted.eventHandlerRef != nil
        guard hasMainActorHandles else { return }

        let disposeHandles: @MainActor @Sendable () -> Void = {
            if let monitor = extracted.localEventMonitor?.value {
                NSEvent.removeMonitor(monitor)
            }
            if let monitor = extracted.globalMouseMonitor?.value {
                NSEvent.removeMonitor(monitor)
            }
            if let monitor = extracted.localMouseMonitor?.value {
                NSEvent.removeMonitor(monitor)
            }
            for boxedRef in extracted.registeredHotKeys.values {
                UnregisterEventHotKey(boxedRef.value)
            }
            if let handlerRef = extracted.eventHandlerRef?.value {
                RemoveEventHandler(handlerRef)
            }
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                disposeHandles()
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    disposeHandles()
                }
            }
        }
    }

    /// Carbon RegisterEventHotKey から通知されたホットキー押下を重複排除のうえ処理する
    /// - Parameter id: 発火した登録識別 ID
    private func handleCarbonHotKeyPressed(id: UInt32) {
        guard runtimeLock.withLock({ $0.isSessionActive }) else { return }

        let kind: HotKeyTriggerKind
        switch id {
        case CarbonHotKeyRegistrationPlan.normalForwardID:
            kind = .normalForward
        case CarbonHotKeyRegistrationPlan.normalReverseID:
            kind = .normalReverse
        case CarbonHotKeyRegistrationPlan.launcherID:
            kind = .launcher
        default:
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let eventToEmit: HotKeyEvent? = sharedState.withLock { state in
            guard !state.isSuspendedForRecording else { return nil }
            guard state.triggerDeduplicator.shouldAccept(source: .carbonHotKey, kind: kind, at: now) else {
                return nil
            }

            switch (state.activeMode, kind) {
            case (.inactive, .normalForward), (.inactive, .normalReverse):
                state.pendingNormalTrigger = true
                state.hasDispatchedNormalRelease = false
                state.requiresAppActivationOnPresentation = true
                return kind.hotKeyEvent
            case (.normal, .normalForward), (.normal, .normalReverse),
                 (.launcher, .normalForward), (.launcher, .normalReverse):
                return kind.hotKeyEvent
            case (.inactive, .launcher), (.launcher, .launcher):
                return .launcherTriggerPressed
            case (.normal, .launcher), (.dragNormal, _):
                return nil
            }
        }

        if let eventToEmit {
            emitEventOnMainActor(eventToEmit)
        }
    }

    /// フォールバック起動された通常スイッチャー表示中のローカルイベント監視と修飾キー解放ウォッチドッグを開始する
    private func startFallbackNormalSessionHelpers() {
        stopFallbackNormalSessionHelpers()

        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handleLocalFallbackEvent(event)
        }

        let presentationStartTime = ProcessInfo.processInfo.systemUptime
        let watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Self.modifierWatchdogIntervalMilliseconds))
                guard !Task.isCancelled, let self else { break }

                let snapshot = self.sharedState.withLock { $0 }
                guard snapshot.activeMode == .normal,
                      !snapshot.hasDispatchedNormalRelease,
                      snapshot.requiresAppActivationOnPresentation else {
                    break
                }

                let secureInputActive = IsSecureEventInputEnabled()
                let isAppActive = NSApplication.shared.isActive
                let elapsed = ProcessInfo.processInfo.systemUptime - presentationStartTime
                let observedModifiers: ShortcutModifiers = secureInputActive
                    ? self.extractShortcutModifiers(from: NSEvent.modifierFlags)
                    : self.extractShortcutModifiers(from: CGEventSource.flagsState(.combinedSessionState))

                if HotKeySecureInputGuard.shouldTreatModifiersAsReleased(
                    requiredModifiers: snapshot.shortcut.modifiers,
                    observedModifiers: observedModifiers,
                    isSecureInputEnabled: secureInputActive,
                    isAppActive: isAppActive,
                    elapsedSincePresentation: elapsed
                ) {
                    let shouldEmit = self.sharedState.withLock { state -> Bool in
                        guard state.activeMode == .normal, !state.hasDispatchedNormalRelease else { return false }
                        state.hasDispatchedNormalRelease = true
                        state.pendingNormalTrigger = false
                        return true
                    }
                    if shouldEmit {
                        self.emitEventOnMainActor(.modifierReleased)
                    }
                    break
                }
            }
        }

        let boxedMonitor = monitor.map { UncheckedSendable(value: $0) }
        fallbackRuntimeLock.withLock { state in
            state.localEventMonitor = boxedMonitor
            state.modifierWatchdogTask = watchdogTask
        }
    }

    /// フォールバック通常セッション用のローカルイベント監視と修飾キー解放ウォッチドッグを停止する
    private func stopFallbackNormalSessionHelpers() {
        let extracted = fallbackRuntimeLock.withLock { state -> (monitor: UncheckedSendable<Any>?, task: Task<Void, Never>?) in
            let currentMonitor = state.localEventMonitor
            let currentTask = state.modifierWatchdogTask
            state.localEventMonitor = nil
            state.modifierWatchdogTask = nil
            return (currentMonitor, currentTask)
        }
        extracted.task?.cancel()
        if let monitor = extracted.monitor?.value {
            NSEvent.removeMonitor(monitor)
        }
    }

    /// 一時アクティブ化された通常スイッチャー宛てのローカルキーイベントを処理する
    /// - Parameter event: 受信した NSEvent
    /// - Returns: 消費して警告音等を抑止する場合は nil、通過させる場合は元のイベント
    private func handleLocalFallbackEvent(_ event: NSEvent) -> NSEvent? {
        if sharedState.withLock({ $0.isSuspendedForRecording }) {
            return event
        }

        let currentModifiers = extractShortcutModifiers(from: event.modifierFlags)

        if event.type == .flagsChanged {
            attemptDispatchNormalModifierRelease(
                currentModifiers: currentModifiers,
                dispatchSynchronouslyOnMain: true
            )
            return event
        }

        guard event.type == .keyDown else {
            return event
        }

        let shouldConsume = processKeyDown(
            keyCode: event.keyCode,
            modifiers: currentModifiers,
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        return shouldConsume ? nil : event
    }

    /// CGEventFlags から比較用の 4 修飾キー集合を抽出する
    /// - Parameter flags: 現在の CGEventFlags
    /// - Returns: 抽出された ShortcutModifiers
    private nonisolated func extractShortcutModifiers(from flags: CGEventFlags) -> ShortcutModifiers {
        var result: ShortcutModifiers = []
        if flags.contains(.maskControl) { result.insert(.control) }
        if flags.contains(.maskAlternate) { result.insert(.option) }
        if flags.contains(.maskShift) { result.insert(.shift) }
        if flags.contains(.maskCommand) { result.insert(.command) }
        return result
    }

    /// NSEvent.ModifierFlags から比較用の 4 修飾キー集合を抽出する
    /// - Parameter flags: 現在の NSEvent.ModifierFlags
    /// - Returns: 抽出された ShortcutModifiers
    private nonisolated func extractShortcutModifiers(from flags: NSEvent.ModifierFlags) -> ShortcutModifiers {
        var result: ShortcutModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}
