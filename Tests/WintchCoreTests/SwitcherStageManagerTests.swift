import AppKit
import CoreGraphics
import Foundation
import QuartzCore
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

        // 横幅計算（標準 248pt・狭幅 85% クランプ・極小画面保護 200pt・異常値フォールバック）
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 1440) == 248)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 2560) == 248)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 280) == 238)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 250) == 213)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 220) == 200)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 180) == 180)
        #expect(SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: 0) == 248)

        // 左配置 Dock があるディスプレイ領域（minX = 70）での原点算出
        let visibleFrame = CGRect(x: 70, y: 20, width: 1370, height: 860)
        let smallPanel = CGSize(width: 248, height: 320)
        let tallPanel = CGSize(width: 248, height: 640)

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

        // 単体カードとグループ内カードの縦ライン座標（サムネイル左端 6pt・タイトル開始位置 37pt）が一致すること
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

    /// ドラムロールレイアウトの中央固定・枚数に応じた対称高さ・グループ単位リング非分断（スタック化）・多数枚クリップを検証する
    @Test("ステージマネージャ型のドラムロールレイアウトが選択カード中央固定・対称高さ・グループ単位リング非分断・上限クランプを正しく計算する")
    func stageManagerDrumRollCenteredViewportAndGroupingRing() {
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

        // グルーピング ON かつ単体アプリ（x1）選択中: アプリグループ単位の環状リングにより Safari 3 枚が上下分断されず 1 つの折りたたみスタックとしてまとまる
        let collapsedGroupLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, s2, s3, x1],
            selectedIndex: 3,
            isGrouped: true,
            maxViewportHeight: 852
        )
        #expect(collapsedGroupLayout.sections.count == 2)
        // 中央の選択カード（x1）は単体カード扱い
        #expect(collapsedGroupLayout.sections[0].isMultiWindowGroup == false)
        #expect(collapsedGroupLayout.sections[0].isCollapsed == false)
        #expect(collapsedGroupLayout.sections[0].items.map(\.index) == [3])
        // 非選択の Safari 3 枚は分断されずに 1 つの折りたたみスタックとして下側へ配置される
        #expect(collapsedGroupLayout.sections[1].isMultiWindowGroup == true)
        #expect(collapsedGroupLayout.sections[1].isCollapsed == true)
        #expect(collapsedGroupLayout.sections[1].isCollapsedStack == true)
        #expect(collapsedGroupLayout.sections[1].items.map(\.index) == [0, 1, 2])
        #expect(abs((collapsedGroupLayout.contentTopOffsetY + collapsedGroupLayout.selectedCardCenterY) - (collapsedGroupLayout.viewportHeight / 2.0)) <= 0.5)

        // グルーピング ON で複数ウィンドウグループ内のカード（s2: index 1）を選択中: 選択中グループのみ展開される
        let inGroupLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, s2, s3, x1],
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 852
        )
        #expect(inGroupLayout.sections.count == 2)
        #expect(inGroupLayout.sections[0].isMultiWindowGroup == true)
        #expect(inGroupLayout.sections[0].isCollapsed == false)
        #expect(inGroupLayout.sections[0].isExpandedMultiWindowGroup == true)
        #expect(inGroupLayout.sections[0].items.map(\.index) == [0, 1, 2])
        #expect(inGroupLayout.sections[1].isMultiWindowGroup == false)
        #expect(inGroupLayout.sections[1].isCollapsed == false)
        #expect(inGroupLayout.sections[1].items.map(\.index) == [3])
        #expect(abs((inGroupLayout.contentTopOffsetY + inGroupLayout.selectedCardCenterY) - (inGroupLayout.viewportHeight / 2.0)) <= 0.5)
        // グループ内カード間のステップ距離（114 + 9 = 123pt）が正確に反映されること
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

        // 5. 15 枚（両側超過・オーバースキャン削減）: リング先頭・末尾は画面外のため一時退場・登場カードは不要（nil）
        let fifteenResults = makeResults(15)
        let fifteenPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: fifteenResults,
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 520
        )
        let fifteenNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: fifteenResults,
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 520
        )
        #expect(fifteenPrev.isFirstRingCardIncluded == false)
        #expect(fifteenNext.isLastRingCardIncluded == false)
        #expect(
            SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: fifteenPrev,
                nextLayout: fifteenNext,
                direction: 1,
                previousSlideOffset: 0,
                resolvedSlideOffset: fifteenNext.forwardStepDistance
            ) == nil
        )

        // 6. グルーピング ON（同一アプリ 1 グループ内移動）: グループ順序が回転しないため不要な退場・登場フェードは生成されない
        let singleGroupResults = makeResults(4, sameApp: true)
        let singleGroupPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: singleGroupResults,
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let singleGroupNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: singleGroupResults,
            selectedIndex: 2,
            isGrouped: true,
            maxViewportHeight: 852
        )
        #expect(
            SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: singleGroupPrev,
                nextLayout: singleGroupNext,
                direction: 1,
                previousSlideOffset: 0,
                resolvedSlideOffset: singleGroupNext.forwardStepDistance
            ) == nil
        )

        // 6b. グルーピング ON（3 グループの境界跨ぎ移動）: リング端の折りたたみスタックセクションが退場・登場対象となること
        let multiGroupResults = [
            WindowSearchResult(entry: Self.makeEntry(id: "g0-0", cgWindowID: 910, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "S1", date: now)),
            WindowSearchResult(entry: Self.makeEntry(id: "g0-1", cgWindowID: 911, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "S2", date: now.addingTimeInterval(-1))),
            WindowSearchResult(entry: Self.makeEntry(id: "g1-0", cgWindowID: 912, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "X1", date: now.addingTimeInterval(-2))),
            WindowSearchResult(entry: Self.makeEntry(id: "g1-1", cgWindowID: 913, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "X2", date: now.addingTimeInterval(-3))),
            WindowSearchResult(entry: Self.makeEntry(id: "g2-0", cgWindowID: 914, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F1", date: now.addingTimeInterval(-4))),
            WindowSearchResult(entry: Self.makeEntry(id: "g2-1", cgWindowID: 915, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F2", date: now.addingTimeInterval(-5)))
        ]
        // Xcode（g1-1: index 3）から Finder（g2-0: index 4）へグループ境界を跨いで前進
        let crossGroupPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: multiGroupResults,
            selectedIndex: 3,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let crossGroupNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: multiGroupResults,
            selectedIndex: 4,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let crossGroupTransition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: crossGroupPrev,
            nextLayout: crossGroupNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: crossGroupNext.forwardStepDistance
        )
        #expect(crossGroupTransition?.exitingEdge == .top)
        #expect(crossGroupTransition?.exitingSection?.isCollapsedStack == true)
        #expect(crossGroupTransition?.exitingSection?.applicationName == "Safari")
        #expect(crossGroupTransition?.enteringSectionID == crossGroupNext.sections.last?.id)
        if let t = crossGroupTransition, let prevSectionTopY = crossGroupPrev.firstSectionTopY {
            #expect(abs((t.exitingSectionTargetY + crossGroupNext.forwardStepDistance) - prevSectionTopY) <= 0.5)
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

    /// ひと回り縮小後のステージマネージャ型寸法定数・最大サムネイル幅・縦ライン揃え整合性を検証する
    @Test("ステージマネージャ型の縮小後レイアウト寸法と単体・グループ間の縦ライン揃えが仕様通り一致する")
    func stageManagerShrunkLayoutDimensionsAndAlignment() {
        #expect(SwitcherPanelLayout.stageManagerPanelWidth == 248)
        #expect(SwitcherPanelLayout.absoluteMinStageManagerPanelWidth == 200)
        #expect(SwitcherStageManagerLayout.previewHeight == 104)
        #expect(SwitcherStageManagerLayout.overlayAppIconSize == 32)
        #expect(SwitcherStageManagerLayout.standaloneThumbnailLeadingPadding == 6)
        #expect(SwitcherStageManagerLayout.groupInnerPadding == 6)
        #expect(SwitcherStageManagerLayout.overlayIconTitleSpacing == 5)
        #expect(SwitcherStageManagerLayout.cardBottomOverhang == 10)
        #expect(SwitcherStageManagerLayout.cardBodyHeight == 114)
        #expect(SwitcherStageManagerLayout.sectionSpacing == 12)
        #expect(SwitcherStageManagerLayout.groupCardSpacing == 9)
        #expect(SwitcherStageManagerLayout.scrollLeadingPadding == 14)
        #expect(SwitcherStageManagerLayout.scrollTrailingPadding == 30)
        #expect(SwitcherStageManagerLayout.scrollVerticalPadding == 14)
        #expect(SwitcherStageManagerLayout.defaultCardStepDistance == 126)

        // 単体カードとグループ内カードのサムネイル最大幅・縦ライン揃えを確認
        let standaloneMaxWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            isMultiWindowGroup: false
        )
        let groupedMaxWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            isMultiWindowGroup: true
        )
        #expect(standaloneMaxWidth == 198)
        #expect(groupedMaxWidth == 192)
        #expect(SwitcherStageManagerLayout.groupedTailTitleLeadingInset == 31)
        #expect(
            SwitcherStageManagerLayout.groupInnerPadding + SwitcherStageManagerLayout.groupedTailTitleLeadingInset
                == SwitcherStageManagerLayout.overlayAppIconSize + SwitcherStageManagerLayout.overlayIconTitleSpacing
        )

        // 横長・縦長サムネイルが新しい最大枠内にアスペクト比維持で収まること
        let wideFitted = SwitcherStageManagerLayout.fittedThumbnailSize(
            imageSize: CGSize(width: 1920, height: 1080),
            maxWidth: groupedMaxWidth,
            maxHeight: SwitcherStageManagerLayout.previewHeight
        )
        #expect(wideFitted.height == 104)
        #expect(wideFitted.width == 185)

        let portraitFitted = SwitcherStageManagerLayout.fittedThumbnailSize(
            imageSize: CGSize(width: 600, height: 1200),
            maxWidth: groupedMaxWidth,
            maxHeight: SwitcherStageManagerLayout.previewHeight
        )
        #expect(portraitFitted.height == 104)
        #expect(portraitFitted.width == 52)
    }

    /// 共通消失点による全体 3D パース変換の 1 点透視幾何学・左辺軸揃え・グループ背面枠整合・Reduce Motion・極端位置クランプを検証する
    @Test("共通消失点 3D 射影変換が中央対称・上部右下がり・下部右上がり・同一消失点収束・背面枠整合・クランプを満たす")
    func stageManagerSharedVanishingPointProjectionGeometry() {
        /// 投影後の水平辺 2 点（パネル座標系）を結ぶ直線と x = targetX の交点 Y を算出するヘルパー
        /// - Parameters:
        ///   - targetX: 交点を求める X 座標
        ///   - p0: 直線上の始点
        ///   - p1: 直線上の終点
        /// - Returns: 指定 X 座標における直線上の Y 座標
        func lineY(atX targetX: CGFloat, from p0: CGPoint, to p1: CGPoint) -> CGFloat {
            let dx = p1.x - p0.x
            let slope = (p1.y - p0.y) / dx
            return p0.y + slope * (targetX - p0.x)
        }

        let viewportHeight: CGFloat = 600
        let vanishingPointY = viewportHeight / 2.0
        let cameraDistance = SwitcherStageManagerLayout.sharedPerspectiveCameraDistance
        let normalAngle = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: false
        ).rotationDegrees
        let reducedAngle = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: true
        ).rotationDegrees

        let cardHeight = SwitcherStageManagerLayout.previewHeight
        let wideWidth: CGFloat = 192
        let portraitWidth: CGFloat = 60
        let expectedVanishingX = cameraDistance / tan(CGFloat(normalAngle * .pi / 180.0))

        // 1. 縦中央カード: 左辺不動・右辺縮小・上下対称
        let centerTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: vanishingPointY,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let centerTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: centerTransform)
        let centerBL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: cardHeight), using: centerTransform)
        let centerTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: centerTransform)
        let centerBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: cardHeight), using: centerTransform)

        #expect(abs(centerTL.x) < 0.001)
        #expect(abs(centerTL.y) < 0.001)
        #expect(abs(centerBL.x) < 0.001)
        #expect(abs(centerBL.y - cardHeight) < 0.001)
        #expect(centerTR.x > 0 && centerTR.x < wideWidth)
        #expect(abs(centerTR.x - centerBR.x) < 0.001)
        // 中央カードは上辺の下がり幅と下辺の上がり幅が厳密に対称
        #expect(centerTR.y > 0)
        #expect(centerBR.y < cardHeight)
        #expect(abs(centerTR.y - (cardHeight - centerBR.y)) < 0.001)

        // 2. 中央より上のカード: 上辺・下辺ともに右下がり（右端 Y > 左端 Y）
        let topCardCenterY: CGFloat = 110
        let topCardMinY = topCardCenterY - cardHeight / 2.0
        let topTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: topCardCenterY,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let topTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: topTransform)
        let topBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: cardHeight), using: topTransform)
        #expect(topTR.y > 0)
        #expect(topBR.y > cardHeight)
        #expect(topTR.y > (topBR.y - cardHeight))

        // 3. 中央より下のカード: 上辺・下辺ともに右上がり（右端 Y < 左端 Y）
        let bottomCardCenterY: CGFloat = 490
        let bottomCardMinY = bottomCardCenterY - cardHeight / 2.0
        let bottomTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: bottomCardCenterY,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let bottomTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: bottomTransform)
        let bottomBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: cardHeight), using: bottomTransform)
        #expect(bottomTR.y < 0)
        #expect(bottomBR.y < cardHeight)
        #expect(abs(bottomBR.y - cardHeight) > abs(bottomTR.y))

        // 4. 上部・中央・下部・縦長すべての水平辺延長線が同一の共通消失点 (expectedVanishingX, viewportHeight / 2) へ収束する
        let portraitTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: topCardCenterY,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let portraitTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: portraitTransform)
        let portraitTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: portraitWidth, y: 0), using: portraitTransform)
        #expect(abs(portraitTL.x) < 0.001)

        let topEdgeConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: 0, y: topCardMinY),
            to: CGPoint(x: topTR.x, y: topCardMinY + topTR.y)
        )
        let topBottomEdgeConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: 0, y: topCardMinY + cardHeight),
            to: CGPoint(x: topBR.x, y: topCardMinY + topBR.y)
        )
        let portraitTopConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: portraitTL.x, y: topCardMinY + portraitTL.y),
            to: CGPoint(x: portraitTR.x, y: topCardMinY + portraitTR.y)
        )
        let bottomEdgeConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: 0, y: bottomCardMinY + cardHeight),
            to: CGPoint(x: bottomBR.x, y: bottomCardMinY + bottomBR.y)
        )
        #expect(abs(topEdgeConvergenceY - vanishingPointY) < 0.01)
        #expect(abs(topBottomEdgeConvergenceY - vanishingPointY) < 0.01)
        #expect(abs(portraitTopConvergenceY - vanishingPointY) < 0.01)
        #expect(abs(bottomEdgeConvergenceY - vanishingPointY) < 0.01)

        // 5. グルーピング ON 時の透過背面枠（rotationAxisOffsetX = groupInnerPadding）が内部サムネイルと同一 3D 平面へ写像される
        let groupPad = SwitcherStageManagerLayout.groupInnerPadding
        let groupMinY: CGFloat = 120
        let groupHeight: CGFloat = groupPad * 2 + SwitcherStageManagerLayout.cardBodyHeight * 2 + SwitcherStageManagerLayout.groupCardSpacing
        let groupTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: groupHeight,
            elementCenterY: groupMinY + groupHeight / 2.0,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: groupPad
        )
        let firstCardThumbMinY = groupMinY + groupPad
        let firstCardTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: firstCardThumbMinY + cardHeight / 2.0,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: 0
        )
        // 内部サムネイル右上の点 (wideWidth, 0) はグループ背面枠ローカルでは (groupPad + wideWidth, groupPad) にある
        let thumbProjected = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: firstCardTransform)
        let groupProjected = SwitcherStageManagerLayout.projectPoint(CGPoint(x: groupPad + wideWidth, y: groupPad), using: groupTransform)
        // パネル座標系（サムネイル原点 X = groupPad, Y = firstCardThumbMinY、背面枠原点 X = 0, Y = groupMinY）で厳密一致すること
        #expect(abs((groupPad + thumbProjected.x) - groupProjected.x) < 0.01)
        #expect(abs((firstCardThumbMinY + thumbProjected.y) - (groupMinY + groupProjected.y)) < 0.01)

        // 6. Reduce Motion 有効時は通常時より傾き量および縮小量が控えめであること
        let reducedTopTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: topCardCenterY,
            viewportHeight: viewportHeight,
            rotationDegrees: reducedAngle
        )
        let reducedTopTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: reducedTopTransform)
        #expect(reducedTopTR.y > 0)
        #expect(reducedTopTR.y < topTR.y)
        #expect(reducedTopTR.x > topTR.x)

        // 7. 極端なスクロール位置・オーバースキャン外でも安全クランプにより反転・発散しないこと
        let extremeTopTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: -10_000,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let extremeBottomTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: 10_000,
            viewportHeight: viewportHeight,
            rotationDegrees: normalAngle
        )
        let clampedPositiveOffset = SwitcherStageManagerLayout.clampedVanishingPointOffsetY(
            elementCenterY: 10_000,
            viewportHeight: viewportHeight
        )
        #expect(clampedPositiveOffset == max(viewportHeight * SwitcherStageManagerLayout.sharedPerspectiveMaxOffsetRatio, SwitcherStageManagerLayout.sharedPerspectiveMinMaxOffset))
        for transform in [extremeTopTransform, extremeBottomTransform] {
            let pTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: transform)
            let pTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: transform)
            let pBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: cardHeight), using: transform)
            #expect(pTR.x.isFinite && pTR.y.isFinite && pBR.y.isFinite)
            #expect(pTR.x > pTL.x)
            #expect(pBR.y > pTR.y)
        }

        // 8. 異常入力（viewportHeight <= 0 / NaN / 角度 0）で安全にフォールバックすること
        let zeroViewportTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: 100,
            viewportHeight: 0,
            rotationDegrees: normalAngle
        )
        let zeroTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: 0), using: zeroViewportTransform)
        let zeroBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: wideWidth, y: cardHeight), using: zeroViewportTransform)
        #expect(abs(zeroTR.y - (cardHeight - zeroBR.y)) < 0.001)

        let zeroAngleTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: 100,
            viewportHeight: viewportHeight,
            rotationDegrees: 0
        )
        #expect(CATransform3DIsIdentity(zeroAngleTransform))
    }

    /// セクション配列から算出するコンテンツ基準 Y 座標メトリクス（単体・グループ混在）を検証する
    @Test("contentLayoutMetrics が単体・複数グループ混在セクションの各フレームとサムネイル下端 Y 座標を正確に算出する")
    func stageManagerContentLayoutMetricsForGroupedAndSingleSections() {
        let s1 = WindowSearchResult(entry: Self.makeEntry(id: "s1", cgWindowID: 1, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1"))
        let s2 = WindowSearchResult(entry: Self.makeEntry(id: "s2", cgWindowID: 2, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2"))
        let x1 = WindowSearchResult(entry: Self.makeEntry(id: "x1", cgWindowID: 3, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Project"))

        let results = [s1, s2, x1]
        let groups = WindowAppGrouping.group(results)
        let sections = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: groups
        )

        let metrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: sections)
        let pad = SwitcherStageManagerLayout.groupInnerPadding
        let cardH = SwitcherStageManagerLayout.cardBodyHeight
        let previewH = SwitcherStageManagerLayout.previewHeight
        let groupGap = SwitcherStageManagerLayout.groupCardSpacing
        let sectionGap = SwitcherStageManagerLayout.sectionSpacing

        // セクション 0（2 枚グループ）
        let groupFrame = metrics.sectionFramesByID[sections[0].id]
        let expectedGroupHeight = pad * 2 + cardH * 2 + groupGap
        #expect(groupFrame?.minY == 0)
        #expect(groupFrame?.height == expectedGroupHeight)
        #expect(groupFrame?.midY == expectedGroupHeight / 2.0)

        #expect(metrics.thumbnailBottomYByCardID[sections[0].items[0].id] == pad + previewH)
        #expect(metrics.thumbnailBottomYByCardID[sections[0].items[1].id] == pad + cardH + groupGap + previewH)

        // セクション 1（単体カード）
        let singleMinY = expectedGroupHeight + sectionGap
        let singleFrame = metrics.sectionFramesByID[sections[1].id]
        #expect(singleFrame?.minY == singleMinY)
        #expect(singleFrame?.height == cardH)
        #expect(metrics.thumbnailBottomYByCardID[sections[1].items[0].id] == singleMinY + previewH)
        #expect(metrics.totalHeight == singleMinY + cardH)
    }

    /// ViewModel がステージマネージャ型検索ランチャーのスクロール位置と実測ビューポート高さを安全に更新・リセットすることを検証する
    @Test("SwitcherViewModel がステージマネージャ型検索ランチャーのスクロール位置とビューポート高さを管理・リセットする")
    @MainActor
    func switcherViewModelManagesStageManagerLauncherScrollMetrics() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 1001, pid: 10, applicationName: "Safari", title: "One", lastActivatedAt: now)
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )

        #expect(viewModel.stageManagerLauncherScrollOriginY == 0)
        #expect(viewModel.stageManagerLauncherViewportHeight == 0)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateStageManagerLauncherScrollOriginY(-120)
        viewModel.updateStageManagerLauncherViewportHeight(640)
        #expect(viewModel.stageManagerLauncherScrollOriginY == -120)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)

        // 微小変化・不正値は無視されること
        viewModel.updateStageManagerLauncherScrollOriginY(-120.1)
        viewModel.updateStageManagerLauncherScrollOriginY(.nan)
        viewModel.updateStageManagerLauncherViewportHeight(640.2)
        viewModel.updateStageManagerLauncherViewportHeight(-10)
        viewModel.updateStageManagerLauncherViewportHeight(.infinity)
        #expect(viewModel.stageManagerLauncherScrollOriginY == -120)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)

        // クエリ変更等で先頭オフセットのみリセット可能であること
        viewModel.resetStageManagerLauncherScrollOriginY()
        #expect(viewModel.stageManagerLauncherScrollOriginY == 0)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)

        // パネルキャンセル時に両メトリクスが初期状態へリセットされること
        viewModel.updateStageManagerLauncherScrollOriginY(-48)
        viewModel.cancel()
        #expect(viewModel.stageManagerLauncherScrollOriginY == 0)
        #expect(viewModel.stageManagerLauncherViewportHeight == 0)
    }

    /// 2 レイヤー分離（captureOnly / overlayOnly）で両レイヤーのカード高さが一致し、要素が正しく分離描画されることを検証する
    @Test("StageManagerWindowCardView の captureOnly と overlayOnly が同一カード高さを保ち要素を分離描画する")
    @MainActor
    func stageManagerCardTwoLayerSeparationMatchesHeightAndSplitsElements() {
        /// ビュー階層内に指定型の要素が含まれるかを再帰探索するヘルパー
        /// - Parameters:
        ///   - value: 探索対象のビュー値
        ///   - type: 検出対象の型
        ///   - depth: 再帰深さ上限ガード
        /// - Returns: 指定型の要素が含まれる場合は true
        func containsType<T>(_ value: Any, of type: T.Type, depth: Int = 0) -> Bool {
            guard depth < 64 else { return false }
            if value is T { return true }
            for child in Mirror(reflecting: value).children {
                if containsType(child.value, of: type, depth: depth + 1) {
                    return true
                }
            }
            return false
        }

        let entry = Self.makeEntry(
            id: "s1",
            cgWindowID: 1101,
            pid: 10,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Docs"
        )
        let result = WindowSearchResult(entry: entry)
        let appIcon = NSImage(size: NSSize(width: 32, height: 32))

        let captureOnlyCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: appIcon,
            badgeLabel: "2",
            presentation: .standalone,
            renderLayer: .captureOnly,
            isSelected: false,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        let overlayOnlyCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: appIcon,
            badgeLabel: "2",
            presentation: .standalone,
            renderLayer: .overlayOnly,
            isSelected: false,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )

        // captureOnly にはスケルトンがありアイコンは含まれず、overlayOnly にはアイコンがありスケルトンは含まれない
        #expect(containsType(captureOnlyCard.body, of: WindowCaptureSkeletonView.self) == true)
        #expect(containsType(captureOnlyCard.body, of: StageManagerOverlayAppIconView.self) == false)
        #expect(containsType(overlayOnlyCard.body, of: WindowCaptureSkeletonView.self) == false)
        #expect(containsType(overlayOnlyCard.body, of: StageManagerOverlayAppIconView.self) == true)

        // 両レイヤーのレイアウト高さが cardBodyHeight と厳密に一致し、上下ズレが起きないこと
        let captureHost = NSHostingView(rootView: captureOnlyCard.frame(width: 204))
        let overlayHost = NSHostingView(rootView: overlayOnlyCard.frame(width: 204))
        captureHost.layoutSubtreeIfNeeded()
        overlayHost.layoutSubtreeIfNeeded()
        #expect(captureHost.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight)
        #expect(overlayHost.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight)
    }

    /// 折りたたみスタックの重なりレイヤー算出（最大 3 枚クランプ）・最大プレビュー幅・セクション高さ・レイアウト座標を検証する
    @Test("折りたたみスタックの重なりレイヤー算出・最大幅・1 スロット高さ計算が仕様通り動作する")
    func stageManagerCollapsedStackMetricsAndLayoutHeight() {
        // 2 枚スタック: 最前面（index 0）が +11pt・明度劣化なし、背面（index 1）が 0pt・暗色ティント 0.16
        let twoLayers = SwitcherStageManagerLayout.collapsedStackLayerMetrics(visibleCardCount: 2)
        #expect(twoLayers.count == 2)
        #expect(twoLayers[0] == SwitcherStageManagerStackLayerMetrics(layerIndex: 0, leadingOffset: 11, dimmingOpacity: 0.0))
        #expect(twoLayers[1] == SwitcherStageManagerStackLayerMetrics(layerIndex: 1, leadingOffset: 0, dimmingOpacity: 0.16))

        // 3 枚スタックおよび 5 枚（最大 3 枚クランプ）: 最奥 0pt → 中 11pt → 最前面 22pt
        let threeLayers = SwitcherStageManagerLayout.collapsedStackLayerMetrics(visibleCardCount: 3)
        let clampedFiveLayers = SwitcherStageManagerLayout.collapsedStackLayerMetrics(visibleCardCount: 5)
        #expect(threeLayers == clampedFiveLayers)
        #expect(threeLayers.count == SwitcherStageManagerLayout.maxCollapsedStackVisibleCards)
        #expect(threeLayers[0] == SwitcherStageManagerStackLayerMetrics(layerIndex: 0, leadingOffset: 22, dimmingOpacity: 0.0))
        #expect(threeLayers[1] == SwitcherStageManagerStackLayerMetrics(layerIndex: 1, leadingOffset: 11, dimmingOpacity: 0.16))
        #expect(threeLayers[2] == SwitcherStageManagerStackLayerMetrics(layerIndex: 2, leadingOffset: 0, dimmingOpacity: 0.30))

        // 最大プレビュー幅は重なりオフセット分を差し引きつつ最小幅 64pt を下回らないこと
        let standardWidth = SwitcherPanelLayout.stageManagerPanelWidth
        let baseStandaloneWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: standardWidth,
            isMultiWindowGroup: false
        )
        #expect(
            SwitcherStageManagerLayout.collapsedStackMaxPreviewWidth(
                panelWidth: standardWidth,
                visibleCardCount: 3
            ) == baseStandaloneWidth - SwitcherStageManagerLayout.collapsedStackHorizontalStep * 2
        )
        #expect(
            SwitcherStageManagerLayout.collapsedStackMaxPreviewWidth(
                panelWidth: 80,
                visibleCardCount: 3
            ) == 64
        )

        // 4 枚グループでも stackPreviewItems は先頭 3 枚に制限され、windowCount は実枚数 4 を保持すること
        let now = Date()
        let finderResults = (0..<4).map { idx in
            WindowSearchResult(
                entry: Self.makeEntry(
                    id: "f\(idx)",
                    cgWindowID: UInt32(1200 + idx),
                    pid: 40,
                    bundleIdentifier: "com.apple.finder",
                    appName: "Finder",
                    title: "Folder \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
            )
        }
        let groups = WindowAppGrouping.group(finderResults)
        let collapsedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: finderResults,
            windowGroups: groups,
            selectedIndex: nil,
            collapsesUnselectedGroups: true
        )
        #expect(collapsedSections.count == 1)
        let collapsedSection = collapsedSections[0]
        #expect(collapsedSection.isCollapsedStack == true)
        #expect(collapsedSection.showsGroupOverlayAppIcon == false)
        #expect(collapsedSection.stackPreviewItems.count == 3)
        #expect(collapsedSection.windowCount == 4)
        #expect(SwitcherStageManagerLayout.sectionHeight(for: collapsedSection) == SwitcherStageManagerLayout.cardBodyHeight)

        // contentLayoutMetrics および minimumContentHeight でスタックは 1 スロット高さ（展開グループより大幅に低い）となること
        let collapsedMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: collapsedSections)
        #expect(collapsedMetrics.totalHeight == SwitcherStageManagerLayout.cardBodyHeight)
        #expect(collapsedMetrics.sectionFramesByID[collapsedSection.id]?.height == SwitcherStageManagerLayout.cardBodyHeight)

        let expandedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: finderResults,
            windowGroups: groups,
            selectedIndex: 0,
            collapsesUnselectedGroups: true
        )
        #expect(expandedSections[0].isExpandedMultiWindowGroup == true)
        let expandedMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: expandedSections)
        #expect(expandedMetrics.totalHeight > collapsedMetrics.totalHeight)
        #expect(
            SwitcherStageManagerLayout.minimumContentHeight(
                sections: collapsedSections,
                appLaunchCount: 0,
                hasLaunchSectionHeader: false
            ) < SwitcherStageManagerLayout.minimumContentHeight(
                sections: expandedSections,
                appLaunchCount: 0,
                hasLaunchSectionHeader: false
            )
        )
    }

    /// 通常スイッチャーで複数グループを連続巡回した際、常に選択中グループのみ展開・他複数グループはスタック表示され分断されないことを検証する
    @Test("通常スイッチャーで Tab / Shift+Tab 巡回時に選択中グループのみ自動展開し、他グループは分断されずスタック維持する")
    func stageManagerNormalDrumRollAutoExpandCollapseAcrossGroups() {
        let now = Date()
        // 3 グループ: Safari(3枚), Xcode(2枚), Finder(4枚) の計 9 ウィンドウ
        let results: [WindowSearchResult] = [
            WindowSearchResult(entry: Self.makeEntry(id: "s0", cgWindowID: 1300, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "S0", date: now)),
            WindowSearchResult(entry: Self.makeEntry(id: "s1", cgWindowID: 1301, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "S1", date: now.addingTimeInterval(-1))),
            WindowSearchResult(entry: Self.makeEntry(id: "s2", cgWindowID: 1302, pid: 10, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "S2", date: now.addingTimeInterval(-2))),
            WindowSearchResult(entry: Self.makeEntry(id: "x0", cgWindowID: 1303, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "X0", date: now.addingTimeInterval(-3))),
            WindowSearchResult(entry: Self.makeEntry(id: "x1", cgWindowID: 1304, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "X1", date: now.addingTimeInterval(-4))),
            WindowSearchResult(entry: Self.makeEntry(id: "f0", cgWindowID: 1305, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F0", date: now.addingTimeInterval(-5))),
            WindowSearchResult(entry: Self.makeEntry(id: "f1", cgWindowID: 1306, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F1", date: now.addingTimeInterval(-6))),
            WindowSearchResult(entry: Self.makeEntry(id: "f2", cgWindowID: 1307, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F2", date: now.addingTimeInterval(-7))),
            WindowSearchResult(entry: Self.makeEntry(id: "f3", cgWindowID: 1308, pid: 30, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "F3", date: now.addingTimeInterval(-8)))
        ]

        // 全 9 インデックスを順に選択しても、常に 3 セクション（分断なし）・展開 1・スタック 2・選択カード縦中央固定を満たすこと
        for selectedIndex in 0..<results.count {
            let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: results,
                selectedIndex: selectedIndex,
                isGrouped: true,
                maxViewportHeight: 852
            )
            #expect(layout.sections.count == 3)
            let expandedSections = layout.sections.filter(\.isExpandedMultiWindowGroup)
            let collapsedSections = layout.sections.filter(\.isCollapsedStack)
            #expect(expandedSections.count == 1)
            #expect(collapsedSections.count == 2)
            #expect(expandedSections[0].containsSelectedIndex(selectedIndex) == true)
            // 展開セクション内の全ウィンドウ数が元のグループ件数と一致（ループ境界で分断されていない）
            let expectedAppName = results[selectedIndex].entry.applicationName
            #expect(expandedSections[0].applicationName == expectedAppName)
            // 選択カード中心がビューポート縦中央へ一致すること
            #expect(abs((layout.contentTopOffsetY + layout.selectedCardCenterY) - (layout.viewportHeight / 2.0)) <= 0.5)
        }
    }

    /// 検索ランチャーの未入力時スタック・選択移動による自動展開／折りたたみ・キーワード入力時の全グループ自動展開・ホバー非展開・クリック先頭切替・終了遷移を検証する
    @Test("ステージマネージャ型検索ランチャーの未入力スタック・検索時全展開・ホバー非展開・クリック即切替・終了遷移が仕様通り動作する")
    @MainActor
    func stageManagerLauncherStackSearchInteractionAndCloseLifecycle() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "s0", cgWindowID: 1400, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Alpha Docs", lastActivatedAt: now),
            RawWindowCandidate(id: "s1", cgWindowID: 1401, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Alpha Notes", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "f0", cgWindowID: 1402, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Alpha Folder", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "f1", cgWindowID: 1403, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Alpha Archive", lastActivatedAt: now.addingTimeInterval(-3)),
            RawWindowCandidate(id: "f2", cgWindowID: 1404, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Alpha Backup", lastActivatedAt: now.addingTimeInterval(-4))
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

        // 1. 検索ランチャー起動（未入力・初期選択 index 0 = Safari）: Safari のみ展開、Finder はスタック
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let stageView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(viewModel.hasActiveSearchQuery == false)
        #expect(stageView.collapsesUnselectedGroupsInLauncher == true)
        #expect(stageView.sections.count == 2)
        #expect(stageView.sections[0].isExpandedMultiWindowGroup == true)
        #expect(stageView.sections[1].isCollapsedStack == true)

        // 2. 非選択スタック（Finder）へのホバーでは展開しないこと
        viewModel.updateHoveredWindow(id: "f0", isHovered: true)
        #expect(stageView.sections[1].isCollapsedStack == true)
        viewModel.updateHoveredWindow(id: "f0", isHovered: false)

        // 3. 下移動で Finder（index 2）へ入ると Safari がスタックへ畳まれ、Finder が自動展開されること
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        #expect(stageView.sections[0].isExpandedMultiWindowGroup == true)
        #expect(stageView.sections[1].isCollapsedStack == true)

        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(stageView.sections[0].isCollapsedStack == true)
        #expect(stageView.sections[1].isExpandedMultiWindowGroup == true)

        // 4. 空白のみの検索入力ではスタック表示を維持し、有効キーワード入力で全複数グループが自動展開されること
        viewModel.updateSearchQuery("   ")
        #expect(viewModel.hasActiveSearchQuery == false)
        #expect(stageView.collapsesUnselectedGroupsInLauncher == true)

        viewModel.updateSearchQuery("Alpha")
        #expect(viewModel.hasActiveSearchQuery == true)
        #expect(stageView.collapsesUnselectedGroupsInLauncher == false)
        #expect(stageView.sections.count == 2)
        let allExpanded = stageView.sections.allSatisfy(\.isExpandedMultiWindowGroup)
        #expect(allExpanded == true)

        // 5. 検索語をクリアすると再び選択中グループ（先頭 Safari）のみ展開・Finder はスタックへ戻る
        viewModel.updateSearchQuery("")
        #expect(viewModel.selectedIndex == 0)
        #expect(stageView.sections[0].isExpandedMultiWindowGroup == true)
        #expect(stageView.sections[1].isCollapsedStack == true)

        // 6. 折りたたみスタック（Finder）の代表インデックスクリックで展開ではなく先頭ウィンドウ（f0）へ即座に切り替わること
        if let finderPrimaryIndex = stageView.sections[1].primaryItem?.index {
            viewModel.selectAndActivate(at: finderPrimaryIndex)
        }
        #expect(viewModel.mode == .inactive)
        #expect(windowService.activatedWindows.last?.id == "f0")

        // 7. 再度ランチャーを起動し、選択中の Safari 2 枚を順に閉じると 2 枚→1 枚（単体）→0 枚（Finder 自動展開）へ遷移すること
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(stageView.sections[0].isExpandedMultiWindowGroup == true)
        #expect(stageView.sections[1].isCollapsedStack == true)

        viewModel.handleHotKeyEvent(.closeSelectedWindowPressed)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(stageView.sections.count == 2)
        #expect(stageView.sections[0].isMultiWindowGroup == false)
        #expect(stageView.sections[1].isCollapsedStack == true)

        viewModel.handleHotKeyEvent(.closeSelectedWindowPressed)
        try? await Task.sleep(for: .milliseconds(50))
        // Safari が消滅し、選択が Finder へ移ることで Finder が自動展開されること
        #expect(stageView.sections.count == 1)
        #expect(stageView.sections[0].applicationName == "Finder")
        #expect(stageView.sections[0].isExpandedMultiWindowGroup == true)
    }

    /// StageManagerCollapsedStackCardView の 2 レイヤー高さ一致・代表アイコン描画・権限未許可スケルトン・NSHostingView レイアウト安全性を検証する
    @Test("StageManagerCollapsedStackCardView が captureOnly / overlayOnly で同一高さを保ち権限未許可時も安全に描画される")
    @MainActor
    func stageManagerCollapsedStackCardViewTwoLayerRenderingAndHostingSafety() {
        /// SwiftUI ビュー構造に指定型が含まれるかを再帰探索するローカルヘルパー
        func containsType<Target>(_ value: Any, of targetType: Target.Type, depth: Int = 0) -> Bool {
            guard depth < 24 else { return false }
            if value is Target {
                return true
            }
            for child in Mirror(reflecting: value).children {
                if containsType(child.value, of: targetType, depth: depth + 1) {
                    return true
                }
            }
            return false
        }

        let now = Date()
        let results = (0..<4).map { idx in
            WindowSearchResult(
                entry: Self.makeEntry(
                    id: "f\(idx)",
                    cgWindowID: UInt32(1500 + idx),
                    pid: 50,
                    bundleIdentifier: "com.apple.finder",
                    appName: "Finder",
                    title: "Window \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
            )
        }
        let section = SwitcherStageManagerLayout.buildSections(
            windowResults: results,
            windowGroups: WindowAppGrouping.group(results),
            selectedIndex: nil,
            collapsesUnselectedGroups: true
        )[0]
        let appIcon = NSImage(size: NSSize(width: 32, height: 32))

        let captureOnlyStack = StageManagerCollapsedStackCardView(
            section: section,
            thumbnails: [nil, nil, nil],
            icon: appIcon,
            badgeLabel: "3",
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            renderLayer: .captureOnly,
            isHovered: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        let overlayOnlyStack = StageManagerCollapsedStackCardView(
            section: section,
            thumbnails: [nil, nil, nil],
            icon: appIcon,
            badgeLabel: "3",
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            renderLayer: .overlayOnly,
            isHovered: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )

        let skeletonLayer = captureOnlyStack.stackThumbnailContent(
            thumbnail: nil,
            maxLayerWidth: 176,
            dimmingOpacity: 0.0,
            isFrontLayer: true
        )
        #expect(containsType(skeletonLayer, of: WindowCaptureSkeletonView.self) == true)
        #expect(containsType(captureOnlyStack.body, of: StageManagerOverlayAppIconView.self) == false)
        #expect(containsType(overlayOnlyStack.body, of: WindowCaptureSkeletonView.self) == false)
        #expect(containsType(overlayOnlyStack.body, of: StageManagerOverlayAppIconView.self) == true)

        let captureHost = NSHostingView(rootView: captureOnlyStack.frame(width: 204))
        let overlayHost = NSHostingView(rootView: overlayOnlyStack.frame(width: 204))
        captureHost.layoutSubtreeIfNeeded()
        overlayHost.layoutSubtreeIfNeeded()
        #expect(captureHost.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight)
        #expect(overlayHost.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight)

        // 権限未許可状態（スケルトン表示）の通常スイッチャー＋スタック混在でも期待幅・上限高さ内で安全にレイアウトされること
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "s0", cgWindowID: 1510, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Tab 1", lastActivatedAt: now),
            RawWindowCandidate(id: "s1", cgWindowID: 1511, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Tab 2", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "f0", cgWindowID: 1512, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Docs", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "f1", cgWindowID: 1513, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Downloads", lastActivatedAt: now.addingTimeInterval(-3)),
            RawWindowCandidate(id: "f2", cgWindowID: 1514, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Desktop", lastActivatedAt: now.addingTimeInterval(-4))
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
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        let host = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(host.fittingSize.height > 0)
    }

    /// ステージマネージャ型（通常スイッチャー・検索ランチャー）でスタック展開・折りたたみを何度往復しても
    /// SwitcherPanel がコンテンツ高さへ正確に追従し、検索窓や上下グラデーションがクリップされないことを検証する
    @Test("ステージマネージャ型のスタック展開・折りたたみ往復で SwitcherPanel の高さが毎回コンテンツ実寸に追従する")
    @MainActor
    func stageManagerPanelHeightFollowsRepeatedStackExpandAndCollapse() {
        let now = Date()
        let windowService = MockWindowService()
        // 単体(Safari 1枚) + 6枚グループ(Finder: 展開時に maxScrollHeight を超過) + 3枚グループ(Xcode) で
        // 非超過↔超過の境界跨ぎを含む展開・折りたたみ高さ差を作る
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "s0", cgWindowID: 1600, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Home", lastActivatedAt: now),
            RawWindowCandidate(id: "f0", cgWindowID: 1601, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F0", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "f1", cgWindowID: 1602, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F1", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "f2", cgWindowID: 1603, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F2", lastActivatedAt: now.addingTimeInterval(-3)),
            RawWindowCandidate(id: "f3", cgWindowID: 1604, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F3", lastActivatedAt: now.addingTimeInterval(-4)),
            RawWindowCandidate(id: "f4", cgWindowID: 1605, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F4", lastActivatedAt: now.addingTimeInterval(-5)),
            RawWindowCandidate(id: "f5", cgWindowID: 1606, pid: 20, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F5", lastActivatedAt: now.addingTimeInterval(-6)),
            RawWindowCandidate(id: "x0", cgWindowID: 1607, pid: 30, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "X0", lastActivatedAt: now.addingTimeInterval(-7)),
            RawWindowCandidate(id: "x1", cgWindowID: 1608, pid: 30, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "X1", lastActivatedAt: now.addingTimeInterval(-8)),
            RawWindowCandidate(id: "x2", cgWindowID: 1609, pid: 30, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "X2", lastActivatedAt: now.addingTimeInterval(-9))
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

        var panel: SwitcherPanel!
        let contentView = SwitcherContentView(
            viewModel: viewModel,
            onContentSizeChanged: { newSize in
                panel?.updateAnchoredSize(to: newSize)
            }
        )
        panel = SwitcherPanel(contentView: contentView)
        viewModel.onSearchResultsUpdated = {
            panel.beginContentResizeCycle()
        }
        defer { panel.hidePanel(restorePreviousApp: false) }

        /// RunLoop を進めて SwiftUI のレイアウト通知と非同期リサイズ反映を完了させるヘルパー
        func pumpRunLoop() {
            panel.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
            panel.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }

        // 1. 検索ランチャーモード（左端上寄せ）: 単体（Safari）↔ 4 枚展開（Finder）を 8 回往復しても毎回実寸と一致すること
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        panel.show(
            mode: .launcher,
            activateApp: false,
            makeKeyWindow: false,
            verticalPlacement: .leftUpperAnchored
        )
        pumpRunLoop()

        let initialLauncherTopY = panel.frame.maxY.rounded()
        let collapsedLauncherHeight = panel.measuredContentSize().height.rounded()
        #expect(abs(panel.frame.height.rounded() - collapsedLauncherHeight) <= 1.0)

        var expandedLauncherHeight: CGFloat = collapsedLauncherHeight
        for _ in 0..<4 {
            // Safari(index 0) -> Finder(index 1: 4 枚展開)
            viewModel.moveSelection(.down)
            pumpRunLoop()
            let expectedExpanded = panel.measuredContentSize().height.rounded()
            expandedLauncherHeight = expectedExpanded
            #expect(expectedExpanded > collapsedLauncherHeight)
            #expect(abs(panel.frame.height.rounded() - expectedExpanded) <= 1.0)
            #expect(abs(panel.frame.maxY.rounded() - initialLauncherTopY) <= 1.0)

            // Finder(index 1) -> Safari(index 0: Finder 折りたたみ)
            viewModel.moveSelection(.up)
            pumpRunLoop()
            let expectedCollapsed = panel.measuredContentSize().height.rounded()
            #expect(abs(panel.frame.height.rounded() - expectedCollapsed) <= 1.0)
            #expect(abs(panel.frame.maxY.rounded() - initialLauncherTopY) <= 1.0)
        }
        #expect(expandedLauncherHeight > collapsedLauncherHeight)

        // 2. 通常スイッチャーモード（左端中央・ドラムロール）: Finder 展開 ↔ Safari 単体を往復しても毎回実寸と一致すること
        viewModel.cancel()
        panel.hidePanel(restorePreviousApp: false)

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        panel.show(
            mode: .normal,
            activateApp: false,
            makeKeyWindow: false,
            verticalPlacement: .leftCentered
        )
        pumpRunLoop()

        for _ in 0..<4 {
            // 初期選択は index 1（Finder 4 枚展開）-> 上移動で index 0（Safari 単体・他スタック）
            viewModel.moveSelection(.up)
            pumpRunLoop()
            let expectedCollapsedNormal = panel.measuredContentSize().height.rounded()
            #expect(abs(panel.frame.height.rounded() - expectedCollapsedNormal) <= 1.0)

            // 下移動で index 1（Finder 4 枚展開）へ戻る
            viewModel.moveSelection(.down)
            pumpRunLoop()
            let expectedExpandedNormal = panel.measuredContentSize().height.rounded()
            #expect(expectedExpandedNormal > expectedCollapsedNormal)
            #expect(abs(panel.frame.height.rounded() - expectedExpandedNormal) <= 1.0)
        }
    }
}
