import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import WintchCore

/// ステージマネージャ型表示形式（ドメイン・配置・リサイズ・オプトイン権限・ViewModel・ビュー描画）を検証するテストスイート
@Suite("ステージマネージャ型表示形式テスト")
struct SwitcherStageManagerTests {
    /// テスト用のダミーウィンドウ項目を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CGWindowID
    ///   - pid: プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - date: 最終アクティブ日時
    /// - Returns: 構築された `WindowEntry`
    private static func makeEntry(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleIdentifier: String,
        appName: String,
        title: String,
        date: Date = Date()
    ) -> WindowEntry {
        WindowEntry(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: appName,
            windowTitle: title,
            lastActivatedAt: date
        )
    }

    /// 表示形式の列挙値・usesCapture・usesGridLayout・5 言語ローカライズ・永続化を検証する
    @Test("SwitcherDisplayStyle / LauncherDisplayStyle のステージマネージャ型定義・5 言語ラベル・永続化が正しい")
    func displayStyleDefinitionsLocalizationAndPersistence() {
        #expect(SwitcherDisplayStyle.allCases == [.list, .icon, .capture, .stageManager])
        #expect(LauncherDisplayStyle.allCases == [.list, .capture, .stageManager])

        #expect(SwitcherDisplayStyle.stageManager.rawValue == "stageManager")
        #expect(LauncherDisplayStyle.stageManager.rawValue == "stageManager")
        #expect(SwitcherDisplayStyle.stageManager.usesCapture == true)
        #expect(SwitcherDisplayStyle.stageManager.usesGridLayout == false)
        #expect(LauncherDisplayStyle.stageManager.usesCapture == true)
        #expect(LauncherDisplayStyle.list.usesCapture == false)
        #expect(LauncherDisplayStyle.capture.usesCapture == true)

        // 5 言語の公式表記および設定画面説明文を検証
        let expectedNames: [ResolvedAppLanguage: String] = [
            .japanese: "ステージマネージャ型",
            .english: "Stage Manager",
            .simplifiedChinese: "台前调度",
            .traditionalChinese: "幕前調度",
            .korean: "스테이지 매니저"
        ]
        for language in ResolvedAppLanguage.allCases {
            let expected = expectedNames[language]
            #expect(SwitcherDisplayStyle.stageManager.displayName(in: language) == expected)
            #expect(LauncherDisplayStyle.stageManager.displayName(in: language) == expected)
            let strings = AppStrings(language: language)
            #expect(!strings.settingsNormalStageManagerDescription.isEmpty)
            #expect(!strings.settingsLauncherStageManagerDescription.isEmpty)
        }

        // PreferencesStore での独立永続化・復元を確認
        let suiteName = "dev.wintch.tests.stageManager.\(UUID().uuidString)"
        let store = PreferencesStore(suiteName: suiteName)
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        store.saveNormalDisplayStyle(.stageManager)
        store.saveLauncherDisplayStyle(.list)
        #expect(store.loadNormalDisplayStyle() == .stageManager)
        #expect(store.loadLauncherDisplayStyle() == .list)

        store.saveNormalDisplayStyle(.icon)
        store.saveLauncherDisplayStyle(.stageManager)
        #expect(store.loadNormalDisplayStyle() == .icon)
        #expect(store.loadLauncherDisplayStyle() == .stageManager)
    }

    /// 通常スイッチャー・検索ランチャーのステージマネージャ型に対する配置スタイル・座標・寸法計算を検証する
    @Test("ステージマネージャ型の左端配置（通常: 左端中央 / ランチャー: 左端上寄せ）・横幅・最大高さ算出が仕様通り動作する")
    func stageManagerPanelPlacementAndMetrics() {
        // 通常スイッチャー: グルーピング ON/OFF いずれも leftCentered
        for isGrouped in [false, true] {
            let placement = SwitcherPanelLayout.verticalPlacement(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isNormalSwitcherGroupedByApp: isGrouped
            )
            #expect(placement == .leftCentered)
            #expect(placement.isLeftAnchored == true)
        }

        // 検索ランチャー: 通常スイッチャー設定にかかわらず leftUpperAnchored
        for normalStyle in SwitcherDisplayStyle.allCases {
            let placement = SwitcherPanelLayout.verticalPlacement(
                mode: .launcher,
                normalDisplayStyle: normalStyle,
                launcherDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true
            )
            #expect(placement == .leftUpperAnchored)
            #expect(placement.isLeftAnchored == true)
        }

        // 既存スタイルは左アンカーではないこと
        #expect(SwitcherPanelVerticalPlacement.upperAnchored.isLeftAnchored == false)
        #expect(SwitcherPanelVerticalPlacement.centered.isLeftAnchored == false)

        // 横幅計算（標準 296pt・狭幅 85% クランプ・極小画面保護・異常値フォールバック）
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 1440) == 296)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 2560) == 296)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 280) == 238)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 200) == 200)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 0) == 296)

        // 左配置 Dock があるディスプレイ領域（minX = 70）での原点算出
        let visibleFrame = CGRect(x: 70, y: 20, width: 1370, height: 860)
        let smallPanel = CGSize(width: 296, height: 320)
        let tallPanel = CGSize(width: 296, height: 640)

        let normalOrigin = SwitcherPanelLayout.panelOrigin(
            panelSize: smallPanel,
            in: visibleFrame,
            placement: .leftCentered
        )
        #expect(normalOrigin.x == visibleFrame.minX + SwitcherPanelLayout.stageManagerLeftMargin)
        #expect(normalOrigin.y == visibleFrame.midY - smallPanel.height / 2)

        // 検索ランチャーは高さが変わっても左端 X・上端 Y の双方が固定される
        let smallLauncherOrigin = SwitcherPanelLayout.panelOrigin(
            panelSize: smallPanel,
            in: visibleFrame,
            placement: .leftUpperAnchored
        )
        let tallLauncherOrigin = SwitcherPanelLayout.panelOrigin(
            panelSize: tallPanel,
            in: visibleFrame,
            placement: .leftUpperAnchored
        )
        #expect(smallLauncherOrigin.x == visibleFrame.minX + SwitcherPanelLayout.stageManagerLeftMargin)
        #expect(tallLauncherOrigin.x == smallLauncherOrigin.x)
        #expect(smallLauncherOrigin.y + smallPanel.height == tallLauncherOrigin.y + tallPanel.height)
        #expect(smallLauncherOrigin.y + smallPanel.height == visibleFrame.maxY - SwitcherPanelLayout.stageManagerVerticalMargin)

        // スクロール最大高さが検索ヘッダ・権限バナー予約分だけ正しく減少すること
        let normalScrollMax = SwitcherPanelLayout.maxStageManagerScrollHeight(
            availableScreenHeight: 900,
            hasSearchHeader: false,
            hasPermissionBanner: false
        )
        let launcherScrollMax = SwitcherPanelLayout.maxStageManagerScrollHeight(
            availableScreenHeight: 900,
            hasSearchHeader: true,
            hasPermissionBanner: false
        )
        let launcherWithBannerScrollMax = SwitcherPanelLayout.maxStageManagerScrollHeight(
            availableScreenHeight: 900,
            hasSearchHeader: true,
            hasPermissionBanner: true
        )
        #expect(normalScrollMax == 852)
        #expect(launcherScrollMax == normalScrollMax - SwitcherPanelLayout.searchHeaderReservedHeight)
        #expect(launcherWithBannerScrollMax == launcherScrollMax - SwitcherPanelLayout.permissionBannerReservedHeight)
    }

    /// 3D 傾き状態・セクション構築（グルーピング ON/OFF）・スクロール先・固定最大高さ判定の純粋ロジックを検証する
    @Test("ステージマネージャの 3D 視覚状態・セクション構築・スクロール先・固定高さ閾値が仕様通り動作する")
    func stageManagerLayoutPureLogic() {
        // 3D 傾き・拡大率は状態間で一定に保ち、影の強さで選択・ホバーを区別する（Reduce Motion 時は控えめな固定角度）
        let normalState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: false
        )
        let hoveredState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: true,
            reduceMotion: false
        )
        let selectedState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: false,
            reduceMotion: false
        )
        let reducedSelectedState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: false,
            reduceMotion: true
        )
        let reducedNormalState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: true
        )

        #expect(normalState.rotationDegrees == 22)
        #expect(hoveredState.rotationDegrees == 22)
        #expect(selectedState.rotationDegrees == 22)
        #expect(normalState.scale == 1.0)
        #expect(hoveredState.scale == 1.0)
        #expect(selectedState.scale == 1.0)
        #expect(selectedState.shadowRadius > hoveredState.shadowRadius)
        #expect(hoveredState.shadowRadius > normalState.shadowRadius)
        #expect(reducedSelectedState.rotationDegrees == 14)
        #expect(reducedNormalState.rotationDegrees == 14)
        #expect(reducedSelectedState.scale == 1.0)
        #expect(reducedNormalState.scale == 1.0)
        #expect(reducedNormalState.rotationDegrees < normalState.rotationDegrees)

        // グルーピング ON/OFF のセクション構築
        let safari1 = WindowSearchResult(entry: Self.makeEntry(id: "s1", cgWindowID: 1, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1"))
        let safari2 = WindowSearchResult(entry: Self.makeEntry(id: "s2", cgWindowID: 2, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2"))
        let xcode1 = WindowSearchResult(entry: Self.makeEntry(id: "x1", cgWindowID: 3, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Wintch"))

        let results = [safari1, safari2, xcode1]
        let groups = WindowAppGrouping.group(results)

        // グルーピング ON: Safari（2 枚）のみ isMultiWindowGroup == true、Xcode（1 枚）は false
        let groupedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: groups
        )
        #expect(groupedSections.count == 2)
        #expect(groupedSections[0].isMultiWindowGroup == true)
        #expect(groupedSections[0].items.map(\.index) == [0, 1])
        #expect(groupedSections[0].containsSelectedIndex(1) == true)
        #expect(groupedSections[0].containsSelectedIndex(2) == false)
        #expect(groupedSections[1].isMultiWindowGroup == false)
        #expect(groupedSections[1].items.map(\.index) == [2])

        // グルーピング OFF: 全ウィンドウ単体セクション
        let flatSections = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: nil
        )
        #expect(flatSections.count == 3)
        #expect(flatSections.allSatisfy { !$0.isMultiWindowGroup })
        #expect(flatSections.map { $0.items[0].index } == [0, 1, 2])

        // スクロール先 ID 解決（ウィンドウ + アプリ起動候補）
        let app = LaunchableApp(
            id: "/Applications/Notes.app",
            displayName: "Notes",
            alternateName: "メモ",
            bundleIdentifier: "com.apple.Notes",
            bundleURL: URL(fileURLWithPath: "/Applications/Notes.app")
        )
        let appResults = [AppSearchResult(app: app)]
        #expect(
            SwitcherStageManagerLayout.scrollTargetID(
                for: 1,
                windowResults: results,
                appResults: appResults,
                isShowingLaunchCandidates: true
            ) == SwitcherStageManagerLayout.windowScrollID(for: "s2")
        )
        #expect(
            SwitcherStageManagerLayout.scrollTargetID(
                for: 3,
                windowResults: results,
                appResults: appResults,
                isShowingLaunchCandidates: true
            ) == SwitcherStageManagerLayout.appLaunchScrollID(for: app.id)
        )
        #expect(
            SwitcherStageManagerLayout.scrollTargetID(
                for: 4,
                windowResults: results,
                appResults: appResults,
                isShowingLaunchCandidates: true
            ) == nil
        )

        // 固定最大高さ判定（少数件数は false、多数件数は true）
        #expect(
            SwitcherStageManagerLayout.shouldUseFixedMaxScrollHeight(
                sections: flatSections,
                appLaunchCount: 0,
                hasLaunchSectionHeader: false,
                maxScrollHeight: 800
            ) == false
        )
        let manyResults = (0..<8).map { index in
            WindowSearchResult(
                entry: Self.makeEntry(
                    id: "w-\(index)",
                    cgWindowID: UInt32(100 + index),
                    pid: Int32(50 + index),
                    bundleIdentifier: "com.example.app\(index)",
                    appName: "App\(index)",
                    title: "Window \(index)"
                )
            )
        }
        let manySections = SwitcherStageManagerLayout.buildSections(
            windowResults: manyResults,
            windowGroups: nil
        )
        #expect(
            SwitcherStageManagerLayout.shouldUseFixedMaxScrollHeight(
                sections: manySections,
                appLaunchCount: 0,
                hasLaunchSectionHeader: false,
                maxScrollHeight: 800
            ) == true
        )
    }

    /// SwitcherViewModel・SettingsViewModel でのオプトイン画面収録・キャッシュ共用・ドラッグ起動・終了操作・ランチャー動作を検証する
    @Test("ステージマネージャ型でオプトイン権限・キャッシュ共用・ランチャー検索・ドラッグ起動・終了処理が一貫動作する")
    @MainActor
    func viewModelOptInCaptureLauncherDragAndCloseFlow() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 201,
                pid: 10,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 202,
                pid: 20,
                bundleIdentifier: "com.apple.dt.Xcode",
                applicationName: "Xcode",
                title: "Wintch",
                lastActivatedAt: now.addingTimeInterval(-5)
            )
        ]

        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                id: "/Applications/Notes.app",
                displayName: "Notes",
                alternateName: "メモ",
                bundleIdentifier: "com.apple.Notes",
                bundleURL: URL(fileURLWithPath: "/Applications/Notes.app")
            )
        ]

        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let preferencesStore = MockPreferencesStore()

        // SettingsViewModel: 初期は双方リスト型で画面収録権限に一切触れない
        let settingsVM = SettingsViewModel(
            preferencesStore: preferencesStore,
            hotKeyMonitor: hotKeyMonitor,
            launchAtLoginService: MockLaunchAtLoginService(),
            permissionService: MockAccessibilityPermissionService(),
            screenRecordingPermissionService: screenRecording
        )
        #expect(settingsVM.usesCaptureDisplayStyle == false)
        #expect(screenRecording.currentStatusCallCount == 0)

        // ステージマネージャ型選択時にオプトイン判定が有効化される（権限ダイアログは自動発火しない）
        settingsVM.updateNormalDisplayStyle(.stageManager)
        #expect(settingsVM.usesCaptureDisplayStyle == true)
        #expect(screenRecording.currentStatusCallCount == 1)
        #expect(screenRecording.requestPermissionCallCount == 0)

        let switcherVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )

        #expect(switcherVM.usesCaptureDisplayStyle == true)

        // 画面収録権限未許可でも通常スイッチャーが左端中央配置で起動し、切り替えが継続できる
        switcherVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(switcherVM.mode == .normal)
        #expect(switcherVM.panelVerticalPlacement == .leftCentered)
        #expect(switcherVM.usesGridLayoutForCurrentMode == false)
        #expect(switcherVM.isCaptureActiveForCurrentMode == true)
        #expect(switcherVM.isScreenRecordingGranted == false)

        // ホバー状態が ViewModel 側で追跡され、別カードへの遷移・パネル閉鎖で適切にクリアされる
        switcherVM.updateHoveredWindow(id: "w1", isHovered: true)
        #expect(switcherVM.hoveredWindowID == "w1")
        switcherVM.updateHoveredWindow(id: "w2", isHovered: true)
        #expect(switcherVM.hoveredWindowID == "w2")
        switcherVM.updateHoveredWindow(id: "w1", isHovered: false)
        #expect(switcherVM.hoveredWindowID == "w2")
        switcherVM.updateHoveredWindow(id: "w2", isHovered: false)
        #expect(switcherVM.hoveredWindowID == nil)
        switcherVM.updateHoveredWindow(id: "w1", isHovered: true)

        // ドラッグ起動セッションでもステージマネージャ型で動作し、Return で前面化確定できる
        switcherVM.cancel()
        #expect(switcherVM.hoveredWindowID == nil)
        switcherVM.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(switcherVM.mode == .normal)
        #expect(switcherVM.isDragSessionForCurrentPresentation == true)
        #expect(switcherVM.panelVerticalPlacement == .leftCentered)
        switcherVM.handleHotKeyEvent(.confirmSelectionPressed)
        #expect(switcherVM.mode == .inactive)
        #expect(windowService.activatedWindows.count == 1)

        // 検索ランチャー（ステージマネージャ型）で左端上寄せ配置・検索・アプリ起動候補貫通・終了操作が動作する
        screenRecording.stubbedStatus = .granted
        switcherVM.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(switcherVM.mode == .launcher)
        #expect(switcherVM.panelVerticalPlacement == .leftUpperAnchored)
        #expect(switcherVM.isScreenRecordingGranted == true)

        // 修飾キー + Q 相当の終了操作がステージマネージャ型でも正常に動作する（同アプリ 1 枚のみのため通常終了が実行される）
        switcherVM.handleHotKeyEvent(.closeSelectedWindowPressed)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(windowService.terminatedPIDs.count == 1)
        #expect(switcherVM.displayedResults.count == 1)

        // 検索クエリでアプリ起動候補へ一致・確定できる
        switcherVM.updateSearchQuery("Notes")
        #expect(switcherVM.displayedResults.isEmpty)
        #expect(switcherVM.displayedAppResults.count == 1)
        #expect(switcherVM.isShowingLaunchCandidates == true)
        switcherVM.confirmSelection()
        #expect(installedAppService.launchedApps.map(\.bundleURL) == [URL(fileURLWithPath: "/Applications/Notes.app")])
        #expect(switcherVM.mode == .inactive)

        // .stageManager ↔ .capture 切替時は共有キャッシュを維持し、双方非キャプチャで全破棄される
        let clearCountBefore = captureService.clearCacheCallCount
        switcherVM.updateNormalDisplayStyle(.capture)
        #expect(captureService.clearCacheCallCount == clearCountBefore)
        switcherVM.updateNormalDisplayStyle(.list)
        #expect(captureService.clearCacheCallCount == clearCountBefore)
        switcherVM.updateLauncherDisplayStyle(.list)
        #expect(captureService.clearCacheCallCount == clearCountBefore + 1)
        #expect(switcherVM.usesCaptureDisplayStyle == false)
    }

    /// SwitcherPanel がステージマネージャ型表示時のリサイズで左端 X 座標と上端 Y 座標を維持することを検証する
    @Test("SwitcherPanel がステージマネージャ型のリサイズで左端アンカーおよび上端アンカーを維持する")
    @MainActor
    func switcherPanelPreservesLeftAnchorOnResize() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 1, pid: 10, applicationName: "Safari", title: "One", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 2, pid: 20, applicationName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-1))
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)

        let panel = SwitcherPanel(contentView: SwitcherContentView(viewModel: viewModel))
        panel.show(
            mode: .launcher,
            activateApp: false,
            makeKeyWindow: false,
            verticalPlacement: .leftUpperAnchored
        )
        defer { panel.hidePanel(restorePreviousApp: false) }

        // ステージマネージャ型は背景透過のためパネル外枠シャドウが無効化されること
        #expect(panel.hasShadow == false)

        let initialLeftX = panel.frame.minX.rounded()
        let initialTopY = panel.frame.maxY.rounded()

        // 幅・高さが変化しても左端 X と上端 Y が維持されること
        panel.updateAnchoredSize(to: CGSize(width: 240, height: 220))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        #expect(panel.frame.minX.rounded() == initialLeftX)
        #expect(panel.frame.maxY.rounded() == initialTopY)
        #expect(panel.frame.width.rounded() == 240)
        #expect(panel.frame.height.rounded() == 220)

        // 通常の上寄せ配置へ戻した際は外枠シャドウが復帰すること
        panel.show(
            mode: .launcher,
            activateApp: false,
            makeKeyWindow: false,
            verticalPlacement: .upperAnchored
        )
        #expect(panel.hasShadow == true)
    }

    /// SwitcherStageManagerView / SettingsView が通常・ランチャー・グルーピング ON/OFF・権限未許可・終了スピナー状態で安全にレイアウト計測できることを検証する
    @Test("SwitcherStageManagerView と SettingsView が各状態でクラッシュせず期待幅にレイアウトされる")
    @MainActor
    func stageManagerViewAndSettingsViewLayoutCleanly() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 301, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "First Tab", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 302, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Second Tab", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "w3", cgWindowID: 303, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Project", lastActivatedAt: now.addingTimeInterval(-2))
        ]

        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .denied
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 通常スイッチャー（グルーピング ON・未許可バナー表示）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let hostingView = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        hostingView.layoutSubtreeIfNeeded()
        #expect(hostingView.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(hostingView.fittingSize.height > 200)

        // 検索ランチャー（検索結果なし空状態）
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("nonexistent-app-xyz")
        hostingView.rootView = SwitcherContentView(viewModel: viewModel)
        hostingView.layoutSubtreeIfNeeded()
        #expect(hostingView.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(hostingView.fittingSize.height > 80)

        // SettingsView のスイッチャー・ランチャータブでステージマネージャ型表示が安全に構築できること
        let settingsVM = SettingsViewModel(
            preferencesStore: MockPreferencesStore(),
            hotKeyMonitor: MockHotKeyMonitor(),
            launchAtLoginService: MockLaunchAtLoginService(),
            permissionService: MockAccessibilityPermissionService(),
            screenRecordingPermissionService: screenRecording
        )
        settingsVM.updateNormalDisplayStyle(.stageManager)
        settingsVM.updateLauncherDisplayStyle(.stageManager)
        for tab in [SettingsTab.switcher, .launcher, .system] {
            settingsVM.selectTab(tab)
            let settingsHosting = NSHostingView(rootView: SettingsView(viewModel: settingsVM))
            settingsHosting.layoutSubtreeIfNeeded()
            #expect(settingsHosting.fittingSize.width > 0)
        }
    }

    /// グルーピング ON/OFF・複数枚数（3 枚・2 枚・単体）でのグループアイコン集約判定・末尾カード回避・縦ライン座標整合性を検証する
    @Test("ステージマネージャ型の複数ウィンドウグループでアイコンがグループ左下へ 1 つ集約され、末尾カードのみタイトル位置を回避する")
    func stageManagerGroupIconAggregationPresentationLogic() {
        let safari1 = WindowSearchResult(entry: Self.makeEntry(id: "s1", cgWindowID: 1, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1"))
        let safari2 = WindowSearchResult(entry: Self.makeEntry(id: "s2", cgWindowID: 2, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2"))
        let safari3 = WindowSearchResult(entry: Self.makeEntry(id: "s3", cgWindowID: 3, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 3"))
        let term1 = WindowSearchResult(entry: Self.makeEntry(id: "t1", cgWindowID: 4, pid: 20, bundleIdentifier: "com.apple.Terminal", appName: "Terminal", title: "zsh 1"))
        let term2 = WindowSearchResult(entry: Self.makeEntry(id: "t2", cgWindowID: 5, pid: 20, bundleIdentifier: "com.apple.Terminal", appName: "Terminal", title: "zsh 2"))
        let xcode1 = WindowSearchResult(entry: Self.makeEntry(id: "x1", cgWindowID: 6, pid: 30, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Wintch"))

        let results = [safari1, safari2, safari3, term1, term2, xcode1]
        let groups = WindowAppGrouping.group(results)

        // グルーピング ON: 3 枚グループ + 2 枚グループ + 単体 1 枚
        let groupedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: groups
        )
        #expect(groupedSections.count == 3)

        // 3 枚グループ（Safari）: グループ枠左下アイコンを 1 つ表示し、各カードは個別アイコン非表示・末尾のみタイトル回避
        let safariSection = groupedSections[0]
        #expect(safariSection.isMultiWindowGroup == true)
        #expect(safariSection.showsGroupOverlayAppIcon == true)
        let safariCard0 = SwitcherStageManagerLayout.cardPresentation(in: safariSection, itemOffset: 0)
        let safariCard1 = SwitcherStageManagerLayout.cardPresentation(in: safariSection, itemOffset: 1)
        let safariCard2 = SwitcherStageManagerLayout.cardPresentation(in: safariSection, itemOffset: 2)

        for nonTail in [safariCard0, safariCard1] {
            #expect(nonTail.showsOverlayAppIcon == false)
            #expect(nonTail.showsOverlayBadge == false)
            #expect(nonTail.thumbnailLeadingPadding == 0)
            #expect(nonTail.titlePillLeadingInset == 0)
            #expect(nonTail.avoidsGroupOverlayIcon == false)
        }
        #expect(safariCard2.showsOverlayAppIcon == false)
        #expect(safariCard2.showsOverlayBadge == false)
        #expect(safariCard2.thumbnailLeadingPadding == 0)
        #expect(safariCard2.titlePillLeadingInset == SwitcherStageManagerLayout.groupedTailTitleLeadingInset)
        #expect(safariCard2.avoidsGroupOverlayIcon == true)

        // 2 枚グループ（Terminal）: 先頭は非回避・末尾のみ回避
        let termSection = groupedSections[1]
        #expect(termSection.showsGroupOverlayAppIcon == true)
        let termCard0 = SwitcherStageManagerLayout.cardPresentation(in: termSection, itemOffset: 0)
        let termCard1 = SwitcherStageManagerLayout.cardPresentation(in: termSection, itemOffset: 1)
        #expect(termCard0.avoidsGroupOverlayIcon == false)
        #expect(termCard0.titlePillLeadingInset == 0)
        #expect(termCard1.avoidsGroupOverlayIcon == true)
        #expect(termCard1.titlePillLeadingInset == SwitcherStageManagerLayout.groupedTailTitleLeadingInset)

        // 単体アプリ（Xcode）: グループアイコンなし・カード自身のアイコン＋通知バッジを表示
        let xcodeSection = groupedSections[2]
        #expect(xcodeSection.isMultiWindowGroup == false)
        #expect(xcodeSection.showsGroupOverlayAppIcon == false)
        let xcodeCard = SwitcherStageManagerLayout.cardPresentation(in: xcodeSection, itemOffset: 0)
        #expect(xcodeCard == .standalone)
        #expect(xcodeCard.showsOverlayAppIcon == true)
        #expect(xcodeCard.showsOverlayBadge == true)
        #expect(xcodeCard.thumbnailLeadingPadding == SwitcherStageManagerLayout.standaloneThumbnailLeadingPadding)
        #expect(xcodeCard.titlePillLeadingInset == 0)
        #expect(xcodeCard.avoidsGroupOverlayIcon == false)

        // 単体カードとグループ内カードの縦ライン座標（サムネイル左端 8pt・タイトル開始位置 44pt）が一致すること
        let standaloneThumbnailLeftX = xcodeCard.thumbnailLeadingPadding
        let groupedThumbnailLeftX = SwitcherStageManagerLayout.groupInnerPadding + safariCard0.thumbnailLeadingPadding
        #expect(groupedThumbnailLeftX == standaloneThumbnailLeftX)

        let standaloneTitleLeftX = SwitcherStageManagerLayout.overlayAppIconSize
            + SwitcherStageManagerLayout.overlayIconTitleSpacing
        let groupedTailTitleLeftX = SwitcherStageManagerLayout.groupInnerPadding + safariCard2.titlePillLeadingInset
        #expect(groupedTailTitleLeftX == standaloneTitleLeftX)

        // グルーピング OFF: 全ウィンドウが単体ロールとして各カード左下にアイコンを表示
        let flatSections = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: nil
        )
        #expect(flatSections.count == 6)
        for section in flatSections {
            #expect(section.showsGroupOverlayAppIcon == false)
            #expect(SwitcherStageManagerLayout.cardPresentation(in: section, itemOffset: 0) == .standalone)
        }
    }

    /// リアルタイムウィンドウ終了（修飾キー + Q）による 3 枚→2 枚→1 枚遷移でグループアイコン集約と末尾カード回避が自動追従することを検証する
    @Test("ステージマネージャ型のウィンドウ終了で 3 枚→2 枚→1 枚へ遷移した際にグループアイコン集約と末尾回避が自動追従する")
    @MainActor
    func stageManagerRealtimeCloseUpdatesGroupIconAndTailAvoidance() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "s1", cgWindowID: 401, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "First", lastActivatedAt: now),
            RawWindowCandidate(id: "s2", cgWindowID: 402, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Second", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "s3", cgWindowID: 403, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Third", lastActivatedAt: now.addingTimeInterval(-2))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true
        )

        // 検索ランチャー起動（初期選択は先頭 index 0）→ 末尾（index 2）へ移動して閉じる
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let stageView = SwitcherStageManagerView(viewModel: viewModel)

        // 3 枚状態: グループアイコン 1 つ、index 2 のみ末尾回避
        #expect(stageView.sections.count == 1)
        #expect(stageView.sections[0].showsGroupOverlayAppIcon == true)
        #expect(stageView.sections[0].items.count == 3)
        #expect(SwitcherStageManagerLayout.cardPresentation(in: stageView.sections[0], itemOffset: 1).avoidsGroupOverlayIcon == false)
        #expect(SwitcherStageManagerLayout.cardPresentation(in: stageView.sections[0], itemOffset: 2).avoidsGroupOverlayIcon == true)

        // 末尾ウィンドウ（s3）を閉じる → 2 枚グループへ遷移し、新しい末尾（index 1: s2）が回避対象になる
        viewModel.moveSelection(.down)
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.closeSelectedWindowPressed)
        try? await Task.sleep(for: .milliseconds(50))

        #expect(stageView.sections.count == 1)
        #expect(stageView.sections[0].showsGroupOverlayAppIcon == true)
        #expect(stageView.sections[0].items.count == 2)
        #expect(SwitcherStageManagerLayout.cardPresentation(in: stageView.sections[0], itemOffset: 0).avoidsGroupOverlayIcon == false)
        #expect(SwitcherStageManagerLayout.cardPresentation(in: stageView.sections[0], itemOffset: 1).avoidsGroupOverlayIcon == true)

        // さらに 1 枚閉じる → 1 枚になり単体カード表示（グループアイコン解除＋個別アイコン復帰）へ自動遷移する
        viewModel.handleHotKeyEvent(.closeSelectedWindowPressed)
        try? await Task.sleep(for: .milliseconds(50))

        #expect(stageView.sections.count == 1)
        #expect(stageView.sections[0].isMultiWindowGroup == false)
        #expect(stageView.sections[0].showsGroupOverlayAppIcon == false)
        #expect(stageView.sections[0].items.count == 1)
        #expect(SwitcherStageManagerLayout.cardPresentation(in: stageView.sections[0], itemOffset: 0) == .standalone)
    }

    /// グループ内カードでは個別アプリアイコンビューが描画されず、単体カードおよびグルーピング有効時の通常・ランチャー双方で安全にレイアウトされることを検証する
    @Test("StageManagerWindowCardView が表示ロールに応じて個別アイコンを出し分け、グルーピング ON 時の通常・ランチャー双方で安全に描画される")
    @MainActor
    func stageManagerCardOverlayIconRenderingAndGroupedLayout() {
        /// SwiftUI ビュー階層に含まれる `StageManagerOverlayAppIconView` 実体数を再帰カウントするローカルヘルパー
        func countOverlayAppIcons(_ value: Any, depth: Int = 0) -> Int {
            guard depth < 24 else { return 0 }
            if value is StageManagerOverlayAppIconView {
                return 1
            }
            var total = 0
            for child in Mirror(reflecting: value).children {
                total += countOverlayAppIcons(child.value, depth: depth + 1)
            }
            return total
        }

        let entry = Self.makeEntry(
            id: "s1",
            cgWindowID: 501,
            pid: 10,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Docs"
        )
        let result = WindowSearchResult(entry: entry)
        let appIcon = NSImage(size: NSSize(width: 32, height: 32))

        // 単体ロール: カード下部行に StageManagerOverlayAppIconView がちょうど 1 つ含まれる
        let standaloneCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: appIcon,
            badgeLabel: "3",
            presentation: .standalone,
            isSelected: false,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        #expect(countOverlayAppIcons(standaloneCard.bottomOverlayRow) == 1)

        // グループ末尾ロール: カード下部行に StageManagerOverlayAppIconView が含まれない
        let groupedTailPresentation = SwitcherStageManagerCardPresentation(
            showsOverlayAppIcon: false,
            showsOverlayBadge: false,
            thumbnailLeadingPadding: 0,
            titlePillLeadingInset: SwitcherStageManagerLayout.groupedTailTitleLeadingInset,
            avoidsGroupOverlayIcon: true
        )
        let groupedTailCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: nil,
            badgeLabel: nil,
            presentation: groupedTailPresentation,
            isSelected: true,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: true,
            titleTruncationMode: .tail,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        #expect(countOverlayAppIcons(groupedTailCard.bottomOverlayRow) == 0)

        // 検索ランチャー（グルーピング ON・アプリ名一致ハイライト＋複数グループ＋単体混在）で期待幅に安全にレイアウトされること
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "s1", cgWindowID: 601, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Alpha", lastActivatedAt: now),
            RawWindowCandidate(id: "s2", cgWindowID: 602, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Beta", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "s3", cgWindowID: 603, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Gamma", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "x1", cgWindowID: 604, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Project", lastActivatedAt: now.addingTimeInterval(-3))
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("Safari")

        let hostingView = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        hostingView.layoutSubtreeIfNeeded()
        #expect(hostingView.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(hostingView.fittingSize.height > 200)
    }

    /// ドラムロールの環状リングインデックス展開が 0〜5 枚で重複なく正しい循環順になることを検証する
    @Test("ステージマネージャ型のドラムロール環状展開が重複なく 1 枚・偶数枚・奇数枚で仕様通りに並ぶ")
    func stageManagerDrumRollRingOrderingAndNoDuplicates() {
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 0, selectedIndex: 0) == [])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 1, selectedIndex: 0) == [0])

        // 2 枚（偶数）: 選択中が中央、次候補が下側
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 2, selectedIndex: 0) == [0, 1])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 2, selectedIndex: 1) == [1, 0])

        // 3 枚（奇数）: 上 1・中央 1・下 1 の対称配置
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 3, selectedIndex: 0) == [2, 0, 1])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 3, selectedIndex: 1) == [0, 1, 2])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 3, selectedIndex: 2) == [1, 2, 0])

        // 4 枚（偶数）: 上 1・中央 1・下 2（次候補を下側へ優先）
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 4, selectedIndex: 0) == [3, 0, 1, 2])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 4, selectedIndex: 1) == [0, 1, 2, 3])
        #expect(SwitcherStageManagerLayout.drumRollRingIndices(count: 4, selectedIndex: 3) == [2, 3, 0, 1])

        // 5 枚（奇数）: 上 2・中央 1・下 2 で全要素が一意に出現する
        let fiveRing = SwitcherStageManagerLayout.drumRollRingIndices(count: 5, selectedIndex: 0)
        #expect(fiveRing == [3, 4, 0, 1, 2])
        #expect(Set(fiveRing).count == 5)
    }

    /// ドラムロールレイアウトの中央固定・枚数に応じた対称高さ・グルーピング境界分断・多数枚クリップを検証する
    @Test("ステージマネージャ型のドラムロールレイアウトが選択カード中央固定・対称高さ・グループ境界分断・上限クランプを正しく計算する")
    func stageManagerDrumRollCenteredViewportAndGroupingSplit() {
        let now = Date()
        let s1 = WindowSearchResult(entry: Self.makeEntry(id: "s1", cgWindowID: 1, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1", date: now))
        let s2 = WindowSearchResult(entry: Self.makeEntry(id: "s2", cgWindowID: 2, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2", date: now.addingTimeInterval(-1)))
        let s3 = WindowSearchResult(entry: Self.makeEntry(id: "s3", cgWindowID: 3, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 3", date: now.addingTimeInterval(-2)))
        let x1 = WindowSearchResult(entry: Self.makeEntry(id: "x1", cgWindowID: 4, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Wintch", date: now.addingTimeInterval(-3)))

        // 1 枚: 最小限のコンパクト高さかつ中央配置
        let oneLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1],
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        #expect(oneLayout.sections.count == 1)
        #expect(oneLayout.viewportHeight == SwitcherStageManagerLayout.cardBodyHeight + SwitcherStageManagerLayout.scrollVerticalPadding * 2)
        #expect(oneLayout.isOverflowingViewport == false)
        #expect(abs((oneLayout.contentTopOffsetY + oneLayout.selectedCardCenterY) - (oneLayout.viewportHeight / 2.0)) <= 0.5)

        // 2 枚（単体）: 偶数枚でも選択カード中心基準で上下対称な高さになり、選択カードが厳密に縦中央へ配置される
        let twoLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, x1],
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 852
        )
        #expect(twoLayout.sections.map { $0.items[0].index } == [1, 0])
        #expect(twoLayout.viewportHeight < 852)
        #expect(twoLayout.viewportHeight > oneLayout.viewportHeight)
        #expect(twoLayout.isOverflowingViewport == false)
        #expect(abs((twoLayout.contentTopOffsetY + twoLayout.selectedCardCenterY) - (twoLayout.viewportHeight / 2.0)) <= 0.5)
        #expect(twoLayout.forwardStepDistance == SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(twoLayout.backwardStepDistance == SwitcherStageManagerLayout.defaultCardStepDistance)

        // グルーピング ON かつループ境界で Safari 3 枚が上 1 枚（s3）・下 2 枚（s1, s2）に分断されるケース（x1 選択中）
        let splitLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, s2, s3, x1],
            selectedIndex: 3,
            isGrouped: true,
            maxViewportHeight: 852
        )
        #expect(splitLayout.sections.count == 3)
        // 上側へ分断された 1 枚（s3）は単体カード扱い
        #expect(splitLayout.sections[0].isMultiWindowGroup == false)
        #expect(splitLayout.sections[0].items.map(\.index) == [2])
        // 中央の選択カード（x1）は単体カード扱い
        #expect(splitLayout.sections[1].isMultiWindowGroup == false)
        #expect(splitLayout.sections[1].items.map(\.index) == [3])
        // 下側で連続する 2 枚（s1, s2）はグループ枠として束ねられる
        #expect(splitLayout.sections[2].isMultiWindowGroup == true)
        #expect(splitLayout.sections[2].items.map(\.index) == [0, 1])
        #expect(abs((splitLayout.contentTopOffsetY + splitLayout.selectedCardCenterY) - (splitLayout.viewportHeight / 2.0)) <= 0.5)

        // グルーピング ON で複数ウィンドウグループ内のカード（s2: index 1）を選択中
        let inGroupLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, s2, s3, x1],
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 852
        )
        #expect(inGroupLayout.sections.count == 2)
        #expect(inGroupLayout.sections[0].isMultiWindowGroup == true)
        #expect(inGroupLayout.sections[0].items.map(\.index) == [0, 1, 2])
        #expect(inGroupLayout.sections[1].isMultiWindowGroup == false)
        #expect(inGroupLayout.sections[1].items.map(\.index) == [3])
        #expect(abs((inGroupLayout.contentTopOffsetY + inGroupLayout.selectedCardCenterY) - (inGroupLayout.viewportHeight / 2.0)) <= 0.5)
        // グループ内カード間のステップ距離（146 + 12 = 158pt）が正確に反映されること
        let expectedGroupStep = SwitcherStageManagerLayout.cardBodyHeight + SwitcherStageManagerLayout.groupCardSpacing
        #expect(inGroupLayout.forwardStepDistance == expectedGroupStep)
        #expect(inGroupLayout.backwardStepDistance == expectedGroupStep)

        // 多数枚（15 枚）で最大高さ（600pt）を超過する場合: 上限クランプ・オーバーフロー検知・選択カード中央固定・オーバースキャン削減
        let manyResults: [WindowSearchResult] = (0..<15).map { idx -> WindowSearchResult in
            let entry = Self.makeEntry(
                id: "w\(idx)",
                cgWindowID: UInt32(100 + idx),
                pid: Int32(100 + idx),
                bundleIdentifier: "dev.example.app\(idx)",
                appName: "App\(idx)",
                title: "Window \(idx)",
                date: now.addingTimeInterval(TimeInterval(-idx))
            )
            return WindowSearchResult(entry: entry)
        }
        let overflowLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: manyResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 600
        )
        #expect(overflowLayout.viewportHeight == 600)
        #expect(overflowLayout.isOverflowingViewport == true)
        #expect(abs((overflowLayout.contentTopOffsetY + overflowLayout.selectedCardCenterY) - 300.0) <= 0.5)
        #expect(overflowLayout.sections.contains(where: { $0.containsSelectedIndex(0) }))
        #expect(overflowLayout.sections.count < 15)
    }

    /// ViewModel のステップ方向追跡・モード別ドラムロール適用範囲・多数枚時の NSHostingView 高さクランプを検証する
    @Test("通常スイッチャーのみドラムロールが適用され、キー移動方向追跡と多数枚時の高さ上限が仕様通り動作する")
    @MainActor
    func stageManagerDrumRollDirectionTrackingAndModeScope() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = (0..<12).map { idx -> RawWindowCandidate in
            let timestamp = now.addingTimeInterval(TimeInterval(-idx))
            return RawWindowCandidate(
                id: "w\(idx)",
                cgWindowID: UInt32(700 + idx),
                pid: Int32(700 + idx),
                bundleIdentifier: "dev.example.app\(idx)",
                applicationName: "App\(idx)",
                title: "Window \(idx)",
                lastActivatedAt: timestamp
            )
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 通常スイッチャー起動: 初期表示はステップ 0・ドラムロール有効
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectionStepSequence == 0)
        #expect(viewModel.lastSelectionStepDirection == 0)

        let normalStageView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(normalStageView.usesDrumRollLayout == true)

        // Tab（次へ）で +1、Shift+Tab（前へ）で -1 が記録され、選択更新と同期してスライド開始オフセットが設定されること
        let expectedStep = SwitcherStageManagerLayout.defaultCardStepDistance
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectionStepSequence == 1)
        #expect(viewModel.lastSelectionStepDirection == 1)
        #expect(viewModel.drumRollSlideOffsetY == expectedStep)

        // スライド復帰完了前に続けて Tab を押した場合は残り移動量へ加算され、途切れず連続移動すること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectionStepSequence == 2)
        #expect(viewModel.lastSelectionStepDirection == 1)
        #expect(viewModel.drumRollSlideOffsetY == expectedStep * 2)

        // 最新トークンで復帰開始するとモデル値が 0 へ戻る（画面上は 0.16 秒かけて減衰中）
        let activeToken = viewModel.drumRollSlideToken
        viewModel.completeDrumRollSlideOffsetIfCurrent(token: activeToken)
        #expect(viewModel.drumRollSlideOffsetY == 0)

        // 2 ステップ前進の復帰開始直後に 1 ステップ逆戻り（Shift+Tab）すると、残存オフセット（約 +2step）と -1step が合成されワープせず連続位置になること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectionStepSequence == 3)
        #expect(viewModel.lastSelectionStepDirection == -1)
        #expect(viewModel.drumRollSlideOffsetY > 0)
        #expect(viewModel.drumRollSlideOffsetY <= expectedStep)

        // 前回スライドが完全に終了した状態から Shift+Tab（前へ）を押すと、負のオフセット（-step）から下方向へスライドすること
        viewModel.resetDrumRollSlideOffset()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectionStepSequence == 4)
        #expect(viewModel.lastSelectionStepDirection == -1)
        #expect(viewModel.drumRollSlideOffsetY == -expectedStep)

        // 多数枚時でも NSHostingView の実測高さが maxScrollHeight を超えないこと（overlay による膨張防止）
        let hostingView = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        hostingView.layoutSubtreeIfNeeded()
        #expect(hostingView.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(hostingView.fittingSize.height.rounded() == normalStageView.maxScrollHeight.rounded())

        // 検索ランチャーへ切り替えた場合はドラムロールが無効化され従来リストスクロールを維持すること
        viewModel.cancel()
        #expect(viewModel.selectionStepSequence == 0)
        #expect(viewModel.lastSelectionStepDirection == 0)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let launcherStageView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(launcherStageView.usesDrumRollLayout == false)
    }

    /// 通常スイッチャーのステージマネージャ型（.leftCentered）でパネル高さが変化しても左端 X と縦中央 Y が維持されることを検証する
    @Test("SwitcherPanel が通常スイッチャーのステージマネージャ型（leftCentered）リサイズ時に左端と縦中央を維持する")
    @MainActor
    func switcherPanelLeftCenteredPreservesVerticalCenterOnResize() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 801, pid: 10, applicationName: "Safari", title: "One", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 802, pid: 20, applicationName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "w3", cgWindowID: 803, pid: 30, applicationName: "Terminal", title: "Three", lastActivatedAt: now.addingTimeInterval(-2))
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        let panel = SwitcherPanel(contentView: SwitcherContentView(viewModel: viewModel))
        panel.show(
            mode: .normal,
            activateApp: false,
            makeKeyWindow: false,
            verticalPlacement: .leftCentered
        )
        defer { panel.hidePanel(restorePreviousApp: false) }

        #expect(SwitcherPanelVerticalPlacement.leftCentered.isVerticallyCenteredOnResize == true)
        #expect(SwitcherPanelVerticalPlacement.leftUpperAnchored.isVerticallyCenteredOnResize == false)

        let initialLeftX = panel.frame.minX.rounded()
        let initialCenterY = panel.frame.midY.rounded()

        // ウィンドウ終了等でパネル高さが縮んだ場合も左端 X と縦中央 Y が維持されること
        panel.updateAnchoredSize(to: CGSize(width: SwitcherPanelLayout.stageManagerPanelWidth, height: 182))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        #expect(panel.frame.minX.rounded() == initialLeftX)
        #expect(panel.frame.height.rounded() == 182)
        #expect(abs(panel.frame.midY.rounded() - initialCenterY) <= 1.0)
    }

    /// ドラムロールの連続キー移動時の推定残りオフセット・開始オフセット引き継ぎ・不透明度およびフェード比率計算を検証する
    @Test("ドラムロールの連続移動オフセット・退場登場不透明度・上下端フェード比率が仕様通り算出される")
    func stageManagerDrumRollContinuousOffsetAndFadeMath() {
        let step = SwitcherStageManagerLayout.defaultCardStepDistance
        let duration = SwitcherStageManagerLayout.drumRollSlideDuration

        // 初回移動・前回完了後はそのまま 1 ステップ分のオフセットになること
        #expect(
            SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
                stepOffset: step,
                previousStartOffset: 0,
                elapsedTime: nil,
                duration: duration
            ) == step
        )
        #expect(
            SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
                stepOffset: step,
                previousStartOffset: step,
                elapsedTime: duration,
                duration: duration
            ) == step
        )

        // アニメーション未開始の連続押下では前回オフセット全量が加算されること
        #expect(
            SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
                stepOffset: step,
                previousStartOffset: step,
                elapsedTime: nil,
                duration: duration
            ) == step * 2
        )

        // アニメーション途中の連続押下では減衰後の残り分が加算され、step より大きく step * 2 より小さい値になること
        let midStep = SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
            stepOffset: step,
            previousStartOffset: step,
            elapsedTime: duration * 0.5,
            duration: duration
        )
        #expect(midStep > step)
        #expect(midStep < step * 2)

        // 高速連打で過剰に累積した場合は最大倍率でクランプされること
        let clamped = SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
            stepOffset: step,
            previousStartOffset: step * 4,
            elapsedTime: nil,
            duration: duration
        )
        #expect(clamped == step * SwitcherStageManagerLayout.drumRollMaxAccumulatedStepMultiplier)

        // 退場・登場カード不透明度は 0.0〜1.0 へクランプされ、退場は 1→0、登場は 0→1 へ変化すること
        #expect(SwitcherStageManagerLayout.drumRollExitingOpacity(progress: -0.2) == 1.0)
        #expect(SwitcherStageManagerLayout.drumRollExitingOpacity(progress: 0.0) == 1.0)
        #expect(SwitcherStageManagerLayout.drumRollExitingOpacity(progress: 0.5) == 0.5)
        #expect(SwitcherStageManagerLayout.drumRollExitingOpacity(progress: 1.0) == 0.0)
        #expect(SwitcherStageManagerLayout.drumRollExitingOpacity(progress: 1.4) == 0.0)

        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: -0.2) == 0.0)
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 0.0) == 0.0)
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 0.5) == 0.5)
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 1.0) == 1.0)
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 1.4) == 1.0)

        // 上下端ソフトフェード比率: 非超過時は上下余白（scrollVerticalPadding）内に収まり、超過時は広めのフェード帯になること
        let nonOverflowFade = SwitcherStageManagerLayout.drumRollEdgeFadeFraction(
            viewportHeight: 506,
            isOverflowing: false
        )
        let overflowFade = SwitcherStageManagerLayout.drumRollEdgeFadeFraction(
            viewportHeight: 600,
            isOverflowing: true
        )
        #expect(nonOverflowFade > 0)
        #expect(nonOverflowFade * 506 < Double(SwitcherStageManagerLayout.scrollVerticalPadding))
        #expect(overflowFade > nonOverflowFade)
        #expect(overflowFade <= 0.14)
    }

    /// 1 枚・2 枚・3 枚・6 枚（片側超過）・12 枚（両側超過）・グルーピング ON・逆方向移動での退場／登場遷移算出を検証する
    @Test("ドラムロール遷移算出が各枚数・移動方向・グルーピング条件で退場カード座標と登場 ID を正しく決定する")
    func stageManagerDrumRollTransitionResolutionAcrossCardCounts() {
        let now = Date()
        /// テスト用のダミー検索結果配列を生成する
        /// - Parameters:
        ///   - count: 生成するウィンドウ件数
        ///   - sameApp: 全ウィンドウを同一アプリ（Safari）として扱うかどうか
        /// - Returns: 生成された `WindowSearchResult` の配列
        func makeResults(_ count: Int, sameApp: Bool = false) -> [WindowSearchResult] {
            (0..<count).map { (idx: Int) -> WindowSearchResult in
                let pid: Int32 = sameApp ? 50 : Int32(50 + idx)
                let bundleIdentifier = sameApp ? "com.apple.Safari" : "dev.example.app\(idx)"
                let appName = sameApp ? "Safari" : "App\(idx)"
                let entry = Self.makeEntry(
                    id: "w\(idx)",
                    cgWindowID: UInt32(900 + idx),
                    pid: pid,
                    bundleIdentifier: bundleIdentifier,
                    appName: appName,
                    title: "Window \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
                return WindowSearchResult(entry: entry)
            }
        }

        // 1. 1 枚のみ: 遷移なし
        let oneResults = makeResults(1)
        let oneLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: oneResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        #expect(
            SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: oneLayout,
                nextLayout: oneLayout,
                direction: 1,
                previousSlideOffset: 0,
                resolvedSlideOffset: SwitcherStageManagerLayout.defaultCardStepDistance
            ) == nil
        )

        // 2. 2 枚（中央 1・下 1）: Tab（上方向）で中央カードが上端へ退場し下側がフェードイン、Shift+Tab で対称動作
        let twoResults = makeResults(2)
        let twoPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: twoResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let twoNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: twoResults,
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let twoForwardOffset = twoNext.forwardStepDistance
        let twoForwardTransition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: twoPrev,
            nextLayout: twoNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: twoForwardOffset
        )
        #expect(twoForwardTransition?.exitingEdge == .top)
        #expect(twoForwardTransition?.exitingCard?.result.entry.id == "w0")
        #expect(twoForwardTransition?.enteringWindowID == "w0")
        // 開始フレーム位置が移動前の先頭（中央）カード位置と一致し、終了位置は 1 ステップ上になること
        if let t = twoForwardTransition, let prevTopY = twoPrev.firstCardTopY {
            #expect(abs((t.exitingCardTargetY + twoForwardOffset) - prevTopY) <= 0.5)
            #expect(t.exitingCardTargetY < prevTopY)
        }

        let twoBackwardOffset = -twoNext.backwardStepDistance
        let twoBackwardTransition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: twoPrev,
            nextLayout: twoNext,
            direction: -1,
            previousSlideOffset: 0,
            resolvedSlideOffset: twoBackwardOffset
        )
        #expect(twoBackwardTransition?.exitingEdge == .bottom)
        #expect(twoBackwardTransition?.exitingCard?.result.entry.id == "w1")
        #expect(twoBackwardTransition?.enteringWindowID == "w1")
        if let t = twoBackwardTransition, let prevBottomY = twoPrev.lastCardTopY {
            #expect(abs((t.exitingCardTargetY + twoBackwardOffset) - prevBottomY) <= 0.5)
            #expect(t.exitingCardTargetY > prevBottomY)
        }

        // 3. 3 枚: Tab で上端退場・下端登場、Shift+Tab で下端退場・上端登場
        let threeResults = makeResults(3)
        let threePrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: threeResults,
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let threeNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: threeResults,
            selectedIndex: 2,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let threeForward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: threePrev,
            nextLayout: threeNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: threeNext.forwardStepDistance
        )
        #expect(threeForward?.exitingEdge == .top)
        #expect(threeForward?.exitingCard?.result.entry.id == "w0")
        #expect(threeForward?.enteringWindowID == "w0")

        let threeBackTarget = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: threeResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let threeBackward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: threePrev,
            nextLayout: threeBackTarget,
            direction: -1,
            previousSlideOffset: 0,
            resolvedSlideOffset: -threeBackTarget.backwardStepDistance
        )
        #expect(threeBackward?.exitingEdge == .bottom)
        #expect(threeBackward?.exitingCard?.result.entry.id == "w2")
        #expect(threeBackward?.enteringWindowID == "w2")

        // 4. 6 枚（偶数・maxViewportHeight 852 で下側超過・上側ビューポート内収まり）: Tab 時に上端カードが退場生成されること
        let sixResults = makeResults(6)
        let sixPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: sixResults,
            selectedIndex: 2,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let sixNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: sixResults,
            selectedIndex: 3,
            isGrouped: false,
            maxViewportHeight: 852
        )
        #expect(sixPrev.isOverflowingViewport == true)
        let sixForward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: sixPrev,
            nextLayout: sixNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: sixNext.forwardStepDistance
        )
        #expect(sixForward?.exitingEdge == .top)
        #expect(sixForward?.exitingCard?.result.entry.id == "w0")

        // 5. 12 枚（両側超過・オーバースキャン削減）: リング先頭・末尾は画面外のため一時退場・登場カードは不要（nil）
        let twelveResults = makeResults(12)
        let twelvePrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: twelveResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 600
        )
        let twelveNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: twelveResults,
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 600
        )
        #expect(twelvePrev.isFirstRingCardIncluded == false)
        #expect(twelveNext.isLastRingCardIncluded == false)
        #expect(
            SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: twelvePrev,
                nextLayout: twelveNext,
                direction: 1,
                previousSlideOffset: 0,
                resolvedSlideOffset: twelveNext.forwardStepDistance
            ) == nil
        )

        // 6. グルーピング ON: 複数ウィンドウグループ先頭カードが退場する際、グループ内表示ロールと開始 Y が一致すること
        let groupedResults = makeResults(4, sameApp: true)
        let groupedPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let groupedNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 2,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let groupedForward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: groupedPrev,
            nextLayout: groupedNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: groupedNext.forwardStepDistance
        )
        #expect(groupedForward?.exitingCard?.result.entry.id == "w0")
        #expect(groupedForward?.exitingCardPresentation.showsOverlayAppIcon == false)
        if let t = groupedForward, let prevTopY = groupedPrev.firstCardTopY {
            #expect(abs((t.exitingCardTargetY + groupedNext.forwardStepDistance) - prevTopY) <= 0.5)
        }

        // 7. 逆方向連打で残存オフセットが移動方向と逆向きになった場合は退場カードが逆走しないよう nil を返すこと
        #expect(
            SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: threePrev,
                nextLayout: threeBackTarget,
                direction: -1,
                previousSlideOffset: 300,
                resolvedSlideOffset: 120
            ) == nil
        )
    }

    /// ViewModel 上でのドラムロール遷移生成・フェード進捗・トークン完了破棄・連打・グルーピング切替／キャンセル時リセットを検証する
    @Test("SwitcherViewModel がドラムロール移動時の退場・登場フェード状態と完了・リセット制御を正しく管理する")
    @MainActor
    func switcherViewModelManagesDrumRollTransitionLifecycle() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 951, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "One", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 952, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "w3", cgWindowID: 953, pid: 30, bundleIdentifier: "com.apple.Terminal", applicationName: "Terminal", title: "Three", lastActivatedAt: now.addingTimeInterval(-2))
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 初期表示時は遷移なし・進捗 1.0（静止状態）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)
        #expect(viewModel.drumRollSlideOffsetY == 0)

        // Tab（次へ）で 1 -> 2 へ移動: 移動前の先頭 w1 が退場カード、移動後の末尾 w1 が登場 ID として設定されること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 2)
        #expect(viewModel.drumRollSlideOffsetY == SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(viewModel.drumRollTransition?.exitingEdge == .top)
        #expect(viewModel.drumRollTransition?.exitingCard?.result.entry.id == "w1")
        #expect(viewModel.drumRollTransition?.enteringWindowID == "w1")
        #expect(viewModel.drumRollTransitionProgress == 0.0)
        let firstToken = viewModel.drumRollSlideToken

        // 遷移中であっても NSHostingView の高さがビューポート高さを超えて膨張しないこと
        let stageView = SwitcherStageManagerView(viewModel: viewModel)
        let expectedViewportHeight = stageView.drumRollLayout.viewportHeight
        let hostingView = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        hostingView.layoutSubtreeIfNeeded()
        #expect(hostingView.fittingSize.height.rounded() == expectedViewportHeight.rounded())

        // 連続してもう 1 回 Tab を押した場合、新しいトークンが発行され古いトークンの完了コールバックは無視されること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let secondToken = viewModel.drumRollSlideToken
        #expect(secondToken != firstToken)
        #expect(viewModel.drumRollTransition?.exitingCard?.result.entry.id == "w2")
        #expect(viewModel.drumRollTransitionProgress == 0.0)

        viewModel.completeDrumRollSlideOffsetIfCurrent(token: firstToken)
        viewModel.finishDrumRollTransitionIfCurrent(token: firstToken)
        #expect(viewModel.drumRollTransition != nil)
        #expect(viewModel.drumRollTransitionProgress == 0.0)

        // 最新トークンで復帰開始すると offset=0・progress=1.0 になり、完了通知で一時退場カードが破棄されること
        viewModel.completeDrumRollSlideOffsetIfCurrent(token: secondToken)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransitionProgress == 1.0)
        #expect(viewModel.drumRollTransition != nil)

        viewModel.finishDrumRollTransitionIfCurrent(token: secondToken)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)

        // Shift+Tab（前へ）で下端退場・上端登場が設定され、グルーピング切替で即座にリセットされること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.drumRollTransition?.exitingEdge == .bottom)
        #expect(viewModel.drumRollTransitionProgress == 0.0)

        viewModel.updateNormalSwitcherGrouping(true)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)
        #expect(viewModel.drumRollSlideOffsetY == 0)

        // キャンセル時にも確実にリセットされること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.drumRollTransition != nil)
        viewModel.cancel()
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)
    }
}
