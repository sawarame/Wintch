import AppKit
@preconcurrency import ApplicationServices
import os

/// `com.apple.accessibility.api` 分散通知をバックグラウンド常駐中でも即時受信するための購読ハンドル
/// `DistributedNotificationCenter` 使用時は `.deliverImmediately` を明示指定し、
/// ユニットテスト用の通常 `NotificationCenter` 注入時は標準ブロック購読で透過動作する
internal final class AccessibilityAPINotificationSubscription: @unchecked Sendable {
    /// Objective-C セレクタ経由で `.deliverImmediately` 通知を受け取る内部ターゲット
    private final class SelectorTarget: NSObject {
        /// 通知受信時に実行するスレッドセーフなハンドラ
        private let handler: @Sendable () -> Void

        /// 通知ターゲットを初期化する
        /// - Parameter handler: 通知受信時に呼ばれるクロージャ
        init(handler: @escaping @Sendable () -> Void) {
            self.handler = handler
        }

        /// `DistributedNotificationCenter` から配信された通知を受け取りハンドラへ転送する
        /// - Parameter notification: 受信した通知
        @objc func handleNotification(_ notification: Notification) {
            handler()
        }
    }

    /// 非 Sendable なオブザーバ参照をロック内に格納するためのラッパー
    private struct ObserverBox: @unchecked Sendable {
        var value: AnyObject?
    }

    /// 購読解除対象の通知センター
    private let notificationCenter: NotificationCenter
    /// 登録済みオブザーバ（`SelectorTarget` または `NSObjectProtocol` トークン）
    private let observerLock: OSAllocatedUnfairLock<ObserverBox>

    /// `com.apple.accessibility.api` の通知購読を開始する
    /// - Parameters:
    ///   - notificationCenter: 購読先の通知センター
    ///   - onNotification: 通知受信時に呼ばれるスレッドセーフなハンドラ
    init(
        notificationCenter: NotificationCenter,
        onNotification: @escaping @Sendable () -> Void
    ) {
        self.notificationCenter = notificationCenter
        let name = AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName
        if let distributedCenter = notificationCenter as? DistributedNotificationCenter {
            let target = SelectorTarget(handler: onNotification)
            // システム設定が前面にある間も Wintch（バックグラウンド常駐）へ遅延なく配信させる
            distributedCenter.addObserver(
                target,
                selector: #selector(SelectorTarget.handleNotification(_:)),
                name: name,
                object: nil,
                suspensionBehavior: .deliverImmediately
            )
            self.observerLock = OSAllocatedUnfairLock(initialState: ObserverBox(value: target))
        } else {
            let token = notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: nil
            ) { _ in
                onNotification()
            }
            self.observerLock = OSAllocatedUnfairLock(initialState: ObserverBox(value: token))
        }
    }

    /// インスタンス破棄時に通知購読を確実に解除する
    deinit {
        invalidate()
    }

    /// 通知購読をスレッドセーフに解除する（複数回呼び出しても安全）
    func invalidate() {
        let extracted = observerLock.withLock { box -> ObserverBox in
            let existing = box
            box.value = nil
            return existing
        }
        guard let observer = extracted.value else { return }
        if let distributedCenter = notificationCenter as? DistributedNotificationCenter {
            distributedCenter.removeObserver(observer)
        } else {
            notificationCenter.removeObserver(observer)
        }
    }
}

/// AXIsProcessTrusted および OS 分散通知を用いて
/// アクセシビリティ権限の監視・許可リクエストとシステム設定への誘導を行うサービス
@MainActor
public final class AccessibilityPermissionService: AccessibilityPermissionServicing {
    /// 非 Sendable な参照をロック境界外へ安全に受け渡すラッパー
    private struct UncheckedSendable<Value>: @unchecked Sendable {
        let value: Value
    }

    /// 分散通知購読および監視タスクをロック境界で安全に管理する状態コンテナ
    private struct MonitoringStateBox: Sendable {
        var subscription: AccessibilityAPINotificationSubscription?
        var monitorTask: Task<Void, Never>?
        var notificationRecheckTask: Task<Void, Never>?
    }

    /// 診断ログ用ロガー
    private nonisolated static let logger = Logger(
        subsystem: "dev.wintch",
        category: "AccessibilityPermissionService"
    )

    /// 監視状態の変化を通知する現在のコールバック
    private var onStatusChange: ((AccessibilityPermissionStatus) -> Void)?

    /// 直前に通知した権限状態
    private var lastObservedStatus: AccessibilityPermissionStatus?

    /// 権限変更通知直後のキャッシュ汚染を防ぐため、定期ポーリングによる確認を一時保留する期限時刻
    private var deferPollingUntil: ContinuousClock.Instant?

    /// 現在のプロセス信頼状態を評価するクロージャ（テスト時に差し替え可能）
    private nonisolated let trustProvider: @Sendable () -> Bool

    /// OS 分散通知を購読する通知センター（既定値は `DistributedNotificationCenter.default()`）
    private nonisolated let notificationCenter: UncheckedSendable<NotificationCenter>

    /// フェイルセーフ用の定期ポーリング間隔
    private let pollingInterval: Duration

    /// 権限変更通知受信後に追加確認を行う遅延間隔リスト
    private let recheckDelays: [Duration]

    /// deinit からも安全に解除できるようロックで保護した分散通知購読および監視タスク
    private nonisolated let monitoringStateLock = OSAllocatedUnfairLock(initialState: MonitoringStateBox())

    /// AccessibilityPermissionService を初期化する
    /// - Parameters:
    ///   - trustProvider: 権限状態を判定するクロージャ（既定値は `AXIsProcessTrusted()`）
    ///   - notificationCenter: 権限変更通知を購読する通知センター（既定値は `DistributedNotificationCenter.default()`）
    ///   - pollingInterval: 定期ポーリング間隔（既定値は 1 秒）
    ///   - recheckDelays: 通知受信後の遅延再確認間隔（既定値は 150ms・500ms）
    public init(
        trustProvider: @escaping @Sendable () -> Bool = AccessibilityPermissionService.isProcessTrusted,
        notificationCenter: NotificationCenter = DistributedNotificationCenter.default(),
        pollingInterval: Duration = .seconds(1),
        recheckDelays: [Duration] = [.milliseconds(150), .milliseconds(500)]
    ) {
        self.trustProvider = trustProvider
        self.notificationCenter = UncheckedSendable(value: notificationCenter)
        self.pollingInterval = pollingInterval
        self.recheckDelays = recheckDelays
    }

    /// インスタンス破棄時に分散通知購読と監視タスクを確実に解除する
    deinit {
        let extracted = monitoringStateLock.withLock { state -> MonitoringStateBox in
            let current = state
            state = MonitoringStateBox()
            return current
        }
        extracted.monitorTask?.cancel()
        extracted.notificationRecheckTask?.cancel()
        extracted.subscription?.invalidate()
    }

    /// 現在のプロセスにアクセシビリティ権限が付与されているかをバックグラウンドスレッドからも安全に確認する
    /// （`CGPreflightPostEventAccess()` は起動後の再許可でキャッシュが更新されず `false` に張り付くことがあるため、
    /// `AXIsProcessTrusted()` を権限の正本とし、剥奪時の実態検証は `CGEvent.tapCreate` および即時退避と組み合わせて担保する）
    /// - Returns: アクセシビリティ権限が有効な場合は true
    public nonisolated static func isProcessTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// 現在のアクセシビリティ権限状態を取得する
    /// - Returns: 許可済みなら .granted、未許可なら .denied
    public func currentStatus() -> AccessibilityPermissionStatus {
        AccessibilityPermissionTrustEvaluator.status(isAXTrusted: trustProvider())
    }

    /// OS 標準のアクセシビリティ権限許可プロンプトを表示して権限を要求する
    /// - Returns: 呼び出し時点で権限が許可されていれば true
    @discardableResult
    public func requestPermission() -> Bool {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// 権限状態の変化を OS 分散通知の即時購読と定期ポーリングの併用で監視する
    /// - Parameter onChange: 権限状態が変化した際に実行されるコールバック
    public func startMonitoring(onChange: @escaping (AccessibilityPermissionStatus) -> Void) {
        stopMonitoring()
        let initial = currentStatus()
        lastObservedStatus = initial
        onStatusChange = onChange

        // システム設定での権限変更・削除をバックグラウンド常駐中でも遅延なく検知するため即時配信で購読する
        let subscription = AccessibilityAPINotificationSubscription(
            notificationCenter: notificationCenter.value
        ) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleAccessibilityAPIChangedNotification()
            }
        }

        let interval = pollingInterval
        let task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { break }
                // 権限変更通知の直後（tccd 更新途中の数十ミリ秒）に定期ポーリングが早漏実行されて
                // HIServices のプロセス内キャッシュを古い値で汚染するのを防ぐ
                if let deferUntil = self.deferPollingUntil, ContinuousClock.now < deferUntil {
                    continue
                }
                self.evaluateAndNotifyIfChanged()
            }
        }
        monitoringStateLock.withLock { state in
            state.subscription = subscription
            state.monitorTask = task
        }
    }

    /// 権限状態の分散通知購読および定期監視を停止する
    public func stopMonitoring() {
        onStatusChange = nil
        deferPollingUntil = nil

        let extracted = monitoringStateLock.withLock { state -> MonitoringStateBox in
            let current = state
            state = MonitoringStateBox()
            return current
        }
        extracted.monitorTask?.cancel()
        extracted.notificationRecheckTask?.cancel()
        extracted.subscription?.invalidate()
    }

    /// macOS の「システム設定 > プライバシーとセキュリティ > アクセシビリティ」画面を開く
    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// OS のアクセシビリティ権限変更通知を受信した際に、TCC DB 更新完了を待ってから段階的に再確認する
    private func handleAccessibilityAPIChangedNotification() {
        // システム設定による権限追加・変更時は TCCAccessSetInternal 完了より数十ミリ秒先に
        // com.apple.accessibility.api が届くため、0ms で AXIsProcessTrusted() を呼ぶと
        // 古い Denied 状態が HIServices 内部キャッシュへ固定されてしまう。
        // そのため最初の遅延待機後（既定 150ms 後）に初めて確認し、その間は定期ポーリングも保留する。
        let delays = recheckDelays
        guard !delays.isEmpty else {
            evaluateAndNotifyIfChanged()
            return
        }

        if let initialDelay = delays.first, initialDelay > .zero {
            deferPollingUntil = ContinuousClock.now + initialDelay
        }

        let recheckTask = Task { @MainActor [weak self] in
            for (index, delay) in delays.enumerated() {
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled, let self else { break }
                if index == 0 {
                    self.deferPollingUntil = nil
                }
                self.evaluateAndNotifyIfChanged()
            }
        }
        let previousRecheckTask = monitoringStateLock.withLock { state -> Task<Void, Never>? in
            let previous = state.notificationRecheckTask
            state.notificationRecheckTask = recheckTask
            return previous
        }
        previousRecheckTask?.cancel()
    }

    /// 現在の権限状態を再評価し、前回観測値から変化があればコールバックを通知する
    private func evaluateAndNotifyIfChanged() {
        let latest = currentStatus()
        guard latest != lastObservedStatus else { return }
        lastObservedStatus = latest
        Self.logger.notice("アクセシビリティ権限状態の変化を検知しました: \(String(describing: latest), privacy: .public)")
        onStatusChange?(latest)
    }
}
