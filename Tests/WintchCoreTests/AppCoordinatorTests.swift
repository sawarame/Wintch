import AppKit
import SwiftUI
import Testing
@testable import WintchCore

/// AppCoordinator の権限状態遷移および監視中断時の安全停止を検証するテストスイート
@Suite("AppCoordinator テスト")
struct AppCoordinatorTests {
    /// 監視中断（tapDisabledByUserInput や権限剥奪検知）時に全監視を停止し未許可状態へ遷移することを検証する
    @Test("監視中断通知を受けると監視を停止し権限誘導状態へ遷移する")
    @MainActor
    func monitoringInterruptedTransitionsToDeniedState() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService()
        )

        coordinator.start()
        #expect(coordinator.permissionStatus == .granted)
        #expect(hotKeyMonitor.isMonitoring == true)
        #expect(windowService.startObservingCallCount == 1)

        // 権限サービスがキャッシュにより .granted を返したままでも、監視中断通知で確実に .denied へ遷移する
        hotKeyMonitor.simulateMonitoringInterrupted()

        #expect(coordinator.permissionStatus == .denied)
        #expect(coordinator.isPermissionGuidePresented == true)
        #expect(coordinator.settingsViewModel.permissionStatus == .denied)
        #expect(coordinator.permissionGuideViewModel.status == .denied)
        #expect(hotKeyMonitor.isMonitoring == false)
        #expect(windowService.stopObservingCallCount == 1)
    }

    /// ホットキー監視の開始に失敗した場合に .granted へ遷移せず安全に .denied に留まることを検証する
    @Test("startMonitoring 失敗時は権限許可扱いとせず未許可状態を維持する")
    @MainActor
    func startMonitoringFailureKeepsDeniedState() {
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
            installedAppService: MockInstalledAppService()
        )

        coordinator.start()

        #expect(coordinator.permissionStatus == .denied)
        #expect(coordinator.isPermissionGuidePresented == true)
        #expect(coordinator.settingsViewModel.permissionStatus == .denied)
        #expect(coordinator.permissionGuideViewModel.status == .denied)
        #expect(hotKeyMonitor.isMonitoring == false)
        #expect(windowService.startObservingCallCount == 0)
    }

    /// 権限剥奪後に再付与された場合、監視と誘導画面状態が正常に復帰することを検証する
    @Test("権限の剥奪から再許可への状態遷移で監視が停止・再開される")
    @MainActor
    func permissionRevocationAndRegrantLifecycle() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService()
        )

        coordinator.start()
        #expect(coordinator.permissionStatus == .granted)
        #expect(hotKeyMonitor.isMonitoring == true)

        permissionService.simulateStatusChange(.denied)
        #expect(coordinator.permissionStatus == .denied)
        #expect(coordinator.isPermissionGuidePresented == true)
        #expect(hotKeyMonitor.isMonitoring == false)
        #expect(windowService.stopObservingCallCount == 1)

        permissionService.simulateStatusChange(.granted)
        #expect(coordinator.permissionStatus == .granted)
        #expect(coordinator.isPermissionGuidePresented == false)
        #expect(hotKeyMonitor.isMonitoring == true)
        #expect(windowService.startObservingCallCount == 2)
    }

    /// 設定画面で表示形式を切り替えた際に SwitcherViewModel へ即座に同期され、
    /// リスト型復帰時にキャプチャキャッシュもクリアされることを検証する
    @Test("表示形式の変更が SettingsViewModel から SwitcherViewModel へ即時反映されリスト復帰でキャッシュ消去される")
    @MainActor
    func displayStyleSyncsBetweenSettingsAndSwitcher() {
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .capture
        let screenRecordingService = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalPanelPresentationDelay: .zero
        )

        coordinator.start()
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .capture)
        #expect(coordinator.settingsViewModel.normalDisplayStyle == .capture)

        // リスト型へ切り替えると即座に反映され、キャッシュ全消去が呼ばれる
        coordinator.settingsViewModel.updateNormalDisplayStyle(.list)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .list)
        #expect(captureService.clearCacheCallCount == 1)

        // 再びキャプチャ表示型へ切り替えると即座に反映される
        coordinator.settingsViewModel.updateNormalDisplayStyle(.capture)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .capture)
        #expect(coordinator.normalDisplayStyle == .capture)

        // アイコン型へ切り替えた場合も即座に反映され、キャプチャキャッシュが全消去される
        coordinator.settingsViewModel.updateNormalDisplayStyle(.icon)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .icon)
        #expect(coordinator.normalDisplayStyle == .icon)
        #expect(captureService.clearCacheCallCount == 2)
    }

    /// メニューバー相当の共有経路（AppCoordinator.updateNormalDisplayStyle）からの切り替えで
    /// 永続化・SettingsViewModel・SwitcherViewModel への双方向同期およびキャッシュ破棄が行われ、
    /// 権限未許可時も設定画面や権限ダイアログを開かないことを検証する
    @Test("コーディネーター経由の表示形式切り替えが永続化・双方向同期・キャッシュ破棄され権限ダイアログを開かない")
    @MainActor
    func coordinatorDisplayStyleUpdateSyncsPersistsClearsCacheWithoutPrompting() {
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .list
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 101,
                pid: 10,
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: Date()
            )
        ]
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()
        let presenter = MockWindowFrontPresenter()

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: permissionService,
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            windowFrontPresenter: presenter,
            normalPanelPresentationDelay: .zero
        )

        coordinator.start()
        #expect(coordinator.normalDisplayStyle == .list)
        #expect(coordinator.settingsViewModel.normalDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .list)

        // 画面収録権限が未許可の状態でキャプチャ表示型へ切り替えても、設定画面や OS 権限ダイアログは開かない
        coordinator.updateNormalDisplayStyle(.capture)
        #expect(coordinator.normalDisplayStyle == .capture)
        #expect(coordinator.settingsViewModel.normalDisplayStyle == .capture)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .capture)
        #expect(store.storedNormalDisplayStyle == .capture)
        #expect(store.saveNormalDisplayStyleCallCount == 1)
        #expect(coordinator.settingsViewModel.screenRecordingStatus == .denied)
        #expect(screenRecordingService.requestPermissionCallCount == 0)
        #expect(screenRecordingService.openSystemSettingsCallCount == 0)
        #expect(presenter.presentedWindows.isEmpty)

        // 権限許可状態で通常スイッチャーを起動してサムネイルを保持させた状態でリスト型へ戻す
        screenRecordingService.stubbedStatus = .granted
        captureService.cachedThumbnails[101] = NSImage(size: NSSize(width: 64, height: 64))
        let clearCountBeforeList = captureService.clearCacheCallCount
        coordinator.switcherViewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(coordinator.switcherViewModel.capturedThumbnails[101] != nil)

        coordinator.updateNormalDisplayStyle(.list)
        #expect(coordinator.normalDisplayStyle == .list)
        #expect(coordinator.settingsViewModel.normalDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .list)
        #expect(store.storedNormalDisplayStyle == .list)
        #expect(store.saveNormalDisplayStyleCallCount == 2)
        #expect(coordinator.switcherViewModel.capturedThumbnails.isEmpty)
        #expect(captureService.cachedThumbnails.isEmpty)
        #expect(captureService.clearCacheCallCount == clearCountBeforeList + 1)

        // 後続テストや他テストへの影響を防ぐためパネルを閉じておく
        coordinator.switcherViewModel.cancel()

        // 設定画面側（SettingsViewModel）から変更した場合もコーディネーター参照値に即時反映される
        coordinator.settingsViewModel.updateNormalDisplayStyle(.capture)
        #expect(coordinator.normalDisplayStyle == .capture)
        #expect(coordinator.switcherViewModel.normalDisplayStyle == .capture)
    }

    /// 検索ランチャー表示形式のコーディネーター経由切り替え・永続化・双方向同期、
    /// および通常／ランチャー双方のキャプチャ状態に応じたキャッシュ保持・全破棄を検証する
    @Test("ランチャー表示形式の個別同期と通常・ランチャー双方非キャプチャ時のみのキャッシュ全破棄を検証する")
    @MainActor
    func coordinatorLauncherDisplayStyleSyncAndSharedCacheLifecycle() {
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .list
        store.storedLauncherDisplayStyle = .list
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 201,
                pid: 10,
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: Date()
            )
        ]
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()
        let presenter = MockWindowFrontPresenter()

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            windowFrontPresenter: presenter,
            normalPanelPresentationDelay: .zero
        )

        coordinator.start()
        #expect(coordinator.normalDisplayStyle == .list)
        #expect(coordinator.launcherDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .list)

        // 画面収録権限未許可でランチャーをキャプチャ表示型へ切り替えても設定画面や OS 権限ダイアログは開かない
        coordinator.updateLauncherDisplayStyle(.capture)
        #expect(coordinator.launcherDisplayStyle == .capture)
        #expect(coordinator.settingsViewModel.launcherDisplayStyle == .capture)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .capture)
        #expect(store.storedLauncherDisplayStyle == .capture)
        #expect(store.saveLauncherDisplayStyleCallCount == 1)
        #expect(screenRecordingService.requestPermissionCallCount == 0)
        #expect(screenRecordingService.openSystemSettingsCallCount == 0)
        #expect(presenter.presentedWindows.isEmpty)

        // 両方をキャプチャ表示型にし、ランチャー起動でサムネイルキャッシュを保持させた状態を作る
        screenRecordingService.stubbedStatus = .granted
        coordinator.updateNormalDisplayStyle(.capture)
        captureService.cachedThumbnails[201] = NSImage(size: NSSize(width: 80, height: 50))
        coordinator.switcherViewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(coordinator.switcherViewModel.capturedThumbnails[201] != nil)
        coordinator.switcherViewModel.cancel()

        // 通常側のみリスト型へ戻してもランチャー側がキャプチャ表示型のため共有キャッシュは維持される
        let clearCountBeforeNormalRevert = captureService.clearCacheCallCount
        coordinator.updateNormalDisplayStyle(.list)
        #expect(coordinator.normalDisplayStyle == .list)
        #expect(coordinator.launcherDisplayStyle == .capture)
        #expect(captureService.clearCacheCallCount == clearCountBeforeNormalRevert)
        #expect(captureService.cachedThumbnails[201] != nil)

        // ランチャー側もリスト型へ戻すと双方が非キャプチャとなり即座にキャッシュが全破棄される
        coordinator.updateLauncherDisplayStyle(.list)
        #expect(coordinator.launcherDisplayStyle == .list)
        #expect(coordinator.switcherViewModel.launcherDisplayStyle == .list)
        #expect(store.storedLauncherDisplayStyle == .list)
        #expect(store.saveLauncherDisplayStyleCallCount == 2)
        #expect(captureService.clearCacheCallCount == clearCountBeforeNormalRevert + 1)
        #expect(captureService.cachedThumbnails.isEmpty)
    }

    /// 開発版と配布版それぞれの AppIdentity が AppCoordinator に正しく保持されることを検証する
    @Test("注入された開発版および配布版の AppIdentity を保持する")
    @MainActor
    func retainsInjectedAppIdentity() {
        let devIdentity = AppIdentity(infoDictionary: [
            "CFBundleDisplayName": "Wintch_dev",
            "CFBundleIdentifier": "dev.wintch.Wintch.dev"
        ])
        let releaseIdentity = AppIdentity(infoDictionary: [
            "CFBundleDisplayName": "Wintch",
            "CFBundleIdentifier": "dev.wintch.Wintch"
        ])

        let devCoordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            appIdentity: devIdentity
        )
        #expect(devCoordinator.appIdentity.displayName == "Wintch_dev")
        #expect(devCoordinator.appIdentity.isDevelopment == true)
        #expect(devCoordinator.appIdentity.settingsWindowTitle == "Wintch_dev 設定")

        let releaseCoordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            appIdentity: releaseIdentity
        )
        #expect(releaseCoordinator.appIdentity.displayName == "Wintch")
        #expect(releaseCoordinator.appIdentity.isDevelopment == false)
        #expect(releaseCoordinator.appIdentity.settingsWindowTitle == "Wintch 設定")
    }

    /// メニューバーからの設定画面表示が WindowFrontPresenting を通じて OS 標準の分割ウィンドウ・一体型タイトルバー構成で実行され、
    /// リサイズ制約・タイトル即時同期・再オープン時の同一ウィンドウおよび前回選択メニュー保持が機能することを検証する
    @Test("openSettings は OS 標準の分割ウィンドウ構成で設定画面を最前面表示しサイズ制約・タイトル同期・選択メニューを維持する")
    @MainActor
    func openSettingsDelegatesToWindowFrontPresenterAndRetainsSelectedTab() {
        let presenter = MockWindowFrontPresenter()
        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: presenter
        )

        #expect(coordinator.settingsViewModel.selectedTab == .general)

        coordinator.openSettings()
        #expect(presenter.presentedWindows.count == 1)
        let firstSettingsWindow = presenter.presentedWindows[0]
        #expect(firstSettingsWindow.title == SettingsTab.general.title(in: coordinator.resolvedLanguage))
        #expect(firstSettingsWindow.isReleasedWhenClosed == false)

        // OS 標準の分割ウィンドウ・一体型タイトルバーおよび閉じる／最小化／リサイズ操作が構成されていること
        #expect(firstSettingsWindow.styleMask.contains(.titled))
        #expect(firstSettingsWindow.styleMask.contains(.closable))
        #expect(firstSettingsWindow.styleMask.contains(.miniaturizable))
        #expect(firstSettingsWindow.styleMask.contains(.resizable))
        #expect(firstSettingsWindow.styleMask.contains(.fullSizeContentView))
        #expect(firstSettingsWindow.toolbarStyle == .unified)
        #expect(firstSettingsWindow.titlebarAppearsTransparent == true)
        #expect(firstSettingsWindow.titlebarSeparatorStyle == .none)
        #expect(firstSettingsWindow.toolbar != nil)
        #expect(SettingsSplitViewController.sidebarTrackingSeparatorIdentifier == .sidebarTrackingSeparator)
        let toolbarItemIdentifiers = firstSettingsWindow.toolbar?.items.map(\.itemIdentifier) ?? []
        #expect(toolbarItemIdentifiers.contains(SettingsSplitViewController.sidebarTrackingSeparatorIdentifier))
        #expect(!toolbarItemIdentifiers.contains(.toggleSidebar))

        // 左サイドバーが常時表示（折りたたみ不可）・固定幅 170pt・フルハイト構成であること
        let splitViewController = firstSettingsWindow.contentViewController as? SettingsSplitViewController
        #expect(splitViewController != nil)
        #expect(splitViewController?.sidebarSplitViewItem.canCollapse == false)
        #expect(splitViewController?.sidebarSplitViewItem.minimumThickness == SettingsView.sidebarWidth)
        #expect(splitViewController?.sidebarSplitViewItem.maximumThickness == SettingsView.sidebarWidth)
        #expect(splitViewController?.sidebarSplitViewItem.allowsFullHeightLayout == true)
        #expect(splitViewController?.detailSplitViewItem.canCollapse == false)
        #expect(splitViewController?.detailSplitViewItem.allowsFullHeightLayout == true)
        #expect(splitViewController?.detailHeaderBackgroundView.material == .titlebar)
        #expect(splitViewController?.detailHeaderBackgroundView.blendingMode == .withinWindow)
        #expect(splitViewController?.detailHeaderBackgroundView.state == .followsWindowActiveState)

        // 初期サイズ（680 × 500pt）および最小サイズ（640 × 460pt）が設定されていること
        let contentSize = firstSettingsWindow.contentView?.frame.size ?? .zero
        #expect(contentSize.width == SettingsView.preferredWidth)
        #expect(contentSize.height == SettingsView.preferredHeight)
        #expect(firstSettingsWindow.contentMinSize.width == SettingsView.minimumWidth)
        #expect(firstSettingsWindow.contentMinSize.height == SettingsView.minimumHeight)

        // 別メニューへ切り替えると右ペイン上部タイトル（NSWindow.title）が即座に同期されること
        for tab in [SettingsTab.switcher, .launcher, .system, .general] {
            coordinator.settingsViewModel.selectTab(tab)
            #expect(firstSettingsWindow.title == tab.title(in: coordinator.resolvedLanguage))
        }

        // 別メニューを選択してウィンドウを再オープンしても同一ウィンドウと選択メニュー・タイトルが維持されること
        coordinator.settingsViewModel.selectTab(.system)
        coordinator.openSettings()
        #expect(presenter.presentedWindows.count == 2)
        #expect(presenter.presentedWindows[1] === firstSettingsWindow)
        #expect(coordinator.settingsViewModel.selectedTab == .system)
        #expect(firstSettingsWindow.title == SettingsTab.system.title(in: coordinator.resolvedLanguage))

        // 最小サイズおよび拡大サイズへリサイズしてもサイドバー折りたたみ不可・固定幅制約が維持されること
        if let splitViewController {
            for subview in splitViewController.splitView.arrangedSubviews {
                #expect(splitViewController.splitView(splitViewController.splitView, canCollapseSubview: subview) == false)
            }
        }
        firstSettingsWindow.setContentSize(
            NSSize(width: SettingsView.minimumWidth, height: SettingsView.minimumHeight)
        )
        firstSettingsWindow.layoutIfNeeded()
        #expect(firstSettingsWindow.contentView?.frame.size.width == SettingsView.minimumWidth)
        #expect(firstSettingsWindow.contentView?.frame.size.height == SettingsView.minimumHeight)

        firstSettingsWindow.setContentSize(NSSize(width: 820, height: 600))
        firstSettingsWindow.layoutIfNeeded()
        #expect(firstSettingsWindow.contentView?.frame.size.width == 820)
        #expect(firstSettingsWindow.contentView?.frame.size.height == 600)
    }

    /// 初期サイズ・最小サイズ・リサイズ・4 メニュー切替・5 言語切替・ライト／ダークモード切替のすべての状態で、
    /// 右ペイン上部ヘッダ（背景帯・1pt 水平セパレータ）の左端がサイドバー縦区切り線と段差なく一致することを検証する
    @Test("設定画面の右ペイン上部ヘッダ背景帯と水平セパレータが全サイズ・タブ・言語・外観で縦区切り線と完全に揃う")
    @MainActor
    func settingsDetailHeaderAlignsWithSidebarDividerAcrossAllStates() throws {
        let presenter = MockWindowFrontPresenter()
        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: presenter
        )

        coordinator.openSettings()
        let settingsWindow = try #require(presenter.presentedWindows.first)
        let splitViewController = try #require(
            settingsWindow.contentViewController as? SettingsSplitViewController
        )

        // 初回レイアウト時の実サイドバー右端位置（macOS 14/15 は 170pt、macOS 26 は浮遊サイドバー外側マージンを含む）を基準値とし、
        // 全サイズ・タブ・言語・外観切替を通じて幅が変動しないことを検証する
        var baselineSidebarMaxX: CGFloat?

        /// 指定状態でウィンドウを再レイアウトし、右ペインヘッダ背景帯および水平セパレータの左端が
        /// サイドバー縦区切り線（右ペイン左端）と厳密に一致することを検証する
        /// - Parameter context: 検証中の状態説明
        func assertHeaderAligned(context: String) {
            settingsWindow.layoutIfNeeded()
            splitViewController.view.layoutSubtreeIfNeeded()

            let arrangedSubviews = splitViewController.splitView.arrangedSubviews
            #expect(arrangedSubviews.count == 2, Comment(rawValue: context))

            let sidebarFrame = arrangedSubviews[0].convert(arrangedSubviews[0].bounds, to: nil)
            let detailFrame = arrangedSubviews[1].convert(arrangedSubviews[1].bounds, to: nil)
            let headerFrame = splitViewController.detailHeaderBackgroundView.convert(
                splitViewController.detailHeaderBackgroundView.bounds,
                to: nil
            )
            let separatorFrame = splitViewController.detailHeaderSeparatorView.convert(
                splitViewController.detailHeaderSeparatorView.bounds,
                to: nil
            )

            // サイドバー固定幅制約（170pt）および実幅の不変性・右ペイン左端の縦区切り線との連続性を確認する
            // （macOS 26 では浮遊角丸サイドバーの外側マージンが OS 側で加算されるため下限・上限と不変性で検証する）
            #expect(
                splitViewController.sidebarSplitViewItem.minimumThickness == SettingsView.sidebarWidth,
                Comment(rawValue: context)
            )
            #expect(
                splitViewController.sidebarSplitViewItem.maximumThickness == SettingsView.sidebarWidth,
                Comment(rawValue: context)
            )
            #expect(sidebarFrame.minX == 0, Comment(rawValue: context))
            #expect(sidebarFrame.maxX >= SettingsView.sidebarWidth, Comment(rawValue: context))
            #expect(sidebarFrame.maxX <= SettingsView.sidebarWidth + 16, Comment(rawValue: context))
            if let expectedSidebarMaxX = baselineSidebarMaxX {
                #expect(sidebarFrame.maxX == expectedSidebarMaxX, Comment(rawValue: context))
            } else {
                baselineSidebarMaxX = sidebarFrame.maxX
            }
            let expectedDetailMinXWithDivider = sidebarFrame.maxX + splitViewController.splitView.dividerThickness
            #expect(
                detailFrame.minX == expectedDetailMinXWithDivider || detailFrame.minX == sidebarFrame.maxX,
                Comment(rawValue: context)
            )

            // 右ペイン上部ヘッダ背景帯・水平セパレータの左端および右端が右ペイン境界と 0pt 誤差で一致すること
            #expect(headerFrame.minX == detailFrame.minX, Comment(rawValue: context))
            #expect(headerFrame.maxX == detailFrame.maxX, Comment(rawValue: context))
            #expect(headerFrame.height > 0, Comment(rawValue: context))
            #expect(headerFrame.maxY == detailFrame.maxY, Comment(rawValue: context))

            #expect(separatorFrame.minX == detailFrame.minX, Comment(rawValue: context))
            #expect(separatorFrame.maxX == detailFrame.maxX, Comment(rawValue: context))
            #expect(separatorFrame.height == 1, Comment(rawValue: context))
            #expect(separatorFrame.minY == headerFrame.minY, Comment(rawValue: context))
        }

        // ヒットテスト透過によりタイトルバー領域のウィンドウドラッグ操作を妨げないこと
        let headerCenter = NSPoint(
            x: splitViewController.detailHeaderBackgroundView.bounds.midX,
            y: splitViewController.detailHeaderBackgroundView.bounds.midY
        )
        #expect(splitViewController.detailHeaderBackgroundView.hitTest(headerCenter) == nil)
        let separatorCenter = NSPoint(
            x: splitViewController.detailHeaderSeparatorView.bounds.midX,
            y: splitViewController.detailHeaderSeparatorView.bounds.midY
        )
        #expect(splitViewController.detailHeaderSeparatorView.hitTest(separatorCenter) == nil)

        // 1. 初期サイズ（680 × 500pt）
        assertHeaderAligned(context: "初期サイズ 680x500")

        // 2. 最小サイズ（640 × 460pt）および任意リサイズ（820 × 600pt）
        for size in [
            NSSize(width: SettingsView.minimumWidth, height: SettingsView.minimumHeight),
            NSSize(width: 820, height: 600),
            NSSize(width: SettingsView.preferredWidth, height: SettingsView.preferredHeight)
        ] {
            settingsWindow.setContentSize(size)
            assertHeaderAligned(context: "リサイズ \(Int(size.width))x\(Int(size.height))")
        }

        // 3. 4 メニュー切替時
        for tab in SettingsTab.allCases {
            coordinator.settingsViewModel.selectTab(tab)
            #expect(settingsWindow.title == tab.title(in: coordinator.resolvedLanguage))
            assertHeaderAligned(context: "タブ切替 \(tab.rawValue)")
        }

        // 4. 5 言語切替時
        for language in [
            AppLanguage.japanese,
            .english,
            .simplifiedChinese,
            .traditionalChinese,
            .korean
        ] {
            coordinator.updateAppLanguage(language)
            #expect(
                settingsWindow.title == coordinator.settingsViewModel.selectedTab.title(in: coordinator.resolvedLanguage)
            )
            assertHeaderAligned(context: "言語切替 \(language.rawValue)")
        }

        // 5. ライトモード／ダークモード切替時
        for appearanceName in [NSAppearance.Name.aqua, .darkAqua] {
            settingsWindow.appearance = NSAppearance(named: appearanceName)
            splitViewController.detailHeaderSeparatorView.updateLayer()
            #expect(splitViewController.detailHeaderSeparatorView.layer?.backgroundColor != nil)
            assertHeaderAligned(context: "外観切替 \(appearanceName.rawValue)")
        }
    }

    /// 権限誘導画面が未許可時のみ最前面表示プレゼンターへ委譲され、権限許可済み時は表示されないことを検証する
    @Test("openPermissionGuide と権限剥奪検知時のみ権限誘導ウィンドウを最前面表示する")
    @MainActor
    func permissionGuideDelegatesToWindowFrontPresenterOnlyWhenDenied() {
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let presenter = MockWindowFrontPresenter()

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: presenter
        )

        coordinator.start()
        // 権限許可済み時は openPermissionGuide() を呼んでも誘導画面を表示しない
        coordinator.openPermissionGuide()
        #expect(presenter.presentedWindows.isEmpty)

        // 権限剥奪を検知すると権限誘導ウィンドウを最前面表示する
        permissionService.simulateStatusChange(.denied)
        #expect(presenter.presentedWindows.count == 1)
        let guideWindow = presenter.presentedWindows[0]
        #expect(guideWindow.title == coordinator.appIdentity.permissionGuideWindowTitle(in: coordinator.resolvedLanguage))
        #expect(guideWindow.isReleasedWhenClosed == false)

        // メニューバーから権限誘導画面を再表示した際も同一ウィンドウで最前面表示する
        coordinator.openPermissionGuide()
        #expect(presenter.presentedWindows.count == 2)
        #expect(presenter.presentedWindows[1] === guideWindow)
    }

    /// 権限誘導ウィンドウのコンテンツ領域が PermissionGuideView の必要サイズ以上に設定され、テキストが途切れないことを検証する
    @Test("権限誘導ウィンドウはビューの必要高さ以上に確保され固定 280pt で切り詰められない")
    @MainActor
    func permissionGuideWindowMatchesRequiredFittingSize() {
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied
        let presenter = MockWindowFrontPresenter()

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: permissionService,
            preferencesStore: MockPreferencesStore(),
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            windowFrontPresenter: presenter
        )

        coordinator.openPermissionGuide()
        #expect(presenter.presentedWindows.count == 1)

        let guideWindow = presenter.presentedWindows[0]
        let expectedHostingView = NSHostingView(
            rootView: PermissionGuideView(
                viewModel: coordinator.permissionGuideViewModel,
                appIdentity: coordinator.appIdentity
            )
        )
        expectedHostingView.layoutSubtreeIfNeeded()
        let requiredSize = expectedHostingView.fittingSize

        let contentSize = guideWindow.contentView?.frame.size ?? .zero
        #expect(contentSize.width >= PermissionGuideView.preferredWidth)
        #expect(contentSize.height >= requiredSize.height)
        #expect(contentSize.height > PermissionGuideView.minimumHeight)
    }

    /// 通常スイッチャー・検索ランチャーのアプリグルーピング設定がコーディネーター・設定 ViewModel・スイッチャー ViewModel 間で双方向即時同期され永続化されることを検証する
    @Test("グルーピング設定がコーディネーター・設定・スイッチャー間で個別に双方向同期・永続化される")
    @MainActor
    func coordinatorSyncsAppGroupingIndependently() {
        let store = MockPreferencesStore()
        store.storedGroupNormalSwitcherByApp = true
        store.storedGroupLauncherByApp = false

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService()
        )

        coordinator.start()
        #expect(coordinator.isNormalSwitcherGroupedByApp == true)
        #expect(coordinator.switcherViewModel.isNormalSwitcherGroupedByApp == true)
        #expect(coordinator.isLauncherGroupedByApp == false)
        #expect(coordinator.switcherViewModel.isLauncherGroupedByApp == false)

        // メニューバー相当のコーディネーター経路から通常スイッチャーを OFF に変更
        coordinator.updateNormalSwitcherGrouping(false)
        #expect(coordinator.isNormalSwitcherGroupedByApp == false)
        #expect(coordinator.settingsViewModel.isNormalSwitcherGroupedByApp == false)
        #expect(coordinator.switcherViewModel.isNormalSwitcherGroupedByApp == false)
        #expect(store.storedGroupNormalSwitcherByApp == false)
        #expect(store.saveGroupNormalSwitcherByAppCallCount == 1)

        // 設定画面（SettingsViewModel）経路から検索ランチャーを ON に変更
        coordinator.settingsViewModel.updateLauncherGrouping(true)
        #expect(coordinator.isLauncherGroupedByApp == true)
        #expect(coordinator.switcherViewModel.isLauncherGroupedByApp == true)
        #expect(store.storedGroupLauncherByApp == true)
        #expect(store.saveGroupLauncherByAppCallCount == 1)
    }

    /// AppCoordinator 配下でパネル非表示時は自動キャプチャ・権限リクエストが一切行われず、
    /// パネル表示中のみ取得され、監視中断・権限剥奪・非キャプチャ切替時に進行中キャプチャキャンセルとキャッシュ全破棄が行われることを検証する
    @Test("AppCoordinator はパネル非表示中に自動キャプチャを行わず監視中断・非キャプチャ切替で進行中タスク停止とキャッシュ全破棄を行う")
    @MainActor
    func coordinatorOnlyCapturesWhilePresentedAndClearsCacheOnInterruptionOrOptOut() async {
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .capture
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let capturedImage = NSImage(size: NSSize(width: 90, height: 60))
        captureService.stubbedAsyncThumbnails[801] = capturedImage
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 801,
                pid: 10,
                applicationName: "Safari",
                title: "Docs",
                isOnScreen: true,
                lastActivatedAt: Date()
            )
        ]

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalPanelPresentationDelay: .zero
        )

        // 1. 起動してもパネル非表示の間はバックグラウンド自動キャプチャや権限リクエストは一切行われない
        coordinator.start()
        try? await Task.sleep(for: .milliseconds(40))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(screenRecordingService.requestPermissionCallCount == 0)

        // 2. パネル表示中のみキャプチャが実行されてキャッシュへ保存される
        hotKeyMonitor.simulateEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where captureService.cachedThumbnails[801] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureService.capturedRequestWindowIDs == [[801]])
        #expect(captureService.cachedThumbnails[801] === capturedImage)
        hotKeyMonitor.simulateEvent(.escapePressed)

        // 3. 権限剥奪／監視中断時はキャッシュが全破棄され、以降の自動取得も起きない
        hotKeyMonitor.simulateMonitoringInterrupted()
        #expect(captureService.cachedThumbnails.isEmpty)
        #expect(captureService.clearCacheCallCount >= 1)

        // 4. 権限回復して再表示後にリスト型へ切り替えると、共有キャッシュが全破棄され以降は自動取得されない
        permissionService.simulateStatusChange(.granted)
        hotKeyMonitor.simulateEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where captureService.cachedThumbnails[801] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureService.cachedThumbnails[801] === capturedImage)
        coordinator.updateNormalDisplayStyle(.list)
        #expect(captureService.cachedThumbnails.isEmpty)
        let requestCountAfterOptOut = captureService.capturedRequestWindowIDs.count
        try? await Task.sleep(for: .milliseconds(40))
        #expect(captureService.capturedRequestWindowIDs.count == requestCountAfterOptOut)
    }

    /// 起動時に保存済みのファイルドラッグ中 Tab 起動設定が HotKeyMonitor へ同期されることを検証する
    @Test("AppCoordinator.start は保存済みのファイルドラッグ中 Tab 起動設定を HotKeyMonitor へ反映する")
    @MainActor
    func coordinatorSyncsDragTabSwitcherPreferenceOnStart() {
        let store = MockPreferencesStore()
        store.storedDragTabSwitcherEnabled = false
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService()
        )

        coordinator.start()

        #expect(coordinator.settingsViewModel.isDragTabSwitcherEnabled == false)
        #expect(hotKeyMonitor.updatedDragTabSwitcherEnabledHistory == [false])
    }
}
