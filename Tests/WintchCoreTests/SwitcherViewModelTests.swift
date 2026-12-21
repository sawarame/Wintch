import AppKit
import Foundation
import Testing
@testable import WintchCore

/// SwitcherViewModel の状態遷移および操作制御を検証するテストスイート
@Suite("SwitcherViewModel テスト")
struct SwitcherViewModelTests {
    /// 起動・次移動・逆順移動・修飾キー解放による確定の一連のフローを検証する
    @Test("起動から移動・修飾キー解放で対象ウィンドウがアクティブ化される")
    @MainActor
    func switcherLaunchMoveAndConfirm() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "App1", title: "Win1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 20, applicationName: "App2", title: "Win2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 30, applicationName: "App3", title: "Win3", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // 初回トリガー: 2番目（インデックス1 = w2）が選択状態で表示される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(hotKeyMonitor.isSwitcherActive == true)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])
        #expect(viewModel.selectedIndex == 1)

        // さらにトリガー押下: 3番目（w3）へ移動
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 2)

        // Shift 併用で逆順移動: 2番目（w2）へ戻る
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 1)

        // 修飾キー解放で確定: パネルが閉じ w2 がアクティブ化される
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == false)
        #expect(hotKeyMonitor.isSwitcherActive == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])
    }

    /// Esc キーおよび外部フォーカス喪失時にウィンドウを切り替えずキャンセルすることを検証する
    @Test("Esc キーで切り替えを実行せずキャンセルされる")
    @MainActor
    func escapeCancelsWithoutActivating() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "App1", title: "Win1"),
            RawWindowCandidate(id: "w2", pid: 20, applicationName: "App2", title: "Win2")
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)

        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.isPresented == false)
        #expect(hotKeyMonitor.isSwitcherActive == false)
        #expect(windowService.activatedWindows.isEmpty)
    }

    /// ウィンドウ0件のときはパネルを表示しないことを検証する
    @Test("有効ウィンドウが0件のときはパネルを表示しない")
    @MainActor
    func emptyWindowListDoesNotPresent() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = []

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == false)
        #expect(hotKeyMonitor.isSwitcherActive == false)
    }

    /// 権限未許可時はスイッチャーを起動せず権限不足通知コールバックを呼ぶことを検証する
    @Test("権限未許可時は起動をブロックしコールバックを通知する")
    @MainActor
    func deniedPermissionBlocksSwitcherAndNotifies() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "App1", title: "Win1")
        ]

        var deniedNotified = false
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )
        viewModel.onPermissionDenied = {
            deniedNotified = true
        }

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == false)
        #expect(deniedNotified == true)
    }

    /// ランチャーモードのトグル起動、検索による先頭選択リセット、修飾キー解放無視、モード排他、Enter 確定を検証する
    @Test("ランチャーモードで起動・検索・先頭選択・確定およびモード排他が正しく動作する")
    @MainActor
    func launcherModeSearchMoveConfirmAndMutualExclusion() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Safari", title: "Docs", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 20, applicationName: "Visual Studio Code", title: "Wintch", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 30, applicationName: "Finder", title: "Downloads", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // ランチャー起動: 2件以上でも1番目（インデックス0）が初期選択される
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(hotKeyMonitor.activeMode == .launcher)
        #expect(viewModel.selectedIndex == 0)

        // トグル式のため修飾キーを離しても閉じない
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == true)

        // ランチャー表示中に通常ショートカットが押されてもランチャーを維持したまま「次へ」「前へ」移動する
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.selectedIndex == 1)

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.selectedIndex == 2)

        // 末尾から順方向で先頭（0）へ循環する
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.selectedIndex == 0)

        // 先頭から Shift 併用（前へ）で末尾（2）へ循環し、その後の修飾キー解放でも閉じない
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isPresented == true)

        // 検索入力で絞り込みされ、先頭（インデックス0）に自動移動し、全削除しても先頭（0）を維持する
        viewModel.updateSearchQuery("vsc")
        #expect(viewModel.displayedResults.map(\.id) == ["w2"])
        #expect(viewModel.selectedIndex == 0)
        viewModel.updateSearchQuery("")
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2", "w3"])
        #expect(viewModel.selectedIndex == 0)
        viewModel.updateSearchQuery("vsc")
        #expect(viewModel.displayedResults.map(\.id) == ["w2"])
        #expect(viewModel.selectedIndex == 0)

        // Enter（confirmSelection）で確定し対象ウィンドウがアクティブ化される
        viewModel.confirmSelection()
        #expect(viewModel.isPresented == false)
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])
    }

    /// ランチャー再押下で切り替えせずにトグル終了し、通常モード中はランチャーショートカットを無視することを検証する
    @Test("ランチャー再押下でトグル終了し通常モード中のランチャー起動は無視される")
    @MainActor
    func launcherToggleCloseAndIgnoreDuringNormalMode() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "App1", title: "Win1"),
            RawWindowCandidate(id: "w2", pid: 20, applicationName: "App2", title: "Win2")
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // ランチャー起動 → 再押下でキャンセルクローズ
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.activatedWindows.isEmpty)

        // 通常モード起動中にランチャーショートカットを押しても無視され、選択位置も維持される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .normal)
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.activatedWindows.isEmpty)
    }

    /// ランチャー検索で 0 件となった状態での Enter 確定や上下移動・通常ショートカットが無視されパネルが閉じないことを検証する
    @Test("検索結果が0件の状態で確定や移動を行ってもパネルが維持される")
    @MainActor
    func zeroSearchResultsIgnoresConfirmAndMove() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Safari", title: "Apple")
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("zzzzqqq")

        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.isPresented == true)

        viewModel.moveSelection(.down)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        viewModel.confirmSelection()

        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(windowService.activatedWindows.isEmpty)
    }

    /// ランチャー絞り込み中および候補1件時に通常スイッチャーショートカットで移動・維持できることを検証する
    @Test("ランチャー絞り込み中と候補1件時に通常ショートカットで安全に候補移動できる")
    @MainActor
    func launcherFilteredAndSingleResultNormalShortcutNavigation() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Google Chrome", title: "Docs", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 20, applicationName: "Google Chrome", title: "GitHub", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 30, applicationName: "Finder", title: "Home", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // ランチャー起動後に "chr" で 2 件に絞り込む（先頭 w1 が選択状態）
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("chr")
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])
        #expect(viewModel.selectedIndex == 0)

        // 順方向で w2 へ移動（検索クエリと絞り込み結果は保持される）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.searchQuery == "chr")
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])
        #expect(viewModel.selectedIndex == 1)

        // 逆方向で w1 へ戻る
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 0)

        // 1件のみ一致する条件へ絞り込んだ場合は順・逆どちらでも先頭（0）を維持する
        viewModel.updateSearchQuery("finder")
        #expect(viewModel.displayedResults.map(\.id) == ["w3"])
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.mode == .launcher)

        // Enter で w3 を確定アクティブ化
        viewModel.confirmSelection()
        #expect(viewModel.mode == .inactive)
        #expect(windowService.activatedWindows.map(\.id) == ["w3"])
    }

    /// 通常スイッチャー表示中に選択中ウィンドウを閉じ、パネル維持・選択位置補正・連続クローズ後の確定が行えることを検証する
    @Test("通常スイッチャー表示中に選択ウィンドウを閉じて一覧と選択位置を更新維持し確定できる")
    @MainActor
    func normalModeCloseWindowMaintainsPanelAndSelection() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Safari", title: "Page 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "Safari", title: "Page 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, applicationName: "Finder", title: "Docs", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        var resultsUpdateCount = 0
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )
        viewModel.onSearchResultsUpdated = {
            resultsUpdateCount += 1
        }

        // 通常モード起動: 2番目（w2、インデックス1）が選択状態
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.selectedIndex == 1)

        // 中間項目 w2 を閉じる: w2 のみ除外されパネルは開いたまま、新しい2番目 w3（インデックス1）が選択される
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["w2"])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .normal)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])
        #expect(viewModel.selectedIndex == 1)
        #expect(resultsUpdateCount == 1)

        // 末尾となった w3（pid 20 で唯一のウィンドウ、インデックス1）を連続で閉じる: アプリ終了が呼ばれ w1（インデックス0）へ補正される
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["w2"])
        #expect(windowService.terminatedPIDs == [20])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.entries.map(\.id) == ["w1"])
        #expect(viewModel.selectedIndex == 0)
        #expect(resultsUpdateCount == 2)

        // 修飾キーを離すと残った w1 がアクティブ化される
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w1"])
    }

    /// 検索ランチャー表示中に選択中ウィンドウを閉じた際、検索キーワードを維持したまま一覧から除外され、絞り込み0件時や検索語クリア後も整合することを検証する
    @Test("検索ランチャー表示中に検索語を維持したまま選択ウィンドウを閉じられる")
    @MainActor
    func launcherModeCloseWindowPreservesQueryAndUpdatesFilteredList() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "QuickTime Player", title: "Clip 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "QuickTime Player", title: "Clip 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, applicationName: "Safari", title: "Apple", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // ランチャー起動し "quick" で2件に絞り込む（先頭 w1 が選択状態）
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("quick")
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])
        #expect(viewModel.selectedIndex == 0)

        // w1 を閉じる: 同アプリ2枚中の1枚目なのでウィンドウ単体クローズが呼ばれ w2 のみが残る
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["w1"])
        #expect(windowService.terminatedPIDs.isEmpty)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.searchQuery == "quick")
        #expect(viewModel.displayedResults.map(\.id) == ["w2"])
        #expect(viewModel.selectedIndex == 0)

        // さらに w2 を閉じる: 同アプリ最後の1枚なのでアプリ終了が呼ばれ、絞り込み結果は0件になるが w3 が残っているためパネルと検索語は維持される
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [10])
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.searchQuery == "quick")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.selectedIndex == 0)

        // 検索語を消去すると閉じた w1・w2 は復活せず、残った w3 のみが表示される
        viewModel.updateSearchQuery("")
        #expect(viewModel.displayedResults.map(\.id) == ["w3"])
        #expect(viewModel.selectedIndex == 0)
    }

    /// クローズ不可または未保存ダイアログ等でウィンドウやアプリが残存した場合、一覧とパネルが安全に維持されることを検証する
    @Test("クローズ失敗や確認ダイアログ残存時は一覧と選択状態を維持する")
    @MainActor
    func closeWindowFailureOrConfirmationPreservesState() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "TextEdit", title: "Draft.txt", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "TextEdit", title: "Notes.txt", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, applicationName: "Finder", title: "Home", lastActivatedAt: now.addingTimeInterval(-20))
        ]
        windowService.stubbedCloseWindowResults["w2"] = false
        windowService.stubbedTerminateResults[20] = false

        var restoredModes: [SwitcherMode] = []
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )
        viewModel.onPanelFocusRestoreNeeded = { mode in
            restoredModes.append(mode)
        }

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)

        // 複数ウィンドウ時のスペース遷移なしクローズ失敗では一覧・選択を維持し、確認ダイアログ操作を妨げる不要なフォーカス奪還は行わない
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["w2"])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])
        #expect(viewModel.selectedIndex == 1)
        #expect(restoredModes.isEmpty)

        // 別スペース一時遷移を伴うクローズ失敗時はパネルフォーカスを復元し、一覧・選択を維持する
        windowService.stubbedCloseWindowRequestResults["w2"] = .failed(didSwitchSpace: true)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isPresented == true)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])
        #expect(viewModel.selectedIndex == 1)
        #expect(restoredModes == [.normal])

        // 単一ウィンドウアプリの終了失敗でも一覧・選択を維持し、不要なフォーカス奪還を行わない
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [20])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])
        #expect(viewModel.selectedIndex == 2)
        #expect(restoredModes == [.normal])
    }

    /// 最後の1件を閉じた際の自動終了、検索0件時の無視、および待機中の連打・途中キャンセル安全性を検証する
    @Test("最後の1件終了で自動クローズし検索0件・再入・途中キャンセルを安全に処理する")
    @MainActor
    func lastWindowCloseDismissesAndBoundaryStatesAreSafe() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "only-1", pid: 10, applicationName: "Safari", title: "Tab")
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // 1. 通常モードで最後の1件を閉じるとアプリ終了の上で自動的にパネル終了する
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [10])
        #expect(viewModel.isPresented == false)
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)

        // 2. ランチャーモードで最後の1件を閉じた場合はパネルを維持し、ウィンドウ0件状態へ遷移する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [10, 10])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.hasOpenWindows == false)
        #expect(viewModel.emptyState == .noOpenWindows)
        #expect(hotKeyMonitor.activeMode == .launcher)
        viewModel.cancel()

        // 3. ランチャーで検索結果0件のときにクローズ操作してもサービスを呼ばず維持される
        let closeCountBeforeZeroSearch = windowService.closedWindows.count
        let terminateCountBeforeZeroSearch = windowService.terminatedPIDs.count
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("no-match")
        #expect(viewModel.displayedResults.isEmpty)
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.count == closeCountBeforeZeroSearch)
        #expect(windowService.terminatedPIDs.count == terminateCountBeforeZeroSearch)
        #expect(viewModel.isPresented == true)
        viewModel.cancel()

        // 4. クローズ待機中の二重実行防止と途中キャンセル後の安全な無視
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "App1", title: "Win1"),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "App1", title: "Win2")
        ]
        var continuation: CheckedContinuation<Bool, Never>?
        windowService.closeWindowHandler = { _ in
            await withCheckedContinuation { cont in
                continuation = cont
            }
        }

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.selectedIndex == 0)
        let closeTask1 = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        // 1件目が待機中に入るまで譲歩し、その間に2回目を呼んでも無視されることを確認する
        await Task.yield()
        let closeTask2 = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await closeTask2.value
        #expect(windowService.closedWindows.map(\.id) == ["w1"])

        // 待機中にユーザーがキャンセルして即座に再起動した場合でも、古い完了で新セッションが破壊されない
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        continuation?.resume(returning: true)
        await closeTask1.value
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2"])
    }

    /// ランチャー検索で1件に絞られても同アプリが全候補中に2枚以上開いていればウィンドウ単体クローズが選ばれること、
    /// および自動 Space 移動に伴うクローズ中の resignedActive 無視とフォーカス復元を検証する
    @Test("検索絞り込み時も全候補基準でウィンドウ数判定しクローズ中のフォーカス喪失を無視する")
    @MainActor
    func fullCandidateCountAndResignedActiveGuardWorkCorrectly() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "WezTerm", title: "Main Shell", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "WezTerm", title: "Remote Logs", lastActivatedAt: now.addingTimeInterval(-10))
        ]

        var continuation: CheckedContinuation<Bool, Never>?
        windowService.closeWindowHandler = { _ in
            await withCheckedContinuation { cont in
                continuation = cont
            }
        }

        var restoredModes: [SwitcherMode] = []
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )
        viewModel.onPanelFocusRestoreNeeded = { mode in
            restoredModes.append(mode)
        }

        // ランチャーで "Remote" の1件だけに絞り込む（allEntries には pid 10 が2枚ある）
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("Remote")
        #expect(viewModel.displayedResults.map(\.id) == ["w2"])

        let closeTask = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await Task.yield()

        // 自動 Space 移動等によりクローズ待機中に resignedActive が来てもパネルは閉じない
        viewModel.cancel(reason: .resignedActive)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)

        continuation?.resume(returning: true)
        await closeTask.value

        // 単一ウィンドウ誤認して terminateApplication せず closeWindow が呼ばれ、完了後にフォーカス復元される
        #expect(windowService.closedWindows.map(\.id) == ["w2"])
        #expect(windowService.terminatedPIDs.isEmpty)
        #expect(viewModel.isPresented == true)
        #expect(restoredModes == [.launcher])

        // クローズ処理完了後の通常の resignedActive は従来通りパネルを閉じる
        viewModel.cancel(reason: .resignedActive)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.mode == .inactive)
    }

    /// ランチャー検索で既存ウィンドウ候補の下に重複除外されたアプリ起動候補が表示され、単一カーソルで横断選択・起動できることを検証する
    @Test("ランチャー検索でウィンドウ候補の下に未重複アプリ起動候補を表示し横断移動・起動できる")
    @MainActor
    func launcherShowsWindowsAndDeduplicatedAppsWithUnifiedNavigation() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                pid: 10,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                pid: 20,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                applicationName: "Slack",
                title: "General",
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Calculator",
                bundleIdentifier: "com.apple.calculator",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Calculator.app")
            ),
            LaunchableApp(
                displayName: "Calendar",
                bundleIdentifier: "com.apple.iCal",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Calendar.app")
            ),
            LaunchableApp(
                displayName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                bundleURL: URL(fileURLWithPath: "/Applications/Safari.app")
            ),
            LaunchableApp(
                displayName: "Simulator",
                bundleIdentifier: "com.apple.iphonesimulator",
                bundleURL: URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app")
            ),
            LaunchableApp(
                displayName: "Sublime Text",
                bundleIdentifier: "com.sublimetext.4",
                bundleURL: URL(fileURLWithPath: "/Applications/Sublime Text.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        // 初期状態（空検索語）および空白のみの場合はアプリ起動候補を出さない
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.isShowingLaunchCandidates == false)
        #expect(viewModel.displayedAppResults.isEmpty)

        viewModel.updateSearchQuery("   ")
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])
        #expect(viewModel.isShowingLaunchCandidates == false)
        #expect(viewModel.displayedAppResults.isEmpty)

        // "s" で検索すると上部ウィンドウ (Safari, Slack) の下に Safari を除外した Simulator / Sublime Text が出る
        viewModel.updateSearchQuery("s")
        #expect(viewModel.displayedResults.map(\.entry.applicationName) == ["Safari", "Slack"])
        #expect(viewModel.isShowingLaunchCandidates == true)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Simulator", "Sublime Text"])
        #expect(viewModel.selectedIndex == 0)

        // 上部ウィンドウ (0, 1) と下部アプリ候補 (2, 3) の間を単一カーソルで貫通・循環移動できる
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 3)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 3)
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 2)

        // ランチャーモード中は修飾キー解放で確定せず開いたまま維持される
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == true)
        #expect(installedAppService.launchedApps.isEmpty)

        // 検索語を空に戻すと既存ウィンドウ一覧のみに戻る
        viewModel.updateSearchQuery("")
        #expect(viewModel.isShowingLaunchCandidates == false)
        #expect(viewModel.displayedAppResults.isEmpty)
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])

        // 既存ウィンドウ 0 件の一致 ("cal") では下部セクション相当のアプリ候補 (index 0, 1) がそのまま選択・起動できる
        viewModel.updateSearchQuery("cal")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Calculator", "Calendar"])
        viewModel.selectAndActivate(at: 1)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)
        #expect(windowService.activatedWindows.isEmpty)
        #expect(installedAppService.launchedApps.map(\.displayName) == ["Calendar"])

        // 再度ランチャーを開き、混在結果の既存ウィンドウ (w2: Slack) を確定した場合はウィンドウ切り替えのみ行う
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("s")
        viewModel.selectAndActivate(at: 1)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])
        #expect(installedAppService.launchedApps.map(\.displayName) == ["Calendar"])
    }

    /// 混在表示中のアプリ候補選択時におけるウィンドウクローズ無視と、ウィンドウクローズ後の重複除外再評価を検証する
    @Test("アプリ候補選択中のクローズ無視とウィンドウクローズ後の再評価が安全に動作する")
    @MainActor
    func closeWindowAndAppCandidateCoexistence() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                pid: 10,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                applicationName: "Slack",
                title: "General",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                pid: 20,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                bundleURL: URL(fileURLWithPath: "/Applications/Slack.app")
            ),
            LaunchableApp(
                displayName: "Slack Helper App",
                bundleIdentifier: "com.example.slackhelper",
                bundleURL: URL(fileURLWithPath: "/Applications/Slack Helper App.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("sla")
        #expect(viewModel.displayedResults.map(\.id) == ["w1"])
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Slack Helper App"])

        // 下部のアプリ起動候補 (index 1) にカーソルがある状態での closeSelectedWindow は安全に無視される
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.isEmpty)
        #expect(windowService.terminatedPIDs.isEmpty)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.selectedIndex == 1)

        // 上部のウィンドウ (index 0) を閉じると、重複除外が外れて下部に Slack が再び現れる
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 0)
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [10])
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.isShowingLaunchCandidates == true)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Slack", "Slack Helper App"])

        // Enter（confirmSelection）で先頭の Slack を起動する
        viewModel.confirmSelection()
        #expect(viewModel.isPresented == false)
        #expect(installedAppService.launchedApps.map(\.displayName) == ["Slack"])
    }

    /// 既存ウィンドウ候補がある混在表示中でもバックグラウンドのアプリ更新が反映され、ウィンドウ側の選択位置が維持されることを検証する
    @Test("混在表示中にバックグラウンド更新が完了してもウィンドウ選択を維持しつつアプリ候補を更新する")
    @MainActor
    func backgroundRefreshUpdatesCombinedAppResultsSafely() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                pid: 10,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Docs",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                pid: 20,
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                applicationName: "Slack",
                title: "General",
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                bundleURL: URL(fileURLWithPath: "/Applications/Safari.app")
            ),
            LaunchableApp(
                displayName: "Simulator",
                bundleIdentifier: "com.apple.iphonesimulator",
                bundleURL: URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app")
            )
        ]

        var refreshContinuation: CheckedContinuation<[LaunchableApp], Never>?
        var refreshHandlerEnteredContinuation: CheckedContinuation<Void, Never>?
        installedAppService.refreshHandler = {
            refreshHandlerEnteredContinuation?.resume()
            refreshHandlerEnteredContinuation = nil
            return await withCheckedContinuation { cont in
                refreshContinuation = cont
            }
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        await withCheckedContinuation { cont in
            refreshHandlerEnteredContinuation = cont
            viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        }

        viewModel.updateSearchQuery("s")
        viewModel.moveSelection(.down)
        #expect(viewModel.displayedResults.map(\.id) == ["w1", "w2"])
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Simulator"])
        #expect(viewModel.selectedIndex == 1)

        // 既存ウィンドウが表示されている混在状態でも、裏リフレッシュ完了により新規アプリが下部に追加される（Safari は除外）
        await withCheckedContinuation { updateWaitCont in
            viewModel.onSearchResultsUpdated = {
                updateWaitCont.resume()
            }
            refreshContinuation?.resume(returning: [
                LaunchableApp(
                    displayName: "Safari",
                    bundleIdentifier: "com.apple.Safari",
                    bundleURL: URL(fileURLWithPath: "/Applications/Safari.app")
                ),
                LaunchableApp(
                    displayName: "Simulator",
                    bundleIdentifier: "com.apple.iphonesimulator",
                    bundleURL: URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app")
                ),
                LaunchableApp(
                    displayName: "Sublime Text",
                    bundleIdentifier: "com.sublimetext.4",
                    bundleURL: URL(fileURLWithPath: "/Applications/Sublime Text.app")
                )
            ])
        }

        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Simulator", "Sublime Text"])
        // 上部ウィンドウ (w2: Slack) の選択カーソル位置は乱されない
        #expect(viewModel.selectedIndex == 1)

        // 末尾の Sublime Text へ移動して起動できる
        viewModel.moveSelection(.down)
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 3)
        viewModel.confirmSelection()
        #expect(installedAppService.launchedApps.map(\.displayName) == ["Sublime Text"])
    }

    /// キャプチャ表示型での即時表示（既存キャッシュ反映・未キャッシュ時は nil）、非同期キャプチャ差し替え、
    /// 4 方向グリッド移動、およびウィンドウクローズ時のキャッシュ破棄を検証する
    @Test("キャプチャ表示型で即時表示後に非同期サムネイルが反映され4方向移動とクローズ削除が行える")
    @MainActor
    func captureStyleImmediateDisplayAsyncUpdateAndFourWayNavigation() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 101, pid: 10, applicationName: "App1", title: "Win1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 102, pid: 20, applicationName: "App2", title: "Win2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", cgWindowID: 103, pid: 30, applicationName: "App3", title: "Win3", lastActivatedAt: now.addingTimeInterval(-20)),
            RawWindowCandidate(id: "w4", cgWindowID: 104, pid: 40, applicationName: "App4", title: "Win4", lastActivatedAt: now.addingTimeInterval(-30))
        ]

        // w1 のみ既存キャッシュを事前に保持し、w2〜w4 は非同期取得で後から到着させる
        let cachedImage1 = NSImage(size: NSSize(width: 100, height: 80))
        let freshImage2 = NSImage(size: NSSize(width: 120, height: 90))
        captureService.cachedThumbnails[101] = cachedImage1

        var captureStartedContinuation: CheckedContinuation<Void, Never>?
        var captureResumeContinuation: CheckedContinuation<Void, Never>?
        var captureCompletedContinuation: CheckedContinuation<Void, Never>?
        captureService.captureHandler = { _, onCaptured in
            captureStartedContinuation?.resume()
            await withCheckedContinuation { cont in
                captureResumeContinuation = cont
            }
            onCaptured(102, freshImage2)
            captureCompletedContinuation?.resume()
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false
        )
        // 横幅 820pt の画面（3 列グリッド相当）としてレイアウト条件を設定する
        viewModel.updateAvailableScreenSize(CGSize(width: 820, height: 800))

        // 起動直後は非同期キャプチャ完了前でも即座に表示され、キャッシュ済みの w1 のみ画像があり w2 は nil（プレースホルダー）
        await withCheckedContinuation { cont in
            captureStartedContinuation = cont
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        }
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isScreenRecordingGranted == true)
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.thumbnail(for: viewModel.entries[0]) === cachedImage1)
        #expect(viewModel.thumbnail(for: viewModel.entries[1]) == nil)

        // 非同期キャプチャ完了で w2 のサムネイルが反映されるまで確定待機する
        await withCheckedContinuation { cont in
            captureCompletedContinuation = cont
            captureResumeContinuation?.resume()
        }
        #expect(viewModel.thumbnail(for: viewModel.entries[1]) === freshImage2)

        // 3列×4件グリッドで4方向移動を検証（現在 index 1 -> 右:2 -> 下:3(最終行末尾) -> 上:0 -> 左:3）
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .right))
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 3)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .up))
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .left))
        #expect(viewModel.selectedIndex == 3)

        // index 1 (w2, cgWindowID 102) を選択してクローズすると、キャッシュからも破棄され一覧が更新される
        viewModel.moveSelection(.right) // 3 -> 0
        viewModel.moveSelection(.right) // 0 -> 1 (w2)
        #expect(viewModel.selectedIndex == 1)
        await viewModel.closeSelectedWindow()
        #expect(captureService.invalidatedWindowIDs.contains(102))
        #expect(viewModel.entries.map(\.id) == ["w1", "w3", "w4"])
        #expect(viewModel.capturedThumbnails[102] == nil)
        #expect(viewModel.selectedIndex == 1)
    }

    /// 画面収録権限が未許可の状態でキャプチャ表示型を起動してもクラッシュせず、
    /// 権限未許可フラグとプレースホルダーで切り替え継続でき、設定画面自動遷移を行わずランチャー非介入・セッション保護・リスト復帰が動作することを検証する
    @Test("権限未許可フォールバック・設定非遷移・ランチャー非介入・セッション跨ぎ破棄・リスト復帰キャッシュ消去")
    @MainActor
    func captureStyleFallbackSessionSafetyAndOptInIsolation() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 201, pid: 10, applicationName: "App1", title: "Win1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 202, pid: 20, applicationName: "App2", title: "Win2", lastActivatedAt: now.addingTimeInterval(-10))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            normalPanelPresentationDelay: .zero
        )

        // 1. 画面収録権限が未許可のとき、キャプチャ取得は呼ばずプレースホルダーのまま切り替え可能
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(viewModel.isScreenRecordingGranted == false)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(viewModel.thumbnail(for: viewModel.entries[1]) == nil)

        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])

        // 2. 権限未許可でキャプチャ表示型を開いて Esc キャンセルしても、システム設定遷移や権限要求は行われない
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(viewModel.isScreenRecordingGranted == false)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.isPresented == false)
        #expect(screenRecordingService.openSystemSettingsCallCount == 0)
        #expect(screenRecordingService.requestPermissionCallCount == 0)

        // 3. キャプチャ表示型設定中でも、検索ランチャー起動時は画面収録権限の確認もキャプチャ取得も行わない
        let statusCountBeforeLauncher = screenRecordingService.currentStatusCallCount
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isScreenRecordingGranted == true)
        #expect(screenRecordingService.currentStatusCallCount == statusCountBeforeLauncher)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        viewModel.cancel()

        // 4. セッション跨ぎ: 1回目の非同期キャプチャ完了前にキャンセル→再起動しても古い結果が混入しない
        screenRecordingService.stubbedStatus = .granted
        var session1Continuation: CheckedContinuation<Void, Never>?
        var session1Started: CheckedContinuation<Void, Never>?
        var session1Completed: CheckedContinuation<Void, Never>?
        var session2Completed: CheckedContinuation<Void, Never>?
        var callIndex = 0
        let staleImage = NSImage(size: NSSize(width: 50, height: 50))
        let freshImage = NSImage(size: NSSize(width: 80, height: 80))

        captureService.captureHandler = { _, onCaptured in
            callIndex += 1
            if callIndex == 1 {
                session1Started?.resume()
                await withCheckedContinuation { cont in
                    session1Continuation = cont
                }
                // 古いセッション側の遅延結果として別画像を通知する
                onCaptured(201, staleImage)
                session1Completed?.resume()
            } else {
                onCaptured(202, freshImage)
                session2Completed?.resume()
            }
        }

        await withCheckedContinuation { cont in
            session1Started = cont
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        }
        viewModel.cancel()
        await withCheckedContinuation { cont in
            session2Completed = cont
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        }

        // 古いセッションを完了させても世代不一致により 201 には誤反映されない
        await withCheckedContinuation { cont in
            session1Completed = cont
            session1Continuation?.resume()
        }
        #expect(viewModel.capturedThumbnails[201] == nil)
        #expect(viewModel.capturedThumbnails[202] === freshImage)

        // 5. リスト型へ戻すと全キャッシュ破棄が呼ばれ、以降の通常起動でもキャプチャは実行されない
        let captureCallsBeforeList = captureService.capturedRequestWindowIDs.count
        let statusCallsBeforeList = screenRecordingService.currentStatusCallCount
        viewModel.updateNormalDisplayStyle(.list)
        #expect(captureService.clearCacheCallCount == 1)
        #expect(viewModel.capturedThumbnails.isEmpty)

        viewModel.cancel()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(captureService.capturedRequestWindowIDs.count == captureCallsBeforeList)
        #expect(screenRecordingService.currentStatusCallCount == statusCallsBeforeList)
    }

    /// 起動時は許可キャッシュが残っていても、非同期キャプチャ中に権限拒否（失効）が検知された場合は
    /// 即座に未許可バナー＆プレースホルダーへ切り替え、2回目以降の起動でキャプチャを再試行しないことを検証する
    @Test("非同期キャプチャ中の権限失効検知で即座に未許可表示へ切り替え次回以降の再要求ループを防ぐ")
    @MainActor
    func runtimePermissionRevocationSwitchesToDeniedAndStopsRepeatedCapture() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 301, pid: 10, applicationName: "App1", title: "Win1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 302, pid: 20, applicationName: "App2", title: "Win2", lastActivatedAt: now.addingTimeInterval(-10))
        ]
        // 旧キャッシュが残っていても、権限失効後はクリア・非表示になる
        captureService.cachedThumbnails[301] = NSImage(size: NSSize(width: 80, height: 60))

        // ScreenCaptureKit 呼び出しで権限拒否を検知したケースを再現する
        captureService.captureHandler = { _, _ in
            captureService.clearCache()
            screenRecordingService.markAccessRevoked()
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            normalPanelPresentationDelay: .zero
        )

        // 1回目の起動: 初回チェック時は許可扱いで開始し、非同期キャプチャ内で失効を検知して未許可へ切り替わる
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<200 where viewModel.isScreenRecordingGranted {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        #expect(viewModel.isPresented == true)
        #expect(viewModel.isScreenRecordingGranted == false)
        #expect(viewModel.capturedThumbnails.isEmpty)
        #expect(captureService.capturedRequestWindowIDs.count == 1)
        #expect(screenRecordingService.markAccessRevokedCallCount == 1)

        // 2回目の起動: 既に未許可状態が維持されているためキャプチャ API を二度と呼ばない
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Task.yield()

        #expect(viewModel.isPresented == true)
        #expect(viewModel.isScreenRecordingGranted == false)
        #expect(viewModel.capturedThumbnails.isEmpty)
        #expect(captureService.capturedRequestWindowIDs.count == 1)
    }

    /// メモアプリで 1 枚のみ実ウィンドウを開き裏方ゴースト候補が混在する場合でも、
    /// スイッチャー（リスト型／キャプチャ表示型）および検索ランチャー双方で 1 件のみ表示され、
    /// 閉じる操作で単一ウィンドウ終了（terminateApplication）が実行されることを検証する
    @Test("メモアプリのゴースト候補が混在してもスイッチャーとランチャー双方で1件のみ表示し単一終了判定できる")
    @MainActor
    func notesGhostCandidatesDeduplicatedInBothSwitcherAndLauncherWithSingleWindowClose() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "ax-vscode-1",
                cgWindowID: 55,
                pid: 1081,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Code",
                title: "Wintch",
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "ax-notes-main",
                cgWindowID: 7248,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: "eco検定 – 14件のメモ",
                bounds: WindowBounds(x: 487, y: 30, width: 1157, height: 1046),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-10),
                zOrderIndex: 1
            ),
            RawWindowCandidate(
                id: "cg-notes-aux-475",
                cgWindowID: 7247,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: nil,
                bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            ),
            RawWindowCandidate(
                id: "cg-notes-backing-500",
                cgWindowID: 7249,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: nil,
                bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 3
            )
        ]

        // 1. 通常スイッチャー（リスト型）でメモが 1 件のみ表示される
        let listSwitcherVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            normalDisplayStyle: .list
        )
        listSwitcherVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(listSwitcherVM.entries.map(\.id) == ["ax-vscode-1", "ax-notes-main"])
        listSwitcherVM.cancel()

        // 2. 通常スイッチャー（キャプチャ表示型）でもメモが 1 件のみ表示される
        let captureSwitcherVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture
        )
        captureSwitcherVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Task.yield()
        #expect(captureSwitcherVM.entries.map(\.id) == ["ax-vscode-1", "ax-notes-main"])
        captureSwitcherVM.cancel()

        // 3. 検索ランチャーでもメモは 1 件のみ表示され、クローズ操作で単一ウィンドウとしてアプリ終了が呼ばれる
        let launcherVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )
        launcherVM.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(launcherVM.entries.map(\.id) == ["ax-vscode-1", "ax-notes-main"])

        launcherVM.updateSearchQuery("メモ")
        #expect(launcherVM.entries.map(\.id) == ["ax-notes-main"])
        #expect(launcherVM.selectedIndex == 0)

        await launcherVM.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [71905])
        #expect(windowService.closedWindows.isEmpty)
    }

    /// 500x500 の未表示バックキングウィンドウのみ保持する待機中アプリ（Gemini 等）は
    /// ウィンドウ候補に含まれず、検索ランチャーではアプリ起動候補として扱われることを検証する
    @Test("500x500裏方窓のみの待機中アプリはウィンドウ除外されランチャーでアプリ起動候補となる")
    @MainActor
    func idleAppWithOnlyHiddenBackingWindowShowsAsLaunchCandidateInLauncher() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "ax-vscode-1",
                cgWindowID: 55,
                pid: 1081,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Code",
                title: "Wintch",
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: Date(),
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "cg-gemini-backing",
                cgWindowID: 7261,
                pid: 72152,
                bundleIdentifier: "com.google.GeminiMacOS",
                applicationName: "Gemini",
                title: nil,
                bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            )
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Gemini",
                bundleIdentifier: "com.google.GeminiMacOS",
                bundleURL: URL(fileURLWithPath: "/Applications/Gemini.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["ax-vscode-1"])

        viewModel.updateSearchQuery("gemini")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Gemini"])
    }

    /// ウィンドウ0件の状態でも検索ランチャーを起動でき、アプリ検索・起動・キャンセル・権限未許可フォールバックが機能することを検証する
    @Test("ウィンドウ0件状態でも検索ランチャーを起動してアプリを検索・起動およびキャンセルできる")
    @MainActor
    func launcherPresentsAndLaunchesAppsWhenNoWindowsExist() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        windowService.stubbedCandidates = []
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                bundleURL: URL(fileURLWithPath: "/Applications/Safari.app")
            ),
            LaunchableApp(
                displayName: "メモ",
                alternateName: "Notes",
                bundleIdentifier: "com.apple.Notes",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Notes.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        // 1. ウィンドウ0件で検索ランチャーを起動すると未入力案内状態で開く
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await Task.yield()
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.hasOpenWindows == false)
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.isEmpty)
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.emptyState == .noOpenWindows)
        #expect(viewModel.launchSectionHeaderTitle == "アプリを起動")
        #expect(hotKeyMonitor.activeMode == .launcher)
        #expect(installedAppService.refreshCallCount == 1)

        // 空白のみの入力ではアプリ一覧を展開せず、未入力案内状態を維持する
        viewModel.updateSearchQuery("   ")
        #expect(viewModel.displayedAppResults.isEmpty)
        #expect(viewModel.emptyState == .noOpenWindows)

        // 2. 英語・日本語別名キーワードでアプリを起動候補として検索・確定起動できる
        viewModel.updateSearchQuery("note")
        #expect(viewModel.emptyState == nil)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["メモ"])
        #expect(viewModel.selectedIndex == 0)
        viewModel.confirmSelection()
        #expect(installedAppService.launchedApps.map(\.displayName) == ["メモ"])
        #expect(viewModel.isPresented == false)
        #expect(hotKeyMonitor.activeMode == .inactive)

        // 3. クリック選択（selectAndActivate）でも起動でき、Esc/トグル再押下では起動せず閉じる
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("saf")
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Safari"])
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.isPresented == false)
        #expect(installedAppService.launchedApps.count == 1)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("saf")
        viewModel.selectAndActivate(at: 0)
        #expect(installedAppService.launchedApps.map(\.displayName) == ["メモ", "Safari"])
        #expect(viewModel.isPresented == false)

        // 4. 権限未許可時はウィンドウ0件でもランチャーを開かず権限誘導通知を呼ぶ
        var deniedNotified = false
        viewModel.onPermissionDenied = { deniedNotified = true }
        permissionService.stubbedStatus = .denied
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.isPresented == false)
        #expect(deniedNotified == true)
    }

    /// ウィンドウ0件時の通常スイッチャー非起動維持・最後のウィンドウ終了時のランチャー継続・検索0件およびクリア遷移を検証する
    @Test("ウィンドウ0件の通常スイッチャー非起動とランチャーでの最後1枚クローズ維持および境界状態が安全に動作する")
    @MainActor
    func zeroWindowRoleSeparationAndLastWindowCloseInLauncher() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Safari",
                bundleIdentifier: "com.apple.Safari",
                bundleURL: URL(fileURLWithPath: "/Applications/Safari.app")
            ),
            LaunchableApp(
                displayName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                bundleURL: URL(fileURLWithPath: "/Applications/Slack.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService
        )

        // 1. ウィンドウ0件のときは通常スイッチャー（順方向・逆方向とも）を開かない
        windowService.stubbedCandidates = []
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == false)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.isPresented == false)

        // 2. 検索語入力中に最後の1枚のウィンドウを閉じてもパネルが維持され、アプリ起動候補が再評価される
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "only-safari",
                pid: 42,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Start Page"
            )
        ]
        var focusRestoredModes: [SwitcherMode] = []
        var searchResultsUpdatedCount = 0
        viewModel.onPanelFocusRestoreNeeded = { focusRestoredModes.append($0) }
        viewModel.onSearchResultsUpdated = { searchResultsUpdatedCount += 1 }

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("s")
        #expect(viewModel.displayedResults.map(\.entry.applicationName) == ["Safari"])
        // 上に Safari ウィンドウがあるため下のアプリ起動候補には Slack のみが出ている
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Slack"])

        let updatesBeforeClose = searchResultsUpdatedCount
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [42])
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.hasOpenWindows == false)
        #expect(viewModel.displayedResults.isEmpty)
        // Safari のウィンドウが閉じたため、検索語 "s" に対するアプリ起動候補へ Safari も再出現する
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["Safari", "Slack"])
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.emptyState == nil)
        #expect(viewModel.launchSectionHeaderTitle == "アプリを起動")
        #expect(searchResultsUpdatedCount > updatesBeforeClose)
        #expect(focusRestoredModes.last == .launcher)

        // 3. 検索語をすべて削除するとウィンドウ0件時の案内状態へ戻る
        viewModel.updateSearchQuery("")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.isEmpty)
        #expect(viewModel.emptyState == .noOpenWindows)

        // 4. 一致するアプリもない検索時は .noMatchingApps となり、Enter・移動・クローズが無視される
        viewModel.updateSearchQuery("zzzz-not-found")
        #expect(viewModel.emptyState == .noMatchingApps)
        viewModel.moveSelection(.down)
        viewModel.confirmSelection()
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isPresented == true)
        #expect(installedAppService.launchedApps.isEmpty)
        #expect(windowService.closedWindows.isEmpty)
    }

    /// セキュア入力等のフォールバック起動時のみ通常スイッチャーで一時アクティブ化フラグが有効化され、終了時にリセットされることを検証する
    @Test("通常スイッチャーの一時アクティブ化フラグが監視サービス要求に連動し終了時にリセットされる")
    @MainActor
    func normalModeTemporaryActivationFlagTracksHotKeyMonitorRequirement() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "win-1",
                pid: 101,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "Sign In"
            ),
            RawWindowCandidate(
                id: "win-2",
                pid: 102,
                bundleIdentifier: "com.apple.TextEdit",
                applicationName: "TextEdit",
                title: "Notes.txt"
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider
        )

        // 通常経路（requiresAppActivationOnPresentation == false）では非アクティブ表示のまま維持する
        hotKeyMonitor.requiresAppActivationOnPresentation = false
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(viewModel.shouldActivateAppForCurrentSession == false)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.shouldActivateAppForCurrentSession == false)

        // フォールバック経路（requiresAppActivationOnPresentation == true）では一時アクティブ化を要求する
        hotKeyMonitor.requiresAppActivationOnPresentation = true
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(viewModel.shouldActivateAppForCurrentSession == true)

        // 確定（修飾キー解放）およびキャンセルのいずれでも終了後にフラグがリセットされる
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.shouldActivateAppForCurrentSession == false)

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.shouldActivateAppForCurrentSession == true)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.shouldActivateAppForCurrentSession == false)
    }

    /// スイッチャー外で多数のウィンドウが開閉された後でも、起動時に閉じ済みキャッシュが整理され、
    /// MRU 最古→最新の逆順参照によって直近アクティブウィンドウのキャッシュが追い出されないことを検証する
    @Test("大量開閉後の生存ウィンドウ保持とMRU逆順読み込みによる直近キャッシュ保護が動作する")
    @MainActor
    func captureSwitcherPrunesClosedWindowsAndPreservesRecentThumbnailsInMRUOrder() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted

        // 1. MockWindowCaptureService で pruneCache 対象・参照順（MRU 最古→最新）を検証する
        let mockCapture = MockWindowCaptureService()
        let staleIDs: [UInt32] = Array(1000..<1120)
        for staleID in staleIDs {
            mockCapture.cachedThumbnails[staleID] = NSImage(size: NSSize(width: 40, height: 30))
        }
        let imgRecent = NSImage(size: NSSize(width: 80, height: 60))
        let imgMiddle = NSImage(size: NSSize(width: 80, height: 60))
        let imgOld = NSImage(size: NSSize(width: 80, height: 60))
        mockCapture.cachedThumbnails[1] = imgRecent
        mockCapture.cachedThumbnails[2] = imgMiddle
        mockCapture.cachedThumbnails[3] = imgOld

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w-recent", cgWindowID: 1, pid: 10, applicationName: "App1", title: "Recent", lastActivatedAt: now),
            RawWindowCandidate(id: "w-middle", cgWindowID: 2, pid: 20, applicationName: "App2", title: "Middle", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w-old", cgWindowID: 3, pid: 30, applicationName: "App3", title: "Old", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        let mockVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: mockCapture,
            normalDisplayStyle: .capture,
            normalPanelPresentationDelay: .zero
        )
        mockVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        // 閉じ済み 120 件が整理され、生存 3 件がすべて維持され、参照順が MRU 最古→最新 [3, 2, 1] となる
        #expect(mockCapture.prunedKeepingWindowIDsHistory == [Set([1, 2, 3])])
        #expect(mockCapture.cachedThumbnails.count == 3)
        #expect(mockCapture.cachedThumbnailLookupOrder == [3, 2, 1])
        #expect(mockVM.thumbnail(for: mockVM.entries[0]) === imgRecent)
        #expect(mockVM.thumbnail(for: mockVM.entries[1]) === imgMiddle)
        #expect(mockVM.thumbnail(for: mockVM.entries[2]) === imgOld)
        mockVM.cancel()

        // 2. 実 WindowCaptureService(maxCacheCount: 3) でも直近アクティブウィンドウが末尾保護され追い出されないことを検証する
        let realCapture = WindowCaptureService(
            screenRecordingPermissionService: screenRecordingService,
            maxCacheCount: 3
        )
        // 先に 1(最新), 2(中間), 3(最古) が逆の順で入っていても、present() により正しい MRU 順に整列される
        realCapture.storeInCache(imgRecent, for: 1)
        realCapture.storeInCache(imgMiddle, for: 2)
        realCapture.storeInCache(imgOld, for: 3)
        #expect(realCapture.cacheOrder == [1, 2, 3])

        let realVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: realCapture,
            normalDisplayStyle: .capture,
            normalPanelPresentationDelay: .zero
        )
        realVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        // present() の逆順読み込みにより cacheOrder が [3, 2, 1]（最古が先頭、最直近が末尾）へ補正される
        #expect(realCapture.cacheOrder == [3, 2, 1])
        realVM.cancel()

        // 新規ウィンドウ 4 が追加されて上限 3 を超えても、追い出されるのは最古の 3 であり直近の 1 は保持される
        let imgNew = NSImage(size: NSSize(width: 80, height: 60))
        realCapture.storeInCache(imgNew, for: 4)
        #expect(realCapture.cacheOrder == [2, 1, 4])
        #expect(realCapture.cachedThumbnail(for: 3) == nil)
        #expect(realCapture.cachedThumbnail(for: 1) === imgRecent)
    }

    /// リスト型・検索ランチャー・権限未許可時は pruneCache を含めキャプチャサービスを呼ばず、
    /// 再取得失敗時にも既存サムネイルが消去されず維持されることを検証する
    @Test("非オプトイン時はpruneCacheも呼ばず再取得失敗時も既存サムネイルを維持する")
    @MainActor
    func nonOptInModesDoNotPruneAndFailedRefreshPreservesExistingThumbnail() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let existingImage = NSImage(size: NSSize(width: 120, height: 80))
        captureService.cachedThumbnails[501] = existingImage
        captureService.cachedThumbnails[999] = NSImage(size: NSSize(width: 40, height: 40))

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 501, pid: 10, applicationName: "App1", title: "Win1", isOnScreen: true, lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 502, pid: 20, applicationName: "App2", title: "Win2", isOnScreen: true, lastActivatedAt: now.addingTimeInterval(-10))
        ]

        // 1. リスト型では pruneCache も含めキャプチャサービスを一切呼ばない
        let listVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list
        )
        listVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(captureService.prunedKeepingWindowIDsHistory.isEmpty)
        #expect(captureService.cachedThumbnailLookupOrder.isEmpty)
        listVM.cancel()

        // 2. キャプチャ設定中でもランチャー起動時および権限未許可時は pruneCache を呼ばない
        let captureVM = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            normalPanelPresentationDelay: .zero
        )
        captureVM.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(captureService.prunedKeepingWindowIDsHistory.isEmpty)
        captureVM.cancel()

        screenRecordingService.stubbedStatus = .denied
        captureVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(captureService.prunedKeepingWindowIDsHistory.isEmpty)
        captureVM.cancel()

        // 3. 権限ありで再キャプチャに失敗（何も通知されない）場合も、既存の 501 サムネイルは維持される
        screenRecordingService.stubbedStatus = .granted
        captureService.captureHandler = { _, _ in
            // 取得失敗を模擬して onCaptured を呼ばず終了する
        }
        captureVM.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Task.yield()
        await Task.yield()
        #expect(captureService.prunedKeepingWindowIDsHistory == [Set([501, 502])])
        #expect(captureVM.thumbnail(for: captureVM.entries[0]) === existingImage)
        #expect(captureVM.thumbnail(for: captureVM.entries[1]) == nil)
    }

    /// Google Chrome のタブ・ウィンドウをすべて閉じて画面外の無名空き殻 CGWindow のみが残っている状態では、
    /// 通常スイッチャーおよび検索ランチャーの双方で Chrome の空ウィンドウが表示されず、ランチャーでは起動候補になることを検証する
    @Test("Chromeの全ウィンドウ閉鎖後は空の表示が残らずランチャーではアプリ起動候補として扱われる")
    @MainActor
    func chromeWithAllWindowsClosedDoesNotShowEmptyGhostInSwitcherOrLauncher() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Google Chrome",
                bundleIdentifier: "com.google.Chrome",
                bundleURL: URL(fileURLWithPath: "/Applications/Google Chrome.app")
            )
        ]

        // Chrome のウィンドウ全閉後に残る無名空き殻 CGWindow と、別アプリの有効ウィンドウ 1 件
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "ax-vscode-1",
                cgWindowID: 101,
                pid: 1465,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Code",
                title: "README.md — Wintch",
                isOnScreen: true
            ),
            RawWindowCandidate(
                id: "cg-377",
                cgWindowID: 377,
                pid: 1109,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: nil,
                cgWindowName: "",
                bounds: WindowBounds(x: 0, y: 38, width: 1920, height: 1042),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            normalDisplayStyle: .capture
        )

        // 1. 通常スイッチャー起動時：Chrome の空表示は含まれず VS Code の 1 件のみ
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.entries.map(\.id) == ["ax-vscode-1"])
        viewModel.cancel()

        // 2. 検索ランチャー起動時：ウィンドウ一覧に Chrome はなく、検索するとアプリ起動候補に Google Chrome が現れる
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["ax-vscode-1"])
        viewModel.updateSearchQuery("chrome")
        #expect(viewModel.entries.isEmpty)
        #expect(viewModel.displayedAppResults.map(\.app.bundleIdentifier) == ["com.google.Chrome"])
        viewModel.cancel()
    }

    /// アイコン型スイッチャーにおける 1 ウィンドウ = 1 アイコン表示、画面幅 85% 折り返しによる 4 方向矢印移動、
    /// Tab / Shift+Tab 移動、クリック確定、Esc キャンセル、修飾キー+Q クローズ、画面収録権限非参照、
    /// およびキャプチャ表示型からアイコン型への切り替え時のキャッシュ破棄を検証する
    @Test("アイコン型で画面収録権限を使わず4方向移動・クローズ・確定・キャプチャキャッシュ破棄が動作する")
    @MainActor
    func iconStyleFourWayNavigationCloseWindowAndZeroScreenRecordingAccess() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()

        let now = Date()
        // 同一アプリの複数ウィンドウを含む 5 件の有効ウィンドウ
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 401, pid: 10, applicationName: "Safari", title: "Tab 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 402, pid: 10, applicationName: "Safari", title: "Tab 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", cgWindowID: 403, pid: 20, applicationName: "Finder", title: "Desktop", lastActivatedAt: now.addingTimeInterval(-20)),
            RawWindowCandidate(id: "w4", cgWindowID: 404, pid: 30, applicationName: "Code", title: "Wintch", lastActivatedAt: now.addingTimeInterval(-30)),
            RawWindowCandidate(id: "w5", cgWindowID: 405, pid: 40, applicationName: "Notes", title: "Ideas", lastActivatedAt: now.addingTimeInterval(-40))
        ]

        // 先にキャプチャ表示型でサムネイルを保持した状態からアイコン型へ切り替えた際、即座にキャッシュが破棄されることを確認する
        screenRecordingService.stubbedStatus = .granted
        captureService.cachedThumbnails[401] = NSImage(size: NSSize(width: 80, height: 60))

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            normalPanelPresentationDelay: .zero
        )
        // 600pt 幅画面: アイコン型（タイル幅 136pt・間隔 12pt・余白 24pt）では 3 列（1 行目: [0, 1, 2]、2 行目: [3, 4]）に折り返される
        viewModel.updateAvailableScreenSize(CGSize(width: 600, height: 800))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.capturedThumbnails[401] != nil)
        viewModel.cancel()

        // キャプチャ表示型 -> アイコン型へ変更するとキャプチャキャッシュが全破棄される
        let statusCallsBeforeIcon = screenRecordingService.currentStatusCallCount
        let captureCallsBeforeIcon = captureService.capturedRequestWindowIDs.count
        viewModel.updateNormalDisplayStyle(.icon)
        #expect(viewModel.normalDisplayStyle == .icon)
        #expect(viewModel.capturedThumbnails.isEmpty)
        #expect(captureService.clearCacheCallCount == 1)

        // アイコン型で起動: 同一アプリの複数ウィンドウも集約せず 5 件すべて並び、初期選択は 2 番目（index 1）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .normal)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3", "w4", "w5"])
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.gridColumnCount == 3)
        // 画面収録権限の確認・キャプチャ要求・キャッシュpruneは一切実行されない
        #expect(screenRecordingService.currentStatusCallCount == statusCallsBeforeIcon)
        #expect(captureService.capturedRequestWindowIDs.count == captureCallsBeforeIcon)
        #expect(viewModel.capturedThumbnails.isEmpty)

        // 3 列 × 5 件グリッドでの上下左右矢印移動（index 1 -> 下:4 -> 上:1 -> 右:2 -> 下:4(最終行末尾丸め) -> 左:3）
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 4)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .up))
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .right))
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 4)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .left))
        #expect(viewModel.selectedIndex == 3)

        // Tab / Shift + Tab による前後移動
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 4)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 3)

        // 修飾キー + Q で index 3 (w4) を閉じ、続いてさらに2件閉じて残り 2 件になると gridColumnCount も 2 列へ再計算される
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [30])
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3", "w5"])
        #expect(viewModel.gridColumnCount == 3)

        await viewModel.closeSelectedWindow() // index 3 (w5) を閉じる -> 残り 3 件
        viewModel.moveSelection(.left) // index 2 -> 1 (w2: Safari 2枚のうち1枚)
        await viewModel.closeSelectedWindow() // w2 を単体クローズ -> 残り 2 件 (w1, w3)
        #expect(windowService.closedWindows.map(\.id) == ["w2"])
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])
        #expect(viewModel.gridColumnCount == 2)

        // タイルクリック（selectAndActivate）で直接確定・アクティブ化できる
        viewModel.selectAndActivate(at: 0)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w1"])

        // 再起動して Esc キャンセルするとアクティブ化せず閉じる
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w1"])
    }

    /// 検索ランチャーのキャプチャ表示型において、キャッシュ即時反映・非同期更新・検索絞り込み・
    /// アプリ起動候補併用・修飾キー+Q クローズ（キャッシュ無効化および 0 件時パネル維持）が動作することを検証する
    @Test("検索ランチャーのキャプチャ表示型でキャッシュ即時反映・非同期更新・検索・クローズが動作する")
    @MainActor
    func launcherCaptureStyleImmediateCacheAsyncRefreshSearchAndClose() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 501,
                pid: 10,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Swift Docs",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 502,
                pid: 20,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Visual Studio Code",
                title: "Wintch",
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(
                id: "/Applications/Notes.app",
                displayName: "メモ",
                alternateName: "Notes",
                bundleIdentifier: "com.apple.Notes",
                bundleURL: URL(fileURLWithPath: "/Applications/Notes.app")
            )
        ]

        let cachedImage = NSImage(size: NSSize(width: 80, height: 50))
        let freshImage = NSImage(size: NSSize(width: 160, height: 100))
        captureService.cachedThumbnails[501] = cachedImage
        captureService.stubbedAsyncThumbnails[502] = freshImage

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture
        )

        // 通常スイッチャー（リスト型）起動時は画面収録権限チェックもキャプチャも一切行われない
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(viewModel.capturedThumbnails.isEmpty)
        viewModel.cancel()

        // 検索ランチャー（キャプチャ表示型）起動直後はキャッシュ済みサムネイル（501）を即時反映する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isCaptureActiveForCurrentMode == true)
        #expect(viewModel.isScreenRecordingGranted == true)
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.capturedThumbnails[501] === cachedImage)
        #expect(screenRecordingService.currentStatusCallCount == 1)

        // バックグラウンド非同期タスク完了で未キャッシュの 502 サムネイルが差し込まれる
        try? await Task.sleep(for: .milliseconds(30))
        #expect(captureService.capturedRequestWindowIDs.count == 1)
        #expect(viewModel.capturedThumbnails[502] === freshImage)

        // ファジー検索で絞り込んでもサムネイル保持は維持され、アプリ起動候補とも共存する
        viewModel.updateSearchQuery("Wintch")
        #expect(viewModel.displayedResults.map(\.entry.id) == ["w2"])
        #expect(viewModel.thumbnail(for: viewModel.displayedResults[0].entry) === freshImage)

        // ランチャー内で修飾キー + Q により選択中ウィンドウ（w2）を閉じるとキャッシュが無効化され、パネルは開いたまま維持される
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [20])
        #expect(captureService.invalidatedWindowIDs.contains(502))
        #expect(viewModel.capturedThumbnails[502] == nil)
        #expect(viewModel.capturedThumbnails[501] === cachedImage)
        #expect(viewModel.mode == .launcher)

        // 検索語をクリアして残った最後のウィンドウ（w1）も閉じると、ランチャーは閉じずにウィンドウ 0 件状態へ遷移する
        viewModel.updateSearchQuery("")
        #expect(viewModel.displayedResults.map(\.entry.id) == ["w1"])
        await viewModel.closeSelectedWindow()
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.hasOpenWindows == false)
        #expect(viewModel.emptyState == .noOpenWindows)
        #expect(viewModel.capturedThumbnails.isEmpty)

        // そのままアプリ名を検索してアプリ起動候補から起動できる
        viewModel.updateSearchQuery("Notes")
        #expect(viewModel.displayedAppResults.map(\.app.bundleIdentifier) == ["com.apple.Notes"])
        viewModel.confirmSelection()
        #expect(viewModel.mode == .inactive)
        #expect(installedAppService.launchedApps.map(\.bundleIdentifier) == ["com.apple.Notes"])
    }

    /// 検索ランチャーのキャプチャ表示型で画面収録権限が未許可または取得中に失効した場合に、
    /// バナー表示フラグが切り替わり、安全に検索・切り替え・アプリ起動を継続できることを検証する
    @Test("検索ランチャーのキャプチャ表示型で権限未許可および取得中失効時に安全にフォールバックする")
    @MainActor
    func launcherCaptureStyleHandlesDeniedAndRevokedScreenRecordingPermission() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()

        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 601,
                pid: 10,
                applicationName: "Safari",
                title: "Home",
                lastActivatedAt: Date()
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture
        )

        // 1. 権限未許可状態で起動するとバナー状態となりキャプチャ処理は一切呼ばれない
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isScreenRecordingGranted == false)
        #expect(viewModel.capturedThumbnails.isEmpty)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        // プレースホルダーのまま確定・切り替えは正常に実行できる
        viewModel.confirmSelection()
        #expect(windowService.activatedWindows.map(\.id) == ["w1"])

        // 2. 権限許可状態で起動した後、非同期キャプチャ中に権限が失効した場合もランチャー表示中にバナーへ切り替わる
        screenRecordingService.stubbedStatus = .granted
        captureService.cachedThumbnails[601] = NSImage(size: NSSize(width: 80, height: 50))
        captureService.captureHandler = { _, _ in
            screenRecordingService.markAccessRevoked()
        }
        var resizeNotificationCount = 0
        viewModel.onSearchResultsUpdated = { resizeNotificationCount += 1 }

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.isScreenRecordingGranted == true)
        #expect(viewModel.capturedThumbnails[601] != nil)

        try? await Task.sleep(for: .milliseconds(30))
        #expect(viewModel.isScreenRecordingGranted == false)
        #expect(viewModel.capturedThumbnails.isEmpty)
        #expect(resizeNotificationCount >= 1)
        viewModel.cancel()
    }

    /// 検索ランチャーがリスト型のときは、通常スイッチャーがキャプチャ表示型であっても
    /// ランチャー起動時に画面収録権限の確認・キャプチャ取得を行わないことを検証する
    @Test("ランチャーがリスト型のときは通常側がキャプチャ表示型でもランチャー起動で画面収録権限を参照しない")
    @MainActor
    func launcherListStyleDoesNotTouchScreenRecordingWhenNormalIsCapture() {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 701,
                pid: 10,
                applicationName: "Finder",
                title: "Desktop",
                lastActivatedAt: Date()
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
            normalDisplayStyle: .capture,
            launcherDisplayStyle: .list
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isCaptureActiveForCurrentMode == false)
        #expect(viewModel.isScreenRecordingGranted == true)
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        viewModel.cancel()
    }

    /// 通常スイッチャーでグルーピング ON（デフォルト）時、アプリ単位の並び替え・MRU 2 番目ウィンドウの初期選択・
    /// セクション付きグリッド 4 方向移動・修飾キー+Q によるクローズ後のグループ再構成が正しく動作することを検証する
    @Test("通常スイッチャーのアプリグルーピングで MRU 2 番目初期選択・セクション移動・クローズ後再構築が動作する")
    @MainActor
    func normalSwitcherAppGroupingInitialSelectionSectionNavigationAndClose() async {
        let windowService = MockWindowService()
        let now = Date()
        // MRU 順: chrome-1(0), term-1(1), chrome-2(2), finder-1(3)
        // グルーピング後: [Chrome: chrome-1(0), chrome-2(1)], [Terminal: term-1(2)], [Finder: finder-1(3)]
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "chrome-1",
                cgWindowID: 801,
                pid: 10,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "PR #49",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "term-1",
                cgWindowID: 802,
                pid: 20,
                bundleIdentifier: "com.apple.Terminal",
                applicationName: "Terminal",
                title: "zsh",
                lastActivatedAt: now.addingTimeInterval(-5)
            ),
            RawWindowCandidate(
                id: "chrome-2",
                cgWindowID: 803,
                pid: 10,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "Docs",
                lastActivatedAt: now.addingTimeInterval(-10)
            ),
            RawWindowCandidate(
                id: "finder-1",
                cgWindowID: 804,
                pid: 30,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                lastActivatedAt: now.addingTimeInterval(-20)
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .icon
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        // デフォルトでグルーピング ON、グループ順は Chrome -> Terminal -> Finder
        #expect(viewModel.isNormalSwitcherGroupedByApp == true)
        #expect(viewModel.isGroupingActiveForCurrentMode == true)
        #expect(viewModel.displayedGroups.map(\.applicationName) == ["Google Chrome", "Terminal", "Finder"])
        #expect(viewModel.entries.map(\.id) == ["chrome-1", "chrome-2", "term-1", "finder-1"])
        // 初期選択は表示上 2 番目（chrome-2）ではなく MRU 2 番目の term-1（インデックス 2）
        #expect(viewModel.selectedIndex == 2)
        // アイコン型はグルーピング ON でも複数列グリッドを維持する（4 件・1440pt 幅 → 4 列）
        #expect(viewModel.usesGridLayoutForCurrentMode == true)
        #expect(viewModel.gridColumnCount == 4)

        // 1 行 4 列グリッドの移動: term-1(2) -> 上(1行時は前移動): chrome-2(1) -> 上: chrome-1(0) -> 右: chrome-2(1) -> 下(次移動): term-1(2) -> 下: finder-1(3)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .up))
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .up))
        #expect(viewModel.selectedIndex == 0)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .right))
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 3)

        // 単一ウィンドウの Finder(3) を閉じるとアプリ終了され Finder グループごと除去・列数も 3 列へ再計算される
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [30])
        #expect(viewModel.displayedGroups.map(\.applicationName) == ["Google Chrome", "Terminal"])
        #expect(viewModel.entries.map(\.id) == ["chrome-1", "chrome-2", "term-1"])
        #expect(viewModel.gridColumnCount == 3)
        #expect(viewModel.selectedIndex == 2)

        // 複数ウィンドウの Chrome から chrome-2(1) のみを閉じると Chrome グループは 1 件残り（背面枠対象外へ遷移）、列数も 2 列へ更新される
        viewModel.moveSelection(.left)
        #expect(viewModel.selectedIndex == 1)
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["chrome-2"])
        #expect(viewModel.displayedGroups.map(\.applicationName) == ["Google Chrome", "Terminal"])
        #expect(viewModel.displayedGroups[0].results.map(\.id) == ["chrome-1"])
        #expect(viewModel.gridColumnCount == 2)
        #expect(viewModel.selectedIndex == 1)

        // そのまま修飾キー解放で term-1 がアクティブ化される
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == false)
        #expect(windowService.activatedWindows.map(\.id) == ["term-1"])
    }

    /// グルーピング ON のキャプチャ表示型で複数行グリッド（5 列）が形成され、上下左右の 4 方向矢印移動が機能することを検証する
    @Test("グルーピング ON のキャプチャ表示型で複数行グリッドの 4 方向矢印移動が正しく動作する")
    @MainActor
    func groupedCaptureGridSupportsFourWayArrowNavigation() {
        let windowService = MockWindowService()
        let now = Date()
        // 7 件（Chrome 3 件 + Terminal 2 件 + Finder 2 件）→ 5 列 × 2 行
        // Row 0: [chrome-1(0), chrome-2(1), chrome-3(2), term-1(3), term-2(4)]
        // Row 1: [finder-1(5), finder-2(6)]
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "chrome-1", cgWindowID: 901, pid: 10, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "C1", lastActivatedAt: now),
            RawWindowCandidate(id: "term-1", cgWindowID: 902, pid: 20, bundleIdentifier: "com.apple.Terminal", applicationName: "Terminal", title: "T1", lastActivatedAt: now.addingTimeInterval(-5)),
            RawWindowCandidate(id: "chrome-2", cgWindowID: 903, pid: 10, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "C2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "chrome-3", cgWindowID: 904, pid: 10, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "C3", lastActivatedAt: now.addingTimeInterval(-15)),
            RawWindowCandidate(id: "finder-1", cgWindowID: 905, pid: 30, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F1", lastActivatedAt: now.addingTimeInterval(-20)),
            RawWindowCandidate(id: "term-2", cgWindowID: 906, pid: 20, bundleIdentifier: "com.apple.Terminal", applicationName: "Terminal", title: "T2", lastActivatedAt: now.addingTimeInterval(-25)),
            RawWindowCandidate(id: "finder-2", cgWindowID: 907, pid: 30, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "F2", lastActivatedAt: now.addingTimeInterval(-30))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: true
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1920, height: 1080))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        #expect(viewModel.usesGridLayoutForCurrentMode == true)
        #expect(viewModel.gridColumnCount == 5)
        #expect(viewModel.panelVerticalPlacement == .centered)
        // MRU 2 番目の term-1（インデックス 3）が初期選択される
        #expect(viewModel.selectedIndex == 3)

        // インデックス 3（Row 0 Col 3）から下移動すると Row 1 末尾（インデックス 6）へ丸められる
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 6)

        // インデックス 6（Row 1 Col 1）から上移動すると Row 0 Col 1（インデックス 1）へ移動する
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .up))
        #expect(viewModel.selectedIndex == 1)

        // インデックス 1 から下移動すると Row 1 Col 1（インデックス 6）へ戻る
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 6)

        // 左移動で Row 1 Col 0（インデックス 5）へ移動する
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .left))
        #expect(viewModel.selectedIndex == 5)
    }

    /// 検索ランチャーでグルーピング ON（デフォルト）時、未入力・検索中ともにアプリ単位でグルーピングされ、
    /// アプリ起動候補への連続移動および表示中のグルーピング ON/OFF 切り替えが破綻なく動作することを検証する
    @Test("検索ランチャーで未入力・検索中ともにグルーピングされアプリ起動候補への連続移動とリアルタイム切替が動作する")
    @MainActor
    func launcherAppGroupingDuringSearchLaunchNavigationAndLiveToggle() async {
        let windowService = MockWindowService()
        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "code-1",
                cgWindowID: 901,
                pid: 10,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Visual Studio Code",
                title: "Alpha.swift",
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "safari-1",
                cgWindowID: 902,
                pid: 20,
                bundleIdentifier: "com.apple.Safari",
                applicationName: "Safari",
                title: "Alpha Docs",
                lastActivatedAt: now.addingTimeInterval(-10)
            ),
            RawWindowCandidate(
                id: "code-2",
                cgWindowID: 903,
                pid: 10,
                bundleIdentifier: "com.microsoft.VSCode",
                applicationName: "Visual Studio Code",
                title: "AlphaTests.swift",
                lastActivatedAt: now.addingTimeInterval(-20)
            )
        ]

        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                id: "/Applications/AlphaTool.app",
                displayName: "AlphaTool",
                bundleIdentifier: "com.example.alphatool",
                bundleURL: URL(fileURLWithPath: "/Applications/AlphaTool.app")
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            installedAppService: installedAppService
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        // 未入力時はグルーピングされて先頭（index 0）を初期選択
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isLauncherGroupedByApp == true)
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.displayedGroups.map(\.applicationName) == ["Visual Studio Code", "Safari"])
        #expect(viewModel.entries.map(\.id) == ["code-1", "code-2", "safari-1"])

        // 検索入力中もアプリ単位でグルーピングされ、下部にアプリ起動候補が表示される
        viewModel.updateSearchQuery("Alpha")
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.displayedGroups.count == 2)
        #expect(viewModel.entries.count == 3)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["AlphaTool"])

        // ウィンドウ候補 3 件を貫通してアプリ起動候補（インデックス 3）へ移動できる
        viewModel.moveSelection(.down) // 1
        viewModel.moveSelection(.down) // 2 (safari-1)
        #expect(viewModel.selectedIndex == 2)

        // 表示中にグルーピングを OFF にすると safari-1 を選択維持したままフラット表示へ切り替わる
        viewModel.updateLauncherGrouping(false)
        #expect(viewModel.displayedGroups.isEmpty)
        #expect(viewModel.displayedResults[viewModel.selectedIndex].id == "safari-1")

        // 再び ON に戻しても safari-1 を維持し、そのまま下移動でアプリ起動候補へ到達・起動できる
        viewModel.updateLauncherGrouping(true)
        #expect(viewModel.displayedGroups.count == 2)
        #expect(viewModel.displayedResults[viewModel.selectedIndex].id == "safari-1")

        // safari-1（最後の 1 枚）を閉じると Safari グループが消え、VSCode の 2 件 + アプリ起動候補 1 件になる
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [20])
        #expect(viewModel.displayedGroups.map(\.applicationName) == ["Visual Studio Code"])
        #expect(viewModel.entries.map(\.id) == ["code-1", "code-2"])
        #expect(viewModel.selectedIndex == 2)

        // インデックス 2 はアプリ起動候補 AlphaTool なので Enter で起動される
        viewModel.confirmSelection()
        #expect(installedAppService.launchedApps.map(\.displayName) == ["AlphaTool"])
        #expect(viewModel.isPresented == false)
    }

    /// ウィンドウ／アプリ終了処理中に closingWindowID が対象ウィンドウ ID を追跡し、
    /// 完了・失敗・カーソル移動・キャンセル後再起動の各ケースで正しく更新・解除されることを検証する
    @Test("ウィンドウ終了処理中に対象ウィンドウ ID を追跡し完了・失敗・再起動時に安全に解除する")
    @MainActor
    func closingWindowIDLifecycleAcrossCloseTerminateAndReopen() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "AppA", title: "Window 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "AppA", title: "Window 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, applicationName: "AppB", title: "Only Window", lastActivatedAt: now.addingTimeInterval(-20))
        ]

        var closeContinuation: CheckedContinuation<Bool, Never>?
        windowService.closeWindowHandler = { _ in
            await withCheckedContinuation { continuation in
                closeContinuation = continuation
            }
        }
        var terminateContinuation: CheckedContinuation<Bool, Never>?
        windowService.terminateHandler = { _ in
            await withCheckedContinuation { continuation in
                terminateContinuation = continuation
            }
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false
        )

        // 1. 単一ウィンドウクローズ待機中: 対象 ID (w2) が処理中となり、カーソルを移動しても対象 ID を維持する
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.closingWindowID == nil)
        #expect(viewModel.isClosingWindow == false)

        let closeTask = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await Task.yield()

        #expect(viewModel.closingWindowID == "w2")
        #expect(viewModel.isClosingWindow == true)
        #expect(viewModel.isClosingWindow(id: "w2") == true)
        #expect(viewModel.isClosingWindow(id: "w1") == false)

        // 待機中に選択カーソルを動かしても、処理中対象は実際に閉じている w2 のまま変わらない
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(viewModel.isClosingWindow(id: "w2") == true)
        #expect(viewModel.isClosingWindow(id: "w3") == false)

        // クローズ成功後は closingWindowID が解除され、w2 が一覧から除外される
        closeContinuation?.resume(returning: true)
        await closeTask.value
        #expect(viewModel.closingWindowID == nil)
        #expect(viewModel.isClosingWindow == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])

        // 2. アプリ終了待機中（最後の 1 枚 w3）かつ失敗（確認ダイアログ残存）時は解除されて項目を維持する
        #expect(viewModel.selectedIndex == 1) // w3
        let terminateTask = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await Task.yield()

        #expect(viewModel.closingWindowID == "w3")
        #expect(viewModel.isClosingWindow(id: "w3") == true)

        terminateContinuation?.resume(returning: false)
        await terminateTask.value
        #expect(viewModel.closingWindowID == nil)
        #expect(viewModel.isClosingWindow == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])

        // 3. クローズ待機中にキャンセルして別セッションを開き直した場合、即座に解除され旧完了が新セッションを壊さない
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])

        var firstSessionContinuation: CheckedContinuation<Bool, Never>?
        var secondSessionContinuation: CheckedContinuation<Bool, Never>?
        windowService.closeWindowHandler = { entry in
            await withCheckedContinuation { continuation in
                if entry.id == "w1" {
                    firstSessionContinuation = continuation
                } else {
                    secondSessionContinuation = continuation
                }
            }
        }

        let staleCloseTask = Task { @MainActor in
            await viewModel.closeSelectedWindow() // w1
        }
        await Task.yield()
        #expect(viewModel.closingWindowID == "w1")

        // キャンセル時点で処理中状態は即時クリアされる
        viewModel.cancel()
        #expect(viewModel.closingWindowID == nil)
        #expect(viewModel.isClosingWindow == false)

        // 新セッションで即座に w2 のクローズを開始できる
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.moveSelection(.down) // w2
        let newSessionCloseTask = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await Task.yield()
        #expect(viewModel.closingWindowID == "w2")

        // 旧セッションの完了が返っても、新セッションの closingWindowID ("w2") や一覧は維持される
        firstSessionContinuation?.resume(returning: true)
        await staleCloseTask.value
        #expect(viewModel.closingWindowID == "w2")
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])

        // 新セッションの完了で正常に解除・除外される
        secondSessionContinuation?.resume(returning: true)
        await newSessionCloseTask.value
        #expect(viewModel.closingWindowID == nil)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])
    }

    /// 終了に時間がかかるウィンドウ／アプリに対して、スピナー表示を維持したまま
    /// OS 通知およびフォールバック生存確認でリアルタイムに一覧除外・キャッシュ破棄されることを検証する
    @Test("遅延完了時に OS 通知およびフォールバック生存確認でリアルタイムに一覧除外・スピナー解除される")
    @MainActor
    func delayedCloseAndTerminateCompleteViaLifecycleEventAndFallbackPolling() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let captureService = MockWindowCaptureService()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 101, pid: 10, applicationName: "HeavyApp", title: "Doc 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 102, pid: 10, applicationName: "HeavyApp", title: "Doc 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", cgWindowID: 201, pid: 20, applicationName: "ElectronApp", title: "Tab A", lastActivatedAt: now.addingTimeInterval(-20)),
            RawWindowCandidate(id: "w4", cgWindowID: 202, pid: 20, applicationName: "ElectronApp", title: "Tab B", lastActivatedAt: now.addingTimeInterval(-30)),
            RawWindowCandidate(id: "w5", cgWindowID: 301, pid: 30, applicationName: "SlowQuitApp", title: "Main", lastActivatedAt: now.addingTimeInterval(-40))
        ]
        captureService.cachedThumbnails = [
            101: NSImage(size: NSSize(width: 20, height: 12)),
            102: NSImage(size: NSSize(width: 20, height: 12)),
            201: NSImage(size: NSSize(width: 20, height: 12)),
            301: NSImage(size: NSSize(width: 20, height: 12))
        ]
        windowService.closeWindowDefaultRequestResult = .requested()
        windowService.terminateDefaultRequestResult = .requested()
        windowService.aliveWindowIDs = ["w1", "w2", "w3", "w4", "w5"]
        windowService.runningApplicationPIDs = [10, 20, 30]

        var resizeCount = 0
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            closeLoadingTimeout: .seconds(30),
            closePollInterval: .milliseconds(20),
            postTimeoutPollInterval: .milliseconds(40)
        )
        viewModel.onSearchResultsUpdated = { resizeCount += 1 }

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1) // w2

        // 1. 単一ウィンドウクローズが .requested を返してもスピナーと一覧項目を維持し、OS 通知到着で即時除外される
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w2") == true)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3", "w4", "w5"])

        try? await Task.sleep(for: .milliseconds(50))
        // まだ閉じ切っていない間はスピナーが消えない
        #expect(viewModel.isClosingWindow(id: "w2") == true)

        windowService.simulateWindowClosed(windowID: "w2", cgWindowID: 102, pid: 10)
        #expect(viewModel.isClosingWindow(id: "w2") == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3", "w4", "w5"])
        #expect(captureService.invalidatedWindowIDs.contains(102))
        #expect(viewModel.capturedThumbnails[102] == nil)
        #expect(resizeCount == 1)

        // 2. OS 通知が発火しないウィンドウ（w3）でもフォールバック生存確認（isWindowAlive == false）で自動除外される
        #expect(viewModel.selectedIndex == 1) // w3
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w3") == true)

        windowService.aliveWindowIDs?.remove("w3")
        for _ in 0..<100 where viewModel.entries.contains(where: { $0.id == "w3" }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.isClosingWindow(id: "w3") == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w4", "w5"])
        #expect(captureService.invalidatedWindowIDs.contains(201))

        // 3. 1 枚のみのアプリ（w5, pid: 30）は terminate 後にフォールバック生存確認（isApplicationRunning == false）で自動除外される
        viewModel.moveSelection(.down) // w5 (index 2)
        #expect(viewModel.entries[viewModel.selectedIndex].id == "w5")
        await viewModel.closeSelectedWindow()
        #expect(windowService.terminatedPIDs == [30])
        #expect(viewModel.isClosingWindow(id: "w5") == true)

        windowService.runningApplicationPIDs?.remove(30)
        for _ in 0..<100 where viewModel.entries.contains(where: { $0.id == "w5" }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.isClosingWindow(id: "w5") == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w4"])
        #expect(captureService.invalidatedWindowIDs.contains(301))

        viewModel.cancel()
    }

    /// 複数ウィンドウを連続して Q で閉じられること、重複 Q が無視されること、
    /// および他項目を選択中に別項目が遅延完了しても選択カーソルがずれないことを検証する
    @Test("複数ウィンドウを同時追跡しつつカーソル移動でき、別項目の遅延除外でも選択項目へ追従する")
    @MainActor
    func multipleConcurrentClosesAndSelectionCursorTracking() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, bundleIdentifier: "com.example.a", applicationName: "AppA", title: "Win 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, bundleIdentifier: "com.example.a", applicationName: "AppA", title: "Win 2", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, bundleIdentifier: "com.example.b", applicationName: "AppB", title: "Win 3", lastActivatedAt: now.addingTimeInterval(-20))
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(displayName: "AlphaTool", bundleIdentifier: "com.example.alpha", bundleURL: URL(fileURLWithPath: "/Applications/AlphaTool.app")),
            LaunchableApp(displayName: "BetaApp", bundleIdentifier: "com.example.beta", bundleURL: URL(fileURLWithPath: "/Applications/BetaApp.app"))
        ]
        windowService.closeWindowDefaultRequestResult = .requested()
        windowService.terminateDefaultRequestResult = .requested()
        windowService.aliveWindowIDs = ["w1", "w2", "w3"]
        windowService.runningApplicationPIDs = [10, 20]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false,
            closeLoadingTimeout: .seconds(30),
            closePollInterval: .milliseconds(30),
            postTimeoutPollInterval: .milliseconds(60)
        )

        // 1. 通常スイッチャーで w2 と w1 を連続して終了待ちにしつつ、w3 へ移動してカーソル維持を検証する
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1) // w2
        await viewModel.closeSelectedWindow()
        #expect(viewModel.closingWindowIDs == ["w2"])

        // 処理中の w2 へ重複 Q しても多重実行されない
        await viewModel.closeSelectedWindow()
        #expect(windowService.closedWindows.map(\.id) == ["w2"])

        // w1 へ移動して続けて Q を押すと複数同時に追跡される
        viewModel.moveSelection(.up) // w1 (index 0)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.closingWindowIDs == ["w1", "w2"])
        #expect(viewModel.isClosingWindow(id: "w1") == true)
        #expect(viewModel.isClosingWindow(id: "w2") == true)
        #expect(viewModel.isClosingWindow(id: "w3") == false)

        // w3（index 2）へ移動している間に w1 が遅延完了しても、カーソルは w3（新 index 1）に追従する
        viewModel.moveSelection(.down) // w2 (index 1)
        viewModel.moveSelection(.down) // w3 (index 2)
        #expect(viewModel.entries[viewModel.selectedIndex].id == "w3")

        windowService.simulateWindowClosed(windowID: "w1", pid: 10)
        #expect(viewModel.entries.map(\.id) == ["w2", "w3"])
        #expect(viewModel.entries[viewModel.selectedIndex].id == "w3")
        #expect(viewModel.selectedIndex == 1)
        #expect(viewModel.closingWindowIDs == ["w2"])

        // さらに w2 が遅延完了してもカーソルは w3（新 index 0）に追従する
        windowService.simulateWindowClosed(windowID: "w2", pid: 10)
        #expect(viewModel.entries.map(\.id) == ["w3"])
        #expect(viewModel.entries[viewModel.selectedIndex].id == "w3")
        #expect(viewModel.selectedIndex == 0)
        #expect(viewModel.closingWindowIDs.isEmpty)
        viewModel.cancel()

        // 2. ランチャーでアプリ起動候補を選択中に上部のウィンドウが遅延完了しても、アプリ起動候補の選択がずれない
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("a")
        // ウィンドウ候補: AppA(w1, w2), AppB(w3) のうち "a" に一致するのは AppA(w1, w2) と AppB(w3)
        // アプリ起動候補: AlphaTool, BetaApp
        let windowCountBefore = viewModel.displayedResults.count
        #expect(windowCountBefore >= 2)
        #expect(viewModel.displayedAppResults.count == 2)

        // 先頭ウィンドウ（w1）を終了待ちにして、アプリ起動候補 2 件目（BetaApp）へ移動する
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w1") == true)
        let targetAppID = viewModel.displayedAppResults[1].id
        for _ in 0..<(windowCountBefore + 1) {
            viewModel.moveSelection(.down)
        }
        #expect(viewModel.selectedIndex == windowCountBefore + 1)

        // w1 が遅延完了で消えてウィンドウ件数が 1 減っても、選択対象は引き続き BetaApp に追従する
        windowService.simulateWindowClosed(windowID: "w1", pid: 10)
        let expectedAppIndex = viewModel.displayedAppResults.firstIndex(where: { $0.id == targetAppID })
        #expect(expectedAppIndex != nil)
        #expect(viewModel.selectedIndex == viewModel.displayedResults.count + (expectedAppIndex ?? 0))
        viewModel.cancel()
    }

    /// ローディング上限時間を経過するとスピナーのみ解除されて一覧に残り、
    /// その後パネルを開いたまま対象が閉じた場合に自動で一覧から除外されることを検証する
    @Test("ローディング上限経過でスピナーのみ解除して残存させ、その後の遅延完了で一覧から自動除外する")
    @MainActor
    func spinnerTimeoutPreservesEntryAndContinuesRealtimeMonitoring() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Editor", title: "Unsaved.txt", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "Editor", title: "Saved.txt", lastActivatedAt: now.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", pid: 20, applicationName: "Viewer", title: "Doc", lastActivatedAt: now.addingTimeInterval(-20))
        ]
        windowService.closeWindowDefaultRequestResult = .requested()
        windowService.aliveWindowIDs = ["w1", "w2", "w3"]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            isNormalSwitcherGroupedByApp: false,
            closeLoadingTimeout: .milliseconds(60),
            closePollInterval: .milliseconds(20),
            postTimeoutPollInterval: .milliseconds(35)
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1) // w2

        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w2") == true)

        // 上限時間（60ms）を超過しても対象が生存中ならスピナーのみ解除され、誤除外されない
        for _ in 0..<100 where viewModel.isClosingWindow(id: "w2") {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.isClosingWindow(id: "w2") == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2", "w3"])

        // 1. スピナー解除後もパネル表示中であれば、OS 通知による遅延完了で一覧から自動除外される
        windowService.simulateWindowClosed(windowID: "w2", pid: 10)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])

        // 2. OS 通知が飛ばないケースでも、タイムアウト後の低頻度監視で遅延完了を拾って除外する
        viewModel.moveSelection(.up) // w1 (index 0)
        // w1 は pid 10 の残り 1 枚なので terminate 扱いになる
        windowService.terminateDefaultRequestResult = .requested()
        windowService.runningApplicationPIDs = [10, 20]
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w1") == true)

        for _ in 0..<100 where viewModel.isClosingWindow(id: "w1") {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.isClosingWindow(id: "w1") == false)
        #expect(viewModel.entries.map(\.id) == ["w1", "w3"])

        // 後からアプリが実際に終了すると、パネルを閉じ直さずに自動除外される
        windowService.runningApplicationPIDs?.remove(10)
        for _ in 0..<100 where viewModel.entries.contains(where: { $0.id == "w1" }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.entries.map(\.id) == ["w3"])

        viewModel.cancel()
    }

    /// フォーカス保護が別スペース一時遷移を伴い得る終了要求送出中のみに限定され、
    /// 終了待ち（モニタリング）中やアプリ終了時はパネル外クリック（.resignedActive）で確認ダイアログ側へ移れることを検証する
    @Test("終了要求送出中のみ resignedActive を抑止し、終了待ちモニタリング中はパネル外クリックを妨げない")
    @MainActor
    func focusProtectionIsLimitedToWindowCloseRequestPhase() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "Editor", title: "Doc 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "Editor", title: "Doc 2", lastActivatedAt: now.addingTimeInterval(-10))
        ]
        windowService.aliveWindowIDs = ["w1", "w2"]

        var requestContinuation: CheckedContinuation<WindowCloseRequestResult, Never>?
        windowService.requestCloseWindowHandler = { _ in
            await withCheckedContinuation { continuation in
                requestContinuation = continuation
            }
        }

        var restoredModes: [SwitcherMode] = []
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            isLauncherGroupedByApp: false,
            closeLoadingTimeout: .seconds(30),
            closePollInterval: .milliseconds(30),
            postTimeoutPollInterval: .milliseconds(60)
        )
        viewModel.onPanelFocusRestoreNeeded = { mode in
            restoredModes.append(mode)
        }

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        let requestTask = Task { @MainActor in
            await viewModel.closeSelectedWindow()
        }
        await Task.yield()

        // 1. 要求送出中（別スペース一時遷移中）は .resignedActive でパネルを閉じない
        viewModel.cancel(reason: .resignedActive)
        #expect(viewModel.isPresented == true)

        // 要求送出が完了し、別スペース遷移が発生していた場合はフォーカスを復元してモニタリングへ移行する
        requestContinuation?.resume(returning: .requested(didSwitchSpace: true))
        await requestTask.value
        #expect(restoredModes == [.launcher])
        #expect(viewModel.isClosingWindow(id: "w1") == true)

        // 2. 終了待ち（モニタリング）中に確認ダイアログ等をクリック（.resignedActive）した場合はブロックせずパネルを閉じる
        viewModel.cancel(reason: .resignedActive)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.closingWindowIDs.isEmpty)
    }

    /// 別スペース遷移を伴うクローズ要求が失敗（.failed）した場合は一覧から誤除外せずスピナーのみ解除しつつフォーカスを回復し、
    /// 要求送出中に OS 通知で先に除外された直後に .alreadyClosed(didSwitchSpace: true) が返った場合もフォーカス回復が実行されることを検証する
    @Test("別スペース遷移クローズの失敗時に誤除外せず、既除外後の alreadyClosed でもフォーカスを回復する")
    @MainActor
    func otherSpaceCloseFailurePreservesEntryAndAlreadyClosedRestoresFocus() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w1",
                cgWindowID: 101,
                pid: 10,
                applicationName: "Google Chrome",
                title: "Active Tab",
                bounds: WindowBounds(x: 0, y: 0, width: 1200, height: 800),
                isOnScreen: true,
                lastActivatedAt: now
            ),
            RawWindowCandidate(
                id: "w2",
                cgWindowID: 102,
                pid: 10,
                applicationName: "Google Chrome",
                title: "Other Space Tab",
                bounds: WindowBounds(x: 120, y: 80, width: 1200, height: 800),
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-10)
            )
        ]

        var restoredModes: [SwitcherMode] = []
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            isNormalSwitcherGroupedByApp: false
        )
        viewModel.onPanelFocusRestoreNeeded = { mode in
            restoredModes.append(mode)
        }

        // 1. 通常スイッチャーで 2 番目（別スペースの w2）のクローズが .failed(didSwitchSpace: true) を返した場合、
        //    w2 は一覧に残ったままスピナーが解除され、パネルフォーカスが回復される
        windowService.requestCloseWindowHandler = { _ in
            .failed(didSwitchSpace: true)
        }
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.entries.map(\.id) == ["w1", "w2"])
        #expect(viewModel.closingWindowIDs.isEmpty)
        #expect(restoredModes == [.normal])

        // 2. 要求送出中に OS 通知で w2 が先に除外され、その後 .alreadyClosed(didSwitchSpace: true) が返った場合でも
        //    別スペース遷移後のパネルフォーカス回復が取りこぼされない
        restoredModes.removeAll()
        windowService.requestCloseWindowHandler = { entry in
            windowService.simulateWindowClosed(windowID: entry.id, cgWindowID: entry.cgWindowID, pid: entry.pid)
            return .alreadyClosed(didSwitchSpace: true)
        }
        await viewModel.closeSelectedWindow()
        #expect(viewModel.entries.map(\.id) == ["w1"])
        #expect(viewModel.closingWindowIDs.isEmpty)
        #expect(restoredModes.count == 2)
        #expect(restoredModes.allSatisfy { $0 == .normal })
    }

    /// 最後の 1 件が遅延完了で除外された場合、通常スイッチャーは自動で閉じ、
    /// 検索ランチャーは開いたままウィンドウ 0 件状態へ遷移することを検証する
    @Test("最後の 1 件の遅延完了で通常スイッチャーは自動閉鎖し、検索ランチャーは 0 件状態へ遷移する")
    @MainActor
    func lastEntryDelayedRemovalDismissesNormalAndPreservesLauncher() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "only", pid: 50, bundleIdentifier: "com.example.solo", applicationName: "SoloApp", title: "Main")
        ]
        installedAppService.stubbedApps = [
            LaunchableApp(displayName: "SoloApp", bundleIdentifier: "com.example.solo", bundleURL: URL(fileURLWithPath: "/Applications/SoloApp.app"))
        ]
        windowService.terminateDefaultRequestResult = .requested()
        windowService.runningApplicationPIDs = [50]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            closeLoadingTimeout: .seconds(30),
            closePollInterval: .milliseconds(25),
            postTimeoutPollInterval: .milliseconds(50)
        )

        // 1. 通常スイッチャーで最後の 1 件が遅延終了すると自動的にパネルが閉じる
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isPresented == true)
        #expect(viewModel.isClosingWindow(id: "only") == true)

        windowService.simulateApplicationTerminated(pid: 50)
        #expect(viewModel.isPresented == false)
        #expect(viewModel.mode == .inactive)
        #expect(viewModel.closingWindowIDs.isEmpty)

        // 2. 検索ランチャー（未入力）で最後の 1 件が遅延終了するとパネルを維持し 0 件案内状態へ遷移する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "only") == true)

        windowService.simulateApplicationTerminated(pid: 50)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.isEmpty)
        #expect(viewModel.emptyState == .noOpenWindows)
        viewModel.cancel()

        // 3. 検索ランチャー（検索語あり）で最後の 1 件が遅延終了するとアプリ起動候補へ再評価される
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        viewModel.updateSearchQuery("Solo")
        #expect(viewModel.displayedResults.map(\.id) == ["only"])
        #expect(viewModel.displayedAppResults.isEmpty)

        await viewModel.closeSelectedWindow()
        windowService.simulateApplicationTerminated(pid: 50)
        #expect(viewModel.isPresented == true)
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.map(\.app.displayName) == ["SoloApp"])
        #expect(viewModel.selectedIndex == 0)
        viewModel.cancel()
    }

    /// 終了監視中にパネルを閉じて再オープンした場合、旧セッションの監視タスクが確実にキャンセルされ
    /// 新セッションの状態（一覧・スピナー）を上書きしないことを検証する
    @Test("セッション跨ぎ時に旧セッションの完了監視タスクがキャンセルされ新セッションを破壊しない")
    @MainActor
    func sessionBoundaryCancelsStaleMonitoringTasks() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", pid: 10, applicationName: "AppA", title: "Window 1", lastActivatedAt: now),
            RawWindowCandidate(id: "w2", pid: 10, applicationName: "AppA", title: "Window 2", lastActivatedAt: now.addingTimeInterval(-10))
        ]
        windowService.closeWindowDefaultRequestResult = .requested()

        var stalePollContinuation: CheckedContinuation<Bool, Never>?
        var pollCallIndex = 0
        windowService.isWindowAliveHandler = { entry in
            pollCallIndex += 1
            if pollCallIndex == 1 && entry.id == "w1" {
                return await withCheckedContinuation { continuation in
                    stalePollContinuation = continuation
                }
            }
            return true
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            isLauncherGroupedByApp: false,
            closeLoadingTimeout: .milliseconds(80),
            closePollInterval: .milliseconds(15),
            postTimeoutPollInterval: .milliseconds(40)
        )

        // 旧セッションで w1 の終了監視を開始し、フォールバック生存確認の await に到達するまで待機する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await viewModel.closeSelectedWindow()
        #expect(viewModel.isClosingWindow(id: "w1") == true)
        for _ in 0..<100 where stalePollContinuation == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(stalePollContinuation != nil)

        // パネルを閉じて即座に新セッションを開く
        viewModel.cancel()
        #expect(viewModel.closingWindowIDs.isEmpty)

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2"])
        #expect(viewModel.closingWindowIDs.isEmpty)

        // 旧セッションの生存確認から false（消滅）が遅延返却されても、新セッションの一覧は一切破壊されない
        stalePollContinuation?.resume(returning: false)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.map(\.id) == ["w1", "w2"])
        #expect(viewModel.closingWindowIDs.isEmpty)
        viewModel.cancel()
    }

    /// パネル非表示中に表示形式をキャプチャ表示型へ切り替えてもバックグラウンド自動取得や権限確認が実行されず、
    /// パネルを開いたタイミングでのみ取得されることを検証する
    @Test("キャプチャ表示型への切替だけでは自動取得せずパネル表示時のみ取得する")
    @MainActor
    func switchingToCaptureStyleDoesNotTriggerBackgroundCaptureUntilPresented() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let capturedImage = NSImage(size: NSSize(width: 100, height: 70))
        captureService.stubbedAsyncThumbnails[501] = capturedImage
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 501, pid: 10, applicationName: "Safari", title: "Home", isOnScreen: true, lastActivatedAt: Date())
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .list
        )

        // 1. パネル非表示のまま通常・ランチャーをキャプチャ表示型へ切り替えても権限確認も自動キャプチャも走らない
        viewModel.updateNormalDisplayStyle(.capture)
        viewModel.updateLauncherDisplayStyle(.capture)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(screenRecordingService.currentStatusCallCount == 0)
        #expect(screenRecordingService.requestPermissionCallCount == 0)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // 2. パネルを開いたタイミングで初めてキャプチャが実行される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where viewModel.capturedThumbnails[501] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(screenRecordingService.currentStatusCallCount >= 1)
        #expect(captureService.capturedRequestWindowIDs == [[501]])
        #expect(viewModel.thumbnail(for: viewModel.entries[0]) === capturedImage)
        viewModel.cancel()
    }

    /// パネル閉鎖時（キャンセル・確定・フォーカス喪失）に進行中のキャプチャタスクが即座にキャンセルされ、
    /// 閉鎖後にバックグラウンドで取得継続やキャッシュ更新されないこと、および非キャプチャ切替時にキャッシュ全破棄されることを検証する
    @Test("パネル閉鎖時に進行中キャプチャを即キャンセルし閉鎖後に継続取得しない")
    @MainActor
    func panelDismissalCancelsInFlightCaptureImmediatelyAcrossDismissReasons() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let now = Date()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 601, pid: 10, applicationName: "AppA", title: "Win1", isOnScreen: true, lastActivatedAt: now),
            RawWindowCandidate(id: "w2", cgWindowID: 602, pid: 20, applicationName: "AppB", title: "Win2", isOnScreen: true, lastActivatedAt: now.addingTimeInterval(-10))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false
        )

        let lateImage = NSImage(size: NSSize(width: 100, height: 70))

        // 1. キャンセル閉鎖・確定閉鎖・フォーカス喪失のいずれでも進行中タスクが即座にキャンセルされキャッシュ格納されない
        let dismissActions: [() -> Void] = [
            { viewModel.cancel(reason: .cancelled) },
            { viewModel.confirmSelection() },
            { viewModel.cancel(reason: .resignedActive) }
        ]

        for dismissAction in dismissActions {
            var captureGate: CheckedContinuation<Void, Never>?
            var captureFinished = false
            var wasCancelled = false

            captureService.captureHandler = { _, onCaptured in
                await withCheckedContinuation { cont in
                    captureGate = cont
                }
                wasCancelled = Task.isCancelled
                if !Task.isCancelled {
                    onCaptured(602, lateImage)
                }
                captureFinished = true
            }

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where captureGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(captureGate != nil)

            dismissAction()
            #expect(viewModel.isPresented == false)

            let gate = captureGate
            captureGate = nil
            gate?.resume()
            for _ in 0..<100 where !captureFinished {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(captureFinished == true)
            #expect(wasCancelled == true)
            #expect(captureService.cachedThumbnails[602] == nil)
            #expect(viewModel.capturedThumbnails.isEmpty)
        }

        // 2. パネル表示中にキャッシュ取得が完了した後、非キャプチャ（リスト型）へ切り替えると共有キャッシュが全破棄される
        captureService.captureHandler = nil
        captureService.stubbedAsyncThumbnails[601] = lateImage
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where captureService.cachedThumbnails[601] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureService.cachedThumbnails[601] === lateImage)
        viewModel.cancel()
        viewModel.updateNormalDisplayStyle(.list)
        #expect(captureService.cachedThumbnails.isEmpty)
        #expect(captureService.clearCacheCallCount >= 1)
    }

    /// パネル表示時のキャッシュ整理において、別スペースのウィンドウが一時的にフィルタや候補一覧から欠落しても、
    /// OS 生存 CGWindow ID に含まれていれば既存サムネイルキャッシュが誤消去されず、
    /// OS 側からも完全に消滅した閉じ済みウィンドウのみが整理されることを検証する
    @Test("パネル表示時の一時欠落で別スペースのキャッシュが誤消去されず、OS 上から消えた窓のみ整理される")
    @MainActor
    func presentPreservesOtherSpaceCacheWhenWindowSurvivesInOS() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let baseNow = Date(timeIntervalSince1970: 1_700_004_000)
        let otherSpaceChromeImg = NSImage(size: NSSize(width: 100, height: 70))
        let otherSpaceFullscreenImg = NSImage(size: NSSize(width: 100, height: 70))
        let closedWindowImg = NSImage(size: NSSize(width: 80, height: 60))
        let currentSpaceImg = NSImage(size: NSSize(width: 100, height: 70))

        // 981: 別スペースの Chrome（rawCandidates にはあるがタイトル一時欠落で WindowFilter に弾かれる想定）
        // 982: 別スペースのフルスクリーン窓（rawCandidates からも一瞬欠落したが OS 生存 ID には残存）
        // 989: 本当に閉じられて OS からも消滅したウィンドウ
        captureService.cachedThumbnails[981] = otherSpaceChromeImg
        captureService.cachedThumbnails[982] = otherSpaceFullscreenImg
        captureService.cachedThumbnails[989] = closedWindowImg
        captureService.stubbedAsyncThumbnails[980] = currentSpaceImg

        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w-current",
                cgWindowID: 980,
                pid: 10,
                applicationName: "Safari",
                title: "Current",
                isOnScreen: true,
                lastActivatedAt: baseNow
            ),
            RawWindowCandidate(
                id: "cg-981",
                cgWindowID: 981,
                pid: 20,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: nil,
                hasAXInfo: false,
                isOnScreen: false,
                lastActivatedAt: baseNow.addingTimeInterval(-10)
            )
        ]
        // OS 上では 980, 981, 982 が生存しており、989 のみ消滅している
        windowService.stubbedSurvivingCGWindowIDs = [980, 981, 982]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where viewModel.capturedThumbnails[980] == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }

        // 本当に閉じた 989 のみ破棄され、一時欠落した別スペースの 981・982 はキャッシュが保持され続ける
        #expect(captureService.cachedThumbnails[989] == nil)
        #expect(captureService.cachedThumbnails[981] === otherSpaceChromeImg)
        #expect(captureService.cachedThumbnails[982] === otherSpaceFullscreenImg)
        #expect(captureService.cachedThumbnails[980] === currentSpaceImg)

        viewModel.cancel()
    }

    /// 通常スイッチャーのキャプチャ表示型で短時間表示から別スペースへ切り替えた際、
    /// 既キャッシュの切り替え元ウィンドウが最優先で取得され、パネル閉鎖直後に元ウィンドウの完了を待って
    /// 残りタスクをキャンセルしたうえで activateWindow が実行されることを検証する
    @Test("通常スイッチャーで別スペース切替時に元ウィンドウの最新キャプチャ完了を待ってから切り替え、残りタスクをキャンセルする")
    @MainActor
    func confirmOtherSpaceSwitchWaitsForSourceWindowCaptureThenCancelsRemaining() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let baseNow = Date(timeIntervalSince1970: 1_700_005_000)
        let oldSourceImage = NSImage(size: NSSize(width: 100, height: 70))
        let freshSourceImage = NSImage(size: NSSize(width: 120, height: 80))
        let lateOtherImage = NSImage(size: NSSize(width: 90, height: 60))
        captureService.cachedThumbnails[701] = oldSourceImage

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w-source", cgWindowID: 701, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
            RawWindowCandidate(id: "w-other-space", cgWindowID: 702, pid: 20, applicationName: "Terminal", title: "OtherSpace", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w-same-space-uncached", cgWindowID: 703, pid: 30, applicationName: "Notes", title: "SameSpaceUncached", isOnScreen: true, lastActivatedAt: baseNow.addingTimeInterval(-20))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            sourceCaptureWaitTimeout: .seconds(2)
        )

        var sourceGate: CheckedContinuation<Void, Never>?
        var remainingGate: CheckedContinuation<Void, Never>?
        var remainingWasCancelled = false
        var captureTaskFinished = false

        captureService.captureWithAttemptHandler = { _, onCaptured, onAttemptFinished in
            // 1. 切り替え元ウィンドウ（701）の撮影完了を待機する
            await withCheckedContinuation { cont in
                sourceGate = cont
            }
            if !Task.isCancelled {
                onCaptured(701, freshSourceImage)
                onAttemptFinished?(701)
            }
            // 2. 他ウィンドウ（703）の処理が継続している状態を模擬する
            await withCheckedContinuation { cont in
                remainingGate = cont
            }
            remainingWasCancelled = Task.isCancelled
            if !Task.isCancelled {
                onCaptured(703, lateOtherImage)
                onAttemptFinished?(703)
            }
            captureTaskFinished = true
        }

        // パネルを開くと初期選択は MRU 2 番目の別スペースウィンドウ（w-other-space）になる
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<100 where sourceGate == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(sourceGate != nil)
        // 既キャッシュの切り替え元ウィンドウ 701 が、未キャッシュの 703 より先頭（最優先）に要求されている
        #expect(captureService.capturedRequestWindowIDs == [[701, 703, 702]])

        // 元ウィンドウの撮影が終わる前に素早く切り替えを確定する
        viewModel.confirmSelection()

        // パネル自体は即座に閉じるが、元ウィンドウの更新待ちの間は activateWindow がまだ呼ばれない
        #expect(viewModel.isPresented == false)
        #expect(hotKeyMonitor.activeMode == .inactive)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(windowService.activatedWindows.isEmpty)

        // 元ウィンドウ 701 の最新キャプチャ完了を通知する
        let gate1 = sourceGate
        sourceGate = nil
        gate1?.resume()

        for _ in 0..<100 where windowService.activatedWindows.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }

        // 元ウィンドウのキャッシュが最新画像へ更新され、別スペースウィンドウの activateWindow が呼ばれる
        #expect(captureService.cachedThumbnails[701] === freshSourceImage)
        #expect(windowService.activatedWindows.map(\.id) == ["w-other-space"])

        // 残っていた他ウィンドウ処理（703）は切り替え直前にキャンセルされており、遅延完了してもキャッシュされない
        for _ in 0..<100 where remainingGate == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let gate2 = remainingGate
        remainingGate = nil
        gate2?.resume()

        for _ in 0..<100 where !captureTaskFinished {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(remainingWasCancelled == true)
        #expect(captureService.cachedThumbnails[703] == nil)
    }

    /// 検索ランチャーのキャプチャ表示型で別スペースウィンドウへ切り替える際、
    /// 検索絞り込みで元のウィンドウが候補一覧から隠れていても最新キャプチャ完了を待ってから切り替えることを検証する
    @Test("検索ランチャーのキャプチャ表示型でも別スペース切替時に元ウィンドウの最新キャプチャ完了を待つ")
    @MainActor
    func launcherOtherSpaceSwitchWaitsForSourceWindowCaptureEvenWhenFilteredOut() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let baseNow = Date(timeIntervalSince1970: 1_700_005_100)
        let oldSourceImage = NSImage(size: NSSize(width: 100, height: 70))
        let freshSourceImage = NSImage(size: NSSize(width: 120, height: 80))
        captureService.cachedThumbnails[711] = oldSourceImage

        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w-source", cgWindowID: 711, pid: 10, applicationName: "Safari", title: "Docs", isOnScreen: true, lastActivatedAt: baseNow),
            RawWindowCandidate(id: "w-remote", cgWindowID: 712, pid: 20, applicationName: "Xcode", title: "ProjectSpace2", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            isLauncherGroupedByApp: false,
            sourceCaptureWaitTimeout: .seconds(2)
        )

        var sourceGate: CheckedContinuation<Void, Never>?
        captureService.captureWithAttemptHandler = { _, onCaptured, onAttemptFinished in
            await withCheckedContinuation { cont in
                sourceGate = cont
            }
            if !Task.isCancelled {
                onCaptured(711, freshSourceImage)
                onAttemptFinished?(711)
            }
        }

        // 検索ランチャーを開き、別スペースウィンドウのみに絞り込んで確定する
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        for _ in 0..<100 where sourceGate == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        viewModel.updateSearchQuery("ProjectSpace2")
        #expect(viewModel.entries.map(\.id) == ["w-remote"])

        viewModel.confirmSelection()
        #expect(viewModel.isPresented == false)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(windowService.activatedWindows.isEmpty)

        // 元ウィンドウの最新化完了後に activateWindow が実行される
        let gate = sourceGate
        sourceGate = nil
        gate?.resume()

        for _ in 0..<100 where windowService.activatedWindows.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureService.cachedThumbnails[711] === freshSourceImage)
        #expect(windowService.activatedWindows.map(\.id) == ["w-remote"])
    }

    /// 待機不要な条件（既完了・同一スペース切替・元ウィンドウ自身・非キャプチャ形式・アプリ起動候補・元ウィンドウ閉鎖済み）では
    /// 待機せず即座に activateWindow / launchApplication が実行されることを検証する
    @Test("待機不要な条件では遅延せず即座にウィンドウ切替またはアプリ起動を実行する")
    @MainActor
    func immediateActivationWithoutWaitingWhenWaitConditionsAreNotMet() async {
        let baseNow = Date(timeIntervalSince1970: 1_700_005_200)

        // 1. 元ウィンドウの更新がパネル表示中にすでに完了している状態での別スペース切替は即時実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            let freshImage = NSImage(size: NSSize(width: 100, height: 70))
            captureService.stubbedAsyncThumbnails[721] = freshImage
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 721, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 722, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where viewModel.capturedThumbnails[721] == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            // 同期的に即座に activateWindow が呼ばれる
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
        }

        // 2. 同一スペース内への切替および元ウィンドウ自身への確定は、進行中キャプチャ未完了でも即座に実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 731, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-same", cgWindowID: 732, pid: 20, applicationName: "Notes", title: "SameSpace", isOnScreen: true, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )

            var pendingGate: CheckedContinuation<Void, Never>?
            captureService.captureWithAttemptHandler = { _, _, _ in
                await withCheckedContinuation { cont in
                    pendingGate = cont
                }
            }

            // 同一スペース（w-same）への確定は即時実行
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where pendingGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            #expect(windowService.activatedWindows.map(\.id) == ["w-same"])
            pendingGate?.resume()
            pendingGate = nil

            // 元ウィンドウ自身（w-source）への確定も即時実行
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where pendingGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.selectAndActivate(at: 0)
            #expect(windowService.activatedWindows.map(\.id) == ["w-same", "w-source"])
            pendingGate?.resume()
        }

        // 3. 非キャプチャ表示形式（リスト型）では別スペース切替でも待機・キャプチャせず即時実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 741, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 742, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .list,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            viewModel.confirmSelection()
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
            #expect(captureService.capturedRequestWindowIDs.isEmpty)
        }

        // 4. 検索ランチャーでアプリ起動候補を確定した場合は待機せず即座に launchApplication が呼ばれる
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let installedAppService = MockInstalledAppService()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            let calcApp = LaunchableApp(
                displayName: "Calculator",
                bundleIdentifier: "com.apple.calculator",
                bundleURL: URL(fileURLWithPath: "/System/Applications/Calculator.app")
            )
            installedAppService.stubbedApps = [calcApp]
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 751, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow)
            ]

            var pendingGate: CheckedContinuation<Void, Never>?
            captureService.captureWithAttemptHandler = { _, _, _ in
                await withCheckedContinuation { cont in
                    pendingGate = cont
                }
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                installedAppService: installedAppService,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                launcherDisplayStyle: .capture,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.launcherTriggerPressed)
            for _ in 0..<100 where pendingGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.updateSearchQuery("Calculator")
            viewModel.confirmSelection()
            #expect(installedAppService.launchedApps == [calcApp])
            pendingGate?.resume()
        }

        // 5. パネル表示中に元ウィンドウ自身が閉じられたあとに別スペースへ切り替えた場合は待機せず即時実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 761, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 762, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            var pendingGate: CheckedContinuation<Void, Never>?
            captureService.captureWithAttemptHandler = { _, _, _ in
                await withCheckedContinuation { cont in
                    pendingGate = cont
                }
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where pendingGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            windowService.simulateWindowClosed(windowID: "w-source", cgWindowID: 761, pid: 10)
            viewModel.confirmSelection()
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
            pendingGate?.resume()
        }
    }

    /// 切り替え直前の待機でタイムアウト・失敗（onAttemptFinished のみ）・画面収録権限失効が起きた場合でも、
    /// 残りキャプチャタスクを確実にキャンセルし、キャッシュ保護／破棄を行ったうえで activateWindow が実行されることを検証する
    @Test("待機中のタイムアウト・取得失敗・権限失効でも安全に後始末して activateWindow を確実に実行する")
    @MainActor
    func otherSpaceSwitchHandlesTimeoutFailureAndPermissionRevocationSafely() async {
        let baseNow = Date(timeIntervalSince1970: 1_700_005_300)

        // 1. タイムアウト時: 上限時間経過後に残りタスクがキャンセルされ、既存キャッシュを維持して activateWindow が実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            let existingImage = NSImage(size: NSSize(width: 100, height: 70))
            captureService.cachedThumbnails[801] = existingImage
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 801, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 802, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            var gate: CheckedContinuation<Void, Never>?
            var wasCancelledAfterTimeout = false
            var captureFinished = false
            captureService.captureWithAttemptHandler = { _, _, _ in
                await withCheckedContinuation { cont in
                    gate = cont
                }
                wasCancelledAfterTimeout = Task.isCancelled
                captureFinished = true
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .milliseconds(50)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where gate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            #expect(windowService.activatedWindows.isEmpty)

            for _ in 0..<100 where windowService.activatedWindows.isEmpty {
                try? await Task.sleep(for: .milliseconds(10))
            }
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
            #expect(captureService.cachedThumbnails[801] === existingImage)

            gate?.resume()
            for _ in 0..<100 where !captureFinished {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(wasCancelledAfterTimeout == true)
        }

        // 2. 元ウィンドウ取得失敗（onAttemptFinished のみ通知）: タイムアウト満了を待たず即座に残りをキャンセルして切り替える
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            let existingImage = NSImage(size: NSSize(width: 100, height: 70))
            captureService.cachedThumbnails[811] = existingImage
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 811, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 812, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            var failGate: CheckedContinuation<Void, Never>?
            var tailGate: CheckedContinuation<Void, Never>?
            var tailWasCancelled = false
            captureService.captureWithAttemptHandler = { _, _, onAttemptFinished in
                await withCheckedContinuation { cont in
                    failGate = cont
                }
                // 全面透明拒否等で画像返却せず試行完了のみ通知されたケースを模擬する
                onAttemptFinished?(811)
                await withCheckedContinuation { cont in
                    tailGate = cont
                }
                tailWasCancelled = Task.isCancelled
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where failGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            failGate?.resume()

            for _ in 0..<100 where windowService.activatedWindows.isEmpty {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
            #expect(captureService.cachedThumbnails[811] === existingImage)

            for _ in 0..<100 where tailGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            tailGate?.resume()
            for _ in 0..<100 where !tailWasCancelled {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(tailWasCancelled == true)
        }

        // 3. 待機中の画面収録権限失効: キャッシュを全破棄したうえで activateWindow は確実に実行される
        do {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            captureService.cachedThumbnails[821] = NSImage(size: NSSize(width: 100, height: 70))
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 821, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 822, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            var revokeGate: CheckedContinuation<Void, Never>?
            captureService.captureWithAttemptHandler = { _, _, onAttemptFinished in
                await withCheckedContinuation { cont in
                    revokeGate = cont
                }
                screenRecordingService.markAccessRevoked()
                onAttemptFinished?(821)
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .seconds(5)
            )
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where revokeGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            revokeGate?.resume()

            for _ in 0..<100 where windowService.activatedWindows.isEmpty {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(windowService.activatedWindows.map(\.id) == ["w-other"])
            #expect(captureService.cachedThumbnails.isEmpty)
            #expect(captureService.clearCacheCallCount >= 1)
        }
    }

    /// 切り替え確定後の待機中に再起動（present）・stopCaptureWork・対象モードの非キャプチャ切替が起きた場合、
    /// 進行中キャプチャがキャンセルされ古い切り替え要求の activateWindow が後から実行されないことを検証する
    @Test("待機中の再起動・停止・非キャプチャ切替で古い切り替え要求の activateWindow が誤実行されない")
    @MainActor
    func pendingActivationIsCancelledByRePresentStopAndStyleChange() async {
        let baseNow = Date(timeIntervalSince1970: 1_700_005_400)

        enum InterruptKind {
            case rePresent
            case stopCaptureWork
            case switchNormalStyleToListWhileLauncherStaysCapture
        }

        for kind in [InterruptKind.rePresent, .stopCaptureWork, .switchNormalStyleToListWhileLauncherStaysCapture] {
            let windowService = MockWindowService()
            let hotKeyMonitor = MockHotKeyMonitor()
            let permissionService = MockAccessibilityPermissionService()
            let iconProvider = MockIconProvider()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            windowService.stubbedCandidates = [
                RawWindowCandidate(id: "w-source", cgWindowID: 851, pid: 10, applicationName: "Safari", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
                RawWindowCandidate(id: "w-other", cgWindowID: 852, pid: 20, applicationName: "Terminal", title: "Other", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
            ]

            var firstGate: CheckedContinuation<Void, Never>?
            var firstCallCancelled = false
            var callCount = 0
            captureService.captureWithAttemptHandler = { _, onCaptured, onAttemptFinished in
                callCount += 1
                if callCount == 1 {
                    await withCheckedContinuation { cont in
                        firstGate = cont
                    }
                    firstCallCancelled = Task.isCancelled
                    if !Task.isCancelled {
                        onCaptured(851, NSImage(size: NSSize(width: 100, height: 70)))
                        onAttemptFinished?(851)
                    }
                }
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: permissionService,
                iconProvider: iconProvider,
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: .capture,
                launcherDisplayStyle: .capture,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .milliseconds(80)
            )

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            for _ in 0..<100 where firstGate == nil {
                try? await Task.sleep(for: .milliseconds(5))
            }
            viewModel.confirmSelection()
            #expect(windowService.activatedWindows.isEmpty)

            // 待機中に割り込みイベントを発生させる
            switch kind {
            case .rePresent:
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
                #expect(viewModel.isPresented == true)
            case .stopCaptureWork:
                viewModel.stopCaptureWork()
            case .switchNormalStyleToListWhileLauncherStaysCapture:
                viewModel.updateNormalDisplayStyle(.list)
            }

            // 元のゲートを解放し、タイムアウト相当以上の時間が経過しても古い activateWindow が呼ばれないことを確認する
            firstGate?.resume()
            try? await Task.sleep(for: .milliseconds(120))
            #expect(firstCallCancelled == true)
            #expect(windowService.activatedWindows.isEmpty)

            viewModel.cancel()
        }
    }

    /// ファイルドラッグ起動セッションの起動・移動・修飾解放抑止・Space/Return 確定・ドラッグ終了キャンセルを検証する
    @Test("ファイルドラッグ起動セッションで非キー表示・候補移動・修飾解放抑止・確定・ドラッグ終了キャンセルが正しく動作する")
    @MainActor
    func dragSessionPresentationNavigationConfirmationAndCancellation() async {
        let baseNow = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 1, pid: 10, applicationName: "Finder", title: "Downloads", isOnScreen: true, lastActivatedAt: baseNow),
            RawWindowCandidate(id: "w2", cgWindowID: 2, pid: 20, applicationName: "Slack", title: "General", isOnScreen: true, lastActivatedAt: baseNow.addingTimeInterval(-10)),
            RawWindowCandidate(id: "w3", cgWindowID: 3, pid: 30, applicationName: "Safari", title: "Upload", isOnScreen: true, lastActivatedAt: baseNow.addingTimeInterval(-20)),
        ]
        let hotKeyMonitor = MockHotKeyMonitor()
        hotKeyMonitor.requiresAppActivationOnPresentation = true
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            isNormalSwitcherGroupedByApp: false
        )

        // 1. ドラッグ起動すると .dragNormal になり、非アクティブ・非キーウィンドウ表示かつ 2 番目が初期選択される
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(hotKeyMonitor.activeMode == .dragNormal)
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(viewModel.shouldActivateAppForCurrentSession == false)
        #expect(viewModel.shouldMakeKeyWindowForCurrentSession == false)
        #expect(viewModel.selectedIndex == 1)

        // 2. Tab / Shift + Tab / 矢印キーで移動でき、Shift 解放（modifierReleased）や closeSelectedWindowPressed では確定・終了しない
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 2)
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPresented == true)
        #expect(windowService.activatedWindows.isEmpty)

        viewModel.handleHotKeyEvent(.closeSelectedWindowPressed)
        await Task.yield()
        #expect(windowService.closedWindows.isEmpty)
        #expect(windowService.terminatedPIDs.isEmpty)

        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: true))
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
        #expect(viewModel.selectedIndex == 2)

        // 3. confirmSelectionPressed（Space / Return）で選択ウィンドウを前面化して閉じ、セッション状態もリセットされる
        viewModel.handleHotKeyEvent(.confirmSelectionPressed)
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)
        #expect(viewModel.isDragSessionForCurrentPresentation == false)
        #expect(viewModel.shouldMakeKeyWindowForCurrentSession == true)
        #expect(windowService.activatedWindows.map(\.id) == ["w3"])

        // 4. ドラッグ終了（dragSessionEnded）で切り替えずにキャンセル終了する
        windowService.activatedWindows.removeAll()
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        viewModel.handleHotKeyEvent(.dragSessionEnded)
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)
        #expect(viewModel.isDragSessionForCurrentPresentation == false)
        #expect(windowService.activatedWindows.isEmpty)

        // 5. Esc でも切り替えずにキャンセル終了する
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.isPresented == true)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.activatedWindows.isEmpty)

        // 6. ウィンドウ 0 件時はドラッグ起動しない
        windowService.stubbedCandidates = []
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .inactive)
        #expect(hotKeyMonitor.activeMode == .inactive)
    }

    /// キャプチャ表示型（通常またはランチャーいずれか）＋画面収録権限許可済みの状態で、
    /// パネル非表示中のフォーカス遷移によりデバウンス後に onScreenOnly == true でピンポイント更新されること、
    /// および連続遷移が間引き統合されることを検証する
    @Test("フォーカス遷移契機キャプチャはデバウンス統合と onScreenOnly 指定でアクティブ化・離脱ウィンドウを更新する")
    @MainActor
    func focusTransitionCaptureDebouncesAndCapturesOnScreenOnly() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()
        let imageA = NSImage(size: NSSize(width: 20, height: 12))
        let imageC = NSImage(size: NSSize(width: 24, height: 14))
        captureService.stubbedAsyncThumbnails = [
            101: imageA,
            303: imageC
        ]

        // ランチャーのみキャプチャ表示型でも動作する（通常スイッチャーはリスト型）
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .capture,
            focusCaptureDebounceDuration: .milliseconds(40)
        )

        // 短時間に 101 → 202 → 303 と連続遷移させると、デバウンスにより [303, 101] の 1 回へ統合される
        windowService.simulateActiveWindowChanged(previousCGWindowID: 101, currentCGWindowID: 202)
        windowService.simulateActiveWindowChanged(previousCGWindowID: 202, currentCGWindowID: 303)

        // デバウンス満了前は未実行
        #expect(viewModel.mode == .inactive)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        for _ in 0..<80 where captureService.capturedRequestWindowIDs.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(viewModel.mode == .inactive)
        #expect(captureService.capturedRequestWindowIDs == [[303, 101]])
        #expect(captureService.capturedRequestOnScreenOnlyFlags == [true])
        #expect(captureService.cachedThumbnails[303] === imageC)
        #expect(captureService.cachedThumbnails[101] === imageA)
    }

    /// 双方が非キャプチャ・画面収録権限未許可・アクセシビリティ権限未許可のときは
    /// フォーカス遷移契機キャプチャも権限確認も実行されないこと、および待機中の非キャプチャ切替・stopCaptureWork でキャンセルされることを検証する
    @Test("フォーカス遷移契機キャプチャはオプトイン原則・権限条件・停止時キャンセルを厳守する")
    @MainActor
    func focusTransitionCaptureRespectsOptInPermissionsAndCancellation() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        // 1. 双方が非キャプチャのときは権限チェックもキャプチャも一切呼ばれない
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .list,
            launcherDisplayStyle: .list,
            focusCaptureDebounceDuration: .milliseconds(30)
        )
        windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(screenRecordingService.currentStatusCallCount == 0)

        // 2. キャプチャ表示型でも画面収録権限が未許可ならキャプチャを実行しない
        viewModel.updateNormalDisplayStyle(.capture)
        screenRecordingService.stubbedStatus = .denied
        windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // 3. 画面収録権限が許可されていても、デバウンス待機中に双方非キャプチャへ戻すと即キャンセル＆キャッシュ破棄
        screenRecordingService.stubbedStatus = .granted
        captureService.cachedThumbnails[99] = NSImage(size: NSSize(width: 10, height: 10))
        windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        viewModel.updateNormalDisplayStyle(.list)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
        #expect(captureService.clearCacheCallCount >= 1)
        #expect(captureService.cachedThumbnails.isEmpty)

        // 4. 待機中に stopCaptureWork() を呼んだ場合もキャンセルされ実行されない
        viewModel.updateNormalDisplayStyle(.capture)
        windowService.simulateActiveWindowChanged(previousCGWindowID: 30, currentCGWindowID: 40)
        viewModel.stopCaptureWork()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // 5. 実行中に画面収録権限失効を検知した場合はキャッシュが全破棄される
        let clearCountBeforeRevoke = captureService.clearCacheCallCount
        captureService.cachedThumbnails[50] = NSImage(size: NSSize(width: 10, height: 10))
        captureService.captureWithAttemptHandler = { _, _, _ in
            screenRecordingService.markAccessRevoked()
        }
        windowService.simulateActiveWindowChanged(previousCGWindowID: 50, currentCGWindowID: 60)
        for _ in 0..<80 where captureService.clearCacheCallCount == clearCountBeforeRevoke {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(captureService.clearCacheCallCount > clearCountBeforeRevoke)
        #expect(captureService.cachedThumbnails.isEmpty)
    }

    /// パネル表示中・パネル表示開始時および Issue #87 の別スペース切替待機中は
    /// フォーカス遷移契機キャプチャが抑止・キャンセルされパネル由来の処理が優先されることを検証する
    @Test("パネル表示中および別スペース切替待機中はフォーカス遷移契機キャプチャを抑止・キャンセルする")
    @MainActor
    func focusTransitionCaptureIsCancelledAndSuppressedDuringPanelAndPendingActivation() async {
        let baseNow = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "w1", cgWindowID: 101, pid: 10, applicationName: "Editor", title: "Source", isOnScreen: true, lastActivatedAt: baseNow),
            RawWindowCandidate(id: "w2", cgWindowID: 202, pid: 20, applicationName: "Browser", title: "OtherSpace", isOnScreen: false, lastActivatedAt: baseNow.addingTimeInterval(-10))
        ]
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        var panelCaptureGate: CheckedContinuation<Void, Never>?
        captureService.captureWithAttemptHandler = { ids, onCaptured, onAttemptFinished in
            if ids.contains(101) && ids.contains(202) {
                await withCheckedContinuation { continuation in
                    panelCaptureGate = continuation
                }
                if !Task.isCancelled {
                    onCaptured(101, NSImage(size: NSSize(width: 20, height: 12)))
                    onAttemptFinished?(101)
                }
            }
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            sourceCaptureWaitTimeout: .milliseconds(120),
            focusCaptureDebounceDuration: .milliseconds(40)
        )

        // 1. フォーカス遷移のデバウンス待機中にパネルを開くと、フォーカス遷移キャプチャは即キャンセルされパネル側のみ実行される
        windowService.simulateActiveWindowChanged(previousCGWindowID: 500, currentCGWindowID: 600)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        for _ in 0..<80 where panelCaptureGate == nil {
            try? await Task.sleep(for: .milliseconds(5))
        }
        // パネル表示中にフォーカス遷移が届いても抑止される
        windowService.simulateActiveWindowChanged(previousCGWindowID: 600, currentCGWindowID: 700)

        // 2. 別スペースウィンドウへ確定し Issue #87 の待機中にフォーカス遷移が届いても抑止される
        viewModel.confirmSelection()
        #expect(windowService.activatedWindows.isEmpty)
        windowService.simulateActiveWindowChanged(previousCGWindowID: 700, currentCGWindowID: 800)

        try? await Task.sleep(for: .milliseconds(60))
        #expect(captureService.capturedRequestOnScreenOnlyFlags == [false])
        #expect(captureService.capturedRequestWindowIDs == [[101, 202]])

        // ゲートを解放すると Issue #87 の元ウィンドウ最新化→切り替えが正常に完了する
        panelCaptureGate?.resume()
        for _ in 0..<80 where windowService.activatedWindows.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(windowService.activatedWindows.map(\.id) == ["w2"])
        #expect(captureService.capturedRequestOnScreenOnlyFlags == [false])
    }
}
