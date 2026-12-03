import AppKit
import SwiftUI
import Testing
@testable import WintchCore

/// SwitcherCaptureGridView の画面収録権限未許可バナーおよびレイアウト契約を検証するテストスイート
@Suite("SwitcherCaptureGridView テスト")
struct SwitcherCaptureGridViewTests {
    /// テスト用の SwitcherViewModel を生成するヘルパー
    /// - Parameter status: 画面収録権限のスタブ状態
    /// - Returns: キャプチャ表示型に設定された SwitcherViewModel
    @MainActor
    private func makeCaptureViewModel(status: ScreenRecordingPermissionStatus) -> SwitcherViewModel {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 101,
                pid: 10,
                applicationName: "TestApp",
                title: "Window 1",
                lastActivatedAt: Date()
            )
        ]

        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = status

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .capture
        )
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        return viewModel
    }

    /// NSView ツリーを再帰走査してすべてのサブビューを収集するヘルパー
    /// - Parameter root: 走査の起点となるビュー
    /// - Returns: 起点ビュー自身および全子孫ビューの配列
    @MainActor
    private func collectAllSubviews(in root: NSView) -> [NSView] {
        [root] + root.subviews.flatMap { collectAllSubviews(in: $0) }
    }

    /// SwiftUI のビュー値グラフを Mirror で再帰走査し、文字列値と型名を収集するヘルパー
    /// - Parameters:
    ///   - value: 走査対象の SwiftUI ビューまたは値
    ///   - depth: 無限再帰を防ぐための探索深度上限
    ///   - visitedTypeNames: 収集された型名一覧
    ///   - strings: 収集された文字列リテラル一覧
    private func inspectSwiftUIValue(
        _ value: Any,
        depth: Int = 0,
        visitedTypeNames: inout [String],
        strings: inout [String]
    ) {
        guard depth < 20 else { return }
        let typeName = String(describing: type(of: value))
        visitedTypeNames.append(typeName)

        if let str = value as? String {
            strings.append(str)
            return
        }
        if value is Text {
            strings.append(String(describing: value))
        }

        let mirror = Mirror(reflecting: value)
        for child in mirror.children {
            // SwitcherViewModel 等の参照オブジェクト内部までは辿らず SwiftUI 値グラフのみを検査する
            if child.value is SwitcherViewModel { continue }
            inspectSwiftUIValue(
                child.value,
                depth: depth + 1,
                visitedTypeNames: &visitedTypeNames,
                strings: &strings
            )
        }
    }

    /// 画面収録権限が未許可のとき、案内バナーにクリック可能な設定ボタン／リンクが存在せず案内文のみ表示されることを検証する
    @Test("権限未許可時のキャプチャグリッドにクリック可能な設定リンクが存在せずバナー案内のみ表示される")
    @MainActor
    func deniedBannerContainsNoSettingsLinkButton() {
        let deniedViewModel = makeCaptureViewModel(status: .denied)
        #expect(deniedViewModel.isScreenRecordingGranted == false)

        let deniedView = SwitcherCaptureGridView(viewModel: deniedViewModel)
        var typeNames: [String] = []
        var strings: [String] = []
        inspectSwiftUIValue(deniedView.permissionBannerView, visitedTypeNames: &typeNames, strings: &strings)

        // バナーの SwiftUI ビュー階層に Button 型および「設定を開く」文言が存在せず、案内メッセージが含まれること
        #expect(!typeNames.contains { $0.contains("Button<") || $0 == "Button" })
        #expect(!strings.contains { $0.contains("設定を開く") })
        #expect(strings.contains { $0.contains(SwitcherCaptureGridView.permissionBannerMessage) })

        // バナー単体を最小パネル幅 360pt でホストしても NSButton が生成されず正の高さでレイアウトされること
        let bannerHostingView = NSHostingView(
            rootView: deniedView.permissionBannerView
                .frame(width: SwitcherCaptureGridView.minWidthWithBanner)
        )
        bannerHostingView.layoutSubtreeIfNeeded()
        let bannerSize = bannerHostingView.fittingSize
        #expect(bannerSize.width == SwitcherCaptureGridView.minWidthWithBanner)
        #expect(bannerSize.height >= 30)
        #expect(collectAllSubviews(in: bannerHostingView).compactMap { $0 as? NSButton }.isEmpty)

        let deniedHostingView = NSHostingView(rootView: deniedView)
        deniedHostingView.layoutSubtreeIfNeeded()
        let deniedSize = deniedHostingView.fittingSize

        // 最小バナー幅 360pt が維持されていること
        #expect(deniedSize.width == SwitcherCaptureGridView.minWidthWithBanner)

        // NSButton を含むクリック可能なボタンコントロールが生成されていないこと
        let subviews = collectAllSubviews(in: deniedHostingView)
        let buttons = subviews.compactMap { $0 as? NSButton }
        #expect(buttons.isEmpty)

        // 許可済み時はバナーがないため、幅・高さともに未許可時よりコンパクトになること
        let grantedViewModel = makeCaptureViewModel(status: .granted)
        #expect(grantedViewModel.isScreenRecordingGranted == true)

        let grantedHostingView = NSHostingView(
            rootView: SwitcherCaptureGridView(viewModel: grantedViewModel)
        )
        grantedHostingView.layoutSubtreeIfNeeded()
        let grantedSize = grantedHostingView.fittingSize

        #expect(grantedSize.width == SwitcherGridLayout.cardWidth + SwitcherGridLayout.gridPadding * 2)
        #expect(deniedSize.height > grantedSize.height)
    }

    /// アイコン型グリッドビューが「1 ウィンドウ = 1 アイコン」でアプリ名・ウィンドウタイトルを表示し、
    /// 画面収録権限未許可バナーを含まず列数に応じた幅でレイアウトされること、および SwitcherContentView がモード・表示形式に応じて正しく分岐することを検証する
    @Test("SwitcherIconGridView のタイル表示・複数列レイアウトと SwitcherContentView の分岐を検証する")
    @MainActor
    func iconGridViewRendersTilesWithoutPermissionBannerAndContentViewBranches() {
        let windowService = MockWindowService()
        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 101,
                pid: 10,
                applicationName: "Safari",
                title: "Apple Documentation",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 102,
                pid: 10,
                applicationName: "Safari",
                title: "GitHub Repository",
                lastActivatedAt: now.addingTimeInterval(-10)
            ),
            RawWindowCandidate(
                id: "w3",
                cgWindowID: 103,
                pid: 20,
                applicationName: "Visual Studio Code",
                title: "Wintch",
                lastActivatedAt: now.addingTimeInterval(-20)
            )
        ]

        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .icon,
            isNormalSwitcherGroupedByApp: false
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        // アイコン型起動時に画面収録権限チェックやキャプチャ処理が一切呼ばれていないこと
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(viewModel.gridColumnCount == 3)

        let iconGridView = SwitcherIconGridView(viewModel: viewModel)
        let hostingView = NSHostingView(rootView: iconGridView)
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize

        let expectedWidth = 3 * SwitcherGridLayout.iconTileWidth
            + 2 * SwitcherGridLayout.cardSpacing
            + SwitcherGridLayout.gridPadding * 2
        #expect(fittingSize.width == expectedWidth)
        #expect(fittingSize.height >= SwitcherGridLayout.iconTileHeight + SwitcherGridLayout.gridPadding * 2)

        // グルーピング OFF の通常モード・アイコン型はアイコングリッド幅でレイアウトされること
        let flatContentHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        flatContentHosting.layoutSubtreeIfNeeded()
        #expect(flatContentHosting.fittingSize.width == expectedWidth)

        // グルーピング ON に切り替えても、アイコン型は固定グリッド（3 列・同一幅）を維持し画面収録権限を参照しないこと
        let expectedGroupedListWidth = SwitcherPanelLayout.listPanelWidth(
            availableScreenWidth: viewModel.availableScreenSize.width
        )
        #expect(expectedGroupedListWidth == 720)
        viewModel.updateNormalSwitcherGrouping(true)
        #expect(viewModel.usesGridLayoutForCurrentMode == true)
        #expect(viewModel.gridColumnCount == 3)
        #expect(screenRecordingService.currentStatusCallCount == 0)

        let normalContentHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        normalContentHosting.layoutSubtreeIfNeeded()
        #expect(normalContentHosting.fittingSize.width == expectedWidth)

        // キャプチャ表示型・グルーピング ON も固定カードグリッド（3 列）で描画され、権限未許可時はバナー付き・ボタン無しであること
        let expectedCaptureGridWidth = 3 * SwitcherGridLayout.cardWidth
            + 2 * SwitcherGridLayout.cardSpacing
            + SwitcherGridLayout.gridPadding * 2
        viewModel.cancel()
        viewModel.updateNormalDisplayStyle(.capture)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.usesGridLayoutForCurrentMode == true)
        #expect(viewModel.gridColumnCount == 3)
        #expect(viewModel.panelVerticalPlacement == .centered)
        #expect(viewModel.isScreenRecordingGranted == false)
        let groupedCaptureHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        groupedCaptureHosting.layoutSubtreeIfNeeded()
        #expect(groupedCaptureHosting.fittingSize.width == expectedCaptureGridWidth)
        #expect(collectAllSubviews(in: groupedCaptureHosting).compactMap { $0 as? NSButton }.isEmpty)

        // 検索ランチャーは引き続きディスプレイ幅連動の縦型リストで描画されること
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        let launcherContentHosting = NSHostingView(rootView: SwitcherContentView(viewModel: viewModel))
        launcherContentHosting.layoutSubtreeIfNeeded()
        #expect(launcherContentHosting.fittingSize.width == expectedGroupedListWidth)
    }

    /// アイコングリッドおよびキャプチャグリッド（グルーピング ON/OFF 双方）において、
    /// ウィンドウ終了処理中のみスピナー（NSProgressIndicator）がオーバーレイ描画され、サイズが変わらないことを検証する
    @Test("アイコングリッド・キャプチャグリッドでグルーピング有無にかかわらず終了処理中のみスピナーが表示され寸法が維持される")
    @MainActor
    func closingIndicatorAppearsInIconAndCaptureGridsWithoutChangingDimensions() async {
        let styles: [SwitcherDisplayStyle] = [.icon, .capture]

        for style in styles {
            for isGrouped in [false, true] {
                let windowService = MockWindowService()
                let now = Date()
                windowService.stubbedCandidates = [
                    RawWindowCandidate(
                        id: "g1",
                        cgWindowID: 301,
                        pid: 30,
                        bundleIdentifier: "com.example.gridapp",
                        applicationName: "GridApp",
                        title: "Tile 1",
                        lastActivatedAt: now
                    ),
                    RawWindowCandidate(
                        id: "g2",
                        cgWindowID: 302,
                        pid: 30,
                        bundleIdentifier: "com.example.gridapp",
                        applicationName: "GridApp",
                        title: "Tile 2",
                        lastActivatedAt: now.addingTimeInterval(-10)
                    )
                ]

                var continuation: CheckedContinuation<Bool, Never>?
                windowService.closeWindowHandler = { _ in
                    await withCheckedContinuation { cont in
                        continuation = cont
                    }
                }

                let screenRecordingService = MockScreenRecordingPermissionService()
                screenRecordingService.stubbedStatus = .granted

                let viewModel = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    screenRecordingPermissionService: screenRecordingService,
                    windowCaptureService: MockWindowCaptureService(),
                    normalDisplayStyle: style,
                    isNormalSwitcherGroupedByApp: isGrouped
                )
                viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

                let panel = SwitcherPanel(contentView: SwitcherContentView(viewModel: viewModel))
                panel.alphaValue = 0
                panel.ignoresMouseEvents = true
                panel.show(mode: .normal, activateApp: false, verticalPlacement: viewModel.panelVerticalPlacement)
                defer { panel.hidePanel(restorePreviousApp: false) }

                try? await Task.sleep(for: .milliseconds(80))
                guard let hostingView = panel.contentView else {
                    Issue.record("SwitcherPanel の contentView が取得できませんでした")
                    return
                }
                hostingView.layoutSubtreeIfNeeded()

                let sizeBeforeClose = panel.measuredContentSize()
                #expect(sizeBeforeClose.width > 0)
                #expect(sizeBeforeClose.height > 0)
                let indicatorsBefore = collectAllSubviews(in: hostingView).compactMap { $0 as? NSProgressIndicator }
                #expect(indicatorsBefore.isEmpty)

                let closeTask = Task { @MainActor in
                    await viewModel.closeSelectedWindow()
                }
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(80))

                let sizeDuringClose = panel.measuredContentSize()
                let indicatorsDuring = collectAllSubviews(in: hostingView).compactMap { $0 as? NSProgressIndicator }
                #expect(viewModel.isClosingWindow(id: "g2") == true)
                #expect(indicatorsDuring.count == 1)
                #expect(indicatorsDuring.allSatisfy { !$0.isHiddenOrHasHiddenAncestor })
                #expect(sizeDuringClose.width == sizeBeforeClose.width)
                #expect(abs(sizeDuringClose.height - sizeBeforeClose.height) < 0.5)

                // 1. 終了失敗（キャンセル残存）で戻るとスピナーは即座に消える
                continuation?.resume(returning: false)
                await closeTask.value
                try? await Task.sleep(for: .milliseconds(80))
                hostingView.layoutSubtreeIfNeeded()

                let indicatorsAfterFailure = collectAllSubviews(in: hostingView).compactMap { $0 as? NSProgressIndicator }
                #expect(viewModel.isClosingWindow == false)
                #expect(viewModel.entries.map(\.id) == ["g1", "g2"])
                #expect(indicatorsAfterFailure.isEmpty)

                // 2. 終了成功で対象カードが削除された後も可視スピナーは残らず、残り 1 枚になるとグループ枠セグメントが自動解除される
                let closeSuccessTask = Task { @MainActor in
                    await viewModel.closeSelectedWindow()
                }
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(80))
                hostingView.layoutSubtreeIfNeeded()
                #expect(viewModel.isClosingWindow(id: "g2") == true)
                let indicatorsDuringSecondClose = collectAllSubviews(in: hostingView)
                    .compactMap { $0 as? NSProgressIndicator }
                    .filter { !$0.isHiddenOrHasHiddenAncestor }
                #expect(indicatorsDuringSecondClose.count == 1)

                continuation?.resume(returning: true)
                await closeSuccessTask.value
                try? await Task.sleep(for: .milliseconds(80))
                hostingView.layoutSubtreeIfNeeded()

                let visibleIndicatorsAfterSuccess = collectAllSubviews(in: hostingView)
                    .compactMap { $0 as? NSProgressIndicator }
                    .filter { !$0.isHiddenOrHasHiddenAncestor }
                #expect(viewModel.isClosingWindow == false)
                #expect(viewModel.entries.map(\.id) == ["g1"])
                #expect(visibleIndicatorsAfterSuccess.isEmpty)
                #expect(
                    SwitcherGridLayout.groupSegments(
                        for: viewModel.displayedGroups,
                        columns: viewModel.gridColumnCount
                    ).isEmpty
                )
            }
        }
    }

    /// 通常スイッチャーのキャプチャ表示型において、グルーピング ON 時は各行セグメントの先頭カードのみ小型アイコン・アプリ名を表示し、
    /// 同一行内の 2 枚目以降はウィンドウタイトルのみ最大 2 行・同一カード寸法（216×164pt）で描画され、
    /// 行またぎ・グルーピング OFF・先頭ウィンドウクローズ時も正しく追従することを検証する
    @Test("キャプチャ表示型のグルーピング ON で同一行先頭カードのみアプリ識別表示し、行またぎ・先頭クローズ・カード寸法が正しく維持される")
    @MainActor
    func captureGridConsolidatesAppIdentityPerRowSegmentAndPreservesCardDimensions() async {
        let windowService = MockWindowService()
        let now = Date()
        // 5 列グリッド配置（グルーピング ON）:
        // Row 0: [SoloA(0)] [AppB-1(1)] [AppB-2(2)] [AppB-3(3)] [SplitC-1(4)]
        // Row 1: [SplitC-2(5)] [SplitC-3(6)]
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "solo-a",
                cgWindowID: 401,
                pid: 10,
                bundleIdentifier: "com.example.soloa",
                applicationName: "SoloA",
                title: "Solo Window",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "appb-1",
                cgWindowID: 402,
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "AppB",
                title: "AppB First",
                lastActivatedAt: now.addingTimeInterval(-10)
            ),
            RawWindowCandidate(
                id: "appb-2",
                cgWindowID: 403,
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "AppB",
                title: "AppB Second",
                lastActivatedAt: now.addingTimeInterval(-20)
            ),
            RawWindowCandidate(
                id: "appb-3",
                cgWindowID: 404,
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "AppB",
                title: "AppB Third",
                lastActivatedAt: now.addingTimeInterval(-30)
            ),
            RawWindowCandidate(
                id: "splitc-1",
                cgWindowID: 405,
                pid: 30,
                bundleIdentifier: "com.example.splitc",
                applicationName: "SplitC",
                title: "SplitC First",
                lastActivatedAt: now.addingTimeInterval(-40)
            ),
            RawWindowCandidate(
                id: "splitc-2",
                cgWindowID: 406,
                pid: 30,
                bundleIdentifier: "com.example.splitc",
                applicationName: "SplitC",
                title: "SplitC Second",
                lastActivatedAt: now.addingTimeInterval(-50)
            ),
            RawWindowCandidate(
                id: "splitc-3",
                cgWindowID: 407,
                pid: 30,
                bundleIdentifier: "com.example.splitc",
                applicationName: "SplitC",
                title: "SplitC Third",
                lastActivatedAt: now.addingTimeInterval(-60)
            )
        ]

        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: true
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        let gridView = SwitcherCaptureGridView(viewModel: viewModel)
        let groupedRows = gridView.gridRows
        #expect(groupedRows.count == 2)
        // Row 0: SoloA(T), AppB-1(T), AppB-2(F), AppB-3(F), SplitC-1(T)
        #expect(groupedRows[0].items.map(\.id) == ["solo-a", "appb-1", "appb-2", "appb-3", "splitc-1"])
        #expect(groupedRows[0].items.map(\.showsCardAppIdentity) == [true, true, false, false, true])
        // Row 1: SplitC-2(T: 継続セグメント先頭), SplitC-3(F)
        #expect(groupedRows[1].items.map(\.id) == ["splitc-2", "splitc-3"])
        #expect(groupedRows[1].items.map(\.showsCardAppIdentity) == [true, false])

        // グルーピング OFF 時は全カードで showsCardAppIdentity が true になること
        viewModel.updateNormalSwitcherGrouping(false)
        let ungroupedRows = gridView.gridRows
        #expect(ungroupedRows.flatMap(\.items).allSatisfy { $0.showsCardAppIdentity })

        // グルーピング ON へ戻し、AppB の先頭ウィンドウ（appb-1, 初期選択インデックス 1）を閉じる
        viewModel.updateNormalSwitcherGrouping(true)
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.displayedResults[viewModel.selectedIndex].id == "appb-1")
        await viewModel.closeSelectedWindow()

        // 繰り上がった appb-2 が新しい行セグメント先頭（true）、appb-3 が省略（false）になること
        let rowsAfterClosingHead = gridView.gridRows
        #expect(rowsAfterClosingHead[0].items.map(\.id) == ["solo-a", "appb-2", "appb-3", "splitc-1", "splitc-2"])
        #expect(rowsAfterClosingHead[0].items.map(\.showsCardAppIdentity) == [true, true, false, true, false])
        #expect(rowsAfterClosingHead[1].items.map(\.id) == ["splitc-3"])
        #expect(rowsAfterClosingHead[1].items.map(\.showsCardAppIdentity) == [true])

        // さらに appb-2 も閉じると appb-3 が単体カード（1 枚のみ）となり showsCardAppIdentity == true を維持すること
        #expect(viewModel.displayedResults[viewModel.selectedIndex].id == "appb-2")
        await viewModel.closeSelectedWindow()
        let rowsAfterAppBBecomesSolo = gridView.gridRows
        #expect(rowsAfterAppBBecomesSolo[0].items.map(\.id) == ["solo-a", "appb-3", "splitc-1", "splitc-2", "splitc-3"])
        #expect(rowsAfterAppBBecomesSolo[0].items.map(\.showsCardAppIdentity) == [true, true, true, false, false])

        // SwitcherCaptureCardView 単体検証: showsAppIdentity の有無・タイトル長・プレースホルダー有無に関わらず
        // 常に 216 × 164pt のカード寸法が一致し、フッターのアプリ識別表示有無とプレースホルダー維持が正しく動作すること
        let appIcon = NSImage(size: NSSize(width: 64, height: 64))
        let testEntries: [WindowEntry] = [
            WindowEntry(
                id: "card-short",
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "UniqueAppName",
                windowTitle: "短いタイトル"
            ),
            WindowEntry(
                id: "card-long",
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "UniqueAppName",
                windowTitle: "とても長い日本語のウィンドウタイトルが 2 行にわたって表示されてもカード全体の高さが崩れないことの確認用タイトル"
            ),
            WindowEntry(
                id: "card-empty",
                pid: 20,
                bundleIdentifier: "com.example.appb",
                applicationName: "UniqueAppName",
                windowTitle: ""
            )
        ]

        for entry in testEntries {
            for showsIdentity in [true, false] {
                let card = SwitcherCaptureCardView(
                    entry: entry,
                    thumbnail: nil,
                    icon: appIcon,
                    isSelected: !showsIdentity,
                    isClosing: false,
                    showsAppIdentity: showsIdentity,
                    titleTruncationMode: .middle,
                    language: .japanese
                )

                // フッター構成を検査（showsAppIdentity == true のみアプリ名と小型アイコン Image が含まれる）
                var footerTypes: [String] = []
                var footerStrings: [String] = []
                inspectSwiftUIValue(card.cardFooterArea, visitedTypeNames: &footerTypes, strings: &footerStrings)
                if showsIdentity {
                    #expect(footerTypes.contains("Image"))
                    #expect(footerStrings.contains { $0.contains("UniqueAppName") })
                    #expect(footerStrings.contains { $0.contains(entry.displayTitle(in: .japanese)) })
                } else {
                    #expect(!footerTypes.contains("Image"))
                    #expect(!footerStrings.contains { $0.contains("UniqueAppName") })
                    #expect(footerStrings.contains { $0.contains(entry.displayTitle(in: .japanese)) })
                }

                // サムネイル未取得時のプレビュー領域にはプレースホルダー Image が残ること
                var previewTypes: [String] = []
                var previewStrings: [String] = []
                inspectSwiftUIValue(card.previewArea, visitedTypeNames: &previewTypes, strings: &previewStrings)
                #expect(previewTypes.contains("Image"))

                // NSHostingView で実レイアウトしても常に 216 × 164pt で一致すること
                let hostingView = NSHostingView(rootView: card)
                hostingView.layoutSubtreeIfNeeded()
                let size = hostingView.fittingSize
                #expect(size.width == SwitcherGridLayout.cardWidth)
                #expect(size.height == SwitcherGridLayout.cardHeight)
            }
        }
    }
}
