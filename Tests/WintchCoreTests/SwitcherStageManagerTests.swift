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
        // 3D 傾きは状態間で一定に保ちつつ、選択中キャプチャのみ 1.10 倍へ拡大し、非選択（ホバー含む）は等倍 1.0 を維持する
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
        let selectedHoveredState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: true,
            reduceMotion: false
        )
        let reducedSelectedState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: false,
            reduceMotion: true
        )
        let reducedSelectedHoveredState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: true,
            reduceMotion: true
        )
        let reducedNormalState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: true
        )
        let reducedHoveredState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: true,
            reduceMotion: true
        )

        #expect(normalState.rotationDegrees == 22)
        #expect(hoveredState.rotationDegrees == 22)
        #expect(selectedState.rotationDegrees == 22)
        #expect(selectedHoveredState.rotationDegrees == 22)
        #expect(normalState.scale == SwitcherStageManagerCardVisualState.defaultScale)
        #expect(hoveredState.scale == SwitcherStageManagerCardVisualState.defaultScale)
        #expect(selectedState.scale == SwitcherStageManagerCardVisualState.selectedScale)
        #expect(selectedHoveredState.scale == SwitcherStageManagerCardVisualState.selectedScale)
        #expect(selectedState.shadowRadius > hoveredState.shadowRadius)
        #expect(hoveredState.shadowRadius > normalState.shadowRadius)
        #expect(reducedSelectedState.rotationDegrees == 14)
        #expect(reducedSelectedHoveredState.rotationDegrees == 14)
        #expect(reducedNormalState.rotationDegrees == 14)
        #expect(reducedHoveredState.rotationDegrees == 14)
        #expect(reducedSelectedState.scale == SwitcherStageManagerCardVisualState.selectedScale)
        #expect(reducedSelectedHoveredState.scale == SwitcherStageManagerCardVisualState.selectedScale)
        #expect(reducedNormalState.scale == SwitcherStageManagerCardVisualState.defaultScale)
        #expect(reducedHoveredState.scale == SwitcherStageManagerCardVisualState.defaultScale)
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
        let manyResults: [WindowSearchResult] = (0..<8).map { (index: Int) -> WindowSearchResult in
            let entry = Self.makeEntry(
                id: "w-\(index)",
                cgWindowID: UInt32(100 + index),
                pid: Int32(50 + index),
                bundleIdentifier: "com.example.app\(index)",
                appName: "App\(index)",
                title: "Window \(index)"
            )
            return WindowSearchResult(entry: entry)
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
            launcherDisplayStyle: .stageManager,
            normalPanelPresentationDelay: .zero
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
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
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
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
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
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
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

        // 退場・登場カード不透明度は 0.0〜1.0 へクランプされ、対称 S 字カーブ（smoothstep）で退場は 1→0、登場は 0→1 へ変化すること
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

        // 中間進捗でも退場・登場が完全鏡像対称かつ S 字の滑らかな立ち上がり・溶け切りになること
        for sample in [0.1, 0.25, 0.4, 0.6, 0.75, 0.9] {
            let exiting = SwitcherStageManagerLayout.drumRollExitingOpacity(progress: sample)
            let mirroredEntering = SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 1.0 - sample)
            let entering = SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: sample)
            #expect(abs(exiting - mirroredEntering) < 1e-9)
            #expect(abs((exiting + entering) - 1.0) < 1e-9)
        }
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 0.25) < 0.25)
        #expect(SwitcherStageManagerLayout.drumRollEnteringOpacity(progress: 0.75) > 0.75)

        // 上下端ソフトフェード比率: 非超過・超過とも統一基準幅（72pt）に基づき安全上限内へ収まること
        let nonOverflowFade = SwitcherStageManagerLayout.drumRollEdgeFadeFraction(
            viewportHeight: 510,
            isOverflowing: false
        )
        let overflowFade = SwitcherStageManagerLayout.drumRollEdgeFadeFraction(
            viewportHeight: 600,
            isOverflowing: true
        )
        #expect(nonOverflowFade > 0)
        #expect(abs(nonOverflowFade * 510 - Double(SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)) < 0.01)
        #expect(overflowFade > 0)
        #expect(overflowFade <= SwitcherStageManagerLayout.drumRollMaxOverflowEdgeFadeFraction)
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
        #expect(viewModel.stageManagerLauncherScrollViewportMinY == 0)
        #expect(viewModel.stageManagerLauncherPanelHeight == 0)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateStageManagerLauncherScrollOriginY(-120)
        viewModel.updateStageManagerLauncherViewportHeight(640)
        viewModel.updateStageManagerLauncherScrollViewportMinY(58)
        viewModel.updateStageManagerLauncherPanelHeight(712)
        #expect(viewModel.stageManagerLauncherScrollOriginY == -120)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)
        #expect(viewModel.stageManagerLauncherScrollViewportMinY == 58)
        #expect(viewModel.stageManagerLauncherPanelHeight == 712)

        // 微小変化・不正値は無視されること
        viewModel.updateStageManagerLauncherScrollOriginY(-120.1)
        viewModel.updateStageManagerLauncherScrollOriginY(.nan)
        viewModel.updateStageManagerLauncherViewportHeight(640.2)
        viewModel.updateStageManagerLauncherViewportHeight(-10)
        viewModel.updateStageManagerLauncherViewportHeight(.infinity)
        viewModel.updateStageManagerLauncherScrollViewportMinY(58.2)
        viewModel.updateStageManagerLauncherScrollViewportMinY(-5)
        viewModel.updateStageManagerLauncherScrollViewportMinY(.nan)
        viewModel.updateStageManagerLauncherPanelHeight(712.2)
        viewModel.updateStageManagerLauncherPanelHeight(0)
        viewModel.updateStageManagerLauncherPanelHeight(.infinity)
        #expect(viewModel.stageManagerLauncherScrollOriginY == -120)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)
        #expect(viewModel.stageManagerLauncherScrollViewportMinY == 58)
        #expect(viewModel.stageManagerLauncherPanelHeight == 712)

        // クエリ変更等で先頭オフセットのみリセット可能であること
        viewModel.resetStageManagerLauncherScrollOriginY()
        #expect(viewModel.stageManagerLauncherScrollOriginY == 0)
        #expect(viewModel.stageManagerLauncherViewportHeight == 640)
        #expect(viewModel.stageManagerLauncherScrollViewportMinY == 58)
        #expect(viewModel.stageManagerLauncherPanelHeight == 712)

        // パネルキャンセル時に全メトリクスが初期状態へリセットされること
        viewModel.updateStageManagerLauncherScrollOriginY(-48)
        viewModel.cancel()
        #expect(viewModel.stageManagerLauncherScrollOriginY == 0)
        #expect(viewModel.stageManagerLauncherViewportHeight == 0)
        #expect(viewModel.stageManagerLauncherScrollViewportMinY == 0)
        #expect(viewModel.stageManagerLauncherPanelHeight == 0)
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

    /// ドラムロールのスムーズスクロールが OS の「視差効果を減らす」設定に依存せず有効化され、初期表示・モード切替・1 件以下・方向 0 時は即時リセットされることを検証する
    @Test("ステージマネージャ型のドラムロールスライドとフェード遷移が通常起動・ドラッグ起動で常時有効化され、対象外条件では即時リセットされる")
    @MainActor
    func stageManagerDrumRollSmoothScrollPolicyAndImmediateResetConditions() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedReduceMotionEnabled = true
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 1201, pid: 10, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "One", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 1202, pid: 20, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "w3", cgWindowID: 1203, pid: 30, bundleIdentifier: "com.apple.Terminal", applicationName: "Terminal", title: "Three", lastActivatedAt: now.addingTimeInterval(-2))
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
        let stageView = SwitcherStageManagerView(viewModel: viewModel)

        // 1. 初期表示時（selectionStepSequence == 0）はスライドせず即時配置されること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectionStepSequence == 0)
        #expect(viewModel.lastSelectionStepDirection == 0)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: viewModel.selectionStepSequence) == false)
        #expect(stageView.activeDrumRollSlideOffsetY == 0)
        #expect(stageView.activeDrumRollTransition == nil)
        stageView.triggerDrumRollSlide(forSequence: 0)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)

        // 2. 通常起動の Tab（次へ）移動では、視差効果を減らす設定に依存せずスライドおよび退場・登場フェードが適用され復帰完了すること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectionStepSequence == 1)
        #expect(viewModel.lastSelectionStepDirection == 1)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: viewModel.selectionStepSequence) == true)
        #expect(stageView.activeDrumRollSlideOffsetY == SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(stageView.activeDrumRollTransition?.exitingEdge == .top)
        #expect(stageView.activeDrumRollTransition?.exitingCard?.result.entry.id == "w1")
        #expect(stageView.activeDrumRollTransition?.enteringWindowID == "w1")

        stageView.triggerDrumRollSlide(forSequence: viewModel.selectionStepSequence)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransitionProgress == 1.0)

        // 3. 静止状態からの Shift+Tab（前へ）移動でも下方向スライドと下端退場・上端登場フェードが適用されること
        viewModel.resetDrumRollSlideOffset()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.lastSelectionStepDirection == -1)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: viewModel.selectionStepSequence) == true)
        #expect(stageView.activeDrumRollSlideOffsetY == -SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(stageView.activeDrumRollTransition?.exitingEdge == .bottom)

        // 4. ファイルドラッグ中の Tab 起動セッションでも同様にドラムロールのスライドおよびフェードが適用されること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(stageView.usesDrumRollLayout == true)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: viewModel.selectionStepSequence) == false)

        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: viewModel.selectionStepSequence) == true)
        #expect(stageView.activeDrumRollSlideOffsetY == SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(stageView.activeDrumRollTransition?.exitingEdge == .top)

        // 5. 移動方向が 0 のときは sequence > 0 でも即時リセットされること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        _ = viewModel.beginDrumRollSlideOffset(SwitcherStageManagerLayout.defaultCardStepDistance)
        #expect(viewModel.lastSelectionStepDirection == 0)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: 1) == false)
        stageView.triggerDrumRollSlide(forSequence: 1)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollTransitionProgress == 1.0)

        // 6. 検索ランチャーモードではドラムロール対象外として即時リセットされること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(stageView.usesDrumRollLayout == false)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: 1) == false)
        _ = viewModel.beginDrumRollSlideOffset(SwitcherStageManagerLayout.defaultCardStepDistance)
        stageView.triggerDrumRollSlide(forSequence: 1)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)

        // 7. 候補 1 件以下のときは通常スイッチャーでも即時リセットされること
        viewModel.cancel()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "only-1", cgWindowID: 1299, pid: 99, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Single", lastActivatedAt: now)
        ]
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.displayedResults.count == 1)
        #expect(stageView.shouldTriggerDrumRollSlide(forSequence: 1) == false)
        _ = viewModel.beginDrumRollSlideOffset(SwitcherStageManagerLayout.defaultCardStepDistance)
        stageView.triggerDrumRollSlide(forSequence: 1)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)

        // 8. 対象外の既存挙動（Reduce Motion ON 時の 3D パース角度 14° 維持・選択中 1.10 倍 / 非選択 1.0 倍のサイズ差維持）が正しいこと
        let reducedVisual = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: false,
            reduceMotion: true
        )
        let reducedUnselectedVisual = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: true,
            reduceMotion: true
        )
        #expect(reducedVisual.rotationDegrees == 14)
        #expect(reducedVisual.scale == SwitcherStageManagerCardVisualState.selectedScale)
        #expect(reducedUnselectedVisual.rotationDegrees == 14)
        #expect(reducedUnselectedVisual.scale == SwitcherStageManagerCardVisualState.defaultScale)
    }

    /// 検索ランチャー向けの画面中央基準消失点 Y 座標算出が通常サイズ・縮小パネル・権限バナー・極小画面クランプ・異常入力を正しく処理することを検証する
    @Test("screenCenteredVanishingPointY がディスプレイ有効領域の縦中央をスクロール領域基準へ正確に換算する")
    func stageManagerScreenCenteredVanishingPointCalculation() {
        // 1. 通常サイズ（有効高さ 900pt、上端余白 24pt、検索バー等 60pt → 画面中央 450pt はスクロール上端から 366pt）
        let normalVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 900,
            panelHeight: 700,
            scrollViewportMinYInPanel: 60
        )
        #expect(normalVP == 366)

        // 2. 検索絞り込みで候補が少なくパネル高さが画面上半分に縮んでも、消失点は画面中央（366pt）のまま不変
        let compactVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 900,
            panelHeight: 280,
            scrollViewportMinYInPanel: 60
        )
        #expect(compactVP == 366)

        // 3. 権限未許可バナー表示時はスクロール領域上端が下がった分だけ消失点 Y が上側へ補正される
        let withBannerVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 900,
            panelHeight: 700,
            scrollViewportMinYInPanel: 116
        )
        #expect(withBannerVP == 310)

        // 4. パネル高さが大きく下端クランプされるケース（有効高さ 800pt、パネル高さ 790pt → 上端オフセット 10pt）
        let nearFullHeightVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 800,
            panelHeight: 790,
            scrollViewportMinYInPanel: 60
        )
        #expect(nearFullHeightVP == 330)

        // 5. 極小画面等でパネル高さがディスプレイ高さ以上の場合は上端オフセット 0pt として換算される
        let overflowingPanelVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 800,
            panelHeight: 840,
            scrollViewportMinYInPanel: 60
        )
        #expect(overflowingPanelVP == 340)

        // 6. パネル高さ未計測（0）時は標準上端余白を前提にフォールバックし、異常な画面高さでは nil を返す
        let unmeasuredPanelVP = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: 900,
            panelHeight: 0,
            scrollViewportMinYInPanel: 60
        )
        #expect(unmeasuredPanelVP == 366)
        #expect(
            SwitcherStageManagerLayout.screenCenteredVanishingPointY(
                availableScreenHeight: 0,
                panelHeight: 400,
                scrollViewportMinYInPanel: 60
            ) == nil
        )
        #expect(
            SwitcherStageManagerLayout.screenCenteredVanishingPointY(
                availableScreenHeight: .nan,
                panelHeight: 400,
                scrollViewportMinYInPanel: 60
            ) == nil
        )
    }

    /// 画面中央を消失点とした 3D 射影変換がスクロール移動に伴って見上げ→水平対称→見下ろしへ連続追従し、グループ背面枠とも整合することを検証する
    @Test("画面中央消失点の 3D 射影変換がスクロール移動に合わせて角度反転・水平対称・背面枠整合を満たす")
    func stageManagerScreenCenteredPerspectiveTracksScrollMovement() {
        /// 2 点を通る直線が指定 X 座標で交わる Y 座標を算出するテストヘルパー
        /// - Parameters:
        ///   - x: 評価対象の X 座標
        ///   - p1: 直線上の始点
        ///   - p2: 直線上の終点
        /// - Returns: 指定 X 座標における Y 座標
        func lineY(atX x: CGFloat, from p1: CGPoint, to p2: CGPoint) -> CGFloat {
            let slope = (p2.y - p1.y) / (p2.x - p1.x)
            return p1.y + slope * (x - p1.x)
        }

        let screenHeight: CGFloat = 900
        let panelHeight: CGFloat = 760
        let scrollViewportMinY: CGFloat = 58
        let cardHeight = SwitcherStageManagerLayout.previewHeight
        let cardWidth: CGFloat = 198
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

        guard let vanishingPointY = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: screenHeight,
            panelHeight: panelHeight,
            scrollViewportMinYInPanel: scrollViewportMinY
        ) else {
            Issue.record("画面中央消失点の算出に失敗")
            return
        }
        // 画面中央 450 - 上端余白 24 - 検索バー等 58 = 368pt
        #expect(vanishingPointY == 368)

        let expectedVanishingX = SwitcherStageManagerLayout.sharedPerspectiveCameraDistance
            / tan(CGFloat(normalAngle * .pi / 180.0))

        // 初期状態（スクロール量 0）では画面中央より下に配置されたカード（中心 Y = 568pt）
        let baseCardCenterY: CGFloat = 568

        // 1. スクロール前（dynamicOffsetY = 0）: 画面中央より下なので右上がり（見上げ）
        let beforeScrollTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: baseCardCenterY,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            vanishingPointY: vanishingPointY
        )
        let beforeTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: 0), using: beforeScrollTransform)
        let beforeBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: cardHeight), using: beforeScrollTransform)
        #expect(beforeTR.y < 0)
        #expect(beforeBR.y < cardHeight)

        // 2. 下へ 200pt スクロール（dynamicOffsetY = -200）: 画面中央（368pt）へ到達し水平対称になる
        let atCenterTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: baseCardCenterY - 200,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            vanishingPointY: vanishingPointY
        )
        let centerTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: 0), using: atCenterTransform)
        let centerBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: cardHeight), using: atCenterTransform)
        #expect(abs(centerTR.y - (cardHeight - centerBR.y)) < 0.001)
        #expect(centerTR.y > 0)
        #expect(centerBR.y < cardHeight)

        // 3. さらに下へ 400pt スクロール（dynamicOffsetY = -400）: 画面中央より上（168pt）へ移動し右下がり（見下ろし）へ反転する
        let afterScrollCenterY = baseCardCenterY - 400
        let afterScrollTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: afterScrollCenterY,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            vanishingPointY: vanishingPointY
        )
        let afterTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: 0), using: afterScrollTransform)
        let afterBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: cardHeight), using: afterScrollTransform)
        #expect(afterTR.y > 0)
        #expect(afterBR.y > cardHeight)

        // 4. スクロール前後の水平辺延長線がともに画面中央消失点 (expectedVanishingX, vanishingPointY) へ収束する
        let beforeMinY = baseCardCenterY - cardHeight / 2.0
        let afterMinY = afterScrollCenterY - cardHeight / 2.0
        let beforeConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: 0, y: beforeMinY),
            to: CGPoint(x: beforeTR.x, y: beforeMinY + beforeTR.y)
        )
        let afterConvergenceY = lineY(
            atX: expectedVanishingX,
            from: CGPoint(x: 0, y: afterMinY),
            to: CGPoint(x: afterTR.x, y: afterMinY + afterTR.y)
        )
        #expect(abs(beforeConvergenceY - vanishingPointY) < 0.01)
        #expect(abs(afterConvergenceY - vanishingPointY) < 0.01)

        // 5. スクロール後もグループ透過背面枠が内部サムネイルと厳密に同一 3D 平面へ写像される
        let groupPad = SwitcherStageManagerLayout.groupInnerPadding
        let scrolledGroupMinY: CGFloat = 140
        let groupHeight = groupPad * 2 + SwitcherStageManagerLayout.cardBodyHeight * 2 + SwitcherStageManagerLayout.groupCardSpacing
        let groupTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: groupHeight,
            elementCenterY: scrolledGroupMinY + groupHeight / 2.0,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: groupPad,
            vanishingPointY: vanishingPointY
        )
        let thumbMinY = scrolledGroupMinY + groupPad
        let thumbTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: thumbMinY + cardHeight / 2.0,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: 0,
            vanishingPointY: vanishingPointY
        )
        let thumbPoint = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: 0), using: thumbTransform)
        let groupPoint = SwitcherStageManagerLayout.projectPoint(CGPoint(x: groupPad + cardWidth, y: groupPad), using: groupTransform)
        #expect(abs((groupPad + thumbPoint.x) - groupPoint.x) < 0.01)
        #expect(abs((thumbMinY + thumbPoint.y) - (scrolledGroupMinY + groupPoint.y)) < 0.01)

        // 6. Reduce Motion 有効時（14°）でもスクロール通過時に水平対称→見下ろしへ正しく追従する
        let reducedAtCenter = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: cardHeight,
            elementCenterY: vanishingPointY,
            viewportHeight: screenHeight,
            rotationDegrees: reducedAngle,
            vanishingPointY: vanishingPointY
        )
        let reducedCenterTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: 0), using: reducedAtCenter)
        let reducedCenterBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: cardWidth, y: cardHeight), using: reducedAtCenter)
        #expect(abs(reducedCenterTR.y - (cardHeight - reducedCenterBR.y)) < 0.001)

        // 7. 非有限な消失点 Y が渡された場合はビューポート中央（screenHeight / 2）へ安全にフォールバックする
        let fallbackOffset = SwitcherStageManagerLayout.clampedVanishingPointOffsetY(
            elementCenterY: screenHeight / 2.0,
            viewportHeight: screenHeight,
            vanishingPointY: .nan
        )
        #expect(fallbackOffset == 0)
    }

    /// `NSScrollView` 座標系（flipped / non-flipped）から一貫したスクロールオフセットが算出されることを検証する
    @Test("launcherScrollOriginY が flipped / non-flipped 双方の NSScrollView 座標から正確なオフセットを返す")
    func stageManagerLauncherScrollOriginYConversion() {
        // 1. flipped 座標系（SwiftUI 標準）: 先頭 0、下へ 120pt スクロールで -120、上端バウンスで正値
        let flippedDoc = CGRect(x: 0, y: 0, width: 248, height: 1400)
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: flippedDoc,
                documentVisibleRect: CGRect(x: 0, y: 0, width: 248, height: 600),
                isDocumentFlipped: true
            ) == 0
        )
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: flippedDoc,
                documentVisibleRect: CGRect(x: 0, y: 120, width: 248, height: 600),
                isDocumentFlipped: true
            ) == -120
        )
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: flippedDoc,
                documentVisibleRect: CGRect(x: 0, y: -18, width: 248, height: 600),
                isDocumentFlipped: true
            ) == 18
        )

        // 2. non-flipped 座標系（AppKit 既定）: 先頭（上端 maxY 一致）で 0、下へ 120pt スクロールで -120
        let nonFlippedDoc = CGRect(x: 0, y: 0, width: 248, height: 1400)
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: nonFlippedDoc,
                documentVisibleRect: CGRect(x: 0, y: 800, width: 248, height: 600),
                isDocumentFlipped: false
            ) == 0
        )
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: nonFlippedDoc,
                documentVisibleRect: CGRect(x: 0, y: 680, width: 248, height: 600),
                isDocumentFlipped: false
            ) == -120
        )
        // コンテンツ高さが可視領域より小さい場合も 0 になること
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: CGRect(x: 0, y: 0, width: 248, height: 240),
                documentVisibleRect: CGRect(x: 0, y: 0, width: 248, height: 600),
                isDocumentFlipped: false
            ) == 0
        )

        // 3. 非有限値を含む異常入力では安全に 0 へフォールバックすること
        #expect(
            SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: CGRect(x: 0, y: CGFloat.nan, width: 248, height: 1400),
                documentVisibleRect: CGRect(x: 0, y: 120, width: 248, height: 600),
                isDocumentFlipped: true
            ) == 0
        )
    }

    /// ステージマネージャ型検索ランチャーの実際の `NSScrollView` スクロール操作が ViewModel のスクロールオフセットへリアルタイム反映されることを検証する
    @Test("SwitcherStageManagerView の検索ランチャーで NSScrollView のスクロール変化が ViewModel へリアルタイム追従する")
    @MainActor
    func stageManagerLauncherScrollObserverTracksLiveNSScrollView() {
        /// ビュー階層内から最初の `NSScrollView` を再帰探索するテストヘルパー
        /// - Parameter root: 探索起点の `NSView`
        /// - Returns: 見つかった `NSScrollView`（未検出時は nil）
        func findScrollView(in root: NSView) -> NSScrollView? {
            if let scrollView = root as? NSScrollView {
                return scrollView
            }
            for subview in root.subviews {
                if let found = findScrollView(in: subview) {
                    return found
                }
            }
            return nil
        }

        let now = Date()
        let windowService = MockWindowService()
        // 最大高さを確実に超過してスクロール可能になるよう 12 枚のウィンドウを配置する
        var candidates: [RawWindowCandidate] = []
        for index in 1...12 {
            let candidate = RawWindowCandidate(
                id: "scroll-w\(index)",
                cgWindowID: CGWindowID(3000 + index),
                pid: pid_t(100 + index),
                bundleIdentifier: "com.example.App\(index)",
                applicationName: "App \(index)",
                title: "Window \(index)",
                lastActivatedAt: now.addingTimeInterval(TimeInterval(-index))
            )
            candidates.append(candidate)
        }
        windowService.stubbedCandidates = candidates

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1280, height: 700))
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)

        let stageView = SwitcherStageManagerView(viewModel: viewModel)
        let hostingView = NSHostingView(rootView: stageView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 248, height: 650)

        let testWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 248, height: 650),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        testWindow.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        // RunLoop を 1 ターン進めて `NSViewRepresentable` の階層接続と初回同期を完了させる
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hostingView.layoutSubtreeIfNeeded()

        guard let scrollView = findScrollView(in: hostingView),
              let documentView = scrollView.documentView else {
            Issue.record("SwitcherStageManagerView 内に NSScrollView / documentView が見つかりませんでした")
            return
        }

        // 先頭状態は 0 であること
        #expect(abs(viewModel.stageManagerLauncherScrollOriginY) < 1.0)

        // 下方向へ 160pt スクロールして通知を発火する
        let targetOffset: CGFloat = 160
        let targetOriginY: CGFloat
        if documentView.isFlipped {
            targetOriginY = documentView.bounds.minY + targetOffset
        } else {
            let topVisibleMinY = max(documentView.bounds.maxY - scrollView.documentVisibleRect.height, documentView.bounds.minY)
            targetOriginY = max(topVisibleMinY - targetOffset, documentView.bounds.minY)
        }
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        let expectedOriginY = SwitcherStageManagerLayout.launcherScrollOriginY(
            documentBounds: documentView.bounds,
            documentVisibleRect: scrollView.documentVisibleRect,
            isDocumentFlipped: documentView.isFlipped
        )
        #expect(expectedOriginY < -100)
        #expect(abs(viewModel.stageManagerLauncherScrollOriginY - expectedOriginY) < 1.0)

        // さらに下へスクロールした際も追従すること
        let secondOffset: CGFloat = 320
        let secondOriginY: CGFloat
        if documentView.isFlipped {
            secondOriginY = documentView.bounds.minY + secondOffset
        } else {
            let topVisibleMinY = max(documentView.bounds.maxY - scrollView.documentVisibleRect.height, documentView.bounds.minY)
            secondOriginY = max(topVisibleMinY - secondOffset, documentView.bounds.minY)
        }
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: secondOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        let expectedSecondOriginY = SwitcherStageManagerLayout.launcherScrollOriginY(
            documentBounds: documentView.bounds,
            documentVisibleRect: scrollView.documentVisibleRect,
            isDocumentFlipped: documentView.isFlipped
        )
        #expect(expectedSecondOriginY < expectedOriginY - 100)
        #expect(abs(viewModel.stageManagerLauncherScrollOriginY - expectedSecondOriginY) < 1.0)

        // パネル高さおよびスクロール領域上端 Y 座標（検索バー分のオフセット）が実測更新されていること
        #expect(viewModel.stageManagerLauncherPanelHeight > 0)
        #expect(viewModel.stageManagerLauncherScrollViewportMinY > 0)
        #expect(viewModel.stageManagerLauncherViewportHeight > 0)

        // 検索キーワード変更で先頭へ戻った際、スクロールオフセットも 0 付近へ再同期されること
        viewModel.updateSearchQuery("App 1")
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        hostingView.layoutSubtreeIfNeeded()
        #expect(abs(viewModel.stageManagerLauncherScrollOriginY) < 1.0)

        // クエリをクリアして 12 件へ戻し、キーボード選択移動（scrollTo）による自動スクロールでもオフセットが追従すること
        viewModel.updateSearchQuery("")
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        hostingView.layoutSubtreeIfNeeded()
        for _ in 0..<9 {
            viewModel.moveSelection(.down)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        hostingView.layoutSubtreeIfNeeded()
        #expect(viewModel.selectedIndex == 9)
        #expect(viewModel.stageManagerLauncherScrollOriginY < -100)
    }

    /// 検索絞り込みで複数ウィンドウグループや単体カードが画面上側のみに残った際、
    /// 3D 射影の下方向突き出し量が正確に算出され十分な下余白が確保されることを検証する
    @Test("projectedBottomOverhang と launcherWindowSectionsExtraBottomPadding がグループ枠・単体カードの下端切れを防ぐ")
    @MainActor
    func stageManagerLauncherBottomPerspectivePaddingPreventsClipping() {
        let now = Date()
        let safari1 = WindowSearchResult(
            entry: Self.makeEntry(
                id: "saf-1",
                cgWindowID: 4001,
                pid: 40,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "機能拡張"
            )
        )
        let safari2 = WindowSearchResult(
            entry: Self.makeEntry(
                id: "saf-2",
                cgWindowID: 4002,
                pid: 40,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "スタートページ"
            )
        )
        let groupedResults = [safari1, safari2]
        let groupedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: groupedResults,
            windowGroups: WindowAppGrouping.group(groupedResults)
        )
        #expect(groupedSections.count == 1)
        #expect(groupedSections[0].isMultiWindowGroup == true)

        let panelWidth = SwitcherPanelLayout.stageManagerPanelWidth
        let screenHeight: CGFloat = 1080
        let contentOriginY = SwitcherStageManagerLayout.scrollVerticalPadding
        guard let vanishingPointY = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: screenHeight,
            panelHeight: 360,
            scrollViewportMinYInPanel: 58
        ) else {
            Issue.record("画面中央消失点の算出に失敗")
            return
        }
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

        // 1. 画面上側に残った 2 枚グループでは青い背面枠右下角が下へ突き出すため、正の突き出し量＋安全余裕が確保されること
        let groupOverhang = SwitcherStageManagerLayout.projectedBottomOverhang(
            sections: groupedSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        let groupExtraBottom = SwitcherStageManagerLayout.launcherWindowSectionsExtraBottomPadding(
            sections: groupedSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        #expect(groupOverhang > 15)
        #expect(groupExtraBottom == groupOverhang + SwitcherStageManagerLayout.bottomPerspectiveSafetyMargin)

        // 実際に背面枠右下角を射影した Y 座標が、確保された下余白（scrollVerticalPadding + groupExtraBottom）の内側へ収まること
        let metrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: groupedSections)
        guard let groupFrame = metrics.sectionFramesByID[groupedSections[0].id] else {
            Issue.record("グループセクションフレームの取得に失敗")
            return
        }
        let contentWidth = panelWidth - SwitcherStageManagerLayout.scrollLeadingPadding - SwitcherStageManagerLayout.scrollTrailingPadding
        let groupTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: groupFrame.height,
            elementCenterY: contentOriginY + groupFrame.midY,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: SwitcherStageManagerLayout.groupInnerPadding,
            vanishingPointY: vanishingPointY
        )
        let projectedBR = SwitcherStageManagerLayout.projectPoint(
            CGPoint(x: contentWidth, y: groupFrame.height),
            using: groupTransform
        )
        let projectedGroupBottomInViewport = contentOriginY + groupFrame.minY + projectedBR.y
        let viewportBottomWithPadding = contentOriginY + metrics.totalHeight + groupExtraBottom + SwitcherStageManagerLayout.scrollVerticalPadding
        #expect(projectedGroupBottomInViewport + SwitcherStageManagerLayout.bottomPerspectiveSafetyMargin <= viewportBottomWithPadding)

        // 2. Reduce Motion（14°）時は通常時（22°）より控えめだが依然として正の突き出し量分が確保されること
        let reducedGroupOverhang = SwitcherStageManagerLayout.projectedBottomOverhang(
            sections: groupedSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: reducedAngle
        )
        #expect(reducedGroupOverhang > 0)
        #expect(reducedGroupOverhang < groupOverhang)

        // 3. 単体カード 1 枚のみ残った場合も下方向突き出し量が正になり切れないこと
        let singleSections = SwitcherStageManagerLayout.buildSections(
            windowResults: [safari1],
            windowGroups: nil
        )
        let singleOverhang = SwitcherStageManagerLayout.projectedBottomOverhang(
            sections: singleSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        #expect(singleOverhang > 0)

        // 4. 候補が多く末尾セクションが画面中央より下にある場合は見上げパースになるため不要な追加余白は 0 であること
        var manyResults: [WindowSearchResult] = []
        for index in 1...8 {
            let entry = Self.makeEntry(
                id: "many-\(index)",
                cgWindowID: CGWindowID(4100 + index),
                pid: pid_t(50 + index),
                bundleIdentifier: "com.example.App\(index)",
                appName: "App \(index)",
                title: "Window \(index)"
            )
            manyResults.append(WindowSearchResult(entry: entry))
        }
        let manySections = SwitcherStageManagerLayout.buildSections(
            windowResults: manyResults,
            windowGroups: nil
        )
        let manyExtraBottom = SwitcherStageManagerLayout.launcherWindowSectionsExtraBottomPadding(
            sections: manySections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        #expect(manyExtraBottom == 0)

        // 5. minimumContentHeight に extraBottomPadding がそのまま加算されること
        let baseMinHeight = SwitcherStageManagerLayout.minimumContentHeight(
            sections: groupedSections,
            appLaunchCount: 0,
            hasLaunchSectionHeader: false
        )
        let paddedMinHeight = SwitcherStageManagerLayout.minimumContentHeight(
            sections: groupedSections,
            appLaunchCount: 0,
            hasLaunchSectionHeader: false,
            extraBottomPadding: groupExtraBottom
        )
        #expect(paddedMinHeight == baseMinHeight + groupExtraBottom)

        // 6. 実際の SwitcherStageManagerView（検索絞り込み後の 2 枚グループ）でも追加下余白込みの高さが確保されること
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "saf-1",
                cgWindowID: 4001,
                pid: 40,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "機能拡張",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "saf-2",
                cgWindowID: 4002,
                pid: 40,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "スタートページ",
                lastActivatedAt: now.addingTimeInterval(-1)
            )
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1728, height: screenHeight))
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("saf")

        let hostingView = NSHostingView(rootView: SwitcherStageManagerView(viewModel: viewModel))
        hostingView.layoutSubtreeIfNeeded()
        let fittedHeight = hostingView.fittingSize.height
        // 検索バー＋2枚グループ基本高さに対して、3D 突き出し分の追加下余白込みの高さが確保されていること
        #expect(fittedHeight >= baseMinHeight + groupExtraBottom)
    }

    /// 通常スイッチャーおよび検索ランチャーにおけるスポットライト横帯ハイライトのジオメトリ・表示判定・上下ソフトフェードを検証する
    @Test("ステージマネージャ型のスポットライト横帯ジオメトリ算出（通常中央固定・ランチャー単体／グループ追従・非表示条件・上下フェード）が仕様通り動作する")
    func stageManagerSpotlightGeometryPureLogic() {
        // インジケーター領域の高さは 1 カードスロット（114pt・上下追加余白なし）
        #expect(SwitcherStageManagerLayout.spotlightVerticalPadding == 0)
        #expect(SwitcherStageManagerLayout.spotlightHeight == SwitcherStageManagerLayout.cardBodyHeight)
        #expect(SwitcherStageManagerLayout.spotlightHeight == 114)

        let now = Date()
        let s1 = WindowSearchResult(entry: Self.makeEntry(id: "sp-s1", cgWindowID: 5001, pid: 51, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1", date: now))
        let s2 = WindowSearchResult(entry: Self.makeEntry(id: "sp-s2", cgWindowID: 5002, pid: 51, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2", date: now.addingTimeInterval(-1)))
        let s3 = WindowSearchResult(entry: Self.makeEntry(id: "sp-s3", cgWindowID: 5003, pid: 51, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 3", date: now.addingTimeInterval(-2)))
        let x1 = WindowSearchResult(entry: Self.makeEntry(id: "sp-x1", cgWindowID: 5004, pid: 52, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Project", date: now.addingTimeInterval(-3)))

        // 1. 通常スイッチャー（ドラムロール式）: 候補 0 件時は非表示（nil）
        #expect(SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: .empty) == nil)

        // 1 件・複数件・グルーピング ON・上限クランプ時いずれもビューポート縦中央固定で 1 カード分の高さになること
        let singleDrumRoll = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1],
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let singleSpotlight = SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: singleDrumRoll)
        #expect(singleSpotlight?.height == SwitcherStageManagerLayout.spotlightHeight)
        #expect(singleSpotlight?.centerY == singleDrumRoll.viewportHeight / 2.0)
        #expect(singleSpotlight?.topY == (singleDrumRoll.viewportHeight - SwitcherStageManagerLayout.spotlightHeight) / 2.0)
        #expect(singleSpotlight?.bottomY == (singleDrumRoll.viewportHeight + SwitcherStageManagerLayout.spotlightHeight) / 2.0)

        let groupedDrumRoll = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [s1, s2, s3, x1],
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 852
        )
        let groupedDrumRollSpotlight = SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: groupedDrumRoll)
        #expect(groupedDrumRollSpotlight?.height == SwitcherStageManagerLayout.spotlightHeight)
        #expect(groupedDrumRollSpotlight?.centerY == groupedDrumRoll.viewportHeight / 2.0)

        // 2. 検索ランチャー（スクロール式）: 空配列および負インデックス時は非表示（nil）
        #expect(SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: [], selectedIndex: 0) == nil)

        let results = [s1, s2, s3, x1]
        let flatSections = SwitcherStageManagerLayout.buildSections(windowResults: results, windowGroups: nil)
        #expect(SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: flatSections, selectedIndex: -1) == nil)

        // グルーピング OFF: 各インデックスの中心 Y が厳密に 1 ステップずつ増加すること
        for idx in results.indices {
            let spotlight = SwitcherStageManagerLayout.launcherSpotlightGeometry(
                sections: flatSections,
                selectedIndex: idx
            )
            let expectedCenterY = SwitcherStageManagerLayout.scrollVerticalPadding
                + CGFloat(idx) * SwitcherStageManagerLayout.defaultCardStepDistance
                + SwitcherStageManagerLayout.cardBodyHeight / 2.0
            #expect(spotlight?.height == SwitcherStageManagerLayout.spotlightHeight)
            #expect(spotlight?.centerY == expectedCenterY)
            #expect(spotlight?.topY == expectedCenterY - SwitcherStageManagerLayout.spotlightHeight / 2.0)
        }

        // グルーピング ON: 3 枚展開グループ内の先頭・中間・末尾および後続単体カードそれぞれで 1 枚分の正確な中心 Y が算出されること
        let groups = WindowAppGrouping.group(results)
        let groupedSections = SwitcherStageManagerLayout.buildSections(windowResults: results, windowGroups: groups)
        let groupStep = SwitcherStageManagerLayout.cardBodyHeight + SwitcherStageManagerLayout.groupCardSpacing

        let g0 = SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 0)
        let g1 = SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 1)
        let g2 = SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 2)
        let g3 = SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 3)

        let expectedG0Center = SwitcherStageManagerLayout.scrollVerticalPadding
            + SwitcherStageManagerLayout.groupInnerPadding
            + SwitcherStageManagerLayout.cardBodyHeight / 2.0
        #expect(g0?.height == SwitcherStageManagerLayout.spotlightHeight)
        #expect(g0?.centerY == expectedG0Center)
        #expect(g1?.centerY == expectedG0Center + groupStep)
        #expect(g2?.centerY == expectedG0Center + groupStep * 2)

        let groupTotalHeight = SwitcherStageManagerLayout.groupInnerPadding * 2
            + SwitcherStageManagerLayout.cardBodyHeight * 3
            + SwitcherStageManagerLayout.groupCardSpacing * 2
        let expectedG3Center = SwitcherStageManagerLayout.scrollVerticalPadding
            + groupTotalHeight
            + SwitcherStageManagerLayout.sectionSpacing
            + SwitcherStageManagerLayout.cardBodyHeight / 2.0
        #expect(g3?.height == SwitcherStageManagerLayout.spotlightHeight)
        #expect(g3?.centerY == expectedG3Center)

        // 下部「アプリを起動」候補行の統一インデックス（ウィンドウ件数以上）では非表示（nil）となること
        #expect(SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 4) == nil)
        #expect(SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: groupedSections, selectedIndex: 5) == nil)

        // 3. 検索ランチャー上下端ソフトフェード割合: 非スクロール時は 0、スクロール時は先頭カードおよびインジケーター上端（14pt）より外側に収まること
        #expect(SwitcherStageManagerLayout.launcherScrollEdgeFadeFraction(viewportHeight: 700, isScrollable: false) == 0)
        #expect(SwitcherStageManagerLayout.launcherScrollEdgeFadeFraction(viewportHeight: 0, isScrollable: true) == 0)
        let fadeFraction = SwitcherStageManagerLayout.launcherScrollEdgeFadeFraction(viewportHeight: 700, isScrollable: true)
        #expect(fadeFraction > 0)
        let fadeHeightInPoints = CGFloat(fadeFraction) * 700
        let firstFlatSpotlightTopY = (SwitcherStageManagerLayout.launcherSpotlightGeometry(sections: flatSections, selectedIndex: 0)?.topY) ?? -1
        #expect(firstFlatSpotlightTopY == SwitcherStageManagerLayout.scrollVerticalPadding)
        #expect(fadeHeightInPoints < firstFlatSpotlightTopY)
    }

    /// 通常スイッチャー・ドラッグ起動・検索ランチャー（ウィンドウ選択／アプリ起動候補選択／空状態）・ライト／ダーク双方でのスポットライト横帯制御とビュー構築を検証する
    @Test("SwitcherStageManagerView の通常スイッチャー・検索ランチャー・空状態・アプリ起動候補選択・ライト／ダーク双方でスポットライト横帯が期待通りに制御・描画される")
    @MainActor
    func stageManagerSpotlightViewIntegrationAndRendering() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "sv-s1", cgWindowID: 5101, pid: 61, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Docs", lastActivatedAt: now),
            RawWindowCandidate(id: "sv-s2", cgWindowID: 5102, pid: 61, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Release", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "sv-x1", cgWindowID: 5103, pid: 62, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Wintch", lastActivatedAt: now.addingTimeInterval(-2))
        ]
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                id: "/Applications/Notes.app",
                displayName: "Notes",
                alternateName: "メモ",
                bundleIdentifier: "com.apple.Notes",
                bundleURL: URL(fileURLWithPath: "/Applications/Notes.app")
            ),
            LaunchableApp(
                id: "/Applications/SafariTech.app",
                displayName: "Safari Technology Preview",
                alternateName: "",
                bundleIdentifier: "com.apple.SafariTechnologyPreview",
                bundleURL: URL(fileURLWithPath: "/Applications/SafariTechnologyPreview.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 1. 通常スイッチャー（グルーピング ON）: 縦中央固定のスポットライト横帯が有効で、ライト・ダーク双方で安全に描画できること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalStageView = SwitcherStageManagerView(viewModel: viewModel)
        let normalSpotlight = normalStageView.drumRollSpotlightGeometry
        #expect(normalSpotlight != nil)
        #expect(normalSpotlight?.height == SwitcherStageManagerLayout.spotlightHeight)
        #expect(normalSpotlight?.centerY == normalStageView.drumRollLayout.viewportHeight / 2.0)

        for scheme in [ColorScheme.light, .dark] {
            let hosting = NSHostingView(
                rootView: SwitcherStageManagerView(viewModel: viewModel)
                    .environment(\.colorScheme, scheme)
            )
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
            #expect(hosting.fittingSize.height > 200)
        }

        // 2. ファイルドラッグ中の Tab 起動セッションでも同様に縦中央固定スポットライト横帯が有効であること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        let dragStageView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(dragStageView.usesDrumRollLayout == true)
        #expect(dragStageView.drumRollSpotlightGeometry != nil)

        // 3. 検索ランチャー（グルーピング ON）: ウィンドウ選択中は選択カード位置へ追従し、アプリ起動候補選択中および空状態では非表示となること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let launcherStageView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(launcherStageView.drumRollSpotlightGeometry == nil)

        let firstSpotlight = launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections)
        #expect(firstSpotlight != nil)

        // グループ内の 2 枚目（index 1）へ移動すると、1 カード＋グループ内間隔分だけ下へ追従すること
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        let secondSpotlight = launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections)
        #expect(secondSpotlight != nil)
        if let firstSpotlight, let secondSpotlight {
            let expectedDelta = SwitcherStageManagerLayout.cardBodyHeight + SwitcherStageManagerLayout.groupCardSpacing
            #expect(secondSpotlight.centerY - firstSpotlight.centerY == expectedDelta)
        }

        // 検索絞り込みでウィンドウ候補（Safari 2 件）＋アプリ起動候補（Safari Technology Preview 1 件）を同時表示
        viewModel.updateSearchQuery("Safari")
        #expect(viewModel.displayedResults.count == 2)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections) != nil)

        // 下部「アプリを起動」候補行（index 2）へ移動するとスポットライト横帯が非表示（nil）になること
        viewModel.moveSelection(.down)
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections) == nil)

        // ウィンドウ候補 0 件（アプリ起動候補のみヒット）の場合も非表示（nil）であること
        viewModel.updateSearchQuery("Notes")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections) == nil)

        // 検索不一致（空状態）の場合も非表示（nil）であること
        viewModel.updateSearchQuery("no-match-xyz")
        #expect(viewModel.emptyState != nil)
        #expect(launcherStageView.launcherSpotlightGeometry(for: launcherStageView.sections) == nil)

        // 4. StageManagerSpotlightHighlightView 単体がライト／ダーク双方で期待高さにレイアウトされること
        for scheme in [ColorScheme.light, .dark] {
            let spotlightHosting = NSHostingView(
                rootView: StageManagerSpotlightHighlightView()
                    .frame(width: SwitcherPanelLayout.stageManagerPanelWidth)
                    .environment(\.colorScheme, scheme)
            )
            spotlightHosting.layoutSubtreeIfNeeded()
            #expect(spotlightHosting.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
            #expect(spotlightHosting.fittingSize.height.rounded() == SwitcherStageManagerLayout.spotlightHeight)
        }
    }

    /// `StageManagerSharedPerspectiveEffect` の `animatableData` が合成済みアンカー Y 座標へ統一され、
    /// 基準座標と動的オフセットの相反更新時でも 3D 射影変換が不連続にならず滑らかに補間されることを検証する
    @Test("StageManagerSharedPerspectiveEffect が合成済みアンカー Y 座標を animatableData とし、移動前後で 3D 射影が不連続にならない")
    func stageManagerSharedPerspectiveEffectUnifiedAnimatableAnchorAndContinuity() {
        let viewportHeight: CGFloat = 600
        let thumbnailSize = CGSize(width: 185, height: SwitcherStageManagerLayout.previewHeight)
        let groupSize = CGSize(
            width: 204,
            height: SwitcherStageManagerLayout.groupInnerPadding * 2
                + SwitcherStageManagerLayout.cardBodyHeight * 2
                + SwitcherStageManagerLayout.groupCardSpacing
        )
        let step = SwitcherStageManagerLayout.defaultCardStepDistance

        for reduceMotion in [false, true] {
            let angle = SwitcherStageManagerCardVisualState.resolve(
                isSelected: false,
                isHovered: false,
                reduceMotion: reduceMotion
            ).rotationDegrees

            // 1. サムネイル（.bottomY）: 移動前（base = 352, dynamic = 0）と切替直後（base = 352 - step, dynamic = +step）で
            //    animatableData（合成済みアンカー Y）および 3D 射影変換が完全一致すること
            let beforeThumbEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                baseAnchorY: 352,
                dynamicOffsetY: 0,
                viewportHeight: viewportHeight,
                rotationDegrees: angle,
                rotationAxisOffsetX: 0
            )
            let switchedThumbEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                baseAnchorY: 352 - step,
                dynamicOffsetY: step,
                viewportHeight: viewportHeight,
                rotationDegrees: angle,
                rotationAxisOffsetX: 0
            )
            #expect(beforeThumbEffect.animatableData == 352)
            #expect(switchedThumbEffect.animatableData == 352)
            #expect(beforeThumbEffect.effectValue(size: thumbnailSize) == switchedThumbEffect.effectValue(size: thumbnailSize))

            // 2. スライド復帰補間（352 -> 352 - step）中、animatableData を連続変化させると右辺 Y が単調に変化しジャンプしないこと
            var interpolatedEffect = switchedThumbEffect
            let targetAnchorY = 352 - step
            var previousProjectedTopRightY: CGFloat?
            for fraction in [0.0, 0.25, 0.5, 0.75, 1.0] as [CGFloat] {
                let currentAnchorY = 352 + (targetAnchorY - 352) * fraction
                interpolatedEffect.animatableData = currentAnchorY
                #expect(interpolatedEffect.effectiveAnchorY == currentAnchorY)

                let projectedTR = SwitcherStageManagerLayout.projectPoint(
                    CGPoint(x: thumbnailSize.width, y: 0),
                    using: interpolatedEffect.effectValue(size: thumbnailSize).m34AdjustedTransform
                )
                if let prevY = previousProjectedTopRightY {
                    // 中央から上側へ移動するほど右下がり（ローカル Y 増加）へ単調遷移する
                    #expect(projectedTR.y > prevY)
                }
                previousProjectedTopRightY = projectedTR.y
            }

            // 3. グループ背面枠（.midY）も同様に合成済みアンカー Y 座標を animatableData とし、切替直後に射影が不連続にならないこと
            let beforeGroupEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .midY,
                baseAnchorY: 300,
                dynamicOffsetY: 0,
                viewportHeight: viewportHeight,
                rotationDegrees: angle,
                rotationAxisOffsetX: SwitcherStageManagerLayout.groupInnerPadding
            )
            let switchedGroupEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .midY,
                baseAnchorY: 300 - step,
                dynamicOffsetY: step,
                viewportHeight: viewportHeight,
                rotationDegrees: angle,
                rotationAxisOffsetX: SwitcherStageManagerLayout.groupInnerPadding
            )
            #expect(beforeGroupEffect.animatableData == 300)
            #expect(switchedGroupEffect.animatableData == 300)
            #expect(beforeGroupEffect.effectValue(size: groupSize) == switchedGroupEffect.effectValue(size: groupSize))
        }
    }

    /// ドラムロールの候補切替（順方向・逆方向・連打・グルーピング ON 背面枠・端退場カード・ファイルドラッグ起動）において、
    /// 切替直後の全カードの合成済みアンカー Y と 3D 射影が移動前と連続一致し、スライド中もグループ背面枠とのズレがないことを検証する
    @Test("ドラムロール候補切替（通常・逆順・連打・グループ・退場カード・ドラッグ起動）で 3D 角度ジャンプと背面枠ズレが発生しない")
    @MainActor
    func stageManagerDrumRollSelectionStepPreservesContinuousPerspectiveAcrossCardsGroupsAndExitingCard() {
        let now = Date()
        let maxViewportHeight: CGFloat = 852
        let thumbSize = CGSize(width: 185, height: SwitcherStageManagerLayout.previewHeight)
        let normalAngle = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: false
        ).rotationDegrees

        /// レイアウトと動的オフセットから `StageManagerPerspectiveContext` を構築するローカルヘルパー
        /// - Parameters:
        ///   - layout: 対象ドラムロールレイアウト
        ///   - dynamicOffsetY: 現在の垂直スライドオフセット
        /// - Returns: 構築された `StageManagerPerspectiveContext`
        func makeContext(
            layout: SwitcherStageManagerDrumRollLayout,
            dynamicOffsetY: CGFloat
        ) -> StageManagerPerspectiveContext {
            StageManagerPerspectiveContext(
                viewportHeight: layout.viewportHeight,
                contentOriginY: layout.contentTopOffsetY,
                dynamicOffsetY: dynamicOffsetY,
                layoutMetrics: SwitcherStageManagerLayout.contentLayoutMetrics(for: layout.sections)
            )
        }

        // 1. グルーピング OFF（5 枚）: Tab（次へ）および Shift+Tab（前へ）切替直後に旧選択・新選択・残留カード・退場カードすべてが移動前と一致すること
        let flatResults: [WindowSearchResult] = (0..<5).map { idx in
            let entry = Self.makeEntry(
                id: "dr-flat-\(idx)",
                cgWindowID: UInt32(6000 + idx),
                pid: pid_t(200 + idx),
                bundleIdentifier: "dev.example.flat\(idx)",
                appName: "App\(idx)",
                title: "Window \(idx)",
                date: now.addingTimeInterval(TimeInterval(-idx))
            )
            return WindowSearchResult(entry: entry)
        }

        let prevFlatLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: flatResults,
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: maxViewportHeight
        )
        let nextFlatLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: flatResults,
            selectedIndex: 2,
            isGrouped: false,
            maxViewportHeight: maxViewportHeight
        )
        let forwardStepOffset = nextFlatLayout.forwardStepDistance
        let prevFlatContext = makeContext(layout: prevFlatLayout, dynamicOffsetY: 0)
        let nextFlatContext = makeContext(layout: nextFlatLayout, dynamicOffsetY: forwardStepOffset)

        // 旧選択（index 1）・新選択（index 2）・その他残留カード（index 0, 3）すべてで合成アンカー Y と射影変換が移動前と一致すること
        for idx in [0, 1, 2, 3] {
            let cardID = SwitcherStageManagerLayout.windowScrollID(for: flatResults[idx].id)
            let prevAnchor = prevFlatContext.cardAnchor(for: cardID)
            let nextAnchor = nextFlatContext.cardAnchor(for: cardID)
            #expect(abs(prevAnchor.effectiveThumbnailBottomY - nextAnchor.effectiveThumbnailBottomY) < 0.001)

            let prevEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                effectiveAnchorY: prevAnchor.effectiveThumbnailBottomY,
                viewportHeight: prevAnchor.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: 0
            )
            let nextEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                effectiveAnchorY: nextAnchor.effectiveThumbnailBottomY,
                viewportHeight: nextAnchor.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: 0
            )
            #expect(prevEffect.effectValue(size: thumbSize) == nextEffect.effectValue(size: thumbSize))
        }

        // 押し出される端の退場カード（index 4: 上端）も移動前の端カード位置・3D 射影と一致すること
        let forwardTransition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: prevFlatLayout,
            nextLayout: nextFlatLayout,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: forwardStepOffset
        )
        #expect(forwardTransition?.exitingCard?.result.entry.id == "dr-flat-4")
        if let exitingTransition = forwardTransition, let exitingCard = exitingTransition.exitingCard {
            let prevEdgeAnchor = prevFlatContext.cardAnchor(for: exitingCard.id)
            let exitingAnchor = StageManagerCardPerspectiveAnchor(
                viewportHeight: nextFlatLayout.viewportHeight,
                baseThumbnailBottomY: exitingTransition.exitingCardTargetY + SwitcherStageManagerLayout.previewHeight,
                dynamicOffsetY: forwardStepOffset
            )
            #expect(abs(prevEdgeAnchor.effectiveThumbnailBottomY - exitingAnchor.effectiveThumbnailBottomY) < 0.001)
        }

        // 2. 連打（スライド途中の残存オフセットあり）: 同方向連打および逆方向切替の直後でも連続一致すること
        let midRemainingOffset: CGFloat = forwardStepOffset * 0.45
        let midContext = makeContext(layout: nextFlatLayout, dynamicOffsetY: midRemainingOffset)

        // 同方向連打（selectedIndex: 2 -> 3）
        let thirdFlatLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: flatResults,
            selectedIndex: 3,
            isGrouped: false,
            maxViewportHeight: maxViewportHeight
        )
        let rapidForwardOffset = thirdFlatLayout.forwardStepDistance + midRemainingOffset
        let rapidForwardContext = makeContext(layout: thirdFlatLayout, dynamicOffsetY: rapidForwardOffset)
        for idx in [1, 2, 3] {
            let cardID = SwitcherStageManagerLayout.windowScrollID(for: flatResults[idx].id)
            #expect(
                abs(
                    midContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                        - rapidForwardContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                ) < 0.001
            )
        }

        // 逆方向切替（selectedIndex: 2 -> 1）
        let rapidBackwardOffset = -prevFlatLayout.backwardStepDistance + midRemainingOffset
        let rapidBackwardContext = makeContext(layout: prevFlatLayout, dynamicOffsetY: rapidBackwardOffset)
        for idx in [1, 2, 3] {
            let cardID = SwitcherStageManagerLayout.windowScrollID(for: flatResults[idx].id)
            #expect(
                abs(
                    midContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                        - rapidBackwardContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                ) < 0.001
            )
        }

        // 3. グルーピング ON（同一アプリ 3 枚グループ + 単体 2 枚）:
        //    グループ内移動直後の各カード・グループ背面枠が移動前と一致し、補間中間フレームでもグループ背面枠と内部サムネイルの 3D 平面が一致すること
        let g1 = WindowSearchResult(entry: Self.makeEntry(id: "dr-g1", cgWindowID: 6101, pid: 310, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 1", date: now))
        let g2 = WindowSearchResult(entry: Self.makeEntry(id: "dr-g2", cgWindowID: 6102, pid: 310, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 2", date: now.addingTimeInterval(-1)))
        let g3 = WindowSearchResult(entry: Self.makeEntry(id: "dr-g3", cgWindowID: 6103, pid: 310, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Tab 3", date: now.addingTimeInterval(-2)))
        let u1 = WindowSearchResult(entry: Self.makeEntry(id: "dr-u1", cgWindowID: 6104, pid: 320, bundleIdentifier: "com.apple.dt.Xcode", appName: "Xcode", title: "Proj", date: now.addingTimeInterval(-3)))
        let u2 = WindowSearchResult(entry: Self.makeEntry(id: "dr-u2", cgWindowID: 6105, pid: 330, bundleIdentifier: "com.apple.Terminal", appName: "Terminal", title: "zsh", date: now.addingTimeInterval(-4)))
        let groupedResults = [g1, g2, g3, u1, u2]

        let prevGroupedLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 0,
            isGrouped: true,
            maxViewportHeight: maxViewportHeight
        )
        let nextGroupedLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: maxViewportHeight
        )
        let groupedStepOffset = nextGroupedLayout.forwardStepDistance
        let prevGroupedContext = makeContext(layout: prevGroupedLayout, dynamicOffsetY: 0)
        let nextGroupedContext = makeContext(layout: nextGroupedLayout, dynamicOffsetY: groupedStepOffset)

        // グループ内旧選択（g1）・新選択（g2）・3 枚目（g3）すべてで、
        // 消失点（viewportHeight / 2）基準の合成アンカー位置と 3D 射影変換が移動前と厳密一致すること
        // （少数枚時は選択位置に応じてビューポート高さが上下対称に数 pt 変化するが、画面中央アンカーと 3D 角度は完全連続）
        for result in [g1, g2, g3] {
            let cardID = SwitcherStageManagerLayout.windowScrollID(for: result.id)
            let prevAnchor = prevGroupedContext.cardAnchor(for: cardID)
            let nextAnchor = nextGroupedContext.cardAnchor(for: cardID)
            let prevRelativeY = prevAnchor.effectiveThumbnailBottomY - prevGroupedLayout.viewportHeight / 2.0
            let nextRelativeY = nextAnchor.effectiveThumbnailBottomY - nextGroupedLayout.viewportHeight / 2.0
            #expect(abs(prevRelativeY - nextRelativeY) < 0.001)

            let prevEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                effectiveAnchorY: prevAnchor.effectiveThumbnailBottomY,
                viewportHeight: prevAnchor.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: 0
            )
            let nextEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .bottomY,
                effectiveAnchorY: nextAnchor.effectiveThumbnailBottomY,
                viewportHeight: nextAnchor.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: 0
            )
            #expect(prevEffect.effectValue(size: thumbSize) == nextEffect.effectValue(size: thumbSize))
        }

        // 複数ウィンドウグループ背面枠も移動前後で消失点基準の合成中央位置および 3D 射影変換が一致し、
        // スライド中間フレームでも内部サムネイルと同一 3D 平面上に乗ること
        if let prevGroupSection = prevGroupedLayout.sections.first(where: \.isMultiWindowGroup),
           let nextGroupSection = nextGroupedLayout.sections.first(where: \.isMultiWindowGroup),
           let prevGroupFrame = prevGroupedContext.layoutMetrics.sectionFramesByID[prevGroupSection.id],
           let nextGroupFrame = nextGroupedContext.layoutMetrics.sectionFramesByID[nextGroupSection.id] {
            let prevGroupMidY = prevGroupedContext.sectionBackdropEffectiveMidY(for: prevGroupSection.id)
            let nextGroupMidY = nextGroupedContext.sectionBackdropEffectiveMidY(for: nextGroupSection.id)
            let prevGroupRelativeMidY = prevGroupMidY - prevGroupedLayout.viewportHeight / 2.0
            let nextGroupRelativeMidY = nextGroupMidY - nextGroupedLayout.viewportHeight / 2.0
            #expect(abs(prevGroupRelativeMidY - nextGroupRelativeMidY) < 0.001)

            let groupPad = SwitcherStageManagerLayout.groupInnerPadding
            let groupWidth = SwitcherPanelLayout.stageManagerPanelWidth
                - SwitcherStageManagerLayout.scrollLeadingPadding
                - SwitcherStageManagerLayout.scrollTrailingPadding
            let prevGroupEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .midY,
                effectiveAnchorY: prevGroupMidY,
                viewportHeight: prevGroupedLayout.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: groupPad
            )
            let nextGroupEffect = StageManagerSharedPerspectiveEffect(
                anchorMode: .midY,
                effectiveAnchorY: nextGroupMidY,
                viewportHeight: nextGroupedLayout.viewportHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: groupPad
            )
            #expect(
                prevGroupEffect.effectValue(size: CGSize(width: groupWidth, height: prevGroupFrame.height))
                    == nextGroupEffect.effectValue(size: CGSize(width: groupWidth, height: nextGroupFrame.height))
            )

            let firstCardID = SwitcherStageManagerLayout.windowScrollID(for: g1.id)
            let targetThumbBottomY = nextGroupedContext.cardAnchor(for: firstCardID).baseThumbnailBottomY
            let targetGroupMidY = nextGroupedContext.sectionBackdropBaseMidY(for: nextGroupSection.id)

            for progress in [0.0, 0.25, 0.5, 0.75, 1.0] as [CGFloat] {
                let offsetAtProgress = groupedStepOffset * (1.0 - progress)
                let thumbEffect = StageManagerSharedPerspectiveEffect(
                    anchorMode: .bottomY,
                    effectiveAnchorY: targetThumbBottomY + offsetAtProgress,
                    viewportHeight: nextGroupedLayout.viewportHeight,
                    rotationDegrees: normalAngle,
                    rotationAxisOffsetX: 0
                )
                let groupEffect = StageManagerSharedPerspectiveEffect(
                    anchorMode: .midY,
                    effectiveAnchorY: targetGroupMidY + offsetAtProgress,
                    viewportHeight: nextGroupedLayout.viewportHeight,
                    rotationDegrees: normalAngle,
                    rotationAxisOffsetX: groupPad
                )

                let groupSize = CGSize(width: groupWidth, height: nextGroupFrame.height)
                let thumbTransform = thumbEffect.effectValue(size: thumbSize).m34AdjustedTransform
                let groupTransform = groupEffect.effectValue(size: groupSize).m34AdjustedTransform
                let thumbTopYInViewport = (targetThumbBottomY + offsetAtProgress) - thumbSize.height
                let groupTopYInViewport = (targetGroupMidY + offsetAtProgress) - nextGroupFrame.height / 2.0

                let projectedThumbTR = SwitcherStageManagerLayout.projectPoint(
                    CGPoint(x: thumbSize.width, y: 0),
                    using: thumbTransform
                )
                let projectedGroupPoint = SwitcherStageManagerLayout.projectPoint(
                    CGPoint(x: groupPad + thumbSize.width, y: groupPad),
                    using: groupTransform
                )
                #expect(abs((groupPad + projectedThumbTR.x) - projectedGroupPoint.x) < 0.05)
                #expect(abs((thumbTopYInViewport + projectedThumbTR.y) - (groupTopYInViewport + projectedGroupPoint.y)) < 0.05)
            }
        } else {
            Issue.record("グルーピング ON 時の複数ウィンドウグループセクションが見つかりませんでした")
        }

        // ビューポート高さが上限クランプで固定される多数枚グルーピング ON 時には絶対合成アンカー Y そのものも厳密一致すること
        let clampedGroupedPrev = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 0,
            isGrouped: true,
            maxViewportHeight: 480
        )
        let clampedGroupedNext = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: groupedResults,
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 480
        )
        #expect(clampedGroupedPrev.viewportHeight == 480)
        #expect(clampedGroupedNext.viewportHeight == 480)
        let clampedPrevContext = makeContext(layout: clampedGroupedPrev, dynamicOffsetY: 0)
        let clampedNextContext = makeContext(layout: clampedGroupedNext, dynamicOffsetY: clampedGroupedNext.forwardStepDistance)
        for result in [g1, g2, g3] {
            let cardID = SwitcherStageManagerLayout.windowScrollID(for: result.id)
            #expect(
                abs(
                    clampedPrevContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                        - clampedNextContext.cardAnchor(for: cardID).effectiveThumbnailBottomY
                ) < 0.001
            )
        }
        if let prevGroupSec = clampedGroupedPrev.sections.first(where: \.isMultiWindowGroup),
           let nextGroupSec = clampedGroupedNext.sections.first(where: \.isMultiWindowGroup) {
            #expect(
                abs(
                    clampedPrevContext.sectionBackdropEffectiveMidY(for: prevGroupSec.id)
                        - clampedNextContext.sectionBackdropEffectiveMidY(for: nextGroupSec.id)
                ) < 0.001
            )
        }

        // 4. ファイルドラッグ中の Tab 起動セッションでも同様に連続した合成アンカー Y が維持されること
        let windowService = MockWindowService()
        windowService.stubbedCandidates = flatResults.map { res in
            RawWindowCandidate(
                id: res.entry.id,
                cgWindowID: res.entry.cgWindowID,
                pid: res.entry.pid,
                bundleIdentifier: res.entry.bundleIdentifier,
                applicationName: res.entry.applicationName,
                title: res.entry.windowTitle,
                lastActivatedAt: res.entry.lastActivatedAt
            )
        }
        let dragViewModel = SwitcherViewModel(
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
        dragViewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        dragViewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        let dragStageView = SwitcherStageManagerView(viewModel: dragViewModel)
        let beforeDragLayout = dragStageView.drumRollLayout
        let beforeDragContext = makeContext(layout: beforeDragLayout, dynamicOffsetY: dragStageView.activeDrumRollSlideOffsetY)

        dragViewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        let afterDragLayout = dragStageView.drumRollLayout
        let afterDragContext = makeContext(layout: afterDragLayout, dynamicOffsetY: dragStageView.activeDrumRollSlideOffsetY)

        let previousSelectedID = SwitcherStageManagerLayout.windowScrollID(for: flatResults[1].id)
        let nextSelectedID = SwitcherStageManagerLayout.windowScrollID(for: flatResults[2].id)
        #expect(
            abs(
                beforeDragContext.cardAnchor(for: previousSelectedID).effectiveThumbnailBottomY
                    - afterDragContext.cardAnchor(for: previousSelectedID).effectiveThumbnailBottomY
            ) < 0.001
        )
        #expect(
            abs(
                beforeDragContext.cardAnchor(for: nextSelectedID).effectiveThumbnailBottomY
                    - afterDragContext.cardAnchor(for: nextSelectedID).effectiveThumbnailBottomY
            ) < 0.001
        )
    }

    /// 選択・ホバー視覚強調のアニメーション分離後も通常・選択・ホバー・サムネイル有無・Reduce Motion ON/OFF・
    /// 検索ランチャー（スクロール式）の 3D パース追従が回帰なく動作することを検証する
    @Test("StageManagerWindowCardView のアニメーション分離後も選択・ホバー・Reduce Motion・検索ランチャー追従に回帰がない")
    @MainActor
    func stageManagerCardScopedHighlightAnimationAndLauncherPerspectiveRegression() {
        let now = Date()
        let entry = Self.makeEntry(
            id: "hl-1",
            cgWindowID: 6201,
            pid: 410,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            title: "Docs",
            date: now
        )
        let result = WindowSearchResult(entry: entry)
        let sampleImage = NSImage(size: NSSize(width: 320, height: 200))
        let sampleIcon = NSImage(size: NSSize(width: 32, height: 32))

        // 1. 選択・ホバー・サムネイル有無の全組み合わせで安全に期待高さへレイアウトされること
        for isSelected in [false, true] {
            for isHovered in [false, true] {
                for thumbnail in [nil, sampleImage] as [NSImage?] {
                    let anchor = StageManagerCardPerspectiveAnchor(
                        viewportHeight: 600,
                        vanishingPointY: 300,
                        baseThumbnailBottomY: 352,
                        dynamicOffsetY: -40
                    )
                    #expect(anchor.effectiveThumbnailBottomY == 312)

                    let card = StageManagerWindowCardView(
                        result: result,
                        thumbnail: thumbnail,
                        icon: sampleIcon,
                        badgeLabel: nil,
                        presentation: .standalone,
                        perspectiveAnchor: anchor,
                        renderLayer: .all,
                        isSelected: isSelected,
                        isHovered: isHovered,
                        isClosing: false,
                        showsAppNameHighlight: false,
                        titleTruncationMode: .middle,
                        language: .japanese,
                        onHoverChanged: { _ in }
                    )

                    let host = NSHostingView(rootView: card.frame(width: 204))
                    host.layoutSubtreeIfNeeded()
                    #expect(host.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight)
                }
            }
        }

        // 2. 検索ランチャー（スクロール式）: スクロールオフセット変化に応じて合成アンカー Y と 3D 射影が遅延・破綻なく追従すること
        let launcherResults: [WindowSearchResult] = (0..<6).map { idx in
            let itemEntry = Self.makeEntry(
                id: "ln-\(idx)",
                cgWindowID: UInt32(6300 + idx),
                pid: pid_t(450 + idx),
                bundleIdentifier: "dev.example.launcher\(idx)",
                appName: "App \(idx)",
                title: "Window \(idx)",
                date: now.addingTimeInterval(TimeInterval(-idx))
            )
            return WindowSearchResult(entry: itemEntry)
        }
        let launcherSections = SwitcherStageManagerLayout.buildSections(
            windowResults: launcherResults,
            windowGroups: nil
        )
        let launcherMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: launcherSections)
        let cardID = SwitcherStageManagerLayout.windowScrollID(for: launcherResults[4].id)
        let thumbSize = CGSize(width: 198, height: SwitcherStageManagerLayout.previewHeight)
        let normalAngle = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: false
        ).rotationDegrees

        let topScrollContext = StageManagerPerspectiveContext(
            viewportHeight: 900,
            vanishingPointY: 368,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            dynamicOffsetY: 0,
            layoutMetrics: launcherMetrics
        )
        let scrolledContext = StageManagerPerspectiveContext(
            viewportHeight: 900,
            vanishingPointY: 368,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            dynamicOffsetY: -360,
            layoutMetrics: launcherMetrics
        )
        let topAnchor = topScrollContext.cardAnchor(for: cardID)
        let scrolledAnchor = scrolledContext.cardAnchor(for: cardID)
        #expect(scrolledAnchor.effectiveThumbnailBottomY == topAnchor.effectiveThumbnailBottomY - 360)

        let topEffect = StageManagerSharedPerspectiveEffect(
            anchorMode: .bottomY,
            effectiveAnchorY: topAnchor.effectiveThumbnailBottomY,
            viewportHeight: topAnchor.viewportHeight,
            vanishingPointY: topAnchor.vanishingPointY,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: 0
        )
        let scrolledEffect = StageManagerSharedPerspectiveEffect(
            anchorMode: .bottomY,
            effectiveAnchorY: scrolledAnchor.effectiveThumbnailBottomY,
            viewportHeight: scrolledAnchor.viewportHeight,
            vanishingPointY: scrolledAnchor.vanishingPointY,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: 0
        )
        let topTR = SwitcherStageManagerLayout.projectPoint(
            CGPoint(x: thumbSize.width, y: 0),
            using: topEffect.effectValue(size: thumbSize).m34AdjustedTransform
        )
        let scrolledTR = SwitcherStageManagerLayout.projectPoint(
            CGPoint(x: thumbSize.width, y: 0),
            using: scrolledEffect.effectValue(size: thumbSize).m34AdjustedTransform
        )
        // スクロール前は画面中央より下で右上がり（topTR.y < 0）、下へスクロール後は画面中央より上で右下がり（scrolledTR.y > 0）へ反転すること
        #expect(topTR.y < 0)
        #expect(scrolledTR.y > 0)
    }

    /// 通常スイッチャー（ドラムロール式）の背景グラデーション範囲（上下インセット）算出ロジックを検証する
    @Test("ステージマネージャ型ドラムロールの背景グラデーション範囲算出（偶数枚・奇数枚・グルーピング差・超過時・権限バナー・異常値）が仕様通り動作する")
    func stageManagerDrumRollBackdropGeometryPureLogic() {
        let now = Date()
        let padding = SwitcherStageManagerLayout.scrollVerticalPadding

        func makeResults(count: Int) -> [WindowSearchResult] {
            (0..<count).map { (idx: Int) -> WindowSearchResult in
                let entry = Self.makeEntry(
                    id: "bg-flat-\(idx)",
                    cgWindowID: UInt32(7000 + idx),
                    pid: pid_t(700 + idx),
                    bundleIdentifier: "dev.example.bg\(idx)",
                    appName: "App \(idx)",
                    title: "Window \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
                return WindowSearchResult(entry: entry)
            }
        }

        // 1. 偶数枚（2・4・6 枚、グルーピング OFF、上限未到達）: 透明フェード滑走路および上側余剰空きを切り詰め上下余白を均等（14pt）にする
        let expectedRunwayInset = SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight - padding
        for count in [2, 4, 6] {
            let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: makeResults(count: count),
                selectedIndex: 1,
                isGrouped: false,
                maxViewportHeight: 1200
            )
            #expect(layout.isOverflowingViewport == false)

            // 選択中カードの縦中央固定は維持されること
            #expect(abs((layout.contentTopOffsetY + layout.selectedCardCenterY) - (layout.viewportHeight / 2.0)) <= 0.5)

            let geometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: layout)
            let topMargin = layout.contentTopOffsetY - geometry.topInset
            let bottomMargin = geometry.bottomY - (layout.contentTopOffsetY + layout.totalContentHeight)

            #expect(geometry.topInset > expectedRunwayInset)
            #expect(geometry.bottomInset == expectedRunwayInset)
            #expect(topMargin == padding)
            #expect(bottomMargin == padding)
            #expect(geometry.height == layout.totalContentHeight + padding * 2)
        }

        // 2. 奇数枚（1 枚は滑走路なしで全面表示、3・5 枚は上下対称の透明滑走路を切り詰めてカード列＋14pt へフィット）
        let oneLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: makeResults(count: 1),
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 1200
        )
        let oneGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: oneLayout)
        #expect(oneGeometry.topInset == 0)
        #expect(oneGeometry.bottomInset == 0)
        #expect(oneGeometry.height == oneLayout.viewportHeight)

        for count in [3, 5] {
            let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: makeResults(count: count),
                selectedIndex: 0,
                isGrouped: false,
                maxViewportHeight: 1200
            )
            #expect(layout.isOverflowingViewport == false)

            let geometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: layout)
            let topMargin = layout.contentTopOffsetY - geometry.topInset
            let bottomMargin = geometry.bottomY - (layout.contentTopOffsetY + layout.totalContentHeight)

            #expect(geometry.topInset == expectedRunwayInset)
            #expect(geometry.bottomInset == expectedRunwayInset)
            #expect(geometry.height == layout.totalContentHeight + padding * 2)
            #expect(topMargin == padding)
            #expect(bottomMargin == padding)
        }

        // 3. グルーピング ON（偶数 4 枚: 上 Chrome 1 / 中央 Finder 1 / 下 VS Code 2 枚グループ）: 上下余白が均等 14pt に揃い背景が間延びしないこと
        let chrome = WindowSearchResult(entry: Self.makeEntry(id: "bg-g-chrome", cgWindowID: 7101, pid: 710, bundleIdentifier: "com.google.Chrome", appName: "Chrome", title: "Home", date: now))
        let finder = WindowSearchResult(entry: Self.makeEntry(id: "bg-g-finder", cgWindowID: 7102, pid: 711, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "Home", date: now.addingTimeInterval(-1)))
        let code1 = WindowSearchResult(entry: Self.makeEntry(id: "bg-g-code1", cgWindowID: 7103, pid: 712, bundleIdentifier: "com.microsoft.VSCode", appName: "Code", title: "README", date: now.addingTimeInterval(-2)))
        let code2 = WindowSearchResult(entry: Self.makeEntry(id: "bg-g-code2", cgWindowID: 7104, pid: 712, bundleIdentifier: "com.microsoft.VSCode", appName: "Code", title: "CHANGELOG", date: now.addingTimeInterval(-3)))

        let groupedEvenLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [chrome, finder, code1, code2],
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 1200
        )
        #expect(groupedEvenLayout.isOverflowingViewport == false)
        let groupedEvenGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: groupedEvenLayout)
        #expect(groupedEvenGeometry.topInset > expectedRunwayInset)
        #expect(groupedEvenGeometry.bottomInset == expectedRunwayInset)
        #expect(groupedEvenLayout.contentTopOffsetY - groupedEvenGeometry.topInset == padding)
        #expect(groupedEvenGeometry.bottomY - (groupedEvenLayout.contentTopOffsetY + groupedEvenLayout.totalContentHeight) == padding)

        // 4. グルーピング ON（奇数 5 枚で上側グループの方が下側単体より高くなる構成）: 上下とも滑走路・余剰空きを切り詰め上下余白 14pt になること
        // ringIndices(count: 5, selectedIndex: 2) = [0, 1, 2, 3, 4]
        // 上側: VS Code 2 枚グループ（6+114+9+114+6 = 249pt）、中央: Finder（114pt）、下側: Chrome + Safari 単体 2 枚（114+12+114 = 240pt）
        let safari = WindowSearchResult(entry: Self.makeEntry(id: "bg-g-safari", cgWindowID: 7105, pid: 713, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Docs", date: now.addingTimeInterval(-4)))
        let groupedOddTopHeavyLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [code1, code2, finder, chrome, safari],
            selectedIndex: 2,
            isGrouped: true,
            maxViewportHeight: 1200
        )
        #expect(groupedOddTopHeavyLayout.isOverflowingViewport == false)
        let groupedOddGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: groupedOddTopHeavyLayout)
        #expect(groupedOddGeometry.topInset == expectedRunwayInset)
        #expect(groupedOddGeometry.bottomInset > expectedRunwayInset)
        #expect(groupedOddTopHeavyLayout.contentTopOffsetY - groupedOddGeometry.topInset == padding)
        #expect(groupedOddGeometry.bottomY - (groupedOddTopHeavyLayout.contentTopOffsetY + groupedOddTopHeavyLayout.totalContentHeight) == padding)

        // 5a. 片側超過（6 枚・maxViewportHeight 852 で下側超過・上側に空きあり）: 上側はカード列上端＋14pt へフィットし下側は 0 となること
        let oneSidedOverflowLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: makeResults(count: 6),
            selectedIndex: 2,
            isGrouped: false,
            maxViewportHeight: 852
        )
        #expect(oneSidedOverflowLayout.isOverflowingViewport == true)
        let oneSidedOverflowGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: oneSidedOverflowLayout)
        #expect(oneSidedOverflowGeometry.topInset > 0)
        #expect(oneSidedOverflowGeometry.bottomInset == 0)
        #expect(oneSidedOverflowLayout.contentTopOffsetY - oneSidedOverflowGeometry.topInset == padding)

        // 5b. 両側超過（12 枚・maxViewportHeight 600）: 上下インセット 0 の全面表示となること
        let overflowingLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: makeResults(count: 12),
            selectedIndex: 1,
            isGrouped: false,
            maxViewportHeight: 600
        )
        #expect(overflowingLayout.isOverflowingViewport == true)
        let overflowingGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: overflowingLayout)
        #expect(overflowingGeometry.topInset == 0)
        #expect(overflowingGeometry.bottomInset == 0)
        #expect(overflowingGeometry.height == overflowingLayout.viewportHeight)

        // 6. 画面収録権限未許可バナー表示時: 上側インセットは常に 0（バナー背面から途切れない）かつ下側余白は 14pt を維持すること
        let bannerEvenGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(
            for: groupedEvenLayout,
            hasPermissionBanner: true
        )
        #expect(bannerEvenGeometry.topInset == 0)
        #expect(bannerEvenGeometry.bottomInset == expectedRunwayInset)
        #expect(bannerEvenGeometry.bottomY - (groupedEvenLayout.contentTopOffsetY + groupedEvenLayout.totalContentHeight) == padding)

        let bannerTopHeavyGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(
            for: groupedOddTopHeavyLayout,
            hasPermissionBanner: true
        )
        #expect(bannerTopHeavyGeometry.topInset == 0)
        #expect(bannerTopHeavyGeometry.bottomInset == groupedOddGeometry.bottomInset)
        #expect(bannerTopHeavyGeometry.bottomY - (groupedOddTopHeavyLayout.contentTopOffsetY + groupedOddTopHeavyLayout.totalContentHeight) == padding)

        // 7. 候補 0 件時および異常寸法時は安全に全面フォールバックすること
        let emptyGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: .empty)
        #expect(emptyGeometry.topInset == 0)
        #expect(emptyGeometry.bottomInset == 0)

        let invalidLayout = SwitcherStageManagerDrumRollLayout(
            sections: groupedEvenLayout.sections,
            totalContentHeight: .nan,
            selectedCardCenterY: 57,
            viewportHeight: -10,
            contentTopOffsetY: .infinity,
            isOverflowingViewport: false,
            forwardStepDistance: 126,
            backwardStepDistance: 126
        )
        let invalidGeometry = SwitcherStageManagerLayout.drumRollBackdropGeometry(for: invalidLayout)
        #expect(invalidGeometry.topInset == 0)
        #expect(invalidGeometry.bottomInset == 0)
        #expect(invalidGeometry.height == 0)
    }

    /// `SwitcherStageManagerView` の背景グラデーション範囲（通常スイッチャー・ドラッグ起動・権限バナー・検索ランチャー非干渉）とレイアウト維持を検証する
    @MainActor
    @Test("SwitcherStageManagerView が通常スイッチャー偶数枚時のみ背景を均等余白へフィットし、パネル高さ・ランチャー・権限バナーと正しく協調する")
    func stageManagerDrumRollBackdropGeometryViewIntegration() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "bgv-1", cgWindowID: 7201, pid: 721, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "Home", lastActivatedAt: now),
            RawWindowCandidate(id: "bgv-2", cgWindowID: 7202, pid: 722, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Documents", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "bgv-3", cgWindowID: 7203, pid: 723, bundleIdentifier: "com.microsoft.VSCode", applicationName: "Code", title: "README", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "bgv-4", cgWindowID: 7204, pid: 723, bundleIdentifier: "com.microsoft.VSCode", applicationName: "Code", title: "CHANGELOG", lastActivatedAt: now.addingTimeInterval(-3))
        ]
        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .granted

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 1000))

        // 1. 通常スイッチャー（4 枚・グルーピング ON・権限許可済み）: 上側インセットで均等余白となり、パネル自体の対称高さは維持される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalView = SwitcherStageManagerView(viewModel: viewModel)
        let normalLayout = normalView.drumRollLayout
        let normalBackdrop = normalView.backdropGeometry
        #expect(normalView.usesDrumRollLayout == true)
        #expect(normalBackdrop.topInset > 0)
        #expect(normalBackdrop.bottomInset == SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight - SwitcherStageManagerLayout.scrollVerticalPadding)
        #expect(normalLayout.contentTopOffsetY - normalBackdrop.topInset == SwitcherStageManagerLayout.scrollVerticalPadding)
        #expect(normalBackdrop.bottomY - (normalLayout.contentTopOffsetY + normalLayout.totalContentHeight) == SwitcherStageManagerLayout.scrollVerticalPadding)
        // 初回表示直後は不要な背景伸縮アニメーションを抑止する
        #expect(normalView.shouldAnimateBackdropTransition == false)

        // NSHostingView での実測パネル高さは選択カード中央固定用の対称 viewportHeight を維持する
        let hosting = NSHostingView(rootView: normalView)
        hosting.layoutSubtreeIfNeeded()
        #expect(hosting.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(hosting.fittingSize.height.rounded() == normalLayout.viewportHeight.rounded())

        // 候補移動後はドラムロール同期の背景アニメーションが有効になること
        viewModel.moveSelection(.down)
        let movedView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(movedView.shouldAnimateBackdropTransition == true)

        // 2. ファイルドラッグ中の Tab 起動セッションでも同様に均等余白フィットが適用されること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        let dragView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(dragView.usesDrumRollLayout == true)
        #expect(dragView.backdropGeometry.topInset > 0)

        // 3. 画面収録権限未許可バナー表示時は上側インセットが 0 となり、バナー背面から背景が途切れないこと
        viewModel.cancel()
        screenRecording.stubbedStatus = .denied
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let deniedView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(deniedView.backdropGeometry.topInset == 0)
        let deniedHosting = NSHostingView(rootView: deniedView)
        deniedHosting.layoutSubtreeIfNeeded()
        #expect(deniedHosting.fittingSize.height > deniedView.drumRollLayout.viewportHeight)

        // 4. 検索ランチャー（ステージマネージャ型）は対象外のため常に全面インセット 0・背景アニメーション無効であること
        viewModel.cancel()
        screenRecording.stubbedStatus = .granted
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let launcherView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(launcherView.usesDrumRollLayout == false)
        #expect(launcherView.backdropGeometry == .full())
        #expect(launcherView.shouldAnimateBackdropTransition == false)
    }

    /// ドラムロールの上下対称ソフトフェード帯ジオメトリおよび S 字カーブマスクストップの対称性・境界クランプを検証する
    @Test("ステージマネージャ型ドラムロールのカード列基準対称フェード領域と S 字マスクストップが少枚数・偶数枚・グルーピング・クランプ・超過時で対称になる")
    func stageManagerDrumRollSymmetricFadeGeometryAndSCurveMaskStops() {
        let now = Date()
        /// テスト用の単体ウィンドウ検索結果配列を生成する
        /// - Parameter count: 生成するウィンドウ件数
        /// - Returns: 生成された `WindowSearchResult` の配列
        func makeResults(count: Int) -> [WindowSearchResult] {
            (0..<count).map { idx in
                let entry = Self.makeEntry(
                    id: "sym-\(idx)",
                    cgWindowID: UInt32(8100 + idx),
                    pid: pid_t(810 + idx),
                    bundleIdentifier: "dev.example.sym\(idx)",
                    appName: "Sym\(idx)",
                    title: "Window \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
                return WindowSearchResult(entry: entry)
            }
        }

        // 1. 空および 1 枚時はフェードなし・マスクストップ空配列
        let emptyFade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: .empty)
        #expect(emptyFade.hasFade == false)
        #expect(SwitcherStageManagerLayout.drumRollMaskStops(for: emptyFade).isEmpty)

        let oneLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: makeResults(count: 1),
            selectedIndex: 0,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let oneFade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: oneLayout)
        #expect(oneFade.hasFade == false)
        #expect(SwitcherStageManagerLayout.drumRollMaskStops(for: oneFade).isEmpty)

        // 2. 非超過（2・3・4・5 枚）: 偶数枚でもパネル端ではなくカード列上下端を基準に上下同一幅（72pt）のフェード帯が適用されること
        for count in [2, 3, 4, 5] {
            let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: makeResults(count: count),
                selectedIndex: 1,
                isGrouped: false,
                maxViewportHeight: 900
            )
            #expect(layout.isOverflowingViewport == false)
            let fade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: layout)
            #expect(fade.hasFade == true)
            #expect(fade.topOpaqueY == layout.contentTopOffsetY)
            #expect(fade.bottomOpaqueY == layout.contentTopOffsetY + layout.totalContentHeight)
            #expect(fade.topFadeBandHeight == SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)
            #expect(fade.bottomFadeBandHeight == SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)
            #expect(fade.topTransparentY >= 0)
            #expect(fade.bottomTransparentY <= layout.viewportHeight)

            // 偶数枚は上側に余剰透明領域（topTransparentY > 0）が存在しても上下フェード帯幅が完全一致すること
            if count.isMultiple(of: 2) {
                #expect(fade.topTransparentY > 0)
            }

            // マスクストップの単調性・鏡像対称性・S 字カーブ特性を確認
            let stops = SwitcherStageManagerLayout.drumRollMaskStops(for: fade)
            #expect(stops.count >= (SwitcherStageManagerLayout.drumRollMaskFadeStopSamples + 1) * 2)
            for idx in 1..<stops.count {
                #expect(stops[idx].location >= stops[idx - 1].location)
            }
            let sampleCount = SwitcherStageManagerLayout.drumRollMaskFadeStopSamples + 1
            let topOffset = fade.topTransparentY > 0.001 ? 1 : 0
            let topBandStops = Array(stops[topOffset..<(topOffset + sampleCount)])
            let bottomBandStops = Array(stops[(topOffset + sampleCount)..<(topOffset + sampleCount * 2)])
            for idx in 0..<sampleCount {
                let mirrored = bottomBandStops[sampleCount - 1 - idx]
                #expect(abs(topBandStops[idx].opacity - mirrored.opacity) < 1e-9)
            }
            // smootherstep の S 字特性: 端付近は緩やか、中央は 0.5
            #expect(topBandStops.first?.opacity == 0.0)
            #expect(topBandStops[1].opacity < 0.05)
            #expect(abs(topBandStops[sampleCount / 2].opacity - 0.5) < 1e-9)
            #expect(topBandStops[sampleCount - 2].opacity > 0.95)
            #expect(topBandStops.last?.opacity == 1.0)
        }

        // 3. 非超過だが画面高さ制約により滑走路がクランプされるケース（5 枚・maxViewportHeight: 700）でも上下同一幅かつ端で 0 へ到達すること
        let clampedNonOverflow = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: makeResults(count: 5),
            selectedIndex: 2,
            isGrouped: false,
            maxViewportHeight: 700
        )
        #expect(clampedNonOverflow.isOverflowingViewport == false)
        #expect(clampedNonOverflow.viewportHeight == 700)
        let clampedFade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: clampedNonOverflow)
        #expect(clampedFade.topFadeBandHeight > SwitcherStageManagerLayout.scrollVerticalPadding)
        #expect(clampedFade.topFadeBandHeight < SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)
        #expect(clampedFade.topFadeBandHeight == clampedFade.bottomFadeBandHeight)
        #expect(clampedFade.topTransparentY == 0)
        #expect(clampedFade.bottomTransparentY == clampedNonOverflow.viewportHeight)

        // 4. グルーピング ON（偶数 4 枚で上下高さが異なる構成）でもカード列上下端基準で完全対称になること
        let g1 = WindowSearchResult(entry: Self.makeEntry(id: "sg-1", cgWindowID: 8201, pid: 821, bundleIdentifier: "com.google.Chrome", appName: "Chrome", title: "A", date: now))
        let g2 = WindowSearchResult(entry: Self.makeEntry(id: "sg-2", cgWindowID: 8202, pid: 822, bundleIdentifier: "com.apple.finder", appName: "Finder", title: "B", date: now.addingTimeInterval(-1)))
        let g3 = WindowSearchResult(entry: Self.makeEntry(id: "sg-3", cgWindowID: 8203, pid: 823, bundleIdentifier: "com.microsoft.VSCode", appName: "Code", title: "C", date: now.addingTimeInterval(-2)))
        let g4 = WindowSearchResult(entry: Self.makeEntry(id: "sg-4", cgWindowID: 8204, pid: 823, bundleIdentifier: "com.microsoft.VSCode", appName: "Code", title: "D", date: now.addingTimeInterval(-3)))
        let groupedLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: [g1, g2, g3, g4],
            selectedIndex: 1,
            isGrouped: true,
            maxViewportHeight: 900
        )
        let groupedFade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: groupedLayout)
        #expect(groupedFade.topFadeBandHeight == groupedFade.bottomFadeBandHeight)
        #expect(groupedFade.topOpaqueY == groupedLayout.contentTopOffsetY)
        #expect(groupedFade.bottomOpaqueY == groupedLayout.contentTopOffsetY + groupedLayout.totalContentHeight)

        // 5. 片側超過（6 枚・852pt）および両側超過（7・8・15 枚・852pt）でも上下同一幅で中央選択カードを侵食しないこと
        for count in [6, 7, 8, 15] {
            let overflowLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: makeResults(count: count),
                selectedIndex: 2,
                isGrouped: false,
                maxViewportHeight: 852
            )
            #expect(overflowLayout.isOverflowingViewport == true)
            let overflowFade = SwitcherStageManagerLayout.drumRollFadeGeometry(for: overflowLayout)
            #expect(overflowFade.topFadeBandHeight == SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)
            #expect(overflowFade.bottomFadeBandHeight == SwitcherStageManagerLayout.drumRollEdgeFadeBandHeight)
            let selectedTop = overflowLayout.viewportHeight / 2.0 - SwitcherStageManagerLayout.cardBodyHeight / 2.0
            let selectedBottom = overflowLayout.viewportHeight / 2.0 + SwitcherStageManagerLayout.cardBodyHeight / 2.0
            #expect(overflowFade.topOpaqueY <= selectedTop)
            #expect(overflowFade.bottomOpaqueY >= selectedBottom)
        }
    }

    /// 超過境界件数（6・7・8 枚）および非超過・多枚数において、空間マスクと個別 opacity の二重フェードが防止されることを検証する
    @Test("ドラムロール遷移算出が非超過では独立合成個別フェードを有効化し、超過境界（6〜8 枚）では二重フェードを防止する")
    func stageManagerDrumRollPreventsDoubleFadeAtOverflowBoundaries() {
        let now = Date()
        /// テスト用の単体ウィンドウ検索結果配列を生成する
        /// - Parameter count: 生成するウィンドウ件数
        /// - Returns: 生成された `WindowSearchResult` の配列
        func makeResults(count: Int) -> [WindowSearchResult] {
            (0..<count).map { idx in
                let entry = Self.makeEntry(
                    id: "df-\(idx)",
                    cgWindowID: UInt32(8300 + idx),
                    pid: pid_t(830 + idx),
                    bundleIdentifier: "dev.example.df\(idx)",
                    appName: "App\(idx)",
                    title: "Window \(idx)",
                    date: now.addingTimeInterval(TimeInterval(-idx))
                )
                return WindowSearchResult(entry: entry)
            }
        }

        // 1. 非超過 4 枚: 上方向・下方向とも退場・登場ともに個別フェード有効かつ独立合成登場カードが構築される
        let fourResults = makeResults(count: 4)
        let fourPrev = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: fourResults, selectedIndex: 1, isGrouped: false, maxViewportHeight: 852)
        let fourNext = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: fourResults, selectedIndex: 2, isGrouped: false, maxViewportHeight: 852)
        let fourForward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: fourPrev,
            nextLayout: fourNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: fourNext.forwardStepDistance
        )
        #expect(fourForward?.exitingCard != nil)
        #expect(fourForward?.usesExitingOpacity == true)
        #expect(fourForward?.usesEnteringOpacity == true)
        #expect(fourForward?.usesCompositeEnteringCard == true)
        #expect(fourForward?.enteringCard?.result.entry.id == fourForward?.enteringWindowID)

        let fourPrevBack = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: fourResults, selectedIndex: 0, isGrouped: false, maxViewportHeight: 852)
        let fourBackward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: fourPrev,
            nextLayout: fourPrevBack,
            direction: -1,
            previousSlideOffset: 0,
            resolvedSlideOffset: -fourPrevBack.backwardStepDistance
        )
        #expect(fourBackward?.exitingCard != nil)
        #expect(fourBackward?.usesExitingOpacity == true)
        #expect(fourBackward?.usesEnteringOpacity == true)
        #expect(fourBackward?.usesCompositeEnteringCard == true)

        // 2. 片側超過 6 枚（852pt）: 上側は非超過のため個別フェード有効、下側は超過端のため空間マスクのみ（二重フェード防止）
        let sixResults = makeResults(count: 6)
        let sixPrev = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: sixResults, selectedIndex: 2, isGrouped: false, maxViewportHeight: 852)
        let sixNext = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: sixResults, selectedIndex: 3, isGrouped: false, maxViewportHeight: 852)
        let sixForward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: sixPrev,
            nextLayout: sixNext,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: sixNext.forwardStepDistance
        )
        #expect(sixForward?.exitingCard != nil)
        #expect(sixForward?.usesExitingOpacity == true)
        #expect(sixForward?.enteringWindowID == nil)
        #expect(sixForward?.usesEnteringOpacity == false)

        let sixBackNext = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: sixResults, selectedIndex: 1, isGrouped: false, maxViewportHeight: 852)
        let sixBackward = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: sixPrev,
            nextLayout: sixBackNext,
            direction: -1,
            previousSlideOffset: 0,
            resolvedSlideOffset: -sixBackNext.backwardStepDistance
        )
        #expect(sixBackward?.exitingCard != nil)
        #expect(sixBackward?.usesExitingOpacity == false)
        #expect(sixBackward?.enteringCard != nil)
        #expect(sixBackward?.usesEnteringOpacity == true)
        #expect(sixBackward?.usesCompositeEnteringCard == true)

        // 3. 超過境界 7 枚・8 枚（852pt）: 退場・登場ともに空間マスクのみで完結するため二重フェードが発生しないこと
        for count in [7, 8] {
            let results = makeResults(count: count)
            let prev = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: results, selectedIndex: 2, isGrouped: false, maxViewportHeight: 852)
            let next = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: results, selectedIndex: 3, isGrouped: false, maxViewportHeight: 852)
            let forward = SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: prev,
                nextLayout: next,
                direction: 1,
                previousSlideOffset: 0,
                resolvedSlideOffset: next.forwardStepDistance
            )
            #expect(forward?.usesExitingOpacity != true)
            #expect(forward?.usesEnteringOpacity != true)
            #expect(forward?.enteringWindowID == nil)

            let backNext = SwitcherStageManagerLayout.buildDrumRollLayout(windowResults: results, selectedIndex: 1, isGrouped: false, maxViewportHeight: 852)
            let backward = SwitcherStageManagerLayout.buildDrumRollTransition(
                previousLayout: prev,
                nextLayout: backNext,
                direction: -1,
                previousSlideOffset: 0,
                resolvedSlideOffset: -backNext.backwardStepDistance
            )
            #expect(backward?.usesExitingOpacity != true)
            #expect(backward?.usesEnteringOpacity != true)
            #expect(backward?.enteringWindowID == nil)
        }
    }

    /// 端カードの左辺アンカー縮小スケール算出、超過時の上下端通過カード判定、および Reduce Motion ON 時の等倍固定を検証する
    @Test("ドラムロール端カードの縮小スケールが非超過・超過の双方で対称連動し、静止時および Reduce Motion ON 時のみ等倍 1.0 固定になる")
    func stageManagerDrumRollEdgeScaleAndReduceMotionBehavior() {
        let minScale = SwitcherStageManagerLayout.drumRollEdgeRollMinScale
        #expect(minScale >= 0.92 && minScale <= 0.94)

        // 1. 進捗に対するスケール算出: 静止・通常は 1.0、退場は 1.0→minScale、登場は minScale→1.0 で完全対称
        #expect(SwitcherStageManagerLayout.drumRollCardScale(role: .none, progress: 0.5) == 1.0)
        #expect(SwitcherStageManagerLayout.drumRollCardScale(role: .exiting, progress: 0.0) == 1.0)
        #expect(abs(SwitcherStageManagerLayout.drumRollCardScale(role: .exiting, progress: 1.0) - minScale) < 1e-6)
        #expect(abs(SwitcherStageManagerLayout.drumRollCardScale(role: .entering, progress: 0.0) - minScale) < 1e-6)
        #expect(SwitcherStageManagerLayout.drumRollCardScale(role: .entering, progress: 1.0) == 1.0)

        for sample in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let exitingScale = SwitcherStageManagerLayout.drumRollCardScale(role: .exiting, progress: sample)
            let mirroredEnteringScale = SwitcherStageManagerLayout.drumRollCardScale(role: .entering, progress: 1.0 - sample)
            #expect(abs(exitingScale - mirroredEnteringScale) < 1e-6)
        }

        // 2. Reduce Motion ON 時は縮小のみ無効化（等倍 1.0 固定）、フェード不透明度はそのまま維持
        for sample in [0.0, 0.25, 0.5, 0.75, 1.0] {
            #expect(SwitcherStageManagerLayout.drumRollCardScale(role: .exiting, progress: sample, reduceMotion: true) == 1.0)
            #expect(SwitcherStageManagerLayout.drumRollCardScale(role: .entering, progress: sample, reduceMotion: true) == 1.0)
        }
        #expect(SwitcherStageManagerLayout.drumRollCardOpacity(role: .exiting, progress: 0.5, usesOpacityFade: true) == 0.5)
        #expect(SwitcherStageManagerLayout.drumRollCardOpacity(role: .entering, progress: 0.5, usesOpacityFade: true) == 0.5)
        #expect(SwitcherStageManagerLayout.drumRollCardOpacity(role: .exiting, progress: 0.5, usesOpacityFade: false) == 1.0)
        #expect(SwitcherStageManagerLayout.drumRollCardOpacity(role: .entering, progress: 0.5, usesOpacityFade: false) == 1.0)

        // 3. 超過時（15 枚・852pt）の上下端通過カード判定
        let now = Date()
        let manyResults: [WindowSearchResult] = (0..<15).map { (idx: Int) -> WindowSearchResult in
            let timestamp = now.addingTimeInterval(TimeInterval(-idx))
            let entry = Self.makeEntry(
                id: "scale-\(idx)",
                cgWindowID: UInt32(8400 + idx),
                pid: pid_t(840 + idx),
                bundleIdentifier: "dev.example.scale\(idx)",
                appName: "Scale\(idx)",
                title: "Window \(idx)",
                date: timestamp
            )
            return WindowSearchResult(entry: entry)
        }
        let overflowLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: manyResults,
            selectedIndex: 5,
            isGrouped: false,
            maxViewportHeight: 852
        )
        let fadeGeometry = SwitcherStageManagerLayout.drumRollFadeGeometry(for: overflowLayout)
        let metrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: overflowLayout.sections)
        let step = overflowLayout.forwardStepDistance

        // 静止中（startSlideOffset == 0）はすべてのカードが等倍 .none
        for section in overflowLayout.sections {
            for item in section.items {
                let thumbBottom = metrics.thumbnailBottomYByCardID[item.id] ?? 0
                let baseTopY = overflowLayout.contentTopOffsetY + thumbBottom - SwitcherStageManagerLayout.previewHeight
                let staticEffect = SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
                    baseCardTopY: baseTopY,
                    startSlideOffset: 0,
                    fadeGeometry: fadeGeometry,
                    reduceMotion: false
                )
                #expect(staticEffect == .none)
            }
        }

        // 上方向スライド（+step）: 上端抜けカードが .exiting、下端進入カードが .entering、中央選択カードは .none、全件 usesOpacityFade == false
        var forwardExitingCount = 0
        var forwardEnteringCount = 0
        for section in overflowLayout.sections {
            for item in section.items {
                let thumbBottom = metrics.thumbnailBottomYByCardID[item.id] ?? 0
                let baseTopY = overflowLayout.contentTopOffsetY + thumbBottom - SwitcherStageManagerLayout.previewHeight
                let effect = SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
                    baseCardTopY: baseTopY,
                    startSlideOffset: step,
                    fadeGeometry: fadeGeometry,
                    reduceMotion: false
                )
                #expect(effect.usesOpacityFade == false)
                if item.index == 5 {
                    #expect(effect == .none)
                }
                if effect.role == .exiting { forwardExitingCount += 1 }
                if effect.role == .entering { forwardEnteringCount += 1 }

                // Reduce Motion ON 時は超過時の上下端通過カードも等倍 .none 固定
                let reducedEffect = SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
                    baseCardTopY: baseTopY,
                    startSlideOffset: step,
                    fadeGeometry: fadeGeometry,
                    reduceMotion: true
                )
                #expect(reducedEffect == .none)
            }
        }
        #expect(forwardExitingCount >= 1)
        #expect(forwardEnteringCount >= 1)

        // 下方向スライド（-step）でも対称に下端退場・上端登場が検出されること
        var backwardExitingCount = 0
        var backwardEnteringCount = 0
        for section in overflowLayout.sections {
            for item in section.items {
                let thumbBottom = metrics.thumbnailBottomYByCardID[item.id] ?? 0
                let baseTopY = overflowLayout.contentTopOffsetY + thumbBottom - SwitcherStageManagerLayout.previewHeight
                let effect = SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
                    baseCardTopY: baseTopY,
                    startSlideOffset: -step,
                    fadeGeometry: fadeGeometry,
                    reduceMotion: false
                )
                #expect(effect.usesOpacityFade == false)
                if effect.role == .exiting { backwardExitingCount += 1 }
                if effect.role == .entering { backwardEnteringCount += 1 }
            }
        }
        #expect(backwardExitingCount >= 1)
        #expect(backwardEnteringCount >= 1)
    }

    /// 超過時スライドの進捗同期・連続押下／逆方向切り返し・独立合成レイヤー描画時のサイズ不変性・ドラッグ起動・ランチャー非干渉を検証する
    @MainActor
    @Test("超過時・非超過時・ドラッグ起動のドラムロール移動で進捗と独立合成描画が破綻なく動作し、パネル高さ膨張やランチャー回帰がない")
    func stageManagerDrumRollOverflowSlideProgressAndCompositeViewRendering() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = (0..<15).map { (idx: Int) -> RawWindowCandidate in
            let timestamp = now.addingTimeInterval(TimeInterval(-idx))
            return RawWindowCandidate(
                id: "ov-\(idx)",
                cgWindowID: UInt32(8500 + idx),
                pid: pid_t(850 + idx),
                bundleIdentifier: "dev.example.ov\(idx)",
                applicationName: "Over\(idx)",
                title: "Window \(idx)",
                lastActivatedAt: timestamp
            )
        }
        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .granted

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 1. 15 枚超過時: transition == nil でもスライド開始時は startOffset != 0・progress == 0.0 で縮小ロール同期可能になること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.drumRollSlideStartOffsetY == 0)
        #expect(viewModel.drumRollTransitionProgress == 1.0)

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollSlideStartOffsetY > 0)
        #expect(viewModel.drumRollTransitionProgress == 0.0)

        let overflowHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        overflowHosting.layoutSubtreeIfNeeded()
        let overflowView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(overflowHosting.fittingSize.height.rounded() == overflowView.drumRollLayout.viewportHeight.rounded())

        // 連続押下後に逆方向へ切り返してもクラッシュ・残像なく完了時に 0 / 1.0 へ収束すること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        let latestToken = viewModel.drumRollSlideToken
        viewModel.completeDrumRollSlideOffsetIfCurrent(token: latestToken)
        #expect(viewModel.drumRollSlideOffsetY == 0)
        #expect(viewModel.drumRollTransitionProgress == 1.0)
        viewModel.finishDrumRollTransitionIfCurrent(token: latestToken)
        #expect(viewModel.drumRollSlideStartOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)

        // 2. 非超過 4 枚＋グルーピング ON（独立合成退場・登場カード描画中）でもビューポート高さが膨張しないこと
        viewModel.cancel()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "c1", cgWindowID: 8601, pid: 861, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "One", lastActivatedAt: now),
            RawWindowCandidate(id: "c2", cgWindowID: 8602, pid: 862, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "Two", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "c3", cgWindowID: 8603, pid: 863, bundleIdentifier: "com.microsoft.VSCode", applicationName: "Code", title: "Three", lastActivatedAt: now.addingTimeInterval(-2)),
            RawWindowCandidate(id: "c4", cgWindowID: 8604, pid: 863, bundleIdentifier: "com.microsoft.VSCode", applicationName: "Code", title: "Four", lastActivatedAt: now.addingTimeInterval(-3))
        ]
        viewModel.updateNormalSwitcherGrouping(true)
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.drumRollTransition?.usesCompositeEnteringCard == true)
        #expect(viewModel.drumRollTransition?.usesExitingOpacity == true)
        let dragView = SwitcherStageManagerView(viewModel: viewModel)
        let dragHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        dragHosting.layoutSubtreeIfNeeded()
        #expect(dragHosting.fittingSize.height.rounded() == dragView.drumRollLayout.viewportHeight.rounded())

        // 3. 検索ランチャーは従来通りドラムロール無効
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let launcherView = SwitcherStageManagerView(viewModel: viewModel)
        #expect(launcherView.usesDrumRollLayout == false)
        #expect(viewModel.drumRollTransition == nil)
        #expect(viewModel.drumRollSlideStartOffsetY == 0)
    }

    /// 選択中キャプチャ拡大（1.10 倍）の定数・Z 順判定・左右上下非クリッピング・3D 下端突き出し補償の純粋ロジックを検証する
    @Test("選択中キャプチャ拡大（1.10 倍）の Z 順・右端／上下端非クリップ・3D 下端突き出し計算が仕様通り動作する")
    func stageManagerSelectedCaptureScaleZOrderAndProjectionBounds() {
        // 1. 拡大率定数と全状態組み合わせ
        #expect(SwitcherStageManagerCardVisualState.defaultScale == 1.0)
        #expect(SwitcherStageManagerCardVisualState.selectedScale == 1.10)

        for isSelected in [false, true] {
            for isHovered in [false, true] {
                for reduceMotion in [false, true] {
                    let state = SwitcherStageManagerCardVisualState.resolve(
                        isSelected: isSelected,
                        isHovered: isHovered,
                        reduceMotion: reduceMotion
                    )
                    let expectedScale: CGFloat = isSelected ? 1.10 : 1.0
                    let expectedAngle: Double = reduceMotion ? 14 : 22
                    #expect(state.scale == expectedScale)
                    #expect(state.rotationDegrees == expectedAngle)
                }
            }
        }

        // 2. 背面キャプチャ層（.captureOnly）の Z 順優先制御
        #expect(
            SwitcherStageManagerLayout.captureSectionZIndex(containsSelected: true)
                > SwitcherStageManagerLayout.captureSectionZIndex(containsSelected: false)
        )
        #expect(
            SwitcherStageManagerLayout.captureCardZIndex(isSelected: true)
                > SwitcherStageManagerLayout.captureCardZIndex(isSelected: false)
        )

        // 3. 標準幅（248pt）・狭幅（200pt）・極小幅（180pt）および通常 22° / Reduce Motion 14° の全条件で
        //    左辺基準 1.10 倍に拡大したキャプチャおよびドロップシャドウがパネル右端・ビューポート上端で見切れないこと
        let previewHeight = SwitcherStageManagerLayout.previewHeight
        let scaledTopInset = SwitcherStageManagerLayout.scrollVerticalPadding
            - previewHeight * (SwitcherStageManagerCardVisualState.selectedScale - 1.0) / 2.0
        #expect(scaledTopInset > SwitcherStageManagerLayout.launcherScrollEdgeFadeHeight)

        for panelWidth in [SwitcherPanelLayout.stageManagerPanelWidth, 200, 180] as [CGFloat] {
            for isMultiWindowGroup in [false, true] {
                let maxWidth = SwitcherStageManagerLayout.maxPreviewWidth(
                    panelWidth: panelWidth,
                    isMultiWindowGroup: isMultiWindowGroup
                )
                let leadingOffset = SwitcherStageManagerLayout.scrollLeadingPadding
                    + (isMultiWindowGroup
                        ? SwitcherStageManagerLayout.groupInnerPadding
                        : SwitcherStageManagerLayout.standaloneThumbnailLeadingPadding)

                for reduceMotion in [false, true] {
                    let state = SwitcherStageManagerCardVisualState.resolve(
                        isSelected: true,
                        isHovered: false,
                        reduceMotion: reduceMotion
                    )
                    let transform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
                        elementHeight: previewHeight,
                        elementCenterY: 300,
                        viewportHeight: 600,
                        rotationDegrees: state.rotationDegrees,
                        rotationAxisOffsetX: 0
                    )
                    let scaledRightPoint = CGPoint(
                        x: maxWidth * state.scale,
                        y: previewHeight * (1.0 + state.scale) / 2.0
                    )
                    let projectedRight = SwitcherStageManagerLayout.projectPoint(
                        scaledRightPoint,
                        using: transform
                    )
                    let panelRightEdgeX = leadingOffset + projectedRight.x
                    // キャプチャ本体だけでなくドロップシャドウ（x = 2 + shadowRadius）も含めてパネル幅内に収まること
                    #expect(panelRightEdgeX + 2 + state.shadowRadius < panelWidth)
                }
            }
        }

        // 4. 検索ランチャーで上部に残った単体カード・複数グループカードが 1.10 倍拡大されても 3D 下端突き出し補償で切れないこと
        let safari1 = WindowSearchResult(
            entry: Self.makeEntry(
                id: "scale-saf-1",
                cgWindowID: 9101,
                pid: 910,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Tab A"
            )
        )
        let safari2 = WindowSearchResult(
            entry: Self.makeEntry(
                id: "scale-saf-2",
                cgWindowID: 9102,
                pid: 910,
                bundleIdentifier: "com.apple.Safari",
                appName: "Safari",
                title: "Tab B"
            )
        )
        let singleSections = SwitcherStageManagerLayout.buildSections(
            windowResults: [safari1],
            windowGroups: nil
        )
        let groupedSections = SwitcherStageManagerLayout.buildSections(
            windowResults: [safari1, safari2],
            windowGroups: WindowAppGrouping.group([safari1, safari2])
        )
        let panelWidth = SwitcherPanelLayout.stageManagerPanelWidth
        let screenHeight: CGFloat = 1080
        let contentOriginY = SwitcherStageManagerLayout.scrollVerticalPadding
        guard let vanishingPointY = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: screenHeight,
            panelHeight: 300,
            scrollViewportMinYInPanel: 58
        ) else {
            Issue.record("画面中央消失点の算出に失敗")
            return
        }
        let normalAngle = SwitcherStageManagerCardVisualState.resolve(
            isSelected: true,
            isHovered: false,
            reduceMotion: false
        ).rotationDegrees

        let unscaledSingleOverhang = SwitcherStageManagerLayout.projectedBottomOverhang(
            sections: singleSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle,
            maxCardScale: SwitcherStageManagerCardVisualState.defaultScale
        )
        let scaledSingleOverhang = SwitcherStageManagerLayout.projectedBottomOverhang(
            sections: singleSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        #expect(scaledSingleOverhang > unscaledSingleOverhang)

        // 実際に 1.10 倍拡大した単体カード右下角の 3D 射影 Y 座標が追加下余白＋下パディング内に収まること
        let singleExtraBottom = SwitcherStageManagerLayout.launcherWindowSectionsExtraBottomPadding(
            sections: singleSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        let singleMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: singleSections)
        let singleTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: previewHeight,
            elementCenterY: contentOriginY + previewHeight / 2.0,
            viewportHeight: screenHeight,
            rotationDegrees: normalAngle,
            rotationAxisOffsetX: 0,
            vanishingPointY: vanishingPointY
        )
        let singleMaxW = SwitcherStageManagerLayout.maxPreviewWidth(panelWidth: panelWidth, isMultiWindowGroup: false)
        let scaledBottomY = previewHeight * (1.0 + SwitcherStageManagerCardVisualState.selectedScale) / 2.0
        let projectedSingleBR = SwitcherStageManagerLayout.projectPoint(
            CGPoint(x: singleMaxW * SwitcherStageManagerCardVisualState.selectedScale, y: scaledBottomY),
            using: singleTransform
        )
        let singleViewportBottom = contentOriginY + singleMetrics.totalHeight + singleExtraBottom
            + SwitcherStageManagerLayout.scrollVerticalPadding
        #expect(
            contentOriginY + projectedSingleBR.y + SwitcherStageManagerLayout.bottomPerspectiveSafetyMargin
                <= singleViewportBottom
        )

        // 複数ウィンドウグループ末尾カードが 1.10 倍拡大された場合も追加下余白内に収まること
        let groupedExtraBottom = SwitcherStageManagerLayout.launcherWindowSectionsExtraBottomPadding(
            sections: groupedSections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: screenHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: normalAngle
        )
        let groupedMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: groupedSections)
        if let tailCardID = groupedSections.first?.items.last?.id,
           let tailThumbBottomY = groupedMetrics.thumbnailBottomYByCardID[tailCardID] {
            let tailCardTopY = contentOriginY + tailThumbBottomY - previewHeight
            let tailTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
                elementHeight: previewHeight,
                elementCenterY: tailCardTopY + previewHeight / 2.0,
                viewportHeight: screenHeight,
                rotationDegrees: normalAngle,
                rotationAxisOffsetX: 0,
                vanishingPointY: vanishingPointY
            )
            let groupedMaxW = SwitcherStageManagerLayout.maxPreviewWidth(panelWidth: panelWidth, isMultiWindowGroup: true)
            let projectedTailBR = SwitcherStageManagerLayout.projectPoint(
                CGPoint(x: groupedMaxW * SwitcherStageManagerCardVisualState.selectedScale, y: scaledBottomY),
                using: tailTransform
            )
            let groupedViewportBottom = contentOriginY + groupedMetrics.totalHeight + groupedExtraBottom
                + SwitcherStageManagerLayout.scrollVerticalPadding
            #expect(
                tailCardTopY + projectedTailBR.y + SwitcherStageManagerLayout.bottomPerspectiveSafetyMargin
                    <= groupedViewportBottom
            )
        } else {
            Issue.record("グループ末尾カードのレイアウト座標取得に失敗")
        }
    }

    /// 選択中キャプチャ拡大時に通常・ドラッグ・ランチャー・グルーピング・スケルトン・終了中・アプリ起動候補選択で枠寸法が変化せず安全に描画されることを検証する
    @Test("選択中キャプチャ拡大が全モード・全状態でカード高さ・パネル寸法を揺らさず安全に描画される")
    @MainActor
    func stageManagerSelectedCaptureScaleLayoutStabilityAcrossAllModes() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "sc1", cgWindowID: 9201, pid: 921, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Alpha", lastActivatedAt: now),
            RawWindowCandidate(id: "sc2", cgWindowID: 9202, pid: 921, bundleIdentifier: "com.apple.Safari", applicationName: "Safari", title: "Beta", lastActivatedAt: now.addingTimeInterval(-1)),
            RawWindowCandidate(id: "sc3", cgWindowID: 9203, pid: 922, bundleIdentifier: "com.apple.dt.Xcode", applicationName: "Xcode", title: "Gamma", lastActivatedAt: now.addingTimeInterval(-2))
        ]
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                id: "/Applications/SafariTech.app",
                displayName: "SafariTech",
                alternateName: "",
                bundleIdentifier: "com.example.SafariTech",
                bundleURL: URL(fileURLWithPath: "/Applications/SafariTech.app")
            )
        ]

        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .denied

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))

        // 1. 個別カード単位: 選択中／非選択・サムネイルあり／スケルトン・終了処理中スピナーいずれでもカード配置枠高さが 114pt 固定であること
        let sampleResult = WindowSearchResult(
            entry: Self.makeEntry(id: "card-1", cgWindowID: 9299, pid: 929, bundleIdentifier: "com.apple.Safari", appName: "Safari", title: "Sample")
        )
        let sampleThumbnail = NSImage(size: NSSize(width: 640, height: 400))
        let sampleIcon = NSImage(size: NSSize(width: 32, height: 32))
        for isSelected in [false, true] {
            for thumbnail in [nil, sampleThumbnail] as [NSImage?] {
                for isClosing in [false, true] {
                    let cardView = StageManagerWindowCardView(
                        result: sampleResult,
                        thumbnail: thumbnail,
                        icon: sampleIcon,
                        badgeLabel: "2",
                        presentation: .standalone,
                        renderLayer: .all,
                        isSelected: isSelected,
                        isHovered: false,
                        isClosing: isClosing,
                        showsAppNameHighlight: false,
                        titleTruncationMode: .middle,
                        language: .japanese,
                        onHoverChanged: { _ in }
                    )
                    #expect(
                        cardView.visualState.scale
                            == (isSelected
                                ? SwitcherStageManagerCardVisualState.selectedScale
                                : SwitcherStageManagerCardVisualState.defaultScale)
                    )
                    let host = NSHostingView(rootView: cardView.frame(width: 204))
                    host.layoutSubtreeIfNeeded()
                    #expect(host.fittingSize.height.rounded() == SwitcherStageManagerLayout.cardBodyHeight.rounded())
                }
            }
        }

        // 2. 通常スイッチャー（グルーピング OFF・権限未許可スケルトン表示）: 選択切替時にパネル幅・高さが変化しないこと
        viewModel.updateNormalSwitcherGrouping(false)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalHost = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        normalHost.layoutSubtreeIfNeeded()
        let initialNormalSize = CGSize(
            width: normalHost.fittingSize.width.rounded(),
            height: normalHost.fittingSize.height.rounded()
        )
        #expect(initialNormalSize.width == SwitcherPanelLayout.stageManagerPanelWidth)

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        normalHost.rootView = SwitcherContentView(viewModel: viewModel)
        normalHost.layoutSubtreeIfNeeded()
        #expect(normalHost.fittingSize.width.rounded() == initialNormalSize.width)
        #expect(normalHost.fittingSize.height.rounded() == initialNormalSize.height)

        // 3. ファイルドラッグ中の Tab 起動セッション（グルーピング ON）でも安全に描画・選択切替できること
        viewModel.cancel()
        viewModel.updateNormalSwitcherGrouping(true)
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        let dragHost = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        dragHost.layoutSubtreeIfNeeded()
        #expect(dragHost.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)

        // 4. 検索ランチャー（グルーピング ON・検索一致＋アプリ起動候補併用）:
        //    選択をウィンドウカード間で動かしてもパネル寸法が揺れず、アプリ起動候補選択時は全ウィンドウセクションが非選択扱いとなること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("Safari")
        #expect(viewModel.displayedResults.count == 2)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(viewModel.isShowingLaunchCandidates == true)

        let launcherView = SwitcherStageManagerView(viewModel: viewModel)
        let launcherHost = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        launcherHost.layoutSubtreeIfNeeded()
        let launcherSizeAtCard0 = CGSize(
            width: launcherHost.fittingSize.width.rounded(),
            height: launcherHost.fittingSize.height.rounded()
        )
        #expect(launcherSizeAtCard0.width == SwitcherPanelLayout.stageManagerPanelWidth)
        #expect(launcherView.sections.first?.containsSelectedIndex(viewModel.selectedIndex) == true)

        // 同グループ内 2 枚目へ移動してもパネル寸法が完全一致すること
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        launcherHost.rootView = SwitcherContentView(viewModel: viewModel)
        launcherHost.layoutSubtreeIfNeeded()
        #expect(launcherHost.fittingSize.width.rounded() == launcherSizeAtCard0.width)
        #expect(launcherHost.fittingSize.height.rounded() == launcherSizeAtCard0.height)

        // 下部のアプリ起動候補行へ移動すると、すべてのウィンドウセクションが非選択（zIndex 0・等倍 1.0）になりパネル寸法も維持されること
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(launcherView.sections.allSatisfy { !$0.containsSelectedIndex(viewModel.selectedIndex) })
        launcherHost.rootView = SwitcherContentView(viewModel: viewModel)
        launcherHost.layoutSubtreeIfNeeded()
        #expect(launcherHost.fittingSize.width.rounded() == launcherSizeAtCard0.width)
        #expect(launcherHost.fittingSize.height.rounded() == launcherSizeAtCard0.height)

        // 空状態でも安全に描画されること
        viewModel.updateSearchQuery("no-match-anywhere-xyz")
        #expect(viewModel.emptyState != nil)
        launcherHost.rootView = SwitcherContentView(viewModel: viewModel)
        launcherHost.layoutSubtreeIfNeeded()
        #expect(launcherHost.fittingSize.width.rounded() == SwitcherPanelLayout.stageManagerPanelWidth)
    }

    /// 端遷移エフェクトが `.none` のカードでは実効進捗が常に 1.0 へ固定され、
    /// `.exiting` / `.entering` の端遷移カードでのみ生進捗が透過されることを検証する
    @Test("ドラムロール端遷移モディファイアの実効進捗が .none カードで定数 1.0 に固定される")
    @MainActor
    func effectiveDrumRollEdgeTransitionProgressLocksNoneRoleToOne() {
        #expect(
            SwitcherStageManagerView.effectiveDrumRollEdgeTransitionProgress(
                rawProgress: 0.0,
                effect: .none
            ) == 1.0
        )
        #expect(
            SwitcherStageManagerView.effectiveDrumRollEdgeTransitionProgress(
                rawProgress: 0.35,
                effect: .none
            ) == 1.0
        )

        let exitingEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
            role: .exiting,
            usesOpacityFade: true,
            scaleIntensity: 1.0
        )
        let enteringEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
            role: .entering,
            usesOpacityFade: false,
            scaleIntensity: 0.8
        )
        #expect(
            SwitcherStageManagerView.effectiveDrumRollEdgeTransitionProgress(
                rawProgress: 0.25,
                effect: exitingEffect
            ) == 0.25
        )
        #expect(
            SwitcherStageManagerView.effectiveDrumRollEdgeTransitionProgress(
                rawProgress: 0.75,
                effect: enteringEffect
            ) == 0.75
        )
    }

    /// GPU 合成（.drawingGroup）適用後のサムネイルカード・終了処理中スピナー付きカード・スケルトンカードがいずれも安全にレイアウト計測できることを検証する
    @Test("StageManagerWindowCardView がサムネイル・終了スピナー・スケルトン各状態で正常にレイアウト描画される")
    @MainActor
    func stageManagerCardDrawingGroupAndClosingOverlayLayoutSafely() {
        let entry = WindowEntry(
            id: "w-gpu-card",
            cgWindowID: 9901,
            pid: 900,
            applicationName: "Safari",
            windowTitle: "GPU Rendered Window"
        )
        let result = WindowSearchResult(entry: entry)
        let thumbnail = NSImage(size: CGSize(width: 320, height: 200))

        // 通常サムネイルカード（.drawingGroup 適用パス）
        let thumbnailCard = StageManagerWindowCardView(
            result: result,
            thumbnail: thumbnail,
            icon: NSImage(size: CGSize(width: 32, height: 32)),
            badgeLabel: "3",
            isSelected: true,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        let thumbnailHost = NSHostingView(rootView: thumbnailCard)
        thumbnailHost.layoutSubtreeIfNeeded()
        #expect(thumbnailHost.fittingSize.height == SwitcherStageManagerLayout.cardBodyHeight)

        // 終了処理中スピナー付きサムネイルカード（closingOverlay が .drawingGroup の外側で描画されるパス）
        let closingCard = StageManagerWindowCardView(
            result: result,
            thumbnail: thumbnail,
            icon: NSImage(size: CGSize(width: 32, height: 32)),
            badgeLabel: nil,
            isSelected: true,
            isHovered: false,
            isClosing: true,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        let closingHost = NSHostingView(rootView: closingCard)
        closingHost.layoutSubtreeIfNeeded()
        #expect(closingHost.fittingSize.height == SwitcherStageManagerLayout.cardBodyHeight)

        // サムネイル未取得時のスケルトンカード（.ultraThinMaterial を含み .drawingGroup 非適用パス）
        let skeletonCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: nil,
            badgeLabel: nil,
            isSelected: false,
            isHovered: true,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .tail,
            language: .japanese,
            onHoverChanged: { _ in }
        )
        let skeletonHost = NSHostingView(rootView: skeletonCard)
        skeletonHost.layoutSubtreeIfNeeded()
        #expect(skeletonHost.fittingSize.height == SwitcherStageManagerLayout.cardBodyHeight)
    }

    /// `SwitcherStageManagerDepthFadeStyle` が 4 辺配置・選択／ホバー／非選択・グループ透過背面枠の仕様通りに方向と不透明度カーブを算出することを検証する
    @Test("SwitcherStageManagerDepthFadeStyle が 4 辺配置と状態別の奥行きフェード方向・不透明度カーブを正確に算出する")
    func depthFadeStyleResolvesDirectionStopsAndStateOpacities() {
        // 4 辺のグラデーション始点（手前辺）・終点（奥辺）
        let expectedEndpoints: [(StageManagerPosition, CGPoint, CGPoint)] = [
            (.left, CGPoint(x: 0.0, y: 0.5), CGPoint(x: 1.0, y: 0.5)),
            (.right, CGPoint(x: 1.0, y: 0.5), CGPoint(x: 0.0, y: 0.5)),
            (.top, CGPoint(x: 0.5, y: 0.0), CGPoint(x: 0.5, y: 1.0)),
            (.bottom, CGPoint(x: 0.5, y: 1.0), CGPoint(x: 0.5, y: 0.0))
        ]
        for (position, expectedStart, expectedEnd) in expectedEndpoints {
            let endpoints = SwitcherStageManagerDepthFadeStyle.gradientEndpoints(for: position)
            #expect(endpoints.startPoint == expectedStart)
            #expect(endpoints.endPoint == expectedEnd)

            let defaultCard = SwitcherStageManagerDepthFadeStyle.resolveForCard(
                isSelected: false,
                isHovered: false,
                position: position
            )
            let hoveredCard = SwitcherStageManagerDepthFadeStyle.resolveForCard(
                isSelected: false,
                isHovered: true,
                position: position
            )
            let selectedCard = SwitcherStageManagerDepthFadeStyle.resolveForCard(
                isSelected: true,
                isHovered: false,
                position: position
            )
            let selectedAndHoveredCard = SwitcherStageManagerDepthFadeStyle.resolveForCard(
                isSelected: true,
                isHovered: true,
                position: position
            )

            #expect(defaultCard.position == position)
            #expect(defaultCard.startPoint == expectedStart)
            #expect(defaultCard.endPoint == expectedEnd)
            #expect(defaultCard.farEdgeOpacity == SwitcherStageManagerDepthFadeStyle.defaultFarEdgeOpacity)
            #expect(hoveredCard.farEdgeOpacity == SwitcherStageManagerDepthFadeStyle.hoveredFarEdgeOpacity)
            #expect(selectedCard.farEdgeOpacity == SwitcherStageManagerDepthFadeStyle.selectedFarEdgeOpacity)
            // 選択中かつホバー時は選択中の奥端不透明度を優先すること
            #expect(selectedAndHoveredCard == selectedCard)
            #expect(selectedCard.farEdgeOpacity > hoveredCard.farEdgeOpacity)
            #expect(hoveredCard.farEdgeOpacity > defaultCard.farEdgeOpacity)

            // 全状態で 4 ストップ構成、手前 1.0 → 奥 farEdgeOpacity へ単調減衰すること
            for style in [defaultCard, hoveredCard, selectedCard] {
                #expect(style.stops.count == 4)
                #expect(style.stops.first?.location == 0.0)
                #expect(style.stops.first?.opacity == 1.0)
                #expect(style.stops.last?.location == 1.0)
                #expect(abs((style.stops.last?.opacity ?? 0) - style.farEdgeOpacity) < 0.0001)
                for idx in 1..<style.stops.count {
                    #expect(style.stops[idx].location > style.stops[idx - 1].location)
                    #expect(style.stops[idx].opacity < style.stops[idx - 1].opacity)
                }
            }

            // 複数ウィンドウグループの透過背面枠も同一方向で選択 0.85 / 非選択 0.60 となること
            let highlightedGroup = SwitcherStageManagerDepthFadeStyle.resolveForGroupBackdrop(
                isHighlighted: true,
                position: position
            )
            let defaultGroup = SwitcherStageManagerDepthFadeStyle.resolveForGroupBackdrop(
                isHighlighted: false,
                position: position
            )
            #expect(highlightedGroup.startPoint == expectedStart)
            #expect(highlightedGroup.endPoint == expectedEnd)
            #expect(highlightedGroup.farEdgeOpacity == SwitcherStageManagerDepthFadeStyle.selectedFarEdgeOpacity)
            #expect(defaultGroup.startPoint == expectedStart)
            #expect(defaultGroup.endPoint == expectedEnd)
            #expect(defaultGroup.farEdgeOpacity == SwitcherStageManagerDepthFadeStyle.defaultFarEdgeOpacity)
        }

        // 異常値入力に対する安全クランプ
        let negativeStop = SwitcherStageManagerDepthFadeStop(location: -0.5, opacity: -1.0)
        #expect(negativeStop.location == 0.0)
        #expect(negativeStop.opacity == 0.0)
        let overflowStop = SwitcherStageManagerDepthFadeStop(location: 2.0, opacity: 1.5)
        #expect(overflowStop.location == 1.0)
        #expect(overflowStop.opacity == 1.0)
        let nanStop = SwitcherStageManagerDepthFadeStop(location: .nan, opacity: .infinity)
        #expect(nanStop.location == 0.0)
        #expect(nanStop.opacity == 0.0)
    }

    /// `StageManagerWindowCardView` が全 4 辺配置・状態別に正しい奥行きフェードスタイルを解決し、スケルトン・終了スピナー付きでも崩れずレイアウトされることを検証する
    @Test("StageManagerWindowCardView が全 4 辺配置と選択・ホバー状態で奥行きフェードを適用しつつ安全にレイアウトされる")
    @MainActor
    func stageManagerWindowCardDepthFadeStyleAndLayoutAcrossAllPositions() {
        let entry = WindowEntry(
            id: "w-depth-fade-card",
            cgWindowID: 9910,
            pid: 910,
            applicationName: "Finder",
            windowTitle: "Documents"
        )
        let result = WindowSearchResult(entry: entry)
        let thumbnail = NSImage(size: CGSize(width: 320, height: 200))

        for position in StageManagerPosition.allCases {
            for (isSelected, isHovered) in [(false, false), (false, true), (true, false)] {
                let card = StageManagerWindowCardView(
                    result: result,
                    thumbnail: isSelected ? thumbnail : nil,
                    icon: NSImage(size: CGSize(width: 32, height: 32)),
                    badgeLabel: "2",
                    position: position,
                    isSelected: isSelected,
                    isHovered: isHovered,
                    isClosing: isSelected,
                    showsAppNameHighlight: false,
                    titleTruncationMode: .middle,
                    language: .japanese,
                    onHoverChanged: { _ in }
                )
                let expectedStyle = SwitcherStageManagerDepthFadeStyle.resolveForCard(
                    isSelected: isSelected,
                    isHovered: isHovered,
                    position: position
                )
                #expect(card.depthFadeStyle == expectedStyle)

                let host = NSHostingView(rootView: card)
                host.layoutSubtreeIfNeeded()
                #expect(host.fittingSize.height == SwitcherStageManagerLayout.cardBodyHeight)
            }
        }
    }
}

private extension ProjectionTransform {
    /// `ProjectionTransform` が内包する 3D 変換行列を `CATransform3D` として取得するテスト用ヘルパー
    var m34AdjustedTransform: CATransform3D {
        CATransform3D(
            m11: m11, m12: m12, m13: 0, m14: m13,
            m21: m21, m22: m22, m23: 0, m24: m23,
            m31: 0, m32: 0, m33: 1, m34: 0,
            m41: m31, m42: m32, m43: 0, m44: m33
        )
    }
}
