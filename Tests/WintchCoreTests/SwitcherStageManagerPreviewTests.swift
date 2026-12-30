import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import WintchCore

/// ステージマネージャ型のライブ前面表示・リアルタイム再検証・標準キャプチャ解像度統一を検証するテストスイート
@Suite("ステージマネージャ型ライブ前面表示・解像度ポリシーテスト")
struct SwitcherStageManagerPreviewTests {
    /// テスト用のダミーウィンドウ項目を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CGWindow ID
    ///   - pid: プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - isMinimized: 最小化状態かどうか
    ///   - isOnScreen: 現在スペース上で画面表示中かどうか
    ///   - date: 最終アクティブ日時
    /// - Returns: 構築された `WindowEntry`
    private static func makeEntry(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleIdentifier: String = "com.example.app",
        appName: String,
        title: String,
        isMinimized: Bool = false,
        isOnScreen: Bool? = true,
        date: Date = Date()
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
            lastActivatedAt: date
        )
    }

    /// テスト用の生ウィンドウ候補を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CGWindow ID
    ///   - pid: プロセス ID
    ///   - bundleIdentifier: バンドル識別子
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - isMinimized: 最小化状態かどうか
    ///   - isOnScreen: 現在スペース上で画面表示中かどうか
    ///   - date: 最終アクティブ日時
    ///   - zOrderIndex: Z オーダー順
    /// - Returns: 構築された `RawWindowCandidate`
    private static func makeCandidate(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleIdentifier: String,
        appName: String,
        title: String,
        isMinimized: Bool = false,
        isOnScreen: Bool? = true,
        date: Date,
        zOrderIndex: Int = 0
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: appName,
            title: title,
            layer: 0,
            bounds: WindowBounds(x: 100, y: 100, width: 1200, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: isMinimized,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: isOnScreen,
            lastActivatedAt: date,
            zOrderIndex: zOrderIndex
        )
    }

    /// 指定サイズのダミーサムネイル画像を生成するヘルパー
    /// - Parameter size: 画像サイズ（ポイント）
    /// - Returns: テスト用の `NSImage`
    private static func makeDummyImage(size: CGSize) -> NSImage {
        NSImage(size: size)
    }

    /// 並列テスト負荷下でもフレークしないよう、共通ヘルパー経由で最小確認回数・上限時間付き待機を行う
    /// - Parameters:
    ///   - timeout: 最大待機時間（既定値 25 秒・並列 UI テストによる MainActor 待機を吸収）
    ///   - condition: 成立を確認する判定クロージャ
    @MainActor
    private static func waitUntil(
        timeout: Duration = .seconds(25),
        condition: @MainActor () -> Bool
    ) async {
        await AsyncTestWaiter.waitUntil(
            timeout: timeout,
            interval: .milliseconds(10),
            condition: condition
        )
    }

    /// モード・表示形式・起動種別・ウィンドウ状態に応じたプレビュー方式判定を網羅検証する
    @Test("StageManagerPreviewPolicy.resolveAction がモード・起動種別・ウィンドウ状態に応じて正確な動作を返す")
    func resolvePreviewActionAcrossModesAndStates() {
        let onScreen = Self.makeEntry(
            id: "w-on",
            cgWindowID: 101,
            pid: 10,
            appName: "Safari",
            title: "Docs",
            isMinimized: false,
            isOnScreen: true
        )
        let otherSpace = Self.makeEntry(
            id: "w-other",
            cgWindowID: 102,
            pid: 11,
            appName: "Xcode",
            title: "Project",
            isMinimized: false,
            isOnScreen: false
        )
        let unknownOnScreen = Self.makeEntry(
            id: "w-nil",
            cgWindowID: 103,
            pid: 12,
            appName: "Notes",
            title: "Memo",
            isMinimized: false,
            isOnScreen: nil
        )
        let minimized = Self.makeEntry(
            id: "w-min",
            cgWindowID: 104,
            pid: 13,
            appName: "Finder",
            title: "Downloads",
            isMinimized: true,
            isOnScreen: false
        )

        let onScreenResult = WindowSearchResult(entry: onScreen)
        let otherSpaceResult = WindowSearchResult(entry: otherSpace)
        let unknownResult = WindowSearchResult(entry: unknownOnScreen)
        let minimizedResult = WindowSearchResult(entry: minimized)

        // 通常スイッチャー（ステージマネージャ型・通常起動）: 現在スペースの実表示中ウィンドウのみライブ前面表示
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: onScreenResult
            ) == .liveBringToFront(onScreen)
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: otherSpaceResult
            ) == .none
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: unknownResult
            ) == .none
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: minimizedResult
            ) == .none
        )

        // 通常スイッチャー（ステージマネージャ型・ファイルドラッグ起動）: ドラッグ保護のため常に .none
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: true,
                selectedWindowResult: onScreenResult
            ) == .none
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: true,
                selectedWindowResult: otherSpaceResult
            ) == .none
        )

        // 検索ランチャー（ステージマネージャ型）: 入力フォーカス・IME 保護のためウィンドウ候補・空状態いずれも常に .none
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: onScreenResult
            ) == .none
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: minimizedResult
            ) == .none
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: nil
            ) == .none
        )

        // 非ステージマネージャ型および非表示時は常に .none
        for style: SwitcherDisplayStyle in [.list, .icon, .capture] {
            #expect(
                StageManagerPreviewPolicy.resolveAction(
                    mode: .normal,
                    normalDisplayStyle: style,
                    launcherDisplayStyle: .stageManager,
                    isDragSession: false,
                    selectedWindowResult: onScreenResult
                ) == .none
            )
        }
        for style: LauncherDisplayStyle in [.list, .capture] {
            #expect(
                StageManagerPreviewPolicy.resolveAction(
                    mode: .launcher,
                    normalDisplayStyle: .stageManager,
                    launcherDisplayStyle: style,
                    isDragSession: false,
                    selectedWindowResult: onScreenResult
                ) == .none
            )
        }
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .inactive,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: onScreenResult
            ) == .none
        )
    }

    /// 全キャプチャ使用表示形式でキャプチャ上限解像度が標準サイズ（432×270px）に統一されていることを検証する
    @Test("StageManagerPreviewPolicy.captureMaxPixelSize がステージマネージャ型を含め常に標準サイズ 432×270px を返す")
    func captureMaxPixelSizePolicy() {
        let expected = CGSize(width: 432, height: 270)
        for normalStyle in SwitcherDisplayStyle.allCases {
            for launcherStyle in LauncherDisplayStyle.allCases {
                #expect(
                    StageManagerPreviewPolicy.captureMaxPixelSize(
                        normalDisplayStyle: normalStyle,
                        launcherDisplayStyle: launcherStyle
                    ) == expected
                )
            }
        }
    }

    /// 通常スイッチャー（ステージマネージャ型）のデバウンス発動・ライブ前面化・resignKey 抑止・別スペース無操作・Esc 復元・瞬時キャンセルを検証する
    @Test("通常スイッチャー（ステージマネージャ型）でデバウンス後にライブ前面化し、resignKey 抑止と Esc 復元が機能する")
    @MainActor
    func normalStageManagerLivePreviewDebounceResignGuardAndCancelRestore() async throws {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-orig",
                cgWindowID: 201,
                pid: 10,
                bundleIdentifier: "com.example.a",
                appName: "AppA",
                title: "Original",
                isOnScreen: true,
                date: now.addingTimeInterval(30),
                zOrderIndex: 0
            ),
            Self.makeCandidate(
                id: "w-second",
                cgWindowID: 202,
                pid: 11,
                bundleIdentifier: "com.example.b",
                appName: "AppB",
                title: "Second",
                isOnScreen: true,
                date: now.addingTimeInterval(20),
                zOrderIndex: 1
            ),
            Self.makeCandidate(
                id: "w-other-space",
                cgWindowID: 203,
                pid: 12,
                bundleIdentifier: "com.example.c",
                appName: "AppC",
                title: "Remote Space",
                isOnScreen: false,
                date: now.addingTimeInterval(10),
                zOrderIndex: 2
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .milliseconds(40)
        )

        var keyRestoreCount = 0
        var didVerifyResignSuppressionImmediately = false
        viewModel.onPanelKeyRestoreWithoutActivationNeeded = {
            keyRestoreCount += 1
            // ライブ前面化直後の同一同期ターンで .resignedActive 抑止を検証し、並列テスト負荷による猶予期限切れを防ぐ
            if !didVerifyResignSuppressionImmediately {
                didVerifyResignSuppressionImmediately = true
                viewModel.cancel(reason: .resignedActive)
            }
        }

        // 1. 瞬時起動 → デバウンス前に即キャンセルした場合はライブ前面化も復元も起きないこと
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(windowService.previewedWindows.isEmpty)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)

        // 2. 再起動してデバウンス経過を待つと、初期選択（MRU 2 番目 w-second）がライブ前面化され、
        //    直後の .resignedActive も抑止されてパネルが開いたまま維持されること
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { windowService.previewedWindows.count == 1 }
        #expect(windowService.previewedWindows.map(\.id) == ["w-second"])
        #expect(didVerifyResignSuppressionImmediately == true)
        #expect(viewModel.mode == .normal)
        #expect(keyRestoreCount >= 1)

        // 3. 別スペースウィンドウ（w-other-space）へ移動してもライブ前面化は追加実行されず、安全に選択継続できること
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        try? await Task.sleep(for: .milliseconds(70))
        #expect(windowService.previewedWindows.map(\.id) == ["w-second"])
        #expect(viewModel.mode == .normal)

        // 4. 同スペースウィンドウ（w-second）へ戻って Esc キャンセルすると起動時の元ウィンドウ（w-orig）へ復元されること
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 1)
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.restoredAfterPreviewWindows.map(\.id) == ["w-orig"])
        #expect(windowService.activatedWindows.isEmpty)
    }

    /// ライブ前面化後の確定操作では復元を行わず対象ウィンドウのみを通常アクティブ化することを検証する
    @Test("ライブ前面化後に確定した場合は復元せず選択ウィンドウをアクティブ化する")
    @MainActor
    func confirmAfterLivePreviewActivatesWithoutRestoringOriginal() async throws {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-1",
                cgWindowID: 301,
                pid: 10,
                bundleIdentifier: "com.example.a",
                appName: "AppA",
                title: "First",
                isOnScreen: true,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-2",
                cgWindowID: 302,
                pid: 11,
                bundleIdentifier: "com.example.b",
                appName: "AppB",
                title: "Second",
                isOnScreen: true,
                date: now.addingTimeInterval(10)
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(windowService.previewedWindows.map(\.id) == ["w-2"])

        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.activatedWindows.map(\.id) == ["w-2"])
    }

    /// 検索ランチャーおよびファイルドラッグ起動（ステージマネージャ型）ではライブ前面化を一切行わず安全に操作継続できることを検証する
    @Test("検索ランチャーおよびファイルドラッグ起動（ステージマネージャ型）ではライブ前面化を行わず左サイド表示のみで操作継続する")
    @MainActor
    func launcherAndDragSessionDoNotLiveBringToFront() async throws {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-on",
                cgWindowID: 401,
                pid: 20,
                bundleIdentifier: "com.example.alpha",
                appName: "Alpha",
                title: "Main Window",
                isOnScreen: true,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-min",
                cgWindowID: 402,
                pid: 21,
                bundleIdentifier: "com.example.beta",
                appName: "Beta",
                title: "Minimized Window",
                isMinimized: true,
                isOnScreen: false,
                date: now.addingTimeInterval(10)
            )
        ]
        let installedAppService = MockInstalledAppService()
        installedAppService.stubbedApps = [
            LaunchableApp(
                displayName: "Gamma",
                bundleIdentifier: "com.example.gamma",
                bundleURL: URL(fileURLWithPath: "/Applications/Gamma.app")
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
            isNormalSwitcherGroupedByApp: false,
            isLauncherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        // 1. 検索ランチャー起動: 同スペースウィンドウ・最小化ウィンドウ・アプリ起動候補・空状態のいずれもライブ前面化しないこと
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(windowService.previewedWindows.isEmpty)

        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.previewedWindows.isEmpty)

        viewModel.updateSearchQuery("Gamma")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(windowService.previewedWindows.isEmpty)

        viewModel.updateSearchQuery("NoMatchKeyword")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.isEmpty)
        #expect(windowService.previewedWindows.isEmpty)

        viewModel.cancel()

        // 2. ファイルドラッグ起動セッション: 最小化・同スペースウィンドウのいずれを選択してもライブ前面化しないこと
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(windowService.previewedWindows.isEmpty)

        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 0)
        #expect(windowService.previewedWindows.isEmpty)
    }

    /// キャプチャ表示型・ステージマネージャ型のすべてで標準解像度上限（432×270px）でキャプチャ要求されることを検証する
    @Test("キャプチャ表示型・ステージマネージャ型のいずれでも標準サイズ 432×270px でキャプチャ要求される")
    @MainActor
    func captureRequestsUseStandardResolutionForStageManager() async throws {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-1",
                cgWindowID: 501,
                pid: 30,
                bundleIdentifier: "com.example.a",
                appName: "AppA",
                title: "Doc",
                isOnScreen: true,
                date: now
            )
        ]
        let captureService = MockWindowCaptureService()
        let expectedSize = CGSize(width: 432, height: 270)

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            launcherDisplayStyle: .list,
            stageManagerPreviewDebounceDuration: .zero
        )

        // 1. 従来のキャプチャ表示型では 432×270
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { captureService.capturedRequestMaxPixelSizes.count == 1 }
        #expect(captureService.capturedRequestMaxPixelSizes.last == expectedSize)
        viewModel.cancel()

        // 2. 通常スイッチャーをステージマネージャ型へ切り替えても 432×270 に統一
        viewModel.updateNormalDisplayStyle(.stageManager)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { captureService.capturedRequestMaxPixelSizes.count == 2 }
        #expect(captureService.capturedRequestMaxPixelSizes.last == expectedSize)
        viewModel.cancel()

        // 3. 検索ランチャーをステージマネージャ型へ切り替えても 432×270 に統一
        viewModel.updateLauncherDisplayStyle(.stageManager)
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await Self.waitUntil { captureService.capturedRequestMaxPixelSizes.count == 3 }
        #expect(captureService.capturedRequestMaxPixelSizes.last == expectedSize)
        viewModel.cancel()
    }

    /// WindowService のライブプレビュー用 MRU 抑止状態と猶予期限・確定時即時解除・未検証時の安全スキップを検証する
    @Test("WindowService のライブプレビュー MRU 抑止状態が preview・restore・activate で仕様通りに遷移し未検証対象をスキップする")
    @MainActor
    func windowServiceLivePreviewMRUSuppressionLifecycle() {
        let service = WindowService()
        var broughtToFrontIDs: [String] = []
        service.livePreviewBringToFrontHandler = { entry in
            broughtToFrontIDs.append(entry.id)
        }
        let dummyEntry = Self.makeEntry(
            id: "w-mru",
            cgWindowID: 601,
            pid: 999_999,
            appName: "NonExistentApp",
            title: "Test",
            isOnScreen: true
        )

        #expect(service.isLivePreviewMRUSuppressionActive() == false)

        // 実在・現在スペース表示中と確証できない対象は前面化も MRU 抑止も実行しないこと
        let unverifiedResult = service.previewWindow(dummyEntry)
        #expect(unverifiedResult == .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil))
        #expect(service.isLivePreviewMRUSuppressionActive() == false)
        #expect(broughtToFrontIDs.isEmpty)

        // 現在スペース実表示中と確証できた対象のみライブ前面化し、MRU 抑止を ON にすること
        service.livePreviewVerificationOverride = { _ in .eligible }
        #expect(service.previewWindow(dummyEntry) == .eligible)
        #expect(service.isLivePreviewMRUSuppressionActive() == true)
        #expect(broughtToFrontIDs == ["w-mru"])

        // 復元時は猶予期間内のみ抑止 ON、猶予経過後は自動で OFF
        let restoreTime = ContinuousClock.now
        #expect(service.restoreWindowAfterPreview(dummyEntry, now: restoreTime) == true)
        #expect(broughtToFrontIDs == ["w-mru", "w-mru"])
        #expect(service.isLivePreviewMRUSuppressionActive(now: restoreTime) == true)
        #expect(
            service.isLivePreviewMRUSuppressionActive(
                now: restoreTime + WindowService.livePreviewSuppressionGraceDuration + .milliseconds(10)
            ) == false
        )

        // 確定（activateWindow）時はライブ前面表示セッションを終了して確定先自身の抑止を即座に解除し、
        // 同アプリ別窓への割り込み保護も猶予期間経過後に自動解除されること
        #expect(service.previewWindow(dummyEntry) == .eligible)
        #expect(service.isLivePreviewMRUSuppressionActive() == true)
        let activateTime = ContinuousClock.now
        service.activateWindow(dummyEntry)
        #expect(
            service.shouldSuppressMRUNotification(
                pid: dummyEntry.pid,
                windowID: dummyEntry.id,
                cgWindowID: dummyEntry.cgWindowID,
                now: activateTime
            ) == false
        )
        #expect(
            service.isLivePreviewMRUSuppressionActive(
                now: activateTime + WindowService.livePreviewSuppressionGraceDuration + .milliseconds(10)
            ) == false
        )
    }

    /// ステージマネージャ型で選択中ウィンドウがリアルタイム除外された際に次の候補へ安全に追従することを検証する
    @Test("ステージマネージャ型で選択中ウィンドウがリアルタイム除外された際に次の候補へ安全に追従する")
    @MainActor
    func livePreviewAndSelectionUpdateOnRealtimeWindowRemoval() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-1",
                cgWindowID: 801,
                pid: 50,
                bundleIdentifier: "com.example.one",
                appName: "One",
                title: "First OnScreen",
                isOnScreen: true,
                date: now.addingTimeInterval(30)
            ),
            Self.makeCandidate(
                id: "w-2",
                cgWindowID: 802,
                pid: 51,
                bundleIdentifier: "com.example.two",
                appName: "Two",
                title: "Second Remote",
                isOnScreen: false,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-3",
                cgWindowID: 803,
                pid: 52,
                bundleIdentifier: "com.example.three",
                appName: "Three",
                title: "Third OnScreen",
                isOnScreen: true,
                date: now.addingTimeInterval(10)
            )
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
            isLauncherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        // 通常スイッチャー: 初期選択は別スペースの w-2（ライブ前面化なし）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.previewedWindows.isEmpty)

        // 選択中の w-2 が外部から閉じられると次の現在スペース実表示中ウィンドウ w-3 へ追従してライブ前面化されること
        windowService.simulateWindowClosed(windowID: "w-2", cgWindowID: 802, pid: 51)
        #expect(viewModel.displayedResults.map(\.entry.id) == ["w-1", "w-3"])
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.previewedWindows.map(\.id) == ["w-3"])
        viewModel.cancel()

        // 検索ランチャー: 全ウィンドウが閉じられてもライブ前面化なしで安全に 0 件状態を維持すること
        windowService.previewedWindows.removeAll()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(windowService.previewedWindows.isEmpty)

        windowService.simulateWindowClosed(windowID: "w-1", cgWindowID: 801, pid: 50)
        windowService.simulateWindowClosed(windowID: "w-2", cgWindowID: 802, pid: 51)
        windowService.simulateWindowClosed(windowID: "w-3", cgWindowID: 803, pid: 52)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.displayedResults.isEmpty)
        #expect(windowService.previewedWindows.isEmpty)
    }

    /// 外周に透明余白（レターボックス・影余白）を含むキャプチャ画像が可視領域へ正確にトリミングされることを検証する
    @Test("WindowCaptureService.materializeAndValidateCapturedImage が外周の透明帯を除去して正確な可視矩形へトリミングする")
    func materializeTrimsOuterTransparentMarginsWithoutFlipping() throws {
        // 160×120 のキャンバス内で、左上 (x: 10..<110, y: 20..<90)［100×70］のみ不透明な画像を生成（右 50px・下 30px・左 10px・上 20px が透明）
        let width = 160
        let height = 120
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))

        // CGContext 座標系は左下原点のため、上端 20px〜下端 30px（上原点 y: 20..<90）に対応する矩形を赤で塗る
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 10, y: 30, width: 100, height: 70))
        // 上辺（上原点 y: 20 付近）のみ青ラインを入れて上下反転していないことも確認する
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 10, y: 95, width: 100, height: 5))

        let sourceImage = try #require(context.makeImage())
        let result = WindowCaptureService.materializeAndValidateCapturedImage(sourceImage)

        guard case let .valid(trimmed) = result else {
            Issue.record("有効な可視画像が .valid として返されませんでした")
            return
        }
        #expect(trimmed.width == 100)
        #expect(trimmed.height == 70)

        // トリミング後画像の上端行（y = 0）が青（B > 200, R < 20）、下端行（y = 69）が赤（R > 200, B < 20）であることを検証
        let verifyContext = try #require(
            CGContext(
                data: nil,
                width: trimmed.width,
                height: trimmed.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        verifyContext.draw(trimmed, in: CGRect(x: 0, y: 0, width: trimmed.width, height: trimmed.height))
        let verifyData = try #require(verifyContext.data)
        let pixels = verifyData.bindMemory(to: UInt8.self, capacity: verifyContext.bytesPerRow * trimmed.height)

        let topPixelOffset = 0 * verifyContext.bytesPerRow + 50 * 4
        #expect(pixels[topPixelOffset + 0] < 20)
        #expect(pixels[topPixelOffset + 2] > 200)
        #expect(pixels[topPixelOffset + 3] > 200)

        let bottomPixelOffset = (trimmed.height - 1) * verifyContext.bytesPerRow + 50 * 4
        #expect(pixels[bottomPixelOffset + 0] > 200)
        #expect(pixels[bottomPixelOffset + 2] < 20)
        #expect(pixels[bottomPixelOffset + 3] > 200)
    }

    /// 左サイドの StageManagerWindowCardView.previewContent が縦長サムネイル時に幅いっぱいへ広がらず画像比率に一致することを検証する
    @Test("StageManagerWindowCardView.previewContent が縦長サムネイルでも実画像のアスペクト比に一致した幅で描画される")
    @MainActor
    func leftStageManagerCardPreviewContentFitsPortraitThumbnail() {
        let entry = Self.makeEntry(
            id: "w-settings",
            cgWindowID: 901,
            pid: 60,
            bundleIdentifier: "com.apple.systempreferences",
            appName: "システム設定",
            title: "画面収録とシステムオーディオ録音",
            isOnScreen: true
        )
        // システム設定のような縦長画像（幅:高さ = 200:268 → previewHeight 104pt 時の幅は約 78pt）
        let portraitThumbnail = Self.makeDummyImage(size: CGSize(width: 200, height: 268))
        let maxPreviewWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            isMultiWindowGroup: false
        )
        let expectedWidth = SwitcherStageManagerLayout.fittedThumbnailSize(
            imageSize: portraitThumbnail.size,
            maxWidth: maxPreviewWidth,
            maxHeight: SwitcherStageManagerLayout.previewHeight
        ).width
        let card = StageManagerWindowCardView(
            result: WindowSearchResult(entry: entry),
            thumbnail: portraitThumbnail,
            icon: nil,
            badgeLabel: nil,
            isSelected: true,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )

        let hostingView = NSHostingView(
            rootView: card.previewContent.frame(maxWidth: maxPreviewWidth, alignment: .leading)
        )
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        // previewHeight (104pt) に対する実画像幅 (~78pt) に収まり、maxPreviewWidth いっぱいへ引き伸ばされないこと
        #expect(fittingSize.height <= SwitcherStageManagerLayout.previewHeight + 1)
        #expect(fittingSize.width >= expectedWidth - 5 && fittingSize.width <= expectedWidth + 5)
    }

    /// StageManagerPreviewPolicy のスペース切替保護判定およびリアルタイム再検証の純粋ロジックを網羅検証する
    @Test("StageManagerPreviewPolicy のスペース切替保護とリアルタイム再検証ポリシーが全条件で安全に判定される")
    func stageManagerLivePreviewSpaceProtectionAndVerificationPolicy() {
        let t0 = ContinuousClock.now
        let cooldown: Duration = .milliseconds(600)

        // 1. バックグラウンド全体再走査未完了（hasPendingSpaceChange == true）時は視差設定にかかわらず常に抑止
        #expect(
            StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
                hasPendingSpaceChange: true,
                now: t0 + .seconds(10),
                lastSpaceChangeAt: nil,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == true
        )
        #expect(
            StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
                hasPendingSpaceChange: true,
                now: t0,
                lastSpaceChangeAt: nil,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: true
            ) == true
        )

        // 2. 視覚効果あり（Reduce Motion OFF）時はクールダウン期限まで抑止し、期限到達後に解除
        #expect(
            StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
                hasPendingSpaceChange: false,
                now: t0 + .milliseconds(599),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == true
        )
        #expect(
            StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
                hasPendingSpaceChange: false,
                now: t0 + .milliseconds(600),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == false
        )

        // 3. 視差効果を減らす ON かつ再走査完了時は追加のアニメーションクールダウンを待たず許可
        #expect(
            StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
                hasPendingSpaceChange: false,
                now: t0 + .milliseconds(10),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: true
            ) == false
        )

        // 4. resolveAction はスペース切替保護期間中に通常ウィンドウでも .none を返しライブ前面表示を抑止する
        let onScreenEntry = Self.makeEntry(
            id: "w-current",
            cgWindowID: 1001,
            pid: 100,
            appName: "Safari",
            title: "Active",
            isOnScreen: true
        )
        let onScreenResult = WindowSearchResult(entry: onScreenEntry)
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                isLivePreviewBlockedBySpaceChange: true,
                selectedWindowResult: onScreenResult
            ) == .none
        )

        // 5. evaluateLivePreviewVerification の純粋条件分岐
        // 全条件を満たす通常ウィンドウは .eligible
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .eligible
        )
        // フローティングウィンドウは kAXWindowsAttribute 本体外でも最新 AX 在籍＋オン画面確認で .eligible
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: false,
                isFloatingAXWindow: true,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .eligible
        )
        // スペース切替保護期間中は既存表示状態を書き換えずに抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: true,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        )
        // WindowServer 上で画面外（別スペース等）なら isOnScreen = false 付きで抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: false
            ) == .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        )
        // 最新 AX スキャン不在（別スペースへ退避済み）なら CGWindow が一時 true でも isOnScreen = false 付きで抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: false,
                isInPrimaryAXWindowsList: false,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        )
        // 非フローティングで kAXWindowsAttribute 本体不在（別スペースの focused 補完等）は安全側に抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: false,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        )
        // 最小化済み（キャッシュまたはエントリ）は isOnScreen = false, isMinimized = true で抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: true,
                isCGWindowOnScreenNow: false
            ) == .blocked(updatedIsOnScreen: false, updatedIsMinimized: true)
        )
        // 非表示アプリ（Cmd+H）や未稼働アプリも抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: true,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: true
            ) == .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        )
        // CGWindow が取得不能（nil）の場合は安全側に抑止
        #expect(
            StageManagerPreviewPolicy.evaluateLivePreviewVerification(
                isBlockedBySpaceChange: false,
                isApplicationRunning: true,
                isApplicationHidden: false,
                isEntryMinimized: false,
                hasCachedAXWindow: true,
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isFloatingAXWindow: false,
                isCachedAXMinimized: false,
                isCGWindowOnScreenNow: nil
            ) == .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        )
    }

    /// WindowService がスペース切替保護期間中・別スペース対象に対して previewWindow / restoreWindowAfterPreview を安全スキップすることを検証する
    @Test("WindowService はスペース切替保護中および別スペース対象で前面化とキャンセル復元を安全にスキップする")
    @MainActor
    func windowServiceBlocksPreviewAndRestoreDuringSpaceChangeOrWhenOffscreen() {
        let service = WindowService(spaceChangeProtectionDuration: .milliseconds(600))
        var broughtToFrontIDs: [String] = []
        service.livePreviewBringToFrontHandler = { entry in
            broughtToFrontIDs.append(entry.id)
        }
        service.livePreviewReduceMotionProvider = { false }
        service.livePreviewVerificationOverride = { _ in .eligible }

        let target = Self.makeEntry(
            id: "w-target",
            cgWindowID: 1101,
            pid: 200,
            appName: "Xcode",
            title: "Editor",
            isOnScreen: true
        )
        let t0 = ContinuousClock.now

        // 1. スペース切替直後（再走査未完了＋クールダウン中）は previewWindow をスキップし MRU 抑止を有効化しない
        service.simulateSpaceChangeForTesting(at: t0, hasPendingSpaceChange: true)
        #expect(service.hasPendingSpaceChange == true)
        #expect(service.previewWindow(target, now: t0 + .milliseconds(100)) == .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil))
        #expect(broughtToFrontIDs.isEmpty)
        #expect(service.isLivePreviewMRUSuppressionActive(now: t0 + .milliseconds(100)) == false)

        // 2. 再走査完了後も視覚効果ありのクールダウン期間内は引き続き抑止
        service.simulateSpaceChangeForTesting(at: t0, hasPendingSpaceChange: false)
        #expect(service.previewWindow(target, now: t0 + .milliseconds(400)) == .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil))
        #expect(broughtToFrontIDs.isEmpty)
        #expect(service.isLivePreviewMRUSuppressionActive(now: t0 + .milliseconds(400)) == false)

        // 3. クールダウン経過後は通常どおりライブ前面化を実行
        let afterCooldown = t0 + .milliseconds(650)
        #expect(service.previewWindow(target, now: afterCooldown) == .eligible)
        #expect(broughtToFrontIDs == ["w-target"])
        #expect(service.isLivePreviewMRUSuppressionActive(now: afterCooldown) == true)

        // 4. ライブ前面化後のキャンセル復元時に復元対象が別スペースへ移っていた場合は前面化をスキップし、MRU 抑止の猶予解除のみ行う
        service.livePreviewVerificationOverride = { _ in
            .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        }
        let cancelTime = afterCooldown + .milliseconds(50)
        #expect(service.restoreWindowAfterPreview(target, now: cancelTime) == false)
        #expect(broughtToFrontIDs == ["w-target"])
        // 直前までライブ前面化していたため、猶予期間内は MRU 抑止が継続し経過後に自動解除されること
        #expect(service.isLivePreviewMRUSuppressionActive(now: cancelTime) == true)
        #expect(
            service.isLivePreviewMRUSuppressionActive(
                now: cancelTime + WindowService.livePreviewSuppressionGraceDuration + .milliseconds(10)
            ) == false
        )

        // 5. スペース切替保護期間中のキャンセル復元も前面化を安全スキップすること
        service.livePreviewVerificationOverride = { _ in .eligible }
        let t2 = cancelTime + .seconds(2)
        #expect(service.previewWindow(target, now: t2) == .eligible)
        #expect(broughtToFrontIDs == ["w-target", "w-target"])
        service.simulateSpaceChangeForTesting(at: t2 + .milliseconds(20), hasPendingSpaceChange: true)
        #expect(service.restoreWindowAfterPreview(target, now: t2 + .milliseconds(50)) == false)
        #expect(broughtToFrontIDs == ["w-target", "w-target"])
    }

    /// 起動時スナップショットで isOnScreen == true だった別スペース・最小化ウィンドウを選択しても、
    /// 実行前再検証によりライブ前面化せず、候補構成・並び順・カーソル位置を変えずにセッション内状態が同期されることを検証する
    @Test("起動時に一時 isOnScreen == true の別スペース・最小化ウィンドウは実行前再検証で前面化を抑止し状態が同期される")
    @MainActor
    func staleOnScreenWindowBlocksLivePreviewAndSyncsSessionStateWithoutMovingCursor() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-current-1",
                cgWindowID: 1201,
                pid: 300,
                bundleIdentifier: "com.example.alpha",
                appName: "Alpha",
                title: "Current Space A",
                isOnScreen: true,
                date: now.addingTimeInterval(30),
                zOrderIndex: 0
            ),
            Self.makeCandidate(
                id: "w-stale-other-space",
                cgWindowID: 1202,
                pid: 301,
                bundleIdentifier: "com.example.beta",
                appName: "Beta",
                title: "Stale Other Space",
                isOnScreen: true,
                date: now.addingTimeInterval(20),
                zOrderIndex: 1
            ),
            Self.makeCandidate(
                id: "w-stale-minimized",
                cgWindowID: 1203,
                pid: 301,
                bundleIdentifier: "com.example.beta",
                appName: "Beta",
                title: "Stale Minimized",
                isOnScreen: true,
                date: now.addingTimeInterval(15),
                zOrderIndex: 2
            ),
            Self.makeCandidate(
                id: "w-current-2",
                cgWindowID: 1204,
                pid: 302,
                bundleIdentifier: "com.example.gamma",
                appName: "Gamma",
                title: "Current Space B",
                isOnScreen: true,
                date: now.addingTimeInterval(10),
                zOrderIndex: 3
            )
        ]
        // 起動時スナップショットは全件 isOnScreen == true だが、実行直前再検証では 2 番目が別スペース・3 番目が最小化と判明する
        windowService.stubbedLivePreviewVerificationResults = [
            "w-stale-other-space": .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil),
            "w-stale-minimized": .blocked(updatedIsOnScreen: false, updatedIsMinimized: true)
        ]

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
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        var keyRestoreCount = 0
        viewModel.onPanelKeyRestoreWithoutActivationNeeded = {
            keyRestoreCount += 1
        }

        // 起動直後は MRU 2 番目（w-stale-other-space、index == 1）が選択され、ライブ前面化が抑止される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let initialIDs = viewModel.displayedResults.map(\.entry.id)
        #expect(initialIDs == ["w-current-1", "w-stale-other-space", "w-stale-minimized", "w-current-2"])
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(windowService.skippedPreviewWindows.map(\.id) == ["w-stale-other-space"])
        #expect(keyRestoreCount == 0)
        // セッション内エントリ（displayedResults / displayedGroups）へ最新状態が反映され、順序とカーソルは維持されること
        #expect(viewModel.displayedResults[1].entry.isOnScreen == false)
        #expect(viewModel.displayedGroups[1].results[0].entry.isOnScreen == false)
        #expect(viewModel.displayedResults.map(\.entry.id) == initialIDs)

        // ライブ前面化を 1 回も実行していないため、Esc キャンセルしても復元は呼ばれず抑止解除のみ行われること
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.endLivePreviewSuppressionCallCount == 1)

        // 再起動して 2 番目→3 番目（最小化）→4 番目（現在スペース）→2 番目へ戻った際の一貫性を検証
        windowService.skippedPreviewWindows.removeAll()
        windowService.verifyWindowForLivePreviewCallCount = 0
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.displayedResults[1].entry.isOnScreen == false)

        // 3 番目（w-stale-minimized）へ移動すると前面化が抑止され最小化状態が同期される
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(viewModel.displayedResults.map(\.entry.id) == initialIDs)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(viewModel.displayedResults[2].entry.isMinimized == true)
        #expect(viewModel.displayedGroups[1].results[1].entry.isMinimized == true)

        // 4 番目（w-current-2）は現在スペース実表示中のため通常どおりライブ前面化される
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 3)
        #expect(windowService.previewedWindows.map(\.id) == ["w-current-2"])
        #expect(keyRestoreCount == 1)

        // 2 番目（w-stale-other-space）へ戻ると同期済み isOnScreen == false により追加の previewWindow を試みないこと
        let skippedCountBeforeRevisit = windowService.skippedPreviewWindows.count
        viewModel.moveSelection(.up)
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.skippedPreviewWindows.count == skippedCountBeforeRevisit)
        #expect(windowService.previewedWindows.map(\.id) == ["w-current-2"])
    }

    /// スペース切替直後の不安定期間およびパネル表示中の activeSpaceDidChange 受信時に
    /// ライブ前面表示が抑止され、保護解除後の移動でライブ前面化が再開されることを検証する
    @Test("スペース切替直後の不安定期間とパネル表示中切替でライブ前面化が抑止され、安定後に再開される")
    @MainActor
    func spaceChangeProtectionBlocksLivePreviewAndResumesAfterStabilization() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedReduceMotionEnabled = false
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-1",
                cgWindowID: 1301,
                pid: 400,
                bundleIdentifier: "com.example.one",
                appName: "One",
                title: "Window One",
                isOnScreen: true,
                date: now.addingTimeInterval(30),
                zOrderIndex: 0
            ),
            Self.makeCandidate(
                id: "w-2",
                cgWindowID: 1302,
                pid: 401,
                bundleIdentifier: "com.example.two",
                appName: "Two",
                title: "Window Two",
                isOnScreen: true,
                date: now.addingTimeInterval(20),
                zOrderIndex: 1
            ),
            Self.makeCandidate(
                id: "w-3",
                cgWindowID: 1303,
                pid: 402,
                bundleIdentifier: "com.example.three",
                appName: "Three",
                title: "Window Three",
                isOnScreen: true,
                date: now.addingTimeInterval(10),
                zOrderIndex: 2
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            spaceChangeCaptureCooldownDuration: .milliseconds(160),
            stageManagerPreviewDebounceDuration: .milliseconds(40),
            normalPanelPresentationDelay: .zero
        )

        // 1. スペース切替直後（再走査未完了＋クールダウン中）に起動した場合、デバウンス経過後もライブ前面化されないこと
        windowService.stubbedHasPendingSpaceChange = true
        windowService.simulateActiveSpaceDidChange()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(70))
        #expect(windowService.previewedWindows.isEmpty)

        // 2. 再走査完了・クールダウン経過後に候補移動すると、通常どおりライブ前面化が再開される
        windowService.stubbedHasPendingSpaceChange = false
        try? await Task.sleep(for: .milliseconds(190))
        viewModel.moveSelection(.down)
        await Self.waitUntil { windowService.previewedWindows.map(\.id) == ["w-3"] }

        // 3. パネル表示中に候補移動してライブ前面化デバウンス待機中の状態で activeSpaceDidChange を受信した場合、
        //    待機中デバウンスが誤発動せずライブ前面化が抑止されること
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 1)
        windowService.stubbedHasPendingSpaceChange = true
        windowService.simulateActiveSpaceDidChange()
        try? await Task.sleep(for: .milliseconds(70))
        #expect(windowService.previewedWindows.map(\.id) == ["w-3"])

        // 4. スペース切替保護期間中の Esc キャンセルでは復元対象を前面化せず抑止解除のみ行うこと
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.endLivePreviewSuppressionCallCount >= 1)
    }

    /// ライブ前面表示後の Esc キャンセル時、起動時選出された元ウィンドウが別スペースにある場合は復元が抑止されることを検証する
    @Test("ライブ前面表示後のキャンセル時に元ウィンドウが別スペースであれば復元を抑止する")
    @MainActor
    func cancelRestoreSkipsWhenOriginalWindowIsNoLongerInCurrentSpace() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-orig-remote",
                cgWindowID: 1401,
                pid: 500,
                bundleIdentifier: "com.example.orig",
                appName: "OriginApp",
                title: "Moved Space Window",
                isOnScreen: true,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-current",
                cgWindowID: 1402,
                pid: 501,
                bundleIdentifier: "com.example.cur",
                appName: "CurrentApp",
                title: "Current Space Window",
                isOnScreen: true,
                date: now.addingTimeInterval(10)
            )
        ]
        // 起動直前の元ウィンドウは再検証で別スペースと判定される一方、選択先 w-current は現在スペース実表示中
        windowService.stubbedLivePreviewVerificationResults = [
            "w-orig-remote": .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil),
            "w-current": .eligible
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(windowService.previewedWindows.map(\.id) == ["w-current"])

        // Esc キャンセル時に w-orig-remote は別スペースのため復元がスキップされ、元スペースへの引き戻しが発生しないこと
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.skippedRestoreAfterPreviewWindows.map(\.id) == ["w-orig-remote"])
        #expect(windowService.endLivePreviewSuppressionCallCount >= 1)
    }

    /// 既定のライブ前面表示デバウンス時間がドラムロールのスライド所要時間（160ms）より大きい 180ms であることを検証する
    @Test("StageManagerPreviewPolicy.defaultPreviewDebounceDuration がドラムロール完了後の 180ms に設定されている")
    func defaultPreviewDebounceDurationExceedsDrumRollSlideDuration() {
        #expect(StageManagerPreviewPolicy.defaultPreviewDebounceDuration == .milliseconds(180))
        let drumRollDuration = Duration.seconds(SwitcherStageManagerLayout.drumRollSlideDuration)
        #expect(StageManagerPreviewPolicy.defaultPreviewDebounceDuration > drumRollDuration)
    }

    /// デバウンス有効時に直近前面化済みウィンドウへ戻った際、キー押下直後に同期再検証が走らずデバウンス完了後に非同期再検証されることを検証する
    @Test("デバウンス有効時は直近前面化済みウィンドウ復帰時の再検証が同期実行されずデバウンス後に実行される")
    @MainActor
    func revisitLastLivePreviewedWindowDefersVerificationUntilDebounceCompletes() async {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-first",
                cgWindowID: 1501,
                pid: 600,
                bundleIdentifier: "com.example.first",
                appName: "FirstApp",
                title: "First Window",
                isOnScreen: true,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-second",
                cgWindowID: 1502,
                pid: 601,
                bundleIdentifier: "com.example.second",
                appName: "SecondApp",
                title: "Second Window",
                isOnScreen: true,
                date: now.addingTimeInterval(10)
            )
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: MockWindowCaptureService(),
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .list,
            isNormalSwitcherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .milliseconds(50),
            normalPanelPresentationDelay: .zero
        )

        // 起動時点では初期選択 w-second へのデバウンス待機中（同期再検証・前面化はまだ走らない）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.verifyWindowForLivePreviewCallCount == 0)

        // 起動直前の最前面ウィンドウ（lastLivePreviewedWindowID == w-first）へ戻った直後は
        // キー押下ハンドラ内で同期再検証が走らないこと
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 0)
        #expect(windowService.verifyWindowForLivePreviewCallCount == 0)

        // デバウンス満了前に別候補へ移動した場合は、w-first の再検証タスクがキャンセルされて実行されないこと
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.verifyWindowForLivePreviewCallCount == 0)

        // 再び w-first へ戻してデバウンス満了まで待つと、初めて非同期で再検証が 1 回だけ実行されること
        viewModel.moveSelection(.up)
        #expect(windowService.verifyWindowForLivePreviewCallCount == 0)
        await Self.waitUntil { windowService.verifyWindowForLivePreviewCallCount == 1 }
        #expect(windowService.verifyWindowForLivePreviewCallCount == 1)
        // w-first はすでに最前面済みのため不要な重複前面化は行われないこと
        #expect(windowService.previewedWindows.isEmpty)

        // 続いて再検証で別スペース退避と判定されるケースでも、デバウンス後に状態同期されること
        windowService.stubbedLivePreviewVerificationResults["w-first"] = .blocked(
            updatedIsOnScreen: false,
            updatedIsMinimized: nil
        )
        viewModel.moveSelection(.down)
        viewModel.moveSelection(.up)
        #expect(viewModel.displayedResults[0].entry.isOnScreen == true)
        await Self.waitUntil { windowService.verifyWindowForLivePreviewCallCount == 2 }
        #expect(windowService.verifyWindowForLivePreviewCallCount == 2)
        #expect(viewModel.displayedResults[0].entry.isOnScreen == false)
    }
}
