import Foundation
import Testing
@testable import WintchCore

/// アプリ別ウィンドウプロファイルおよび未表示補助ウィンドウ幾何シグネチャの単体テスト
@Suite("AppWindowProfile テスト")
struct AppWindowProfileTests {
    /// 未登録および nil の Bundle ID に対して標準プロファイルが返されることを検証する
    @Test("未登録・nilのBundle IDには標準プロファイルを返す")
    func unknownBundleIdentifierFallsBackToDefaultProfile() {
        let nilProfile = AppWindowProfileRegistry.profile(for: nil)
        #expect(nilProfile.bundleIdentifier == nil)
        #expect(nilProfile.offscreenCGPolicy == .allow)
        #expect(nilProfile.hiddenBackingSignatures.isEmpty)

        let unknownProfile = AppWindowProfileRegistry.profile(for: "com.example.unknown")
        #expect(unknownProfile.offscreenCGPolicy == .allow)
        #expect(unknownProfile.hiddenBackingSignatures.isEmpty)
    }

    /// 登録済みアプリ（システム設定・メモ・カレンダー・メール・ミュージック・iPhoneミラーリング・画面共有・Xcode・Google Chrome・Figma・Gemini・LINE・Zoom）の個別プロファイルが正しく解決されることを検証する
    @Test("システム設定・メモ・カレンダー・メール・ミュージック・iPhoneミラーリング・画面共有・Xcode・Google Chrome・Figma・Gemini・LINE・Zoomの個別プロファイルを正しく解決する")
    func registeredProfilesResolveExpectedPolicies() {
        let settingsProfile = AppWindowProfileRegistry.profile(for: "com.apple.systempreferences")
        #expect(settingsProfile.bundleIdentifier == "com.apple.systempreferences")
        #expect(settingsProfile.offscreenCGPolicy == .singleRepresentativeOnly)
        #expect(settingsProfile.requiresLiveVerificationWhenOffscreen == false)

        let notesProfile = AppWindowProfileRegistry.profile(for: "com.apple.Notes")
        #expect(notesProfile.bundleIdentifier == "com.apple.Notes")
        #expect(notesProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(notesProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            notesProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 475, height: 600, requiresZeroOriginX: false)
            )
        )

        let calendarProfile = AppWindowProfileRegistry.profile(for: "com.apple.iCal")
        #expect(calendarProfile.bundleIdentifier == "com.apple.iCal")
        #expect(calendarProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(calendarProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            calendarProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 346, height: 240, requiresZeroOriginX: true)
            )
        )

        let mailProfile = AppWindowProfileRegistry.profile(for: "com.apple.mail")
        #expect(mailProfile.bundleIdentifier == "com.apple.mail")
        #expect(mailProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(mailProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            mailProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 420, height: 632, requiresZeroOriginX: false)
            )
        )

        let musicProfile = AppWindowProfileRegistry.profile(for: "com.apple.Music")
        #expect(musicProfile.bundleIdentifier == "com.apple.Music")
        #expect(musicProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(musicProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            musicProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 586, height: 523, requiresZeroOriginX: false)
            )
        )

        let screenContinuityProfile = AppWindowProfileRegistry.profile(for: "com.apple.ScreenContinuity")
        #expect(screenContinuityProfile.bundleIdentifier == "com.apple.ScreenContinuity")
        #expect(screenContinuityProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(screenContinuityProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            screenContinuityProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 640, height: 662, requiresZeroOriginX: false)
            )
        )

        let screenSharingProfile = AppWindowProfileRegistry.profile(for: "com.apple.ScreenSharing")
        #expect(screenSharingProfile.bundleIdentifier == "com.apple.ScreenSharing")
        #expect(screenSharingProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(screenSharingProfile.hiddenBackingSignatures.isEmpty)
        #expect(screenSharingProfile.requiresLiveVerificationWhenOffscreen == false)

        let xcodeProfile = AppWindowProfileRegistry.profile(for: "com.apple.dt.Xcode")
        #expect(xcodeProfile.bundleIdentifier == "com.apple.dt.Xcode")
        #expect(xcodeProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(xcodeProfile.requiresLiveVerificationWhenOffscreen == false)
        #expect(
            xcodeProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 800, height: 800, requiresZeroOriginX: false)
            )
        )

        let chromeProfile = AppWindowProfileRegistry.profile(for: "com.google.Chrome")
        #expect(chromeProfile.bundleIdentifier == "com.google.Chrome")
        #expect(chromeProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(chromeProfile.hiddenBackingSignatures.isEmpty)
        #expect(chromeProfile.requiresLiveVerificationWhenOffscreen == false)

        let figmaProfile = AppWindowProfileRegistry.profile(for: "com.figma.Desktop")
        #expect(figmaProfile.bundleIdentifier == "com.figma.Desktop")
        #expect(figmaProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(figmaProfile.requiresLiveVerificationWhenOffscreen == true)
        #expect(
            figmaProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 400, height: 600, requiresZeroOriginX: false)
            )
        )

        let geminiProfile = AppWindowProfileRegistry.profile(for: "com.google.GeminiMacOS")
        #expect(geminiProfile.bundleIdentifier == "com.google.GeminiMacOS")
        #expect(geminiProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(geminiProfile.hiddenBackingSignatures.isEmpty)
        #expect(geminiProfile.requiresLiveVerificationWhenOffscreen == true)

        let lineProfile = AppWindowProfileRegistry.profile(for: "jp.naver.line.mac")
        #expect(lineProfile.bundleIdentifier == "jp.naver.line.mac")
        #expect(lineProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(lineProfile.hiddenBackingSignatures.isEmpty)
        #expect(lineProfile.requiresLiveVerificationWhenOffscreen == true)

        let zoomProfile = AppWindowProfileRegistry.profile(for: "us.zoom.xos")
        #expect(zoomProfile.bundleIdentifier == "us.zoom.xos")
        #expect(zoomProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(zoomProfile.hiddenBackingSignatures.isEmpty)
        #expect(zoomProfile.requiresLiveVerificationWhenOffscreen == true)
    }

    /// 共通 500x500 シグネチャとメモ固有 475x600 シグネチャが安全ガード付きで一致判定されることを検証する
    @Test("未表示バックキングウィンドウの幾何シグネチャが安全ガード付きで一致する")
    func hiddenBackingSignatureMatchesSafelyWithGuards() {
        // 全アプリ共通：画面左端（x ≈ 0）の 500x500 未表示バックキングウィンドウに一致
        let genericBacking500 = RawWindowCandidate(
            id: "cg-gemini-500",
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
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(genericBacking500))

        // 許容誤差（2.0pt）境界内は一致し、x が大きく離れた 500x500 は共通ルールでは誤一致しない
        let nearZero500 = RawWindowCandidate(
            id: "cg-near-500",
            pid: 999,
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            title: "   ",
            bounds: WindowBounds(x: 1.5, y: 400, width: 501.0, height: 499.0),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: nil
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(nearZero500))

        let centered500 = RawWindowCandidate(
            id: "cg-centered-500",
            pid: 999,
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            title: nil,
            bounds: WindowBounds(x: 400, y: 200, width: 500, height: 500),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(centered500))

        // メモ固有：画面中央付近（x ≠ 0）の 475x600 未表示補助ウィンドウに一致
        let notesAux475 = RawWindowCandidate(
            id: "cg-notes-475",
            cgWindowID: 7247,
            pid: 71905,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(notesAux475))

        // 他アプリの 475x600 はメモ固有ルールに巻き込まれない
        let otherApp475 = RawWindowCandidate(
            id: "cg-other-475",
            pid: 888,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp475))

        // Figma 固有：画面中央付近の 400x600 未表示補助ウィンドウに一致し、他アプリには巻き込まれない
        let figmaAux400 = RawWindowCandidate(
            id: "cg-figma-400",
            cgWindowID: 175,
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: nil,
            cgWindowName: "Figma",
            layer: 3,
            bounds: WindowBounds(x: 760, y: 208, width: 400, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(figmaAux400))

        let otherApp400 = RawWindowCandidate(
            id: "cg-other-400",
            pid: 889,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 760, y: 208, width: 400, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp400))

        // カレンダー固有：画面左端（x ≈ 0）の 346x240 未表示補助ウィンドウに一致し、x が離れた位置や他アプリには誤一致しない
        let calendarAux346 = RawWindowCandidate(
            id: "cg-calendar-346",
            cgWindowID: 7454,
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(calendarAux346))

        let calendarCentered346 = RawWindowCandidate(
            id: "cg-calendar-centered-346",
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            bounds: WindowBounds(x: 320, y: 240, width: 346, height: 240),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(calendarCentered346))

        let otherApp346 = RawWindowCandidate(
            id: "cg-other-346",
            pid: 890,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp346))

        // Xcode 固有：画面中央付近の 800x800 未表示補助ウィンドウ（App Shortcuts Preview 等）に一致し、他アプリには誤一致しない
        let xcodeAux800 = RawWindowCandidate(
            id: "cg-xcode-800",
            cgWindowID: 1394,
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            cgWindowName: "App Shortcuts Preview",
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(xcodeAux800))

        let otherApp800 = RawWindowCandidate(
            id: "cg-other-800",
            pid: 891,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp800))

        // メール固有：画面中央付近の 420x632 未表示内部補助ウィンドウ（iCloud メールクリーンアップ等）に一致し、他アプリには誤一致しない
        let mailAux420 = RawWindowCandidate(
            id: "cg-mail-420",
            cgWindowID: 361,
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            cgWindowName: "iCloudメールクリーンアップ",
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(mailAux420))

        let otherApp420 = RawWindowCandidate(
            id: "cg-other-420",
            pid: 892,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp420))

        // ミュージック固有：画面中央付近の 586x523 未表示内部補助ウィンドウ（タイトル nil または空白のみ）に一致し、他アプリには誤一致しない
        let musicAux586 = RawWindowCandidate(
            id: "cg-music-586",
            cgWindowID: 494,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            cgWindowName: " ",
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(musicAux586))

        let musicAux586WhitespaceTitle = RawWindowCandidate(
            id: "cg-music-586-space",
            cgWindowID: 495,
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: " ",
            cgWindowName: nil,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: nil
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(musicAux586WhitespaceTitle))

        let otherApp586 = RawWindowCandidate(
            id: "cg-other-586",
            pid: 893,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp586))

        // iPhoneミラーリング固有：画面中央付近の 640x662 未表示内部補助ウィンドウ（タイトル nil または空白のみ）に一致し、他アプリには誤一致しない
        let screenContinuityAux640 = RawWindowCandidate(
            id: "cg-screen-continuity-640",
            cgWindowID: 1201,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            cgWindowName: "ようこそiPhoneミラーリングへ",
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(screenContinuityAux640))

        let screenContinuityAux640WhitespaceTitle = RawWindowCandidate(
            id: "cg-screen-continuity-640-space",
            cgWindowID: 1202,
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: "  ",
            cgWindowName: nil,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: nil
        )
        #expect(AppWindowProfileRegistry.isHiddenBackingWindow(screenContinuityAux640WhitespaceTitle))

        let otherApp640 = RawWindowCandidate(
            id: "cg-other-640",
            pid: 894,
            bundleIdentifier: "com.example.other",
            applicationName: "Other",
            title: nil,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(otherApp640))
    }

    /// ユーザーが実際に開いているウィンドウ（AX 捕捉済み・画面表示中・タイトル保持）は
    /// 同一座標・同サイズであっても絶対に除外しないことを検証する
    @Test("AX捕捉済み・表示中・タイトル保持の実ウィンドウは幾何一致しても誤除外しない")
    func realWindowsAreNeverMatchedAsHiddenBacking() {
        let axReal500 = RawWindowCandidate(
            id: "ax-real-500",
            pid: 100,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(axReal500))

        let onScreen475 = RawWindowCandidate(
            id: "cg-onscreen-475",
            pid: 100,
            bundleIdentifier: "com.apple.Notes",
            applicationName: "メモ",
            title: nil,
            bounds: WindowBounds(x: 828, y: 253, width: 475, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(onScreen475))

        let titled500 = RawWindowCandidate(
            id: "cg-titled-500",
            pid: 100,
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            title: "メモウィンドウ",
            bounds: WindowBounds(x: 0, y: 580, width: 500, height: 500),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(titled500))

        let figmaOnScreen400 = RawWindowCandidate(
            id: "cg-figma-onscreen-400",
            pid: 4111,
            bundleIdentifier: "com.figma.Desktop",
            applicationName: "Figma",
            title: nil,
            bounds: WindowBounds(x: 760, y: 208, width: 400, height: 600),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(figmaOnScreen400))

        // カレンダーの 346x240 でも AX 捕捉済み・画面表示中・タイトル保持のいずれかなら誤除外しない
        let calendarAX346 = RawWindowCandidate(
            id: "ax-calendar-346",
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(calendarAX346))

        let calendarOnScreen346 = RawWindowCandidate(
            id: "cg-calendar-onscreen-346",
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: nil,
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(calendarOnScreen346))

        let calendarTitled346 = RawWindowCandidate(
            id: "cg-calendar-titled-346",
            pid: 43808,
            bundleIdentifier: "com.apple.iCal",
            applicationName: "カレンダー",
            title: "カレンダー",
            bounds: WindowBounds(x: 0, y: 810, width: 346, height: 240),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(calendarTitled346))

        // Xcode の 800x800 でも AX 捕捉済み・画面表示中・タイトル保持のいずれかなら誤除外しない
        let xcodeAX800 = RawWindowCandidate(
            id: "ax-xcode-800",
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(xcodeAX800))

        let xcodeOnScreen800 = RawWindowCandidate(
            id: "cg-xcode-onscreen-800",
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: nil,
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(xcodeOnScreen800))

        let xcodeTitled800 = RawWindowCandidate(
            id: "cg-xcode-titled-800",
            pid: 11413,
            bundleIdentifier: "com.apple.dt.Xcode",
            applicationName: "Xcode",
            title: "App Shortcuts Preview",
            bounds: WindowBounds(x: 710, y: 212, width: 800, height: 800),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(xcodeTitled800))

        // メールの 420x632 でも AX 捕捉済み・画面表示中・タイトル保持のいずれかなら誤除外しない
        let mailAX420 = RawWindowCandidate(
            id: "ax-mail-420",
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(mailAX420))

        let mailOnScreen420 = RawWindowCandidate(
            id: "cg-mail-onscreen-420",
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: nil,
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(mailOnScreen420))

        let mailTitled420 = RawWindowCandidate(
            id: "cg-mail-titled-420",
            pid: 4268,
            bundleIdentifier: "com.apple.mail",
            applicationName: "メール",
            title: "iCloudメールクリーンアップ",
            bounds: WindowBounds(x: 700, y: 198, width: 420, height: 632),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(mailTitled420))

        // ミュージックの 586x523 でも AX 捕捉済み・画面表示中・タイトル保持のいずれかなら誤除外しない
        let musicAX586 = RawWindowCandidate(
            id: "ax-music-586",
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(musicAX586))

        let musicOnScreen586 = RawWindowCandidate(
            id: "cg-music-onscreen-586",
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: nil,
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(musicOnScreen586))

        let musicTitled586 = RawWindowCandidate(
            id: "cg-music-titled-586",
            pid: 4988,
            bundleIdentifier: "com.apple.Music",
            applicationName: "ミュージック",
            title: "ミュージック",
            bounds: WindowBounds(x: 667, y: 200, width: 586, height: 523),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(musicTitled586))

        // iPhoneミラーリングの 640x662 でも AX 捕捉済み・画面表示中・タイトル保持のいずれかなら誤除外しない
        let screenContinuityAX640 = RawWindowCandidate(
            id: "ax-screen-continuity-640",
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(screenContinuityAX640))

        let screenContinuityOnScreen640 = RawWindowCandidate(
            id: "cg-screen-continuity-onscreen-640",
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: nil,
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: true
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(screenContinuityOnScreen640))

        let screenContinuityTitled640 = RawWindowCandidate(
            id: "cg-screen-continuity-titled-640",
            pid: 6120,
            bundleIdentifier: "com.apple.ScreenContinuity",
            applicationName: "iPhoneミラーリング",
            title: "ようこそiPhoneミラーリングへ",
            bounds: WindowBounds(x: 640, y: 216, width: 640, height: 662),
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false
        )
        #expect(!AppWindowProfileRegistry.isHiddenBackingWindow(screenContinuityTitled640))
    }

    /// Electron 製アプリケーション（Notion・Notion Calendar・Notion Mail・未知 Electron アプリ等）に対して
    /// Electron 既定プロファイルが解決され、個別登録済みアプリとの統合および非 Electron アプリへの非干渉が保たれることを検証する
    @Test("Electron製アプリに既定プロファイルを自動適用し個別プロファイルと整合させる")
    func electronAppsResolveElectronDefaultProfileAndMergeWithRegisteredProfiles() {
        // 1. 未登録の Electron アプリ（Notion・Notion Calendar・Notion Mail・Slack・Bundle ID nil）は Electron 既定プロファイルになる
        for bundleID in ["notion.id", "com.cron.electron", "notion.mail.id", "com.tinyspeck.slackmacgap", nil] as [String?] {
            let electronProfile = AppWindowProfileRegistry.profile(for: bundleID, isElectronApp: true)
            #expect(electronProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
            #expect(electronProfile.hiddenBackingSignatures.isEmpty)
            #expect(electronProfile.requiresLiveVerificationWhenOffscreen == true)

            // 同じ未登録 Bundle ID でも非 Electron アプリなら標準プロファイル（.allow / 生存再検証なし）のまま
            let nonElectronProfile = AppWindowProfileRegistry.profile(for: bundleID, isElectronApp: false)
            #expect(nonElectronProfile.offscreenCGPolicy == .allow)
            #expect(nonElectronProfile.requiresLiveVerificationWhenOffscreen == false)
        }

        // 2. 個別登録済み Electron アプリ（Figma）では固有の 400x600 シグネチャを維持しつつ Electron 保護が適用される
        let figmaElectronProfile = AppWindowProfileRegistry.profile(for: "com.figma.Desktop", isElectronApp: true)
        #expect(figmaElectronProfile.bundleIdentifier == "com.figma.Desktop")
        #expect(figmaElectronProfile.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(figmaElectronProfile.requiresLiveVerificationWhenOffscreen == true)
        #expect(
            figmaElectronProfile.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 400, height: 600, requiresZeroOriginX: false)
            )
        )

        // 3. 個別登録済みアプリで requiresLiveVerificationWhenOffscreen == false の定義に Electron フラグが重なった場合も安全に統合される
        let mergedNotesAsElectron = AppWindowProfileRegistry.profile(for: "com.apple.Notes", isElectronApp: true)
        #expect(mergedNotesAsElectron.bundleIdentifier == "com.apple.Notes")
        #expect(mergedNotesAsElectron.offscreenCGPolicy == .requireAXOrMenuTitle)
        #expect(mergedNotesAsElectron.requiresLiveVerificationWhenOffscreen == true)
        #expect(
            mergedNotesAsElectron.hiddenBackingSignatures.contains(
                HiddenBackingWindowSignature(width: 475, height: 600, requiresZeroOriginX: false)
            )
        )
    }
}
