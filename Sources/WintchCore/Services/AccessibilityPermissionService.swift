import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import os

/// AXIsProcessTrusted・CGPreflightPostEventAccess および OS 分散通知を用いて
/// アクセシビリティ権限の監視・許可リクエストとシステム設定への誘導を行うサービス
@MainActor
public final class AccessibilityPermissionService: AccessibilityPermissionServicing {
    /// 非 Sendable な参照をロック境界外へ安全に受け渡すラッパー
    private struct UncheckedSendable<Value>: @unchecked Sendable {
        let value: Value
    }

    /// NotificationCenter オブザーバ参照および監視タスクをロック境界で安全に管理する状態コンテナ
    private struct MonitoringStateBox: Sendable {
        var observer: UncheckedSendable<NSObjectProtocol>?
        var monitorTask: Task<Void, Never>?
        var notificationRecheckTask: Task<Void, Never>?
    }

    /// 監視状態の変化を通知する現在のコールバック
    private var onStatusChange: ((AccessibilityPermissionStatus) -> Void)?

    /// 直前に通知した権限状態
    private var lastObservedStatus: AccessibilityPermissionStatus?

    /// 現在のプロセス信頼状態を評価するクロージャ（テスト時に差し替え可能）
    private nonisolated let trustProvider: @Sendable () -> Bool

    /// OS 分散通知を購読する通知センター（既定値は `DistributedNotificationCenter.default()`）
    private nonisolated let notificationCenter: UncheckedSendable<NotificationCenter>

    /// フェイルセーフ用の定期ポーリング間隔
    private let pollingInterval: Duration

    /// 権限変更通知受信後に追加確認を行う遅延間隔リスト
    private let recheckDelays: [Duration]

    /// deinit からも安全に解除できるようロックで保護した分散通知オブザーバおよび監視タスク
    private nonisolated let monitoringStateLock = OSAllocatedUnfairLock(initialState: MonitoringStateBox())

    /// AccessibilityPermissionService を初期化する
    /// - Parameters:
    ///   - trustProvider: 権限状態を判定するクロージャ（既定値は実 OS API による複合判定）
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

    /// インスタンス破棄時に分散通知オブザーバと監視タスクを確実に解除する
    deinit {
        let extracted = monitoringStateLock.withLock { state -> MonitoringStateBox in
            let current = state
            state = MonitoringStateBox()
            return current
        }
        extracted.monitorTask?.cancel()
        extracted.notificationRecheckTask?.cancel()
        if let observer = extracted.observer?.value {
            notificationCenter.value.removeObserver(observer)
        }
    }

    /// 現在のプロセスにアクセシビリティ権限およびイベント送信権限が付与されているかをバックグラウンドスレッドからも安全に確認する
    /// - Returns: 実効的なアクセシビリティ権限が有効な場合は true
    public nonisolated static func isProcessTrusted() -> Bool {
        AccessibilityPermissionTrustEvaluator.isEffectiveTrusted(
            isAXTrusted: AXIsProcessTrusted(),
            hasPostEventAccess: CGPreflightPostEventAccess()
        )
    }

    /// 現在のアクセシビリティ権限状態を取得する
    /// - Returns: 許可済みなら .granted、未許可なら .denied
    public func currentStatus() -> AccessibilityPermissionStatus {
        trustProvider() ? .granted : .denied
    }

    /// OS 標準のアクセシビリティ権限許可プロンプトを表示して権限を要求する
    /// - Returns: 呼び出し時点で権限が許可されていれば true
    @discardableResult
    public func requestPermission() -> Bool {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        let isAXTrusted = AXIsProcessTrustedWithOptions(options)
        return AccessibilityPermissionTrustEvaluator.isEffectiveTrusted(
            isAXTrusted: isAXTrusted,
            hasPostEventAccess: CGPreflightPostEventAccess()
        )
    }

    /// 権限状態の変化を OS 分散通知の即時購読と定期ポーリングの併用で監視する
    /// - Parameter onChange: 権限状態が変化した際に実行されるコールバック
    public func startMonitoring(onChange: @escaping (AccessibilityPermissionStatus) -> Void) {
        stopMonitoring()
        let initial = currentStatus()
        lastObservedStatus = initial
        onStatusChange = onChange

        // システム設定での権限変更・削除をポーリング間隔を待たずに即時検知するため分散通知を購読する
        let observer = notificationCenter.value.addObserver(
            forName: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAccessibilityAPIChangedNotification()
            }
        }
        let boxedObserver = UncheckedSendable(value: observer)

        let interval = pollingInterval
        let task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { break }
                self.evaluateAndNotifyIfChanged()
            }
        }
        monitoringStateLock.withLock { state in
            state.observer = boxedObserver
            state.monitorTask = task
        }
    }

    /// 権限状態の分散通知購読および定期監視を停止する
    public func stopMonitoring() {
        onStatusChange = nil

        let extracted = monitoringStateLock.withLock { state -> MonitoringStateBox in
            let current = state
            state = MonitoringStateBox()
            return current
        }
        extracted.monitorTask?.cancel()
        extracted.notificationRecheckTask?.cancel()
        if let observer = extracted.observer?.value {
            notificationCenter.value.removeObserver(observer)
        }
    }

    /// macOS の「システム設定 > プライバシーとセキュリティ > アクセシビリティ」画面を開く
    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// OS のアクセシビリティ権限変更通知を受信した際に即時確認および短時間遅延再確認を行う
    private func handleAccessibilityAPIChangedNotification() {
        evaluateAndNotifyIfChanged()

        // macOS の TCC 反映遅延や AXIsProcessTrusted の一時キャッシュを補完するため短時間後に再確認する
        let delays = recheckDelays
        guard !delays.isEmpty else { return }
        let recheckTask = Task { @MainActor [weak self] in
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { break }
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
        onStatusChange?(latest)
    }
}
