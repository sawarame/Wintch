import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import WintchCore

/// macOS ステージマネージャ ON 時の左側サムネイル検知・撮影対象制御・フォーカス遷移保護・リトライを検証するテストスイート
@Suite("ステージマネージャ ON 時のキャプチャ保護テスト")
struct WindowCaptureStageManagerTests {
    /// 指定サイズの透明キャンバス上に任意のパスを不透明（白）で塗りつぶした CGImage を生成するテストヘルパー
    /// - Parameters:
    ///   - width: キャンバス幅（ピクセル）
    ///   - height: キャンバス高さ（ピクセル）
    ///   - draw: 描画パスを構築するクロージャ
    /// - Returns: 生成された CGImage
    private static func makeCanvasImage(
        width: Int,
        height: Int,
        draw: (CGContext) -> Void
    ) throws -> CGImage {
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
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        draw(context)
        return try #require(context.makeImage())
    }

    /// ステージマネージャ左サムネイル相当の 3D 台形ポリゴンを描画した CGImage を生成する
    /// - Parameters:
    ///   - canvasWidth: キャンバス幅（ピクセル）
    ///   - canvasHeight: キャンバス高さ（ピクセル）
    ///   - insetX: 左右の透明余白（ピクセル）
    ///   - insetY: 上下の透明余白（ピクセル）
    ///   - narrowRight: true で右辺が短い台形（左ストリップ相当）、false で左辺が短い台形
    ///   - edgeInset: 狭い側の上下それぞれに付けるすぼまり量（ピクセル）
    /// - Returns: 台形が描かれた CGImage
    private static func makeTrapezoidImage(
        canvasWidth: Int = 360,
        canvasHeight: Int = 240,
        insetX: CGFloat = 20,
        insetY: CGFloat = 20,
        narrowRight: Bool = true,
        edgeInset: CGFloat = 24
    ) throws -> CGImage {
        try makeCanvasImage(width: canvasWidth, height: canvasHeight) { context in
            let leftX = insetX
            let rightX = CGFloat(canvasWidth) - insetX
            let bottomY = insetY
            let topY = CGFloat(canvasHeight) - insetY

            let path = CGMutablePath()
            if narrowRight {
                path.move(to: CGPoint(x: leftX, y: bottomY))
                path.addLine(to: CGPoint(x: rightX, y: bottomY + edgeInset))
                path.addLine(to: CGPoint(x: rightX, y: topY - edgeInset))
                path.addLine(to: CGPoint(x: leftX, y: topY))
            } else {
                path.move(to: CGPoint(x: leftX, y: bottomY + edgeInset))
                path.addLine(to: CGPoint(x: rightX, y: bottomY))
                path.addLine(to: CGPoint(x: rightX, y: topY))
                path.addLine(to: CGPoint(x: leftX, y: topY - edgeInset))
            }
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()
        }
    }

    /// 通常の角丸 macOS ウィンドウ相当の CGImage を生成する
    /// - Parameters:
    ///   - width: キャンバス幅（ピクセル）
    ///   - height: キャンバス高さ（ピクセル）
    ///   - padding: 外周の透明余白（ピクセル）
    ///   - cornerRadius: 四隅の角丸半径（ピクセル）
    /// - Returns: 角丸長方形が描かれた CGImage
    private static func makeRoundedWindowImage(
        width: Int = 400,
        height: Int = 280,
        padding: CGFloat = 12,
        cornerRadius: CGFloat = 16
    ) throws -> CGImage {
        try makeCanvasImage(width: width, height: height) { context in
            let rect = CGRect(
                x: padding,
                y: padding,
                width: CGFloat(width) - padding * 2,
                height: CGFloat(height) - padding * 2
            )
            let path = CGPath(
                roundedRect: rect,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
            context.addPath(path)
            context.fillPath()
        }
    }

    /// テスト用のダミーウィンドウ候補を生成する
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - title: タイトル
    ///   - isOnScreen: 画面表示中フラグ
    ///   - lastActivatedAt: 最終アクティブ時刻
    /// - Returns: RawWindowCandidate
    private static func makeCandidate(
        id: String,
        cgWindowID: UInt32,
        title: String,
        isOnScreen: Bool,
        lastActivatedAt: Date
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: 300,
            bundleIdentifier: "com.example.app",
            applicationName: "Example",
            title: title,
            layer: 0,
            bounds: WindowBounds(x: 0, y: 0, width: 1200, height: 800),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            isMinimized: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            hasAXInfo: true,
            isOnScreen: isOnScreen,
            lastActivatedAt: lastActivatedAt,
            zOrderIndex: 0
        )
    }

    /// テスト用フラグを @MainActor 上で安全に可変保持するヘルパークラス
    @MainActor
    private final class FlagBox {
        var value: Bool

        /// フラグを初期化する
        /// - Parameter value: 初期値
        init(_ value: Bool) {
            self.value = value
        }
    }

    /// 指定条件が成立するまで共通ヘルパー経由で最小確認回数・上限時間付き待機を行う
    /// - Parameters:
    ///   - timeout: 最大待機時間（既定値は 25 秒）
    ///   - condition: 成立判定クロージャ
    @MainActor
    private static func waitUntil(
        timeout: Duration = .seconds(25),
        condition: @MainActor () -> Bool
    ) async {
        await AsyncTestWaiter.waitUntil(timeout: timeout, condition: condition)
    }

    /// テスト用のダミー NSImage を生成する
    /// - Parameter size: 画像サイズ
    /// - Returns: ダミー NSImage
    private static func makeDummyImage(size: NSSize = NSSize(width: 200, height: 140)) -> NSImage {
        NSImage(size: size)
    }

    /// テスト用の SwitcherViewModel とモック群を生成する
    /// - Parameters:
    ///   - systemStageManagerEnabled: macOS ステージマネージャ ON/OFF スタブ初期値
    ///   - reduceMotionEnabled: OS「視差効果を減らす」スタブ初期値
    ///   - normalStyle: 通常スイッチャー表示形式
    ///   - launcherStyle: 検索ランチャー表示形式
    ///   - focusDebounce: フォーカス遷移デバウンス時間
    ///   - retryDelay: 異常フレームリトライ待機時間
    /// - Returns: 構築済みオブジェクト群
    @MainActor
    private static func makeViewModelSetup(
        systemStageManagerEnabled: Bool = true,
        reduceMotionEnabled: Bool = false,
        normalStyle: SwitcherDisplayStyle = .capture,
        launcherStyle: LauncherDisplayStyle = .list,
        focusDebounce: Duration = .milliseconds(15),
        retryDelay: Duration = .milliseconds(25)
    ) -> (
        viewModel: SwitcherViewModel,
        windowService: MockWindowService,
        captureService: MockWindowCaptureService,
        screenRecordingService: MockScreenRecordingPermissionService
    ) {
        let windowService = MockWindowService()
        windowService.stubbedSystemStageManagerEnabled = systemStageManagerEnabled
        windowService.stubbedReduceMotionEnabled = reduceMotionEnabled
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let screenRecordingService = MockScreenRecordingPermissionService()
        screenRecordingService.stubbedStatus = .granted
        let captureService = MockWindowCaptureService()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            screenRecordingPermissionService: screenRecordingService,
            windowCaptureService: captureService,
            normalDisplayStyle: normalStyle,
            launcherDisplayStyle: launcherStyle,
            focusCaptureDebounceDuration: focusDebounce,
            partialClipRetryDelay: retryDelay
        )
        return (viewModel, windowService, captureService, screenRecordingService)
    }

    /// WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail が左右どちら向きの 3D 台形も検知し、
    /// 通常矩形・片辺凹凸・非単調形状・微小差・極小サイズを誤検知しないことを検証する
    @Test("WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail は 3D 台形のみを正確に検知する")
    func perspectiveThumbnailPolicyDistinguishesTrapezoidFromNormalShapes() {
        // 右側へ上下からすぼまる台形（左ストリップ標準）→ 検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 3, maxY: 196),
                centerSpan: VerticalOpaqueSpan(minY: 12, maxY: 187),
                rightSpan: VerticalOpaqueSpan(minY: 21, maxY: 178)
            ) == true
        )

        // 左側へ上下からすぼまる台形（左右反転）→ 検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 20, maxY: 179),
                centerSpan: VerticalOpaqueSpan(minY: 10, maxY: 189),
                rightSpan: VerticalOpaqueSpan(minY: 2, maxY: 197)
            ) == true
        )

        // 通常の水平上下辺ウィンドウ → 非検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 0, maxY: 199),
                centerSpan: VerticalOpaqueSpan(minY: 0, maxY: 199),
                rightSpan: VerticalOpaqueSpan(minY: 0, maxY: 199)
            ) == false
        )

        // 上辺だけ片側に大きな凹みがあるが下辺は水平（ツールバー・タブ風）→ 非検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 0, maxY: 199),
                centerSpan: VerticalOpaqueSpan(minY: 15, maxY: 199),
                rightSpan: VerticalOpaqueSpan(minY: 30, maxY: 199)
            ) == false
        )

        // 中央列が左右の間から大きく外れる（単調な台形ではない）→ 非検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 2, maxY: 197),
                centerSpan: VerticalOpaqueSpan(minY: 40, maxY: 159),
                rightSpan: VerticalOpaqueSpan(minY: 20, maxY: 179)
            ) == false
        )

        // 微小な高さ差（2px）→ 量子化誤差として非検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 0, maxY: 199),
                centerSpan: VerticalOpaqueSpan(minY: 0, maxY: 198),
                rightSpan: VerticalOpaqueSpan(minY: 1, maxY: 198)
            ) == false
        )

        // 最小サイズ未満または欠損スパン → 非検知
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 16,
                trimmedHeight: 16,
                leftSpan: VerticalOpaqueSpan(minY: 0, maxY: 15),
                centerSpan: VerticalOpaqueSpan(minY: 2, maxY: 13),
                rightSpan: VerticalOpaqueSpan(minY: 4, maxY: 11)
            ) == false
        )
        #expect(
            WindowCaptureValidationPolicy.isStageManagerPerspectiveThumbnail(
                trimmedWidth: 300,
                trimmedHeight: 200,
                leftSpan: VerticalOpaqueSpan(minY: 3, maxY: 196),
                centerSpan: nil,
                rightSpan: VerticalOpaqueSpan(minY: 21, maxY: 178)
            ) == false
        )
    }

    /// WindowCaptureService.materializeAndValidateCapturedImage がステージマネージャ ON 時のみ
    /// 3D 傾き台形サムネイルを stageManagerThumbnail として破棄し、通常の角丸ウィンドウは通すことを検証する
    @Test("materializeAndValidateCapturedImage はステージマネージャ台形を破棄し通常角丸ウィンドウを誤検知しない")
    func materializeDetectsTrapezoidOnlyWhenStageManagerDetectionEnabled() throws {
        let rightNarrowTrapezoid = try Self.makeTrapezoidImage(narrowRight: true, edgeInset: 24)
        let leftNarrowTrapezoid = try Self.makeTrapezoidImage(narrowRight: false, edgeInset: 24)
        let roundedWindow = try Self.makeRoundedWindowImage(width: 400, height: 280, padding: 12, cornerRadius: 16)

        // ステージマネージャ検知 ON: 右すぼまり・左すぼまり双方の台形を破棄
        switch WindowCaptureService.materializeAndValidateCapturedImage(
            rightNarrowTrapezoid,
            detectStageManagerPerspective: true
        ) {
        case .valid:
            Issue.record("右すぼまりのステージマネージャ台形サムネイルが有効扱いされてはならない")
        case let .invalid(reason):
            #expect(reason == WindowCaptureService.stageManagerThumbnailFailureReason)
        }

        switch WindowCaptureService.materializeAndValidateCapturedImage(
            leftNarrowTrapezoid,
            detectStageManagerPerspective: true
        ) {
        case .valid:
            Issue.record("左すぼまりのステージマネージャ台形サムネイルが有効扱いされてはならない")
        case let .invalid(reason):
            #expect(reason == WindowCaptureService.stageManagerThumbnailFailureReason)
        }

        // ステージマネージャ検知 ON でも通常の角丸ウィンドウ（角丸半径 16px）は正常として通過
        switch WindowCaptureService.materializeAndValidateCapturedImage(
            roundedWindow,
            detectStageManagerPerspective: true
        ) {
        case let .valid(detached):
            #expect(detached.width == 376)
            #expect(detached.height == 256)
        case let .invalid(reason):
            Issue.record("通常の角丸ウィンドウが誤検知された: \(reason)")
        }

        // ステージマネージャ検知 OFF（既定）: 既存挙動へ影響せず通過
        switch WindowCaptureService.materializeAndValidateCapturedImage(
            rightNarrowTrapezoid,
            detectStageManagerPerspective: false
        ) {
        case .valid:
            break
        case let .invalid(reason):
            Issue.record("ステージマネージャ OFF 時に既存挙動が変わってはならない: \(reason)")
        }
    }

    /// 周囲全体に半透明ドロップシャドウ（長方形の影）が焼き込まれたステージマネージャ台形サムネイルであっても、
    /// 不透明本体ベースの判定で確実に stageManagerThumbnail として破棄し、影付き通常角丸ウィンドウは通すことを検証する
    @Test("materializeAndValidateCapturedImage は周囲に半透明ドロップシャドウがあっても台形サムネイルを検知する")
    func materializeDetectsTrapezoidEvenWithTranslucentDropShadow() throws {
        // 長方形の半透明ドロップシャドウ（alpha = 0.25 ≒ 64/255）の中に不透明な台形本体を描画
        let shadowedTrapezoid = try Self.makeCanvasImage(width: 240, height: 220) { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
            context.fill(CGRect(x: 12, y: 12, width: 216, height: 196))

            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 24, y: 20))
            path.addLine(to: CGPoint(x: 216, y: 42))
            path.addLine(to: CGPoint(x: 216, y: 178))
            path.addLine(to: CGPoint(x: 24, y: 200))
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()
        }

        // 同じ半透明シャドウの中に通常の角丸長方形ウィンドウ本体を描画
        let shadowedNormalWindow = try Self.makeCanvasImage(width: 240, height: 220) { context in
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
            context.fill(CGRect(x: 12, y: 12, width: 216, height: 196))

            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
            let path = CGPath(
                roundedRect: CGRect(x: 24, y: 20, width: 192, height: 180),
                cornerWidth: 12,
                cornerHeight: 12,
                transform: nil
            )
            context.addPath(path)
            context.fillPath()
        }

        switch WindowCaptureService.materializeAndValidateCapturedImage(
            shadowedTrapezoid,
            detectStageManagerPerspective: true
        ) {
        case .valid:
            Issue.record("半透明ドロップシャドウ付きのステージマネージャ台形サムネイルが通過してはならない")
        case let .invalid(reason):
            #expect(reason == WindowCaptureService.stageManagerThumbnailFailureReason)
        }

        switch WindowCaptureService.materializeAndValidateCapturedImage(
            shadowedNormalWindow,
            detectStageManagerPerspective: true
        ) {
        case .valid:
            break
        case let .invalid(reason):
            Issue.record("半透明ドロップシャドウ付きの通常角丸ウィンドウが誤検知された: \(reason)")
        }
    }

    /// WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame が WindowManager 枠一致・
    /// 画面左外退避・極端縮小を撮影前に検知し、通常の画面中央ウィンドウを誤検知しないことを検証する
    @Test("WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame は左列サムネイル枠のみを撮影前検知する")
    func shelfWindowFramePolicyDetectsWindowManagerMatchOffscreenAndExtremeShrink() {
        let displays = [CGRect(x: 0, y: 0, width: 1680, height: 1050)]
        let wmFrames = [
            CGRect(x: 16, y: 474, width: 82, height: 132),
            CGRect(x: 16, y: 626, width: 112, height: 106),
            // フルスクリーン相当の巨大 WindowManager 枠はサムネイル照合対象外とする
            CGRect(x: 0, y: 0, width: 1680, height: 1050)
        ]

        // 1. 左端表示中の WindowManager サムネイル枠と一致（システム設定・アクティビティモニタ実測相当）
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 16, y: 474, width: 82, height: 132),
                windowManagerThumbnailFrames: wmFrames,
                displayFrames: displays
            ) == true
        )
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 18, y: 628, width: 110, height: 104),
                windowManagerThumbnailFrames: wmFrames,
                displayFrames: displays
            ) == true
        )

        // 2. AutoHide 中の画面左外退避（WindowManager 枠がなくてもディスプレイ交差率 50% 未満で検知）
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: -160, y: 626, width: 112, height: 106),
                windowManagerThumbnailFrames: [],
                displayFrames: displays
            ) == true
        )

        // 3. 既知の正常サイズからサムネイル枠以下へ極端縮小（グループ内 2 枚目重なり相当）
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 100, y: 822, width: 100, height: 128),
                windowManagerThumbnailFrames: [],
                displayFrames: displays,
                lastKnownNormalFrameSize: CGSize(width: 1200, height: 800)
            ) == true
        )

        // 4. 画面中央の通常ウィンドウ・フルスクリーンウィンドウ・通常リサイズは誤検知しない
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 279, y: 132, width: 1186, height: 807),
                windowManagerThumbnailFrames: wmFrames,
                displayFrames: displays,
                lastKnownNormalFrameSize: CGSize(width: 1186, height: 807)
            ) == false
        )
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 0, y: 0, width: 1680, height: 1050),
                windowManagerThumbnailFrames: wmFrames,
                displayFrames: displays
            ) == false
        )
        #expect(
            WindowCaptureValidationPolicy.isStageManagerShelfWindowFrame(
                windowFrame: CGRect(x: 200, y: 150, width: 640, height: 480),
                windowManagerThumbnailFrames: wmFrames,
                displayFrames: displays,
                lastKnownNormalFrameSize: CGSize(width: 1200, height: 800)
            ) == false
        )
    }

    /// selectShareableCaptureTargets が isOnScreen == true であっても stageManagerShelfWindowIDs に
    /// 含まれるウィンドウを撮影対象から確実に除外することを検証する
    @Test("selectShareableCaptureTargets はステージマネージャ左列枠と判定された isOnScreen ウィンドウをスキップする")
    func selectShareableCaptureTargetsSkipsStageManagerShelfWindowsEvenWhenOnScreen() {
        let selection = WindowCaptureService.selectShareableCaptureTargets(
            requestedWindowIDs: [10, 20, 30],
            isOnScreenByID: [10: true, 20: true, 30: false],
            isCached: { $0 == 20 },
            onScreenOnly: true,
            stageManagerShelfWindowIDs: [20]
        )

        #expect(selection.orderedWindowIDs == [10])
        #expect(selection.onScreenCount == 1)
        #expect(selection.skippedStageManagerShelfCount == 1)
        #expect(selection.skippedUncachedOffScreenCount == 1)
    }

    /// stageManagerThumbnail 検知時に既存キャッシュが保護され、未キャッシュ時は格納されず、
    /// isOnScreen == true の場合のみリトライ通知が発火することを検証する
    @Test("applySingleCaptureResult は stageManagerThumbnail 検知時にキャッシュを保護し isOnScreen のみ通知する")
    @MainActor
    func applySingleCaptureResultProtectsCacheOnStageManagerThumbnail() {
        let service = WindowCaptureService(
            isSystemStageManagerEnabledProvider: { true }
        )
        let existingImage = Self.makeDummyImage(size: NSSize(width: 320, height: 200))
        service.storeInCache(existingImage, for: 101)

        var succeededCount = 0
        var failedOnScreenCount = 0
        var failedOffScreenCount = 0
        var capturedIDs: [UInt32] = []
        var retryNotifiedIDs: [UInt32] = []

        // 既キャッシュかつ画面表示中（中央移動アニメーション中の傾きフレーム等）→ 既存キャッシュ維持＋リトライ通知
        service.applySingleCaptureResult(
            .failed(
                windowID: 101,
                isOnScreen: true,
                reason: WindowCaptureService.stageManagerThumbnailFailureReason
            ),
            succeededCount: &succeededCount,
            failedOnScreenCount: &failedOnScreenCount,
            failedOffScreenCount: &failedOffScreenCount,
            onCaptured: { windowID, _ in capturedIDs.append(windowID) },
            onPartialClipDetected: { windowID in retryNotifiedIDs.append(windowID) }
        )

        // 未キャッシュかつ画面外 → 未格納（スケルトン維持）＋リトライ通知なし
        service.applySingleCaptureResult(
            .failed(
                windowID: 202,
                isOnScreen: false,
                reason: WindowCaptureService.stageManagerThumbnailFailureReason
            ),
            succeededCount: &succeededCount,
            failedOnScreenCount: &failedOnScreenCount,
            failedOffScreenCount: &failedOffScreenCount,
            onCaptured: { windowID, _ in capturedIDs.append(windowID) },
            onPartialClipDetected: { windowID in retryNotifiedIDs.append(windowID) }
        )

        #expect(succeededCount == 0)
        #expect(failedOnScreenCount == 1)
        #expect(failedOffScreenCount == 1)
        #expect(capturedIDs.isEmpty)
        #expect(retryNotifiedIDs == [101])
        #expect(service.cachedThumbnail(for: 101) === existingImage)
        #expect(service.hasCachedThumbnail(for: 202) == false)
    }

    /// WindowCaptureService のステージマネージャ状態判定が起動中の動的切替へ再起動なしで追従することを検証する
    @Test("WindowCaptureService はステージマネージャ有効状態の動的切り替えに追従する")
    @MainActor
    func captureServiceTracksDynamicStageManagerToggle() {
        let flag = FlagBox(false)
        let service = WindowCaptureService(
            isSystemStageManagerEnabledProvider: { flag.value }
        )
        #expect(service.isSystemStageManagerEnabled() == false)
        flag.value = true
        #expect(service.isSystemStageManagerEnabled() == true)
        flag.value = false
        #expect(service.isSystemStageManagerEnabled() == false)
    }

    /// WindowFocusCaptureAccumulator.consumeTargetWindowIDs(includeOriginWindow:) が
    /// 離脱元除外指定時に最新アクティブウィンドウのみを返してリセットすることを検証する
    @Test("WindowFocusCaptureAccumulator は includeOriginWindow=false で離脱元ウィンドウを除外する")
    func focusAccumulatorExcludesOriginWhenRequested() {
        var accumulator = WindowFocusCaptureAccumulator()
        accumulator.recordTransition(previousCGWindowID: 10, currentCGWindowID: 20)
        accumulator.recordTransition(previousCGWindowID: 20, currentCGWindowID: 30)

        let stageManagerTargets = accumulator.consumeTargetWindowIDs(includeOriginWindow: false)
        #expect(stageManagerTargets == [30])
        #expect(accumulator.isEmpty == true)

        accumulator.recordTransition(previousCGWindowID: 10, currentCGWindowID: 20)
        let normalTargets = accumulator.consumeTargetWindowIDs(includeOriginWindow: true)
        #expect(normalTargets == [20, 10])
        #expect(accumulator.isEmpty == true)
    }

    /// ステージマネージャ ON/OFF に応じてパネル表示時キャプチャの onScreenOnly フラグが動的に切り替わることを検証する
    @Test("SwitcherViewModel はステージマネージャ ON 時にパネル表示キャプチャを onScreenOnly にし動的切替へ追従する")
    @MainActor
    func panelCaptureRespectsDynamicSystemStageManagerState() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            normalStyle: .stageManager,
            launcherStyle: .capture
        )
        let now = Date()
        setup.windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w1", cgWindowID: 10, title: "Center", isOnScreen: true, lastActivatedAt: now),
            Self.makeCandidate(id: "w2", cgWindowID: 20, title: "Shelf", isOnScreen: false, lastActivatedAt: now.addingTimeInterval(-10))
        ]

        // 1. ステージマネージャ ON 時の通常スイッチャー表示 → onScreenOnly == true
        setup.viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { setup.captureService.capturedRequestOnScreenOnlyFlags.count >= 1 }
        #expect(setup.captureService.capturedRequestOnScreenOnlyFlags.last == true)
        setup.viewModel.cancel()

        // 2. ステージマネージャ ON 時の検索ランチャー表示 → onScreenOnly == true
        setup.viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await Self.waitUntil { setup.captureService.capturedRequestOnScreenOnlyFlags.count >= 2 }
        #expect(setup.captureService.capturedRequestOnScreenOnlyFlags.last == true)
        setup.viewModel.cancel()

        // 3. Wintch 起動中に OS 側でステージマネージャを OFF へ切替 → onScreenOnly == false へ即追従
        setup.windowService.stubbedSystemStageManagerEnabled = false
        setup.viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { setup.captureService.capturedRequestOnScreenOnlyFlags.count >= 3 }
        #expect(setup.captureService.capturedRequestOnScreenOnlyFlags.last == false)
        setup.viewModel.cancel()
    }

    /// ステージマネージャ ON 時のフォーカス遷移契機キャプチャでは離脱元ウィンドウが除外され、
    /// OFF 時には従来通り離脱元も含まれることを検証する
    @Test("フォーカス遷移契機キャプチャはステージマネージャ ON 時に離脱元ウィンドウを除外する")
    @MainActor
    func focusCaptureExcludesOriginWindowWhenStageManagerEnabled() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            focusDebounce: .milliseconds(15)
        )

        // ステージマネージャ ON: A(10) -> B(20) で B(20) のみキャプチャ
        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        await Self.waitUntil { setup.captureService.capturedRequestWindowIDs.count >= 1 }
        #expect(setup.captureService.capturedRequestWindowIDs == [[20]])
        #expect(setup.captureService.capturedRequestOnScreenOnlyFlags == [true])

        // 起動中にステージマネージャを OFF へ切替: B(20) -> C(30) で [30, 20] をキャプチャ
        setup.windowService.stubbedSystemStageManagerEnabled = false
        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 20, currentCGWindowID: 30)
        await Self.waitUntil { setup.captureService.capturedRequestWindowIDs.count >= 2 }
        #expect(setup.captureService.capturedRequestWindowIDs == [[20], [30, 20]])
    }

    /// ステージマネージャ ON かつ視覚効果あり環境で、フォーカス遷移直後に移動中傾きフレームを検知した場合、
    /// 短い待機後に最大 1 回のみリトライして正面画像をキャッシュできることを検証する
    @Test("フォーカス遷移時の異常フレーム検知は視覚効果あり環境で最大 1 回のみリトライする")
    @MainActor
    func focusCaptureRetriesOnceOnAbnormalFrameWhenReduceMotionOff() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            reduceMotionEnabled: false,
            focusDebounce: .milliseconds(15),
            retryDelay: .milliseconds(25)
        )
        let recoveredImage = Self.makeDummyImage(size: NSSize(width: 400, height: 260))
        var callCount = 0
        setup.captureService.captureWithPartialClipHandler = { ids, onScreenOnly, onCaptured, onAttemptFinished, onPartialClipDetected in
            callCount += 1
            #expect(onScreenOnly == true)
            if callCount == 1 {
                for id in ids {
                    onPartialClipDetected?(id)
                    onAttemptFinished?(id)
                }
            } else {
                for id in ids {
                    onCaptured(id, recoveredImage)
                    onAttemptFinished?(id)
                }
            }
        }

        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        await Self.waitUntil { callCount >= 2 }
        // さらに少し待機しても 3 回目以降の無限リトライが発生しないことを確認する
        try? await Task.sleep(for: .milliseconds(60))

        #expect(callCount == 2)
        #expect(setup.captureService.capturedRequestWindowIDs == [[20], [20]])
    }

    /// OS「視差効果を減らす」が ON の場合でもフォーカス遷移時の異常フレーム検知後に 1 回だけリトライし、無限リトライしないことを検証する
    @Test("視差効果を減らす ON でもフォーカス遷移時の異常フレームは最大 1 回リトライする")
    @MainActor
    func focusCaptureRetriesOnceWhenReduceMotionOn() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            reduceMotionEnabled: true,
            focusDebounce: .milliseconds(15),
            retryDelay: .milliseconds(25)
        )
        let recoveredImage = Self.makeDummyImage(size: NSSize(width: 400, height: 260))
        var callCount = 0
        setup.captureService.captureWithPartialClipHandler = { ids, onScreenOnly, onCaptured, onAttemptFinished, onPartialClipDetected in
            callCount += 1
            #expect(onScreenOnly == true)
            if callCount == 1 {
                for id in ids {
                    onPartialClipDetected?(id)
                    onAttemptFinished?(id)
                }
            } else {
                for id in ids {
                    onCaptured(id, recoveredImage)
                    onAttemptFinished?(id)
                }
            }
        }

        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        await Self.waitUntil { callCount >= 2 }
        // さらに待機しても 3 回目以降の無限リトライが発生しないことを確認する
        try? await Task.sleep(for: .milliseconds(60))

        #expect(callCount == 2)
        #expect(setup.captureService.capturedRequestWindowIDs == [[20], [20]])
    }

    /// フォーカス遷移時のリトライ待機中にパネルを開いた場合、古いフォーカス遷移リトライがキャンセルされることを検証する
    @Test("フォーカス遷移リトライ待機中にパネルを表示するとリトライがキャンセルされる")
    @MainActor
    func focusCaptureRetryIsCancelledWhenPanelOpens() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            reduceMotionEnabled: false,
            focusDebounce: .milliseconds(10),
            // 並列混雑時でも初回検知からパネル表示によるキャンセルまでに十分余裕を持たせる
            retryDelay: .milliseconds(400)
        )
        let now = Date()
        setup.windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w1", cgWindowID: 20, title: "Active", isOnScreen: true, lastActivatedAt: now)
        ]

        var focusCallCount = 0
        setup.captureService.captureWithPartialClipHandler = { ids, _, _, onAttemptFinished, onPartialClipDetected in
            // 1 回目のフォーカス遷移キャプチャでのみ傾き検知を通知し、リトライ待機状態へ入れる
            if setup.viewModel.mode == .inactive {
                focusCallCount += 1
                for id in ids {
                    onPartialClipDetected?(id)
                    onAttemptFinished?(id)
                }
            } else {
                for id in ids {
                    onAttemptFinished?(id)
                }
            }
        }

        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        await Self.waitUntil { focusCallCount >= 1 }
        #expect(focusCallCount == 1)

        // リトライ待機中にパネルを開いてすぐ閉じる
        setup.viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { setup.captureService.capturedRequestWindowIDs.count >= 2 }
        setup.viewModel.cancel()

        // 当初のリトライ期限を過ぎてもフォーカス遷移リトライが再実行されないこと
        try? await Task.sleep(for: .milliseconds(500))
        #expect(focusCallCount == 1)
    }

    /// オプトイン原則：通常スイッチャー・検索ランチャーの双方が非キャプチャ（リスト型／アイコン型）の場合は
    /// ステージマネージャ ON でもキャプチャ処理が一切実行されないことを検証する
    @Test("非キャプチャ表示形式のみ選択中はステージマネージャ ON でもキャプチャを実行しない")
    @MainActor
    func nonCaptureDisplayStylesDoNotRunCaptureUnderStageManager() async {
        let setup = Self.makeViewModelSetup(
            systemStageManagerEnabled: true,
            normalStyle: .list,
            launcherStyle: .list,
            focusDebounce: .milliseconds(10)
        )
        let now = Date()
        setup.windowService.stubbedCandidates = [
            Self.makeCandidate(id: "w1", cgWindowID: 10, title: "Active", isOnScreen: true, lastActivatedAt: now)
        ]

        setup.windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)
        try? await Task.sleep(for: .milliseconds(40))
        setup.viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(30))
        setup.viewModel.cancel()

        #expect(setup.captureService.capturedRequestWindowIDs.isEmpty)
        #expect(setup.screenRecordingService.currentStatusCallCount == 0)
    }
}
