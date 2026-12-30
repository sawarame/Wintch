import Foundation
import Testing
@testable import WintchCore

/// WindowFilter のノイズ除外ロジックを検証するテストスイート
@Suite("WindowFilter テスト")
struct WindowFilterTests {
    /// 通常の標準ウィンドウが正しく WindowEntry に変換・保持されることを検証する
    @Test("通常ウィンドウはフィルタを通過する")
    func validWindowPasses() {
        let candidate = RawWindowCandidate(
            id: "win-1",
            cgWindowID: 101,
            pid: 1000,
            applicationName: "Safari",
            title: "GitHub",
            layer: 0,
            bounds: WindowBounds(width: 1200, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: "AXStandardWindow"
        )

        let result = WindowFilter.filterAndMap([candidate])
        #expect(result.count == 1)
        #expect(result[0].id == "win-1")
        #expect(result[0].applicationName == "Safari")
        #expect(result[0].windowTitle == "GitHub")
    }

    /// 各種ノイズウィンドウがすべて除外されることを検証する
    @Test("ノイズウィンドウをすべて除外する")
    func noiseWindowsAreExcluded() {
        let candidates = [
            // 自アプリのウィンドウ
            RawWindowCandidate(id: "self", pid: 1, applicationName: "Wintch", isSelf: true),
            // 非通常アプリ（メニューバー専用常駐アプリ等）
            RawWindowCandidate(id: "agent", pid: 2, applicationName: "MenuHelper", isRegularApplication: false),
            // レイヤーが 0 以外（メニューバー、Dock、オーバーレイ等）
            RawWindowCandidate(id: "layer", pid: 3, applicationName: "Dock", layer: 20),
            // 不透明度が 0.0（不可視ウィンドウ）
            RawWindowCandidate(id: "alpha", pid: 4, applicationName: "Hidden", alpha: 0.0),
            // 幅または高さが 50pt 未満の極小トラッキングウィンドウ
            RawWindowCandidate(id: "tiny-w", pid: 5, applicationName: "Tracker", bounds: WindowBounds(width: 49, height: 200)),
            RawWindowCandidate(id: "tiny-h", pid: 6, applicationName: "Tracker", bounds: WindowBounds(width: 200, height: 49)),
            // 許可されないサブロール（ポップオーバー等）
            RawWindowCandidate(id: "subrole", pid: 7, applicationName: "App", axSubrole: "AXUnknown")
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.isEmpty)
    }

    /// 境界値（幅50x高さ50）および別スペース由来のサブロールnilウィンドウが通過することを検証する
    @Test("境界サイズ50x50およびサブロール未取得ウィンドウは通過する")
    func boundarySizeAndNilSubrolePass() {
        let candidates = [
            RawWindowCandidate(
                id: "min-size",
                pid: 10,
                applicationName: "SmallApp",
                title: nil,
                bounds: WindowBounds(width: 50, height: 50),
                axSubrole: "AXDialog"
            ),
            RawWindowCandidate(
                id: "other-space",
                pid: 11,
                applicationName: "Terminal",
                title: nil,
                bounds: WindowBounds(width: 600, height: 400),
                axSubrole: nil
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.count == 2)
        #expect(result[0].windowTitle == "")
        #expect(result[0].displayTitle == "(タイトルなし)")
        #expect(result[1].id == "other-space")
    }

    /// Finder の隠し小窓・デスクトップ要素や Chrome のフルスクリーン用補助バーが除外されることを検証する
    @Test("Finder や Chrome の内部補助ウィンドウを除外する")
    func internalGhostWindowsAreExcluded() {
        let candidates = [
            // Finder デスクトップ等の非ウィンドウ AX 要素（AXScrollArea / サブロール未設定）
            RawWindowCandidate(
                id: "finder-desktop",
                pid: 100,
                applicationName: "Finder",
                bounds: WindowBounds(width: 1920, height: 1080),
                axRole: "AXScrollArea",
                axSubrole: nil,
                hasAXInfo: true
            ),
            // Finder 内部の 64x64 隠し CGWindow（AX 情報なし）
            RawWindowCandidate(
                id: "cg-finder-64",
                cgWindowID: 61,
                pid: 100,
                applicationName: "Finder",
                bounds: WindowBounds(x: 0, y: 580, width: 64, height: 64),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            // Chrome フルスクリーン時のツールバー / 上端オーバーレイストリップ（1920x81, 1920x158）
            RawWindowCandidate(
                id: "cg-chrome-toolbar",
                cgWindowID: 1487,
                pid: 200,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 41, width: 1920, height: 81),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            RawWindowCandidate(
                id: "cg-chrome-reveal",
                cgWindowID: 1489,
                pid: 200,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 158),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            // 現在のスペース上に表示中だが AX と照合されなかった内部オーバーレイ（isOnScreen == true）
            RawWindowCandidate(
                id: "cg-onscreen-overlay",
                cgWindowID: 999,
                pid: 200,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 0, width: 800, height: 600),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true
            ),
            // 別スペースの通常サイズ CGWindow 補完候補（通過すべき対象）
            RawWindowCandidate(
                id: "cg-chrome-fullscreen-content",
                cgWindowID: 1486,
                pid: 200,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 122, width: 1920, height: 958),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.count == 1)
        #expect(result[0].id == "cg-chrome-fullscreen-content")
    }

    /// 同一非フルスクリーン座標に二重生成された Finder 等の CGWindow は統合しつつ、
    /// 別スペース上のフルスクリーン／別座標ウィンドウは同アプリでも個別に保持されることを検証する
    @Test("同一非フルスクリーン座標の CGWindow 二重生成を統合し、別スペースの複数ウィンドウは集約せず保持する")
    func duplicateNonFullscreenConsolidatedWhileDistinctAndFullscreenMultiWindowsPreserved() {
        let candidates = [
            // Finder: 同一非フルスクリーン座標で二重生成された CGWindow は 1 件に統合する
            RawWindowCandidate(
                id: "cg-2107",
                cgWindowID: 2107,
                pid: 1244,
                applicationName: "Finder",
                bounds: WindowBounds(x: 273, y: 240, width: 1150, height: 688),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "cg-2085",
                cgWindowID: 2085,
                pid: 1244,
                applicationName: "Finder",
                bounds: WindowBounds(x: 273, y: 240, width: 1150, height: 688),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            ),
            // VS Code: 1 枚が AX 捕捉済みでも、別スペースにある 2 枚目のフルスクリーンウィンドウは両方保持する
            RawWindowCandidate(
                id: "ax-vscode-1",
                cgWindowID: 55,
                pid: 1081,
                applicationName: "Code",
                title: "Wintch",
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                zOrderIndex: 2
            ),
            RawWindowCandidate(
                id: "cg-4880",
                cgWindowID: 4880,
                pid: 1081,
                applicationName: "Code",
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 3
            ),
            // Google Chrome: AX 未捕捉の別スペースに 2 枚のフルスクリーンウィンドウが存在する場合も両方保持する
            RawWindowCandidate(
                id: "cg-4989",
                cgWindowID: 4989,
                pid: 5453,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 88, width: 1920, height: 992),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 4
            ),
            RawWindowCandidate(
                id: "cg-2161",
                cgWindowID: 2161,
                pid: 5453,
                applicationName: "Google Chrome",
                bounds: WindowBounds(x: 0, y: 88, width: 1920, height: 992),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 5
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["cg-2107", "ax-vscode-1", "cg-4880", "cg-4989", "cg-2161"])
    }

    /// AX 未捕捉の別スペースに異なる矩形の通常ウィンドウが複数ある場合、1 件へ集約せず両方残ることを検証する
    @Test("AX未捕捉アプリでも異なる座標・サイズの通常ウィンドウが複数あれば個別に保持する")
    func axUncoveredPIDPreservesMultipleDistinctNonFullscreenWindows() {
        let candidates = [
            RawWindowCandidate(
                id: "cg-wezterm-sub",
                cgWindowID: 3001,
                pid: 2500,
                applicationName: "WezTerm",
                bounds: WindowBounds(x: 100, y: 120, width: 1200, height: 600),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "cg-wezterm-fullscreen",
                cgWindowID: 3002,
                pid: 2500,
                applicationName: "WezTerm",
                bounds: WindowBounds(x: 0, y: 38, width: 1512, height: 944),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["cg-wezterm-sub", "cg-wezterm-fullscreen"])
    }

    /// 実質サイズを持つフローティングウィンドウ（layer=3 / AXFloatingWindow）が通過し、小サイズ補助窓が除外されることを検証する
    @Test("通常サイズのフローティングウィンドウを通過させ小サイズのフローティング補助窓を除外する")
    func floatingWindowsAreFilteredBySubstantialSize() {
        let candidates = [
            // Gemini ミニチャット等の通常サイズフローティングウィンドウ（AX 情報あり）
            RawWindowCandidate(
                id: "ax-gemini-floating",
                cgWindowID: 3026,
                pid: 4000,
                applicationName: "Gemini",
                title: "Gemini",
                layer: 3,
                bounds: WindowBounds(x: 267, y: 149, width: 1386, height: 811),
                axRole: "AXWindow",
                axSubrole: "AXFloatingWindow",
                hasAXInfo: true
            ),
            // システムフローティングサブロールかつ十分大きいパネル
            RawWindowCandidate(
                id: "ax-system-floating",
                cgWindowID: 3027,
                pid: 4001,
                applicationName: "QuickNote",
                title: "メモ",
                layer: 3,
                bounds: WindowBounds(x: 100, y: 100, width: 400, height: 300),
                axRole: "AXWindow",
                axSubrole: "AXSystemFloatingWindow",
                hasAXInfo: true
            ),
            // 64x64 のフルスクリーン補助窓（layer=3）は除外される
            RawWindowCandidate(
                id: "cg-floating-thumbnail",
                cgWindowID: 2959,
                pid: 4000,
                applicationName: "Gemini",
                layer: 3,
                bounds: WindowBounds(x: 903, y: 953, width: 64, height: 64),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            // 小サイズのフローティングツールパレット（AXFloatingWindow でも最小サイズ未満は除外）
            RawWindowCandidate(
                id: "ax-tiny-palette",
                cgWindowID: 3030,
                pid: 4002,
                applicationName: "Designer",
                title: "Colors",
                layer: 3,
                bounds: WindowBounds(x: 10, y: 10, width: 150, height: 120),
                axRole: "AXWindow",
                axSubrole: "AXFloatingWindow",
                hasAXInfo: true
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["ax-gemini-floating", "ax-system-floating"])
    }

    /// AX 未捕捉のアプリで画面表示中（isOnScreen == true）の実サイズ CGWindow のみが存在する場合に救済されることを検証する
    @Test("AX未捕捉で表示中の実サイズウィンドウのみ存在するアプリは代表1件を救済し、AX捕捉済みアプリの裏窓は除外する")
    func onScreenFallbackRescuesUncoveredAppWithoutLeakingCoveredOverlays() {
        let candidates = [
            // AX で捕捉できなかった表示中のフローティングウィンドウとフルスクリーン本体（未捕捉 PID）
            RawWindowCandidate(
                id: "cg-gemini-floating",
                cgWindowID: 3026,
                pid: 5000,
                applicationName: "Gemini",
                layer: 3,
                bounds: WindowBounds(x: 267, y: 149, width: 1386, height: 811),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "cg-gemini-main",
                cgWindowID: 2958,
                pid: 5000,
                applicationName: "Gemini",
                layer: 0,
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true,
                zOrderIndex: 1
            ),
            // ツールバー帯は表示中フォールバックでも除外される
            RawWindowCandidate(
                id: "cg-gemini-toolbar",
                cgWindowID: 3135,
                pid: 5000,
                applicationName: "Gemini",
                layer: 0,
                bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 52),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true,
                zOrderIndex: 2
            ),
            // 既に AX で捕捉されている別アプリの isOnScreen == true 内部オーバーレイは引き続き除外される
            RawWindowCandidate(
                id: "ax-covered-main",
                cgWindowID: 6001,
                pid: 5001,
                applicationName: "Browser",
                title: "Main",
                layer: 0,
                bounds: WindowBounds(x: 0, y: 0, width: 1200, height: 800),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                zOrderIndex: 3
            ),
            RawWindowCandidate(
                id: "cg-covered-overlay",
                cgWindowID: 6002,
                pid: 5001,
                applicationName: "Browser",
                layer: 0,
                bounds: WindowBounds(x: 0, y: 0, width: 800, height: 600),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true,
                zOrderIndex: 4
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["cg-gemini-main", "ax-covered-main"])
    }

    /// システム設定（com.apple.systempreferences）の 500x500 内部補助 CGWindow が
    /// AX 捕捉済み時・未捕捉時・ウィンドウクローズ時のいずれでも誤表示されないことを検証する
    @Test("システム設定の500x500内部補助ウィンドウを除外し1件のみ表示する")
    func systemSettingsExcludesHiddenBackingWindowInAllStates() {
        let backingWindow = RawWindowCandidate(
            id: "cg-4515",
            cgWindowID: 4515,
            pid: 90166,
            bundleIdentifier: "com.apple.systempreferences",
            applicationName: "システム設定",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 1
        )
        let realCGWindow = RawWindowCandidate(
            id: "cg-4406",
            cgWindowID: 4406,
            pid: 90166,
            bundleIdentifier: "com.apple.systempreferences",
            applicationName: "システム設定",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 90, y: 126, width: 740, height: 625),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 6
        )
        let realAXWindow = RawWindowCandidate(
            id: "ax-90166-1",
            cgWindowID: 4406,
            pid: 90166,
            bundleIdentifier: "com.apple.systempreferences",
            applicationName: "システム設定",
            title: "デバイスの制御とデータへのアクセス",
            layer: 0,
            bounds: WindowBounds(x: 90, y: 126, width: 740, height: 625),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 6
        )
        // 万一別サイズの非表示補助 CGWindow が混入しても AX 捕捉済み・未捕捉ともに 1 件へ絞られる
        let extraUnknownCG = RawWindowCandidate(
            id: "cg-4999",
            cgWindowID: 4999,
            pid: 90166,
            bundleIdentifier: "com.apple.systempreferences",
            applicationName: "システム設定",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 20, y: 100, width: 520, height: 420),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 0
        )

        // 1. AX 捕捉済み + 補助ウィンドウあり（別スペース移動後） -> AX 実ウィンドウ 1 件のみ
        let axCoveredResult = WindowFilter.filterAndMap([backingWindow, extraUnknownCG, realAXWindow])
        #expect(axCoveredResult.map(\.id) == ["ax-90166-1"])

        // 2. AX 未捕捉（起動直後に別スペース） -> Zオーダー上位の補助窓ではなく本体 1 件のみ
        let cgOnlyResult = WindowFilter.filterAndMap([backingWindow, extraUnknownCG, realCGWindow])
        #expect(cgOnlyResult.map(\.id) == ["cg-4406"])

        // 3. ウィンドウが閉じられて 500x500 補助窓のみ残存 -> 0 件
        let closedResult = WindowFilter.filterAndMap([backingWindow])
        #expect(closedResult.isEmpty)
    }

    /// Finder 等で 1 ウィンドウ内に複数タブを開き AX 捕捉済み・未照合候補が同座標で複数存在する場合でも
    /// ウィンドウ単位の 1 件に統合され、表示中タブまたは最新アクティブタブが優先されることを検証する
    @Test("同一非フルスクリーン座標の複数タブ（AX情報あり含む）をウィンドウ単位の1件に統合する")
    func consolidatesMultipleTabsSharingSameWindowBounds() {
        let now = Date()
        let finderBounds = WindowBounds(x: 472, y: 294, width: 1150, height: 688)

        // 現在スペース上で選択中のタブ（isOnScreen == true）が非選択の旧タブ（isOnScreen == false）より優先される
        let activeSpaceTabs = [
            RawWindowCandidate(
                id: "ax-664-old",
                cgWindowID: 5309,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "sawarame_yasushi",
                bounds: finderBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-5),
                zOrderIndex: 1
            ),
            RawWindowCandidate(
                id: "ax-664-active",
                cgWindowID: 5385,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "tmp",
                bounds: finderBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0
            )
        ]
        #expect(WindowFilter.filterAndMap(activeSpaceTabs).map(\.id) == ["ax-664-active"])

        // 別スペース移動後（両方 isOnScreen == false）でも 1 ウィンドウとして最新アクティブの 1 件に統合される
        let offspaceTabs = [
            RawWindowCandidate(
                id: "ax-664-tab1",
                cgWindowID: 5309,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "sawarame_yasushi",
                bounds: finderBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-30),
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "ax-664-tab2",
                cgWindowID: 5385,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "tmp",
                bounds: finderBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now,
                zOrderIndex: 1
            )
        ]
        #expect(WindowFilter.filterAndMap(offspaceTabs).map(\.id) == ["ax-664-tab2"])
    }

    /// 実ディスプレイ矩形（screenBounds）指定時に、1400x850 等の大きめ非フルスクリーン Finder 複数タブは
    /// 1 件へ統合されつつ、別スペースの実際のフルスクリーン複数ウィンドウは引き続き個別保持されることを検証する
    @Test("実画面サイズ基準で大きめ通常ウィンドウの複数タブを統合しつつフルスクリーン複数枚は保持する")
    func usesScreenBoundsToDeduplicateLargeNonFullscreenTabsWhileKeepingFullscreenWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let largeFinderBounds = WindowBounds(x: 120, y: 80, width: 1400, height: 850)
        let fullscreenBounds = WindowBounds(x: 0, y: 88, width: 1920, height: 992)

        let candidates = [
            // Finder: 1400x850（1920x1080 画面に対して非フルスクリーン）の 2 タブは 1 件へ統合
            RawWindowCandidate(
                id: "cg-finder-tab1",
                cgWindowID: 7001,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Documents",
                bounds: largeFinderBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "cg-finder-tab2",
                cgWindowID: 7002,
                pid: 664,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: largeFinderBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            ),
            // Chrome: 別スペースのフルスクリーン 2 枚（1920x992）は両方保持
            RawWindowCandidate(
                id: "cg-chrome-fs1",
                cgWindowID: 8001,
                pid: 5453,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "PR #8",
                bounds: fullscreenBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            ),
            RawWindowCandidate(
                id: "cg-chrome-fs2",
                cgWindowID: 8002,
                pid: 5453,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "Docs",
                bounds: fullscreenBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 3
            )
        ]

        let result = WindowFilter.filterAndMap(candidates, screenBounds: screens)
        #expect(result.map(\.id) == ["cg-finder-tab1", "cg-chrome-fs1", "cg-chrome-fs2"])
    }

    /// 同じスペースに重なって表示されている独立した 2 ウィンドウ（両方 isOnScreen == true && hasAXInfo == true）や
    /// 最小化状態が異なるウィンドウは誤統合せず両方保持することを検証する
    @Test("同スペース同時表示の別ウィンドウおよび最小化状態が異なるウィンドウは統合しない")
    func preservesDistinctOnScreenAndMinimizedWindowsAtSameBounds() {
        let sameBounds = WindowBounds(x: 200, y: 150, width: 900, height: 600)
        let candidates = [
            RawWindowCandidate(
                id: "ax-win-1",
                cgWindowID: 101,
                pid: 700,
                applicationName: "Finder",
                title: "Desktop",
                bounds: sameBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "ax-win-2",
                cgWindowID: 102,
                pid: 700,
                applicationName: "Finder",
                title: "Applications",
                bounds: sameBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                zOrderIndex: 1
            ),
            RawWindowCandidate(
                id: "ax-win-3-min",
                cgWindowID: 103,
                pid: 700,
                applicationName: "Finder",
                title: "Movies",
                bounds: sameBounds,
                isMinimized: true,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                zOrderIndex: 2
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["ax-win-1", "ax-win-2", "ax-win-3-min"])
    }

    /// メモアプリ（com.apple.Notes）で 1 枚しかウィンドウを開いていない状態（現在スペース／別スペース双方）で、
    /// 未表示の 475x600 補助ウィンドウ、500x500 バックキングウィンドウ、および他のタイトルなし画面外 cg-* が除外されることを検証する
    @Test("メモアプリが1ウィンドウのみのとき非表示補助ウィンドウを除外し1件のみ表示する")
    func notesAppExcludesHiddenAuxiliaryAndBackingWindowsWhenSingleWindowOpen() {
        let realNotesSameSpace = RawWindowCandidate(
            id: "ax-71905-main",
            cgWindowID: 7248,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: "eco検定 – 14件のメモ",
            layer: 0,
            bounds: WindowBounds(x: 487, y: 30, width: 1157, height: 1046),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 3
        )
        let hiddenAux475 = RawWindowCandidate(
            id: "cg-7247",
            cgWindowID: 7247,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4
        )
        let hiddenBacking500 = RawWindowCandidate(
            id: "cg-7249",
            cgWindowID: 7249,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 5
        )
        let unknownUntitledOffscreenCG = RawWindowCandidate(
            id: "cg-7299",
            cgWindowID: 7299,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            layer: 0,
            bounds: WindowBounds(x: 300, y: 200, width: 620, height: 480),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 6
        )

        // 1. 現在スペースに 1 枚ある場合
        let sameSpaceResult = WindowFilter.filterAndMap([
            realNotesSameSpace,
            hiddenAux475,
            hiddenBacking500,
            unknownUntitledOffscreenCG
        ])
        #expect(sameSpaceResult.map(\.id) == ["ax-71905-main"])

        // 2. 別スペースに 1 枚ある場合（kAXFocusedWindow 等で AX 捕捉済みだが isOnScreen == false）
        let realNotesOtherSpace = RawWindowCandidate(
            id: "ax-71905-main",
            cgWindowID: 7248,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: "eco検定 – 14件のメモ",
            layer: 0,
            bounds: WindowBounds(x: 487, y: 30, width: 1157, height: 1046),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let otherSpaceResult = WindowFilter.filterAndMap([
            realNotesOtherSpace,
            hiddenAux475,
            hiddenBacking500,
            unknownUntitledOffscreenCG
        ])
        #expect(otherSpaceResult.map(\.id) == ["ax-71905-main"])
    }

    /// ウィンドウをすべて閉じた状態のメモアプリや、500x500 未表示バックキングウィンドウのみを持つ
    /// Gemini・汎用アプリからゴースト項目が一切生成されないことを検証する
    @Test("全閉後のメモや500x500裏方窓のみの待機中アプリは0件になる")
    func closedAndIdleAppsExcludeHiddenBackingWindows() {
        let notesClosedCandidates = [
            RawWindowCandidate(
                id: "cg-7247",
                cgWindowID: 7247,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: nil,
                bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            RawWindowCandidate(
                id: "cg-7249",
                cgWindowID: 7249,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: nil,
                bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false
            )
        ]
        #expect(WindowFilter.filterAndMap(notesClosedCandidates).isEmpty)

        let geminiIdleCandidate = RawWindowCandidate(
            id: "cg-7261",
            cgWindowID: 7261,
            pid: 72152,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: nil,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(WindowFilter.filterAndMap([geminiIdleCandidate]).isEmpty)

        let genericIdleCandidate = RawWindowCandidate(
            id: "cg-generic-500",
            cgWindowID: 9100,
            pid: 80001,
            bundleIdentifier: "com.example.swiftuiapp",
            applicationName: "SwiftUIApp",
            title: nil,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(WindowFilter.filterAndMap([genericIdleCandidate]).isEmpty)
    }

    /// メモアプリで実際に複数ウィンドウを開いた場合、空タイトルの実 AX ウィンドウ、
    /// および x=0, 500x500 に実際に開かれたユーザーウィンドウが誤除外されないことを検証する
    @Test("メモの複数実ウィンドウおよび実在する無題・500x500ウィンドウは保持される")
    func preservesNotesMultiWindowsAndLegitimateUntitledOrZeroOriginWindows() {
        let candidates = [
            RawWindowCandidate(
                id: "ax-notes-1",
                cgWindowID: 7248,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: "eco検定 – 14件のメモ",
                bounds: WindowBounds(x: 487, y: 30, width: 1157, height: 1046),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "ax-notes-2",
                cgWindowID: 7301,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: "買い物リスト",
                bounds: WindowBounds(x: 120, y: 120, width: 520, height: 640),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                zOrderIndex: 1
            ),
            // メニュー補完によりタイトルが確定した別スペースの実ウィンドウ
            RawWindowCandidate(
                id: "cg-notes-3",
                cgWindowID: 7302,
                pid: 71905,
                bundleIdentifier: "com.apple.Notes",
                applicationName: "メモ",
                title: "議事録",
                bounds: WindowBounds(x: 600, y: 140, width: 560, height: 680),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            ),
            // 意図的に開かれた空タイトルの標準 AX ウィンドウ（x=0, 500x500 でも hasAXInfo == true なら保持）
            RawWindowCandidate(
                id: "ax-untitled-500",
                cgWindowID: 8801,
                pid: 8800,
                bundleIdentifier: "com.apple.TextEdit",
                applicationName: "テキストエディット",
                title: "",
                bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                zOrderIndex: 3
            ),
            // 画面上に実際に表示中の x=0, 500x500 ウィンドウ（isOnScreen == true なら保持）
            RawWindowCandidate(
                id: "cg-onscreen-500",
                cgWindowID: 8802,
                pid: 8801,
                bundleIdentifier: "com.example.viewer",
                applicationName: "Viewer",
                title: nil,
                bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: true,
                zOrderIndex: 4
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == [
            "ax-notes-1",
            "ax-notes-2",
            "cg-notes-3",
            "ax-untitled-500",
            "cg-onscreen-500"
        ])
    }

    /// Google Chrome のタブ・ウィンドウをすべて閉じた後（アプリ未終了）に画面外に残存する
    /// 無名空き殻 CGWindow（1920x1042 等）や予測変換ポップアップ（1344x378 等）が除外されて 0 件になり、
    /// 一方で別スペースのメニュー確定済みウィンドウや実 AX ウィンドウは保持されることを検証する
    @Test("Google Chrome全閉後の画面外無名空き殻CGWindowを除外し実ウィンドウのみ保持する")
    func chromeExcludesBlankOffscreenShellsWhenAllWindowsClosedAndKeepsRealWindows() {
        let blankFullscreenShell = RawWindowCandidate(
            id: "cg-377",
            cgWindowID: 377,
            pid: 1109,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 38, width: 1920, height: 1042),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 16
        )
        let omniboxPopup = RawWindowCandidate(
            id: "cg-76",
            cgWindowID: 76,
            pid: 1109,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 99, y: 26, width: 1344, height: 378),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 31
        )

        // 1. すべてのタブ・ウィンドウを閉じた待機状態 -> 0 件
        let allClosedResult = WindowFilter.filterAndMap([blankFullscreenShell, omniboxPopup])
        #expect(allClosedResult.isEmpty)

        // 2. 複数ウィンドウのうち 1 枚を閉じて実ウィンドウ 1 枚（AX またはメニュー確定タイトル付き）が残っている状態 -> 実ウィンドウのみ
        let survivingAXWindow = RawWindowCandidate(
            id: "ax-1109-main",
            cgWindowID: 58,
            pid: 1109,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: "Issues · sawarame/Wintch - Google Chrome",
            cgWindowName: "Issues · sawarame/Wintch",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 88, width: 1920, height: 992),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 82
        )
        let survivingMenuPairedCG = RawWindowCandidate(
            id: "cg-409",
            cgWindowID: 409,
            pid: 1109,
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            title: "新しいタブ",
            cgWindowName: "新しいタブ",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 122, width: 1920, height: 958),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 87
        )

        let screenBounds = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let partialClosedResult = WindowFilter.filterAndMap(
            [blankFullscreenShell, omniboxPopup, survivingAXWindow, survivingMenuPairedCG],
            screenBounds: screenBounds
        )
        #expect(partialClosedResult.map(\.id) == ["ax-1109-main", "cg-409"])
    }

    /// Figma のウィンドウをすべて閉じた後（アプリ未終了）に画面外へ残存する
    /// 未表示フローティング補助 CGWindow（layer=3, 400x600）や高さ 30pt バー群が除外されて 0 件になり、
    /// 汎用アプリでも AX 未捕捉かつ画面外のフローティング補助窓（layer=3）が補完されない一方、
    /// Figma で実際に開いているウィンドウは保持されることを検証する
    @Test("Figma全閉後の未表示フローティング補助CGWindowを除外し実ウィンドウのみ保持する")
    func figmaExcludesHiddenFloatingBackingWindowWhenClosedAndKeepsRealWindows() {
        let figmaHiddenFloating400 = RawWindowCandidate(
            id: "cg-175",
            cgWindowID: 175,
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: nil,
            cgWindowName: "Figma",
            layer: 3,
            bounds: WindowBounds(x: 760, y: 208, width: 400, height: 600),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 1
        )
        let figmaTopStrip = RawWindowCandidate(
            id: "cg-172",
            cgWindowID: 172,
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 0
        )
        let genericOffscreenFloating = RawWindowCandidate(
            id: "cg-generic-floating-offscreen",
            cgWindowID: 9500,
            pid: 9500,
            bundleIdentifier: "com.example.electron",
            applicationName: "ElectronApp",
            title: nil,
            cgWindowName: "ElectronApp",
            layer: 3,
            bounds: WindowBounds(x: 500, y: 300, width: 420, height: 320),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 2
        )

        // 1. 全ウィンドウ閉鎖状態では Figma の残骸および未登録アプリの画面外 layer=3 残骸ともに 0 件
        #expect(WindowFilter.filterAndMap([figmaTopStrip, figmaHiddenFloating400, genericOffscreenFloating]).isEmpty)

        // 2. Figma で通常ウィンドウ（AX 捕捉済み・別スペースメニュー確定済み）が開かれている場合は保持し、裏方 400x600 のみ除外する
        let figmaAXWindow = RawWindowCandidate(
            id: "ax-4111-1",
            cgWindowID: 510,
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: "Design System — Figma",
            cgWindowName: "Design System",
            layer: 0,
            bounds: WindowBounds(x: 100, y: 80, width: 1440, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 3
        )
        let figmaOffspaceWindow = RawWindowCandidate(
            id: "cg-511",
            cgWindowID: 511,
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: "Prototype — Figma",
            cgWindowName: "Prototype",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 38, width: 1920, height: 1042),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4
        )
        let openResult = WindowFilter.filterAndMap(
            [figmaTopStrip, figmaHiddenFloating400, figmaAXWindow, figmaOffspaceWindow],
            screenBounds: [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        )
        #expect(openResult.map(\.id) == ["ax-4111-1", "cg-511"])
    }

    /// Gemini（com.google.GeminiMacOS）のウィンドウを閉じた後（アプリ起動継続中）に画面外へ残存する
    /// 任意サイズの orderOut 済み無名 CGWindow（1305x988 等）や 500x500 裏方窓が除外されて 0 件になり、
    /// 一方で現在スペースの AX 実ウィンドウや別スペースのメニュー確定済みウィンドウは保持されることを検証する
    @Test("Geminiのウィンドウ全閉後に残存する画面外無名CGWindowを除外し開いている実ウィンドウのみ保持する")
    func geminiExcludesOrderOutOffscreenWindowWhenClosedAndKeepsOpenWindows() {
        let geminiClosedOrderOutWindow = RawWindowCandidate(
            id: "cg-1094",
            cgWindowID: 1094,
            pid: 6017,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 34, y: 46, width: 1305, height: 988),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let geminiMiniAuxWindow = RawWindowCandidate(
            id: "cg-1095",
            cgWindowID: 1095,
            pid: 6017,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: nil,
            cgWindowName: "",
            layer: 3,
            bounds: WindowBounds(x: 474, y: 946, width: 84, height: 77),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 9
        )

        // 1. 全ウィンドウ閉鎖状態（orderOut 済み通常サイズ窓＋補助窓のみ） -> 0 件
        #expect(WindowFilter.filterAndMap([geminiMiniAuxWindow, geminiClosedOrderOutWindow]).isEmpty)

        // 2. 現在スペースに実ウィンドウが開いている場合（AX 捕捉済み）と別スペースのメニュー確定窓は保持し、閉鎖済み残骸は除外する
        let geminiOpenAXWindow = RawWindowCandidate(
            id: "ax-6017-1",
            cgWindowID: 1094,
            pid: 6017,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: "Gemini",
            cgWindowName: "Gemini",
            layer: 0,
            bounds: WindowBounds(x: 34, y: 46, width: 1305, height: 988),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let geminiOpenOffspaceWindow = RawWindowCandidate(
            id: "cg-2001",
            cgWindowID: 2001,
            pid: 6017,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: "別チャット",
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 100, y: 80, width: 960, height: 720),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 5
        )
        let closedOtherWindow = RawWindowCandidate(
            id: "cg-2002",
            cgWindowID: 2002,
            pid: 6017,
            bundleIdentifier: "com.google.GeminiMacOS",
            applicationName: "Gemini",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 200, y: 120, width: 900, height: 700),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 6
        )

        let openResult = WindowFilter.filterAndMap([
            geminiMiniAuxWindow,
            geminiOpenAXWindow,
            geminiOpenOffspaceWindow,
            closedOtherWindow
        ])
        #expect(openResult.map(\.id) == ["ax-6017-1", "cg-2001"])
    }

    /// LINE（jp.naver.line.mac）のウィンドウをすべて閉じた後（アプリ本体のみ起動中）に画面外へ残存する
    /// 非表示の通常サイズ無名 CGWindow（604x421 や任意リサイズサイズ）および共通 500x500 裏方窓が除外されて 0 件になり、
    /// 一方で現在スペースの AX 実ウィンドウ・画面表示中ウィンドウ・別スペースのメニュー確定済みウィンドウは保持されることを検証する
    @Test("LINEのウィンドウ全閉後に残存する画面外無名CGWindowを除外し開いている実ウィンドウのみ保持する")
    func lineExcludesOffscreenHiddenWindowWhenClosedAndKeepsOpenWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]
        let lineClosedMainCGWindow = RawWindowCandidate(
            id: "cg-51",
            cgWindowID: 51,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 231, y: 105, width: 604, height: 421),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 118
        )
        let lineClosedResizedCGWindow = RawWindowCandidate(
            id: "cg-52",
            cgWindowID: 52,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 180, y: 90, width: 920, height: 680),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 119
        )
        let lineBacking500Window = RawWindowCandidate(
            id: "cg-373",
            cgWindowID: 373,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 550, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 23
        )

        // 1. 全ウィンドウ閉鎖状態（非表示通常サイズ無名 CGWindow 群＋500x500 共通裏方窓のみ） -> 0 件
        #expect(
            WindowFilter.filterAndMap(
                [lineBacking500Window, lineClosedMainCGWindow, lineClosedResizedCGWindow],
                screenBounds: screens
            ).isEmpty
        )

        // 2. 現在スペースで開いている AX 実ウィンドウおよび別スペースのメニュー確定済みウィンドウは保持し、閉鎖済み残骸は除外する
        let lineOpenAXWindow = RawWindowCandidate(
            id: "ax-644-1",
            cgWindowID: 51,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: "LINE",
            cgWindowName: "LINE",
            layer: 0,
            bounds: WindowBounds(x: 231, y: 105, width: 604, height: 421),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let lineOpenOffspaceWindow = RawWindowCandidate(
            id: "cg-601",
            cgWindowID: 601,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: "トークルーム",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 120, y: 80, width: 720, height: 560),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )

        let openResult = WindowFilter.filterAndMap(
            [lineBacking500Window, lineOpenAXWindow, lineOpenOffspaceWindow, lineClosedResizedCGWindow],
            screenBounds: screens
        )
        #expect(openResult.map(\.id) == ["ax-644-1", "cg-601"])

        // 3. AX 未捕捉でも画面表示中（isOnScreen == true）の実サイズウィンドウは救済対象として保持する
        let lineOnScreenCGOnlyWindow = RawWindowCandidate(
            id: "cg-602",
            cgWindowID: 602,
            pid: 644,
            bundleIdentifier: "jp.naver.line.mac",
            applicationName: "LINE",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 231, y: 105, width: 604, height: 421),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 2
        )
        let onScreenRescueResult = WindowFilter.filterAndMap(
            [lineBacking500Window, lineOnScreenCGOnlyWindow],
            screenBounds: screens
        )
        #expect(onScreenRescueResult.map(\.id) == ["cg-602"])

        // 4. 他アプリの通常サイズ画面外 CGWindow（既定ポリシー .allow）には影響しない
        let otherAppOffscreenWindow = RawWindowCandidate(
            id: "cg-900",
            cgWindowID: 900,
            pid: 9999,
            bundleIdentifier: "com.example.other",
            applicationName: "OtherApp",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 231, y: 105, width: 604, height: 421),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 30
        )
        let otherResult = WindowFilter.filterAndMap(
            [lineClosedMainCGWindow, otherAppOffscreenWindow],
            screenBounds: screens
        )
        #expect(otherResult.map(\.id) == ["cg-900"])
    }

    /// Zoom（us.zoom.xos）のウィンドウをすべて閉じた後（アプリ本体のみ起動中）に画面外へ残存する
    /// 非表示の通常サイズ無名 CGWindow（1280x960・880x600・1920x1050 や任意サイズ）が除外されて 0 件になり、
    /// 一方で現在スペースの AX 実ウィンドウ・画面表示中ウィンドウ・別スペースのメニュー確定済みウィンドウは保持され、
    /// 非最小化オフスクリーンキャッシュの生存再検証も整合することを検証する
    @Test("Zoomのウィンドウ全閉後に残存する画面外無名CGWindowを除外し開いている実ウィンドウのみ保持する")
    func zoomExcludesOffscreenHiddenWindowsWhenClosedAndKeepsRealWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]
        let zoomClosed1280 = RawWindowCandidate(
            id: "cg-7101",
            cgWindowID: 7101,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 288, y: 47, width: 1280, height: 960),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 110
        )
        let zoomClosed880 = RawWindowCandidate(
            id: "cg-7102",
            cgWindowID: 7102,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 400, y: 135, width: 880, height: 600),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 111
        )
        let zoomClosed1920 = RawWindowCandidate(
            id: "cg-7103",
            cgWindowID: 7103,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: -112, y: -1050, width: 1920, height: 1050),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 112
        )
        let zoomClosedResized = RawWindowCandidate(
            id: "cg-7104",
            cgWindowID: 7104,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 160, y: 90, width: 1040, height: 720),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 113
        )

        // 1. 全ウィンドウ閉鎖状態（複数の非表示通常サイズ無名 CGWindow 群のみ） -> 0 件
        #expect(
            WindowFilter.filterAndMap(
                [zoomClosed1280, zoomClosed880, zoomClosed1920, zoomClosedResized],
                screenBounds: screens
            ).isEmpty
        )

        // 2. 現在スペースで開いている AX 実ウィンドウおよび別スペースのメニュー確定済みウィンドウは保持し、閉鎖済み残骸は除外する
        let zoomOpenAXWindow = RawWindowCandidate(
            id: "ax-5120-1",
            cgWindowID: 7101,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: "Zoom Workplace",
            cgWindowName: "Zoom Workplace",
            layer: 0,
            bounds: WindowBounds(x: 288, y: 47, width: 1280, height: 960),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let zoomOpenOffspaceWindow = RawWindowCandidate(
            id: "cg-7201",
            cgWindowID: 7201,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: "Zoom ミーティング",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 100, y: 80, width: 1100, height: 760),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )

        let openResult = WindowFilter.filterAndMap(
            [zoomOpenAXWindow, zoomOpenOffspaceWindow, zoomClosed880, zoomClosed1920],
            screenBounds: screens
        )
        #expect(openResult.map(\.id) == ["ax-5120-1", "cg-7201"])

        // 3. AX 未捕捉でも画面表示中（isOnScreen == true）の実サイズウィンドウは救済対象として保持する
        let zoomBacking500Window = RawWindowCandidate(
            id: "cg-7200",
            cgWindowID: 7200,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 550, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 23
        )
        let zoomOnScreenCGOnlyWindow = RawWindowCandidate(
            id: "cg-7202",
            cgWindowID: 7202,
            pid: 5120,
            bundleIdentifier: "us.zoom.xos",
            applicationName: "zoom.us",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 288, y: 47, width: 1280, height: 960),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 2
        )
        let onScreenRescueResult = WindowFilter.filterAndMap(
            [zoomBacking500Window, zoomOnScreenCGOnlyWindow],
            screenBounds: screens
        )
        #expect(onScreenRescueResult.map(\.id) == ["cg-7202"])

        // 4. 非最小化オフスクリーンキャッシュは、最新 AX スキャンおよびウィンドウメニューに不在なら破棄対象となり、
        //    最小化・アプリ非表示・メニュー掲載時は保持される
        let zoomProfile = AppWindowProfileRegistry.profile(for: "us.zoom.xos")
        #expect(zoomProfile.requiresLiveVerificationWhenOffscreen == true)
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: zoomProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Zoom Workplace",
                applicationName: "zoom.us",
                menuItems: []
            ) == false
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: zoomProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: true,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Zoom Workplace",
                applicationName: "zoom.us",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: zoomProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: true,
                isCGOnScreen: false,
                title: "Zoom Workplace",
                applicationName: "zoom.us",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: zoomProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Zoom ミーティング",
                applicationName: "zoom.us",
                menuItems: [
                    WindowMenuItemSnapshot(
                        title: "Zoom ミーティング",
                        identifier: WindowMenuExtractor.standardWindowActionIdentifier,
                        index: 0
                    )
                ]
            ) == true
        )

        // 5. 他アプリの通常サイズ画面外 CGWindow（既定ポリシー .allow）には影響しない
        let otherAppOffscreenWindow = RawWindowCandidate(
            id: "cg-910",
            cgWindowID: 910,
            pid: 9998,
            bundleIdentifier: "com.example.other",
            applicationName: "OtherApp",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 288, y: 47, width: 1280, height: 960),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 30
        )
        let otherResult = WindowFilter.filterAndMap(
            [zoomClosed1280, otherAppOffscreenWindow],
            screenBounds: screens
        )
        #expect(otherResult.map(\.id) == ["cg-910"])
    }

    /// カレンダー（com.apple.iCal）が開いている状態および全閉状態で、
    /// 未表示の裏方 CGWindow（x=0, 346x240）や別サイズの無名画面外 CGWindow が除外され、
    /// 一方で AX 捕捉済み・画面表示中・非空タイトル付きの実ウィンドウは保持されることを検証する
    @Test("カレンダーの346x240裏方窓および無名画面外CGWindowを除外し実ウィンドウのみ保持する")
    func calendarExcludesHiddenBackingAndUntitledOffscreenWindowsAndKeepsRealWindows() {
        let calendarHiddenBacking346 = RawWindowCandidate(
            id: "cg-7454",
            cgWindowID: 7454,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 53
        )
        let calendarOtherUntitledOffscreen = RawWindowCandidate(
            id: "cg-7499",
            cgWindowID: 7499,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 240, y: 180, width: 420, height: 320),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 55
        )

        // 1. 既知の 346x240 裏方ウィンドウは isValid の段階で即座に除外される
        #expect(!WindowFilter.isValid(calendarHiddenBacking346))

        // 2. 実ウィンドウがない状態では裏方 346x240 も別サイズの無名画面外候補もすべて除外され 0 件になる
        #expect(WindowFilter.filterAndMap([calendarHiddenBacking346, calendarOtherUntitledOffscreen]).isEmpty)

        // 3. 実ウィンドウ（AX 捕捉済み現在／別スペース・非空タイトル付き別スペース窓）が開いている場合はそれらのみを保持する
        let calendarMainAXOnScreen = RawWindowCandidate(
            id: "ax-43808-main",
            cgWindowID: 7450,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: "カレンダー",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 30, width: 1680, height: 1020),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 57
        )
        let calendarTitledOffspace = RawWindowCandidate(
            id: "cg-7501",
            cgWindowID: 7501,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: "空き時間状況パネル",
            cgWindowName: "空き時間状況パネル",
            layer: 0,
            bounds: WindowBounds(x: 160, y: 120, width: 780, height: 540),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 58
        )
        let openResult = WindowFilter.filterAndMap(
            [
                calendarHiddenBacking346,
                calendarOtherUntitledOffscreen,
                calendarMainAXOnScreen,
                calendarTitledOffspace
            ],
            screenBounds: [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]
        )
        #expect(openResult.map(\.id) == ["ax-43808-main", "cg-7501"])

        // 4. カレンダーが別スペースにあり AX 捕捉済み（isOnScreen == false）の場合も本物のメインウィンドウは保持し裏方窓のみ除外する
        let calendarMainAXOtherSpace = RawWindowCandidate(
            id: "ax-43808-main",
            cgWindowID: 7450,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: "カレンダー",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 30, width: 1680, height: 1020),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 57
        )
        let otherSpaceResult = WindowFilter.filterAndMap(
            [calendarHiddenBacking346, calendarOtherUntitledOffscreen, calendarMainAXOtherSpace],
            screenBounds: [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]
        )
        #expect(otherSpaceResult.map(\.id) == ["ax-43808-main"])

        // 5. 画面表示中の実ウィンドウ（AX 未捕捉時フォールバック救済対象）は誤除外されない
        let calendarOnScreenUnmatched = RawWindowCandidate(
            id: "cg-7450",
            cgWindowID: 7450,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 30, width: 1680, height: 1020),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 57
        )
        let onScreenFallbackResult = WindowFilter.filterAndMap(
            [calendarHiddenBacking346, calendarOnScreenUnmatched],
            screenBounds: [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]
        )
        #expect(onScreenFallbackResult.map(\.id) == ["cg-7450"])
    }

    /// Xcode（com.apple.dt.Xcode）で 1 枚のみ開いている状態・複数ウィンドウ状態・全閉状態において、
    /// 未表示の裏方 CGWindow（800x800 の App Shortcuts Preview 等）や別サイズの無名画面外 CGWindow が除外され、
    /// 一方で実ウィンドウ（AX 捕捉済み・画面表示中・タイトル保持・800x800 実ウィンドウ）や他アプリは保持されることを検証する
    @Test("Xcodeの800x800裏方窓および無名画面外CGWindowを除外し実ウィンドウのみ保持する")
    func xcodeExcludesHiddenBackingAndUntitledOffscreenWindowsAndKeepsRealWindows() {
        let xcodeHiddenBacking800WithCGName = RawWindowCandidate(
            id: "cg-1394",
            cgWindowID: 1394,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            cgWindowName: "App Shortcuts Preview",
            layer: 0,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 69
        )
        let xcodeHiddenBacking800WithoutCGName = RawWindowCandidate(
            id: "cg-1395",
            cgWindowID: 1395,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 70
        )
        let xcodeOtherUntitledOffscreen = RawWindowCandidate(
            id: "cg-1399",
            cgWindowID: 1399,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 300, y: 200, width: 640, height: 480),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 72
        )

        // 1. 既知の 800x800 裏方ウィンドウは画面収録権限の有無（cgWindowName 有無）を問わず isValid 段階で即座に除外される
        #expect(!WindowFilter.isValid(xcodeHiddenBacking800WithCGName))
        #expect(!WindowFilter.isValid(xcodeHiddenBacking800WithoutCGName))

        // 2. 全閉状態では 800x800 裏方窓も別サイズの無名画面外候補もすべて除外され 0 件になる
        #expect(
            WindowFilter.filterAndMap([
                xcodeHiddenBacking800WithCGName,
                xcodeHiddenBacking800WithoutCGName,
                xcodeOtherUntitledOffscreen
            ]).isEmpty
        )

        // 3. 1 枚のみプロジェクトウィンドウを開いている状態では裏方窓を除外し実ウィンドウ 1 枚のみを保持する
        let xcodeWorkspaceOnScreen = RawWindowCandidate(
            id: "ax-11413-main",
            cgWindowID: 1393,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: "OCRft — OCRft.xcodeproj",
            cgWindowName: "OCRft — OCRft.xcodeproj",
            layer: 0,
            bounds: WindowBounds(x: 254, y: 145, width: 1400, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 71
        )
        let singleWindowResult = WindowFilter.filterAndMap([
            xcodeHiddenBacking800WithCGName,
            xcodeOtherUntitledOffscreen,
            xcodeWorkspaceOnScreen
        ])
        #expect(singleWindowResult.map(\.id) == ["ax-11413-main"])

        // 4. 複数ウィンドウ（別スペースの AX 捕捉済み窓、800x800 の実ウィンドウ、タイトル確定済み別スペース窓）はすべて保持する
        let xcodeOtherSpaceAX = RawWindowCandidate(
            id: "ax-11413-other-space",
            cgWindowID: 1410,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: "Wintch — Package.swift",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 120, y: 80, width: 1400, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 73
        )
        let xcodeReal800PreviewAX = RawWindowCandidate(
            id: "ax-11413-preview-800",
            cgWindowID: 1411,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: "App Shortcuts Preview",
            cgWindowName: "App Shortcuts Preview",
            layer: 0,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 74
        )
        let xcodeTitledOffspace = RawWindowCandidate(
            id: "cg-1412",
            cgWindowID: 1412,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: "Organizer",
            cgWindowName: "Organizer",
            layer: 0,
            bounds: WindowBounds(x: 320, y: 160, width: 960, height: 640),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 75
        )
        let multiWindowResult = WindowFilter.filterAndMap([
            xcodeHiddenBacking800WithCGName,
            xcodeOtherUntitledOffscreen,
            xcodeWorkspaceOnScreen,
            xcodeOtherSpaceAX,
            xcodeReal800PreviewAX,
            xcodeTitledOffspace
        ])
        #expect(
            multiWindowResult.map(\.id) == [
                "ax-11413-main",
                "ax-11413-other-space",
                "ax-11413-preview-800",
                "cg-1412"
            ]
        )

        // 5. 画面表示中の実ウィンドウ（AX 未捕捉時フォールバック救済対象）は誤除外されない
        let xcodeOnScreenUnmatched = RawWindowCandidate(
            id: "cg-1393",
            cgWindowID: 1393,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 254, y: 145, width: 1400, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 71
        )
        let onScreenFallbackResult = WindowFilter.filterAndMap([
            xcodeHiddenBacking800WithCGName,
            xcodeOnScreenUnmatched
        ])
        #expect(onScreenFallbackResult.map(\.id) == ["cg-1393"])

        // 6. 他アプリの 800x800 オフスクリーン CGWindow 候補は Xcode 固有シグネチャに巻き込まれない
        let otherApp800Offscreen = RawWindowCandidate(
            id: "cg-9800",
            cgWindowID: 9800,
            pid: 55555,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 80
        )
        #expect(WindowFilter.filterAndMap([otherApp800Offscreen]).map(\.id) == ["cg-9800"])
    }

    /// Notion（notion.id）をはじめとする Electron 製アプリ全般において、
    /// ウィンドウ閉鎖後に画面外へ残留する任意サイズの非表示 CGWindow（cgWindowName 有無を問わず）を除外し、
    /// 一方で現在スペース・最小化・別スペース（メニュー確定タイトル付き）の実ウィンドウおよび非 Electron アプリを保持することを検証する
    @Test("Electron製アプリの閉鎖済みオフスクリーンCGWindowを除外し開いている実ウィンドウと非Electronアプリを保持する")
    func electronAppsExcludeClosedOrderOutOffscreenWindowsAndKeepOpenWindows() {
        // 1. Notion の全ウィンドウ閉鎖後に残留する元サイズ CGWindow（画面収録ありの cgWindowName 付き／なし双方）と高さ 30pt 補助帯
        let notionClosedWithCGName = RawWindowCandidate(
            id: "cg-335",
            cgWindowID: 335,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: nil,
            cgWindowName: "Log in",
            layer: 0,
            bounds: WindowBounds(x: 300, y: 46, width: 1320, height: 860),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4,
            isElectronApp: true
        )
        let notionClosedWithoutCGName = RawWindowCandidate(
            id: "cg-336",
            cgWindowID: 336,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 180, y: 80, width: 1200, height: 780),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 5,
            isElectronApp: true
        )
        let notionTopStrip = RawWindowCandidate(
            id: "cg-334",
            cgWindowID: 334,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 6,
            isElectronApp: true
        )
        #expect(
            WindowFilter.filterAndMap([
                notionClosedWithCGName,
                notionClosedWithoutCGName,
                notionTopStrip
            ]).isEmpty
        )

        // 2. 複数ウィンドウのうち一部を閉じた状態（現在スペース AX・最小化 AX・別スペースのメニュー確定窓・閉鎖済み窓）
        let notionOpenAX = RawWindowCandidate(
            id: "ax-3713-1",
            cgWindowID: 340,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: "開発タスク",
            cgWindowName: "開発タスク",
            layer: 0,
            bounds: WindowBounds(x: 100, y: 60, width: 1280, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1,
            isElectronApp: true
        )
        let notionMinimizedAX = RawWindowCandidate(
            id: "ax-3713-2",
            cgWindowID: 341,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: "議事録",
            cgWindowName: "議事録",
            layer: 0,
            bounds: WindowBounds(x: 160, y: 90, width: 1100, height: 740),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: true,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2,
            isElectronApp: true
        )
        let notionOtherSpaceMenuTitled = RawWindowCandidate(
            id: "cg-342",
            cgWindowID: 342,
            pid: 3713,
            bundleIdentifier: "notion.id",
            applicationName: "Notion",
            title: "Wiki ホーム",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 240, y: 120, width: 1200, height: 760),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3,
            isElectronApp: true
        )

        let partialCloseResult = WindowFilter.filterAndMap([
            notionOpenAX,
            notionMinimizedAX,
            notionOtherSpaceMenuTitled,
            notionClosedWithCGName,
            notionTopStrip
        ])
        #expect(partialCloseResult.map(\.id) == ["ax-3713-1", "ax-3713-2", "cg-342"])

        // 3. Notion Calendar や未知 Electron アプリでも同様に閉鎖済みオフスクリーン窓が除外される一方、
        //    非 Electron ネイティブアプリの別スペース未捕捉 CGWindow は従来どおり保持される
        let notionCalendarClosed = RawWindowCandidate(
            id: "cg-5100",
            cgWindowID: 5100,
            pid: 8100,
            bundleIdentifier: "com.cron.electron",
            applicationName: "Notion Calendar",
            title: nil,
            cgWindowName: "Notion Calendar",
            layer: 0,
            bounds: WindowBounds(x: 120, y: 80, width: 1180, height: 760),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10,
            isElectronApp: true
        )
        let nativeOffspaceWindow = RawWindowCandidate(
            id: "cg-6200",
            cgWindowID: 6200,
            pid: 9200,
            bundleIdentifier: "com.example.native-editor",
            applicationName: "NativeEditor",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 140, y: 90, width: 1080, height: 720),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 11,
            isElectronApp: false
        )
        let mixedResult = WindowFilter.filterAndMap([notionCalendarClosed, nativeOffspaceWindow])
        #expect(mixedResult.map(\.id) == ["cg-6200"])
    }

    /// macOS 標準「メール」アプリ（com.apple.mail）で全ウィンドウを閉じた後に残留する未表示の 420x632 内部補助ウィンドウや
    /// 共通 500x500 バックキング・その他無名オフスクリーン CGWindow を除外し、
    /// 一方で実ウィンドウ（AX 捕捉済み・画面表示中・メニュー確定タイトル付き別スペース窓）および他アプリを保持することを検証する
    @Test("メールアプリの全ウィンドウ閉鎖後に残留する未表示補助ウィンドウを除外し実ウィンドウと他アプリを保持する")
    func mailAppExcludesHiddenBackingAndUntitledOffscreenWindowsAndKeepsRealWindows() {
        let mailHiddenBacking420WithCGName = RawWindowCandidate(
            id: "cg-361",
            cgWindowID: 361,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "iCloudメールクリーンアップ",
            layer: 0,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let mailHiddenBacking420NoCGName = RawWindowCandidate(
            id: "cg-362",
            cgWindowID: 362,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 11
        )
        let mailCommonBacking500 = RawWindowCandidate(
            id: "cg-360",
            cgWindowID: 360,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 12
        )
        let mailOtherUntitledOffscreen = RawWindowCandidate(
            id: "cg-365",
            cgWindowID: 365,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 240, y: 120, width: 640, height: 480),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 13
        )
        let mailTopStrip = RawWindowCandidate(
            id: "cg-539",
            cgWindowID: 539,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 14
        )
        let mailLayer103Aux = RawWindowCandidate(
            id: "cg-558",
            cgWindowID: 558,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "",
            layer: 103,
            bounds: WindowBounds(x: 1049, y: 943, width: 316, height: 20),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 15
        )

        // 1. 420x632 の未表示内部補助ウィンドウは isValid 段階で早期除外され、全ウィンドウ閉鎖時は 0 件になる
        #expect(!WindowFilter.isValid(mailHiddenBacking420WithCGName))
        #expect(!WindowFilter.isValid(mailHiddenBacking420NoCGName))
        #expect(
            WindowFilter.filterAndMap([
                mailHiddenBacking420WithCGName,
                mailHiddenBacking420NoCGName,
                mailCommonBacking500,
                mailOtherUntitledOffscreen,
                mailTopStrip,
                mailLayer103Aux
            ]).isEmpty
        )

        // 2. 現在スペースの AX 実ウィンドウが存在する場合は実ウィンドウのみを残す
        let mailOpenSameSpaceAX = RawWindowCandidate(
            id: "ax-4268-main",
            cgWindowID: 400,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: "受信 – すべてのアカウント",
            cgWindowName: "受信 – すべてのアカウント",
            layer: 0,
            bounds: WindowBounds(x: 180, y: 80, width: 1280, height: 840),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let sameSpaceResult = WindowFilter.filterAndMap([
            mailOpenSameSpaceAX,
            mailHiddenBacking420WithCGName,
            mailCommonBacking500,
            mailOtherUntitledOffscreen
        ])
        #expect(sameSpaceResult.map(\.id) == ["ax-4268-main"])

        // 3. 別スペースの AX 捕捉済みウィンドウおよびメニュー補完で非空タイトルが確定した cg-* 実ウィンドウは保持する
        let mailOtherSpaceAX = RawWindowCandidate(
            id: "ax-4268-other-space",
            cgWindowID: 401,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: "受信 – すべてのアカウント",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 180, y: 80, width: 1280, height: 840),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2
        )
        let mailOtherSpaceMenuTitledCG = RawWindowCandidate(
            id: "cg-402",
            cgWindowID: 402,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: "新規メッセージ",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 320, y: 140, width: 760, height: 620),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let otherSpaceResult = WindowFilter.filterAndMap([
            mailOtherSpaceAX,
            mailOtherSpaceMenuTitledCG,
            mailHiddenBacking420WithCGName,
            mailOtherUntitledOffscreen
        ])
        #expect(otherSpaceResult.map(\.id) == ["ax-4268-other-space", "cg-402"])

        // 4. AX 未照合でも画面表示中（isOnScreen == true）の実ウィンドウは救済される
        let mailOnScreenUnmatched = RawWindowCandidate(
            id: "cg-403",
            cgWindowID: 403,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "iCloudメールクリーンアップ",
            layer: 0,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 4
        )
        let onScreenFallbackResult = WindowFilter.filterAndMap([
            mailHiddenBacking420NoCGName,
            mailOnScreenUnmatched
        ])
        #expect(onScreenFallbackResult.map(\.id) == ["cg-403"])

        // 5. 他アプリの 420x632 オフスクリーン CGWindow 候補はメール固有シグネチャに巻き込まれない
        let otherApp420Offscreen = RawWindowCandidate(
            id: "cg-9420",
            cgWindowID: 9420,
            pid: 55556,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 20
        )
        #expect(WindowFilter.filterAndMap([otherApp420Offscreen]).map(\.id) == ["cg-9420"])
    }

    /// DBeaver の PartRenderingEngine's limbo に相当する極端画面外退避 CGWindow が
    /// kCGWindowName の有無・解像度依存サイズ・負の極端座標にかかわらず除外され、
    /// 本物の DBeaver ウィンドウ（現在スペース AX・最小化・別スペース／フルスクリーン cg-*）は保持されることを検証する
    @Test("DBeaver の極端画面外退避 CGWindow を kCGWindowName の有無にかかわらず除外し本物のウィンドウは保持する")
    func excludesFarOffscreenParkedDBeaverLimboWhilePreservingRealWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]

        let limboWithCGName = RawWindowCandidate(
            id: "cg-7001",
            cgWindowID: 7001,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: "PartRenderingEngine's limbo",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 10000, width: 1200, height: 675),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let limboWithoutCGName = RawWindowCandidate(
            id: "cg-7002",
            cgWindowID: 7002,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 10000, width: 1200, height: 675),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 11
        )
        let limboOtherResolutionSize = RawWindowCandidate(
            id: "cg-7003",
            cgWindowID: 7003,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 10000, width: 1600, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 12
        )
        let limboNegativeExtreme = RawWindowCandidate(
            id: "cg-7004",
            cgWindowID: 7004,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: -10000, y: -10000, width: 1200, height: 675),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 13
        )

        // 1. 極端退避座標の limbo 候補は screenBounds 指定時・未指定時とも、kCGWindowName 有無を問わず除外される
        for limbo in [limboWithCGName, limboWithoutCGName, limboOtherResolutionSize, limboNegativeExtreme] {
            #expect(WindowFilter.isFarOffscreenParkedWindow(limbo, screenBounds: screens))
            #expect(WindowFilter.isFarOffscreenParkedWindow(limbo))
            #expect(!WindowFilter.isValid(limbo, screenBounds: screens))
            #expect(!WindowFilter.isValid(limbo))
        }
        #expect(
            WindowFilter.filterAndMap(
                [limboWithCGName, limboWithoutCGName, limboOtherResolutionSize, limboNegativeExtreme],
                screenBounds: screens
            ).isEmpty
        )

        // 2. 本物の DBeaver ウィンドウ（現在スペース AX・最小化 AX・別スペース cg-*・フルスクリーン cg-*）はすべて保持される
        let realSameSpaceAX = RawWindowCandidate(
            id: "ax-9100-main",
            cgWindowID: 7101,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: "DBeaver 25.0 - Main",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 100, y: 60, width: 1440, height: 900),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let realMinimizedAX = RawWindowCandidate(
            id: "ax-9100-min",
            cgWindowID: 7102,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: "DBeaver 25.0 - Minimized",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 160, y: 120, width: 1200, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: true,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2
        )
        let realOtherSpaceCG = RawWindowCandidate(
            id: "cg-7103",
            cgWindowID: 7103,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 200, y: 90, width: 1280, height: 820),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let realFullscreenOtherSpaceCG = RawWindowCandidate(
            id: "cg-7104",
            cgWindowID: 7104,
            pid: 9100,
            bundleIdentifier: "org.jkiss.dbeaver.core.product",
            applicationName: "DBeaver",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4
        )

        let result = WindowFilter.filterAndMap(
            [
                realSameSpaceAX,
                realMinimizedAX,
                realOtherSpaceCG,
                realFullscreenOtherSpaceCG,
                limboWithCGName,
                limboWithoutCGName
            ],
            screenBounds: screens
        )
        #expect(result.map(\.id) == ["ax-9100-main", "ax-9100-min", "cg-7103", "cg-7104"])
    }

    /// 極端画面外退避座標の除外における安全ガード（hasAXInfo == true・isOnScreen == true・非空 title）が
    /// いずれか 1 つでも満たされる場合に誤除外しないこと、および空白のみの title は空扱いとなることを検証する
    @Test("極端退避座標除外の安全ガードが実ウィンドウを誤除外しない")
    func respectsSafetyGuardsForFarOffscreenParkedWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let farBounds = WindowBounds(x: 0, y: 10000, width: 1200, height: 675)

        let axCaptured = RawWindowCandidate(
            id: "ax-9201",
            cgWindowID: 9201,
            pid: 9201,
            bundleIdentifier: "com.example.ax",
            applicationName: "AXApp",
            title: nil,
            layer: 0,
            bounds: farBounds,
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 1
        )
        let onScreenCG = RawWindowCandidate(
            id: "cg-9202",
            cgWindowID: 9202,
            pid: 9202,
            bundleIdentifier: "com.example.onscreen",
            applicationName: "OnScreenApp",
            title: nil,
            layer: 0,
            bounds: farBounds,
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 2
        )
        let titledOffscreenCG = RawWindowCandidate(
            id: "cg-9203",
            cgWindowID: 9203,
            pid: 9203,
            bundleIdentifier: "com.example.titled",
            applicationName: "TitledApp",
            title: "Project Window",
            layer: 0,
            bounds: farBounds,
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let whitespaceTitleOffscreenCG = RawWindowCandidate(
            id: "cg-9204",
            cgWindowID: 9204,
            pid: 9204,
            bundleIdentifier: "com.example.whitespace",
            applicationName: "WhitespaceApp",
            title: "  \n\t ",
            layer: 0,
            bounds: farBounds,
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4
        )

        #expect(!WindowFilter.isFarOffscreenParkedWindow(axCaptured, screenBounds: screens))
        #expect(WindowFilter.isValid(axCaptured, screenBounds: screens))

        #expect(!WindowFilter.isFarOffscreenParkedWindow(onScreenCG, screenBounds: screens))

        #expect(!WindowFilter.isFarOffscreenParkedWindow(titledOffscreenCG, screenBounds: screens))
        #expect(WindowFilter.isValid(titledOffscreenCG, screenBounds: screens))

        #expect(WindowFilter.isFarOffscreenParkedWindow(whitespaceTitleOffscreenCG, screenBounds: screens))
        #expect(!WindowFilter.isValid(whitespaceTitleOffscreenCG, screenBounds: screens))

        let result = WindowFilter.filterAndMap(
            [axCaptured, onScreenCG, titledOffscreenCG, whitespaceTitleOffscreenCG],
            screenBounds: screens
        )
        #expect(result.map(\.id) == ["ax-9201", "cg-9202", "cg-9203"])
    }

    /// マルチディスプレイのサブ画面上ウィンドウ、外接矩形から安全マージン（1000pt）未満のはみ出しウィンドウ、
    /// および screenBounds 未指定時のフォールバック閾値（±8000pt）の境界値を検証する
    @Test("マルチディスプレイ・安全マージン境界値・フォールバック閾値境界値を正確に判定する")
    func evaluatesMultiDisplayAndMarginBoundariesForFarOffscreenParkedWindows() {
        let screens = [
            WindowBounds(x: 0, y: 0, width: 1920, height: 1080),
            WindowBounds(x: -2560, y: -360, width: 2560, height: 1440),
            WindowBounds(x: 1920, y: 0, width: 2560, height: 1440)
        ]
        // 外接矩形: x = -2560 ... 4480, y = -360 ... 1440

        func makeOffscreenCG(id: String, bounds: WindowBounds) -> RawWindowCandidate {
            RawWindowCandidate(
                id: id,
                cgWindowID: 8000,
                pid: 9300,
                bundleIdentifier: "com.example.multi",
                applicationName: "MultiDisplayApp",
                title: nil,
                cgWindowName: nil,
                layer: 0,
                bounds: bounds,
                alpha: 1.0,
                isRegularApplication: true,
                isSelf: false,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            )
        }

        // サブ画面上および画面端からわずかに外れたウィンドウは保持する
        let leftSubDisplay = makeOffscreenCG(id: "left-sub", bounds: WindowBounds(x: -2400, y: -200, width: 1200, height: 800))
        let rightSubDisplay = makeOffscreenCG(id: "right-sub", bounds: WindowBounds(x: 2200, y: 100, width: 1200, height: 800))
        let slightOverflow = makeOffscreenCG(id: "slight-overflow", bounds: WindowBounds(x: 4200, y: 1200, width: 800, height: 600))
        let nearOutsideBelow = makeOffscreenCG(id: "near-below", bounds: WindowBounds(x: 100, y: 2439, width: 800, height: 600))
        let nearOutsideAbove = makeOffscreenCG(id: "near-above", bounds: WindowBounds(x: 100, y: -1959, width: 800, height: 600))
        let nearOutsideRight = makeOffscreenCG(id: "near-right", bounds: WindowBounds(x: 5479, y: 100, width: 800, height: 600))
        let nearOutsideLeft = makeOffscreenCG(id: "near-left", bounds: WindowBounds(x: -4359, y: 100, width: 800, height: 600))

        for candidate in [
            leftSubDisplay,
            rightSubDisplay,
            slightOverflow,
            nearOutsideBelow,
            nearOutsideAbove,
            nearOutsideRight,
            nearOutsideLeft
        ] {
            #expect(!WindowFilter.isFarOffscreenParkedWindow(candidate, screenBounds: screens))
            #expect(WindowFilter.isValid(candidate, screenBounds: screens))
        }

        // 外接矩形から安全マージン（1000pt）以上離れた 4 方向はすべて除外する
        let farBelow = makeOffscreenCG(id: "far-below", bounds: WindowBounds(x: 100, y: 2440, width: 800, height: 600))
        let farAbove = makeOffscreenCG(id: "far-above", bounds: WindowBounds(x: 100, y: -1960, width: 800, height: 600))
        let farRight = makeOffscreenCG(id: "far-right", bounds: WindowBounds(x: 5480, y: 100, width: 800, height: 600))
        let farLeft = makeOffscreenCG(id: "far-left", bounds: WindowBounds(x: -4360, y: 100, width: 800, height: 600))

        for candidate in [farBelow, farAbove, farRight, farLeft] {
            #expect(WindowFilter.isFarOffscreenParkedWindow(candidate, screenBounds: screens))
            #expect(!WindowFilter.isValid(candidate, screenBounds: screens))
        }

        // screenBounds 未指定時のフォールバック閾値（±8000pt）の境界値検証
        let fallbackJustInsidePosX = makeOffscreenCG(id: "fb-in-px", bounds: WindowBounds(x: 7999, y: 100, width: 800, height: 600))
        let fallbackJustInsideNegX = makeOffscreenCG(id: "fb-in-nx", bounds: WindowBounds(x: -8799, y: 100, width: 800, height: 600))
        let fallbackJustInsidePosY = makeOffscreenCG(id: "fb-in-py", bounds: WindowBounds(x: 100, y: 7999, width: 800, height: 600))
        let fallbackJustInsideNegY = makeOffscreenCG(id: "fb-in-ny", bounds: WindowBounds(x: 100, y: -8599, width: 800, height: 600))
        for candidate in [
            fallbackJustInsidePosX,
            fallbackJustInsideNegX,
            fallbackJustInsidePosY,
            fallbackJustInsideNegY
        ] {
            #expect(!WindowFilter.isFarOffscreenParkedWindow(candidate))
            #expect(WindowFilter.isValid(candidate))
        }

        let fallbackOutsidePosX = makeOffscreenCG(id: "fb-out-px", bounds: WindowBounds(x: 8000, y: 100, width: 800, height: 600))
        let fallbackOutsideNegX = makeOffscreenCG(id: "fb-out-nx", bounds: WindowBounds(x: -8800, y: 100, width: 800, height: 600))
        let fallbackOutsidePosY = makeOffscreenCG(id: "fb-out-py", bounds: WindowBounds(x: 100, y: 8000, width: 800, height: 600))
        let fallbackOutsideNegY = makeOffscreenCG(id: "fb-out-ny", bounds: WindowBounds(x: 100, y: -8600, width: 800, height: 600))
        for candidate in [
            fallbackOutsidePosX,
            fallbackOutsideNegX,
            fallbackOutsidePosY,
            fallbackOutsideNegY
        ] {
            #expect(WindowFilter.isFarOffscreenParkedWindow(candidate))
            #expect(!WindowFilter.isValid(candidate))
        }
    }

    /// macOS 標準「ミュージック」アプリ（com.apple.Music）で実ウィンドウが 1 枚のみ開いている状態および全閉状態において、
    /// 未表示の 586x523 内部補助ウィンドウ（空白のみタイトル含む）や別サイズの無名画面外 CGWindow を除外し、
    /// 実ウィンドウ（AX 捕捉済み・画面表示中・非空タイトル付き・586x523 実ウィンドウ）および他アプリを保持することを検証する
    @Test("ミュージックアプリの未表示586x523内部補助ウィンドウと無名画面外候補を除外し実ウィンドウと他アプリを保持する")
    func musicAppExcludesHiddenBackingAndUntitledOffscreenWindowsAndKeepsRealWindows() {
        let musicHiddenBacking586WithSpaceCGName = RawWindowCandidate(
            id: "cg-494",
            cgWindowID: 494,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            cgWindowName: " ",
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let musicHiddenBacking586WhitespaceTitle = RawWindowCandidate(
            id: "cg-495",
            cgWindowID: 495,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: " ",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: nil,
            zOrderIndex: 11
        )
        let musicOtherUntitledOffscreen = RawWindowCandidate(
            id: "cg-496",
            cgWindowID: 496,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 320, y: 180, width: 640, height: 480),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 12
        )
        let musicTopStrip = RawWindowCandidate(
            id: "cg-492",
            cgWindowID: 492,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            cgWindowName: "",
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 13
        )

        // 1. 586x523 の未表示内部補助ウィンドウは isValid 段階で早期除外され、全ウィンドウ閉鎖時は 0 件になる
        #expect(!WindowFilter.isValid(musicHiddenBacking586WithSpaceCGName))
        #expect(!WindowFilter.isValid(musicHiddenBacking586WhitespaceTitle))
        #expect(
            WindowFilter.filterAndMap([
                musicHiddenBacking586WithSpaceCGName,
                musicHiddenBacking586WhitespaceTitle,
                musicOtherUntitledOffscreen,
                musicTopStrip
            ]).isEmpty
        )

        // 2. 実ウィンドウが 1 枚のみ開いている場合は裏方 586x523 や別サイズ無名画面外候補を除外し実ウィンドウのみ残す
        let musicMainAX = RawWindowCandidate(
            id: "ax-4988-main",
            cgWindowID: 493,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: "ミュージック",
            cgWindowName: "ミュージック",
            layer: 0,
            bounds: WindowBounds(x: 417, y: 154, width: 980, height: 600),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let singleWindowResult = WindowFilter.filterAndMap([
            musicMainAX,
            musicHiddenBacking586WithSpaceCGName,
            musicHiddenBacking586WhitespaceTitle,
            musicOtherUntitledOffscreen,
            musicTopStrip
        ])
        #expect(singleWindowResult.map(\.id) == ["ax-4988-main"])

        // 3. 別スペースの AX 捕捉済み実ウィンドウおよび非空タイトル付きの画面外候補、さらに 586x523 サイズの実ウィンドウも保持する
        let musicOtherSpaceAX = RawWindowCandidate(
            id: "ax-4988-other-space",
            cgWindowID: 501,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: "ミュージック",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2
        )
        let musicTitledOffscreenCG = RawWindowCandidate(
            id: "cg-502",
            cgWindowID: 502,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: "ミニプレーヤー",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let titled586OnlyResult = WindowFilter.filterAndMap([
            musicTitledOffscreenCG,
            musicHiddenBacking586WithSpaceCGName,
            musicOtherUntitledOffscreen
        ])
        #expect(titled586OnlyResult.map(\.id) == ["cg-502"])

        let multiWindowResult = WindowFilter.filterAndMap([
            musicOtherSpaceAX,
            musicTitledOffscreenCG,
            musicHiddenBacking586WithSpaceCGName,
            musicOtherUntitledOffscreen
        ])
        #expect(multiWindowResult.map(\.id) == ["ax-4988-other-space"])

        // 異なる矩形の別ウィンドウ（ミニプレーヤー等）であれば複数件とも保持される
        let musicTitledMiniPlayerSeparateBounds = RawWindowCandidate(
            id: "cg-503",
            cgWindowID: 503,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: "ミニプレーヤー",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 120, y: 120, width: 320, height: 320),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 4
        )
        let distinctMultiResult = WindowFilter.filterAndMap([
            musicOtherSpaceAX,
            musicTitledMiniPlayerSeparateBounds,
            musicHiddenBacking586WithSpaceCGName,
            musicOtherUntitledOffscreen
        ])
        #expect(distinctMultiResult.map(\.id) == ["ax-4988-other-space", "cg-503"])

        // 4. AX 未照合でも現在画面表示中（isOnScreen == true）の 586x523 実ウィンドウは救済される
        let musicOnScreen586 = RawWindowCandidate(
            id: "cg-504",
            cgWindowID: 504,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            cgWindowName: "ミュージック",
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 5
        )
        let onScreenResult = WindowFilter.filterAndMap([
            musicHiddenBacking586WithSpaceCGName,
            musicOnScreen586
        ])
        #expect(onScreenResult.map(\.id) == ["cg-504"])

        // 5. 他アプリの 586x523 オフスクリーン CGWindow 候補はミュージック固有シグネチャに巻き込まれない
        let otherApp586Offscreen = RawWindowCandidate(
            id: "cg-9586",
            cgWindowID: 9586,
            pid: 55557,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 20
        )
        #expect(WindowFilter.filterAndMap([otherApp586Offscreen]).map(\.id) == ["cg-9586"])
    }

    /// macOS 標準「iPhoneミラーリング」アプリ（com.apple.ScreenContinuity）で実ウィンドウが開いている状態および全閉状態において、
    /// 未表示の 640x662 内部補助ウィンドウ（ようこそiPhoneミラーリングへ等）や別サイズの無名画面外 CGWindow を除外し、
    /// 実ウィンドウ（AX 捕捉済み・画面表示中・非空タイトル保持）および他アプリの 640x662 候補を保持することを検証する
    @Test("iPhoneミラーリングの未表示640x662内部補助ウィンドウと無名画面外候補を除外し実ウィンドウと他アプリを保持する")
    func screenContinuityExcludesHiddenBackingAndUntitledOffscreenWindowsAndKeepsRealWindows() {
        let hiddenBacking640 = RawWindowCandidate(
            id: "cg-6120-welcome",
            cgWindowID: 1201,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: "ようこそiPhoneミラーリングへ",
            layer: 0,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let hiddenBacking640WhitespaceTitle = RawWindowCandidate(
            id: "cg-6120-welcome-space",
            cgWindowID: 1202,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: " ",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: nil,
            zOrderIndex: 11
        )
        let otherUntitledOffscreen = RawWindowCandidate(
            id: "cg-6120-other-offscreen",
            cgWindowID: 1203,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 320, y: 180, width: 520, height: 480),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 12
        )
        let smallAux54 = RawWindowCandidate(
            id: "cg-6120-small",
            cgWindowID: 1204,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 54, height: 54),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 13
        )
        let topStrip1920x30 = RawWindowCandidate(
            id: "cg-6120-strip",
            cgWindowID: 1205,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1920, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 14
        )

        // 1. 640x662 の未表示内部補助ウィンドウは isValid 段階で早期除外され、別サイズ無名画面外候補を含め全閉時は 0 件になる
        #expect(!WindowFilter.isValid(hiddenBacking640))
        #expect(!WindowFilter.isValid(hiddenBacking640WhitespaceTitle))
        #expect(
            WindowFilter.filterAndMap([
                hiddenBacking640,
                hiddenBacking640WhitespaceTitle,
                otherUntitledOffscreen,
                smallAux54,
                topStrip1920x30
            ]).isEmpty
        )

        // 2. 本体ウィンドウ（AX 捕捉済み）が 1 枚開いている場合は内部補助窓を除外し本体のみ残す
        let mainAXSameSpace = RawWindowCandidate(
            id: "ax-6120-main",
            cgWindowID: 1200,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: "iPhoneミラーリング",
            cgWindowName: "iPhoneミラーリング",
            layer: 0,
            bounds: WindowBounds(x: 780, y: 120, width: 340, height: 730),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let sameSpaceResult = WindowFilter.filterAndMap([
            mainAXSameSpace,
            hiddenBacking640,
            hiddenBacking640WhitespaceTitle,
            otherUntitledOffscreen,
            smallAux54,
            topStrip1920x30
        ])
        #expect(sameSpaceResult.map(\.id) == ["ax-6120-main"])

        // 3. 別スペースの AX 捕捉済み実ウィンドウ（640x662 含む）および非空タイトル付きの画面外候補は誤除外せず保持する
        let otherSpaceAX = RawWindowCandidate(
            id: "ax-6120-other-space",
            cgWindowID: 1210,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: "iPhoneミラーリング",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 780, y: 120, width: 340, height: 730),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2
        )
        let titledWelcomeOffscreenCG = RawWindowCandidate(
            id: "cg-6120-titled-welcome",
            cgWindowID: 1211,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: "ようこそiPhoneミラーリングへ",
            cgWindowName: "ようこそiPhoneミラーリングへ",
            layer: 0,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let otherSpaceAndTitledResult = WindowFilter.filterAndMap([
            otherSpaceAX,
            titledWelcomeOffscreenCG,
            hiddenBacking640,
            otherUntitledOffscreen
        ])
        #expect(otherSpaceAndTitledResult.map(\.id) == ["ax-6120-other-space", "cg-6120-titled-welcome"])

        // 4. AX 未照合でも画面表示中（isOnScreen == true）の 640x662 実ウィンドウは救済される
        let onScreenWelcome640 = RawWindowCandidate(
            id: "cg-6120-onscreen-640",
            cgWindowID: 1212,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: "ようこそiPhoneミラーリングへ",
            layer: 0,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 4
        )
        let onScreenResult = WindowFilter.filterAndMap([
            hiddenBacking640,
            onScreenWelcome640
        ])
        #expect(onScreenResult.map(\.id) == ["cg-6120-onscreen-640"])

        // 5. 他アプリの未表示 640x662 CGWindow 候補は iPhoneミラーリング固有シグネチャに誤一致しない
        let otherApp640Offscreen = RawWindowCandidate(
            id: "cg-9640",
            cgWindowID: 9640,
            pid: 55558,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 20
        )
        #expect(WindowFilter.filterAndMap([otherApp640Offscreen]).map(\.id) == ["cg-9640"])
    }

    /// 画面共有（com.apple.ScreenSharing）の全ウィンドウ閉鎖時に残る複数の無名画面外 CGWindow が除外され、実ウィンドウは保持されることを検証する
    @Test("画面共有の全ウィンドウ閉鎖後に残る無名画面外CGWindowを除外し実ウィンドウは保持する")
    func screenSharingExcludesUntitledOffscreenCGWindowsAndKeepsRealWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1680, height: 1050)]

        // 実測された画面中央付近の未表示・無名通常サイズ CGWindow 2 件（715x487 / 430x266）
        let closedWindow715 = RawWindowCandidate(
            id: "cg-10130",
            cgWindowID: 10130,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 482, y: 163, width: 715, height: 487),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 10
        )
        let closedWindow430 = RawWindowCandidate(
            id: "cg-10148",
            cgWindowID: 10148,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 625, y: 252, width: 430, height: 266),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 11
        )
        // 空白のみタイトルおよび任意リサイズ寸法の未表示・無名 CGWindow も同様に除外される
        let closedWindowWhitespaceTitle = RawWindowCandidate(
            id: "cg-10149",
            cgWindowID: 10149,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: "   ",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 320, y: 120, width: 960, height: 640),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 12
        )
        // 併存する小サイズフローティング補助窓および上端ストリップ
        let smallFloatingAux = RawWindowCandidate(
            id: "cg-10134",
            cgWindowID: 10134,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 3,
            bounds: WindowBounds(x: 753, y: 404, width: 84, height: 77),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 13
        )
        let topStrip = RawWindowCandidate(
            id: "cg-10128",
            cgWindowID: 10128,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1680, height: 30),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 14
        )

        // 1. 全ウィンドウ閉鎖状態では無名画面外 CGWindow がすべて除外され 0 件となる
        #expect(
            WindowFilter.filterAndMap(
                [closedWindow715, closedWindow430, closedWindowWhitespaceTitle, smallFloatingAux, topStrip],
                screenBounds: screens
            ).isEmpty
        )

        // 2. AX 捕捉済み実ウィンドウ（現在スペース・別スペース）およびメニュー確定タイトル付き別スペース CGWindow は保持する
        let openAXWindow = RawWindowCandidate(
            id: "ax-74000-main",
            cgWindowID: 10130,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: "画面共有",
            cgWindowName: "画面共有",
            layer: 0,
            bounds: WindowBounds(x: 482, y: 163, width: 715, height: 487),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: true,
            zOrderIndex: 1
        )
        let otherSpaceAXWindow = RawWindowCandidate(
            id: "ax-74000-other-space",
            cgWindowID: 10200,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: "Mac Studio",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 120, y: 80, width: 1280, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false,
            zOrderIndex: 2
        )
        let otherSpaceMenuTitledCG = RawWindowCandidate(
            id: "cg-10201",
            cgWindowID: 10201,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: "Mac mini",
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 160, y: 100, width: 1200, height: 760),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3
        )
        let activeResult = WindowFilter.filterAndMap(
            [openAXWindow, otherSpaceAXWindow, otherSpaceMenuTitledCG, closedWindow430, closedWindowWhitespaceTitle],
            screenBounds: screens
        )
        #expect(activeResult.map(\.id) == ["ax-74000-main", "ax-74000-other-space", "cg-10201"])

        // 3. AX 未捕捉でも画面表示中（isOnScreen == true）の実サイズウィンドウは救済対象として保持する
        let backing500Window = RawWindowCandidate(
            id: "cg-10199",
            cgWindowID: 10199,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 550, width: 500, height: 500),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 9
        )
        let onScreenCGOnlyWindow = RawWindowCandidate(
            id: "cg-10202",
            cgWindowID: 10202,
            pid: 74000,
            bundleIdentifier: "com.apple.ScreenSharing",
            applicationName: "画面共有",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 482, y: 163, width: 715, height: 487),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true,
            zOrderIndex: 4
        )
        let rescueResult = WindowFilter.filterAndMap(
            [backing500Window, onScreenCGOnlyWindow],
            screenBounds: screens
        )
        #expect(rescueResult.map(\.id) == ["cg-10202"])

        // 4. 他アプリ（既定ポリシー .allow）の同サイズ画面外 CGWindow 候補には影響しない
        let otherAppOffscreen = RawWindowCandidate(
            id: "cg-9715",
            cgWindowID: 9715,
            pid: 55559,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            cgWindowName: nil,
            layer: 0,
            bounds: WindowBounds(x: 482, y: 163, width: 715, height: 487),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 20
        )
        #expect(WindowFilter.filterAndMap([otherAppOffscreen], screenBounds: screens).map(\.id) == ["cg-9715"])
    }
}
