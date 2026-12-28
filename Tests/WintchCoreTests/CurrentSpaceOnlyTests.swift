import AppKit
import Foundation
import SwiftUI
import Testing
@testable import WintchCore

/// 通常スイッチャー・検索ランチャーそれぞれの「現在の操作スペースのみ表示」設定および絞り込み・終了操作安全性を検証するテストスイート
@Suite("現在の操作スペースのみ表示 (Current Space Only) テスト")
struct CurrentSpaceOnlyTests {
    // MARK: - テスト用ヘルパー

    /// テスト用の生ウィンドウ候補を簡易生成する
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: 所有プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - isMinimized: 最小化状態かどうか
    ///   - isOnScreen: 現在の操作スペース上に表示中かどうか
    ///   - bounds: ウィンドウ矩形（同一 PID の別ウィンドウを表現する場合は異なる座標を指定）
    ///   - secondsAgo: MRU 順制御用の基準秒数（小さいほど新しい）
    ///   - zOrder: Z オーダーインデックス
    /// - Returns: 生成した `RawWindowCandidate`
    private func makeCandidate(
        id: String,
        cgWindowID: UInt32? = nil,
        pid: Int32,
        bundleIdentifier: String? = nil,
        appName: String,
        title: String,
        isMinimized: Bool = false,
        isOnScreen: Bool? = true,
        bounds: WindowBounds = WindowBounds(x: 100, y: 100, width: 900, height: 640),
        secondsAgo: TimeInterval = 0,
        zOrder: Int = 0
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: appName,
            title: title,
            layer: 0,
            bounds: bounds,
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: isMinimized,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: isOnScreen,
            lastActivatedAt: Date(timeIntervalSinceReferenceDate: 10_000 - secondsAgo),
            zOrderIndex: zOrder
        )
    }

    /// テスト用の起動可能アプリを簡易生成する
    /// - Parameters:
    ///   - name: アプリ表示名
    ///   - bundleIdentifier: バンドル識別子
    ///   - path: アプリバンドルパス
    /// - Returns: 生成した `LaunchableApp`
    private func makeLaunchableApp(
        name: String,
        bundleIdentifier: String,
        path: String
    ) -> LaunchableApp {
        LaunchableApp(
            displayName: name,
            bundleIdentifier: bundleIdentifier,
            bundleURL: URL(fileURLWithPath: path)
        )
    }

    /// テスト用のダミーサムネイル画像を生成する
    /// - Returns: 最小サイズの NSImage
    private func makeDummyThumbnail() -> NSImage {
        NSImage(size: NSSize(width: 16, height: 10))
    }

    // MARK: - 1. ドメインロジック（WindowFilter）

    /// `WindowFilter.isInCurrentSpace` と `WindowFilter.filterBySpace` の純粋判定ルールを検証する
    @Test("WindowFilter.filterBySpace は ON 時に isOnScreen == true && !isMinimized のみ残し、OFF 時は全件を順序維持で返す")
    func domainFilterBySpaceEvaluatesOnScreenAndMinimizedAccurately() {
        let currentMain = WindowEntry(
            id: "w-current-main",
            pid: 10,
            applicationName: "Xcode",
            windowTitle: "Main Display",
            isMinimized: false,
            isOnScreen: true
        )
        let currentSubDisplay = WindowEntry(
            id: "w-current-sub",
            pid: 11,
            applicationName: "Safari",
            windowTitle: "Sub Display",
            isMinimized: false,
            isOnScreen: true
        )
        let otherSpace = WindowEntry(
            id: "w-other-space",
            pid: 12,
            applicationName: "Slack",
            windowTitle: "Other Space",
            isMinimized: false,
            isOnScreen: false
        )
        let hiddenApp = WindowEntry(
            id: "w-hidden",
            pid: 13,
            applicationName: "Notes",
            windowTitle: "Hidden App",
            isMinimized: false,
            isOnScreen: false
        )
        let unknownOnScreen = WindowEntry(
            id: "w-unknown",
            pid: 14,
            applicationName: "Terminal",
            windowTitle: "Unknown OnScreen",
            isMinimized: false,
            isOnScreen: nil
        )
        let minimizedOffScreen = WindowEntry(
            id: "w-min-off",
            pid: 15,
            applicationName: "Finder",
            windowTitle: "Minimized Off",
            isMinimized: true,
            isOnScreen: false
        )
        let minimizedOnScreenFlag = WindowEntry(
            id: "w-min-on",
            pid: 16,
            applicationName: "Mail",
            windowTitle: "Minimized Flag",
            isMinimized: true,
            isOnScreen: true
        )

        let all = [
            currentMain,
            otherSpace,
            currentSubDisplay,
            hiddenApp,
            unknownOnScreen,
            minimizedOffScreen,
            minimizedOnScreenFlag
        ]

        // 単体判定
        #expect(WindowFilter.isInCurrentSpace(currentMain) == true)
        #expect(WindowFilter.isInCurrentSpace(currentSubDisplay) == true)
        #expect(WindowFilter.isInCurrentSpace(otherSpace) == false)
        #expect(WindowFilter.isInCurrentSpace(hiddenApp) == false)
        #expect(WindowFilter.isInCurrentSpace(unknownOnScreen) == false)
        #expect(WindowFilter.isInCurrentSpace(minimizedOffScreen) == false)
        #expect(WindowFilter.isInCurrentSpace(minimizedOnScreenFlag) == false)

        // OFF 時は元の順序のまま全件維持
        #expect(WindowFilter.filterBySpace(all, currentSpaceOnly: false).map(\.id) == all.map(\.id))

        // ON 時は現在操作スペース上の非最小化ウィンドウのみ（マルチディスプレイ含む）を元の順序で維持
        #expect(
            WindowFilter.filterBySpace(all, currentSpaceOnly: true).map(\.id)
                == ["w-current-main", "w-current-sub"]
        )
    }

    // MARK: - 2. 設定永続化・SettingsViewModel・AppCoordinator 同期・多言語

    /// `PreferencesStore` が通常スイッチャー・検索ランチャー双方の「現在の操作スペースのみ表示」を未保存時 false で返し、独立永続化することを検証する
    @Test("PreferencesStore で現在の操作スペースのみ表示設定が未保存時 false となり、独立キーへ永続化される")
    func preferencesStorePersistsCurrentSpaceOnlySettingsIndependentlyWithFalseDefault() {
        let suiteName = "dev.wintch.tests.currentSpaceOnly.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)
        defaults?.removePersistentDomain(forName: suiteName)
        defer { defaults?.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName)

        // 未保存時は双方 false（全スペース表示）
        #expect(store.loadNormalSwitcherCurrentSpaceOnly() == false)
        #expect(store.loadLauncherCurrentSpaceOnly() == false)

        // 通常スイッチャーのみ ON にしてもランチャーは OFF のまま
        store.saveNormalSwitcherCurrentSpaceOnly(true)
        #expect(store.loadNormalSwitcherCurrentSpaceOnly() == true)
        #expect(store.loadLauncherCurrentSpaceOnly() == false)
        #expect(defaults?.bool(forKey: "dev.wintch.normalSwitcherCurrentSpaceOnly") == true)
        #expect(defaults?.object(forKey: "dev.wintch.launcherCurrentSpaceOnly") == nil)

        // ランチャーも ON にして別インスタンスから再読込できること
        store.saveLauncherCurrentSpaceOnly(true)
        let reloadedStore = PreferencesStore(suiteName: suiteName)
        #expect(reloadedStore.loadNormalSwitcherCurrentSpaceOnly() == true)
        #expect(reloadedStore.loadLauncherCurrentSpaceOnly() == true)
        #expect(defaults?.bool(forKey: "dev.wintch.launcherCurrentSpaceOnly") == true)

        // OFF への戻しも独立して永続化される
        reloadedStore.saveNormalSwitcherCurrentSpaceOnly(false)
        #expect(reloadedStore.loadNormalSwitcherCurrentSpaceOnly() == false)
        #expect(reloadedStore.loadLauncherCurrentSpaceOnly() == true)
    }

    /// `SettingsViewModel` と `AppCoordinator` で通常・ランチャーの現在スペース設定が独立同期され、非キャプチャ時は画面収録権限を参照しないことを検証する
    @Test("SettingsViewModel と AppCoordinator で現在の操作スペースのみ表示設定が双方向同期・起動復元され、画面収録権限を要求しない")
    @MainActor
    func settingsViewModelAndCoordinatorSyncCurrentSpaceOnlyWithoutScreenRecording() {
        let store = MockPreferencesStore()
        store.storedNormalSwitcherCurrentSpaceOnly = true
        store.storedLauncherCurrentSpaceOnly = false
        let screenRecordingService = MockScreenRecordingPermissionService()

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: MockWindowCaptureService(),
            windowFrontPresenter: MockWindowFrontPresenter(),
            preferredLanguagesProvider: { ["ja-JP"] }
        )

        // 初期化時に永続値が反映されること
        #expect(coordinator.isNormalSwitcherCurrentSpaceOnly == true)
        #expect(coordinator.settingsViewModel.isNormalSwitcherCurrentSpaceOnly == true)
        #expect(coordinator.switcherViewModel.isNormalSwitcherCurrentSpaceOnly == true)
        #expect(coordinator.isLauncherCurrentSpaceOnly == false)
        #expect(coordinator.settingsViewModel.isLauncherCurrentSpaceOnly == false)
        #expect(coordinator.switcherViewModel.isLauncherCurrentSpaceOnly == false)

        // 同値更新時は不要な保存を行わない
        coordinator.updateNormalSwitcherCurrentSpaceOnly(true)
        coordinator.updateLauncherCurrentSpaceOnly(false)
        #expect(store.saveNormalSwitcherCurrentSpaceOnlyCallCount == 0)
        #expect(store.saveLauncherCurrentSpaceOnlyCallCount == 0)

        // 設定画面（SettingsViewModel）側からの変更が Coordinator / SwitcherViewModel / Store へ即時同期される
        coordinator.settingsViewModel.updateLauncherCurrentSpaceOnly(true)
        #expect(coordinator.isLauncherCurrentSpaceOnly == true)
        #expect(coordinator.switcherViewModel.isLauncherCurrentSpaceOnly == true)
        #expect(store.storedLauncherCurrentSpaceOnly == true)
        #expect(store.saveLauncherCurrentSpaceOnlyCallCount == 1)

        // Coordinator 経由の変更も双方向同期される
        coordinator.updateNormalSwitcherCurrentSpaceOnly(false)
        #expect(coordinator.settingsViewModel.isNormalSwitcherCurrentSpaceOnly == false)
        #expect(coordinator.switcherViewModel.isNormalSwitcherCurrentSpaceOnly == false)
        #expect(store.storedNormalSwitcherCurrentSpaceOnly == false)
        #expect(store.saveNormalSwitcherCurrentSpaceOnlyCallCount == 1)

        // start() でストア上の最新保存値が復元される
        store.storedNormalSwitcherCurrentSpaceOnly = true
        coordinator.start()
        #expect(coordinator.switcherViewModel.isNormalSwitcherCurrentSpaceOnly == true)

        // リスト型のままなので画面収録権限には一切触れない
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(screenRecordingService.requestPermissionCallCount == 0)
    }

    /// 5 言語すべての UI 文言定義および `SettingsView` のタブ構築を検証する
    @Test("全 5 言語で現在の操作スペースのみ表示ラベルが定義され、SettingsView が安全に構築できる")
    @MainActor
    func localizationAndSettingsViewBuildAcrossAllFiveLanguages() {
        let store = MockPreferencesStore()
        let viewModel = SettingsViewModel(
            preferencesStore: store,
            hotKeyMonitor: MockHotKeyMonitor(),
            launchAtLoginService: MockLaunchAtLoginService(),
            permissionService: MockAccessibilityPermissionService(),
            preferredLanguagesProvider: { ["ja-JP"] }
        )

        for language in ResolvedAppLanguage.allCases {
            let label = AppStrings(language: language).currentSpaceOnlyToggle
                .trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(!label.isEmpty)

            if let appLanguage = AppLanguage(rawValue: language.rawValue) {
                viewModel.updateAppLanguage(appLanguage)
            }
            for tab in [SettingsTab.switcher, .launcher] {
                viewModel.selectTab(tab)
                let detailView = SettingsDetailView(viewModel: viewModel)
                _ = detailView.body
            }
        }
    }

    // MARK: - 3. 通常スイッチャーの挙動（4 表示形式・グルーピング・初期選択・0 件無視・クイックスイッチ・ドラッグ中 Tab）

    /// 通常スイッチャーで全 4 表示形式 × グルーピング ON/OFF 共通に現在スペース絞り込みと初期選択が機能することを検証する
    @Test("通常スイッチャー全 4 表示形式・グルーピング ON/OFF で現在スペースのみに絞り込み、初期選択が絞り込み後 MRU 基準になる")
    @MainActor
    func normalSwitcherFiltersCurrentSpaceAcrossAllStylesAndGroupingModes() {
        let candidates = [
            makeCandidate(
                id: "w-current-1",
                cgWindowID: 101,
                pid: 10,
                bundleIdentifier: "com.apple.dt.Xcode",
                appName: "Xcode",
                title: "Current 1",
                isOnScreen: true,
                secondsAgo: 1,
                zOrder: 0
            ),
            makeCandidate(
                id: "w-other-1",
                cgWindowID: 102,
                pid: 20,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "Other Space",
                isOnScreen: false,
                secondsAgo: 2,
                zOrder: 1
            ),
            makeCandidate(
                id: "w-min-1",
                cgWindowID: 103,
                pid: 30,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Minimized",
                isMinimized: true,
                isOnScreen: false,
                secondsAgo: 3,
                zOrder: 2
            ),
            makeCandidate(
                id: "w-current-2",
                cgWindowID: 104,
                pid: 40,
                bundleIdentifier: "com.apple.Terminal",
                appName: "Terminal",
                title: "Current 2 (Sub Display)",
                isOnScreen: true,
                secondsAgo: 4,
                zOrder: 3
            )
        ]

        for style in SwitcherDisplayStyle.allCases {
            for isGrouped in [false, true] {
                let windowService = MockWindowService()
                windowService.stubbedCandidates = candidates
                let screenRecording = MockScreenRecordingPermissionService()
                screenRecording.stubbedStatus = .granted
                let viewModel = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    screenRecordingPermissionService: screenRecording,
                    windowCaptureService: MockWindowCaptureService(),
                    normalDisplayStyle: style,
                    isNormalSwitcherGroupedByApp: isGrouped,
                    isNormalSwitcherCurrentSpaceOnly: true,
                    normalPanelPresentationDelay: .zero
                )

                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

                #expect(viewModel.mode == .normal)
                #expect(viewModel.entries.map(\.id) == ["w-current-1", "w-current-2"])
                // 絞り込み後は 2 件なので MRU 2 番目（w-current-2）が初期選択される
                #expect(viewModel.selectedIndex == 1)
                #expect(viewModel.displayedResults[viewModel.selectedIndex].entry.id == "w-current-2")

                // 非キャプチャ表示形式では画面収録権限を参照しないこと
                if !style.usesCapture {
                    #expect(screenRecording.currentStatusCallCount == 0)
                }
            }
        }
    }

    /// 現在スペースに 1 件のみある場合は MRU 1 番目（インデックス 0）が初期選択され、0 件時は起動が無視されることを検証する
    @Test("通常スイッチャーで現在スペース絞り込み後に 1 件時は先頭選択、0 件時は空パネルを開かず起動無視する")
    @MainActor
    func normalSwitcherHandlesSingleAndZeroCurrentSpaceWindows() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            isNormalSwitcherCurrentSpaceOnly: true,
            normalPanelPresentationDelay: .zero
        )

        // 別スペース・最小化ウィンドウのみで現在スペースが 0 件 → 起動を無視する
        windowService.stubbedCandidates = [
            makeCandidate(id: "other-1", pid: 10, appName: "Slack", title: "Other", isOnScreen: false, secondsAgo: 1),
            makeCandidate(id: "min-1", pid: 20, appName: "Safari", title: "Min", isMinimized: true, isOnScreen: false, secondsAgo: 2)
        ]
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .inactive)
        #expect(viewModel.isPanelVisible == false)
        #expect(hotKeyMonitor.activeMode == .inactive)

        // 現在スペースに 1 件 + 別スペースに 1 件 → 現在スペースの 1 件のみ表示しインデックス 0 を選択する
        windowService.stubbedCandidates.append(
            makeCandidate(id: "current-only", pid: 30, appName: "Xcode", title: "Current", isOnScreen: true, secondsAgo: 3)
        )
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.entries.map(\.id) == ["current-only"])
        #expect(viewModel.selectedIndex == 0)
    }

    /// 短押しクイックスイッチおよびファイルドラッグ中 Tab 起動でも現在スペース絞り込みが一貫適用されることを検証する
    @Test("短押しクイックスイッチおよびファイルドラッグ中 Tab 起動でも現在スペースのみ表示設定が適用される")
    @MainActor
    func quickSwitchAndDragTabLaunchRespectCurrentSpaceOnly() {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeCandidate(id: "c1", pid: 10, appName: "Xcode", title: "Current 1", isOnScreen: true, secondsAgo: 1),
            makeCandidate(id: "o1", pid: 20, appName: "Slack", title: "Other Space", isOnScreen: false, secondsAgo: 2),
            makeCandidate(id: "c2", pid: 30, appName: "Safari", title: "Current 2", isOnScreen: true, secondsAgo: 3)
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            isNormalSwitcherCurrentSpaceOnly: true,
            normalPanelPresentationDelay: .milliseconds(200)
        )

        var presentedCount = 0
        viewModel.onPresentationChanged = { if $0 { presentedCount += 1 } }

        // 短押しクイックスイッチ: パネルを表示せず現在スペース MRU 2 番目（c2）へ切り替える
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isPanelVisible == false)
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(presentedCount == 0)
        #expect(windowService.activatedWindows.map(\.id) == ["c2"])

        // ファイルドラッグ中 Tab 起動: 現在スペースのウィンドウのみ表示し、Space/Return で切り替え可能
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(viewModel.isPanelVisible == true)
        #expect(viewModel.entries.map(\.id) == ["c1", "c2"])
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.confirmSelectionPressed)
        #expect(windowService.activatedWindows.map(\.id) == ["c2", "c2"])
    }

    // MARK: - 4. 検索ランチャーの挙動（3 表示形式・0 件起動・空状態・別スペースアプリの起動候補表示）

    /// 検索ランチャーで全 3 表示形式 × グルーピング ON/OFF 共通に現在スペース絞り込みが適用され、別スペースのみにウィンドウがあるアプリが検索時に起動候補へ表示されることを検証する
    @Test("検索ランチャー全 3 表示形式・グルーピング ON/OFF で現在スペース絞り込みと別スペースアプリの起動候補併用が機能する")
    @MainActor
    func launcherFiltersCurrentSpaceAndExposesOtherSpaceAppsAsLaunchCandidates() {
        let candidates = [
            makeCandidate(
                id: "w-xcode",
                cgWindowID: 201,
                pid: 10,
                bundleIdentifier: "com.apple.dt.Xcode",
                appName: "Xcode",
                title: "Project",
                isOnScreen: true,
                secondsAgo: 1
            ),
            makeCandidate(
                id: "w-slack-other",
                cgWindowID: 202,
                pid: 20,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "General",
                isOnScreen: false,
                secondsAgo: 2
            )
        ]
        let installedApps = [
            makeLaunchableApp(name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", path: "/Applications/Xcode.app"),
            makeLaunchableApp(name: "Slack", bundleIdentifier: "com.tinyspeck.slackmacgap", path: "/Applications/Slack.app")
        ]

        for style in LauncherDisplayStyle.allCases {
            for isGrouped in [false, true] {
                let windowService = MockWindowService()
                windowService.stubbedCandidates = candidates
                let installedAppService = MockInstalledAppService()
                installedAppService.stubbedApps = installedApps
                let screenRecording = MockScreenRecordingPermissionService()
                screenRecording.stubbedStatus = .granted

                let viewModel = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    installedAppService: installedAppService,
                    screenRecordingPermissionService: screenRecording,
                    windowCaptureService: MockWindowCaptureService(),
                    launcherDisplayStyle: style,
                    isLauncherGroupedByApp: isGrouped,
                    isLauncherCurrentSpaceOnly: true
                )

                // 初期表示: 現在スペースの Xcode のみ表示
                viewModel.handleHotKeyEvent(.launcherTriggerPressed)
                #expect(viewModel.mode == .launcher)
                #expect(viewModel.entries.map(\.id) == ["w-xcode"])
                #expect(viewModel.selectedIndex == 0)

                // "Slack" を検索すると、別スペースの Slack ウィンドウは除外されているためアプリ起動候補として現れる
                viewModel.updateSearchQuery("Slack")
                #expect(viewModel.displayedResults.isEmpty)
                #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Slack"])
                #expect(viewModel.emptyState == nil)

                // 確定するとアプリ起動が実行される
                viewModel.confirmSelection()
                #expect(installedAppService.launchedApps.map(\.displayName) == ["Slack"])
                if !style.usesCapture {
                    #expect(screenRecording.currentStatusCallCount == 0)
                }
            }
        }
    }

    /// 検索ランチャーで現在スペース絞り込み後にウィンドウ 0 件となってもアプリ起動ランチャーとして起動し、既存の空状態案内と検索起動が機能することを検証する
    @Test("検索ランチャーは現在スペースにウィンドウが 0 件でも起動でき、空状態案内とアプリ起動が安全に動作する")
    @MainActor
    func launcherStartsAndShowsEmptyStatesWhenCurrentSpaceHasZeroWindows() {
        let windowService = MockWindowService()
        // 別スペースにのみウィンドウが存在する状況
        windowService.stubbedCandidates = [
            makeCandidate(
                id: "w-other",
                pid: 20,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "Other Space",
                isOnScreen: false,
                secondsAgo: 1
            )
        ]
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            makeLaunchableApp(name: "Slack", bundleIdentifier: "com.tinyspeck.slackmacgap", path: "/Applications/Slack.app")
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            isLauncherCurrentSpaceOnly: true
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.hasOpenWindows == false)
        #expect(viewModel.emptyState == .noOpenWindows)

        // 不一致キーワード入力時
        viewModel.updateSearchQuery("NonExistentAppXYZ")
        #expect(viewModel.emptyState == .noMatchingApps)

        // 一致アプリ入力時に起動可能
        viewModel.updateSearchQuery("Slack")
        #expect(viewModel.emptyState == nil)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Slack"])
        viewModel.confirmSelection()
        #expect(installedAppService.launchedApps.map(\.displayName) == ["Slack"])
    }

    // MARK: - 5. ウィンドウ／アプリ終了操作（修飾キー + Q）安全性とリアルタイム除外整合

    /// 現在スペースのみ表示 ON 時に現在スペースへ 1 枚しか表示されていないアプリでも、別スペースに同アプリのウィンドウが残っていれば単一ウィンドウクローズを実行することを検証する
    @Test("現在スペースに 1 枚のみでも別スペースに同アプリウィンドウが残っていれば修飾キー + Q でアプリ終了せず単一ウィンドウクローズする")
    @MainActor
    func closeSelectedWindowUsesUnfilteredWindowCountForSafety() async {
        let windowService = MockWindowService()
        windowService.closeWindowDefaultRequestResult = .alreadyClosed()
        windowService.terminateDefaultRequestResult = .alreadyClosed()
        windowService.stubbedCandidates = [
            // App A (pid: 100): 現在スペースに 1 枚 + 別スペースに 1 枚（合計 2 枚）
            makeCandidate(
                id: "appA-current",
                cgWindowID: 301,
                pid: 100,
                bundleIdentifier: "com.example.AppA",
                appName: "AppA",
                title: "Current Space Doc",
                isOnScreen: true,
                secondsAgo: 1
            ),
            makeCandidate(
                id: "appA-other",
                cgWindowID: 302,
                pid: 100,
                bundleIdentifier: "com.example.AppA",
                appName: "AppA",
                title: "Other Space Doc",
                isOnScreen: false,
                bounds: WindowBounds(x: 240, y: 160, width: 960, height: 680),
                secondsAgo: 2
            ),
            // App B (pid: 200): 現在スペースに 1 枚のみ（合計 1 枚）
            makeCandidate(
                id: "appB-current",
                cgWindowID: 303,
                pid: 200,
                bundleIdentifier: "com.example.AppB",
                appName: "AppB",
                title: "Only Doc",
                isOnScreen: true,
                secondsAgo: 3
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false,
            isNormalSwitcherCurrentSpaceOnly: true,
            isLauncherCurrentSpaceOnly: true,
            normalPanelPresentationDelay: .zero
        )

        // 1) 通常スイッチャーで確認（初期選択は MRU 2 番目の appB-current なので先頭 appA-current へ移動して Q）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.entries.map(\.id) == ["appA-current", "appB-current"])
        viewModel.moveSelection(.left)
        #expect(viewModel.displayedResults[viewModel.selectedIndex].entry.id == "appA-current")

        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["appA-current"])
        #expect(windowService.terminatedPIDs.isEmpty)

        // 残った appB-current（全スペース通じて 1 枚のみ）を閉じるとアプリ通常終了になる
        #expect(viewModel.entries.map(\.id) == ["appB-current"])
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [200])
        // 最後の現在スペースウィンドウが除外されたため通常スイッチャーは自動閉鎖される
        #expect(viewModel.mode == .inactive)

        // 2) 検索ランチャーでも同様に別スペース残存時は単一ウィンドウクローズとなる
        windowService.closedWindows.removeAll()
        windowService.terminatedPIDs.removeAll()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["appA-current", "appB-current"])
        #expect(viewModel.selectedIndex == 0)

        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["appA-current"])
        #expect(windowService.terminatedPIDs.isEmpty)
    }

    /// パネル表示中に別スペースの同アプリウィンドウがリアルタイム閉鎖された場合、全ウィンドウ枚数判定が更新され、残る現在スペースの 1 枚に対する終了操作がアプリ終了へ切り替わることを検証する
    @Test("別スペースウィンドウのリアルタイム閉鎖が全ウィンドウ枚数判定に反映され、現在スペース表示・選択には影響しない")
    @MainActor
    func realTimeClosureOfOtherSpaceWindowUpdatesTotalCountWithoutDisruptingDisplayedList() async {
        let windowService = MockWindowService()
        windowService.closeWindowDefaultRequestResult = .alreadyClosed()
        windowService.terminateDefaultRequestResult = .alreadyClosed()
        windowService.stubbedCandidates = [
            makeCandidate(
                id: "appA-current",
                cgWindowID: 401,
                pid: 100,
                appName: "AppA",
                title: "Current",
                isOnScreen: true,
                secondsAgo: 1
            ),
            makeCandidate(
                id: "appA-other",
                cgWindowID: 402,
                pid: 100,
                appName: "AppA",
                title: "Other",
                isOnScreen: false,
                bounds: WindowBounds(x: 240, y: 160, width: 960, height: 680),
                secondsAgo: 2
            ),
            makeCandidate(
                id: "appB-current",
                cgWindowID: 403,
                pid: 200,
                appName: "AppB",
                title: "Current B",
                isOnScreen: true,
                secondsAgo: 3
            )
        ]

        let captureService = MockWindowCaptureService()
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            windowCaptureService: captureService,
            isLauncherGroupedByApp: false,
            isLauncherCurrentSpaceOnly: true
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["appA-current", "appB-current"])
        #expect(viewModel.selectedIndex == 0)

        // 別スペースの appA-other が外部から閉じられたイベントを受信
        windowService.onWindowLifecycleEvent?(.windowClosed(windowID: "appA-other", cgWindowID: 402, pid: 100))

        // 表示一覧と選択位置は乱れず、別スペース分キャッシュのみ無効化される
        #expect(viewModel.entries.map(\.id) == ["appA-current", "appB-current"])
        #expect(viewModel.selectedIndex == 0)
        #expect(captureService.invalidatedWindowIDs.contains(402))

        // すでに別スペースの 1 枚が閉じたため、残った appA-current への Q はアプリ通常終了へ切り替わる
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.isEmpty)
        #expect(windowService.terminatedPIDs == [100])
    }

    // MARK: - 6. 表示中の設定切替とキャッシュ保護

    /// パネル表示中に「現在の操作スペースのみ表示」設定を切り替えた際、一覧・選択・自動閉鎖（通常モード 0 件化）が安全に同期することを検証する
    @Test("パネル表示中に現在の操作スペースのみ表示を切り替えると一覧・選択・自動閉鎖が即座に整合する")
    @MainActor
    func togglingCurrentSpaceOnlyWhilePresentedUpdatesStateSafely() {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeCandidate(id: "other-1", pid: 10, appName: "Slack", title: "Other 1", isOnScreen: false, secondsAgo: 1),
            makeCandidate(id: "current-1", pid: 20, appName: "Xcode", title: "Current 1", isOnScreen: true, secondsAgo: 2)
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false,
            isNormalSwitcherCurrentSpaceOnly: false,
            isLauncherCurrentSpaceOnly: false,
            normalPanelPresentationDelay: .zero
        )

        // 通常スイッチャーを全スペース表示で開き、表示中に ON へ切り替える
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.entries.map(\.id) == ["other-1", "current-1"])
        #expect(viewModel.selectedIndex == 1)

        viewModel.updateNormalSwitcherCurrentSpaceOnly(true)
        #expect(viewModel.mode == .normal)
        #expect(viewModel.entries.map(\.id) == ["current-1"])
        #expect(viewModel.selectedIndex == 0)

        // OFF へ戻すと別スペースウィンドウが再び表示される（選択中の current-1 を維持）
        viewModel.updateNormalSwitcherCurrentSpaceOnly(false)
        #expect(viewModel.entries.map(\.id) == ["other-1", "current-1"])
        #expect(viewModel.selectedIndex == 1)
        viewModel.cancel()

        // 現在スペースが 0 件の状態で通常スイッチャー表示中に ON へ切り替えると自動閉鎖する
        windowService.stubbedCandidates = [
            makeCandidate(id: "other-only", pid: 10, appName: "Slack", title: "Other", isOnScreen: false, secondsAgo: 1)
        ]
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        viewModel.updateNormalSwitcherCurrentSpaceOnly(true)
        #expect(viewModel.mode == .inactive)

        // 検索ランチャー表示中に ON へ切り替えると 0 件空状態へ安全遷移する（閉じない）
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.map(\.id) == ["other-only"])
        viewModel.updateLauncherCurrentSpaceOnly(true)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.isEmpty)
        #expect(viewModel.emptyState == .noOpenWindows)
    }

    /// キャプチャ表示型かつ「現在の操作スペースのみ表示」ON 時に、別スペースのキャッシュを誤消去せず、キャプチャ取得対象は表示中ウィンドウのみに限定されることを検証する
    @Test("キャプチャ表示型で現在スペースのみ表示 ON 時、別スペースのキャッシュは保護されつつ取得対象は現在スペースのみとなる")
    @MainActor
    func captureModePreservesOtherSpaceCacheWhileCapturingOnlyCurrentSpaceWindows() async {
        let windowService = MockWindowService()
        windowService.stubbedSurvivingCGWindowIDs = [501, 502]
        windowService.stubbedCandidates = [
            makeCandidate(id: "current-cap", cgWindowID: 501, pid: 10, appName: "Xcode", title: "Current", isOnScreen: true, secondsAgo: 1),
            makeCandidate(id: "other-cap", cgWindowID: 502, pid: 20, appName: "Slack", title: "Other", isOnScreen: false, secondsAgo: 2)
        ]

        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()
        captureService.cachedThumbnails[502] = makeDummyThumbnail()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherCurrentSpaceOnly: true,
            normalPanelPresentationDelay: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(50))

        // キャッシュ整理の保持集合に別スペースの 502 が含まれ、キャッシュが保護されていること
        #expect(captureService.prunedKeepingWindowIDsHistory.last?.contains(502) == true)
        #expect(captureService.cachedThumbnails[502] != nil)
        // 非同期キャプチャ取得要求は表示中の現在スペース（501）のみに限定されること
        #expect(captureService.capturedRequestWindowIDs.first == [501])
    }
}
