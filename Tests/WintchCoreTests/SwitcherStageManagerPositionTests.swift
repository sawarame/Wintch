import AppKit
import CoreGraphics
import SwiftUI
import Testing
@testable import WintchCore

/// ステージマネージャ型の 4 辺配置（左・右・上・下）に関する設定・永続化・パネル配置・3D 射影・ドラムロール・ビュー描画を検証するテストスイート
@Suite("ステージマネージャ型 4 辺配置 (StageManagerPosition) テスト")
struct SwitcherStageManagerPositionTests {
    // MARK: - ドメインモデル・ローカライズ

    /// `StageManagerPosition` の全ケース・既定値・軸判定・5 言語ローカライズが整合することを検証する
    @Test("StageManagerPosition の軸判定と全 5 言語ローカライズが正しく定義される")
    func positionPropertiesAndLocalization() {
        #expect(StageManagerPosition.default == .left)
        #expect(StageManagerPosition.allCases == [.left, .right, .top, .bottom])

        #expect(StageManagerPosition.left.isVertical)
        #expect(!StageManagerPosition.left.isHorizontal)
        #expect(!StageManagerPosition.left.isTrailingAligned)

        #expect(StageManagerPosition.right.isVertical)
        #expect(!StageManagerPosition.right.isHorizontal)
        #expect(StageManagerPosition.right.isTrailingAligned)

        #expect(StageManagerPosition.top.isHorizontal)
        #expect(!StageManagerPosition.top.isVertical)
        #expect(!StageManagerPosition.top.isTrailingAligned)

        #expect(StageManagerPosition.bottom.isHorizontal)
        #expect(!StageManagerPosition.bottom.isVertical)
        #expect(!StageManagerPosition.bottom.isTrailingAligned)

        for language in ResolvedAppLanguage.allCases {
            let strings = AppStrings(language: language)
            #expect(!strings.stageManagerPositionLabel.isEmpty)
            let names = StageManagerPosition.allCases.map { $0.displayName(in: language) }
            #expect(names.allSatisfy { !$0.isEmpty })
            // 4 辺の名称が同一言語内で重複しないこと
            #expect(Set(names).count == 4)
        }
    }

    // MARK: - 永続化

    /// `PreferencesStore` で通常スイッチャーと検索ランチャーの配置位置が独立して永続化・フォールバックされることを検証する
    @Test("PreferencesStore が通常スイッチャー・検索ランチャーのステージマネージャ表示位置を独立保存し不正値を既定値へフォールバックする")
    func preferencesStorePersistenceAndFallback() {
        let suiteName = "dev.wintch.tests.stageManagerPosition.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName)

        // 未保存時は双方とも既定値の .left
        #expect(store.loadNormalStageManagerPosition() == .left)
        #expect(store.loadLauncherStageManagerPosition() == .left)

        // 個別保存・再読込
        store.saveNormalStageManagerPosition(.right)
        store.saveLauncherStageManagerPosition(.bottom)
        #expect(store.loadNormalStageManagerPosition() == .right)
        #expect(store.loadLauncherStageManagerPosition() == .bottom)

        store.saveNormalStageManagerPosition(.top)
        #expect(store.loadNormalStageManagerPosition() == .top)
        #expect(store.loadLauncherStageManagerPosition() == .bottom)

        // 不正値フォールバック
        defaults.set("diagonal", forKey: "dev.wintch.normalStageManagerPosition")
        defaults.set("invalid", forKey: "dev.wintch.launcherStageManagerPosition")
        #expect(store.loadNormalStageManagerPosition() == .left)
        #expect(store.loadLauncherStageManagerPosition() == .left)
    }

    // MARK: - SettingsViewModel / MenuBarContentView / AppCoordinator 同期

    /// 設定画面・メニューバー・コーディネーター間で 4 辺配置が双方向即時同期され、非キャプチャ時の最小権限原則を破らないことを検証する
    @Test("設定画面・メニューバー・AppCoordinator 間でステージマネージャ表示位置が双方向同期され、選択中のみメニューに表示される")
    @MainActor
    func settingsAndMenuBarSyncAndVisibility() {
        let store = MockPreferencesStore()
        let screenRecording = MockScreenRecordingPermissionService()
        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: MockWindowCaptureService(),
            windowFrontPresenter: MockWindowFrontPresenter(),
            preferredLanguagesProvider: { ["ja-JP"] }
        )

        let menuBarView = MenuBarContentView(coordinator: coordinator)

        // 初期状態（リスト型）ではステージマネージャ配置メニューを非表示とし、画面収録権限も参照しない
        #expect(!menuBarView.showsNormalStageManagerPositionMenu)
        #expect(!menuBarView.showsLauncherStageManagerPositionMenu)
        #expect(coordinator.normalStageManagerPosition == .left)
        #expect(coordinator.launcherStageManagerPosition == .left)
        #expect(screenRecording.currentStatusCallCount == 0)

        // 非キャプチャ状態のまま配置位置を更新しても画面収録権限には一切触れない
        coordinator.updateNormalStageManagerPosition(.top)
        #expect(store.storedNormalStageManagerPosition == .top)
        #expect(coordinator.switcherViewModel.normalStageManagerPosition == .top)
        #expect(coordinator.launcherStageManagerPosition == .left)
        #expect(screenRecording.currentStatusCallCount == 0)

        // ステージマネージャ型へ切り替えると該当モードの配置メニューのみ表示される
        coordinator.updateNormalDisplayStyle(.stageManager)
        #expect(menuBarView.showsNormalStageManagerPositionMenu)
        #expect(!menuBarView.showsLauncherStageManagerPositionMenu)

        // メニューバーバインディングからの変更が SettingsViewModel / SwitcherViewModel / Store へ即時反映される
        menuBarView.normalStageManagerPositionBinding.wrappedValue = .right
        #expect(coordinator.normalStageManagerPosition == .right)
        #expect(coordinator.settingsViewModel.normalStageManagerPosition == .right)
        #expect(coordinator.switcherViewModel.normalStageManagerPosition == .right)
        #expect(store.storedNormalStageManagerPosition == .right)

        coordinator.updateLauncherDisplayStyle(.stageManager)
        #expect(menuBarView.showsLauncherStageManagerPositionMenu)
        menuBarView.launcherStageManagerPositionBinding.wrappedValue = .bottom
        #expect(coordinator.launcherStageManagerPosition == .bottom)
        #expect(coordinator.settingsViewModel.launcherStageManagerPosition == .bottom)
        #expect(coordinator.switcherViewModel.launcherStageManagerPosition == .bottom)
        #expect(store.storedLauncherStageManagerPosition == .bottom)

        // 全 5 言語でサブメニュー構成および SettingsView / MenuBarContentView が安全に構築できること
        for language in ResolvedAppLanguage.allCases {
            let descriptors = MenuBarContentView.displaySubmenuDescriptors(in: language)
            let strings = AppStrings(language: language)
            for descriptor in descriptors {
                #expect(descriptor.stageManagerPositionTitle == strings.stageManagerPositionLabel)
                #expect(descriptor.stageManagerPositionTitles.count == 4)
            }
            coordinator.updateAppLanguage(AppLanguage(rawValue: language.rawValue) ?? .system)
            _ = MenuBarContentView(coordinator: coordinator).body
            coordinator.settingsViewModel.selectTab(.switcher)
            _ = SettingsView(viewModel: coordinator.settingsViewModel).body
            coordinator.settingsViewModel.selectTab(.launcher)
            _ = SettingsView(viewModel: coordinator.settingsViewModel).body
        }
    }

    // MARK: - パネル配置・リサイズアンカー

    /// `SwitcherPanelLayout` が 4 辺すべてで正しい配置スタイル・座標・クランプを算出することを検証する
    @Test("SwitcherPanelLayout が 4 辺の配置スタイルと画面端密着座標・安全クランプを正しく算出する")
    func panelLayoutForAllFourEdges() {
        let visibleFrame = CGRect(x: 100, y: 40, width: 1440, height: 860)
        let verticalSize = CGSize(width: 248, height: 420)
        let horizontalSize = CGSize(width: 640, height: 170)

        // 通常スイッチャー
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                normalStageManagerPosition: .left
            ) == .leftCentered
        )
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                normalStageManagerPosition: .right
            ) == .rightCentered
        )
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                normalStageManagerPosition: .top
            ) == .topCentered
        )
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                normalStageManagerPosition: .bottom
            ) == .bottomCentered
        )

        // 検索ランチャー
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                launcherStageManagerPosition: .right
            ) == .rightUpperAnchored
        )
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                launcherStageManagerPosition: .top
            ) == .topCentered
        )
        #expect(
            SwitcherPanelLayout.verticalPlacement(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isNormalSwitcherGroupedByApp: true,
                launcherStageManagerPosition: .bottom
            ) == .bottomCentered
        )

        // 右端・縦中央
        let rightCentered = SwitcherPanelLayout.panelOrigin(
            panelSize: verticalSize,
            in: visibleFrame,
            placement: .rightCentered
        )
        #expect(rightCentered.x + verticalSize.width == visibleFrame.maxX)
        #expect(abs((rightCentered.y + verticalSize.height / 2.0) - visibleFrame.midY) <= 1.0)

        // 右端・上寄せ
        let rightUpper = SwitcherPanelLayout.panelOrigin(
            panelSize: verticalSize,
            in: visibleFrame,
            placement: .rightUpperAnchored
        )
        let topMargin = SwitcherPanelLayout.stageManagerVerticalMargin(for: visibleFrame.height)
        #expect(rightUpper.x + verticalSize.width == visibleFrame.maxX)
        #expect(rightUpper.y + verticalSize.height == visibleFrame.maxY - topMargin)

        // 上端・水平中央
        let topCentered = SwitcherPanelLayout.panelOrigin(
            panelSize: horizontalSize,
            in: visibleFrame,
            placement: .topCentered
        )
        #expect(abs((topCentered.x + horizontalSize.width / 2.0) - visibleFrame.midX) <= 1.0)
        #expect(topCentered.y + horizontalSize.height == visibleFrame.maxY)

        // 下端・水平中央
        let bottomCentered = SwitcherPanelLayout.panelOrigin(
            panelSize: horizontalSize,
            in: visibleFrame,
            placement: .bottomCentered
        )
        #expect(abs((bottomCentered.x + horizontalSize.width / 2.0) - visibleFrame.midX) <= 1.0)
        #expect(bottomCentered.y == visibleFrame.minY)

        // 極小ディスプレイでも最大横幅・検索バー幅が有効領域内に収まること
        let tinyWidth: CGFloat = 320
        let maxHorizontal = SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: tinyWidth)
        let searchBarWidth = SwitcherPanelLayout.stageManagerHorizontalSearchBarWidth(availableScreenWidth: tinyWidth)
        #expect(maxHorizontal <= tinyWidth)
        #expect(searchBarWidth <= maxHorizontal)
    }

    /// `SwitcherPanel` が右端・上端・下端の各配置で外枠クロームを透過し、リサイズ時にアンカー端を維持することを検証する
    @Test("SwitcherPanel が右端・上端・下端配置でリサイズ時もアンカー辺と透過スタイルを維持する")
    @MainActor
    func switcherPanelEdgeAnchorsOnResize() {
        let viewModel = makeStageManagerViewModel(
            normalPosition: .right,
            launcherPosition: .bottom
        )
        let panel = SwitcherPanel(contentView: SwitcherContentView(viewModel: viewModel))
        defer { panel.hidePanel() }

        // 右端配置（.rightUpperAnchored）: 幅縮小後も右端（maxX）と上端（maxY）を維持
        panel.show(mode: .launcher, activateApp: false, makeKeyWindow: false, verticalPlacement: .rightUpperAnchored, cornerRadius: 0)
        #expect(!panel.hasShadow)
        #expect(panel.hostingCornerRadiusForTesting == 0)
        let initialRightMaxX = panel.frame.maxX
        let initialRightMaxY = panel.frame.maxY
        panel.beginContentResizeCycle()
        panel.updateAnchoredSize(to: CGSize(width: 248, height: 320))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(abs(panel.frame.maxX - initialRightMaxX) <= 1.0)
        #expect(abs(panel.frame.maxY - initialRightMaxY) <= 1.0)

        // 上端配置（.topCentered）: 高さ変化後も上端（maxY）と水平中央を維持
        panel.show(mode: .normal, activateApp: false, makeKeyWindow: false, verticalPlacement: .topCentered, cornerRadius: 0)
        #expect(!panel.hasShadow)
        let initialTopMaxY = panel.frame.maxY
        let initialTopMidX = panel.frame.midX
        panel.beginContentResizeCycle()
        panel.updateAnchoredSize(to: CGSize(width: 520, height: 220))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(abs(panel.frame.maxY - initialTopMaxY) <= 1.0)
        #expect(abs(panel.frame.midX - initialTopMidX) <= 1.0)

        // 下端配置（.bottomCentered）: 高さ変化後も下端（minY）と水平中央を維持
        panel.show(mode: .launcher, activateApp: false, makeKeyWindow: false, verticalPlacement: .bottomCentered, cornerRadius: 0)
        #expect(!panel.hasShadow)
        let initialBottomMinY = panel.frame.minY
        let initialBottomMidX = panel.frame.midX
        panel.beginContentResizeCycle()
        panel.updateAnchoredSize(to: CGSize(width: 560, height: 230))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(abs(panel.frame.minY - initialBottomMinY) <= 1.0)
        #expect(abs(panel.frame.midX - initialBottomMidX) <= 1.0)
    }

    // MARK: - 4 辺共通消失点 1 点透視 3D 射影変換

    /// 全 4 辺の 3D 射影変換で、画面端辺が固定・反対辺が奥へ縮小・消失点方向へ収束することを幾何学的に検証する
    @Test("sharedVanishingPointTransform3D が上下左右の 4 辺すべてで画面端手前・内側奥の 1 点透視を生成する")
    func sharedVanishingPoint3DGeometryForAllEdges() {
        let size = CGSize(width: 180, height: 104)
        let viewport: CGFloat = 800
        let center: CGFloat = 400
        let angle: Double = 22

        // 1. 左配置: 左辺（x = 0）固定・右辺（x = w）縮小
        let leftCenterTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: size,
            elementCenterOnAxis: center,
            viewportExtent: viewport,
            rotationDegrees: angle,
            position: .left
        )
        let leftTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: leftCenterTransform)
        let leftBL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: size.height), using: leftCenterTransform)
        let leftTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: 0), using: leftCenterTransform)
        let leftBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: size.height), using: leftCenterTransform)
        #expect(abs(leftTL.x - 0) < 0.01 && abs(leftTL.y - 0) < 0.01)
        #expect(abs(leftBL.x - 0) < 0.01 && abs(leftBL.y - size.height) < 0.01)
        #expect((leftBR.y - leftTR.y) < size.height)

        // 2. 右配置: 右辺（x = w）固定・左辺（x = 0）縮小（左配置と厳密な鏡面対称）
        let rightCenterTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: size,
            elementCenterOnAxis: center,
            viewportExtent: viewport,
            rotationDegrees: angle,
            position: .right
        )
        let rightTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: rightCenterTransform)
        let rightBL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: size.height), using: rightCenterTransform)
        let rightTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: 0), using: rightCenterTransform)
        let rightBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: size.height), using: rightCenterTransform)
        #expect(abs(rightTR.x - size.width) < 0.01 && abs(rightTR.y - 0) < 0.01)
        #expect(abs(rightBR.x - size.width) < 0.01 && abs(rightBR.y - size.height) < 0.01)
        #expect((rightBL.y - rightTL.y) < size.height)
        #expect(abs((rightBL.y - rightTL.y) - (leftBR.y - leftTR.y)) < 0.01)

        // 3. 上配置: 上辺（y = 0）固定・下辺（y = h）縮小、左寄りカードの下辺は右（中央消失点方向）へ寄る
        let topLeftCardTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: size,
            elementCenterOnAxis: 160,
            viewportExtent: viewport,
            rotationDegrees: angle,
            position: .top
        )
        let topTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: topLeftCardTransform)
        let topTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: 0), using: topLeftCardTransform)
        let topBL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: size.height), using: topLeftCardTransform)
        let topBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: size.height), using: topLeftCardTransform)
        #expect(abs(topTL.x - 0) < 0.01 && abs(topTL.y - 0) < 0.01)
        #expect(abs(topTR.x - size.width) < 0.01 && abs(topTR.y - 0) < 0.01)
        #expect((topBR.x - topBL.x) < size.width)
        // 左寄りカードの下辺中心は中央（右方向）へ移動していること
        #expect(((topBL.x + topBR.x) / 2.0) > size.width / 2.0)

        // 4. 下配置: 下辺（y = h）固定・上辺（y = 0）縮小、右寄りカードの上辺は左（中央消失点方向）へ寄る
        let bottomRightCardTransform = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: size,
            elementCenterOnAxis: 640,
            viewportExtent: viewport,
            rotationDegrees: angle,
            position: .bottom
        )
        let bottomTL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: 0), using: bottomRightCardTransform)
        let bottomTR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: 0), using: bottomRightCardTransform)
        let bottomBL = SwitcherStageManagerLayout.projectPoint(CGPoint(x: 0, y: size.height), using: bottomRightCardTransform)
        let bottomBR = SwitcherStageManagerLayout.projectPoint(CGPoint(x: size.width, y: size.height), using: bottomRightCardTransform)
        #expect(abs(bottomBL.x - 0) < 0.01 && abs(bottomBL.y - size.height) < 0.01)
        #expect(abs(bottomBR.x - size.width) < 0.01 && abs(bottomBR.y - size.height) < 0.01)
        #expect((bottomTR.x - bottomTL.x) < size.width)
        // 右寄りカードの上辺中心は中央（左方向）へ移動していること
        #expect(((bottomTL.x + bottomTR.x) / 2.0) < size.width / 2.0)
    }

    // MARK: - 横 1 列レイアウト・グループロール・横ドラムロール・横スクロール

    /// 複数ウィンドウグループ内のタイトル回避インセットが縦配置では末尾カード、横配置では先頭カードへ適用されることを検証する
    @Test("グループ内カードのアイコン回避インセットが縦配置は末尾・横配置は先頭へ適用される")
    func groupedCardPresentationAcrossAxes() {
        let entries = [
            makeWindowEntry(id: "w1", pid: 100, appName: "Safari", title: "Tab 1"),
            makeWindowEntry(id: "w2", pid: 100, appName: "Safari", title: "Tab 2"),
            makeWindowEntry(id: "w3", pid: 100, appName: "Safari", title: "Tab 3")
        ]
        let results = entries.map { WindowSearchResult(entry: $0, score: 0, matchedAppNameRanges: [], matchedTitleRanges: []) }
        let groups = WindowAppGrouping.group(results)
        let section = SwitcherStageManagerLayout.buildSections(windowResults: results, windowGroups: groups)[0]

        for verticalPos in [StageManagerPosition.left, .right] {
            let p0 = SwitcherStageManagerLayout.cardPresentation(in: section, itemOffset: 0, position: verticalPos)
            let p2 = SwitcherStageManagerLayout.cardPresentation(in: section, itemOffset: 2, position: verticalPos)
            #expect(!p0.avoidsGroupOverlayIcon && p0.titlePillLeadingInset == 0)
            #expect(p2.avoidsGroupOverlayIcon && p2.titlePillLeadingInset == SwitcherStageManagerLayout.groupedTailTitleLeadingInset)
        }

        for horizontalPos in [StageManagerPosition.top, .bottom] {
            let p0 = SwitcherStageManagerLayout.cardPresentation(in: section, itemOffset: 0, position: horizontalPos)
            let p2 = SwitcherStageManagerLayout.cardPresentation(in: section, itemOffset: 2, position: horizontalPos)
            #expect(p0.avoidsGroupOverlayIcon && p0.titlePillLeadingInset == SwitcherStageManagerLayout.groupedTailTitleLeadingInset)
            #expect(!p2.avoidsGroupOverlayIcon && p2.titlePillLeadingInset == 0)
        }
    }

    /// 横向きドラムロール（上・下配置）で横幅ステップ距離・中央固定・スライドオフセット・退場登場遷移が正しく機能することを検証する
    @Test("上・下配置の通常スイッチャーで横向きドラムロールのステップ距離・遷移・中央固定が正しく計算される")
    @MainActor
    func horizontalDrumRollLayoutAndViewModelSlide() {
        let candidates = (0..<5).map { index in
            makeRawCandidate(id: "win-\(index)", pid: Int32(100 + index), appName: "App\(index)", title: "Window \(index)")
        }
        let windowService = MockWindowService()
        windowService.stubbedCandidates = candidates

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            normalStageManagerPosition: .top,
            isNormalSwitcherGroupedByApp: false,
            normalPanelPresentationDelay: .zero
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1280, height: 800))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        let initialLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: viewModel.displayedResults,
            selectedIndex: viewModel.selectedIndex,
            isGrouped: false,
            maxViewportHeight: SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: 1280),
            position: .top
        )
        #expect(initialLayout.position == .top)
        #expect(initialLayout.forwardStepDistance == SwitcherStageManagerLayout.defaultCardStepDistance(for: .top))
        #expect(initialLayout.forwardStepDistance == SwitcherStageManagerLayout.horizontalCardBodyWidth + SwitcherStageManagerLayout.sectionSpacing)
        #expect(
            abs((initialLayout.contentTopOffsetY + initialLayout.selectedCardCenterY) - (initialLayout.viewportHeight / 2.0)) <= 1.0
        )

        // 右矢印（次候補）で横ステップ距離（+200pt）のスライドと遷移モデルが同期設定される
        viewModel.moveSelection(.right)
        #expect(viewModel.drumRollSlideStartOffsetY == SwitcherStageManagerLayout.defaultCardStepDistance(for: .top))
        #expect(viewModel.drumRollTransition != nil)
        #expect(viewModel.drumRollTransition?.exitingEdge == .top)
    }

    /// 横スクロール用消失点計算およびスクロールオフセット算出の正確性を検証する
    @Test("横スクロール用消失点と横スクロールオフセットが正確に算出される")
    func horizontalLauncherScrollVanishingPointAndOffset() {
        let vanishingX = SwitcherStageManagerLayout.screenCenteredVanishingPointX(
            availableScreenWidth: 1440,
            panelWidth: 800,
            scrollViewportMinXInPanel: 0
        )
        #expect(vanishingX == 400)

        let offsetStart = SwitcherStageManagerLayout.launcherScrollOriginX(
            documentBounds: CGRect(x: 0, y: 0, width: 1600, height: 170),
            documentVisibleRect: CGRect(x: 0, y: 0, width: 800, height: 170)
        )
        #expect(offsetStart == 0)

        let offsetScrolled = SwitcherStageManagerLayout.launcherScrollOriginX(
            documentBounds: CGRect(x: 0, y: 0, width: 1600, height: 170),
            documentVisibleRect: CGRect(x: 240, y: 0, width: 800, height: 170)
        )
        #expect(offsetScrolled == -240)
    }

    /// 全 4 辺（左・右・上・下）× 通常スイッチャー／検索ランチャー × グルーピング ON/OFF で `SwitcherStageManagerView` が有効寸法で描画できることを検証する
    @Test("全 4 辺の通常スイッチャー・検索ランチャーで SwitcherStageManagerView が安全に描画・計測される")
    @MainActor
    func stageManagerViewRendersCleanlyAcrossAllFourPositions() {
        let candidates = [
            makeRawCandidate(id: "w1", pid: 100, appName: "Safari", title: "Page A"),
            makeRawCandidate(id: "w2", pid: 100, appName: "Safari", title: "Page B"),
            makeRawCandidate(id: "w3", pid: 200, appName: "Xcode", title: "Project")
        ]
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Terminal",
                alternateName: "ターミナル",
                bundleIdentifier: "com.apple.Terminal",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            )
        ]

        let grantedScreenRecording = MockScreenRecordingPermissionService()
        grantedScreenRecording.stubbedStatus = .granted

        for position in StageManagerPosition.allCases {
            for isGrouped in [true, false] {
                let windowService = MockWindowService()
                windowService.stubbedCandidates = candidates

                // 通常スイッチャー（画面収録権限許可済み）
                let normalVM = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    screenRecordingPermissionService: grantedScreenRecording,
                    normalDisplayStyle: .stageManager,
                    normalStageManagerPosition: position,
                    isNormalSwitcherGroupedByApp: isGrouped,
                    normalPanelPresentationDelay: .zero
                )
                normalVM.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
                normalVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

                let normalView = SwitcherStageManagerView(viewModel: normalVM)
                let normalHosting = NSHostingView(rootView: normalView)
                normalHosting.layoutSubtreeIfNeeded()
                let normalSize = normalHosting.fittingSize
                #expect(normalSize.width > 0 && normalSize.height > 0)
                if position.isHorizontal {
                    #expect(normalSize.height == SwitcherStageManagerLayout.horizontalStageBandHeight)
                } else {
                    #expect(normalSize.width == SwitcherPanelLayout.stageManagerPanelWidth)
                }

                // 検索ランチャー（ウィンドウ候補＋アプリ起動候補あり）
                let launcherVM = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    installedAppService: installedAppService,
                    screenRecordingPermissionService: grantedScreenRecording,
                    launcherDisplayStyle: .stageManager,
                    launcherStageManagerPosition: position,
                    isLauncherGroupedByApp: isGrouped
                )
                launcherVM.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
                launcherVM.handleHotKeyEvent(.launcherTriggerPressed)

                let launcherView = SwitcherStageManagerView(viewModel: launcherVM)
                let launcherHosting = NSHostingView(rootView: launcherView)
                launcherHosting.layoutSubtreeIfNeeded()
                let launcherSize = launcherHosting.fittingSize
                #expect(launcherSize.width > 0 && launcherSize.height > 0)
                if position.isHorizontal {
                    // 検索バー＋横スクロールカード帯のためカード帯単独より高さが大きいこと
                    #expect(launcherSize.height > SwitcherStageManagerLayout.horizontalStageBandHeight)
                } else {
                    #expect(launcherSize.width == SwitcherPanelLayout.stageManagerPanelWidth)
                }

                // 検索ランチャー（候補 0 件の空状態）
                launcherVM.updateSearchQuery("zzzz_no_match_query")
                let emptyHosting = NSHostingView(rootView: SwitcherStageManagerView(viewModel: launcherVM))
                emptyHosting.layoutSubtreeIfNeeded()
                let emptySize = emptyHosting.fittingSize
                #expect(emptySize.width > 0 && emptySize.height > 0)
            }
        }
    }

    /// 上・下配置の検索ランチャーでアプリ起動候補が検索バー直結の独立縦リストとして表示され、横ウィンドウ帯が最大幅を超過しないことを検証する
    @Test("上・下配置の検索ランチャーで横ウィンドウ帯の幅が厳密クランプされ、アプリ起動候補が検索バー直結の縦リストとして収まる")
    @MainActor
    func horizontalLauncherSeparatesAppLaunchListAndClampsWindowBandWidth() {
        let manyCandidates = (0..<10).map { index in
            makeRawCandidate(id: "w-\(index)", pid: Int32(100 + index), appName: "Browser\(index)", title: "Tab \(index)")
        }
        let manyApps = (0..<10).map { index in
            LaunchableApp(
                displayName: "AppTool\(index)",
                alternateName: "Tool\(index)",
                bundleIdentifier: "com.example.tool.\(index)",
                bundleURL: URL(fileURLWithPath: "/Applications/AppTool\(index).app")
            )
        }

        let grantedScreenRecording = MockScreenRecordingPermissionService()
        grantedScreenRecording.stubbedStatus = .granted
        let screenSize = CGSize(width: 1280, height: 800)
        let maxHorizontalWidth = SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: screenSize.width)

        // 純粋幅算出および縦リスト高さクランプの検証
        #expect(SwitcherStageManagerLayout.horizontalWindowSectionsContentWidth(sections: []) == 0)
        #expect(SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight(availableScreenHeight: 800) == SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight)
        #expect(SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight(availableScreenHeight: 360) < SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight)

        for position in [StageManagerPosition.top, .bottom] {
            let windowService = MockWindowService()
            windowService.stubbedCandidates = manyCandidates
            let installedAppService = MockInstalledAppService()
            installedAppService.stubbedApps = manyApps

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: MockHotKeyMonitor(),
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                installedAppService: installedAppService,
                screenRecordingPermissionService: grantedScreenRecording,
                launcherDisplayStyle: .stageManager,
                launcherStageManagerPosition: position,
                isLauncherGroupedByApp: false
            )
            viewModel.updateAvailableScreenSize(screenSize)
            viewModel.handleHotKeyEvent(.launcherTriggerPressed)

            // 1. 多数ウィンドウ表示時も横幅が maxHorizontalWidth を超過しないこと
            let baseHosting = NSHostingView(rootView: SwitcherStageManagerView(viewModel: viewModel))
            baseHosting.layoutSubtreeIfNeeded()
            let baseSize = baseHosting.fittingSize
            #expect(baseSize.width <= maxHorizontalWidth + 1.0)

            // 2. アプリ起動候補のみヒット（ウィンドウ 0 件）時は横ウィンドウ帯を省き、検索バー幅＋縦リスト高さ上限内に収まること
            viewModel.updateSearchQuery("AppTool")
            #expect(viewModel.displayedResults.isEmpty)
            #expect(viewModel.displayedAppResults.count == 10)
            let appOnlyHosting = NSHostingView(rootView: SwitcherStageManagerView(viewModel: viewModel))
            appOnlyHosting.layoutSubtreeIfNeeded()
            let appOnlySize = appOnlyHosting.fittingSize
            let expectedSearchWidth = SwitcherPanelLayout.stageManagerHorizontalSearchBarWidth(availableScreenWidth: screenSize.width)
            #expect(appOnlySize.width <= expectedSearchWidth + SwitcherStageManagerLayout.scrollVerticalPadding * 2 + 2.0)
            #expect(appOnlySize.height < screenSize.height)
            #expect(appOnlySize.height > SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight)
        }
    }

    /// 横ウィンドウ帯・縦アプリ起動候補リストの直接スクロール目標計算およびオーバーレイスクロールインジケーター算出を検証する
    @Test("横ウィンドウ帯と縦アプリ起動候補リストのスクロール目標位置・オーバーレイインジケーターが正確に計算される")
    func directScrollTargetsAndOverlayIndicatorMetrics() {
        // 横ウィンドウ帯: 中央カードはビューポート中央へ、先頭・末尾は [0, maxScrollX] へクランプ
        #expect(
            SwitcherStageManagerLayout.horizontalScrollTargetOffsetX(
                cardCenterX: 100,
                viewportWidth: 800,
                contentWidth: 2000
            ) == 0
        )
        #expect(
            SwitcherStageManagerLayout.horizontalScrollTargetOffsetX(
                cardCenterX: 1000,
                viewportWidth: 800,
                contentWidth: 2000
            ) == 600
        )
        #expect(
            SwitcherStageManagerLayout.horizontalScrollTargetOffsetX(
                cardCenterX: 1900,
                viewportWidth: 800,
                contentWidth: 2000
            ) == 1200
        )

        // 縦アプリ起動候補リスト: 10 件の合計高さおよび可視外行への最小限スクロール追従
        let contentHeight = SwitcherStageManagerLayout.horizontalAppLaunchListContentHeight(appCount: 10)
        #expect(contentHeight == CGFloat(10 * 42 + 9 * 4))
        let viewportHeight: CGFloat = 200
        // 可視範囲内の行（index 2: minY = 92, maxY = 134）は現在位置 0 を維持
        #expect(
            SwitcherStageManagerLayout.verticalScrollTargetOffsetY(
                itemMinY: 92,
                itemHeight: 42,
                currentOffsetY: 0,
                viewportHeight: viewportHeight,
                contentHeight: contentHeight,
                edgeMargin: 6
            ) == 0
        )
        // 下側にはみ出す行（index 5: minY = 230, maxY = 272）は下端＋余白が収まる位置（78）へスクロール
        #expect(
            SwitcherStageManagerLayout.verticalScrollTargetOffsetY(
                itemMinY: 230,
                itemHeight: 42,
                currentOffsetY: 0,
                viewportHeight: viewportHeight,
                contentHeight: contentHeight,
                edgeMargin: 6
            ) == 78
        )
        // 上側にはみ出す行（index 0: minY = 0）へ循環復帰時は先頭（0）へ戻る
        #expect(
            SwitcherStageManagerLayout.verticalScrollTargetOffsetY(
                itemMinY: 0,
                itemHeight: 42,
                currentOffsetY: 200,
                viewportHeight: viewportHeight,
                contentHeight: contentHeight,
                edgeMargin: 6
            ) == 0
        )

        // オーバーレイスクロールインジケーター: 非スクロール時は nil、スクロール可能時は進捗 0→1 に応じてつまみが移動
        #expect(
            SwitcherStageManagerLayout.overlayScrollIndicatorMetrics(
                scrollOrigin: 0,
                viewportExtent: 200,
                contentExtent: 180,
                trackLength: 192
            ) == nil
        )
        let topMetrics = SwitcherStageManagerLayout.overlayScrollIndicatorMetrics(
            scrollOrigin: 0,
            viewportExtent: 200,
            contentExtent: 456,
            trackLength: 192
        )
        let bottomMetrics = SwitcherStageManagerLayout.overlayScrollIndicatorMetrics(
            scrollOrigin: -256,
            viewportExtent: 200,
            contentExtent: 456,
            trackLength: 192
        )
        #expect(topMetrics != nil && bottomMetrics != nil)
        #expect(topMetrics?.thumbOffset == 0)
        if let bottomMetrics {
            #expect(abs((bottomMetrics.thumbOffset + bottomMetrics.thumbLength) - 192) <= 0.5)
        }
    }

    /// 上・下配置の検索ランチャーで `Option + Tab` や矢印キー移動に応じて実際の `NSScrollView` が追従することを検証する
    @Test("上・下配置の検索ランチャーでキー移動時にアプリ起動候補縦リストの NSScrollView が実際に追従する")
    @MainActor
    func horizontalLauncherAppListActuallyScrollsOnKeyNavigation() {
        let manyApps = (0..<12).map { index in
            LaunchableApp(
                displayName: "TestApp\(String(format: "%02d", index))",
                alternateName: "テストアプリ\(index)",
                bundleIdentifier: "com.example.testapp.\(index)",
                bundleURL: URL(fileURLWithPath: "/Applications/TestApp\(index).app")
            )
        }
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = manyApps
        let screenRecording = MockScreenRecordingPermissionService()
        screenRecording.stubbedStatus = .granted

        let viewModel = SwitcherViewModel(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecording,
            launcherDisplayStyle: .stageManager,
            launcherStageManagerPosition: .bottom,
            isLauncherGroupedByApp: false
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1280, height: 800))
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("TestApp")
        #expect(viewModel.displayedAppResults.count == 12)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(rootView: SwitcherStageManagerView(viewModel: viewModel))
        window.contentView = hostingView
        window.orderFront(nil)
        defer { window.orderOut(nil) }

        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        // Option + Tab 相当（トリガー押下）および下矢印キーで下側の候補（index 8）まで移動する
        for step in 0..<8 {
            if step % 2 == 0 {
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            } else {
                viewModel.moveSelection(.down)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))

        #expect(viewModel.selectedIndex == 8)
        #expect(viewModel.stageManagerHorizontalAppLaunchScrollRequest != nil)
        #expect((viewModel.stageManagerHorizontalAppLaunchScrollRequest?.offsetFromStart ?? 0) > 100)
        // 実際の NSScrollView が先頭（0）から下方向へスクロールしていること
        #expect(viewModel.stageManagerHorizontalAppLaunchScrollOriginY < -50)

        // 末尾を超えた先頭循環（または検索リセット）で先頭付近へ復帰すること
        for _ in 0..<4 {
            viewModel.moveSelection(.down)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.stageManagerHorizontalAppLaunchScrollOriginY > -10)
    }

    // MARK: - テストヘルパー

    /// テスト用の `SwitcherViewModel` を生成する
    /// - Parameters:
    ///   - normalPosition: 通常スイッチャーの配置位置
    ///   - launcherPosition: 検索ランチャーの配置位置
    /// - Returns: 初期化済みの `SwitcherViewModel`
    @MainActor
    private func makeStageManagerViewModel(
        normalPosition: StageManagerPosition,
        launcherPosition: StageManagerPosition
    ) -> SwitcherViewModel {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeRawCandidate(id: "w1", pid: 100, appName: "Safari", title: "Home"),
            makeRawCandidate(id: "w2", pid: 200, appName: "Xcode", title: "Wintch")
        ]
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            normalStageManagerPosition: normalPosition,
            launcherStageManagerPosition: launcherPosition,
            normalPanelPresentationDelay: .zero
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        return viewModel
    }

    /// テスト用の `WindowEntry` を生成する
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - pid: プロセス ID
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    /// - Returns: 生成された `WindowEntry`
    private func makeWindowEntry(
        id: String,
        pid: Int32,
        appName: String,
        title: String
    ) -> WindowEntry {
        WindowEntry(
            id: id,
            pid: pid,
            bundleIdentifier: "com.example.\(appName.lowercased())",
            applicationName: appName,
            windowTitle: title,
            isMinimized: false,
            lastActivatedAt: Date(),
            zOrderIndex: 0
        )
    }

    /// テスト用の `RawWindowCandidate` を生成する
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - pid: プロセス ID
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    /// - Returns: 生成された `RawWindowCandidate`
    private func makeRawCandidate(
        id: String,
        pid: Int32,
        appName: String,
        title: String
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            pid: pid,
            bundleIdentifier: "com.example.\(appName.lowercased())",
            applicationName: appName,
            title: title,
            bounds: WindowBounds(width: 1000, height: 700),
            isMinimized: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            isOnScreen: true,
            lastActivatedAt: Date(),
            zOrderIndex: 0
        )
    }
}
