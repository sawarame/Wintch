import CoreGraphics
import Foundation
import os
import Testing
@testable import WintchCore

/// アクセシビリティ権限剥奪時の入力保護・即時退避・非ブロッキング分離を検証するテストスイート
@Suite("アクセシビリティ権限剥奪・入力保護テスト")
struct AccessibilityPermissionSafetyTests {
    /// 非同期条件が成立するまで共通ヘルパー `AsyncTestWaiter` を用いて安全に待機する
    /// - Parameter condition: 成立を待機する条件クロージャ
    /// - Returns: 待機完了時点で条件が成立している場合は true
    @MainActor
    private func waitUntil(
        condition: @MainActor () -> Bool
    ) async -> Bool {
        await AsyncTestWaiter.waitUntil(condition: condition)
        return condition()
    }

    // MARK: - Domain 純粋判定ロジック

    /// AXIsProcessTrusted の結果が権限状態へ正しく変換されることを検証する
    @Test("AccessibilityPermissionTrustEvaluator は AXIsProcessTrusted の結果を権限状態へ変換する")
    func mapsAXTrustToPermissionStatus() {
        #expect(AccessibilityPermissionTrustEvaluator.status(isAXTrusted: true) == .granted)
        #expect(AccessibilityPermissionTrustEvaluator.status(isAXTrusted: false) == .denied)
    }

    /// 権限変更通知の対処方針および再検証結果判定が仕様どおりであることを検証する
    @Test("権限変更通知時の退避判定と再検証結果判定が仕様どおりに動作する")
    func evaluatesNotificationDispositionAndRevalidationOutcome() {
        #expect(
            AccessibilityPermissionTrustEvaluator.dispositionForPermissionChangeNotification(isSessionActive: false)
                == .ignore
        )
        #expect(
            AccessibilityPermissionTrustEvaluator.dispositionForPermissionChangeNotification(isSessionActive: true)
                == .evacuateAndRevalidate
        )

        #expect(
            AccessibilityPermissionTrustEvaluator.evaluateRevalidation(isPermissionTrusted: true, didRestartEventTap: true)
                == .keepMonitoring
        )
        #expect(
            AccessibilityPermissionTrustEvaluator.evaluateRevalidation(isPermissionTrusted: false, didRestartEventTap: true)
                == .interruptMonitoring
        )
        #expect(
            AccessibilityPermissionTrustEvaluator.evaluateRevalidation(isPermissionTrusted: true, didRestartEventTap: false)
                == .interruptMonitoring
        )
        #expect(
            AccessibilityPermissionTrustEvaluator.evaluateRevalidation(isPermissionTrusted: false, didRestartEventTap: false)
                == .interruptMonitoring
        )
    }

    // MARK: - CGEventTap イベントマスクの最小化検証

    /// 同期ブロック型 CGEventTap のイベントマスクがキーボードのみに限定されマウスイベントを含まないことを検証する
    @Test("defaultTapEventMask はキーボード入力のみを含み左マウスイベントを完全に除外している")
    func defaultTapEventMaskExcludesMouseEvents() {
        let mask = HotKeyMonitorService.defaultTapEventMask

        #expect((mask & CGEventMask(1 << CGEventType.keyDown.rawValue)) != 0)
        #expect((mask & CGEventMask(1 << CGEventType.flagsChanged.rawValue)) != 0)

        #expect((mask & CGEventMask(1 << CGEventType.leftMouseDown.rawValue)) == 0)
        #expect((mask & CGEventMask(1 << CGEventType.leftMouseUp.rawValue)) == 0)
        #expect((mask & CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)) == 0)
        #expect((mask & CGEventMask(1 << CGEventType.rightMouseDown.rawValue)) == 0)
        #expect((mask & CGEventMask(1 << CGEventType.mouseMoved.rawValue)) == 0)
    }

    // MARK: - AccessibilityPermissionService 分散通知監視テスト

    /// OS 分散通知の受信時に 0ms で早漏確認してキャッシュ汚染せず、待機後の最新権限変化を確実に検知することを検証する
    @Test("AccessibilityPermissionService は権限変更通知直後の早漏確認を避けて TCC 更新後の権限変化を検知し停止後は反応しない")
    @MainActor
    func permissionServiceReactsImmediatelyAndOnDelayedRecheck() async {
        let center = NotificationCenter()
        let stateLock = OSAllocatedUnfairLock(initialState: (trusted: true, checkCount: 0))
        let service = AccessibilityPermissionService(
            trustProvider: {
                stateLock.withLock { state in
                    state.checkCount += 1
                    return state.trusted
                }
            },
            notificationCenter: center,
            pollingInterval: .seconds(60),
            recheckDelays: [.milliseconds(40), .milliseconds(80)]
        )

        var observedStatuses: [AccessibilityPermissionStatus] = []
        service.startMonitoring { status in
            observedStatuses.append(status)
        }
        defer { service.stopMonitoring() }

        let initialCheckCount = stateLock.withLock { $0.checkCount }

        // 1. 通知受信直後の 0ms 時点では AXIsProcessTrusted() を呼ばず（キャッシュ汚染防止）、
        //    直後に DB 更新が完了した結果を遅延確認で確実に取得する
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)
        #expect(stateLock.withLock { $0.checkCount } == initialCheckCount)

        // 通知から 10ms 後に tccd DB が Denied へ更新される状況を再現する
        try? await Task.sleep(for: .milliseconds(10))
        stateLock.withLock { $0.trusted = false }

        let didDetectDeny = await waitUntil { observedStatuses == [.denied] }
        #expect(didDetectDeny == true)

        // 2. 再許可時も通知直後はまだ Denied だが 10ms 後に Allowed となるレースで確実に .granted を検知する
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)
        try? await Task.sleep(for: .milliseconds(10))
        stateLock.withLock { $0.trusted = true }

        let didDetectGrant = await waitUntil { observedStatuses == [.denied, .granted] }
        #expect(didDetectGrant == true)

        // 3. stopMonitoring 後は通知を受けてもコールバックが発火しない
        service.stopMonitoring()
        stateLock.withLock { $0.trusted = false }
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(observedStatuses == [.denied, .granted])
    }

    // MARK: - HotKeyMonitorService 権限変更通知・即時退避・再検証テスト

    /// 権限削除通知を受信すると即座にタップを退避し、権限喪失確認後に再構築せず監視中断を通知することを検証する
    @Test("HotKeyMonitorService は権限変更通知受信時に即座にタップを退避し権限喪失時は監視中断を通知する")
    @MainActor
    func evacuatesImmediatelyAndInterruptsWhenPermissionRevoked() async {
        let center = NotificationCenter()
        let trustedFlag = OSAllocatedUnfairLock(initialState: true)
        let counters = OSAllocatedUnfairLock(initialState: (starts: 0, evacuations: 0))

        let service = HotKeyMonitorService(
            permissionTrustChecker: { trustedFlag.withLock { $0 } },
            notificationCenter: center,
            permissionRevalidationDelays: [.milliseconds(20), .milliseconds(40)],
            eventTapSessionStarter: {
                counters.withLock { $0.starts += 1 }
                return true
            },
            eventTapEvacuator: {
                counters.withLock { $0.evacuations += 1 }
            }
        )

        var interruptedCount = 0
        service.onMonitoringInterrupted = {
            interruptedCount += 1
        }

        #expect(service.startMonitoring() == true)
        #expect(counters.withLock { $0.starts } == 1)

        // システム設定から削除された状況を再現する
        trustedFlag.withLock { $0 = false }
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)

        // 通知受信直後にタップが即座に退避されていること
        #expect(counters.withLock { $0.evacuations } == 1)

        let didInterrupt = await waitUntil { interruptedCount == 1 }
        #expect(didInterrupt == true)
        // 権限喪失のためタップ再構築は試行されない
        #expect(counters.withLock { $0.starts } == 1)
    }

    /// AX キャッシュ遅延で trustChecker が一時的に true でも、新規タップ再構築が失敗すれば即座に監視中断となることを検証する
    @Test("権限キャッシュが残存していても新規タップ再構築に失敗した場合はピンポンせず監視中断する")
    @MainActor
    func interruptsWithoutPingPongWhenTapRestartFailsDespiteStaleTrust() async {
        let center = NotificationCenter()
        let counters = OSAllocatedUnfairLock(initialState: (starts: 0, evacuations: 0))

        let service = HotKeyMonitorService(
            permissionTrustChecker: { true },
            notificationCenter: center,
            permissionRevalidationDelays: [.milliseconds(15), .milliseconds(40)],
            eventTapSessionStarter: {
                let count = counters.withLock { state -> Int in
                    state.starts += 1
                    return state.starts
                }
                // 初回起動のみ成功し、権限削除後の再構築は OS 側（CGEvent.tapCreate == nil 相当）で失敗する
                return count == 1
            },
            eventTapEvacuator: {
                counters.withLock { $0.evacuations += 1 }
            }
        )

        var interruptedCount = 0
        service.onMonitoringInterrupted = {
            interruptedCount += 1
        }

        #expect(service.startMonitoring() == true)
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)

        let didInterrupt = await waitUntil { interruptedCount == 1 }
        #expect(didInterrupt == true)
        #expect(counters.withLock { $0.evacuations } == 1)
        #expect(counters.withLock { $0.starts } == 2)

        // 中断後に追加通知が来ても再起動・重複中断を行わない
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(interruptedCount == 1)
        #expect(counters.withLock { $0.starts } == 2)
    }

    /// 別アプリの権限変更等で Wintch 自身の権限が維持されている場合は即時退避後にシームレスに再構築して継続することを検証する
    @Test("権限変更通知後も実権限と再構築が有効な場合は監視中断せずシームレスに継続する")
    @MainActor
    func restoresMonitoringSeamlesslyWhenPermissionRemainsGranted() async {
        let center = NotificationCenter()
        let counters = OSAllocatedUnfairLock(initialState: (starts: 0, evacuations: 0))

        let service = HotKeyMonitorService(
            permissionTrustChecker: { true },
            notificationCenter: center,
            permissionRevalidationDelays: [.milliseconds(15), .milliseconds(30)],
            eventTapSessionStarter: {
                counters.withLock { $0.starts += 1 }
                return true
            },
            eventTapEvacuator: {
                counters.withLock { $0.evacuations += 1 }
            }
        )
        defer { service.stopMonitoring() }

        var interruptedCount = 0
        service.onMonitoringInterrupted = {
            interruptedCount += 1
        }

        #expect(service.startMonitoring() == true)
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)

        let didRestart = await waitUntil { counters.withLock { $0.starts } == 2 }
        #expect(didRestart == true)
        #expect(counters.withLock { $0.evacuations } == 1)

        // フォローアップ再確認完了後も監視中断は発火しない
        try? await Task.sleep(for: .milliseconds(60))
        #expect(interruptedCount == 0)
    }

    /// 初回再構築後に遅れて TCC 権限喪失が反映された場合も遅延再確認で確実に停止・中断通知することを検証する
    @Test("初回再構築直後に遅れて権限喪失が反映された場合も遅延再確認で監視中断する")
    @MainActor
    func interruptsOnFollowUpCheckWhenRevocationPropagatesLate() async {
        let center = NotificationCenter()
        let trustedFlag = OSAllocatedUnfairLock(initialState: true)
        let counters = OSAllocatedUnfairLock(initialState: (starts: 0, evacuations: 0))

        let service = HotKeyMonitorService(
            permissionTrustChecker: { trustedFlag.withLock { $0 } },
            notificationCenter: center,
            permissionRevalidationDelays: [.milliseconds(15), .milliseconds(150)],
            eventTapSessionStarter: {
                counters.withLock { $0.starts += 1 }
                return true
            },
            eventTapEvacuator: {
                counters.withLock { $0.evacuations += 1 }
            }
        )

        var interruptedCount = 0
        service.onMonitoringInterrupted = {
            interruptedCount += 1
        }

        #expect(service.startMonitoring() == true)
        center.post(name: AccessibilityPermissionTrustEvaluator.accessibilityAPIChangedNotificationName, object: nil)

        // 初回再構築が成功した直後に権限喪失が反映されるケースを模擬する
        let didRestart = await waitUntil { counters.withLock { $0.starts } == 2 }
        #expect(didRestart == true)
        trustedFlag.withLock { $0 = false }

        let didInterrupt = await waitUntil { interruptedCount == 1 }
        #expect(didInterrupt == true)
        #expect(counters.withLock { $0.evacuations } == 2)
    }

    // MARK: - AppCoordinator 権限許可直後の遅延リトライおよび設定画面同期テスト

    /// 権限許可直後に WindowServer の反映待ちで startMonitoring が一時失敗しても有限バックオフ再試行で自動復旧することを検証する
    @Test("AppCoordinator は権限許可直後の startMonitoring 一時失敗を有限バックオフ再試行で自動復旧する")
    @MainActor
    func coordinatorRetriesMonitoringStartAfterTransientGrantDelay() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        hotKeyMonitor.startMonitoringResult = false
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: MockWindowFrontPresenter(),
            monitoringStartRetryDelays: [.milliseconds(20), .milliseconds(30), .milliseconds(40)]
        )

        coordinator.start()
        #expect(coordinator.permissionStatus == .denied)

        // 権限が許可された直後は一時的に CGEvent.tapCreate が失敗し、少し遅れて成功する状況を再現する
        permissionService.simulateStatusChange(.granted)
        #expect(coordinator.permissionStatus == .denied)
        #expect(coordinator.isPermissionGuidePresented == true)

        hotKeyMonitor.startMonitoringResult = true
        let didRecover = await waitUntil {
            coordinator.permissionStatus == .granted && hotKeyMonitor.isMonitoring
        }
        #expect(didRecover == true)
        #expect(coordinator.isPermissionGuidePresented == false)
        #expect(coordinator.settingsViewModel.permissionStatus == .granted)
        #expect(windowService.startObservingCallCount == 1)
    }

    /// 設定画面で権限再確認を行った際、コーディネーター側が未許可のまま実権限が許可済みなら同期的に監視再開することを検証する
    @Test("設定画面の権限再確認で許可済みを検知するとコーディネーター側も監視再開へ同期する")
    @MainActor
    func settingsRefreshSynchronizesGrantedStateToCoordinator() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        hotKeyMonitor.startMonitoringResult = false
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: MockWindowFrontPresenter(),
            monitoringStartRetryDelays: []
        )

        coordinator.start()
        #expect(coordinator.permissionStatus == .denied)
        #expect(hotKeyMonitor.isMonitoring == false)

        // WindowServer 側の準備完了後に設定画面の refreshStatus を呼ぶと、コーディネーター側も許可済み・監視稼働へ同期される
        hotKeyMonitor.startMonitoringResult = true
        coordinator.settingsViewModel.refreshStatus()

        #expect(coordinator.permissionStatus == .granted)
        #expect(coordinator.settingsViewModel.permissionStatus == .granted)
        #expect(coordinator.isPermissionGuidePresented == false)
        #expect(hotKeyMonitor.isMonitoring == true)
        #expect(windowService.startObservingCallCount == 1)
    }
}
