import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import WintchCore

/// ステージマネージャ型のライブ前面表示・右側大きめキャプチャプレビュー・解像度切替を検証するテストスイート
@Suite("ステージマネージャ型ライブ前面表示・右側プレビューテスト")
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

        // 通常スイッチャー（ステージマネージャ型・通常起動）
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
            ) == .sideCapture(otherSpaceResult, badge: .otherSpace)
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: unknownResult
            ) == .sideCapture(unknownResult, badge: .otherSpace)
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: false,
                selectedWindowResult: minimizedResult
            ) == .sideCapture(minimizedResult, badge: .minimized)
        )

        // 通常スイッチャー（ステージマネージャ型・ファイルドラッグ起動）: ドラッグ保護のため常に右側プレビュー
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: true,
                selectedWindowResult: onScreenResult
            ) == .sideCapture(onScreenResult, badge: nil)
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .normal,
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list,
                isDragSession: true,
                selectedWindowResult: otherSpaceResult
            ) == .sideCapture(otherSpaceResult, badge: .otherSpace)
        )

        // 検索ランチャー（ステージマネージャ型）: 入力フォーカス・IME 保護のため同スペースも右側プレビュー
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: onScreenResult
            ) == .sideCapture(onScreenResult, badge: nil)
        )
        #expect(
            StageManagerPreviewPolicy.resolveAction(
                mode: .launcher,
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager,
                isDragSession: false,
                selectedWindowResult: minimizedResult
            ) == .sideCapture(minimizedResult, badge: .minimized)
        )
        // アプリ起動候補選択中または空状態（selectedWindowResult == nil）は非表示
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

    /// ステージマネージャ型有効時のキャプチャ解像度引き上げポリシーを検証する
    @Test("StageManagerPreviewPolicy.captureMaxPixelSize がステージマネージャ型有効時のみ高解像度上限を返す")
    func captureMaxPixelSizePolicy() {
        #expect(
            StageManagerPreviewPolicy.captureMaxPixelSize(
                normalDisplayStyle: .capture,
                launcherDisplayStyle: .list
            ) == CGSize(width: 432, height: 270)
        )
        #expect(
            StageManagerPreviewPolicy.captureMaxPixelSize(
                normalDisplayStyle: .list,
                launcherDisplayStyle: .capture
            ) == CGSize(width: 432, height: 270)
        )
        #expect(
            StageManagerPreviewPolicy.captureMaxPixelSize(
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .list
            ) == CGSize(width: 1200, height: 800)
        )
        #expect(
            StageManagerPreviewPolicy.captureMaxPixelSize(
                normalDisplayStyle: .list,
                launcherDisplayStyle: .stageManager
            ) == CGSize(width: 1200, height: 800)
        )
        #expect(
            StageManagerPreviewPolicy.captureMaxPixelSize(
                normalDisplayStyle: .stageManager,
                launcherDisplayStyle: .stageManager
            ) == CGSize(width: 1200, height: 800)
        )
    }

    /// 状態ラベル（「別スペース」「最小化」）の 5 言語ローカライズを検証する
    @Test("StageManagerPreviewWindowStatusBadge の 5 言語ローカライズが正しく解決される")
    func statusBadgeLocalizationInAllLanguages() {
        let expectedOtherSpace: [ResolvedAppLanguage: String] = [
            .japanese: "別スペース",
            .english: "Other Space",
            .simplifiedChinese: "其他空间",
            .traditionalChinese: "其他空間",
            .korean: "다른 스페이스"
        ]
        let expectedMinimized: [ResolvedAppLanguage: String] = [
            .japanese: "最小化",
            .english: "Minimized",
            .simplifiedChinese: "已最小化",
            .traditionalChinese: "已最小化",
            .korean: "최소화됨"
        ]

        for language in ResolvedAppLanguage.allCases {
            #expect(StageManagerPreviewWindowStatusBadge.otherSpace.label(in: language) == expectedOtherSpace[language])
            #expect(StageManagerPreviewWindowStatusBadge.minimized.label(in: language) == expectedMinimized[language])
        }
    }

    /// 右側大きめキャプチャプレビューの座標・寸法・クランプ・マルチディスプレイ計算を検証する
    @Test("StageManagerSidePreviewLayout.calculateMetrics が画面幅約 50% 基準で左パネルと重ならず画面内に収まる配置を算出する")
    func sidePreviewLayoutCalculations() throws {
        // 標準ディスプレイ（1440 × 900）＋ 16:10 相当
        let standardFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let leftWidth: CGFloat = 296
        let metrics = try #require(
            StageManagerSidePreviewLayout.calculateMetrics(
                in: standardFrame,
                leftPanelWidth: leftWidth,
                contentAspectRatio: 16.0 / 10.0
            )
        )
        // 画面幅の 45%〜55% に収まること
        #expect(metrics.imageBoxSize.width >= standardFrame.width * 0.45)
        #expect(metrics.imageBoxSize.width <= standardFrame.width * 0.55)
        // コンテンツ本体左端が左パネル右端＋最小間隔以上であること
        let contentMinX = metrics.panelFrame.minX + metrics.shadowPadding
        let contentMaxX = metrics.panelFrame.maxX - metrics.shadowPadding
        let contentMinY = metrics.panelFrame.minY + metrics.shadowPadding
        let contentMaxY = metrics.panelFrame.maxY - metrics.shadowPadding
        #expect(contentMinX >= standardFrame.minX + leftWidth + StageManagerSidePreviewLayout.leadingGapFromLeftPanel)
        #expect(contentMaxX <= standardFrame.maxX - StageManagerSidePreviewLayout.trailingScreenMargin)
        #expect(contentMinY >= standardFrame.minY + StageManagerSidePreviewLayout.verticalScreenMargin)
        #expect(contentMaxY <= standardFrame.maxY - StageManagerSidePreviewLayout.verticalScreenMargin)

        // 縦長ウィンドウでも高さ上限内に収まりアスペクト比を維持すること
        let portraitMetrics = try #require(
            StageManagerSidePreviewLayout.calculateMetrics(
                in: standardFrame,
                leftPanelWidth: leftWidth,
                contentAspectRatio: 0.7
            )
        )
        #expect(portraitMetrics.imageBoxSize.height > portraitMetrics.imageBoxSize.width)
        #expect(portraitMetrics.panelFrame.height - portraitMetrics.shadowPadding * 2 <= standardFrame.height * StageManagerSidePreviewLayout.maxScreenHeightRatio + 1)

        // マルチディスプレイ（オフセットあり）でも該当ディスプレイの座標空間に正しく配置されること
        let secondaryFrame = CGRect(x: 1920, y: 120, width: 1600, height: 960)
        let secondaryMetrics = try #require(
            StageManagerSidePreviewLayout.calculateMetrics(
                in: secondaryFrame,
                leftPanelWidth: leftWidth,
                contentAspectRatio: nil
            )
        )
        #expect(secondaryMetrics.panelFrame.minX + secondaryMetrics.shadowPadding >= secondaryFrame.minX + leftWidth)
        #expect(secondaryMetrics.panelFrame.maxX - secondaryMetrics.shadowPadding <= secondaryFrame.maxX)

        // 右側スペースが不足する極小画面では nil を返し画面外はみ出しを防ぐこと
        let tinyFrame = CGRect(x: 0, y: 0, width: 320, height: 480)
        #expect(
            StageManagerSidePreviewLayout.calculateMetrics(
                in: tinyFrame,
                leftPanelWidth: 272,
                contentAspectRatio: 16.0 / 10.0
            ) == nil
        )
    }

    /// 通常スイッチャー（ステージマネージャ型）のデバウンス発動・ライブ前面化・resignKey 抑止・Esc 復元・瞬時キャンセルを検証する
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
        var sidePreviewTransitions: [Bool] = []
        var didVerifyResignSuppressionImmediately = false
        viewModel.onPanelKeyRestoreWithoutActivationNeeded = {
            keyRestoreCount += 1
            // ライブ前面化直後の同一同期ターンで .resignedActive 抑止を検証し、並列テスト負荷による猶予期限切れを防ぐ
            if !didVerifyResignSuppressionImmediately {
                didVerifyResignSuppressionImmediately = true
                viewModel.cancel(reason: .resignedActive)
            }
        }
        viewModel.onStageManagerSidePreviewChanged = { visible in
            sidePreviewTransitions.append(visible)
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
        #expect(keyRestoreCount >= 2)
        #expect(viewModel.stageManagerSidePreviewResult == nil)

        // 3. 別スペースウィンドウ（w-other-space）へ移動するとデバウンス後に右側プレビューが表示されること
        viewModel.moveSelection(.down)
        await Self.waitUntil { viewModel.stageManagerSidePreviewResult?.entry.id == "w-other-space" }
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-other-space")
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)
        #expect(sidePreviewTransitions.last == true)

        // 5. 同スペースウィンドウへ戻ると右側プレビューは即座に閉じること
        viewModel.moveSelection(.up)
        #expect(viewModel.stageManagerSidePreviewResult == nil)
        #expect(sidePreviewTransitions.last == false)

        // 6. Esc キャンセル時は起動時の元ウィンドウ（w-orig）へ復元されること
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
            stageManagerPreviewDebounceDuration: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(windowService.previewedWindows.map(\.id) == ["w-2"])

        viewModel.handleHotKeyEvent(.modifierReleased)
        #expect(viewModel.mode == .inactive)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.activatedWindows.map(\.id) == ["w-2"])
    }

    /// 検索ランチャーおよびファイルドラッグ起動（ステージマネージャ型）ではライブ前面化せず右側プレビューを表示することを検証する
    @Test("検索ランチャーおよびファイルドラッグ起動（ステージマネージャ型）ではライブ前面化せず右側プレビューを表示する")
    @MainActor
    func launcherAndDragSessionUseSidePreviewWithoutLiveBringToFront() async throws {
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
            stageManagerPreviewDebounceDuration: .zero
        )

        // 1. 検索ランチャー起動: 同スペースウィンドウでもライブ前面化せず右側プレビューを表示（バッジなし）
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.mode == .launcher)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-on")
        #expect(viewModel.stageManagerSidePreviewBadge == nil)

        // 2. 最小化ウィンドウへ移動すると即座に差し替わり、最小化バッジが付くこと
        viewModel.moveSelection(.down)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-min")
        #expect(viewModel.stageManagerSidePreviewBadge == .minimized)

        // 3. アプリ起動候補へ絞り込むと右側プレビューが非表示になること
        viewModel.updateSearchQuery("Gamma")
        #expect(viewModel.displayedResults.isEmpty)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(viewModel.stageManagerSidePreviewResult == nil)
        #expect(viewModel.stageManagerSidePreviewBadge == nil)

        viewModel.cancel()

        // 4. ファイルドラッグ起動セッション: 同スペースウィンドウでもライブ前面化せず右側プレビューを表示
        viewModel.handleHotKeyEvent(.dragTriggerPressed(isShiftPressed: false))
        #expect(viewModel.mode == .normal)
        #expect(viewModel.isDragSessionForCurrentPresentation == true)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-min")
        #expect(viewModel.stageManagerSidePreviewBadge == .minimized)

        // 同スペースウィンドウへ移動してもライブ前面化せず右側プレビューへ差し替わること
        viewModel.moveSelection(.up)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-on")
        #expect(viewModel.stageManagerSidePreviewBadge == nil)
    }

    /// ステージマネージャ型有効時に高解像度上限（1200×800）でキャプチャ要求されることを検証する
    @Test("ステージマネージャ型選択時は 1200×800px、通常キャプチャ表示型選択時は 432×270px でキャプチャ要求される")
    @MainActor
    func captureRequestsUseHigherResolutionForStageManager() async throws {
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

        // 従来のキャプチャ表示型では 432×270
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { captureService.capturedRequestMaxPixelSizes.count == 1 }
        #expect(captureService.capturedRequestMaxPixelSizes.last == CGSize(width: 432, height: 270))
        viewModel.cancel()

        // ステージマネージャ型へ切り替えると 1200×800
        viewModel.updateNormalDisplayStyle(.stageManager)
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { captureService.capturedRequestMaxPixelSizes.count == 2 }
        #expect(captureService.capturedRequestMaxPixelSizes.last == CGSize(width: 1200, height: 800))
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

        // 確定（activateWindow）時は即座に抑止解除
        #expect(service.previewWindow(dummyEntry) == .eligible)
        #expect(service.isLivePreviewMRUSuppressionActive() == true)
        service.activateWindow(dummyEntry)
        #expect(service.isLivePreviewMRUSuppressionActive() == false)
    }

    /// StageManagerPreviewPanel および StageManagerPreviewView が非キー・安全描画・未取得スケルトンに対応することを検証する
    @Test("StageManagerPreviewPanel は非キー設定を維持し、画像あり・未取得スケルトン双方で安全に配置・描画できる")
    @MainActor
    func stageManagerPreviewPanelAndViewRendering() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-remote",
                cgWindowID: 701,
                pid: 40,
                bundleIdentifier: "com.example.remote",
                appName: "RemoteApp",
                title: "Remote Document",
                isOnScreen: false,
                date: now
            )
        ]
        let screenRecordingPermission = MockScreenRecordingPermissionService()
        screenRecordingPermission.stubbedStatus = .denied
        let captureService = MockWindowCaptureService()
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingPermission,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            launcherDisplayStyle: .stageManager,
            stageManagerPreviewDebounceDuration: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-remote")
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)

        var confirmCount = 0
        let panel = StageManagerPreviewPanel(
            viewModel: viewModel,
            onConfirm: { confirmCount += 1 }
        )
        defer { panel.hidePreview() }

        #expect(panel.canBecomeKey == false)
        #expect(panel.canBecomeMain == false)

        // 未取得・権限未許可状態（スケルトン）での配置・レイアウト検証
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        panel.showPreview(
            in: screenFrame,
            leftPanelWidth: 296,
            contentAspectRatio: nil
        )
        panel.contentView?.layoutSubtreeIfNeeded()
        #expect(panel.frame.width > 400)
        #expect(panel.frame.height > 250)

        // 実画像がある場合のアスペクト比算出ヘルパーも確認
        let wideImage = Self.makeDummyImage(size: CGSize(width: 1200, height: 600))
        #expect(StageManagerPreviewView.aspectRatio(for: wideImage) == 2.0)
        #expect(StageManagerPreviewView.aspectRatio(for: nil) == nil)
        #expect(confirmCount == 0)
    }

    /// 選択中ウィンドウがリアルタイム除外された際に右側プレビューが次の候補へ安全に追従・解除されることを検証する
    @Test("選択中ウィンドウのリアルタイム除外時に右側プレビューが次の選択候補へ追従・解除される")
    @MainActor
    func sidePreviewUpdatesOnRealtimeWindowRemoval() {
        let now = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            Self.makeCandidate(
                id: "w-1",
                cgWindowID: 801,
                pid: 50,
                bundleIdentifier: "com.example.one",
                appName: "One",
                title: "First Remote",
                isOnScreen: false,
                date: now.addingTimeInterval(20)
            ),
            Self.makeCandidate(
                id: "w-2",
                cgWindowID: 802,
                pid: 51,
                bundleIdentifier: "com.example.two",
                appName: "Two",
                title: "Second Minimized",
                isMinimized: true,
                isOnScreen: false,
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
            isLauncherGroupedByApp: false,
            stageManagerPreviewDebounceDuration: .zero
        )

        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-1")
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)

        // 先頭ウィンドウが外部から閉じられると 2 番目のウィンドウへ右側プレビューが追従すること
        windowService.simulateWindowClosed(windowID: "w-1", cgWindowID: 801, pid: 50)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-2")
        #expect(viewModel.stageManagerSidePreviewBadge == .minimized)

        // 最後の 1 件も閉じられるとランチャー 0 件状態となり右側プレビューが解除されること
        windowService.simulateWindowClosed(windowID: "w-2", cgWindowID: 802, pid: 51)
        #expect(viewModel.mode == .launcher)
        #expect(viewModel.stageManagerSidePreviewResult == nil)
        #expect(viewModel.stageManagerSidePreviewBadge == nil)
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

    /// StageManagerPreviewView.fittedSurfaceSize が極端なアスペクト比でも実画像比率に一致した描画サイズを返すことを検証する
    @Test("StageManagerPreviewView.fittedSurfaceSize が枠内へ収まりつつ画像のアスペクト比と一致するサイズを返す")
    @MainActor
    func fittedSurfaceSizeMatchesImageAspectRatio() {
        let maxBox = CGSize(width: 720, height: 450)

        // 超横長画像（3:1）: 幅 720 に合わせて高さ 240 になること
        let ultraWide = Self.makeDummyImage(size: CGSize(width: 1200, height: 400))
        #expect(StageManagerPreviewView.fittedSurfaceSize(for: ultraWide, within: maxBox) == CGSize(width: 720, height: 240))

        // 超縦長画像（1:2）: 高さ 450 に合わせて幅 225 になること
        let tall = Self.makeDummyImage(size: CGSize(width: 400, height: 800))
        #expect(StageManagerPreviewView.fittedSurfaceSize(for: tall, within: maxBox) == CGSize(width: 225, height: 450))

        // 未取得（nil）時は指定枠サイズをそのまま返すこと
        #expect(StageManagerPreviewView.fittedSurfaceSize(for: nil, within: maxBox) == maxBox)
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

        // 4. resolveAction はスペース切替保護期間中に通常ウィンドウでも右側プレビューへフォールバックする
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
            ) == .sideCapture(onScreenResult, badge: nil)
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

    /// 起動時スナップショットで isOnScreen == true だった別スペースウィンドウを選択しても、
    /// 実行前再検証によりライブ前面化せず右側プレビュー（別スペース／最小化ラベル付き）へフォールバックし、
    /// 候補構成・並び順・カーソル位置を変えずにセッション内状態が同期されることを検証する
    @Test("起動時に一時 isOnScreen == true の別スペースウィンドウは実行前再検証で右側プレビューへフォールバックし状態が同期される")
    @MainActor
    func staleOnScreenWindowFallsBackToSidePreviewAndSyncsSessionStateWithoutMovingCursor() {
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
            stageManagerPreviewDebounceDuration: .zero
        )

        var keyRestoreCount = 0
        viewModel.onPanelKeyRestoreWithoutActivationNeeded = {
            keyRestoreCount += 1
        }

        // 起動直後は MRU 2 番目（w-stale-other-space、index == 1）が選択され、ライブ前面化せず右側プレビューへフォールバック
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        let initialIDs = viewModel.displayedResults.map(\.entry.id)
        #expect(initialIDs == ["w-current-1", "w-stale-other-space", "w-stale-minimized", "w-current-2"])
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(windowService.skippedPreviewWindows.map(\.id) == ["w-stale-other-space"])
        #expect(keyRestoreCount == 0)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-stale-other-space")
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)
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
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)

        // 3 番目（w-stale-minimized）へ移動すると最小化ラベル付き右側プレビューへフォールバックし状態同期
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 2)
        #expect(viewModel.displayedResults.map(\.entry.id) == initialIDs)
        #expect(windowService.previewedWindows.isEmpty)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-stale-minimized")
        #expect(viewModel.stageManagerSidePreviewBadge == .minimized)
        #expect(viewModel.displayedResults[2].entry.isMinimized == true)
        #expect(viewModel.displayedGroups[1].results[1].entry.isMinimized == true)

        // 4 番目（w-current-2）は現在スペース実表示中のため通常どおりライブ前面化される
        viewModel.moveSelection(.down)
        #expect(viewModel.selectedIndex == 3)
        #expect(windowService.previewedWindows.map(\.id) == ["w-current-2"])
        #expect(viewModel.stageManagerSidePreviewResult == nil)
        #expect(keyRestoreCount == 1)

        // 2 番目（w-stale-other-space）へ戻ると同期済み isOnScreen == false により追加の previewWindow を試みず即座に右側プレビューへ切替
        let skippedCountBeforeRevisit = windowService.skippedPreviewWindows.count
        viewModel.moveSelection(.up)
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 1)
        #expect(windowService.skippedPreviewWindows.count == skippedCountBeforeRevisit)
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-stale-other-space")
        #expect(viewModel.stageManagerSidePreviewBadge == .otherSpace)
    }

    /// スペース切替直後の不安定期間およびパネル表示中の activeSpaceDidChange 受信時に
    /// ライブ前面表示が抑止されて右側プレビューへフォールバックし、保護解除後の移動でライブ前面化が再開されることを検証する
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
            stageManagerPreviewDebounceDuration: .milliseconds(40)
        )

        // 1. スペース切替直後（再走査未完了＋クールダウン中）に起動した場合、ライブ前面化されず右側プレビューへフォールバック
        windowService.stubbedHasPendingSpaceChange = true
        windowService.simulateActiveSpaceDidChange()
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { viewModel.stageManagerSidePreviewResult?.entry.id == "w-2" }
        #expect(windowService.previewedWindows.isEmpty)

        // 2. 再走査完了・クールダウン経過後に候補移動すると、通常どおりライブ前面化が再開される
        windowService.stubbedHasPendingSpaceChange = false
        try? await Task.sleep(for: .milliseconds(190))
        viewModel.moveSelection(.down)
        await Self.waitUntil { windowService.previewedWindows.map(\.id) == ["w-3"] }
        #expect(viewModel.stageManagerSidePreviewResult == nil)

        // 3. パネル表示中に候補移動してライブ前面化デバウンス待機中の状態で activeSpaceDidChange を受信した場合、
        //    待機中デバウンスが誤発動せず右側プレビューへ切り替わること
        viewModel.moveSelection(.up)
        #expect(viewModel.selectedIndex == 1)
        windowService.stubbedHasPendingSpaceChange = true
        windowService.simulateActiveSpaceDidChange()
        await Self.waitUntil { viewModel.stageManagerSidePreviewResult?.entry.id == "w-2" }
        #expect(windowService.previewedWindows.map(\.id) == ["w-3"])
        #expect(viewModel.stageManagerSidePreviewResult?.entry.id == "w-2")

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
            stageManagerPreviewDebounceDuration: .zero
        )

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        #expect(windowService.previewedWindows.map(\.id) == ["w-current"])

        // Esc キャンセル時に w-orig-remote は別スペースのため復元がスキップされ、元スペースへの引き戻しが発生しないこと
        viewModel.handleHotKeyEvent(.escapePressed)
        #expect(windowService.restoredAfterPreviewWindows.isEmpty)
        #expect(windowService.skippedRestoreAfterPreviewWindows.map(\.id) == ["w-orig-remote"])
        #expect(windowService.endLivePreviewSuppressionCallCount >= 1)
    }
}
