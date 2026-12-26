import Foundation
import Testing
@testable import WintchCore

/// ライブ前面表示・切り替え確定直後の遅延 OS 通知ガード、同一アプリ複数窓の切り替え計画、
/// およびスイッチャー起動時の現在最前面ウィンドウ整合による直前ウィンドウ復帰を検証するテストスイート
@Suite("WindowMRUGuard・同一アプリ複数窓クイック復帰テスト")
struct WindowMRUGuardTests {
    /// テスト用の WindowEntry を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ識別子
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリ名
    ///   - title: ウィンドウタイトル
    ///   - isOnScreen: 現在スペース表示中か
    ///   - isMinimized: 最小化状態か
    ///   - date: 最終アクティブ日時
    ///   - zOrderIndex: Z オーダー
    /// - Returns: 生成された WindowEntry
    private static func makeEntry(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleIdentifier: String = "com.example.browser",
        appName: String = "Browser",
        title: String,
        isOnScreen: Bool = true,
        isMinimized: Bool = false,
        date: Date? = nil,
        zOrderIndex: Int = 0
    ) -> WindowEntry {
        WindowEntry(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: appName,
            windowTitle: title,
            isMinimized: isMinimized,
            isOnScreen: isOnScreen,
            lastActivatedAt: date,
            zOrderIndex: zOrderIndex
        )
    }

    /// テスト用の RawWindowCandidate を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ識別子
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリ名
    ///   - title: ウィンドウタイトル
    ///   - layer: ウィンドウレイヤー
    ///   - isOnScreen: 現在スペース表示中か
    ///   - isMinimized: 最小化状態か
    ///   - date: 最終アクティブ日時
    ///   - zOrderIndex: Z オーダー
    /// - Returns: 生成された RawWindowCandidate
    private static func makeCandidate(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleIdentifier: String = "com.example.browser",
        appName: String = "Browser",
        title: String,
        layer: Int = 0,
        isOnScreen: Bool = true,
        isMinimized: Bool = false,
        date: Date? = nil,
        zOrderIndex: Int = 0
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: appName,
            title: title,
            layer: layer,
            bounds: WindowBounds(x: 100, y: 100, width: 900, height: 650),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: isMinimized,
            axRole: "AXWindow",
            axSubrole: layer == 0 ? "AXStandardWindow" : "AXFloatingWindow",
            hasAXInfo: true,
            isOnScreen: isOnScreen,
            lastActivatedAt: date,
            zOrderIndex: zOrderIndex
        )
    }

    /// ライブ前面表示後に別ウィンドウへ確定した際、直前にプレビュー通過したウィンドウの遅延通知のみ抑止し、
    /// 確定先自身やユーザーが後から操作した無関係ウィンドウの通知は通すことを検証する
    @Test("WindowMRUSuppressionGuard は確定後に直前プレビュー対象の遅延通知を抑止し確定先と別窓操作を通す")
    func guardSuppressesStalePreviewNotificationAfterConfirmedActivation() {
        var guardState = WindowMRUSuppressionGuard()
        let t0 = ContinuousClock.now
        let grace = Duration.milliseconds(350)

        let w1 = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-1", cgWindowID: 1001)
        let w2 = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-2", cgWindowID: 1002)
        let w3 = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-3", cgWindowID: 1003)
        let otherApp = WindowMRUNotificationTarget(pid: 200, windowID: "ax-200-1", cgWindowID: 2001)

        // ライブ前面表示で w2 -> w3 と通過している間は全通知を抑止する
        guardState.beginLivePreview(for: w2)
        guardState.beginLivePreview(for: w3)
        #expect(guardState.shouldSuppressNotification(w1, now: t0) == true)
        #expect(guardState.shouldSuppressNotification(w2, now: t0) == true)
        #expect(guardState.shouldSuppressNotification(w3, now: t0) == true)
        #expect(guardState.shouldSuppressNotification(otherApp, now: t0) == true)

        // w2 で切り替え確定（既アクティブアプリ内の直接前面化のため同アプリ別窓の一律抑止は不要）
        let tConfirm = t0 + .milliseconds(50)
        guardState.recordConfirmedActivation(
            confirmedTarget: w2,
            suppressSamePIDOtherWindows: false,
            now: tConfirm,
            graceDuration: grace
        )

        let tDelayed = tConfirm + .milliseconds(30)
        // 確定先 w2 自身の通知は通す
        #expect(guardState.shouldSuppressNotification(w2, now: tDelayed) == false)
        // 直前にプレビュー通過した w3 の遅延通知は抑止し、MRU 汚染を防ぐ
        #expect(guardState.shouldSuppressNotification(w3, now: tDelayed) == true)
        // プレビューしていない同アプリの別窓 w1 や別アプリは抑止しない
        #expect(guardState.shouldSuppressNotification(w1, now: tDelayed) == false)
        #expect(guardState.shouldSuppressNotification(otherApp, now: tDelayed) == false)
        // 保護期間内は確定先 w2 が activeConfirmedTarget として保持される
        #expect(guardState.activeConfirmedTarget(now: tDelayed) == w2)

        // 保護期間経過後は w3 も抑止解除される
        let tExpired = tConfirm + grace + .milliseconds(10)
        #expect(guardState.shouldSuppressNotification(w3, now: tExpired) == false)
        #expect(guardState.activeConfirmedTarget(now: tExpired) == nil)
    }

    /// app.activate() 並走を伴う切り替え確定では、同アプリの旧キーウィンドウへの一瞬のフォーカス割り込みを抑止しつつ、
    /// 確定先自身や他アプリへのユーザー操作は通すことを検証する
    @Test("WindowMRUSuppressionGuard は app.activate() 並走時の同アプリ別窓割り込み通知を抑止する")
    func guardSuppressesSamePIDOtherWindowInterruptWhenAppActivateRuns() {
        var guardState = WindowMRUSuppressionGuard()
        let t0 = ContinuousClock.now
        let grace = Duration.milliseconds(350)

        let wTarget = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-target", cgWindowID: 1010)
        let wOldKey = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-oldkey", cgWindowID: 1011)
        let appOnly = WindowMRUNotificationTarget(pid: 100)
        let otherApp = WindowMRUNotificationTarget(pid: 200, windowID: "ax-200-1", cgWindowID: 2001)

        guardState.recordConfirmedActivation(
            confirmedTarget: wTarget,
            suppressSamePIDOtherWindows: true,
            now: t0,
            graceDuration: grace
        )

        let tSoon = t0 + .milliseconds(25)
        // 確定先自身は通す
        #expect(guardState.shouldSuppressNotification(wTarget, now: tSoon) == false)
        // 同じアプリの旧キー窓およびウィンドウ未特定のアプリ通知は抑止する
        #expect(guardState.shouldSuppressNotification(wOldKey, now: tSoon) == true)
        #expect(guardState.shouldSuppressNotification(appOnly, now: tSoon) == true)
        // 他アプリへのユーザー操作は通す
        #expect(guardState.shouldSuppressNotification(otherApp, now: tSoon) == false)

        // ユーザーが別アプリへ切り替えた通知を受理したら確定先優先保護を即解除する
        guardState.noteAcceptedUserActivation(of: otherApp, now: tSoon)
        #expect(guardState.activeConfirmedTarget(now: tSoon) == nil)
    }

    /// ライブ前面表示キャンセル復元後の猶予期間中でも、プレビュー対象・復元先以外のウィンドウへ
    /// ユーザーが意図的にフォーカスを移した通知は抑止されないことを検証する
    @Test("キャンセル後の猶予期間中でもユーザーが意図的に選択した別ウィンドウの MRU 更新は欠落しない")
    func guardAllowsIntentionalOtherWindowFocusDuringPostCancelGrace() {
        var guardState = WindowMRUSuppressionGuard()
        let t0 = ContinuousClock.now
        let grace = Duration.milliseconds(350)

        let wOriginal = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-orig", cgWindowID: 1101)
        let wPreviewed = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-prev", cgWindowID: 1102)
        let wThirdSameApp = WindowMRUNotificationTarget(pid: 100, windowID: "ax-100-third", cgWindowID: 1103)
        let wOtherApp = WindowMRUNotificationTarget(pid: 200, windowID: "ax-200-1", cgWindowID: 2101)

        guardState.beginLivePreview(for: wPreviewed)
        let tCancel = t0 + .milliseconds(40)
        guardState.endLivePreview(
            additionalSuppressedTarget: wOriginal,
            now: tCancel,
            graceDuration: grace
        )

        let tClick = tCancel + .milliseconds(60)
        // プレビュー対象・復元先由来の遅延通知は抑止する
        #expect(guardState.shouldSuppressNotification(wPreviewed, now: tClick) == true)
        #expect(guardState.shouldSuppressNotification(wOriginal, now: tClick) == true)
        // 同じアプリの別窓や他アプリへの意図的なフォーカス移動は抑止しない
        #expect(guardState.shouldSuppressNotification(wThirdSameApp, now: tClick) == false)
        #expect(guardState.shouldSuppressNotification(wOtherApp, now: tClick) == false)
    }

    /// makeActivationPlan が現在スペース上のウィンドウ切り替え時に Chrome / Electron 系でも確実に前面化されるよう
    /// 常に app.activate() と raiseAXWindow() を併用し、メニュー遷移成功時のみ並走を抑止することを検証する
    @Test("WindowService.makeActivationPlan は現在スペース切替で常に app.activate と raiseAXWindow を併用する")
    func makeActivationPlanAlwaysActivatesAppForCurrentSpaceWindow() {
        let currentSpacePlan = WindowService.makeActivationPlan(
            hasTargetAX: true,
            isPresentInCurrentSpace: true,
            menuNavigationSucceeded: false
        )
        #expect(currentSpacePlan.shouldActivateApplicationImmediately == true)
        #expect(currentSpacePlan.shouldRaiseTargetAXImmediately == true)
        #expect(currentSpacePlan.usesSteppedSpaceFollowUp == false)

        let menuSucceededPlan = WindowService.makeActivationPlan(
            hasTargetAX: true,
            isPresentInCurrentSpace: false,
            menuNavigationSucceeded: true
        )
        #expect(menuSucceededPlan.shouldActivateApplicationImmediately == false)
        #expect(menuSucceededPlan.shouldRaiseTargetAXImmediately == false)
        #expect(menuSucceededPlan.usesSteppedSpaceFollowUp == true)
    }

    /// resolvePreferredFrontmostWindowID が極小・AX 未捕捉の内部補助ウィンドウを除外し、
    /// 通常レイヤー優先・確定直後ターゲット優先で最前面通常ウィンドウを解決することを検証する
    @Test("WindowService.resolvePreferredFrontmostWindowID は補助窓を除外し通常レイヤーと確定直後ターゲットを優先解決する")
    func resolvePreferredFrontmostWindowIDPrioritizesNormalLayerAndActiveConfirmedTarget() {
        let tinyHelper = RawWindowCandidate(
            id: "cg-tiny-helper",
            cgWindowID: 2999,
            pid: 100,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1, height: 1),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: false,
            axRole: nil,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            lastActivatedAt: nil,
            zOrderIndex: 0
        )
        let cgOverlay = RawWindowCandidate(
            id: "cg-overlay",
            cgWindowID: 3000,
            pid: 100,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 400, height: 300),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: false,
            axRole: nil,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            lastActivatedAt: nil,
            zOrderIndex: 1
        )
        let candidates = [
            tinyHelper,
            cgOverlay,
            Self.makeCandidate(id: "floating-palette", cgWindowID: 3001, pid: 100, title: "Inspector", layer: 3, isOnScreen: true, zOrderIndex: 2),
            Self.makeCandidate(id: "normal-front", cgWindowID: 3002, pid: 100, title: "Main Doc", layer: 0, isOnScreen: true, zOrderIndex: 3),
            Self.makeCandidate(id: "normal-second", cgWindowID: 3003, pid: 100, title: "Second Doc", layer: 0, isOnScreen: true, zOrderIndex: 4)
        ]

        // 通常時は極小補助窓・AX 未捕捉オーバーレイ・フローティング補助窓（layer == 3）を避け、通常レイヤー最小 Z オーダーの実 AX ウィンドウを返す
        #expect(
            WindowService.resolvePreferredFrontmostWindowID(
                from: candidates,
                frontmostPID: 100,
                activeConfirmedTarget: nil
            ) == "normal-front"
        )

        // 切り替え確定直後の保護期間内は WindowServer の Z オーダー反映遅延を吸収して確定対象を優先する
        let confirmed = WindowMRUNotificationTarget(pid: 100, windowID: "normal-second", cgWindowID: 3003)
        #expect(
            WindowService.resolvePreferredFrontmostWindowID(
                from: candidates,
                frontmostPID: 100,
                activeConfirmedTarget: confirmed
            ) == "normal-second"
        )

        // 最前面 PID が nil（非通常アプリ等）のときは nil を返す
        #expect(
            WindowService.resolvePreferredFrontmostWindowID(
                from: candidates,
                frontmostPID: nil,
                activeConfirmedTarget: confirmed
            ) == nil
        )
    }

    /// `.optionAll` の並び順が実際の重なり順と逆転している環境（Chrome / VS Code の複数ウィンドウ等）でも、
    /// `.optionOnScreenOnly` の実前面順を合成して正確な Z オーダー配列へ整列することを検証する
    @Test("WindowService.orderCGWindowInfosByRealZOrder は optionOnScreenOnly の前面順を合成して正確な Z オーダーを復元する")
    func orderCGWindowInfosByRealZOrderRestoresTrueFrontToBackOrder() {
        let rect = CGRect(x: 100, y: 100, width: 1200, height: 800)
        // `.optionAll` 上では古い奥窓（318, 758）が実際の手前窓（35, 164）より前に並んでいる実機相当ケース
        let allInfos: [WindowService.CGWindowMeta] = [
            .init(windowID: 318, pid: 676, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true),
            .init(windowID: 758, pid: 669, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true),
            .init(windowID: 901, pid: 700, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: false),
            .init(windowID: 164, pid: 669, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true),
            .init(windowID: 35, pid: 676, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true),
            .init(windowID: 902, pid: 700, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: false)
        ]

        // `.optionOnScreenOnly` の実際の前面順: 35 -> 318 -> 164 -> 758
        let ordered = WindowService.orderCGWindowInfosByRealZOrder(
            allInfos: allInfos,
            onScreenWindowIDs: [35, 318, 164, 758]
        )
        #expect(ordered.map(\.windowID) == [35, 318, 164, 758, 901, 902])

        // オン画面一覧が空（取得失敗時等）は元の `.optionAll` 順を維持する
        let fallback = WindowService.orderCGWindowInfosByRealZOrder(
            allInfos: allInfos,
            onScreenWindowIDs: []
        )
        #expect(fallback.map(\.windowID) == allInfos.map(\.windowID))
    }

    /// WindowService のライブ前面表示→確定・キャンセル復元における対象限定ガードの連携を検証する
    @Test("WindowService はライブ前面表示後の確定およびキャンセル復元で対象限定の MRU 抑止を行う")
    @MainActor
    func windowServiceAppliesTargetedMRUSuppressionAcrossPreviewConfirmAndCancel() {
        let service = WindowService()
        service.livePreviewVerificationOverride = { _ in .eligible }
        service.livePreviewBringToFrontHandler = { _ in }

        let w1 = Self.makeEntry(id: "ax-100-1", cgWindowID: 4001, pid: 100, title: "Win 1")
        let w2 = Self.makeEntry(id: "ax-100-2", cgWindowID: 4002, pid: 100, title: "Win 2")
        let w3 = Self.makeEntry(id: "ax-100-3", cgWindowID: 4003, pid: 100, title: "Win 3")
        let t0 = ContinuousClock.now

        // 1. ライブ前面表示で w3 を通過したあと w2 で確定する
        #expect(service.previewWindow(w3, now: t0) == .eligible)
        let tConfirm = t0 + .milliseconds(40)
        service.recordConfirmedActivationForTesting(w2, suppressSamePIDOtherWindows: false, now: tConfirm)

        let tDelayed = tConfirm + .milliseconds(30)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w3.id, cgWindowID: w3.cgWindowID, now: tDelayed) == true)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w2.id, cgWindowID: w2.cgWindowID, now: tDelayed) == false)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w1.id, cgWindowID: w1.cgWindowID, now: tDelayed) == false)

        // 2. ライブ前面表示後に w1 へキャンセル復元した直後は、w1・w2 のみ抑止し w3 の意図的クリックは通す
        let t2 = tConfirm + .seconds(1)
        #expect(service.previewWindow(w2, now: t2) == .eligible)
        let tCancel = t2 + .milliseconds(40)
        #expect(service.restoreWindowAfterPreview(w1, now: tCancel) == true)

        let tUserClick = tCancel + .milliseconds(50)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w2.id, cgWindowID: w2.cgWindowID, now: tUserClick) == true)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w1.id, cgWindowID: w1.cgWindowID, now: tUserClick) == true)
        #expect(service.shouldSuppressMRUNotification(pid: 100, windowID: w3.id, cgWindowID: w3.cgWindowID, now: tUserClick) == false)
    }

    /// ステージマネージャ型（グルーピング OFF / ON 双方・短押しクイックスイッチ含む）で、
    /// 同一アプリの 3 ウィンドウ環境において現在最前面ウィンドウの MRU 更新が遅れていても
    /// Option+Tab 一瞬押しで 3 番目へ飛ばず直前のウィンドウへ正しく戻ることを検証する
    @Test("ステージマネージャ型（グルーピング OFF / ON 双方）で現在最前面ウィンドウ整合により直前のウィンドウへ戻る")
    @MainActor
    func stageManagerQuickSwitchReturnsToPreviousWindowForSameAppInBothGroupingModes() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        for isGrouped in [false, true] {
            let windowService = MockWindowService()
            // 同一アプリ（PID 100）に 3 枚のウィンドウがある状況:
            // - wCurrent (zOrder 0): 今まさに最前面で操作中のウィンドウ（MRU 更新遅延で日時が古い）
            // - wPrevious (zOrder 1): 直前まで使っていたウィンドウ（MRU 最新）
            // - wThird (zOrder 2): 3 番目のウィンドウ（MRU 2 番目）
            // 補正がなければ [wPrevious, wThird, wCurrent] となり初期選択が wThird に誤爆する
            windowService.stubbedCandidates = [
                Self.makeCandidate(
                    id: "w-previous",
                    cgWindowID: 5001,
                    pid: 100,
                    title: "Previous Window",
                    isOnScreen: true,
                    date: now.addingTimeInterval(-1),
                    zOrderIndex: 1
                ),
                Self.makeCandidate(
                    id: "w-third",
                    cgWindowID: 5002,
                    pid: 100,
                    title: "Third Window",
                    isOnScreen: true,
                    date: now.addingTimeInterval(-2),
                    zOrderIndex: 2
                ),
                Self.makeCandidate(
                    id: "w-current",
                    cgWindowID: 5003,
                    pid: 100,
                    title: "Current Frontmost Window",
                    isOnScreen: true,
                    date: now.addingTimeInterval(-20),
                    zOrderIndex: 0
                )
            ]
            windowService.stubbedFrontmostRegularApplicationPID = 100
            windowService.stubbedPreferredFrontmostWindowID = "w-current"

            let viewModel = SwitcherViewModel(
                windowService: windowService,
                hotKeyMonitor: MockHotKeyMonitor(),
                permissionService: MockAccessibilityPermissionService(),
                iconProvider: MockIconProvider(),
                screenRecordingPermissionService: MockScreenRecordingPermissionService(),
                windowCaptureService: MockWindowCaptureService(),
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isNormalSwitcherGroupedByApp: isGrouped,
                stageManagerPreviewDebounceDuration: .milliseconds(100),
                normalPanelPresentationDelay: .milliseconds(120)
            )

            // Option + Tab を一瞬押してすぐ離す（短押しクイックスイッチ）
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            #expect(viewModel.entries.map(\.id) == ["w-current", "w-previous", "w-third"])
            #expect(viewModel.selectedIndex == 1)
            #expect(viewModel.entries[viewModel.selectedIndex].id == "w-previous")

            viewModel.handleHotKeyEvent(.modifierReleased)
            #expect(windowService.activatedWindows.map(\.id) == ["w-previous"])
        }
    }

    /// グルーピング ON で複数アプリ＋同一アプリ複数ウィンドウが混在する環境でも、
    /// 現在最前面ウィンドウ整合後に MRU 2 番目（別アプリまたは同アプリの直前ウィンドウ）が初期選択されることを検証する
    @Test("グルーピング ON で他アプリ混在時でも現在最前面ウィンドウ整合により MRU 2 番目が初期選択される")
    @MainActor
    func groupedStageManagerSelectsSecondMRUWindowAcrossMultipleAppsAfterAlignment() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let windowService = MockWindowService()
        // アプリ A（PID 100）に 2 枚（A-current, A-old）、アプリ B（PID 200）に 1 枚（B-previous）
        // 本来は A-current が現在最前面、B-previous が直前ウィンドウ、A-old が 3 番目
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "b-previous",
                cgWindowID: 6001,
                pid: 200,
                bundleIdentifier: "com.example.terminal",
                appName: "Terminal",
                title: "Shell",
                isOnScreen: true,
                date: now.addingTimeInterval(-1),
                zOrderIndex: 1
            ),
            Self.makeCandidate(
                id: "a-old",
                cgWindowID: 6002,
                pid: 100,
                bundleIdentifier: "com.example.browser",
                appName: "Browser",
                title: "Old Tab",
                isOnScreen: true,
                date: now.addingTimeInterval(-2),
                zOrderIndex: 2
            ),
            Self.makeCandidate(
                id: "a-current",
                cgWindowID: 6003,
                pid: 100,
                bundleIdentifier: "com.example.browser",
                appName: "Browser",
                title: "Current Tab",
                isOnScreen: true,
                date: now.addingTimeInterval(-30),
                zOrderIndex: 0
            )
        ]
        windowService.stubbedFrontmostRegularApplicationPID = 100
        windowService.stubbedPreferredFrontmostWindowID = "a-current"

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: true,
            stageManagerPreviewDebounceDuration: .milliseconds(100),
            normalPanelPresentationDelay: .milliseconds(120)
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        // グルーピング表示順は [a-current, a-old, b-previous] になるが、
        // MRU 2 番目である b-previous（index == 2）が正しく初期選択されること
        #expect(viewModel.entries.map(\.id) == ["a-current", "a-old", "b-previous"])
        #expect(viewModel.selectedIndex == 2)

        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(windowService.activatedWindows.map(\.id) == ["b-previous"])
    }
}
