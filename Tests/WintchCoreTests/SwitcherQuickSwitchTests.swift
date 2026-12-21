import AppKit
import Foundation
import Testing
@testable import WintchCore

/// 通常スイッチャーの短押し（クイックスイッチ）時の遅延表示・非表示即時切り替え・即時展開・キャンセルを検証するテストスイート
@Suite("通常スイッチャー クイックスイッチ（遅延表示）テスト")
struct SwitcherQuickSwitchTests {
    /// テスト用の生ウィンドウ候補を作成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: アプリのプロセス ID
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - isOnScreen: 現在操作スペース上に表示中かどうか
    ///   - lastActivatedAt: 最終アクティブ日時
    ///   - zOrderIndex: Z オーダーインデックス
    /// - Returns: 構築された RawWindowCandidate
    private static func makeCandidate(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        appName: String,
        title: String,
        isOnScreen: Bool = true,
        lastActivatedAt: Date,
        zOrderIndex: Int
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: "com.example.\(appName.lowercased())",
            applicationName: appName,
            title: title,
            bounds: WindowBounds(x: 0, y: 0, width: 900, height: 700),
            isOnScreen: isOnScreen,
            lastActivatedAt: lastActivatedAt,
            zOrderIndex: zOrderIndex
        )
    }

    /// 指定条件が成立するまで短周期ポーリングで待機するテストヘルパー
    /// - Parameters:
    ///   - timeoutMilliseconds: タイムアウト上限（ミリ秒）
    ///   - condition: 成立を待機する条件クロージャ
    @MainActor
    private static func waitUntil(
        timeoutMilliseconds: Int = 1_000,
        condition: () -> Bool
    ) async {
        let attempts = max(timeoutMilliseconds / 10, 1)
        for _ in 0..<attempts {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// 遅延表示の適用判定純粋関数および既定遅延定数（120ms）を検証する
    @Test("shouldDeferPanelPresentation が通常スイッチャーのみ遅延対象とし既定遅延が 120ms である")
    @MainActor
    func shouldDeferPanelPresentationPolicy() {
        #expect(SwitcherViewModel.defaultNormalPanelPresentationDelay == .milliseconds(120))

        // 通常スイッチャー（非ドラッグ・非アクティブ化・正の遅延）のみ遅延対象
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .normal,
                isDragSession: false,
                requiresAppActivation: false,
                delay: .milliseconds(120)
            ) == true
        )

        // 対象外ケース（ランチャー・非表示・ドラッグ起動・セキュア入力フォールバック・遅延 0）は即時表示
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .launcher,
                isDragSession: false,
                requiresAppActivation: false,
                delay: .milliseconds(120)
            ) == false
        )
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .inactive,
                isDragSession: false,
                requiresAppActivation: false,
                delay: .milliseconds(120)
            ) == false
        )
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .normal,
                isDragSession: true,
                requiresAppActivation: false,
                delay: .milliseconds(120)
            ) == false
        )
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .normal,
                isDragSession: false,
                requiresAppActivation: true,
                delay: .milliseconds(120)
            ) == false
        )
        #expect(
            SwitcherViewModel.shouldDeferPanelPresentation(
                mode: .normal,
                isDragSession: false,
                requiresAppActivation: false,
                delay: .zero
            ) == false
        )
    }

    /// 全 4 表示形式で短押し（遅延時間内の修飾キー解放）を行った場合、パネルを一度も表示せず副作用も抑止したまま直前ウィンドウへ即時切り替わることを検証する
    @Test("全 4 表示形式で短押しクイックスイッチ時にパネル非表示・副作用なしで直前ウィンドウへ即時切り替わる")
    @MainActor
    func quickSwitchActivatesPreviousWindowWithoutShowingPanelAcrossAllStyles() async {
        let now = Date()
        for style in SwitcherDisplayStyle.allCases {
            let windowService = MockWindowService()
            windowService.stubbedCandidates = [
                Self.makeCandidate(
                    id: "w-current",
                    cgWindowID: 101,
                    pid: 10,
                    appName: "Safari",
                    title: "Current",
                    lastActivatedAt: now,
                    zOrderIndex: 0
                ),
                Self.makeCandidate(
                    id: "w-previous",
                    cgWindowID: 102,
                    pid: 20,
                    appName: "Xcode",
                    title: "Previous",
                    lastActivatedAt: now.addingTimeInterval(-10),
                    zOrderIndex: 1
                ),
                Self.makeCandidate(
                    id: "w-third",
                    cgWindowID: 103,
                    pid: 30,
                    appName: "Terminal",
                    title: "Third",
                    lastActivatedAt: now.addingTimeInterval(-20),
                    zOrderIndex: 2
                ),
            ]

            let hotKeyMonitor = MockHotKeyMonitor()
            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            captureService.cachedThumbnails[101] = NSImage(size: NSSize(width: 80, height: 60))
            captureService.cachedThumbnails[102] = NSImage(size: NSSize(width: 80, height: 60))
            let badgeProvider = MockAppNotificationBadgeProvider()

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: hotKeyMonitor,
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                notificationBadgeProvider: badgeProvider,
                normalDisplayStyle: style,
                isNormalSwitcherGroupedByApp: false,
                stageManagerPreviewDebounceDuration: .zero,
                normalPanelPresentationDelay: .milliseconds(80)
            )

            var presentationEvents: [Bool] = []
            var modeEvents: [(SwitcherMode, SwitcherDismissReason?)] = []
            viewModel.onPresentationChanged = { presentationEvents.append($0) }
            viewModel.onModePresentationChanged = { mode, reason in
                modeEvents.append((mode, reason))
            }

            // 1. トリガー押下直後: 論理セッションと初期選択は即時確定するが、パネル実表示と各種副作用は未発火
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.mode == .normal)
            #expect(hotKeyMonitor.activeMode == .normal)
            #expect(viewModel.selectedIndex == 1)
            #expect(viewModel.isPanelVisible == false)
            #expect(presentationEvents.isEmpty)
            #expect(modeEvents.isEmpty)
            #expect(badgeProvider.fetchCallCount == 0)
            #expect(screenRecordingService.currentStatusCallCount == 0)
            #expect(captureService.capturedRequestWindowIDs.isEmpty)
            #expect(captureService.prunedKeepingWindowIDsHistory.isEmpty)
            #expect(windowService.previewedWindows.isEmpty)

            // 2. 遅延時間内に修飾キーを解放: パネル未表示のまま直前ウィンドウ（w-previous）へ即時切り替わる
            viewModel.handleHotKeyEvent(.modifierReleased)
            #expect(viewModel.mode == .inactive)
            #expect(hotKeyMonitor.activeMode == .inactive)
            #expect(viewModel.isPanelVisible == false)
            #expect(windowService.activatedWindows.map(\.id) == ["w-previous"])
            #expect(presentationEvents.isEmpty)
            #expect(modeEvents.isEmpty)
            #expect(badgeProvider.fetchCallCount == 0)
            #expect(screenRecordingService.currentStatusCallCount == 0)
            #expect(captureService.capturedRequestWindowIDs.isEmpty)
            #expect(windowService.previewedWindows.isEmpty)

            // 3. 遅延時間経過後も古い遅延タスクによってパネルが後から表示されないこと
            try? await Task.sleep(for: .milliseconds(110))
            #expect(viewModel.mode == .inactive)
            #expect(viewModel.isPanelVisible == false)
            #expect(presentationEvents.isEmpty)
            #expect(modeEvents.isEmpty)
            #expect(badgeProvider.fetchCallCount == 0)
            #expect(captureService.capturedRequestWindowIDs.isEmpty)
        }
    }

    /// キャプチャ表示型・ステージマネージャ型で別スペースの直前ウィンドウへクイックスイッチした際は
    /// sourceCaptureWaitTimeout をスキップして即時切り替えし、パネル実表示後の確定時は従来どおり待機することを検証する
    @Test("キャプチャ系表示形式でクイックスイッチ時は別スペース切替のキャプチャ待機をスキップし、パネル表示後は従来どおり待機する")
    @MainActor
    func captureStylesSkipSourceCaptureWaitOnQuickSwitchButKeepWaitAfterPanelVisible() async {
        let now = Date()
        for style in [SwitcherDisplayStyle.capture, SwitcherDisplayStyle.stageManager] {
            let windowService = MockWindowService()
            windowService.stubbedCandidates = [
                Self.makeCandidate(
                    id: "w-source",
                    cgWindowID: 201,
                    pid: 10,
                    appName: "Safari",
                    title: "Current Space",
                    isOnScreen: true,
                    lastActivatedAt: now,
                    zOrderIndex: 0
                ),
                Self.makeCandidate(
                    id: "w-remote",
                    cgWindowID: 202,
                    pid: 20,
                    appName: "Xcode",
                    title: "Other Space",
                    isOnScreen: false,
                    lastActivatedAt: now.addingTimeInterval(-10),
                    zOrderIndex: 1
                ),
            ]

            let screenRecordingService = MockScreenRecordingPermissionService()
            screenRecordingService.stubbedStatus = .granted
            let captureService = MockWindowCaptureService()
            captureService.captureHandler = { windowIDs, onCaptured in
                // 切り替え元キャプチャが時間がかかる状況を模擬する
                try? await Task.sleep(for: .milliseconds(120))
                if let first = windowIDs.first {
                    onCaptured(first, NSImage(size: NSSize(width: 80, height: 60)))
                }
            }

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: MockHotKeyMonitor(),
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                screenRecordingPermissionService: screenRecordingService,
                windowCaptureService: captureService,
                normalDisplayStyle: style,
                isNormalSwitcherGroupedByApp: false,
                sourceCaptureWaitTimeout: .milliseconds(250),
                stageManagerPreviewDebounceDuration: .zero,
                normalPanelPresentationDelay: .milliseconds(60)
            )

            // 1. クイックスイッチ（パネル未表示のまま確定）: キャプチャ待機なしで即座に同期アクティブ化される
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == false)
            viewModel.handleHotKeyEvent(.modifierReleased)
            #expect(windowService.activatedWindows.map(\.id) == ["w-remote"])
            #expect(captureService.capturedRequestWindowIDs.isEmpty)

            // 2. パネル実表示後に確定した場合: 従来どおり切り替え元キャプチャ完了を待機してからアクティブ化される
            windowService.activatedWindows.removeAll()
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            await Self.waitUntil { viewModel.isPanelVisible && !captureService.capturedRequestWindowIDs.isEmpty }
            #expect(viewModel.isPanelVisible == true)

            viewModel.handleHotKeyEvent(.modifierReleased)
            // 確定直後はキャプチャ完了待機中のため未アクティブ化
            #expect(windowService.activatedWindows.isEmpty)
            await Self.waitUntil { windowService.activatedWindows.map(\.id) == ["w-remote"] }
            #expect(windowService.activatedWindows.map(\.id) == ["w-remote"])
        }
    }

    /// 遅延待機中に 2 回目のキー操作（Tab / Shift + Tab / 矢印キー / 修飾キー + Q）が押された場合、
    /// タイマー満了を待たず即座にパネルを表示して該当操作を実行することを検証する
    @Test("遅延待機中の 2 回目キー操作（Tab / Shift+Tab / 矢印 / Q）でタイマーを待たず即座にパネル表示し操作を反映する")
    @MainActor
    func secondKeyInputDuringDelayRevealsPanelImmediately() async {
        let now = Date()
        func makeSUT() -> (SwitcherViewModel, MockWindowService, MockAppNotificationBadgeProvider) {
            let windowService = MockWindowService()
            windowService.stubbedCandidates = [
                Self.makeCandidate(id: "w-1", cgWindowID: 301, pid: 10, appName: "App1", title: "One", lastActivatedAt: now, zOrderIndex: 0),
                Self.makeCandidate(id: "w-2", cgWindowID: 302, pid: 20, appName: "App2", title: "Two", lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 1),
                Self.makeCandidate(id: "w-3", cgWindowID: 303, pid: 30, appName: "App3", title: "Three", lastActivatedAt: now.addingTimeInterval(-20), zOrderIndex: 2),
            ]
            let badgeProvider = MockAppNotificationBadgeProvider()
            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: MockHotKeyMonitor(),
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                notificationBadgeProvider: badgeProvider,
                normalDisplayStyle: .list,
                isNormalSwitcherGroupedByApp: false,
                // 長めの遅延を設定し、タイマー満了前に即時表示へ昇格することを明確に検証する
                normalPanelPresentationDelay: .seconds(5)
            )
            return (viewModel, windowService, badgeProvider)
        }

        // 1. 2 回目の Tab（次へ）
        do {
            let (viewModel, _, _) = makeSUT()
            var shownModes: [SwitcherMode] = []
            viewModel.onModePresentationChanged = { mode, _ in shownModes.append(mode) }

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == false)
            #expect(viewModel.selectedIndex == 1)

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == true)
            #expect(shownModes == [.normal])
            #expect(viewModel.selectedIndex == 2)
            viewModel.cancel()
        }

        // 2. Shift + Tab（前へ）
        do {
            let (viewModel, _, _) = makeSUT()
            var shownModes: [SwitcherMode] = []
            viewModel.onModePresentationChanged = { mode, _ in shownModes.append(mode) }

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == false)

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
            #expect(viewModel.isPanelVisible == true)
            #expect(shownModes == [.normal])
            #expect(viewModel.selectedIndex == 0)
            viewModel.cancel()
        }

        // 3. 矢印キー（下）
        do {
            let (viewModel, _, _) = makeSUT()
            var shownModes: [SwitcherMode] = []
            viewModel.onModePresentationChanged = { mode, _ in shownModes.append(mode) }

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == false)

            viewModel.handleHotKeyEvent(.arrowPressed(direction: .down))
            #expect(viewModel.isPanelVisible == true)
            #expect(shownModes == [.normal])
            #expect(viewModel.selectedIndex == 2)
            viewModel.cancel()
        }

        // 4. 修飾キー + Q（選択中ウィンドウ／アプリ終了）
        do {
            let (viewModel, windowService, _) = makeSUT()
            windowService.terminateDefaultRequestResult = .requested()
            var shownModes: [SwitcherMode] = []
            viewModel.onModePresentationChanged = { mode, _ in shownModes.append(mode) }

            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.isPanelVisible == false)
            #expect(viewModel.selectedIndex == 1)

            await viewModel.closeSelectedWindow()
            #expect(viewModel.isPanelVisible == true)
            #expect(shownModes == [.normal])
            #expect(windowService.terminatedPIDs == [20])
            #expect(viewModel.isClosingWindow(id: "w-2") == true)
            viewModel.cancel()
        }
    }

    /// 遅延待機中の Esc キャンセル・権限喪失・外部ウィンドウ全消滅時はパネルを表示せず終了し、
    /// 一部ウィンドウ消滅時は未表示のまま候補更新のみ行って遅延満了後に最新一覧を表示することを検証する
    @Test("遅延待機中の Esc・外部キャンセル・候補 0 件化ではパネル非表示のまま終了し、一部消滅時は最新候補で遅延表示される")
    @MainActor
    func delayPhaseHandlesCancelAndExternalWindowRemovalsCleanly() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w-1", cgWindowID: 401, pid: 10, appName: "App1", title: "One", lastActivatedAt: now, zOrderIndex: 0),
            Self.makeCandidate(id: "w-2", cgWindowID: 402, pid: 20, appName: "App2", title: "Two", lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 1),
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            normalPanelPresentationDelay: .milliseconds(70)
        )

        var modeEvents: [(SwitcherMode, SwitcherDismissReason?)] = []
        var focusRestoreCount = 0
        viewModel.onModePresentationChanged = { mode, reason in
            modeEvents.append((mode, reason))
        }
        viewModel.onPanelFocusRestoreNeeded = { _ in
            focusRestoreCount += 1
        }

        // 1. Esc キャンセル
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.isPanelVisible == false)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.mode == .inactive)
        try? await Task.sleep(for: .milliseconds(95))
        #expect(modeEvents.isEmpty)
        #expect(windowService.activatedWindows.isEmpty)

        // 2. 遅延待機中に全ウィンドウが消滅（候補 0 件化）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        windowService.simulateWindowClosed(windowID: "w-1", cgWindowID: 401, pid: 10)
        // 1 件残存時点ではパネル未表示かつフォーカス復元も発火しない
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isPanelVisible == false)
        #expect(viewModel.entries.map(\.id) == ["w-2"])
        #expect(focusRestoreCount == 0)

        windowService.simulateWindowClosed(windowID: "w-2", cgWindowID: 402, pid: 20)
        #expect(viewModel.mode == .inactive)
        try? await Task.sleep(for: .milliseconds(95))
        #expect(modeEvents.isEmpty)
        #expect(focusRestoreCount == 0)

        // 3. 遅延待機中に 1 件だけ消滅して 1 件残存し、そのまま遅延満了すると最新 1 件でパネル表示される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        windowService.simulateWindowClosed(windowID: "w-1", cgWindowID: 401, pid: 10)
        #expect(viewModel.isPanelVisible == false)
        await Self.waitUntil { viewModel.isPanelVisible }
        #expect(viewModel.mode == .normal)
        #expect(viewModel.entries.map(\.id) == ["w-2"])
        #expect(modeEvents.count == 1)
        #expect(modeEvents.first?.0 == .normal)
        viewModel.cancel()
    }

    /// 既定遅延（120ms）以上修飾キーを保持し続けた場合は通常どおりパネルと副作用が表示・開始され、
    /// 連続したクイックスイッチと再起動の間でも旧セッションの遅延タスクが新セッションへ干渉しないことを検証する
    @Test("既定遅延 120ms 経過後にパネル・バッジ・キャプチャ・ライブ前面表示が開始され世代競合も発生しない")
    @MainActor
    func defaultDelayRevealsPanelAfter120msAndPreventsStaleGenerationInterference() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w-1", cgWindowID: 501, pid: 10, appName: "Safari", title: "One", lastActivatedAt: now, zOrderIndex: 0),
            Self.makeCandidate(id: "w-2", cgWindowID: 502, pid: 20, appName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 1),
        ]

        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()
        let badgeProvider = MockAppNotificationBadgeProvider()
        badgeProvider.stubbedSnapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(
                    bundleIdentifier: "com.example.xcode",
                    badgeLabel: "3"
                )
            ]
        )

        // 既定遅延（120ms）をそのまま使用する
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            notificationBadgeProvider: badgeProvider,
            normalDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero
        )

        var modeEvents: [(SwitcherMode, SwitcherDismissReason?)] = []
        viewModel.onModePresentationChanged = { mode, reason in
            modeEvents.append((mode, reason))
        }

        // 1. セッション 1 を起動して 50ms 後にクイックスイッチ完了 → 直後にセッション 2 を開始
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(50))
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(windowService.activatedWindows.map(\.id) == ["w-2"])
        #expect(modeEvents.isEmpty)

        // セッション 2 を開始し、セッション 1 の 120ms 満了タイミング（あと 80ms 後）を通過してもまだ未表示であること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(viewModel.isPanelVisible == false)
        #expect(modeEvents.isEmpty)

        // セッション 2 の 120ms 満了でパネル・通知バッジ・キャプチャ・ライブ前面表示がすべて開始されること
        await Self.waitUntil(timeoutMilliseconds: 500) {
            viewModel.isPanelVisible
                && badgeProvider.fetchCallCount == 1
                && !captureService.capturedRequestWindowIDs.isEmpty
                && windowService.previewedWindows.map(\.id) == ["w-2"]
        }
        #expect(viewModel.isPanelVisible == true)
        #expect(modeEvents.count == 1)
        #expect(modeEvents.first?.0 == .normal)
        #expect(badgeProvider.fetchCallCount == 1)
        #expect(!captureService.capturedRequestWindowIDs.isEmpty)
        #expect(windowService.previewedWindows.map(\.id) == ["w-2"])

        // パネル実表示後の確定では通常どおり非表示通知も発火する
        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.isPanelVisible == false)
        #expect(modeEvents.count == 2)
        #expect(modeEvents.last?.0 == .inactive)
        #expect(modeEvents.last?.1 == .confirmed)
    }

    /// 検索ランチャー、ファイルドラッグ中の Tab 起動、セキュア入力保護下の Carbon フォールバック起動では
    /// 既定遅延が設定されていてもパネルが即時表示されることを検証する
    @Test("検索ランチャー・ファイルドラッグ中 Tab 起動・セキュア入力フォールバック起動ではパネルが即時表示される")
    @MainActor
    func excludedModesPresentPanelImmediatelyEvenWithDefaultDelay() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w-1", cgWindowID: 601, pid: 10, appName: "Safari", title: "One", lastActivatedAt: now, zOrderIndex: 0),
            Self.makeCandidate(id: "w-2", cgWindowID: 602, pid: 20, appName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 1),
        ]

        let hotKeyMonitor = MockHotKeyMonitor()
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            normalDisplayStyle: .list,
            normalPanelPresentationDelay: .seconds(5)
        )

        var presentedModes: [SwitcherMode] = []
        viewModel.onModePresentationChanged = { mode, _ in
            if mode != .inactive {
                presentedModes.append(mode)
            }
        }

        // 1. 検索ランチャーは即時表示
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.isPanelVisible == true)
        #expect(presentedModes == [.launcher])
        viewModel.cancel()

        // 2. ファイルドラッグ中の Tab 単独起動は即時表示
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(viewModel.isPanelVisible == true)
        #expect(presentedModes == [.launcher, .normal])
        viewModel.cancel()

        // 3. セキュア入力保護下での Carbon フォールバック起動は即時表示
        hotKeyMonitor.requiresAppActivationOnPresentation = true
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.shouldActivateAppForCurrentSession == true)
        #expect(viewModel.isPanelVisible == true)
        #expect(presentedModes == [.launcher, .normal, .normal])
        viewModel.cancel()
    }

    /// AppCoordinator 統合経路でも既定遅延（120ms）が有効であり、短押しクイックスイッチでパネル未表示のまま
    /// 直前ウィンドウへ即時切り替わることを検証する
    @Test("AppCoordinator 経由の通常スイッチャー短押しでパネルを表示せず直前ウィンドウへ即時切り替わる")
    @MainActor
    func appCoordinatorQuickSwitchActivatesPreviousWindowWithoutShowingPanel() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w-1", cgWindowID: 701, pid: 10, appName: "Safari", title: "One", lastActivatedAt: now, zOrderIndex: 0),
            Self.makeCandidate(id: "w-2", cgWindowID: 702, pid: 20, appName: "Xcode", title: "Two", lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 1),
        ]
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .granted
        let store = MockPreferencesStore()
        store.storedNormalDisplayStyle = .capture
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService
        )
        coordinator.start()

        hotKeyMonitor.simulateEvent(.triggerPressed(isShiftPressed: false))
        #expect(coordinator.switcherViewModel.mode == .normal)
        #expect(coordinator.switcherViewModel.isPanelVisible == false)
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        hotKeyMonitor.simulateEvent(.modifierReleased)
        #expect(coordinator.switcherViewModel.mode == .inactive)
        #expect(coordinator.switcherViewModel.isPanelVisible == false)
        #expect(windowService.activatedWindows.map(\.id) == ["w-2"])
        #expect(captureService.capturedRequestWindowIDs.isEmpty)
    }
}
