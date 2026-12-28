import AppKit
import Foundation
import Testing
@testable import WintchCore

/// 検索ランチャー起動中における表示形式・ステージマネージャ表示位置の変更抑止（次回起動時反映）および
/// 閉鎖後キャッシュ破棄・その他設定即時反映の整合性を検証するテスト群
@Suite("LauncherDeferredAppearanceSettingsTests")
struct LauncherDeferredAppearanceSettingsTests {
    /// 検索ランチャー表示中に表示形式を変更しても現在表示中のパネル設定・配置・外枠・キャプチャ状態が変わらず、
    /// パネル閉鎖後の次回起動時に最新の表示形式が反映されることを検証する
    @Test("検索ランチャー表示中の表示形式変更は即時反映されず次回起動時から反映される")
    @MainActor
    func launcherDisplayStyleChangeIsDeferredUntilNextPresentation() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 101,
                pid: 10,
                applicationName: "Safari",
                title: "Home",
                isOnScreen: true,
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 102,
                pid: 20,
                applicationName: "Xcode",
                title: "Wintch",
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .list,
            normalPanelPresentationDelay: .zero
        )

        var layoutUpdateCount = 0
        viewModel.onSearchResultsUpdated = {
            layoutUpdateCount += 1
        }

        // 1. リスト型で検索ランチャーを起動する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(viewModel.panelVerticalPlacement == .upperAnchored)
        #expect(viewModel.panelCornerRadius == SwitcherPanelLayout.standardPanelCornerRadius)
        #expect(viewModel.isCaptureActiveForCurrentMode == false)

        // 2. 表示中にキャプチャ表示型・ステージマネージャ型へ連続変更しても表示中セッションはリスト型のまま維持される
        viewModel.updateLauncherDisplayStyle(.capture)
        viewModel.updateLauncherDisplayStyle(.stageManager)
        try? await Task.sleep(for: .milliseconds(30))

        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(viewModel.panelVerticalPlacement == .upperAnchored)
        #expect(viewModel.panelCornerRadius == SwitcherPanelLayout.standardPanelCornerRadius)
        #expect(viewModel.isCaptureActiveForCurrentMode == false)
        #expect(layoutUpdateCount == 0)
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // 3. パネルを閉じた時点で最新設定（ステージマネージャ型）が同期され、次回起動時に正しく反映される
        viewModel.cancel(reason: .cancelled)
        #expect(viewModel.mode == .inactive)
        #expect(viewModel.launcherDisplayStyle == .stageManager)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.launcherDisplayStyle == .stageManager)
        #expect(viewModel.panelVerticalPlacement == .leftUpperAnchored)
        #expect(viewModel.panelCornerRadius == 0)
        #expect(viewModel.isCaptureActiveForCurrentMode == true)
        #expect(screenRecordingService.currentStatusCallCount >= 1)

        // 4. ステージマネージャ型表示中にキャプチャ表示型→リスト型へ変更しても表示中はステージマネージャ型を維持する
        viewModel.updateLauncherDisplayStyle(.capture)
        viewModel.updateLauncherDisplayStyle(.list)
        #expect(viewModel.launcherDisplayStyle == .stageManager)
        #expect(viewModel.panelVerticalPlacement == .leftUpperAnchored)
        #expect(viewModel.panelCornerRadius == 0)
        #expect(viewModel.isCaptureActiveForCurrentMode == true)

        // 5. 再起動するとリスト型および標準パネル配置・角丸に戻る
        viewModel.cancel(reason: .cancelled)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(viewModel.panelVerticalPlacement == .upperAnchored)
        #expect(viewModel.panelCornerRadius == SwitcherPanelLayout.standardPanelCornerRadius)
        #expect(viewModel.isCaptureActiveForCurrentMode == false)
        viewModel.cancel(reason: .cancelled)
    }

    /// 検索ランチャー（ステージマネージャ型）表示中に表示位置（左／右／上／下）を変更しても
    /// 現在表示中の配置位置・スクロール状態が変わらず、次回起動時から反映されることを検証する
    @Test("ステージマネージャ型ランチャー表示中の表示位置変更はスクロール状態を壊さず次回起動時に反映される")
    @MainActor
    func launcherStageManagerPositionChangeIsDeferredAndPreservesScrollMetrics() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 201,
                pid: 10,
                applicationName: "Safari",
                title: "Doc",
                isOnScreen: true,
                lastActivatedAt: now
            )
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .list,
            launcherDisplayStyle: .stageManager,
            launcherStageManagerPosition: .left,
            normalPanelPresentationDelay: .zero
        )

        var layoutUpdateCount = 0
        viewModel.onSearchResultsUpdated = {
            layoutUpdateCount += 1
        }

        // 左配置で起動し、スクロール位置・計測値を進めた状態を作る
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateStageManagerLauncherScrollOriginY(-120)
        viewModel.updateStageManagerLauncherViewportHeight(460)
        viewModel.updateStageManagerLauncherPanelHeight(600)
        #expect(viewModel.activeStageManagerPosition == .left)
        #expect(viewModel.panelVerticalPlacement == .leftUpperAnchored)

        // 表示中に右→上→下へ変更しても、表示中セッションの配置位置およびスクロール状態は一切変わらない
        viewModel.updateLauncherStageManagerPosition(.right)
        viewModel.updateLauncherStageManagerPosition(.top)
        viewModel.updateLauncherStageManagerPosition(.bottom)

        #expect(viewModel.launcherStageManagerPosition == .left)
        #expect(viewModel.activeStageManagerPosition == .left)
        #expect(viewModel.panelVerticalPlacement == .leftUpperAnchored)
        #expect(viewModel.stageManagerLauncherScrollOriginY == -120)
        #expect(viewModel.stageManagerLauncherViewportHeight == 460)
        #expect(viewModel.stageManagerLauncherPanelHeight == 600)
        #expect(layoutUpdateCount == 0)

        // 閉鎖後に最新配置（下端）へ同期され、次回起動時に下端アンカーで表示される
        viewModel.cancel(reason: .cancelled)
        #expect(viewModel.launcherStageManagerPosition == .bottom)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.launcherStageManagerPosition == .bottom)
        #expect(viewModel.activeStageManagerPosition == .bottom)
        #expect(viewModel.panelVerticalPlacement == .bottomCentered)
        viewModel.cancel(reason: .cancelled)
    }

    /// 検索ランチャー表示中に設定画面またはメニューバーから変更しても、
    /// 設定ストア永続化・設定画面・メニューバー選択状態は即座に最新値へ同期されつつ、
    /// 表示中パネルのみセッション固定されることを検証する
    @Test("ランチャー表示中の変更でも設定画面・メニューバー・PreferencesStore は即時同期される")
    @MainActor
    func coordinatorSettingsAndMenuBarSyncImmediatelyWhileLauncherSessionStaysFixed() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 301,
                pid: 10,
                applicationName: "Terminal",
                title: "zsh",
                isOnScreen: true,
                lastActivatedAt: now
            )
        ]
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .list
        store.storedLauncherDisplayStyle = .stageManager
        store.storedLauncherStageManagerPosition = .left

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            notificationBadgeProvider: MockAppNotificationBadgeProvider()
        )
        let menuBarView = MenuBarContentView(coordinator: coordinator)

        // ステージマネージャ型（左配置）で検索ランチャーを起動する
        coordinator.switcherViewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(coordinator.switcherViewModel.mode == .launcher)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .stageManager)
        #expect(coordinator.switcherViewModel.launcherStageManagerPosition == .left)

        // メニューバーから表示位置を下端へ変更しても、ストア・設定画面・メニューバーは即同期、表示中パネルは左配置維持
        menuBarView.launcherStageManagerPositionBinding.wrappedValue = .bottom
        #expect(store.storedLauncherStageManagerPosition == .bottom)
        #expect(coordinator.settingsViewModel.launcherStageManagerPosition == .bottom)
        #expect(coordinator.launcherStageManagerPosition == .bottom)
        #expect(menuBarView.launcherStageManagerPositionBinding.wrappedValue == .bottom)
        #expect(coordinator.switcherViewModel.launcherStageManagerPosition == .left)
        #expect(coordinator.switcherViewModel.activeStageManagerPosition == .left)

        // 設定画面から表示形式をリスト型へ変更しても、ストア・設定画面・メニューバーは即同期、表示中パネルはステージマネージャ型維持
        coordinator.settingsViewModel.updateLauncherDisplayStyle(.list)
        #expect(store.storedLauncherDisplayStyle == .list)
        #expect(coordinator.settingsViewModel.launcherDisplayStyle == .list)
        #expect(coordinator.launcherDisplayStyle == .list)
        #expect(menuBarView.launcherDisplayStyleBinding.wrappedValue == .list)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .stageManager)
        #expect(coordinator.switcherViewModel.panelCornerRadius == 0)

        // パネルを閉じて再起動すると最新の表示形式（リスト型）および表示位置（下端）が反映される
        coordinator.switcherViewModel.cancel(reason: .cancelled)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.launcherStageManagerPosition == .bottom)

        coordinator.switcherViewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.panelVerticalPlacement == .upperAnchored)
        #expect(coordinator.switcherViewModel.panelCornerRadius == SwitcherPanelLayout.standardPanelCornerRadius)
        coordinator.switcherViewModel.cancel(reason: .cancelled)
    }

    /// キャプチャ使用形式の検索ランチャー表示中にリスト型へ変更した場合、
    /// 表示中はキャッシュを維持し、閉鎖後にキャッシュ破棄・以降のフォーカス遷移キャプチャ抑止が行われることを検証する
    @Test("キャプチャ使用ランチャー表示中にリスト型へ変更すると閉鎖後にキャッシュが破棄され以降の自動キャプチャも停止する")
    @MainActor
    func captureCacheIsClearedAfterDismissWhenLauncherSwitchedToListDuringPresentation() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 401,
                pid: 10,
                applicationName: "Safari",
                title: "Page",
                isOnScreen: true,
                lastActivatedAt: now
            )
        ]
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()
        let cachedImage = NSImage(size: NSSize(width: 40, height: 24))
        captureService.stubbedAsyncThumbnails[401] = cachedImage

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            focusCaptureDebounceDuration: .milliseconds(20),
            normalPanelPresentationDelay: .zero
        )

        // 1. キャプチャ表示型ランチャーを起動してサムネイルを取得する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        for _ in 0..<80 where viewModel.capturedThumbnails[401] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(viewModel.capturedThumbnails[401] === cachedImage)
        #expect(captureService.clearCacheCallCount == 0)

        // 2. 表示中にリスト型へ変更しても、表示中はサムネイルとキャッシュを維持する
        viewModel.updateLauncherDisplayStyle(.list)
        #expect(viewModel.launcherDisplayStyle == .capture)
        #expect(viewModel.isCaptureActiveForCurrentMode == true)
        #expect(viewModel.capturedThumbnails[401] === cachedImage)
        #expect(captureService.clearCacheCallCount == 0)

        // 3. パネル閉鎖直後に最新設定が同期され、一時キャプチャキャッシュが確実に破棄される
        viewModel.cancel(reason: .cancelled)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(viewModel.usesCaptureDisplayStyle == false)
        #expect(captureService.clearCacheCallCount == 1)

        // 4. 閉鎖後にフォーカス遷移通知が届いてもバックグラウンドキャプチャは一切実行されない
        let requestCountAfterDismiss = captureService.capturedRequestWindowIDs.count
        windowService.simulateActiveWindowChanged(previousCGWindowID: 401, currentCGWindowID: 402)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.count == requestCountAfterDismiss)
    }

    /// キャプチャ使用形式の検索ランチャー表示中にリスト型へ変更したあと、
    /// 閉鎖前にキャプチャ使用形式へ戻した場合は閉鎖後にキャッシュが破棄されないこと、
    /// また通常・ランチャー双方キャプチャから表示中に双方非キャプチャへ変更した場合は閉鎖後にキャッシュ破棄されることを検証する
    @Test("ランチャー表示中の設定往復および通常側との併用非キャプチャ切替でキャッシュ破棄タイミングが整合する")
    @MainActor
    func captureCacheCleanupFollowsFinalConfiguredStateAfterLauncherDismiss() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 501,
                pid: 10,
                applicationName: "Xcode",
                title: "Main",
                isOnScreen: true,
                lastActivatedAt: now
            )
        ]
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()
        let cachedImage = NSImage(size: NSSize(width: 40, height: 24))
        captureService.stubbedAsyncThumbnails[501] = cachedImage

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            normalPanelPresentationDelay: .zero
        )

        // ケース 1: .capture 表示中に .list → .stageManager へ戻してから閉じた場合はキャッシュを維持する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        for _ in 0..<80 where viewModel.capturedThumbnails[501] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        viewModel.updateLauncherDisplayStyle(.list)
        viewModel.updateLauncherDisplayStyle(.stageManager)
        viewModel.cancel(reason: .cancelled)
        #expect(viewModel.launcherDisplayStyle == .stageManager)
        #expect(captureService.clearCacheCallCount == 0)

        // ケース 2: 通常も .capture の状態からランチャー表示中にランチャー→通常の順で双方非キャプチャへ変更した場合、
        // 表示中はランチャーのサムネイルとキャッシュを維持し、閉鎖後に確実に破棄する
        viewModel.updateNormalDisplayStyle(.capture)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        for _ in 0..<80 where viewModel.capturedThumbnails[501] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        viewModel.updateLauncherDisplayStyle(.list)
        viewModel.updateNormalDisplayStyle(.list)
        #expect(viewModel.isCaptureActiveForCurrentMode == true)
        #expect(viewModel.capturedThumbnails[501] === cachedImage)
        #expect(captureService.clearCacheCallCount == 0)

        viewModel.cancel(reason: .cancelled)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(viewModel.usesCaptureDisplayStyle == false)
        #expect(captureService.clearCacheCallCount == 1)
    }

    /// キャプチャ使用形式の検索ランチャー表示中にリスト型へ変更し、別スペースのウィンドウを確定した場合、
    /// 元ウィンドウのキャプチャ待機完了を妨げずに切り替えたうえで、完了後に一時キャプチャキャッシュを確実に破棄することを検証する
    @Test("別スペース切替直前の元ウィンドウキャプチャ待機完了後に遅延キャッシュ破棄が確実に実行される")
    @MainActor
    func captureCacheIsClearedAfterPendingSourceWindowActivationCompletes() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 601,
                pid: 10,
                applicationName: "Editor",
                title: "CurrentSpace",
                isOnScreen: true,
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 602,
                pid: 20,
                applicationName: "Browser",
                title: "OtherSpace",
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        var captureGate: CheckedContinuation<Void, Never>?
        captureService.captureWithAttemptHandler = { ids, onCaptured, onAttemptFinished in
            if ids.contains(601) {
                await withCheckedContinuation { continuation in
                    captureGate = continuation
                }
                if !Task.isCancelled {
                    onCaptured(601, NSImage(size: NSSize(width: 24, height: 16)))
                    onAttemptFinished?(601)
                }
            }
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            isLauncherGroupedByApp: false,
            sourceCaptureWaitTimeout: .milliseconds(200),
            focusCaptureDebounceDuration: .milliseconds(20),
            normalPanelPresentationDelay: .zero
        )

        // 1. ランチャーを起動して元ウィンドウキャプチャが進行中になるのを待つ
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        for _ in 0..<80 where captureGate == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureGate != nil)

        // 2. 表示中にランチャー設定をリスト型へ変更してから、別スペースのウィンドウ（w2）を選択・確定する
        viewModel.updateLauncherDisplayStyle(.list)
        viewModel.moveSelection(.down)
        viewModel.confirmSelection()

        // 待機中はまだアクティブ化されず、元ウィンドウキャプチャも途中破棄されない
        #expect(viewModel.mode == .inactive)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(windowService.activatedWindows.isEmpty)
        #expect(captureService.clearCacheCallCount == 0)

        // 3. 元ウィンドウキャプチャ待機を完了させると、切り替え確定とともに一時キャッシュが確実に破棄される
        captureGate?.resume()
        for _ in 0..<80 where windowService.activatedWindows.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])
        #expect(captureService.clearCacheCallCount == 1)

        // 4. 以降のフォーカス遷移でもバックグラウンドキャプチャは実行されない
        let requestsAfterActivation = captureService.capturedRequestWindowIDs.count
        windowService.simulateActiveWindowChanged(previousCGWindowID: 601, currentCGWindowID: 602)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.count == requestsAfterActivation)
    }

    /// 検索ランチャー表示中のグルーピング ON/OFF・タイトル省略位置・通知バッジ・表示言語は従来どおり即時反映され、
    /// またランチャー非表示時の表示形式・表示位置変更も従来どおり即時反映されることを検証する
    @Test("ランチャー表示中のその他設定即時反映および非表示時の設定即時反映が維持される")
    @MainActor
    func otherSettingsImmediateUpdateAndInactiveLauncherImmediateUpdateRemainIntact() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 701,
                pid: 10,
                bundleIdentifier: "com.example.a",
                applicationName: "AppA",
                title: "One",
                isOnScreen: true,
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 702,
                pid: 20,
                bundleIdentifier: "com.example.b",
                applicationName: "AppB",
                title: "Two",
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-10)
            ),
            RawWindowCandidate(
                id: "w3",
                cgWindowID: 703,
                pid: 10,
                bundleIdentifier: "com.example.a",
                applicationName: "AppA",
                title: "Three",
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-20)
            )
        ]
        let captureService = MockWindowCaptureService()
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            launcherStageManagerPosition: .left,
            isLauncherGroupedByApp: true,
            windowTitleTruncationMode: .middle,
            isShowNotificationBadgesEnabled: true,
            resolvedLanguage: .japanese,
            normalPanelPresentationDelay: .zero
        )

        // 1. ランチャー表示中にグルーピング・タイトル省略位置・通知バッジ・表示言語を変更すると即時反映される
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.displayedGroups.count == 2)

        viewModel.updateLauncherGrouping(false)
        #expect(viewModel.isLauncherGroupedByApp == false)
        #expect(viewModel.displayedGroups.isEmpty)
        #expect(viewModel.displayedResults.map(\.entry.id) == ["w1", "w2", "w3"])

        viewModel.updateWindowTitleTruncationMode(.tail)
        #expect(viewModel.windowTitleTruncationMode == .tail)

        viewModel.updateShowNotificationBadges(false)
        #expect(viewModel.isShowNotificationBadgesEnabled == false)

        viewModel.updateLanguage(.english)
        #expect(viewModel.resolvedLanguage == .english)

        // 2. パネル閉鎖後（非表示時）に表示形式・表示位置を変更すると即時反映され、双方非キャプチャで即キャッシュ破棄される
        viewModel.cancel(reason: .cancelled)
        viewModel.updateLauncherStageManagerPosition(.right)
        #expect(viewModel.launcherStageManagerPosition == .right)

        let clearCountBefore = captureService.clearCacheCallCount
        viewModel.updateLauncherDisplayStyle(.list)
        #expect(viewModel.launcherDisplayStyle == .list)
        #expect(captureService.clearCacheCallCount == clearCountBefore + 1)
    }
}
