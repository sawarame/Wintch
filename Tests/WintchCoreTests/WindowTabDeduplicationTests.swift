import Foundation
import Testing
@testable import WintchCore

/// macOS 標準ウィンドウタブ（AXTabGroup）に基づく非アクティブタブ統合と別ウィンドウ保護の検証テスト
@Suite("WindowTabDeduplication テスト")
struct WindowTabDeduplicationTests {
    /// validateWindowTabTitles が 2 タブ以上かつ親タイトル一致時のみ受け入れ、一般タブ UI や単一タブを除外することを検証する
    @Test("validateWindowTabTitles は親ウィンドウタイトルを含む2件以上のタブ一覧のみ妥当と判定する")
    func validatesWindowTabBarTitlesSafely() {
        // 正常：2 タブ以上で親タイトルを含む
        #expect(
            WindowTabDeduplication.validateWindowTabTitles(
                [" Documents ", "Downloads"],
                windowTitle: "Downloads"
            ) == ["Documents", "Downloads"]
        )

        // 単一タブのみは非アクティブタブが存在しないため空配列
        #expect(
            WindowTabDeduplication.validateWindowTabTitles(
                ["Downloads"],
                windowTitle: "Downloads"
            ).isEmpty
        )

        // 設定画面内の一般タブ UI（親タイトルと無関係）は誤認識せず空配列
        #expect(
            WindowTabDeduplication.validateWindowTabTitles(
                ["一般", "スイッチャー", "ランチャー"],
                windowTitle: "設定"
            ).isEmpty
        )

        // 親ウィンドウタイトルが空の場合は安全側で空配列
        #expect(
            WindowTabDeduplication.validateWindowTabTitles(
                ["Documents", "Downloads"],
                windowTitle: "   "
            ).isEmpty
        )

        // 中央省略されたタブタイトルでも親タイトルと照合して受け入れる
        #expect(
            WindowTabDeduplication.validateWindowTabTitles(
                ["VeryLongFolder…Name", "Downloads"],
                windowTitle: "VeryLongFolderMiddleName"
            ) == ["VeryLongFolder…Name", "Downloads"]
        )
    }

    /// inactiveTabTitles が同名タブ複数枚を含む場合にアクティブタブ 1 件分だけを差し引くことを検証する
    @Test("inactiveTabTitles は同名タブが複数あっても自身の1件分だけを差し引く")
    func inactiveTabTitlesPreservesDuplicateTabMultiplicity() {
        let inactive = WindowTabDeduplication.inactiveTabTitles(
            for: "Desktop",
            windowTabTitles: ["Desktop", "Desktop", "Downloads"]
        )
        #expect(inactive == ["Desktop", "Downloads"])
    }

    /// 1 つのウィンドウに複数タブを開き別の独立ウィンドウも併用した状態で、移動・リサイズによる座標ズレがあっても
    /// 裏タブのみ統合され別ウィンドウは保持されることを検証する
    @Test("複数タブ付きウィンドウと別ウィンドウ併用時に移動・リサイズで座標ズレしても裏タブのみ統合する")
    func consolidatesMovedOrResizedTabsWhilePreservingSeparateWindow() {
        let now = Date()
        let candidates = [
            // ウィンドウ 1（表タブ：移動・リサイズ後の新しい座標）
            RawWindowCandidate(
                id: "ax-finder-tab-b",
                cgWindowID: 1002,
                pid: 600,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: WindowBounds(x: 340, y: 180, width: 1040, height: 680),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Documents", "Downloads"]
            ),
            // ウィンドウ 1（裏タブ：移動前・タブバー出現前の古い座標のまま残留したキャッシュ）
            RawWindowCandidate(
                id: "ax-finder-tab-a",
                cgWindowID: 1001,
                pid: 600,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Documents",
                bounds: WindowBounds(x: 120, y: 120, width: 920, height: 610),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-30),
                zOrderIndex: 2
            ),
            // ウィンドウ 2（同時に開いている独立ウィンドウ）
            RawWindowCandidate(
                id: "ax-finder-win-2",
                cgWindowID: 1003,
                pid: 600,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: WindowBounds(x: 600, y: 240, width: 800, height: 540),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-10),
                zOrderIndex: 1
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["ax-finder-tab-b", "ax-finder-win-2"])
    }

    /// 画面最大化・フルスクリーン相当サイズ（isDisplaySpanningBounds 該当）の標準タブ採用アプリでも
    /// 複数タブが 1 件へ統合されつつ、Chrome 等の別スペース複数フルスクリーンウィンドウは保持されることを検証する
    @Test("最大化・フルスクリーン級の標準タブアプリ複数タブを統合しつつChrome複数フルスクリーンは保持する")
    func consolidatesDisplaySpanningNativeTabsWithoutBreakingChromeFullscreenWindows() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let fullscreenBounds = WindowBounds(x: 0, y: 0, width: 1920, height: 1080)
        let now = Date()

        let candidates = [
            // Finder フルスクリーン（表タブ）
            RawWindowCandidate(
                id: "ax-finder-fs-active",
                cgWindowID: 2001,
                pid: 601,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: fullscreenBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Documents", "Downloads", "Pictures"]
            ),
            // Finder フルスクリーン（キャッシュ済み裏タブ 1）
            RawWindowCandidate(
                id: "ax-finder-fs-inactive-1",
                cgWindowID: 2002,
                pid: 601,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Documents",
                bounds: fullscreenBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-60),
                zOrderIndex: 1
            ),
            // Finder フルスクリーン（画面収録権限なし時の無名裏タブ cg-*）
            RawWindowCandidate(
                id: "cg-finder-fs-inactive-2",
                cgWindowID: 2003,
                pid: 601,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: nil,
                bounds: fullscreenBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            ),
            // Chrome フルスクリーン 1（別スペース・タブバー情報なし）
            RawWindowCandidate(
                id: "cg-chrome-fs-1",
                cgWindowID: 3001,
                pid: 700,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "GitHub",
                bounds: fullscreenBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 3
            ),
            // Chrome フルスクリーン 2（別スペース・タブバー情報なし）
            RawWindowCandidate(
                id: "cg-chrome-fs-2",
                cgWindowID: 3002,
                pid: 700,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: "Docs",
                bounds: fullscreenBounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 4
            )
        ]

        let result = WindowFilter.filterAndMap(candidates, screenBounds: screens)
        #expect(result.map(\.id) == ["ax-finder-fs-active", "cg-chrome-fs-1", "cg-chrome-fs-2"])
    }

    /// 複数タブを持つウィンドウと同じタイトル（例：同一フォルダ名）を別の独立ウィンドウ（表示中・別スペース・最小化）で
    /// 同時に開いている場合に、独立ウィンドウ側が誤除外されないことを検証する
    @Test("タブと同名の別ウィンドウ（表示中・別スペース・最小化）を誤って統合しない")
    func preservesSameTitledSeparateWindowsAcrossStates() {
        let now = Date()
        let tabWindowBounds = WindowBounds(x: 100, y: 100, width: 900, height: 600)

        // 1. 現在スペースに表示中の同名独立ウィンドウは必ず保持する
        let onScreenSameTitleCandidates = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 4001,
                pid: 610,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: tabWindowBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Desktop", "Downloads"]
            ),
            RawWindowCandidate(
                id: "ax-tab-inactive",
                cgWindowID: 4002,
                pid: 610,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: WindowBounds(x: 120, y: 110, width: 900, height: 600),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-20),
                zOrderIndex: 2
            ),
            RawWindowCandidate(
                id: "ax-separate-onscreen",
                cgWindowID: 4003,
                pid: 610,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: WindowBounds(x: 500, y: 200, width: 800, height: 500),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-5),
                zOrderIndex: 1
            )
        ]
        #expect(WindowFilter.filterAndMap(onScreenSameTitleCandidates).map(\.id) == ["ax-tab-active", "ax-separate-onscreen"])

        // 2. 別スペースの同名独立ウィンドウがある場合、消費上限 1 件で裏タブ側（同一タブグループ／近接座標）のみ除外する
        let offSpaceSameTitleCandidates = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 4011,
                pid: 611,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: tabWindowBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Desktop", "Downloads"]
            ),
            // 裏タブ：同じタブグループ署名を保持（座標が少しズレていても最優先で裏タブ判定される）
            RawWindowCandidate(
                id: "ax-tab-inactive",
                cgWindowID: 4012,
                pid: 611,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: WindowBounds(x: 160, y: 140, width: 900, height: 600),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-15),
                zOrderIndex: 1,
                windowTabTitles: ["Desktop", "Downloads"]
            ),
            // 別スペースの単一独立ウィンドウ（同名 "Desktop"）
            RawWindowCandidate(
                id: "ax-separate-offspace",
                cgWindowID: 4013,
                pid: 611,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: WindowBounds(x: 640, y: 300, width: 780, height: 520),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-40),
                zOrderIndex: 2
            )
        ]
        #expect(WindowFilter.filterAndMap(offSpaceSameTitleCandidates).map(\.id) == ["ax-tab-active", "ax-separate-offspace"])

        // 3. 最小化中の同名独立ウィンドウは絶対に除外しない
        let minimizedSameTitleCandidates = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 4021,
                pid: 612,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: tabWindowBounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Desktop", "Downloads"]
            ),
            RawWindowCandidate(
                id: "ax-separate-minimized",
                cgWindowID: 4022,
                pid: 612,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Desktop",
                bounds: tabWindowBounds,
                isMinimized: true,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-25),
                zOrderIndex: 1
            )
        ]
        #expect(WindowFilter.filterAndMap(minimizedSameTitleCandidates).map(\.id) == ["ax-tab-active", "ax-separate-minimized"])
    }

    /// 複数タブ付きウィンドウ全体が別スペースへ移動した後（全タブ isOnScreen == false）も、
    /// キャッシュ済みのタブ構成と MRU 優先順位により最新アクティブタブ 1 件のみ残ることを検証する
    @Test("別スペース移動後もキャッシュ済みタブ構成で最新アクティブタブ1件のみを残す")
    func keepsSingleLatestTabAfterMovingWindowToAnotherSpace() {
        let now = Date()
        let screens = [WindowBounds(x: 0, y: 0, width: 1512, height: 982)]
        let candidates = [
            // ターミナル等の標準タブアプリ（最大化・別スペース退避後・旧タブ）
            RawWindowCandidate(
                id: "ax-term-tab-old",
                cgWindowID: 5001,
                pid: 800,
                bundleIdentifier: "com.apple.Terminal",
                applicationName: "ターミナル",
                title: "server — zsh",
                bounds: WindowBounds(x: 0, y: 38, width: 1512, height: 944),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-120),
                zOrderIndex: 1,
                windowTabTitles: ["server — zsh", "client — zsh"]
            ),
            // 最後に表示していたタブ（より新しい MRU）
            RawWindowCandidate(
                id: "ax-term-tab-latest",
                cgWindowID: 5002,
                pid: 800,
                bundleIdentifier: "com.apple.Terminal",
                applicationName: "ターミナル",
                title: "client — zsh",
                bounds: WindowBounds(x: 0, y: 38, width: 1512, height: 944),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-10),
                zOrderIndex: 0,
                windowTabTitles: ["server — zsh", "client — zsh"]
            )
        ]

        let result = WindowFilter.filterAndMap(candidates, screenBounds: screens)
        #expect(result.map(\.id) == ["ax-term-tab-latest"])
    }

    /// 同一アプリで複数のタブ付きウィンドウを同時に開いている場合、各ウィンドウのアクティブタブ 1 件ずつが残ることを検証する
    @Test("複数のタブ付きウィンドウを同時表示していても各ウィンドウのアクティブタブを保持する")
    func preservesMultipleSimultaneousTabbedWindows() {
        let now = Date()
        let candidates = [
            RawWindowCandidate(
                id: "ax-win1-a",
                cgWindowID: 6001,
                pid: 620,
                bundleIdentifier: "com.apple.Preview",
                applicationName: "プレビュー",
                title: "Spec.pdf",
                bounds: WindowBounds(x: 40, y: 80, width: 700, height: 800),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Spec.pdf", "Design.pdf"]
            ),
            RawWindowCandidate(
                id: "ax-win1-b",
                cgWindowID: 6002,
                pid: 620,
                bundleIdentifier: "com.apple.Preview",
                applicationName: "プレビュー",
                title: "Design.pdf",
                bounds: WindowBounds(x: 60, y: 90, width: 700, height: 800),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-30),
                zOrderIndex: 2
            ),
            RawWindowCandidate(
                id: "ax-win2-c",
                cgWindowID: 6003,
                pid: 620,
                bundleIdentifier: "com.apple.Preview",
                applicationName: "プレビュー",
                title: "Invoice.pdf",
                bounds: WindowBounds(x: 780, y: 80, width: 700, height: 800),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now.addingTimeInterval(-5),
                zOrderIndex: 1,
                windowTabTitles: ["Invoice.pdf", "Receipt.pdf"]
            ),
            RawWindowCandidate(
                id: "ax-win2-d",
                cgWindowID: 6004,
                pid: 620,
                bundleIdentifier: "com.apple.Preview",
                applicationName: "プレビュー",
                title: "Receipt.pdf",
                bounds: WindowBounds(x: 800, y: 100, width: 700, height: 800),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-40),
                zOrderIndex: 3
            )
        ]

        let result = WindowFilter.filterAndMap(candidates)
        #expect(result.map(\.id) == ["ax-win1-a", "ax-win2-c"])
    }

    /// ウィンドウメニュー補完（WindowMenuCandidatePairing）と WindowFilter を通した一連の処理で、
    /// 裏タブ AX キャッシュや裏タブ cg-* が別スペースの独立ウィンドウ用メニュータイトルを奪取・欠落させないことを検証する
    @Test("メニュー補完で裏タブが別スペース独立ウィンドウのタイトルを奪取せず正しく2ウィンドウへ統合される")
    func menuPairingAndFilterKeepOffSpaceWindowAndSuppressInactiveTab() {
        let now = Date()
        let win1Bounds = WindowBounds(x: 100, y: 100, width: 960, height: 640)
        let win2Bounds = WindowBounds(x: 300, y: 200, width: 900, height: 600)

        // ケース 1: メニューにはアクティブタブのみ掲載（["Downloads", "Projects"]）、裏タブは AX キャッシュに残存
        let candidatesWithCachedInactiveAX = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 7001,
                pid: 630,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: win1Bounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Documents", "Downloads"]
            ),
            RawWindowCandidate(
                id: "ax-tab-inactive",
                cgWindowID: 7002,
                pid: 630,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Documents",
                bounds: WindowBounds(x: 140, y: 130, width: 960, height: 640),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                lastActivatedAt: now.addingTimeInterval(-30),
                zOrderIndex: 1
            ),
            RawWindowCandidate(
                id: "cg-win2-offspace",
                cgWindowID: 7003,
                pid: 630,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: nil,
                bounds: win2Bounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            )
        ]
        let menuActiveOnly = [
            WindowMenuItemSnapshot(title: "Downloads", identifier: "makeKeyAndOrderFront:", mark: "✓", index: 0),
            WindowMenuItemSnapshot(title: "Projects", identifier: "makeKeyAndOrderFront:", mark: nil, index: 1)
        ]

        let pairedCase1 = WindowMenuCandidatePairing.applyMenuTitles(
            to: candidatesWithCachedInactiveAX,
            menuItems: menuActiveOnly
        )
        let filteredCase1 = WindowFilter.filterAndMap(pairedCase1)
        #expect(filteredCase1.map(\.id) == ["ax-tab-active", "cg-win2-offspace"])
        #expect(filteredCase1.map(\.windowTitle) == ["Downloads", "Projects"])

        // ケース 2: メニューに裏タブも含まれる（["Documents", "Downloads", "Projects"]）、裏タブは無名 cg-*（画面収録権限なし環境）
        let candidatesWithUnnamedCGTab = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 7011,
                pid: 631,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: win1Bounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Documents", "Downloads"]
            ),
            // ウィンドウ 1 と同一矩形の無名裏タブ cg-*
            RawWindowCandidate(
                id: "cg-tab-inactive",
                cgWindowID: 7012,
                pid: 631,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: nil,
                bounds: win1Bounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            ),
            // 別スペースの独立ウィンドウ cg-*
            RawWindowCandidate(
                id: "cg-win2-offspace",
                cgWindowID: 7013,
                pid: 631,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: nil,
                bounds: win2Bounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            )
        ]
        let menuIncludingInactiveTab = [
            WindowMenuItemSnapshot(title: "Documents", identifier: "makeKeyAndOrderFront:", mark: nil, index: 0),
            WindowMenuItemSnapshot(title: "Downloads", identifier: "makeKeyAndOrderFront:", mark: "✓", index: 1),
            WindowMenuItemSnapshot(title: "Projects", identifier: "makeKeyAndOrderFront:", mark: nil, index: 2)
        ]

        let pairedCase2 = WindowMenuCandidatePairing.applyMenuTitles(
            to: candidatesWithUnnamedCGTab,
            menuItems: menuIncludingInactiveTab
        )
        let filteredCase2 = WindowFilter.filterAndMap(pairedCase2)
        #expect(filteredCase2.map(\.id) == ["ax-tab-active", "cg-win2-offspace"])
        #expect(filteredCase2.map(\.windowTitle) == ["Downloads", "Projects"])

        // ケース 3: メニューにアクティブタブのみ掲載かつ別スペース独立ウィンドウが裏タブと同名（"Desktop"）でも消されない
        let candidatesWithSameNameOffSpace = [
            RawWindowCandidate(
                id: "ax-tab-active",
                cgWindowID: 7021,
                pid: 632,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "Downloads",
                bounds: win1Bounds,
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: true,
                lastActivatedAt: now,
                zOrderIndex: 0,
                windowTabTitles: ["Desktop", "Downloads"]
            ),
            RawWindowCandidate(
                id: "cg-tab-inactive",
                cgWindowID: 7022,
                pid: 632,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: "Desktop",
                bounds: WindowBounds(x: 150, y: 120, width: 960, height: 640),
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 1
            ),
            RawWindowCandidate(
                id: "cg-win2-same-name",
                cgWindowID: 7023,
                pid: 632,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: nil,
                cgWindowName: nil,
                bounds: win2Bounds,
                axSubrole: nil,
                hasAXInfo: false,
                isOnScreen: false,
                zOrderIndex: 2
            )
        ]
        let menuSameNameActiveOnly = [
            WindowMenuItemSnapshot(title: "Downloads", identifier: "makeKeyAndOrderFront:", mark: "✓", index: 0),
            WindowMenuItemSnapshot(title: "Desktop", identifier: "makeKeyAndOrderFront:", mark: nil, index: 1)
        ]

        let pairedCase3 = WindowMenuCandidatePairing.applyMenuTitles(
            to: candidatesWithSameNameOffSpace,
            menuItems: menuSameNameActiveOnly
        )
        let filteredCase3 = WindowFilter.filterAndMap(pairedCase3)
        #expect(filteredCase3.map(\.id) == ["ax-tab-active", "cg-win2-same-name"])
        #expect(filteredCase3.map(\.windowTitle) == ["Downloads", "Desktop"])
    }

    /// タイトル空の AX 候補へメニュータイトルを補完した後も windowTabTitles が維持されることを検証する
    @Test("WindowMenuCandidatePairing のタイトル補完後も windowTabTitles が欠落しない")
    func menuPairingPreservesWindowTabTitlesOnTitleReplacement() {
        let candidates = [
            RawWindowCandidate(
                id: "ax-empty-title-tabbed",
                cgWindowID: 8001,
                pid: 640,
                bundleIdentifier: "com.apple.finder",
                applicationName: "Finder",
                title: "",
                cgWindowName: "Downloads",
                bounds: WindowBounds(x: 100, y: 100, width: 900, height: 600),
                axRole: "AXWindow",
                axSubrole: "AXStandardWindow",
                hasAXInfo: true,
                isOnScreen: false,
                zOrderIndex: 0,
                windowTabTitles: ["Documents", "Downloads"]
            )
        ]
        let menuItems = [
            WindowMenuItemSnapshot(title: "Downloads", identifier: "makeKeyAndOrderFront:", mark: "✓", index: 0)
        ]

        let result = WindowMenuCandidatePairing.applyMenuTitles(to: candidates, menuItems: menuItems)
        #expect(result.count == 1)
        #expect(result[0].title == "Downloads")
        #expect(result[0].windowTabTitles == ["Documents", "Downloads"])
    }
}
