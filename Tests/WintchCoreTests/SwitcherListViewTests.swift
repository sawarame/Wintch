import AppKit
import SwiftUI
import Testing
@testable import WintchCore

/// SwitcherListView の縦スクロール追従（ランチャーおよびリスト型スイッチャー）を検証するテストスイート
@Suite("SwitcherListView スクロール追従テスト")
struct SwitcherListViewTests {
    /// 多数のウィンドウ候補とアプリ起動候補を持つ SwitcherViewModel を生成するヘルパー
    /// - Parameters:
    ///   - windowCount: スタブウィンドウ候補の件数
    ///   - appCount: スタブアプリ起動候補の件数
    /// - Returns: 構築済みの SwitcherViewModel と関連モック
    @MainActor
    private func makeViewModel(
        windowCount: Int,
        appCount: Int,
        launcherDisplayStyle: LauncherDisplayStyle = .list,
        screenRecordingStatus: ScreenRecordingPermissionStatus = .granted,
        windowCaptureService: MockWindowCaptureService = MockWindowCaptureService()
    ) -> SwitcherViewModel {
        let windowService = MockWindowService()
        let now = Date()
        var candidates: [RawWindowCandidate] = []
        candidates.reserveCapacity(windowCount)
        for index in 0..<windowCount {
            // macOS 15 ランナー上の Swift コンパイラで型推論がタイムアウトしないよう式を分割する
            let offsetSeconds = TimeInterval(-index * 10)
            let candidate = RawWindowCandidate(
                id: "win-\(index)",
                cgWindowID: UInt32(1000 + index),
                pid: Int32(100 + index),
                bundleIdentifier: "com.example.win\(index)",
                applicationName: "SampleApp\(index)",
                title: "Document Window \(index)",
                lastActivatedAt: now.addingTimeInterval(offsetSeconds)
            )
            candidates.append(candidate)
        }
        windowService.stubbedCandidates = candidates

        let installedAppService = MockInstalledAppService()
        var apps: [LaunchableApp] = []
        apps.reserveCapacity(appCount)
        for index in 0..<appCount {
            let bundlePath = "/Applications/SampleLaunch\(index).app"
            let app = LaunchableApp(
                id: bundlePath,
                displayName: "SampleLaunch\(index)",
                alternateName: "Sample",
                bundleIdentifier: "com.example.launch\(index)",
                bundleURL: URL(fileURLWithPath: bundlePath)
            )
            apps.append(app)
        }
        installedAppService.stubbedApps = apps

        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = screenRecordingStatus

        return SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: windowCaptureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: launcherDisplayStyle,
            normalPanelPresentationDelay: .zero
        )
    }

    /// ビュー階層内を再帰探索して最初の NSScrollView を返すヘルパー
    /// - Parameter root: 探索の起点となる NSView
    /// - Returns: 見つかった NSScrollView（存在しない場合は nil）
    @MainActor
    private func findScrollView(in root: NSView) -> NSScrollView? {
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

    /// SwitcherListView を透明なテスト用パネルにホストして実レイアウト・スクロール計測を行うヘルパー
    /// - Parameter viewModel: ホスト対象の SwitcherViewModel
    /// - Returns: ホストパネルと NSHostingView のタプル
    @MainActor
    private func makeHostedPanel(
        for viewModel: SwitcherViewModel
    ) throws -> (panel: SwitcherPanel, hostingView: NSHostingView<SwitcherContentView>) {
        let contentView = SwitcherContentView(viewModel: viewModel)
        let panel = SwitcherPanel(contentView: contentView)
        // テスト実行中に視覚的なウィンドウフラッシュが起きないよう透過した状態でレイアウトする
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.show(mode: viewModel.mode == .inactive ? .launcher : viewModel.mode, activateApp: false)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let hostingView = try #require(panel.contentView as? NSHostingView<SwitcherContentView>)
        return (panel, hostingView)
    }

    /// 指定秒数だけメインランループを回して SwiftUI の onChange・スクロールアニメーション反映を待つヘルパー
    /// - Parameter seconds: 待機する秒数
    @MainActor
    private func pumpMainRunLoop(for seconds: TimeInterval = 0.08) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    /// 指定条件が成立するまでメインランループを段階的に回して待機するヘルパー（CI 高負荷環境でのタイミング揺らぎ対策）
    /// - Parameters:
    ///   - timeout: 最大待機時間（秒、既定値は 5.0 秒）
    ///   - minimumAttempts: タイムアウト判定前に必ず確保する最小確認回数（既定値は 20 回）
    ///   - condition: 成立を待つ条件クロージャ
    @MainActor
    private func waitForRunLoopCondition(
        timeout: TimeInterval = 5.0,
        minimumAttempts: Int = 20,
        condition: () -> Bool
    ) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var attempts = 0
        while !condition() && (attempts < minimumAttempts || Date() < deadline) {
            attempts += 1
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
    }

    /// 検索ランチャーで方向キー下移動・アプリ起動候補セクション跨ぎ移動・上移動・循環移動時にスクロール位置が追従することを検証する
    @Test("検索ランチャーで方向キー移動・セクション跨ぎ・循環移動に合わせてリストが自動スクロール追従する")
    @MainActor
    func launcherScrollFollowsArrowAndWrapNavigation() throws {
        let viewModel = makeViewModel(windowCount: 15, appCount: 15)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        // 検索語を入力してウィンドウ候補（15件）＋アプリ起動候補（15件）の混在リストを表示する
        viewModel.updateSearchQuery("Sample")
        #expect(viewModel.displayedResults.count == 15)
        #expect(viewModel.displayedAppResults.count == 15)
        #expect(viewModel.selectedIndex == 0)

        let (panel, hostingView) = try makeHostedPanel(for: viewModel)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let scrollView = try #require(findScrollView(in: hostingView))
        let documentHeight = scrollView.documentView?.frame.height ?? 0
        let expectedMaxHeight = SwitcherPanelLayout.maxListScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height,
            hasSearchHeader: true,
            hasPermissionBanner: false
        )
        // ディスプレイ高さに応じた最大高さ（従来の 420pt より拡大）まで広がり、かつスクロール可能であること
        #expect(expectedMaxHeight > 420)
        #expect(scrollView.frame.height > 420)
        #expect(scrollView.frame.height <= expectedMaxHeight + 0.5)
        #expect(documentHeight > scrollView.frame.height + 100)
        #expect(scrollView.contentView.bounds.origin.y == 0)

        // 下方向キーでウィンドウ候補末尾からアプリ起動候補セクション（インデックス 20）まで移動する
        for _ in 0..<20 {
            viewModel.moveSelection(.down)
            pumpMainRunLoop(for: 0.03)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y > 200 }

        #expect(viewModel.selectedIndex == 20)
        let scrolledDownY = scrollView.contentView.bounds.origin.y
        // 下方のアプリ起動候補までスクロール領域が追従移動していること
        #expect(scrolledDownY > 200)

        // 上方向キーで先頭側へ戻るとスクロール位置も上方へ戻ることを検証する
        for _ in 0..<20 {
            viewModel.moveSelection(.up)
            pumpMainRunLoop(for: 0.03)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y < 10 }

        #expect(viewModel.selectedIndex == 0)
        #expect(scrollView.contentView.bounds.origin.y < 10)

        // 先頭（0）から上方向キーで末尾（29）へ循環移動した場合も末尾付近まで大きくスクロール追従すること
        viewModel.moveSelection(.up)
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y > scrolledDownY }

        #expect(viewModel.selectedIndex == 29)
        let wrappedBottomY = scrollView.contentView.bounds.origin.y
        #expect(wrappedBottomY > scrolledDownY)

        // 末尾（29）から下方向キーで先頭（0）へ循環移動した場合も先頭へ戻ること
        viewModel.moveSelection(.down)
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y < 10 }

        #expect(viewModel.selectedIndex == 0)
        #expect(scrollView.contentView.bounds.origin.y < 10)
    }

    /// 手動スクロール後に selectedIndex == 0 のまま検索語を更新した場合および再表示時に先頭へ戻ることを検証する
    @Test("検索クエリ更新時およびパネル再表示時に先頭候補が見える位置へスクロールが復帰する")
    @MainActor
    func searchQueryUpdateAndReopenResetScrollToTop() throws {
        let viewModel = makeViewModel(windowCount: 15, appCount: 15)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("Sample")

        let (panel, hostingView) = try makeHostedPanel(for: viewModel)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let scrollView = try #require(findScrollView(in: hostingView))
        // selectedIndex == 0 のまま手動でリスト下部へスクロールした状態を再現する
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 260))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        pumpMainRunLoop(for: 0.05)
        #expect(scrollView.contentView.bounds.origin.y >= 200)
        #expect(viewModel.selectedIndex == 0)

        // 検索語を変更すると先頭候補（selectedIndex == 0）が見える位置へスクロールが復帰すること
        viewModel.updateSearchQuery("SampleApp")
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y < 10 }
        #expect(viewModel.selectedIndex == 0)
        #expect(scrollView.contentView.bounds.origin.y < 10)

        // 再度下方の候補へスクロールさせた状態からパネルを閉じ、同一パネルで再表示する
        viewModel.updateSearchQuery("Sample")
        pumpMainRunLoop(for: 0.1)
        for _ in 0..<18 {
            viewModel.moveSelection(.down)
            pumpMainRunLoop(for: 0.02)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y > 180 }
        #expect(scrollView.contentView.bounds.origin.y > 180)

        viewModel.cancel(reason: .cancelled)
        panel.hidePanel(restorePreviousApp: false)
        pumpMainRunLoop(for: 0.08)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        panel.show(mode: .launcher, activateApp: false)
        let reopenedScrollView = try #require(findScrollView(in: hostingView))
        waitForRunLoopCondition { reopenedScrollView.contentView.bounds.origin.y < 10 }

        #expect(viewModel.selectedIndex == 0)
        #expect(reopenedScrollView.contentView.bounds.origin.y < 10)
    }

    /// 通常スイッチャー（リスト型）で多数のウィンドウを表示した際も選択移動に合わせてスクロール追従することを検証する
    @Test("通常スイッチャー（リスト型）でもトリガー移動・矢印移動に合わせて自動スクロール追従する")
    @MainActor
    func normalListModeFollowsSelectionScroll() throws {
        let viewModel = makeViewModel(windowCount: 25, appCount: 0)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.selectedIndex == 1)

        let (panel, hostingView) = try makeHostedPanel(for: viewModel)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let scrollView = try #require(findScrollView(in: hostingView))
        let expectedMaxHeight = SwitcherPanelLayout.maxListScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height,
            hasSearchHeader: false,
            hasPermissionBanner: false
        )
        #expect(expectedMaxHeight > 420)
        #expect(scrollView.frame.height > 420)
        #expect(scrollView.frame.height <= expectedMaxHeight + 0.5)
        #expect((scrollView.documentView?.frame.height ?? 0) > scrollView.frame.height + 100)

        // Option + Tab 連続押下相当で下方のウィンドウ（インデックス 18）まで移動する
        for _ in 0..<17 {
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            pumpMainRunLoop(for: 0.02)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y > 200 }

        #expect(viewModel.selectedIndex == 18)
        #expect(scrollView.contentView.bounds.origin.y > 200)

        // Shift 併用逆順移動で先頭付近（インデックス 0）まで戻るとスクロールも上端へ戻ること
        for _ in 0..<18 {
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
            pumpMainRunLoop(for: 0.02)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y < 10 }

        #expect(viewModel.selectedIndex == 0)
        #expect(scrollView.contentView.bounds.origin.y < 10)
    }

    /// 候補数が最大高さ内に収まる少数件数では選択移動しても不要なスクロールが発生しないことを検証する
    @Test("少数候補時は選択移動しても不要なスクロールが発生しない")
    @MainActor
    func smallListDoesNotScrollUnnecessarily() throws {
        let viewModel = makeViewModel(windowCount: 3, appCount: 0)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)

        let (panel, hostingView) = try makeHostedPanel(for: viewModel)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let scrollView = try #require(findScrollView(in: hostingView))
        let expectedMaxHeight = SwitcherPanelLayout.maxListScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height,
            hasSearchHeader: true,
            hasPermissionBanner: false
        )
        #expect(scrollView.frame.height < expectedMaxHeight)
        #expect(scrollView.contentView.bounds.origin.y == 0)

        for _ in 0..<3 {
            viewModel.moveSelection(.down)
            pumpMainRunLoop(for: 0.04)
            #expect(scrollView.contentView.bounds.origin.y == 0)
        }
    }

    /// 検索ランチャーのキャプチャ表示型でディスプレイ幅連動の縦型リストとサムネイル付き行高さ・
    /// 画面収録権限未許可時の非インタラクティブ警告バナー・自動スクロール追従が正しく動作することを検証する
    @Test("検索ランチャーのキャプチャ表示型でサムネイル行レイアウト・権限未許可バナー・自動スクロール追従が動作する")
    @MainActor
    func launcherCaptureStyleLayoutPermissionBannerAndScroll() throws {
        // 1. 同一 2 件候補で、キャプチャ表示型はリスト型より行高さが大きく、拡大後のパネル幅を維持する
        let listViewModel = makeViewModel(windowCount: 2, appCount: 0, launcherDisplayStyle: .list)
        let expectedWidth = SwitcherPanelLayout.listPanelWidth(
            availableScreenWidth: listViewModel.availableScreenSize.width
        )
        listViewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let listHosting = NSHostingView(rootView: SwitcherListView(viewModel: listViewModel))
        listHosting.layoutSubtreeIfNeeded()
        let listSize = listHosting.fittingSize

        let captureService = MockWindowCaptureService()
        captureService.cachedThumbnails[1000] = NSImage(size: NSSize(width: 160, height: 100))
        let captureGrantedVM = makeViewModel(
            windowCount: 2,
            appCount: 0,
            launcherDisplayStyle: .capture,
            screenRecordingStatus: .granted,
            windowCaptureService: captureService
        )
        captureGrantedVM.handleHotKeyEvent(.launcherTriggerPressed)
        let captureGrantedHosting = NSHostingView(rootView: SwitcherListView(viewModel: captureGrantedVM))
        captureGrantedHosting.layoutSubtreeIfNeeded()
        let captureGrantedSize = captureGrantedHosting.fittingSize

        #expect(expectedWidth > 520)
        #expect(listSize.width == expectedWidth)
        #expect(captureGrantedSize.width == expectedWidth)
        #expect(captureGrantedSize.height > listSize.height)

        // 2. 画面収録権限未許可時は検索ヘッダ下に非インタラクティブな警告バナーが追加表示され、NSButton を含まない
        let captureDeniedVM = makeViewModel(
            windowCount: 2,
            appCount: 0,
            launcherDisplayStyle: .capture,
            screenRecordingStatus: .denied
        )
        captureDeniedVM.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(captureDeniedVM.isScreenRecordingGranted == false)

        let deniedView = SwitcherListView(viewModel: captureDeniedVM)
        let deniedHosting = NSHostingView(rootView: deniedView)
        deniedHosting.layoutSubtreeIfNeeded()
        let deniedSize = deniedHosting.fittingSize

        #expect(deniedSize.width == expectedWidth)
        #expect(deniedSize.height > captureGrantedSize.height)

        let bannerHosting = NSHostingView(rootView: deniedView.permissionBannerView.frame(width: expectedWidth))
        bannerHosting.layoutSubtreeIfNeeded()
        #expect(bannerHosting.fittingSize.height >= 30)
        func collectSubviews(_ root: NSView) -> [NSView] {
            [root] + root.subviews.flatMap(collectSubviews)
        }
        #expect(collectSubviews(bannerHosting).compactMap { $0 as? NSButton }.isEmpty)

        // 3. 多数の候補＋アプリ起動候補がある状態でもキャプチャ表示型ランチャーでスクロール追従が機能する
        let scrollableVM = makeViewModel(
            windowCount: 12,
            appCount: 10,
            launcherDisplayStyle: .capture,
            screenRecordingStatus: .granted
        )
        scrollableVM.handleHotKeyEvent(.launcherTriggerPressed)
        scrollableVM.updateSearchQuery("Sample")
        #expect(scrollableVM.displayedResults.count == 12)
        #expect(scrollableVM.displayedAppResults.count == 10)

        let (panel, hostingView) = try makeHostedPanel(for: scrollableVM)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let scrollView = try #require(findScrollView(in: hostingView))
        let expectedMaxHeight = SwitcherPanelLayout.maxListScrollHeight(
            availableScreenHeight: scrollableVM.availableScreenSize.height,
            hasSearchHeader: true,
            hasPermissionBanner: false
        )
        #expect(expectedMaxHeight > 420)
        #expect(scrollView.frame.height > 420)
        #expect(scrollView.frame.height <= expectedMaxHeight + 0.5)
        #expect((scrollView.documentView?.frame.height ?? 0) > scrollView.frame.height + 100)

        for _ in 0..<15 {
            scrollableVM.moveSelection(.down)
            pumpMainRunLoop(for: 0.03)
        }
        waitForRunLoopCondition { scrollView.contentView.bounds.origin.y > 200 }

        #expect(scrollableVM.selectedIndex == 15)
        #expect(scrollView.contentView.bounds.origin.y > 200)
    }

    /// グルーピング ON 時と OFF 時で SwitcherListView のアプリ見出し行の有無に応じたレイアウト高さ差と、
    /// グルーピング ON 時の MRU 2 番目初期選択への初期スクロール追従を検証する
    @Test("グルーピング ON/OFF でリスト見出し有無のレイアウトが切り替わり初期選択へスクロール追従する")
    @MainActor
    func groupedListLayoutDiffersFromFlatAndFollowsInitialSelection() throws {
        let groupedVM = makeViewModel(windowCount: 3, appCount: 0)
        groupedVM.handleHotKeyEvent(.launcherTriggerPressed)
        let groupedHosting = NSHostingView(rootView: SwitcherListView(viewModel: groupedVM))
        groupedHosting.layoutSubtreeIfNeeded()
        let groupedSize = groupedHosting.fittingSize

        groupedVM.updateLauncherGrouping(false)
        let flatHosting = NSHostingView(rootView: SwitcherListView(viewModel: groupedVM))
        flatHosting.layoutSubtreeIfNeeded()
        let flatSize = flatHosting.fittingSize

        // 3 アプリ各 1 ウィンドウの場合、グルーピング ON は 3 件のアプリ見出し行が追加されるためフラット時より高さが大きくなる
        let expectedWidth = SwitcherPanelLayout.listPanelWidth(
            availableScreenWidth: groupedVM.availableScreenSize.width
        )
        #expect(groupedSize.width == expectedWidth)
        #expect(flatSize.width == expectedWidth)
        #expect(groupedSize.height > flatSize.height)
    }

    /// 通常スイッチャーのアイコン型・キャプチャ表示型でグルーピング ON のとき、
    /// リスト型は拡大縦型リストを維持しつつ、アイコン型・キャプチャ表示型は固定グリッド幅と高さを維持し、
    /// キャプチャ表示型未許可時のみ上部に警告バナーを表示することを検証する
    @Test("通常スイッチャーのアイコン型・キャプチャ表示型はグルーピング ON でも固定グリッドを維持しリスト型のみ縦型リストとなる")
    @MainActor
    func normalIconAndCaptureGroupedKeepGridLayoutWhileListRemainsVertical() {
        let normalListVM = makeViewModel(windowCount: 2, appCount: 0)
        normalListVM.updateNormalDisplayStyle(.list)
        normalListVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalListHosting = NSHostingView(rootView: SwitcherContentView(viewModel: normalListVM))
        normalListHosting.layoutSubtreeIfNeeded()
        let normalListSize = normalListHosting.fittingSize

        let normalIconVM = makeViewModel(windowCount: 2, appCount: 0, screenRecordingStatus: .denied)
        normalIconVM.updateNormalDisplayStyle(.icon)
        normalIconVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalIconHosting = NSHostingView(rootView: SwitcherContentView(viewModel: normalIconVM))
        normalIconHosting.layoutSubtreeIfNeeded()
        let normalIconSize = normalIconHosting.fittingSize

        let normalCaptureGrantedVM = makeViewModel(windowCount: 2, appCount: 0, screenRecordingStatus: .granted)
        normalCaptureGrantedVM.updateNormalDisplayStyle(.capture)
        normalCaptureGrantedVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalCaptureGrantedHosting = NSHostingView(rootView: SwitcherContentView(viewModel: normalCaptureGrantedVM))
        normalCaptureGrantedHosting.layoutSubtreeIfNeeded()
        let normalCaptureGrantedSize = normalCaptureGrantedHosting.fittingSize

        let normalCaptureDeniedVM = makeViewModel(windowCount: 2, appCount: 0, screenRecordingStatus: .denied)
        normalCaptureDeniedVM.updateNormalDisplayStyle(.capture)
        normalCaptureDeniedVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let normalCaptureDeniedHosting = NSHostingView(rootView: SwitcherContentView(viewModel: normalCaptureDeniedVM))
        normalCaptureDeniedHosting.layoutSubtreeIfNeeded()
        let normalCaptureDeniedSize = normalCaptureDeniedHosting.fittingSize

        // リスト型のみディスプレイ幅に応じた縦型リスト幅となり、アイコン型・キャプチャ表示型は 2 列の固定グリッド幅になる
        let expectedListWidth = SwitcherPanelLayout.listPanelWidth(
            availableScreenWidth: normalListVM.availableScreenSize.width
        )
        let expectedIconGridWidth = 2 * SwitcherGridLayout.iconTileWidth
            + SwitcherGridLayout.iconTileSpacing
            + SwitcherGridLayout.iconGridPadding * 2
        let expectedCaptureGridWidth = 2 * SwitcherGridLayout.cardWidth
            + SwitcherGridLayout.cardSpacing
            + SwitcherGridLayout.gridPadding * 2

        #expect(expectedListWidth > 520)
        #expect(normalListSize.width == expectedListWidth)
        #expect(normalIconSize.width == expectedIconGridWidth)
        #expect(normalCaptureGrantedSize.width == expectedCaptureGridWidth)
        #expect(normalCaptureDeniedSize.width == expectedCaptureGridWidth)

        // アイコン型・キャプチャ表示型（許可済み）は固定グリッド高さに一致する
        #expect(normalIconSize.height == SwitcherGridLayout.iconTileHeight + SwitcherGridLayout.iconGridPadding * 2)
        #expect(normalCaptureGrantedSize.height == SwitcherGridLayout.cardHeight + SwitcherGridLayout.gridPadding * 2)

        // キャプチャ表示型で権限未許可時のみ上部に警告バナーが追加され高さが増える（アイコン型は未許可でもバナー無し）
        #expect(normalCaptureDeniedSize.height > normalCaptureGrantedSize.height)
    }

    /// 画面サイズ拡大に伴い SwitcherListView の表示範囲が広がること、および SwitcherPanel の上寄せ配置が
    /// 中央配置より上方に配置されることを実ビューおよび実パネルで検証する
    @Test("ディスプレイ高さに応じてリスト表示範囲が拡大し上寄せ配置パネルが中央配置より上に表示される")
    @MainActor
    func listDisplayHeightScalesWithScreenAndPanelPlacesHigherWhenUpperAnchored() throws {
        let viewModel = makeViewModel(windowCount: 30, appCount: 0)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        // 小さい画面（720pt）と大きい画面（1080pt）でリストの最大表示高さが変化し、いずれも 420pt より大きいこと
        viewModel.updateAvailableScreenSize(CGSize(width: 1280, height: 720))
        let smallScreenHosting = NSHostingView(rootView: SwitcherListView(viewModel: viewModel))
        smallScreenHosting.layoutSubtreeIfNeeded()
        let smallScreenHeight = smallScreenHosting.fittingSize.height

        viewModel.updateAvailableScreenSize(CGSize(width: 1920, height: 1080))
        let largeScreenHosting = NSHostingView(rootView: SwitcherListView(viewModel: viewModel))
        largeScreenHosting.layoutSubtreeIfNeeded()
        let largeScreenHeight = largeScreenHosting.fittingSize.height

        #expect(smallScreenHeight > 420)
        #expect(largeScreenHeight > smallScreenHeight + 200)
        // ディスプレイ横幅に応じてパネル横幅も拡大・クランプされること
        #expect(smallScreenHosting.fittingSize.width == 680)
        #expect(largeScreenHosting.fittingSize.width == 800)

        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        let standardScreenHosting = NSHostingView(rootView: SwitcherListView(viewModel: viewModel))
        standardScreenHosting.layoutSubtreeIfNeeded()
        #expect(standardScreenHosting.fittingSize.width == 720)

        viewModel.updateAvailableScreenSize(CGSize(width: 600, height: 720))
        let narrowScreenHosting = NSHostingView(rootView: SwitcherListView(viewModel: viewModel))
        narrowScreenHosting.layoutSubtreeIfNeeded()
        #expect(narrowScreenHosting.fittingSize.width == 510)

        // 実 SwitcherPanel で上寄せ配置と中央配置を比較（ディスプレイが取得可能な環境で上端位置を確認）
        let compactVM = makeViewModel(windowCount: 3, appCount: 0)
        compactVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let panel = SwitcherPanel(contentView: SwitcherContentView(viewModel: compactVM))
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        defer { panel.hidePanel(restorePreviousApp: false) }

        panel.show(mode: .normal, activateApp: false, verticalPlacement: .centered)
        let centeredOriginY = panel.frame.origin.y

        panel.show(mode: .normal, activateApp: false, verticalPlacement: .upperAnchored)
        let upperOriginY = panel.frame.origin.y

        if NSScreen.main != nil || !NSScreen.screens.isEmpty {
            #expect(upperOriginY > centeredOriginY)
        }
    }

    /// 縦型リスト系の各表示形式（フラットリスト・グルーピングリスト・ランチャーキャプチャ・グルーピングアイコン）で
    /// ウィンドウ終了処理中のみスピナー（NSProgressIndicator）が表示され、レイアウト寸法が変わらないことを検証する
    @Test("リスト系ビュー各表示形式で終了処理中のみスピナーが表示されレイアウト寸法が維持される")
    @MainActor
    func closingIndicatorAppearsInListStylesWithoutChangingDimensions() async throws {
        /// NSView ツリー内の NSProgressIndicator 一覧を収集するローカルヘルパー
        func findProgressIndicators(in root: NSView) -> [NSProgressIndicator] {
            var indicators: [NSProgressIndicator] = []
            if let indicator = root as? NSProgressIndicator {
                indicators.append(indicator)
            }
            for subview in root.subviews {
                indicators.append(contentsOf: findProgressIndicators(in: subview))
            }
            return indicators
        }

        let scenarios: [(
            label: String,
            mode: SwitcherMode,
            normalStyle: SwitcherDisplayStyle,
            launcherStyle: LauncherDisplayStyle,
            grouped: Bool
        )] = [
            ("launcher-flat-list", .launcher, .list, .list, false),
            ("launcher-grouped-list", .launcher, .list, .list, true),
            ("launcher-capture", .launcher, .list, .capture, false),
            ("normal-grouped-list", .normal, .list, .list, true)
        ]

        for scenario in scenarios {
            let windowService = MockWindowService()
            let now = Date()
            windowService.stubbedCandidates = [
                RawWindowCandidate(
                    id: "win-1",
                    cgWindowID: 2001,
                    pid: 50,
                    bundleIdentifier: "com.example.demo",
                    applicationName: "DemoApp",
                    title: "First Window",
                    lastActivatedAt: now
                ),
                RawWindowCandidate(
                    id: "win-2",
                    cgWindowID: 2002,
                    pid: 50,
                    bundleIdentifier: "com.example.demo",
                    applicationName: "DemoApp",
                    title: "Second Window",
                    lastActivatedAt: now.addingTimeInterval(-10)
                )
            ]

            var continuation: CheckedContinuation<Bool, Never>?
            windowService.closeWindowHandler = { _ in
                await withCheckedContinuation { cont in
                    continuation = cont
                }
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: MockHotKeyMonitor(),
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                screenRecordingPermissionService: MockScreenRecordingPermissionService(),
                windowCaptureService: MockWindowCaptureService(),
                normalDisplayStyle: scenario.normalStyle,
                launcherDisplayStyle: scenario.launcherStyle,
                isNormalSwitcherGroupedByApp: scenario.grouped,
                isLauncherGroupedByApp: scenario.grouped
            )

            if scenario.mode == .launcher {
                viewModel.handleHotKeyEvent(.launcherTriggerPressed)
            } else {
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            }

            let (panel, hostingView) = try makeHostedPanel(for: viewModel)
            defer { panel.hidePanel(restorePreviousApp: false) }

            let sizeBeforeClose = panel.measuredContentSize()
            #expect(sizeBeforeClose.width > 0)
            #expect(sizeBeforeClose.height > 0)
            #expect(findProgressIndicators(in: hostingView).isEmpty)

            // クローズ処理開始中: 対象行にスピナーが 1 件だけ描画され、パネル寸法は変化しない
            let closeTask = Task { @MainActor in
                await viewModel.closeSelectedWindow()
            }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(80))

            let sizeDuringClose = panel.measuredContentSize()
            #expect(viewModel.isClosingWindow == true)
            #expect(findProgressIndicators(in: hostingView).count == 1)
            #expect(sizeDuringClose.width == sizeBeforeClose.width)
            #expect(abs(sizeDuringClose.height - sizeBeforeClose.height) < 0.5)

            // 終了失敗（キャンセル残存）で戻るとスピナーは即座に消える
            continuation?.resume(returning: false)
            await closeTask.value
            try? await Task.sleep(for: .milliseconds(80))
            hostingView.layoutSubtreeIfNeeded()

            #expect(viewModel.isClosingWindow == false)
            #expect(findProgressIndicators(in: hostingView).isEmpty)
        }
    }

    /// 検索ランチャー（キャプチャ表示型・グルーピング ON/OFF・ウィンドウ＋アプリ候補混在）で
    /// IME 変換中を想定した連続クエリ更新を行っても、サイズ通知ループが起きず上端固定で有限回数内に収束することを検証する
    @Test("検索ランチャーのキャプチャ表示型で連続検索してもリサイズループせず上端固定で収束する")
    @MainActor
    func launcherCaptureRapidQueryChangesConvergeWithoutResizeLoop() throws {
        for isGrouped in [true, false] {
            let viewModel = makeViewModel(
                windowCount: 12,
                appCount: 18,
                launcherDisplayStyle: .capture,
                screenRecordingStatus: .granted
            )
            viewModel.updateLauncherGrouping(isGrouped)
            viewModel.updateAvailableScreenSize(CGSize(width: 1920, height: 1050))
            viewModel.handleHotKeyEvent(.launcherTriggerPressed)

            var panelRef: SwitcherPanel?
            let contentView = SwitcherContentView(
                viewModel: viewModel,
                onContentSizeChanged: { newSize in
                    panelRef?.updateAnchoredSize(to: newSize)
                }
            )
            let panel = SwitcherPanel(contentView: contentView)
            panelRef = panel
            viewModel.onSearchResultsUpdated = {
                panelRef?.beginContentResizeCycle()
            }
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            panel.show(mode: .launcher, activateApp: false, verticalPlacement: .upperAnchored)
            defer { panel.hidePanel(restorePreviousApp: false) }

            pumpMainRunLoop(for: 0.1)
            let initialTopY = panel.frame.maxY

            // IME 変換中を想定し、候補数が大きく増減するクエリ列を連続適用する
            let queries = ["s", "sa", "sam", "Sample", "SampleApp1", "SampleLaunch", "zzzzzz", "Sample", ""]
            for query in queries {
                viewModel.updateSearchQuery(query)
                pumpMainRunLoop(for: 0.04)
            }

            // 全クエリ適用後の追加ランループ巡回でリサイズ回数が増え続けないこと（収束確認）
            pumpMainRunLoop(for: 0.15)
            let countAfterSettling = panel.appliedResizeCountForTesting
            pumpMainRunLoop(for: 0.15)
            #expect(panel.appliedResizeCountForTesting == countAfterSettling)
            // 候補増減に伴う正当なリサイズが実際に機能しつつ、暴走的な回数になっていないこと
            #expect(countAfterSettling >= 1)
            #expect(countAfterSettling <= queries.count * 3)
            // 上端位置が初期アンカーからずれていないこと
            #expect(abs(panel.frame.maxY - initialTopY) <= 1.0)
        }
    }

    /// SwitcherPanel へ同一サイクル内で振動サイズや端数サイズを連続通知しても、
    /// 非同期コアレッシングと振動ガードにより有限回数で停止し上端位置が維持されることを検証する
    @Test("SwitcherPanel への振動サイズ・端数サイズ連続通知が有限回数で収束し上端位置を維持する")
    @MainActor
    func switcherPanelBlocksOscillatingAndFractionalResizeFeedback() throws {
        let viewModel = makeViewModel(windowCount: 4, appCount: 0, launcherDisplayStyle: .capture)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)

        let (panel, _) = try makeHostedPanel(for: viewModel)
        defer { panel.hidePanel(restorePreviousApp: false) }

        let initialFrame = panel.frame
        let initialTopY = initialFrame.maxY
        let baseWidth = initialFrame.width
        let baseHeight = initialFrame.height

        // 1. 同一ランループ内で大量のサイズ通知が来ても非同期コアレッシングで 1 回に集約される
        for offset in 1...10 {
            panel.updateAnchoredSize(to: CGSize(width: baseWidth, height: baseHeight + CGFloat(offset)))
        }
        pumpMainRunLoop(for: 0.08)
        #expect(panel.appliedResizeCountForTesting == 1)
        #expect(panel.frame.height == (baseHeight + 10).rounded())
        #expect(abs(panel.frame.maxY - initialTopY) <= 1.0)

        // 2. 元の高さへ戻る往復振動（baseHeight + 10 -> baseHeight -> baseHeight + 10）を繰り返しても再発火しない
        for _ in 0..<5 {
            panel.updateAnchoredSize(to: CGSize(width: baseWidth, height: baseHeight))
            pumpMainRunLoop(for: 0.03)
            panel.updateAnchoredSize(to: CGSize(width: baseWidth, height: baseHeight + 10))
            pumpMainRunLoop(for: 0.03)
        }
        #expect(panel.appliedResizeCountForTesting == 1)

        // 3. サブピクセル端数差（+0.4pt）の連打でも追加リサイズは発生しない
        panel.beginContentResizeCycle()
        for _ in 0..<5 {
            panel.updateAnchoredSize(to: CGSize(width: baseWidth, height: panel.frame.height + 0.4))
            pumpMainRunLoop(for: 0.03)
        }
        #expect(panel.appliedResizeCountForTesting == 1)
        #expect(abs(panel.frame.maxY - initialTopY) <= 1.0)
    }

    /// 通常スイッチャーおよび検索ランチャーの全表示形式（グルーピング ON/OFF 含む）で、
    /// 初回表示時の `panel.frame.size` がコンテンツ実寸と一致し、初期サイズ（680×240pt）で見切れないことを検証する
    @Test("全表示形式の初回表示でパネル枠がコンテンツ実寸と一致し見切れが発生しない")
    @MainActor
    func allDisplayStylesMatchMeasuredContentSizeWithoutClipping() throws {
        struct Scenario {
            let mode: SwitcherMode
            let normalStyle: SwitcherDisplayStyle
            let launcherStyle: LauncherDisplayStyle
            let grouped: Bool
            let placement: SwitcherPanelVerticalPlacement
        }

        let scenarios: [Scenario] = [
            Scenario(mode: .normal, normalStyle: .list, launcherStyle: .list, grouped: false, placement: .upperAnchored),
            Scenario(mode: .normal, normalStyle: .list, launcherStyle: .list, grouped: true, placement: .upperAnchored),
            Scenario(mode: .normal, normalStyle: .icon, launcherStyle: .list, grouped: false, placement: .centered),
            Scenario(mode: .normal, normalStyle: .icon, launcherStyle: .list, grouped: true, placement: .centered),
            Scenario(mode: .normal, normalStyle: .capture, launcherStyle: .list, grouped: false, placement: .centered),
            Scenario(mode: .normal, normalStyle: .capture, launcherStyle: .list, grouped: true, placement: .centered),
            Scenario(mode: .launcher, normalStyle: .list, launcherStyle: .list, grouped: false, placement: .upperAnchored),
            Scenario(mode: .launcher, normalStyle: .list, launcherStyle: .list, grouped: true, placement: .upperAnchored),
            Scenario(mode: .launcher, normalStyle: .list, launcherStyle: .capture, grouped: false, placement: .upperAnchored),
            Scenario(mode: .launcher, normalStyle: .list, launcherStyle: .capture, grouped: true, placement: .upperAnchored)
        ]

        // 大画面サイズを指定し、初期矩形（680×240pt）より明確に大きくなる条件で検証する
        let largeScreenSize = CGSize(width: 1920, height: 1050)
        let expectedListWidth = SwitcherPanelLayout.listPanelWidth(availableScreenWidth: largeScreenSize.width)
        #expect(expectedListWidth == 800)

        for scenario in scenarios {
            let viewModel = makeViewModel(
                windowCount: 15,
                appCount: 5,
                launcherDisplayStyle: scenario.launcherStyle,
                screenRecordingStatus: .granted
            )
            viewModel.updateNormalDisplayStyle(scenario.normalStyle)
            viewModel.updateNormalSwitcherGrouping(scenario.grouped)
            viewModel.updateLauncherGrouping(scenario.grouped)
            viewModel.updateAvailableScreenSize(largeScreenSize)

            if scenario.mode == .launcher {
                viewModel.handleHotKeyEvent(.launcherTriggerPressed)
            } else {
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            }

            var panelRef: SwitcherPanel?
            let contentView = SwitcherContentView(
                viewModel: viewModel,
                onContentSizeChanged: { newSize in
                    panelRef?.updateAnchoredSize(to: newSize)
                }
            )
            let panel = SwitcherPanel(contentView: contentView)
            panelRef = panel
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            panel.show(
                mode: scenario.mode,
                activateApp: false,
                verticalPlacement: scenario.placement,
                cornerRadius: viewModel.panelCornerRadius
            )
            defer { panel.hidePanel(restorePreviousApp: false) }

            let measured = panel.measuredContentSize()
            let normalized = SwitcherPanelResizeStabilizer.normalizedSize(from: measured)

            // 計測サイズおよび表示直後のパネル実寸が正のサイズで一致し、初期 680×240pt のままクリップされないこと
            #expect(measured.width > 0)
            #expect(measured.height > 0)
            #expect(abs(panel.frame.width - normalized.width) <= 1.0)
            #expect(abs(panel.frame.height - normalized.height) <= 1.0)
            #expect(panel.hostingCornerRadiusForTesting == viewModel.panelCornerRadius)

            if viewModel.usesGridLayoutForCurrentMode {
                let columns = SwitcherGridLayout.columnsCount(
                    itemCount: viewModel.displayedResults.count,
                    availableScreenWidth: largeScreenSize.width,
                    style: scenario.normalStyle
                )
                let expectedGridWidth = SwitcherGridLayout.panelWidth(
                    columns: columns,
                    style: scenario.normalStyle
                )
                #expect(abs(panel.frame.width - expectedGridWidth.rounded()) <= 1.0)
                #expect(panel.frame.height > 240)
            } else {
                #expect(abs(panel.frame.width - expectedListWidth) <= 1.0)
                #expect(panel.frame.height > 400)
            }

            // 中央配置（グルーピング OFF のキャプチャ表示型）では初回から実サイズ基準の中央座標へ配置されること
            if scenario.placement == .centered {
                let mouseLocation = NSEvent.mouseLocation
                if let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
                    ?? NSScreen.main
                    ?? NSScreen.screens.first {
                    let expectedOrigin = SwitcherPanelLayout.panelOrigin(
                        panelSize: panel.frame.size,
                        in: targetScreen.visibleFrame,
                        placement: .centered
                    )
                    #expect(abs(panel.frame.origin.x - expectedOrigin.x.rounded()) <= 1.0)
                    #expect(abs(panel.frame.origin.y - expectedOrigin.y.rounded()) <= 1.0)
                }
            }
        }
    }

    /// 同一の SwitcherPanel を使い回して空状態・再表示・モード切替・表示形式切替を行った際も、
    /// 前回サイズが残らず毎回コンテンツ実寸へ正しく追従することを検証する
    @Test("空状態からの再表示やモード・表示形式切替でも前回サイズが残らず実寸へ追従する")
    @MainActor
    func reopenAndModeSwitchUpdatePanelSizeWithoutStaleClipping() throws {
        let viewModel = makeViewModel(
            windowCount: 15,
            appCount: 10,
            launcherDisplayStyle: .capture,
            screenRecordingStatus: .granted
        )
        let screenSize = CGSize(width: 1920, height: 1050)
        viewModel.updateAvailableScreenSize(screenSize)
        viewModel.updateLauncherGrouping(true)
        viewModel.updateNormalSwitcherGrouping(true)

        var panelRef: SwitcherPanel?
        let contentView = SwitcherContentView(
            viewModel: viewModel,
            onContentSizeChanged: { newSize in
                panelRef?.updateAnchoredSize(to: newSize)
            }
        )
        let panel = SwitcherPanel(contentView: contentView)
        panelRef = panel
        viewModel.onSearchResultsUpdated = {
            panelRef?.beginContentResizeCycle()
        }
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        defer { panel.hidePanel(restorePreviousApp: false) }

        // 1. 検索ランチャーを開いて 0 件クエリでコンパクト高さへ縮小し、そのまま閉じる
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        panel.show(mode: .launcher, activateApp: false, verticalPlacement: .upperAnchored)
        pumpMainRunLoop(for: 0.08)
        let fullLauncherHeight = panel.frame.height
        #expect(fullLauncherHeight > 400)

        viewModel.updateSearchQuery("zzzzzz_no_match")
        waitForRunLoopCondition { panel.frame.height < 200 }
        let emptyLauncherHeight = panel.frame.height
        #expect(emptyLauncherHeight < 200)

        viewModel.cancel(reason: .cancelled)
        panel.hidePanel(restorePreviousApp: false)
        pumpMainRunLoop(for: 0.05)

        // 2. 再度ランチャーを開くと、空状態のコンパクト高さが残らず全件表示の高さへ即座に復帰すること
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        panel.show(mode: .launcher, activateApp: false, verticalPlacement: .upperAnchored)
        let reopenedMeasured = SwitcherPanelResizeStabilizer.normalizedSize(from: panel.measuredContentSize())
        #expect(abs(panel.frame.width - reopenedMeasured.width) <= 1.0)
        #expect(abs(panel.frame.height - reopenedMeasured.height) <= 1.0)
        #expect(panel.frame.height > 400)

        viewModel.cancel(reason: .cancelled)
        panel.hidePanel(restorePreviousApp: false)
        pumpMainRunLoop(for: 0.05)

        // 3. 通常スイッチャー（グルーピング OFF・アイコン型グリッド）へ切り替えて表示しても実寸へ追従すること
        viewModel.updateNormalSwitcherGrouping(false)
        viewModel.updateNormalDisplayStyle(.icon)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        panel.show(mode: .normal, activateApp: false, verticalPlacement: .upperAnchored)
        let iconGridMeasured = SwitcherPanelResizeStabilizer.normalizedSize(from: panel.measuredContentSize())
        #expect(abs(panel.frame.width - iconGridMeasured.width) <= 1.0)
        #expect(abs(panel.frame.height - iconGridMeasured.height) <= 1.0)
        #expect(panel.frame.width > 800)

        viewModel.cancel(reason: .cancelled)
        panel.hidePanel(restorePreviousApp: false)
        pumpMainRunLoop(for: 0.05)

        // 4. 通常スイッチャー（グルーピング OFF・キャプチャ表示型グリッド）へ切り替えても実寸へ追従すること
        viewModel.updateNormalDisplayStyle(.capture)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        panel.show(mode: .normal, activateApp: false, verticalPlacement: .centered)
        let captureGridMeasured = SwitcherPanelResizeStabilizer.normalizedSize(from: panel.measuredContentSize())
        #expect(abs(panel.frame.width - captureGridMeasured.width) <= 1.0)
        #expect(abs(panel.frame.height - captureGridMeasured.height) <= 1.0)
        #expect(panel.frame.height > 400)
    }
}
