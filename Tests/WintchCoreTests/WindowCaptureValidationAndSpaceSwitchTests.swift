import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import WintchCore

/// ウィンドウキャプチャの部分見切れ検知・キャッシュ保護・スペース切替連動待機・1 回限定リトライを検証するテストスイート
@Suite("キャプチャ部分見切れ検知・スペース切替連動テスト")
struct WindowCaptureValidationAndSpaceSwitchTests {
    /// 指定サイズの RGBA ビットマップを生成し、指定矩形内のみ不透明（白）で塗りつぶした CGImage を返すテストヘルパー
    /// - Parameters:
    ///   - canvasWidth: キャンバス幅（ピクセル）
    ///   - canvasHeight: キャンバス高さ（ピクセル）
    ///   - opaqueRect: 不透明で描画する領域（CoreGraphics 座標系）
    /// - Returns: 生成された CGImage
    private static func makeTestCGImage(
        canvasWidth: Int,
        canvasHeight: Int,
        opaqueRect: CGRect
    ) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let context = try #require(
            CGContext(
                data: nil,
                width: canvasWidth,
                height: canvasHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        context.clear(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(opaqueRect)
        return try #require(context.makeImage())
    }

    /// 撮影前チェック isContentRectClipped が本来のウィンドウサイズより大幅に狭い contentRect をクリップとして検知し、
    /// 正常サイズや未確定サイズを誤検知しないことを検証する
    @Test("WindowCaptureValidationPolicy.isContentRectClipped は大幅な幅・高さ欠損のみクリップとして検知する")
    func contentRectClippedDetectsSignificantDimensionLossOnly() {
        let normalWindowFrame = CGSize(width: 1200, height: 900)

        // ほぼ一致または軽微な丸め差は正常
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 1200, height: 900),
                windowFrameSize: normalWindowFrame
            ) == false
        )
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 1140, height: 880),
                windowFrameSize: normalWindowFrame
            ) == false
        )

        // スペース切替横スライド等で幅が半分にクリップされた場合は検知
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 500, height: 900),
                windowFrameSize: normalWindowFrame
            ) == true
        )
        // 幅が 85% 未満のクリップも検知
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 1000, height: 900),
                windowFrameSize: normalWindowFrame
            ) == true
        )
        // 高さが 85% 未満のクリップも検知
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 1200, height: 720),
                windowFrameSize: normalWindowFrame
            ) == true
        )

        // 未確定・極小サイズは比較対象外として false
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: .zero,
                windowFrameSize: normalWindowFrame
            ) == false
        )
        #expect(
            WindowCaptureValidationPolicy.isContentRectClipped(
                contentRectSize: CGSize(width: 500, height: 900),
                windowFrameSize: .zero
            ) == false
        )
    }

    /// トリミング後チェック isTrimmedImagePartiallyClipped が縦横比崩れおよび期待出力比での大幅欠損を検知し、
    /// 正常な細長いウィンドウや軽微な影余白除去を誤検知しないことを検証する
    @Test("WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped は部分見切れを検知し正常ウィンドウは許容する")
    func trimmedImagePartialClipValidationHandlesNormalAndClippedCases() {
        // 正常な横長ウィンドウ（わずかな透明余白トリミング後）
        #expect(
            WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped(
                trimmedSize: CGSize(width: 790, height: 592),
                expectedWindowSize: CGSize(width: 1200, height: 900),
                expectedPixelSize: CGSize(width: 800, height: 600)
            ) == false
        )

        // 元々縦長の細いウィンドウも期待サイズと比率・残存率が一致していれば正常
        #expect(
            WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped(
                trimmedSize: CGSize(width: 266, height: 800),
                expectedWindowSize: CGSize(width: 300, height: 900),
                expectedPixelSize: CGSize(width: 268, height: 800)
            ) == false
        )

        // Gmail 事象相当：横長ウィンドウの右半分が透明トリミングされ細長くなったケース
        #expect(
            WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped(
                trimmedSize: CGSize(width: 360, height: 600),
                expectedWindowSize: CGSize(width: 1200, height: 900),
                expectedPixelSize: CGSize(width: 800, height: 600)
            ) == true
        )

        // アスペクト比は同一でも期待出力サイズより幅・高さともに 80% 未満へ大幅に縮んだケース
        #expect(
            WindowCaptureValidationPolicy.isTrimmedImagePartiallyClipped(
                trimmedSize: CGSize(width: 560, height: 420),
                expectedWindowSize: CGSize(width: 1200, height: 900),
                expectedPixelSize: CGSize(width: 800, height: 600)
            ) == true
        )
    }

    /// フォーカス遷移キャプチャの待機時間算出が、視覚効果あり時のスペース切替クールダウン延長と
    /// 視差効果を減らす ON 時の非延長を正しく計算することを検証する
    @Test("WindowCaptureValidationPolicy.effectiveFocusCaptureDelay は視覚効果有無と経過時間に応じて待機時間を算出する")
    func effectiveFocusCaptureDelayRespectsSpaceChangeCooldownAndReduceMotion() {
        let base = Duration.milliseconds(300)
        let cooldown = Duration.milliseconds(600)
        let t0 = ContinuousClock.now

        // スペース切替未検知時は通常デバウンス
        #expect(
            WindowCaptureValidationPolicy.effectiveFocusCaptureDelay(
                baseDebounce: base,
                now: t0,
                lastSpaceChangeAt: nil,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == base
        )

        // 視覚効果あり＋スペース切替直後（100ms 経過）→ 残りクールダウン 500ms が採用される
        #expect(
            WindowCaptureValidationPolicy.effectiveFocusCaptureDelay(
                baseDebounce: base,
                now: t0 + .milliseconds(100),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == .milliseconds(500)
        )

        // 視覚効果あり＋クールダウン経過済み（700ms 経過）→ 通常デバウンス 300ms へ戻る
        #expect(
            WindowCaptureValidationPolicy.effectiveFocusCaptureDelay(
                baseDebounce: base,
                now: t0 + .milliseconds(700),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: false
            ) == base
        )

        // 視差効果を減らす ON → スペース切替直後でも延長せず通常デバウンス 300ms のまま
        #expect(
            WindowCaptureValidationPolicy.effectiveFocusCaptureDelay(
                baseDebounce: base,
                now: t0 + .milliseconds(50),
                lastSpaceChangeAt: t0,
                spaceChangeCooldown: cooldown,
                isReduceMotionEnabled: true
            ) == base
        )
    }

    /// materializeAndValidateCapturedImage が部分見切れ（右半分透明および狭幅画像）を partiallyClipped として拒否し、
    /// 軽微な透明余白トリミングや expectedWindowSize 未指定呼び出しの後方互換を維持することを検証する
    @Test("materializeAndValidateCapturedImage は期待サイズ比で部分見切れ画像を拒否し正常画像はトリミングして通す")
    func materializeRejectsPartiallyClippedFramesAndPreservesNormalTrimming() throws {
        let expectedWindow = CGSize(width: 1200, height: 900)
        let expectedPixel = CGSize(width: 400, height: 300)

        // 1. 400×300 キャンバスの左半分（180×300）だけ不透明・右半分が透明 -> 部分見切れとして拒否
        let halfTransparent = try Self.makeTestCGImage(
            canvasWidth: 400,
            canvasHeight: 300,
            opaqueRect: CGRect(x: 0, y: 0, width: 180, height: 300)
        )
        if case let .invalid(reason) = WindowCaptureService.materializeAndValidateCapturedImage(
            halfTransparent,
            expectedWindowSize: expectedWindow,
            expectedPixelSize: expectedPixel
        ) {
            #expect(reason == WindowCaptureService.partiallyClippedFailureReason)
        } else {
            Issue.record("右半分が透明な見切れ画像が拒否されませんでした")
        }

        // 2. 全面不透明だが画像サイズ自体が幅半分（180×300）にクリップ済み -> 部分見切れとして拒否
        let alreadyClippedNarrow = try Self.makeTestCGImage(
            canvasWidth: 180,
            canvasHeight: 300,
            opaqueRect: CGRect(x: 0, y: 0, width: 180, height: 300)
        )
        if case let .invalid(reason) = WindowCaptureService.materializeAndValidateCapturedImage(
            alreadyClippedNarrow,
            expectedWindowSize: expectedWindow,
            expectedPixelSize: expectedPixel
        ) {
            #expect(reason == WindowCaptureService.partiallyClippedFailureReason)
        } else {
            Issue.record("幅が半分にクリップされた画像が拒否されませんでした")
        }

        // 3. 外周にわずかな透明余白（4px）がある正常画像（392×292） -> 正確にトリミングして有効扱い
        let slightlyPadded = try Self.makeTestCGImage(
            canvasWidth: 400,
            canvasHeight: 300,
            opaqueRect: CGRect(x: 4, y: 4, width: 392, height: 292)
        )
        if case let .valid(trimmed) = WindowCaptureService.materializeAndValidateCapturedImage(
            slightlyPadded,
            expectedWindowSize: expectedWindow,
            expectedPixelSize: expectedPixel
        ) {
            #expect(trimmed.width == 392)
            #expect(trimmed.height == 292)
        } else {
            Issue.record("わずかな透明余白を持つ正常画像が誤って拒否されました")
        }

        // 4. expectedWindowSize 未指定（nil）の従来呼び出しでは後方互換としてトリミング結果を返す
        if case let .valid(legacyTrimmed) = WindowCaptureService.materializeAndValidateCapturedImage(halfTransparent) {
            #expect(legacyTrimmed.width == 180)
            #expect(legacyTrimmed.height == 300)
        } else {
            Issue.record("expectedWindowSize 未指定時の従来トリミング互換が壊れています")
        }
    }

    /// applySingleCaptureResult が部分見切れ失敗時に既存キャッシュを保護し、未キャッシュ時は格納せず、
    /// かつ isOnScreen == true のウィンドウのみ onPartialClipDetected を通知することを検証する
    @Test("WindowCaptureService は部分見切れ検知時にキャッシュを保護し画面表示中のみリトライ通知する")
    @MainActor
    func applySingleCaptureResultProtectsCacheAndNotifiesOnScreenPartialClipOnly() {
        let service = WindowCaptureService()
        let existingImage = NSImage(size: NSSize(width: 400, height: 300))
        service.storeInCache(existingImage, for: 101)

        var succeeded = 0
        var failedOnScreen = 0
        var failedOffScreen = 0
        var capturedIDs: [UInt32] = []
        var partialClipNotifiedIDs: [UInt32] = []

        // 1. 既キャッシュ済み＋画面表示中ウィンドウ (101) の部分見切れ -> 既存キャッシュ維持＆リトライ通知あり
        service.applySingleCaptureResult(
            .failed(
                windowID: 101,
                isOnScreen: true,
                reason: WindowCaptureService.partiallyClippedFailureReason
            ),
            succeededCount: &succeeded,
            failedOnScreenCount: &failedOnScreen,
            failedOffScreenCount: &failedOffScreen,
            onCaptured: { windowID, _ in capturedIDs.append(windowID) },
            onPartialClipDetected: { windowID in partialClipNotifiedIDs.append(windowID) }
        )
        #expect(service.cachedThumbnail(for: 101) === existingImage)
        #expect(failedOnScreen == 1)
        #expect(capturedIDs.isEmpty)
        #expect(partialClipNotifiedIDs == [101])

        // 2. 未キャッシュ＋画面外ウィンドウ (202) の部分見切れ -> キャッシュ格納なし＆リトライ通知なし
        service.applySingleCaptureResult(
            .failed(
                windowID: 202,
                isOnScreen: false,
                reason: WindowCaptureService.partiallyClippedFailureReason
            ),
            succeededCount: &succeeded,
            failedOnScreenCount: &failedOnScreen,
            failedOffScreenCount: &failedOffScreen,
            onCaptured: { windowID, _ in capturedIDs.append(windowID) },
            onPartialClipDetected: { windowID in partialClipNotifiedIDs.append(windowID) }
        )
        #expect(service.cachedThumbnail(for: 202) == nil)
        #expect(failedOffScreen == 1)
        #expect(partialClipNotifiedIDs == [101])
    }

    /// 視覚効果あり環境で activeSpaceDidChange を受信した場合、フォーカス遷移契機キャプチャが
    /// スペース切替クールダウン経過後まで延長され、連続切替時にはさらにリセットされることを検証する
    @Test("SwitcherViewModel は視覚効果ありのスペース切替時にフォーカス遷移キャプチャをクールダウン延長し連続切替でリセットする")
    @MainActor
    func focusCaptureExtendsAndResetsOnConsecutiveSpaceChangesWhenMotionEnabled() async {
        let windowService = MockWindowService()
        windowService.stubbedReduceMotionEnabled = false
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let screenRecordingPermission = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingPermission,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            focusCaptureDebounceDuration: .milliseconds(40),
            spaceChangeCaptureCooldownDuration: .milliseconds(160)
        )

        // スペース切替直後にフォーカス遷移が発生する
        windowService.simulateActiveSpaceDidChange()
        windowService.simulateActiveWindowChanged(previousCGWindowID: 100, currentCGWindowID: 200)

        // 通常デバウンス（40ms）を超えた 80ms 時点ではクールダウン中のため未発火
        try? await Task.sleep(for: .milliseconds(80))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // さらに 2 回目のスペース切替が発生するとクールダウンがリセット・延長される
        windowService.simulateActiveSpaceDidChange()
        try? await Task.sleep(for: .milliseconds(90))
        #expect(captureService.capturedRequestWindowIDs.isEmpty)

        // 2 回目のスペース切替からクールダウン（160ms）経過後に 1 回だけ安全に発火する
        await Self.waitUntil { !captureService.capturedRequestWindowIDs.isEmpty }
        #expect(captureService.capturedRequestWindowIDs == [[200, 100]])
        #expect(captureService.capturedRequestOnScreenOnlyFlags == [true])
        _ = viewModel
    }

    /// 視差効果を減らすが ON の環境では、activeSpaceDidChange 直後でもフォーカス遷移キャプチャが
    /// 追加待機なしで通常デバウンスのまま実行されることを検証する
    @Test("SwitcherViewModel は視差効果を減らすON時にスペース切替による追加待機を入れない")
    @MainActor
    func focusCaptureDoesNotExtendDelayWhenReduceMotionIsEnabled() async {
        let windowService = MockWindowService()
        windowService.stubbedReduceMotionEnabled = true
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let screenRecordingPermission = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingPermission,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            focusCaptureDebounceDuration: .milliseconds(30),
            // 並列テスト実行時の MainActor 混雑と明確に区別できるよう、クールダウンを十分長く設定する
            spaceChangeCaptureCooldownDuration: .seconds(60)
        )

        let startedAt = ContinuousClock.now
        windowService.simulateActiveSpaceDidChange()
        windowService.simulateActiveWindowChanged(previousCGWindowID: 10, currentCGWindowID: 20)

        // 長いクールダウン（60 秒）を待たずに通常デバウンス完了で発火することを決定的に検証する
        await Self.waitUntil { !captureService.capturedRequestWindowIDs.isEmpty }
        #expect(captureService.capturedRequestWindowIDs == [[20, 10]])
        #expect(startedAt.duration(to: ContinuousClock.now) < .seconds(45))
        _ = viewModel
    }

    /// パネル表示中に画面表示中ウィンドウが部分見切れとして拒否された場合、視覚効果あり環境では
    /// 短い待機後に最大 1 回だけ自動リトライされて正常サムネイルが反映され、パネル閉鎖時はキャンセルされることを検証する
    @Test("SwitcherViewModel はパネル表示中の部分見切れを視覚効果あり時のみ最大1回リトライし閉鎖時はキャンセルする")
    @MainActor
    func panelPartialClipRetriesOnceWhenMotionEnabledAndCancelsOnDismiss() async {
        let windowService = MockWindowService()
        windowService.stubbedReduceMotionEnabled = false
        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "win-1",
                cgWindowID: 501,
                pid: 100,
                applicationName: "Mail",
                title: "Gmail",
                bounds: WindowBounds(x: 0, y: 0, width: 1200, height: 900),
                isRegularApplication: true,
                isOnScreen: true,
                zOrderIndex: 0
            )
        ]
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let screenRecordingPermission = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()
        let recoveredImage = NSImage(size: NSSize(width: 400, height: 300))

        var invocationCount = 0
        captureService.captureWithPartialClipHandler = { windowIDs, _, onCaptured, onAttemptFinished, onPartialClipDetected in
            invocationCount += 1
            if invocationCount == 1 {
                // 初回は部分見切れを検知（同一ウィンドウへ複数回通知しても 1 回のみリトライされる）
                for id in windowIDs {
                    onPartialClipDetected?(id)
                    onPartialClipDetected?(id)
                    onAttemptFinished?(id)
                }
            } else {
                // リトライ回で正常画像を返却（再帰リトライされないことも確認）
                for id in windowIDs {
                    onCaptured(id, recoveredImage)
                    onAttemptFinished?(id)
                }
            }
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingPermission,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            partialClipRetryDelay: .milliseconds(50)
        )

        // 1. パネルを開くと初回キャプチャで部分見切れとなり、待機後に 1 回だけ自動リトライされて画像が反映される
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { captureService.capturedRequestWindowIDs.count >= 2 }
        // さらに少し待機しても 3 回目以降の無限リトライが発生しないことを確認する
        try? await Task.sleep(for: .milliseconds(100))

        #expect(captureService.capturedRequestWindowIDs == [[501], [501]])
        #expect(captureService.capturedRequestOnScreenOnlyFlags == [false, true])
        #expect(viewModel.capturedThumbnails[501] === recoveredImage)

        // 2. パネルを閉じて再オープン後、リトライ待機中にキャンセルすればリトライは発火しない
        viewModel.cancel(reason: .cancelled)
        captureService.capturedRequestWindowIDs.removeAll()
        captureService.capturedRequestOnScreenOnlyFlags.removeAll()
        invocationCount = 0

        let viewModelForCancel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecordingPermission,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            partialClipRetryDelay: .milliseconds(180)
        )
        viewModelForCancel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { !captureService.capturedRequestWindowIDs.isEmpty }
        viewModelForCancel.cancel(reason: .cancelled)
        try? await Task.sleep(for: .milliseconds(250))

        #expect(captureService.capturedRequestWindowIDs == [[501]])

        // 3. 視差効果を減らす ON の場合は部分見切れ通知があっても自動リトライを行わない
        windowService.stubbedReduceMotionEnabled = true
        captureService.capturedRequestWindowIDs.removeAll()
        invocationCount = 0

        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await Self.waitUntil { !captureService.capturedRequestWindowIDs.isEmpty }
        try? await Task.sleep(for: .milliseconds(120))

        #expect(captureService.capturedRequestWindowIDs == [[501]])
        viewModel.cancel(reason: .cancelled)
    }

    /// 非同期条件が成立するまで、並列実行時の MainActor 混雑を考慮して最小確認回数と上限時間付きで待機する
    /// - Parameters:
    ///   - timeout: 最大待機時間（既定値は 25 秒）
    ///   - minimumAttempts: タイムアウト判定前に必ず確保する最小確認回数（既定値は 30 回）
    ///   - condition: 成立判定クロージャ
    @MainActor
    private static func waitUntil(
        timeout: Duration = .seconds(25),
        minimumAttempts: Int = 30,
        condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        var attempts = 0
        // 並列実行時に MainActor が一時混雑しても、最低限の切り替え機会を確保してからタイムアウト判定する
        while !condition() && (attempts < minimumAttempts || ContinuousClock.now < deadline) {
            attempts += 1
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
