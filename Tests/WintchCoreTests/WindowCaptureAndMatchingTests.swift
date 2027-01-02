import AppKit
import CoreGraphics
import Foundation
@preconcurrency import ScreenCaptureKit
import Testing
@testable import WintchCore

/// 同一矩形ウィンドウの CGWindow 照合、キャプチャ優先順位、およびタイムアウト保護を検証するテストスイート
@Suite("ウィンドウ照合・キャプチャ安定化テスト")
struct WindowCaptureAndMatchingTests {
    /// 同一サイズの複数ウィンドウが存在する環境で、現在スペース上のアクティブウィンドウが
    /// Z オーダー上位の別スペース CGWindow（isOnscreen == false）ではなく表示中（isOnscreen == true）を優先照合することを検証する
    @Test("同一矩形で別スペース窓がZオーダー上位にあっても現在表示中のCGWindowを優先照合する")
    func activeWindowMatchesOnscreenCGWindowOverOffscreenDuplicateBounds() {
        let fullscreenRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let entries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (
                zOrder: 0,
                info: WindowService.CGWindowMeta(
                    windowID: 4880,
                    pid: 1081,
                    layer: 0,
                    bounds: fullscreenRect,
                    alpha: 1.0,
                    isOnscreen: false
                )
            ),
            (
                zOrder: 1,
                info: WindowService.CGWindowMeta(
                    windowID: 55,
                    pid: 1081,
                    layer: 0,
                    bounds: fullscreenRect,
                    alpha: 1.0,
                    isOnscreen: true
                )
            )
        ]

        // 以前誤って別スペース側の 4880 と紐付いていた履歴があっても、現在表示中の 55 を正しく再照合する
        let matched = WindowService.selectBestCGWindowMatch(
            axBounds: fullscreenRect,
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: 4880,
            in: entries,
            excluding: []
        )

        #expect(matched?.info.windowID == 55)
    }

    /// 既に正しい CGWindow ID が紐付いた複数同サイズ表示中ウィンドウでは ID が入れ替わらず維持されることを検証する
    @Test("同条件の複数ウィンドウでは前回照合済み CGWindow ID の連続性を維持する")
    func continuityPreservesPreferredCGWindowIDWhenVisibilityTies() {
        let rect = CGRect(x: 100, y: 100, width: 1000, height: 700)
        let entries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (
                zOrder: 0,
                info: WindowService.CGWindowMeta(
                    windowID: 101,
                    pid: 2000,
                    layer: 0,
                    bounds: rect,
                    alpha: 1.0,
                    isOnscreen: true
                )
            ),
            (
                zOrder: 1,
                info: WindowService.CGWindowMeta(
                    windowID: 102,
                    pid: 2000,
                    layer: 0,
                    bounds: rect,
                    alpha: 1.0,
                    isOnscreen: true
                )
            )
        ]

        let matched = WindowService.selectBestCGWindowMatch(
            axBounds: rect,
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: 102,
            in: entries,
            excluding: []
        )

        #expect(matched?.info.windowID == 102)
    }

    /// キャプチャ優先順位計算が「未キャッシュ表示中 → キャッシュ済み表示中 → 未キャッシュ別スペース → 未キャッシュ最小化」になり、
    /// 既にキャッシュ済みの別スペース・最小化ウィンドウを無駄に再取得しないことを検証する
    @Test("キャプチャ対象IDは未キャッシュかつ画面表示中のウィンドウを最優先に並べる")
    @MainActor
    func prioritizedCaptureWindowIDsOrdersOnScreenUncachedFirst() {
        let entries = [
            WindowEntry(id: "off-cached", cgWindowID: 10, pid: 1, applicationName: "App", windowTitle: "OffCached", isMinimized: false, isOnScreen: false),
            WindowEntry(id: "min-uncached", cgWindowID: 11, pid: 1, applicationName: "App", windowTitle: "MinUncached", isMinimized: true, isOnScreen: false),
            WindowEntry(id: "on-cached", cgWindowID: 12, pid: 1, applicationName: "App", windowTitle: "OnCached", isMinimized: false, isOnScreen: true),
            WindowEntry(id: "off-uncached", cgWindowID: 13, pid: 1, applicationName: "App", windowTitle: "OffUncached", isMinimized: false, isOnScreen: false),
            WindowEntry(id: "on-uncached", cgWindowID: 14, pid: 1, applicationName: "App", windowTitle: "OnUncached", isMinimized: false, isOnScreen: true)
        ]
        let dummyImage = NSImage(size: NSSize(width: 10, height: 10))
        let cached: [UInt32: NSImage] = [
            10: dummyImage,
            12: dummyImage
        ]

        let ordered = SwitcherViewModel.prioritizedCaptureWindowIDs(
            from: entries,
            cachedThumbnails: cached
        )

        #expect(ordered == [14, 12, 13, 11])
    }

    /// 切り替え元ウィンドウとして指定された現在画面表示中のウィンドウが既キャッシュであっても先頭（最優先）に配置され、
    /// 重複せず残りの優先順位が維持されること、また画面外・最小化ウィンドウは先頭優遇されないことを検証する
    @Test("prioritizedCaptureWindowIDs は既キャッシュの切り替え元表示中ウィンドウを最優先に配置する")
    @MainActor
    func prioritizedCaptureWindowIDsPlacesCachedSourceWindowFirst() {
        let entries = [
            WindowEntry(id: "source-cached", cgWindowID: 12, pid: 1, applicationName: "App", windowTitle: "SourceCached", isMinimized: false, isOnScreen: true),
            WindowEntry(id: "off-cached", cgWindowID: 10, pid: 1, applicationName: "App", windowTitle: "OffCached", isMinimized: false, isOnScreen: false),
            WindowEntry(id: "min-uncached", cgWindowID: 11, pid: 1, applicationName: "App", windowTitle: "MinUncached", isMinimized: true, isOnScreen: false),
            WindowEntry(id: "off-uncached", cgWindowID: 13, pid: 1, applicationName: "App", windowTitle: "OffUncached", isMinimized: false, isOnScreen: false),
            WindowEntry(id: "on-uncached", cgWindowID: 14, pid: 1, applicationName: "App", windowTitle: "OnUncached", isMinimized: false, isOnScreen: true),
            WindowEntry(id: "on-cached-other", cgWindowID: 15, pid: 1, applicationName: "App", windowTitle: "OnCachedOther", isMinimized: false, isOnScreen: true)
        ]
        let dummyImage = NSImage(size: NSSize(width: 10, height: 10))
        let cached: [UInt32: NSImage] = [
            10: dummyImage,
            12: dummyImage,
            15: dummyImage
        ]

        // 既キャッシュの切り替え元ウィンドウ（12）が未キャッシュ表示中（14）より先頭に配置される
        let prioritized = SwitcherViewModel.prioritizedCaptureWindowIDs(
            from: entries,
            cachedThumbnails: cached,
            prioritySourceWindowID: 12
        )
        #expect(prioritized == [12, 14, 15, 13, 11])

        // 画面外ウィンドウ（10）を優先指定しても先頭優遇されず、既存オフスクリーンキャッシュ保護が維持される
        let ignoredOffScreen = SwitcherViewModel.prioritizedCaptureWindowIDs(
            from: entries,
            cachedThumbnails: cached,
            prioritySourceWindowID: 10
        )
        #expect(ignoredOffScreen == [14, 12, 15, 13, 11])
    }

    /// sourceWindowIDForCapture が MRU 先頭の画面表示中・非最小化・CGWindow ID ありウィンドウのみを切り替え元として返すことを検証する
    @Test("sourceWindowIDForCapture は先頭が現在画面表示中かつ非最小化のウィンドウ ID のみ返す")
    @MainActor
    func sourceWindowIDForCaptureSelectsFrontmostVisibleWindowOnly() {
        let onScreenFront = WindowEntry(id: "w1", cgWindowID: 101, pid: 1, applicationName: "App", windowTitle: "Front", isMinimized: false, isOnScreen: true)
        let offScreenFront = WindowEntry(id: "w2", cgWindowID: 102, pid: 1, applicationName: "App", windowTitle: "Off", isMinimized: false, isOnScreen: false)
        let minimizedFront = WindowEntry(id: "w3", cgWindowID: 103, pid: 1, applicationName: "App", windowTitle: "Min", isMinimized: true, isOnScreen: true)
        let noCGIDFront = WindowEntry(id: "w4", cgWindowID: nil, pid: 1, applicationName: "App", windowTitle: "NoID", isMinimized: false, isOnScreen: true)

        #expect(SwitcherViewModel.sourceWindowIDForCapture(from: [onScreenFront, offScreenFront]) == 101)
        #expect(SwitcherViewModel.sourceWindowIDForCapture(from: [offScreenFront, onScreenFront]) == nil)
        #expect(SwitcherViewModel.sourceWindowIDForCapture(from: [minimizedFront, onScreenFront]) == nil)
        #expect(SwitcherViewModel.sourceWindowIDForCapture(from: [noCGIDFront, onScreenFront]) == nil)
        #expect(SwitcherViewModel.sourceWindowIDForCapture(from: []) == nil)
    }

    /// runWithTimeout が応答しない非同期処理を待機し続けずタイムアウトで nil を返して解放し、
    /// 期限内完了時は即座に結果を返すことを検証する
    @Test("runWithTimeout はハングした処理をタイムアウトで中断し通常完了時は即座に値を返す")
    func runWithTimeoutProtectsAgainstHungCapture() async {
        let quick = await WindowCaptureService.runWithTimeout(seconds: 0.5) {
            return 42
        }
        #expect(quick == 42)

        let timedOut: Int? = await WindowCaptureService.runWithTimeout(seconds: 0.05) {
            try? await Task.sleep(for: .seconds(5))
            return 99
        }
        #expect(timedOut == nil)
    }

    /// タブ切り替えによるキャッシュ置換判定が、非フルスクリーンの同矩形入れ替えを検出しつつ
    /// スペース移動時のフルスクリーン別ウィンドウを誤削除しないことを検証する
    @Test("isReplacedTabBounds は通常窓のタブ置換を検出しスペース移動時のフルスクリーン誤削除を防ぐ")
    func replacedTabBoundsDetectsTabSwitchWithoutEvictingOtherSpaceFullscreen() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let finderRect = CGRect(x: 472, y: 294, width: 1150, height: 688)
        let fullscreenRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let otherRect = CGRect(x: 100, y: 120, width: 1150, height: 688)

        // 非フルスクリーンの同矩形・同最小化状態はタブ切り替えとみなす
        #expect(
            WindowService.isReplacedTabBounds(
                oldBounds: finderRect,
                oldIsMinimized: false,
                newBounds: finderRect,
                newIsMinimized: false,
                allowDisplaySpanningReplacement: false,
                screenBounds: screens
            )
        )

        // 座標が異なる別ウィンドウは置換対象にしない
        #expect(
            !WindowService.isReplacedTabBounds(
                oldBounds: finderRect,
                oldIsMinimized: false,
                newBounds: otherRect,
                newIsMinimized: false,
                allowDisplaySpanningReplacement: true,
                screenBounds: screens
            )
        )

        // スペース移動中（allowDisplaySpanningReplacement == false）のフルスクリーン同矩形は別ウィンドウとして保持
        #expect(
            !WindowService.isReplacedTabBounds(
                oldBounds: fullscreenRect,
                oldIsMinimized: false,
                newBounds: fullscreenRect,
                newIsMinimized: false,
                allowDisplaySpanningReplacement: false,
                screenBounds: screens
            )
        )

        // 同一スペースでのタブ切り替え（allowDisplaySpanningReplacement == true）ならフルスクリーンでも置換対象
        #expect(
            WindowService.isReplacedTabBounds(
                oldBounds: fullscreenRect,
                oldIsMinimized: false,
                newBounds: fullscreenRect,
                newIsMinimized: false,
                allowDisplaySpanningReplacement: true,
                screenBounds: screens
            )
        )
    }

    /// ScreenCaptureKit の権限拒否・エンタイトルメント不足エラーのみを失効対象として識別し、
    /// 一時的なストリーム失敗や別ドメインエラーを誤判定しないことを検証する
    @Test("isPermissionDeniedError は権限拒否とエンタイトルメント不足のみを識別する")
    func permissionDeniedErrorDetectionMatchesOnlyPermissionFailures() {
        let userDeclined = NSError(
            domain: SCStreamError.errorDomain,
            code: SCStreamError.userDeclined.rawValue
        )
        let missingEntitlements = NSError(
            domain: SCStreamError.errorDomain,
            code: SCStreamError.missingEntitlements.rawValue
        )
        let failedToStart = NSError(
            domain: SCStreamError.errorDomain,
            code: SCStreamError.failedToStart.rawValue
        )
        let otherDomain = NSError(
            domain: NSCocoaErrorDomain,
            code: SCStreamError.userDeclined.rawValue
        )

        #expect(WindowCaptureService.isPermissionDeniedError(userDeclined) == true)
        #expect(WindowCaptureService.isPermissionDeniedError(missingEntitlements) == true)
        #expect(WindowCaptureService.isPermissionDeniedError(failedToStart) == false)
        #expect(WindowCaptureService.isPermissionDeniedError(otherDomain) == false)
    }

    /// 実行中に権限失効を検知した場合、サービスおよび共有権限サービスが未許可状態へ切り替わり、
    /// 通常ステータス確認および captureThumbnails は即座に抑止される一方、
    /// requestPermission() はスキップされず OS 要求クロージャを実行して許可時に失効フラグを解除することを検証する
    @Test("権限拒否検知後は通常確認とキャプチャを抑止しつつ requestPermission はスキップせず許可時に失効解除する")
    @MainActor
    func permissionDeniedMarksSessionRevokedAndRequestPermissionRunsWithoutSkipping() async {
        var preflightGranted = true
        var requestGranted = false
        var preflightCallCount = 0
        var requestCallCount = 0

        let permissionService = ScreenRecordingPermissionService(
            preflightAccessProvider: {
                preflightCallCount += 1
                return preflightGranted
            },
            requestAccessProvider: {
                requestCallCount += 1
                return requestGranted
            }
        )
        let captureService = WindowCaptureService(screenRecordingPermissionService: permissionService)
        let dummyImage = NSImage(size: NSSize(width: 20, height: 12))
        captureService.storeInCache(dummyImage, for: 101)

        // 権限拒否を検知すると共有サービスもセッション内失効状態へ遷移し、既存キャッシュは破棄される
        captureService.handlePermissionDenied()

        #expect(captureService.cachedThumbnail(for: 101) == nil)
        #expect(captureService.hasScreenRecordingPermission() == false)
        #expect(permissionService.currentStatus() == .denied)
        // セッション内失効中は通常確認で OS preflight へ進まず .denied を返す
        #expect(preflightCallCount == 0)

        // 失効後は captureThumbnails を呼んでも OS API に進まず安全に即終了する
        var capturedCount = 0
        await captureService.captureThumbnails(
            for: [101, 102],
            maxPixelSize: CGSize(width: 200, height: 120)
        ) { _, _ in
            capturedCount += 1
        }
        #expect(capturedCount == 0)

        // 失効状態でも requestPermission() はスキップせず OS 要求クロージャを必ず実行する（未許可なら失効維持）
        #expect(permissionService.requestPermission() == false)
        #expect(requestCallCount == 1)
        #expect(permissionService.currentStatus() == .denied)
        #expect(preflightCallCount == 0)

        // OS 要求クロージャが true を返した場合は失効フラグが解除され、currentStatus() も .granted へ復帰する
        requestGranted = true
        preflightGranted = true
        #expect(permissionService.requestPermission() == true)
        #expect(requestCallCount == 2)
        #expect(permissionService.currentStatus() == .granted)
        #expect(preflightCallCount == 1)
    }

    /// ScreenRecordingPermissionService の明示的再確認（recheckStatus）で OS 側が許可済みを返した場合のみ
    /// セッション内失効フラグが解除されて .granted へ復帰し、未許可の場合は .denied が維持されることを検証する
    @Test("ScreenRecordingPermissionService.recheckStatus は OS 許可時のみ失効フラグを解除し未許可時は denied を維持する")
    @MainActor
    func recheckStatusClearsRevokedFlagOnlyWhenOSReportsGranted() {
        var preflightGranted = false
        var preflightCallCount = 0

        let permissionService = ScreenRecordingPermissionService(
            preflightAccessProvider: {
                preflightCallCount += 1
                return preflightGranted
            },
            requestAccessProvider: { false }
        )

        permissionService.markAccessRevoked()
        #expect(permissionService.currentStatus() == .denied)
        #expect(preflightCallCount == 0)

        // OS 側が未許可（false）のまま再確認した場合は .denied を維持し、通常の currentStatus() も失効扱いを継続する
        #expect(permissionService.recheckStatus() == .denied)
        #expect(preflightCallCount == 1)
        #expect(permissionService.currentStatus() == .denied)
        #expect(preflightCallCount == 1)

        // OS 側が許可済み（true）を返した状態で明示的に再確認すると失効フラグが解除されて .granted へ復帰する
        preflightGranted = true
        #expect(permissionService.recheckStatus() == .granted)
        #expect(preflightCallCount == 2)
        #expect(permissionService.currentStatus() == .granted)
        #expect(preflightCallCount == 3)
    }

    /// WindowCaptureService で実行時拒否を検知したあと、権限サービス復帰と resetPermissionDeniedState() により
    /// セッション内のキャプチャ処理が再び許可状態へ復帰することを検証する
    @Test("WindowCaptureService は実行時拒否検知後に権限復帰とリセットでキャプチャを再開可能になる")
    @MainActor
    func windowCaptureServiceResumesAfterResetPermissionDeniedState() {
        var preflightGranted = true
        let permissionService = ScreenRecordingPermissionService(
            preflightAccessProvider: { preflightGranted },
            requestAccessProvider: { preflightGranted }
        )
        let captureService = WindowCaptureService(screenRecordingPermissionService: permissionService)

        #expect(captureService.hasScreenRecordingPermission() == true)

        // 実行時拒否検知でキャプチャ側・権限側ともに拒否状態になる
        captureService.handlePermissionDenied()
        #expect(permissionService.currentStatus() == .denied)
        #expect(captureService.hasScreenRecordingPermission() == false)

        // 権限サービスだけ明示再確認で復帰しても、キャプチャ側の拒否状態リセット前は安全に抑止される
        preflightGranted = true
        #expect(permissionService.recheckStatus() == .granted)
        #expect(captureService.hasScreenRecordingPermission() == false)

        // 権限復帰に伴い resetPermissionDeniedState() を呼ぶと、キャプチャ処理が再び再開可能になる
        captureService.resetPermissionDeniedState()
        #expect(captureService.hasScreenRecordingPermission() == true)
    }

    /// 全体スキャン時や別スペースに独立 CGWindow が生存している場合、通常サイズの同矩形キャッシュを誤削除しないことを検証する
    @Test("shouldEvictCachedWindowAsReplacedTab は別スペース同矩形ウィンドウを保護し同一スペースの旧タブのみ削除する")
    func shouldEvictCachedWindowProtectsOffspaceSameBoundsWindow() {
        let screens = [WindowBounds(x: 0, y: 0, width: 1920, height: 1080)]
        let normalRect = CGRect(x: 100, y: 100, width: 1200, height: 800)

        // 1. 全体再スキャン・スペース移動時（allowDisplaySpanningReplacement == false）は削除しない
        #expect(
            !WindowService.shouldEvictCachedWindowAsReplacedTab(
                oldBounds: normalRect,
                oldIsMinimized: false,
                oldCGWindowID: nil,
                newBounds: normalRect,
                newIsMinimized: false,
                newCGWindowID: nil,
                survivingCGWindowIDs: [],
                allowDisplaySpanningReplacement: false,
                screenBounds: screens
            )
        )

        // 2. 同一スペースイベント由来でも、別スペースに独立 CGWindowID (201) が生存中なら誤削除しない
        #expect(
            !WindowService.shouldEvictCachedWindowAsReplacedTab(
                oldBounds: normalRect,
                oldIsMinimized: false,
                oldCGWindowID: 201,
                newBounds: normalRect,
                newIsMinimized: false,
                newCGWindowID: 202,
                survivingCGWindowIDs: [201, 202],
                allowDisplaySpanningReplacement: true,
                screenBounds: screens
            )
        )

        // 3. 同一スペース内のタブ置換（同 CGWindowID または消滅済み）は旧タブとして削除する
        #expect(
            WindowService.shouldEvictCachedWindowAsReplacedTab(
                oldBounds: normalRect,
                oldIsMinimized: false,
                oldCGWindowID: 201,
                newBounds: normalRect,
                newIsMinimized: false,
                newCGWindowID: 201,
                survivingCGWindowIDs: [201],
                allowDisplaySpanningReplacement: true,
                screenBounds: screens
            )
        )
        #expect(
            WindowService.shouldEvictCachedWindowAsReplacedTab(
                oldBounds: normalRect,
                oldIsMinimized: false,
                oldCGWindowID: nil,
                newBounds: normalRect,
                newIsMinimized: false,
                newCGWindowID: 202,
                survivingCGWindowIDs: [202],
                allowDisplaySpanningReplacement: true,
                screenBounds: screens
            )
        )
    }

    /// ウィンドウアクティブ化時の実行計画が、メニュー遷移成功時に同期 app.activate を抑止し競合を防ぐことを検証する
    @Test("makeActivationPlan はメニュー遷移成功時に同期前面化を並走させずフォローアップへ委ねる")
    func activationPlanPreventsSyncActivateRaceWhenMenuNavigationSucceeds() {
        // 同一スペース上で AX 捕捉済みなら即時前面化・即時 raiseAXWindow
        let sameSpacePlan = WindowService.makeActivationPlan(
            hasTargetAX: true,
            isPresentInCurrentSpace: true,
            menuNavigationSucceeded: false
        )
        #expect(sameSpacePlan.shouldActivateApplicationImmediately == true)
        #expect(sameSpacePlan.shouldRaiseTargetAXImmediately == true)
        #expect(sameSpacePlan.usesSteppedSpaceFollowUp == false)

        // 別スペース等でメニュー遷移に成功した場合、同期 app.activate() は行わず段階フォローアップへ委ねる
        let menuSuccessPlan = WindowService.makeActivationPlan(
            hasTargetAX: false,
            isPresentInCurrentSpace: false,
            menuNavigationSucceeded: true
        )
        #expect(menuSuccessPlan.shouldActivateApplicationImmediately == false)
        #expect(menuSuccessPlan.shouldRaiseTargetAXImmediately == false)
        #expect(menuSuccessPlan.usesSteppedSpaceFollowUp == true)

        // メニュー遷移が利用不能・失敗した場合のみフォールバックとして即時 app.activate() する
        let menuFailurePlan = WindowService.makeActivationPlan(
            hasTargetAX: true,
            isPresentInCurrentSpace: false,
            menuNavigationSucceeded: false
        )
        #expect(menuFailurePlan.shouldActivateApplicationImmediately == true)
        #expect(menuFailurePlan.shouldRaiseTargetAXImmediately == true)
        #expect(menuFailurePlan.usesSteppedSpaceFollowUp == true)
    }

    /// メニューキャッシュの鮮度判定が TTL（2.0秒）以内のみ有効とみなすことを検証する
    @Test("isMenuCacheFresh は TTL 以内のみ有効とし期限切れや逆転時刻を無効と判定する")
    func menuCacheFreshnessChecksTTLBoundaries() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(WindowService.isMenuCacheFresh(fetchedAt: baseDate, now: baseDate.addingTimeInterval(0.5), ttl: 2.0) == true)
        #expect(WindowService.isMenuCacheFresh(fetchedAt: baseDate, now: baseDate.addingTimeInterval(2.0), ttl: 2.0) == true)
        #expect(WindowService.isMenuCacheFresh(fetchedAt: baseDate, now: baseDate.addingTimeInterval(2.01), ttl: 2.0) == false)
        #expect(WindowService.isMenuCacheFresh(fetchedAt: baseDate, now: baseDate.addingTimeInterval(-0.5), ttl: 2.0) == false)
    }

    /// 同一矩形の複数オフスクリーン CGWindow が存在する場合、axTitle と一致する name を持つ CGWindow を優先照合することを検証する
    @Test("selectBestCGWindowMatch は同条件の複数CGWindow間でaxTitleと一致するnameを優先する")
    func selectBestCGWindowMatchPrefersMatchingCGWindowName() {
        let rect = CGRect(x: 0, y: 88, width: 1920, height: 992)
        let entries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (
                zOrder: 0,
                info: WindowService.CGWindowMeta(
                    windowID: 377,
                    pid: 1871,
                    layer: 0,
                    bounds: rect,
                    alpha: 1.0,
                    isOnscreen: false,
                    name: ""
                )
            ),
            (
                zOrder: 1,
                info: WindowService.CGWindowMeta(
                    windowID: 409,
                    pid: 1871,
                    layer: 0,
                    bounds: rect,
                    alpha: 1.0,
                    isOnscreen: false,
                    name: "新しいタブ"
                )
            ),
            (
                zOrder: 2,
                info: WindowService.CGWindowMeta(
                    windowID: 111,
                    pid: 1871,
                    layer: 0,
                    bounds: rect,
                    alpha: 1.0,
                    isOnscreen: false,
                    name: "tipsを表示する · Issue #17 · sawarame/Nickmark"
                )
            )
        ]

        let matched = WindowService.selectBestCGWindowMatch(
            axBounds: rect,
            axTitle: "tipsを表示する · Issue #17 · sawarame/Nickmark",
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            in: entries,
            excluding: []
        )
        #expect(matched?.info.windowID == 111)

        // プロファイル名サフィックス付き AX タイトルでも対応する CGWindow 名と正しく一致照合すること
        let matchedWithProfileSuffix = WindowService.selectBestCGWindowMatch(
            axBounds: rect,
            axTitle: "tipsを表示する · Issue #17 · sawarame/Nickmark - Google Chrome - Yasushi",
            applicationName: "Google Chrome",
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            in: entries,
            excluding: []
        )
        #expect(matchedWithProfileSuffix?.info.windowID == 111)
    }

    /// pruneCache が閉じ済みウィンドウのキャッシュのみ破棄して生存ウィンドウの LRU 順を維持し、
    /// デフォルト上限 100 件・カスタム上限での最古追い出しが正しく動作することを検証する
    @Test("WindowCaptureService は生存ウィンドウ以外を自動整理し上限 100 件の LRU 順を正しく維持する")
    @MainActor
    func captureCachePrunesStaleWindowsAndEnforcesLRUWithCapacity100() {
        #expect(WindowCaptureService.defaultMaxCacheCount == 100)

        let defaultService = WindowCaptureService()
        for id: UInt32 in 1...100 {
            defaultService.storeInCache(NSImage(size: NSSize(width: 20, height: 20)), for: id)
        }
        // 100 件までは追い出しが発生しない
        #expect(defaultService.cacheOrder.count == 100)
        #expect(defaultService.cachedThumbnail(for: 1) != nil)

        let smallService = WindowCaptureService(maxCacheCount: 3)
        let img1 = NSImage(size: NSSize(width: 10, height: 10))
        let img2 = NSImage(size: NSSize(width: 10, height: 10))
        let img3 = NSImage(size: NSSize(width: 10, height: 10))
        let img4 = NSImage(size: NSSize(width: 10, height: 10))

        smallService.storeInCache(img1, for: 10)
        smallService.storeInCache(img2, for: 20)
        smallService.storeInCache(img3, for: 30)
        #expect(smallService.cacheOrder == [10, 20, 30])

        // 20 を閉じ済みとして整理すると、10 と 30 およびその相対順のみが維持される
        smallService.pruneCache(keeping: [10, 30])
        #expect(smallService.cacheOrder == [10, 30])
        #expect(smallService.cachedThumbnail(for: 20) == nil)

        // 10 を参照すると末尾（最新）へ移動するため、新規追加で追い出されるのは最古の 30 になる
        #expect(smallService.cachedThumbnail(for: 10) === img1)
        #expect(smallService.cacheOrder == [30, 10])

        smallService.storeInCache(img2, for: 20)
        smallService.storeInCache(img4, for: 40)
        #expect(smallService.cacheOrder == [10, 20, 40])
        #expect(smallService.cachedThumbnail(for: 30) == nil)
        #expect(smallService.cachedThumbnail(for: 10) === img1)
    }

    /// タイトル変化やサイズ変化による包含フォールバック時にも、無名空き殻窓へ乗り換えず
    /// preferredCGWindowID の連続性と非空 cgWindowName を優先して維持することを検証する
    @Test("selectBestCGWindowMatch は包含フォールバックやタイトル不一致時も既存ID連続性と非空名を優先する")
    func selectBestCGWindowMatchPreservesContinuityAndPrefersNamedWindow() {
        let axRect = CGRect(x: 0, y: 88, width: 1920, height: 992)
        // 空き殻窓 (377) の方が面積が大きく Z オーダー上位にある状況で、本物の窓 (111) とリサイズ包含照合する
        let containmentEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (
                zOrder: 0,
                info: WindowService.CGWindowMeta(
                    windowID: 377,
                    pid: 1871,
                    layer: 0,
                    bounds: CGRect(x: 0, y: 38, width: 1920, height: 1042),
                    alpha: 1.0,
                    isOnscreen: true,
                    name: ""
                )
            ),
            (
                zOrder: 1,
                info: WindowService.CGWindowMeta(
                    windowID: 111,
                    pid: 1871,
                    layer: 0,
                    bounds: CGRect(x: 0, y: 120, width: 1860, height: 940),
                    alpha: 1.0,
                    isOnscreen: true,
                    name: "新しいタブ"
                )
            )
        ]

        // 1. タイトルが変化して一時不一致になっても、preferredCGWindowID(111) と非空名を維持する
        let matchedByContinuity = WindowService.selectBestCGWindowMatch(
            axBounds: axRect,
            axTitle: "遷移中タイトル",
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: 111,
            in: containmentEntries,
            excluding: []
        )
        #expect(matchedByContinuity?.info.windowID == 111)

        // 2. preferredCGWindowID が未設定の場合も、無名空き殻窓ではなく非空タイトル窓を優先する
        let matchedNamed = WindowService.selectBestCGWindowMatch(
            axBounds: axRect,
            axTitle: nil,
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: nil,
            in: containmentEntries,
            excluding: []
        )
        #expect(matchedNamed?.info.windowID == 111)

        // 3. 近接マッチでタイトル未一致時も、無名空き殻窓ではなく非空タイトル窓を優先する
        let sameRectEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (
                zOrder: 0,
                info: WindowService.CGWindowMeta(
                    windowID: 500,
                    pid: 1871,
                    layer: 0,
                    bounds: axRect,
                    alpha: 1.0,
                    isOnscreen: false,
                    name: ""
                )
            ),
            (
                zOrder: 1,
                info: WindowService.CGWindowMeta(
                    windowID: 501,
                    pid: 1871,
                    layer: 0,
                    bounds: axRect,
                    alpha: 1.0,
                    isOnscreen: false,
                    name: "Document"
                )
            )
        ]
        let matchedProximityNamed = WindowService.selectBestCGWindowMatch(
            axBounds: axRect,
            axTitle: nil,
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            in: sameRectEntries,
            excluding: []
        )
        #expect(matchedProximityNamed?.info.windowID == 501)
    }

    /// 幅または高さが 0 以下の無効なキャプチャ画像サイズを拒否することを検証する
    @Test("isValidCapturedImageSize は 1px 以上の画像サイズのみ許可する")
    func validCapturedImageSizeRejectsEmptyDimensions() {
        #expect(WindowCaptureService.isValidCapturedImageSize(CGSize(width: 0, height: 0)) == false)
        #expect(WindowCaptureService.isValidCapturedImageSize(CGSize(width: 0, height: 120)) == false)
        #expect(WindowCaptureService.isValidCapturedImageSize(CGSize(width: 200, height: 0)) == false)
        #expect(WindowCaptureService.isValidCapturedImageSize(CGSize(width: 1, height: 1)) == true)
        #expect(WindowCaptureService.isValidCapturedImageSize(CGSize(width: 432, height: 270)) == true)
    }

    /// shouldRetainCachedAXWindow が閉鎖済みで対応 CGWindowID を失った非現在スキャン要素を確実に破棄し、
    /// 別スペースに生存しているウィンドウや現在スキャン捕捉済みウィンドウを保持することを検証する
    @Test("shouldRetainCachedAXWindow は対応CGWindowIDが消滅した閉鎖済みキャッシュを破棄し別スペース生存窓を保持する")
    func shouldRetainCachedAXWindowEvictsClosedWindowWhoseCGWindowDisappeared() {
        // 1. 今回の AX スキャンに不在で、かつ前回確定していた knownCGWindowID(58) が消滅している場合は、
        //    たとえ AXRole 読み取りが一時的に .success を返しても閉鎖済みとして破棄し、空き殻 (377) への乗り換えを防ぐ
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: false,
                knownCGWindowID: 58,
                axRoleCheckResult: .success,
                survivingCGWindowIDs: [377, 76],
                hasSubstantialCGWindow: true
            ) == false
        )

        // 2. 別スペースに存在し、対応する knownCGWindowID(58) が現在も生存している場合は保持する
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: false,
                knownCGWindowID: 58,
                axRoleCheckResult: .success,
                survivingCGWindowIDs: [58, 377],
                hasSubstantialCGWindow: true
            ) == true
        )
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: false,
                knownCGWindowID: 58,
                axRoleCheckResult: .cannotComplete,
                survivingCGWindowIDs: [58],
                hasSubstantialCGWindow: true
            ) == true
        )

        // 3. 最新スキャン不在かつ knownCGWindowID 未確定で .cannotComplete となった要素は、裏方 CGWindow だけでは延命しない
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: false,
                knownCGWindowID: nil,
                axRoleCheckResult: .cannotComplete,
                survivingCGWindowIDs: [377],
                hasSubstantialCGWindow: true
            ) == false
        )

        // 4. 最新スキャンで捕捉されている要素は .cannotComplete でも実質 CGWindow があれば保持し、.invalidUIElement は破棄する
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: true,
                knownCGWindowID: nil,
                axRoleCheckResult: .cannotComplete,
                survivingCGWindowIDs: [58],
                hasSubstantialCGWindow: true
            ) == true
        )
        #expect(
            WindowService.shouldRetainCachedAXWindow(
                isPresentInLatestAXScan: true,
                knownCGWindowID: 58,
                axRoleCheckResult: .invalidUIElement,
                survivingCGWindowIDs: [58],
                hasSubstantialCGWindow: true
            ) == false
        )
    }

    /// isWindowInCurrentSpace が kAXFocusedWindow 等で別スペースから AX 捕捉された非最小化オフスクリーンウィンドウを
    /// 現在スペース不在（false）と正しく判定し、現在スペース表示中や最小化ウィンドウを true と判定することを検証する
    @Test("isWindowInCurrentSpace は別スペースのフォーカス補完AX窓を現在スペース不在と判定する")
    func isWindowInCurrentSpaceDistinguishesOffspaceFocusedAXWindow() {
        // 1. 現在スペース上に表示中の AX ウィンドウ -> true
        #expect(
            WindowService.isWindowInCurrentSpace(
                isPresentInLatestAXScan: true,
                isOnScreen: true,
                isMinimized: false
            ) == true
        )

        // 2. kAXFocusedWindowAttribute 等で捕捉されたが isOnScreen == false かつ非最小化（別スペース在籍） -> false
        #expect(
            WindowService.isWindowInCurrentSpace(
                isPresentInLatestAXScan: true,
                isOnScreen: false,
                isMinimized: false
            ) == false
        )

        // 3. 最小化中の AX ウィンドウ（isOnScreen == false でも最小化解除で現在スペース復帰可能） -> true
        #expect(
            WindowService.isWindowInCurrentSpace(
                isPresentInLatestAXScan: true,
                isOnScreen: false,
                isMinimized: true
            ) == true
        )

        // 4. 最新 AX スキャンで未捕捉 -> false
        #expect(
            WindowService.isWindowInCurrentSpace(
                isPresentInLatestAXScan: false,
                isOnScreen: true,
                isMinimized: false
            ) == false
        )
    }

    /// shouldEmitCachedAXWindow が、最新 AX スキャンに不在かつ WindowServer 上の対応 CGWindow も消滅した閉鎖済みキャッシュを除外し、
    /// 現在スペース捕捉済みまたは別スペースに生存 CGWindow が存在するキャッシュのみを保持することを検証する
    @Test("shouldEmitCachedAXWindow はAX不在かつ生存CGWindow無しの閉鎖済みキャッシュを出力しない")
    func shouldEmitCachedAXWindowExcludesNonExistentClosedWindow() {
        // 1. 最新 AX スキャンに不在かつ照合できた生存 CGWindow も無い場合は閉鎖済みとして除外する
        #expect(
            WindowService.shouldEmitCachedAXWindow(
                isPresentInLatestAXScan: false,
                resolvedCGWindowID: nil
            ) == false
        )

        // 2. 別スペース等に生存中の対応 CGWindow が確認できた場合は保持・出力する
        #expect(
            WindowService.shouldEmitCachedAXWindow(
                isPresentInLatestAXScan: false,
                resolvedCGWindowID: 511
            ) == true
        )

        // 3. 最新 AX スキャンで現在スペース上に捕捉されている場合は保持・出力する
        #expect(
            WindowService.shouldEmitCachedAXWindow(
                isPresentInLatestAXScan: true,
                resolvedCGWindowID: nil
            ) == true
        )
    }

    /// selectBestCGWindowMatch が通常ウィンドウ（非フローティング）に対して、
    /// Figma の 400x600（layer=3, isOnscreen=false）のようなオフスクリーン非通常レイヤー補助窓を
    /// 近接照合および包含フォールバックのいずれでも誤照合しないことを検証する
    @Test("selectBestCGWindowMatch は通常ウィンドウに対してオフスクリーンlayer=3補助窓を誤照合しない")
    func selectBestCGWindowMatchDoesNotMatchOffscreenFloatingBackingWindowForStandardWindow() {
        let figmaBacking400 = (
            zOrder: 0,
            info: WindowService.CGWindowMeta(
                windowID: 432,
                pid: 14934,
                layer: 3,
                bounds: CGRect(x: 760, y: 208, width: 400, height: 600),
                alpha: 1.0,
                isOnscreen: false,
                name: "Figma"
            )
        )
        let figmaTopStrip = (
            zOrder: 1,
            info: WindowService.CGWindowMeta(
                windowID: 427,
                pid: 14934,
                layer: 0,
                bounds: CGRect(x: 0, y: 0, width: 1920, height: 30),
                alpha: 1.0,
                isOnscreen: false,
                name: ""
            )
        )

        // 1. 近接距離内（同矩形 400x600）にあっても非フローティング通常ウィンドウなら照合しない
        let proximityBlocked = WindowService.selectBestCGWindowMatch(
            axBounds: CGRect(x: 760, y: 208, width: 400, height: 600),
            axTitle: "Design File — Figma",
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            allowOffscreenNonZeroLayer: false,
            in: [figmaBacking400, figmaTopStrip],
            excluding: []
        )
        #expect(proximityBlocked == nil)

        // 2. 包含関係（800x600 の通常ウィンドウ内に 400x600 補助窓が収まるケース）でも誤照合しない
        let containmentBlocked = WindowService.selectBestCGWindowMatch(
            axBounds: CGRect(x: 560, y: 208, width: 800, height: 600),
            axTitle: "Design File — Figma",
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            allowOffscreenNonZeroLayer: false,
            in: [figmaBacking400, figmaTopStrip],
            excluding: []
        )
        #expect(containmentBlocked == nil)

        // 3. フローティングサブロール（allowOffscreenNonZeroLayer: true）であれば近接照合できる
        let floatingAllowed = WindowService.selectBestCGWindowMatch(
            axBounds: CGRect(x: 760, y: 208, width: 400, height: 600),
            axTitle: "Palette",
            isMinimized: false,
            preferOnscreen: false,
            preferredCGWindowID: nil,
            allowOffscreenNonZeroLayer: true,
            in: [figmaBacking400],
            excluding: []
        )
        #expect(floatingAllowed?.info.windowID == 432)
    }

    /// shouldRetainOffscreenCachedAXWindow が、orderOut 等で CGWindow を残すアプリの閉鎖済みオフスクリーンキャッシュを破棄し、
    /// メニュー確認済みの別スペース窓・最小化窓・アプリ非表示中・現在スペース表示中・対象外アプリを保持することを検証する
    @Test("shouldRetainOffscreenCachedAXWindow は未確認のorderOut閉鎖キャッシュを破棄し生存ウィンドウを保持する")
    func shouldRetainOffscreenCachedAXWindowEvictsClosedOrderOutAndKeepsLegitimateWindows() {
        let matchingMenu = [
            WindowMenuItemSnapshot(
                title: "Gemini",
                identifier: "makeKeyAndOrderFront:",
                mark: nil,
                index: 12
            )
        ]

        // 1. 閉鎖済み（AX 不在・非最小化・アプリ非表示なし・CG 非表示・ウィンドウメニュー不一致） -> 破棄
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Gemini",
                menuItems: []
            ) == false
        )

        // 2. 別スペースで実際に開いている（ウィンドウメニューに同一タイトルが存在） -> 保持
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Gemini",
                menuItems: matchingMenu
            ) == true
        )

        // 3. 最小化・アプリ非表示（Cmd+H）・画面表示中・最新 AX 捕捉済み・対象外アプリ -> 保持
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: false,
                isMinimized: true,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Gemini",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: true,
                isCGOnScreen: false,
                title: "Gemini",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: true,
                title: "Gemini",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: true,
                isPresentInLatestAXScan: true,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "Gemini",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: false,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "メモ",
                menuItems: []
            ) == true
        )
    }

    /// LINE（jp.naver.line.mac）のプロファイル設定を用いて、非最小化オフスクリーンキャッシュが
    /// 最新 AX スキャンおよびウィンドウメニューに不在の場合は破棄対象となり、
    /// 生存中（メニュー一致・最小化・アプリ非表示・画面表示中）は保持されることを検証する
    @Test("LINEプロファイルのオフスクリーンキャッシュは閉鎖時に破棄され生存ウィンドウは保持される")
    func lineProfileEvictsClosedOffscreenCacheAndRetainsLiveWindows() {
        let lineProfile = AppWindowProfileRegistry.profile(
            for: "jp.naver.line.mac",
            isElectronApp: false
        )
        #expect(lineProfile.requiresLiveVerificationWhenOffscreen == true)

        let matchingMenu = [
            WindowMenuItemSnapshot(
                title: "LINE",
                identifier: "makeKeyAndOrderFront:",
                mark: nil,
                index: 0
            )
        ]

        // 1. 閉鎖済み（AX 不在・非最小化・アプリ非表示なし・CG 非表示・ウィンドウメニュー不一致） -> 破棄
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "LINE",
                applicationName: "LINE",
                menuItems: []
            ) == false
        )

        // 2. ウィンドウ終了操作時の生存判定（AX 不在・CGWindow はオフスクリーン残存） -> 閉鎖済み（false）
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: true,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen
            ) == false
        )

        // 3. 別スペースのメニュー確認済み・最小化・アプリ非表示（Cmd+H）・画面表示中 -> 保持
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "LINE",
                applicationName: "LINE",
                menuItems: matchingMenu
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: true,
                isAppHidden: false,
                isCGOnScreen: false,
                title: "LINE",
                applicationName: "LINE",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: true,
                isCGOnScreen: false,
                title: "LINE",
                applicationName: "LINE",
                menuItems: []
            ) == true
        )
        #expect(
            WindowService.shouldRetainOffscreenCachedAXWindow(
                requiresLiveVerificationWhenOffscreen: lineProfile.requiresLiveVerificationWhenOffscreen,
                isPresentInLatestAXScan: false,
                isMinimized: false,
                isAppHidden: false,
                isCGOnScreen: true,
                title: "LINE",
                applicationName: "LINE",
                menuItems: []
            ) == true
        )
    }

    /// evaluateAXWindowLivenessFromList が、kAXWindowsAttribute 成功時の空配列をクローズ済み（false）と判定し、
    /// 取得失敗時のみ要素ロール確認へのフォールバック（nil）を指示することを検証する
    @Test("evaluateAXWindowLivenessFromList はkAXWindows成功時の不在を閉鎖済みと判定する")
    func evaluateAXWindowLivenessFromListTreatsSuccessfulEmptyListAsClosed() {
        #expect(
            WindowService.evaluateAXWindowLivenessFromList(
                windowsAttributeSucceeded: true,
                containsTarget: true
            ) == true
        )
        #expect(
            WindowService.evaluateAXWindowLivenessFromList(
                windowsAttributeSucceeded: true,
                containsTarget: false
            ) == false
        )
        #expect(
            WindowService.evaluateAXWindowLivenessFromList(
                windowsAttributeSucceeded: false,
                containsTarget: true
            ) == true
        )
        #expect(
            WindowService.evaluateAXWindowLivenessFromList(
                windowsAttributeSucceeded: false,
                containsTarget: false
            ) == nil
        )
    }

    /// shouldUseCachedWindowDirectlyForClose が現在スペース上のキャッシュ済みウィンドウのみを直接クローズ対象とし、
    /// 別操作スペースにあるキャッシュ済みウィンドウ（非捕捉・非最小化オフスクリーン）ではスペース遷移フォールバックを促すことを検証する
    @Test("shouldUseCachedWindowDirectlyForClose は別スペースのキャッシュ済みウィンドウを直接クローズしない")
    func shouldUseCachedWindowDirectlyForCloseRequiresCurrentSpace() {
        // 同一スペース上で捕捉済み・画面表示中のウィンドウは直接クローズ可能
        #expect(
            WindowService.shouldUseCachedWindowDirectlyForClose(
                isPresentInLatestAXScan: true,
                isOnScreen: true,
                isMinimized: false
            ) == true
        )
        // 同一スペースで最小化されているウィンドウは AX 上で捕捉済みのため直接クローズ可能
        #expect(
            WindowService.shouldUseCachedWindowDirectlyForClose(
                isPresentInLatestAXScan: true,
                isOnScreen: false,
                isMinimized: true
            ) == true
        )
        // 別スペースにあり最新 AX スキャンに不在のキャッシュ済みウィンドウは別スペース遷移が必要
        #expect(
            WindowService.shouldUseCachedWindowDirectlyForClose(
                isPresentInLatestAXScan: false,
                isOnScreen: false,
                isMinimized: false
            ) == false
        )
        // kAXMainWindow 等で AX 捕捉されていても非最小化かつ画面外なら別スペースとみなして遷移する
        #expect(
            WindowService.shouldUseCachedWindowDirectlyForClose(
                isPresentInLatestAXScan: true,
                isOnScreen: false,
                isMinimized: false
            ) == false
        )
    }

    /// makeCloseSpaceFallbackPlan がメニュー押下成功時に即時の app.activate() 並走を抑止し、
    /// 現在スペースの同一アプリ別ウィンドウへフォーカスが引き戻されるのを防ぐことを検証する
    @Test("makeCloseSpaceFallbackPlan はメニュー遷移成功時に即時の app.activate を抑止する")
    func makeCloseSpaceFallbackPlanPreventsPrematureActivationOverride() {
        #expect(
            WindowService.makeCloseSpaceFallbackPlan(
                hasCachedAX: true,
                menuNavigationSucceeded: true
            ) == WindowService.CloseSpaceFallbackPlan(
                shouldActivateApplicationImmediately: false,
                shouldRaiseCachedAXImmediately: false
            )
        )
        #expect(
            WindowService.makeCloseSpaceFallbackPlan(
                hasCachedAX: true,
                menuNavigationSucceeded: false
            ) == WindowService.CloseSpaceFallbackPlan(
                shouldActivateApplicationImmediately: true,
                shouldRaiseCachedAXImmediately: true
            )
        )
        #expect(
            WindowService.makeCloseSpaceFallbackPlan(
                hasCachedAX: false,
                menuNavigationSucceeded: false
            ) == WindowService.CloseSpaceFallbackPlan(
                shouldActivateApplicationImmediately: true,
                shouldRaiseCachedAXImmediately: false
            )
        )
    }

    /// isResolvedCloseTargetReadyAfterSpaceNavigation が、別スペースから遷移開始した場合に
    /// kAXMainWindow 補完のみの早とちりを防ぎ、kAXWindowsAttribute 本体含有または CGWindow 表示を確認することを検証する
    @Test("isResolvedCloseTargetReadyAfterSpaceNavigation は遷移完了後の現在スペース捕捉を確認する")
    func isResolvedCloseTargetReadyAfterSpaceNavigationVerifiesSpaceArrival() {
        // 最新 AX スキャンに未捕捉なら常に未到達
        #expect(
            WindowService.isResolvedCloseTargetReadyAfterSpaceNavigation(
                isPresentInLatestAXScan: false,
                isInPrimaryAXWindowsList: false,
                isMinimized: false,
                isCGWindowOnscreen: true,
                startedOffscreen: true
            ) == false
        )
        // 別スペース開始時、kAXFocusedWindow/kAXMainWindow 補完のみで CGWindow も画面外なら未到達
        #expect(
            WindowService.isResolvedCloseTargetReadyAfterSpaceNavigation(
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: false,
                isMinimized: false,
                isCGWindowOnscreen: false,
                startedOffscreen: true
            ) == false
        )
        // kAXWindowsAttribute 本体に現れれば対象スペースへ到達済み
        #expect(
            WindowService.isResolvedCloseTargetReadyAfterSpaceNavigation(
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: true,
                isMinimized: false,
                isCGWindowOnscreen: nil,
                startedOffscreen: true
            ) == true
        )
        // CGWindow が画面表示中（isOnscreen == true）になった場合も到達済み
        #expect(
            WindowService.isResolvedCloseTargetReadyAfterSpaceNavigation(
                isPresentInLatestAXScan: true,
                isInPrimaryAXWindowsList: false,
                isMinimized: false,
                isCGWindowOnscreen: true,
                startedOffscreen: true
            ) == true
        )
    }

    /// evaluateWindowLiveness が、別スペース等に実在する通常アプリ（Chrome・VS Code 等）のウィンドウを
    /// kAXWindowsAttribute 不在のみで消滅済みと誤判定せず、CGWindow 消滅時や orderOut アプリのオフスクリーン化時は閉鎖済みと判定することを検証する
    @Test("evaluateWindowLiveness は生存中の別スペース CGWindow を消滅済みと誤判定しない")
    func evaluateWindowLivenessCombinesAXAndCGWindowSurvival() {
        // AX 上で生存していれば常に生存
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: true,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: false,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: false
            ) == true
        )
        // 通常アプリで別スペースにあるため AX 不在でも、WindowServer 上に CGWindow が生存していれば生存中
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: true,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: false
            ) == true
        )
        // 通常アプリで AX・CGWindow 双方から消滅していれば閉鎖済み
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: false,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: false
            ) == false
        )
        // CGWindowID が不明な場合は AX 不在で閉鎖済みと判定する
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: false,
                isCGWindowSurviving: false,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: false
            ) == false
        )
        // orderOut で画面外 CGWindow を残すプロファイル（Gemini 等）では、AX 不在かつ画面外なら閉鎖済み
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: true,
                isCGWindowOnscreen: false,
                requiresLiveVerificationWhenOffscreen: true
            ) == false
        )
        // orderOut プロファイルでも画面表示中（isOnscreen == true）であれば生存中
        #expect(
            WindowService.evaluateWindowLiveness(
                isAXAlive: false,
                hasKnownCGWindowID: true,
                isCGWindowSurviving: true,
                isCGWindowOnscreen: true,
                requiresLiveVerificationWhenOffscreen: true
            ) == true
        )
    }

    /// hasCachedThumbnail がキャッシュの有無を正しく返しつつ、LRU のアクセス順序を変更しないことを検証する
    @Test("WindowCaptureService.hasCachedThumbnail は LRU 順序を変更せずにキャッシュ存在を判定する")
    @MainActor
    func hasCachedThumbnailDoesNotMutateLRUOrder() {
        let service = WindowCaptureService(maxCacheCount: 3)
        let img1 = NSImage(size: NSSize(width: 10, height: 10))
        let img2 = NSImage(size: NSSize(width: 10, height: 10))
        let img3 = NSImage(size: NSSize(width: 10, height: 10))

        service.storeInCache(img1, for: 10)
        service.storeInCache(img2, for: 20)
        service.storeInCache(img3, for: 30)
        #expect(service.cacheOrder == [10, 20, 30])

        #expect(service.hasCachedThumbnail(for: 10) == true)
        #expect(service.hasCachedThumbnail(for: 99) == false)
        // 存在確認のみでは最古エントリ (10) が末尾へ移動しないこと
        #expect(service.cacheOrder == [10, 20, 30])
    }

    /// cacheRetentionWindowIDs が OS 生存 CGWindow ID およびフィルタ前候補を保持対象に含め、
    /// 一時的なフィルタ欠落でのキャッシュ誤消去と OS 側空応答時の全破棄を防ぐことを検証する
    @Test("WindowCaptureCachePolicy.cacheRetentionWindowIDs は OS 生存 ID とフィルタ前候補を保護し空応答時は整理を抑止する")
    func cacheRetentionWindowIDsProtectsTransientlyFilteredAndOSSurvivingWindows() {
        let rawCandidates = [
            // タイトル空で Chrome プロファイル等により WindowFilter から一時除外される別スペース窓を想定
            RawWindowCandidate(
                id: "cg-301",
                cgWindowID: 301,
                pid: 10,
                bundleIdentifier: "com.google.Chrome",
                applicationName: "Google Chrome",
                title: nil,
                hasAXInfo: false,
                isOnScreen: false
            ),
            RawWindowCandidate(
                id: "w-101",
                cgWindowID: 101,
                pid: 20,
                applicationName: "Safari",
                title: "Docs",
                isOnScreen: true
            )
        ]
        let filteredEntries = [
            WindowEntry(id: "w-101", cgWindowID: 101, pid: 20, applicationName: "Safari", windowTitle: "Docs", isOnScreen: true)
        ]

        // 1. OS 生存 ID に 401（別スペースで一時的に rawCandidates にも出なかった生存窓）が含まれる場合、101 / 301 / 401 すべて保護される
        let withOSSurviving = WindowCaptureCachePolicy.cacheRetentionWindowIDs(
            survivingCGWindowIDs: [101, 401],
            rawCandidates: rawCandidates,
            filteredEntries: filteredEntries
        )
        #expect(withOSSurviving == [101, 301, 401])

        // 2. OS 生存 ID が nil（フォールバック）でも、フィルタ前の 301 は保護される
        let withoutOSSurviving = WindowCaptureCachePolicy.cacheRetentionWindowIDs(
            survivingCGWindowIDs: nil,
            rawCandidates: rawCandidates,
            filteredEntries: filteredEntries
        )
        #expect(withoutOSSurviving == [101, 301])

        // 3. OS 生存 ID が空かつ候補も空の場合は、一時異常による全キャッシュ誤破棄を防ぐため nil（整理スキップ）を返す
        let emptyOSResponse = WindowCaptureCachePolicy.cacheRetentionWindowIDs(
            survivingCGWindowIDs: [],
            rawCandidates: [],
            filteredEntries: []
        )
        #expect(emptyOSResponse == nil)
    }

    /// 指定した単色 RGBA ピクセルで埋められたテスト用 CGImage を生成する
    /// - Parameters:
    ///   - width: 画像幅（ピクセル）
    ///   - height: 画像高さ（ピクセル）
    ///   - r: 赤成分（0〜255）
    ///   - g: 緑成分（0〜255）
    ///   - b: 青成分（0〜255）
    ///   - a: アルファ成分（0〜255）
    /// - Returns: 生成された CGImage
    private func makeSolidTestCGImage(
        width: Int,
        height: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8,
        a: UInt8
    ) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            pixels[idx] = r
            pixels[idx + 1] = g
            pixels[idx + 2] = b
            pixels[idx + 3] = a
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    /// materializeAndValidateCapturedImage が全面透明（alpha == 0 および微細ノイズのみ）および
    /// 全体がうっすら半透明（フェード途中）の CGImage を拒否し、
    /// 暗い単色ウィンドウを含む十分な不透明度を持つ CGImage を独立ビットマップへ複製して受理することを検証する
    @Test("materializeAndValidateCapturedImage は全面透明・フェード途中半透明画像を拒否し正常画像を独立ビットマップ複製する")
    func materializeAndValidateCapturedImageRejectsTransparentAndMaterializesValidImages() {
        // 1. 全ピクセル完全透明（alpha == 0）は transparentImage として拒否する
        let fullyTransparent = makeSolidTestCGImage(width: 32, height: 24, r: 0, g: 0, b: 0, a: 0)
        if case let .invalid(reason) = WindowCaptureService.materializeAndValidateCapturedImage(fullyTransparent) {
            #expect(reason == WindowCaptureService.transparentImageFailureReason)
        } else {
            Issue.record("完全透明画像が有効と誤判定されました")
        }

        // 2. しきい値未満の微細アルファノイズ（alpha == 7）のみの画像も拒否する
        let subtleNoiseOnly = makeSolidTestCGImage(width: 16, height: 16, r: 7, g: 7, b: 7, a: 7)
        if case let .invalid(reason) = WindowCaptureService.materializeAndValidateCapturedImage(subtleNoiseOnly) {
            #expect(reason == WindowCaptureService.transparentImageFailureReason)
        } else {
            Issue.record("微細ノイズのみの透明画像が有効と誤判定されました")
        }

        // 3. 全面うっすら半透明（alpha == 8）のフェード途中相当画像は translucentFade として拒否する
        let faintFadeFrame = makeSolidTestCGImage(width: 16, height: 12, r: 8, g: 8, b: 8, a: 8)
        if case let .invalid(reason) = WindowCaptureService.materializeAndValidateCapturedImage(faintFadeFrame) {
            #expect(reason == WindowCaptureService.translucentFadeFailureReason)
        } else {
            Issue.record("全面がうっすら半透明なフェード途中画像が有効と誤判定されました")
        }

        // 4. 不透明度閾値ちょうど（alpha == 220）の画像は有効として受理し独立ビットマップを返す
        let opaqueThresholdValid = makeSolidTestCGImage(
            width: 16,
            height: 12,
            r: 220,
            g: 220,
            b: 220,
            a: WindowCaptureValidationPolicy.minimumOpaqueFrameMaxAlphaThreshold
        )
        if case let .valid(detached) = WindowCaptureService.materializeAndValidateCapturedImage(opaqueThresholdValid) {
            #expect(detached.width == 16)
            #expect(detached.height == 12)
            #expect(detached !== opaqueThresholdValid)
        } else {
            Issue.record("不透明度閾値以上の正常画像が拒否されました")
        }

        // 5. 真っ黒な不透明ウィンドウ（RGB = (0, 0, 0), alpha = 255）はダークテーマ誤判定を起こさず有効受理する
        let darkOpaqueWindow = makeSolidTestCGImage(width: 40, height: 30, r: 0, g: 0, b: 0, a: 255)
        if case let .valid(detached) = WindowCaptureService.materializeAndValidateCapturedImage(darkOpaqueWindow) {
            #expect(detached.width == 40)
            #expect(detached.height == 30)
            #expect(detached !== darkOpaqueWindow)
        } else {
            Issue.record("暗色の不透明ウィンドウ画像が誤拒否されました")
        }
    }

    /// 全面透明フレームの失敗結果が返却されても、既存の正常サムネイルキャッシュが上書き・消去されず維持され、
    /// 未キャッシュウィンドウには格納されないことを検証する
    @Test("WindowCaptureService は全面透明フレーム検知時に既存キャッシュを維持し未キャッシュには格納しない")
    @MainActor
    func applySingleCaptureResultProtectsExistingCacheOnTransparentFrameFailure() {
        let service = WindowCaptureService()

        // 既キャッシュ済みの正常サムネイルを用意する
        let existingImage = NSImage(size: NSSize(width: 80, height: 50))
        service.storeInCache(existingImage, for: 101)

        var succeeded = 0
        var failedOnScreen = 0
        var failedOffScreen = 0
        var notifiedWindowIDs: [UInt32] = []

        // 1. 既キャッシュ済みウィンドウ (101) に対する透明フレーム失敗 -> 既存画像が維持され通知も飛ばない
        service.applySingleCaptureResult(
            .failed(windowID: 101, isOnScreen: false, reason: WindowCaptureService.transparentImageFailureReason),
            succeededCount: &succeeded,
            failedOnScreenCount: &failedOnScreen,
            failedOffScreenCount: &failedOffScreen
        ) { windowID, _ in
            notifiedWindowIDs.append(windowID)
        }
        #expect(service.cachedThumbnail(for: 101) === existingImage)
        #expect(failedOffScreen == 1)
        #expect(notifiedWindowIDs.isEmpty)

        // 2. 未キャッシュウィンドウ (202) に対する透明フレーム失敗 -> キャッシュに格納されない
        service.applySingleCaptureResult(
            .failed(windowID: 202, isOnScreen: true, reason: WindowCaptureService.transparentImageFailureReason),
            succeededCount: &succeeded,
            failedOnScreenCount: &failedOnScreen,
            failedOffScreenCount: &failedOffScreen
        ) { windowID, _ in
            notifiedWindowIDs.append(windowID)
        }
        #expect(service.hasCachedThumbnail(for: 202) == false)
        #expect(service.cachedThumbnail(for: 202) == nil)
        #expect(failedOnScreen == 1)
        #expect(notifiedWindowIDs.isEmpty)

        // 3. 有効な CGImage の取得成功 -> 新規格納・通知が行われる
        let validCGImage = makeSolidTestCGImage(width: 40, height: 25, r: 100, g: 150, b: 200, a: 255)
        service.applySingleCaptureResult(
            .captured(202, validCGImage),
            succeededCount: &succeeded,
            failedOnScreenCount: &failedOnScreen,
            failedOffScreenCount: &failedOffScreen
        ) { windowID, _ in
            notifiedWindowIDs.append(windowID)
        }
        #expect(service.hasCachedThumbnail(for: 202) == true)
        #expect(succeeded == 1)
        #expect(notifiedWindowIDs == [202])
    }

    /// selectShareableCaptureTargets が SCShareableContent 取得時点でオフスクリーン化していた既キャッシュウィンドウをスキップし、
    /// 画面表示中ウィンドウ優先・未キャッシュ別スペースウィンドウ後続の順を保つことを検証する
    @Test("selectShareableCaptureTargets はオフスクリーン化済み既キャッシュをスキップし表示中優先順を維持する")
    func selectShareableCaptureTargetsSkipsCachedOffScreenWindows() {
        let requested: [UInt32] = [10, 20, 30, 40, 50, 20, 60]
        let isOnScreenByID: [UInt32: Bool] = [
            // 10: 別スペース退避済み・既キャッシュ -> スキップ対象
            10: false,
            // 20: 別スペース・未キャッシュ -> 後続で試行
            20: false,
            // 30: 現在表示中・既キャッシュ -> 優先対象
            30: true,
            // 40: 現在表示中・未キャッシュ -> 優先対象
            40: true,
            // 50: 別スペース退避済み・既キャッシュ -> スキップ対象
            50: false
            // 60: SCShareableContent に存在しない -> missing
        ]
        let cachedIDs: Set<UInt32> = [10, 30, 50]

        let selection = WindowCaptureService.selectShareableCaptureTargets(
            requestedWindowIDs: requested,
            isOnScreenByID: isOnScreenByID,
            isCached: { cachedIDs.contains($0) }
        )

        #expect(selection.orderedWindowIDs == [30, 40, 20])
        #expect(selection.onScreenCount == 2)
        #expect(selection.offScreenCount == 1)
        #expect(selection.skippedCachedOffScreenCount == 2)
        #expect(selection.skippedUncachedOffScreenCount == 0)
        #expect(selection.missingCount == 1)
    }

    /// selectShareableCaptureTargets で onScreenOnly == true を指定した場合、
    /// 未キャッシュ・既キャッシュを問わず isOnScreen == false のウィンドウがすべてスキップされることを検証する
    @Test("selectShareableCaptureTargets は onScreenOnly 指定時に未キャッシュ・既キャッシュ問わず画面外ウィンドウをスキップする")
    func selectShareableCaptureTargetsSkipsAllOffScreenWindowsWhenOnScreenOnlyIsTrue() {
        let requested: [UInt32] = [10, 20, 30, 40, 50]
        let isOnScreenByID: [UInt32: Bool] = [
            // 10: 画面外・既キャッシュ -> スキップ
            10: false,
            // 20: 画面外・未キャッシュ -> onScreenOnly のためスキップ
            20: false,
            // 30: 画面表示中・既キャッシュ -> 対象
            30: true,
            // 40: 画面表示中・未キャッシュ -> 対象
            40: true
            // 50: 不在 -> missing
        ]
        let cachedIDs: Set<UInt32> = [10, 30]

        let selection = WindowCaptureService.selectShareableCaptureTargets(
            requestedWindowIDs: requested,
            isOnScreenByID: isOnScreenByID,
            isCached: { cachedIDs.contains($0) },
            onScreenOnly: true
        )

        #expect(selection.orderedWindowIDs == [30, 40])
        #expect(selection.onScreenCount == 2)
        #expect(selection.offScreenCount == 0)
        #expect(selection.skippedCachedOffScreenCount == 1)
        #expect(selection.skippedUncachedOffScreenCount == 1)
        #expect(selection.missingCount == 1)
    }

    /// WindowFocusCaptureAccumulator がフォーカス遷移をデバウンス集約し、
    /// 連続遷移（A → B → C）や往復遷移（A → B → A）・初回アクティブ化を正しく重複排除することを検証する
    @Test("WindowFocusCaptureAccumulator は連続フォーカス遷移を最新アクティブと最初の離脱元へ集約する")
    func windowFocusCaptureAccumulatorAggregatesTransitionsCleanly() {
        var accumulator = WindowFocusCaptureAccumulator()
        #expect(accumulator.isEmpty == true)
        #expect(accumulator.consumeTargetWindowIDs().isEmpty)

        // 1. 初回アクティブ化（previous == nil）
        accumulator.recordTransition(previousCGWindowID: nil, currentCGWindowID: 100)
        #expect(accumulator.isEmpty == false)
        #expect(accumulator.consumeTargetWindowIDs() == [100])
        #expect(accumulator.isEmpty == true)

        // 2. 単発遷移（A → B）は最新アクティブ優先で [B, A]
        accumulator.recordTransition(previousCGWindowID: 100, currentCGWindowID: 200)
        #expect(accumulator.consumeTargetWindowIDs() == [200, 100])

        // 3. 連続遷移（A → B → C）は途中の B を間引き [C, A]
        accumulator.recordTransition(previousCGWindowID: 100, currentCGWindowID: 200)
        accumulator.recordTransition(previousCGWindowID: 200, currentCGWindowID: 300)
        #expect(accumulator.consumeTargetWindowIDs() == [300, 100])

        // 4. 往復遷移（A → B → A）は重複排除して [A] のみ
        accumulator.recordTransition(previousCGWindowID: 100, currentCGWindowID: 200)
        accumulator.recordTransition(previousCGWindowID: 200, currentCGWindowID: 100)
        #expect(accumulator.consumeTargetWindowIDs() == [100])

        // 5. previous == nil の直後に続けて遷移（nil → 100 → 200）した場合は 100 を離脱元として保持
        accumulator.recordTransition(previousCGWindowID: nil, currentCGWindowID: 100)
        accumulator.recordTransition(previousCGWindowID: 100, currentCGWindowID: 200)
        #expect(accumulator.consumeTargetWindowIDs() == [200, 100])

        // 6. reset() で待機状態をクリアできる
        accumulator.recordTransition(previousCGWindowID: 100, currentCGWindowID: 200)
        accumulator.reset()
        #expect(accumulator.isEmpty == true)
        #expect(accumulator.consumeTargetWindowIDs().isEmpty)
    }

    /// selectBestCGWindowMatch が alpha <= 0.0 の完全透明な補助 CGWindow を近接照合・包含照合のいずれでも除外することを検証する
    @Test("selectBestCGWindowMatch は alpha <= 0.0 の完全透明な CGWindow を照合候補から除外する")
    func selectBestCGWindowMatchExcludesZeroAlphaCGWindows() {
        let rect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let transparentExactOverlay: (zOrder: Int, info: WindowService.CGWindowMeta) = (
            zOrder: 0,
            info: WindowService.CGWindowMeta(
                windowID: 900,
                pid: 3000,
                layer: 0,
                bounds: rect,
                alpha: 0.0,
                isOnscreen: true,
                name: "Google Chrome"
            )
        )
        let visibleContentWindow: (zOrder: Int, info: WindowService.CGWindowMeta) = (
            zOrder: 1,
            info: WindowService.CGWindowMeta(
                windowID: 901,
                pid: 3000,
                layer: 0,
                bounds: CGRect(x: 0, y: 88, width: 1920, height: 992),
                alpha: 1.0,
                isOnscreen: true,
                name: "Google Chrome"
            )
        )

        // 1. 同一矩形・Z オーダー上位の alpha == 0.0 窓を除外し、包含する可視本体窓 (901) を照合すること
        let matched = WindowService.selectBestCGWindowMatch(
            axBounds: rect,
            axTitle: "Google Chrome",
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: nil,
            in: [transparentExactOverlay, visibleContentWindow],
            excluding: []
        )
        #expect(matched?.info.windowID == 901)

        // 2. alpha <= 0.0 の候補しかない場合は照合しないこと
        let onlyTransparent = WindowService.selectBestCGWindowMatch(
            axBounds: rect,
            axTitle: "Google Chrome",
            isMinimized: false,
            preferOnscreen: true,
            preferredCGWindowID: 900,
            in: [transparentExactOverlay],
            excluding: []
        )
        #expect(onlyTransparent == nil)
    }

    /// isElectronApplicationBundle がバンドル内の Electron Framework 存在有無から
    /// Electron 製アプリケーションを安全に判定し、bundleURL 未取得時は false を返すことを検証する
    @Test("WindowService.isElectronApplicationBundle は Electron Framework の存在で Electron アプリを判定する")
    func isElectronApplicationBundleDetectsElectronFrameworkSafely() {
        // 1. bundleURL が nil の場合は安全に false
        #expect(WindowService.isElectronApplicationBundle(at: nil, fileExists: { _ in true }) == false)

        // 2. Contents/Frameworks/Electron Framework.framework が存在するバンドルは true
        let notionURL = URL(fileURLWithPath: "/Applications/Notion.app")
        var checkedPaths: [String] = []
        let isNotionElectron = WindowService.isElectronApplicationBundle(at: notionURL) { path in
            checkedPaths.append(path)
            return path == "/Applications/Notion.app/Contents/Frameworks/Electron Framework.framework"
        }
        #expect(isNotionElectron == true)
        #expect(checkedPaths == ["/Applications/Notion.app/Contents/Frameworks/Electron Framework.framework"])

        // 3. Electron Framework を持たないネイティブアプリは false
        let safariURL = URL(fileURLWithPath: "/System/Applications/Safari.app")
        let isSafariElectron = WindowService.isElectronApplicationBundle(at: safariURL) { _ in false }
        #expect(isSafariElectron == false)
    }

    /// shouldUseCachedWindowMenuForOffscreenVerification が、画面外化した AX キャッシュの同期再検証直後は
    /// TTL 内の古いメニューキャッシュを再利用せず最新メニューを強制取得し、定常時は新鮮なキャッシュを利用することを検証する
    @Test("shouldUseCachedWindowMenuForOffscreenVerification は同期AX再検証直後の古いメニューキャッシュ再利用を抑止する")
    func shouldUseCachedWindowMenuForOffscreenVerificationBypassesCacheAfterLiveRefresh() {
        // 同期 AX 再検証直後は、TTL 内キャッシュであっても閉鎖直後の残留を防ぐため再利用しない
        #expect(
            WindowService.shouldUseCachedWindowMenuForOffscreenVerification(
                didPerformLiveOffscreenRefresh: true,
                isMenuCacheFresh: true
            ) == false
        )
        #expect(
            WindowService.shouldUseCachedWindowMenuForOffscreenVerification(
                didPerformLiveOffscreenRefresh: true,
                isMenuCacheFresh: false
            ) == false
        )

        // 定常時（別スペース滞在中など）は新鮮なキャッシュのみ再利用する
        #expect(
            WindowService.shouldUseCachedWindowMenuForOffscreenVerification(
                didPerformLiveOffscreenRefresh: false,
                isMenuCacheFresh: true
            ) == true
        )
        #expect(
            WindowService.shouldUseCachedWindowMenuForOffscreenVerification(
                didPerformLiveOffscreenRefresh: false,
                isMenuCacheFresh: false
            ) == false
        )
    }

    /// Electron アプリの別スペースウィンドウでタイトル補完後も isElectronApp 属性が保持され、
    /// メニュー項目が空になった閉鎖時は WindowFilter で確実に除外されることを検証する
    @Test("Electronアプリのウィンドウメニュー補完時にisElectronApp属性を保持しタイトル変更追従と閉鎖除外を両立する")
    func electronAppMenuEnrichmentPreservesFlagAcrossTitleUpdateAndClose() {
        let offscreenElectronCG = RawWindowCandidate(
            id: "cg-500",
            cgWindowID: 500,
            pid: 4200,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            applicationName: "Slack",
            title: nil,
            cgWindowName: "(1) Slack | general",
            layer: 0,
            bounds: WindowBounds(x: 120, y: 80, width: 1280, height: 820),
            alpha: 1.0,
            isRegularApplication: true,
            isSelf: false,
            axSubrole: nil,
            hasAXInfo: false,
            isOnScreen: false,
            zOrderIndex: 3,
            isElectronApp: true
        )

        // 1. 別スペースでタイトルが動的変化した実ウィンドウは最新メニューで補完され、isElectronApp も維持して表示される
        let updatedMenu = [
            WindowMenuItemSnapshot(
                title: "(1) Slack | general",
                identifier: "makeKeyAndOrderFront:",
                mark: nil,
                index: 15
            )
        ]
        let enrichedOpen = WindowMenuCandidatePairing.applyMenuTitles(
            to: [offscreenElectronCG],
            menuItems: updatedMenu
        )
        #expect(enrichedOpen.count == 1)
        #expect(enrichedOpen[0].isElectronApp == true)
        #expect(enrichedOpen[0].title == "(1) Slack | general")
        #expect(WindowFilter.filterAndMap(enrichedOpen).map(\.windowTitle) == ["(1) Slack | general"])

        // 2. 全ウィンドウ閉鎖（メニュー 0 件）時はタイトル未確定のまま isElectronApp が維持され、WindowFilter で除外される
        let enrichedClosed = WindowMenuCandidatePairing.applyMenuTitles(
            to: [offscreenElectronCG],
            menuItems: []
        )
        #expect(enrichedClosed.count == 1)
        #expect(enrichedClosed[0].isElectronApp == true)
        #expect(WindowFilter.filterAndMap(enrichedClosed).isEmpty)
    }

    /// 同一アプリ・同一矩形・タイトル区別不可（cgWindowName == nil および同名タイトル双方）の 2 ウィンドウで、
    /// キャッシュ配列上で奥の未確定ウィンドウ（cgWindowID == nil）が手前の確定済みウィンドウ（cgWindowID != nil）より前に並んでも、
    /// 奥ウィンドウが手前の cgWindowID を横取りせず正しく照合されることを検証する
    @Test("matchAXWindowsToCGWindows は未確定の奥ウィンドウによる確定済み手前CGWindowIDの横取りを防ぐ")
    func matchAXWindowsToCGWindowsPreventsUnmatchedBackWindowFromStealingConfirmedFrontCGID() {
        let rect = CGRect(x: 80, y: 60, width: 1280, height: 820)

        // ケース 1: 画面収録権限なし（cgWindowName == nil）
        // 配列順は [奥(未確定, scanOrder=1), 手前(確定済み=202, scanOrder=0)]
        let unnamedCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 202, pid: 500, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil)),
            (zOrder: 1, info: .init(windowID: 101, pid: 500, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil))
        ]
        let unnamedAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "Page A - Google Chrome",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 1,
                preferredCGWindowID: nil
            ),
            .init(
                bounds: rect,
                title: "Page B - Google Chrome",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: 202
            )
        ]

        let unnamedMatches = WindowService.matchAXWindowsToCGWindows(
            unnamedAXWindows,
            applicationName: "Google Chrome",
            cgEntries: unnamedCGEntries
        )
        #expect(unnamedMatches[0]?.info.windowID == 101)
        #expect(unnamedMatches[1]?.info.windowID == 202)

        // ケース 2: 両方とも同名タイトル（「新しいタブ」）でタイトル一致が同点になる場合
        let sameTitleCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 202, pid: 500, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "新しいタブ")),
            (zOrder: 1, info: .init(windowID: 101, pid: 500, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "新しいタブ"))
        ]
        let sameTitleAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 1,
                preferredCGWindowID: nil
            ),
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: 202
            )
        ]

        let sameTitleMatches = WindowService.matchAXWindowsToCGWindows(
            sameTitleAXWindows,
            applicationName: "Google Chrome",
            cgEntries: sameTitleCGEntries
        )
        #expect(sameTitleMatches[0]?.info.windowID == 101)
        #expect(sameTitleMatches[1]?.info.windowID == 202)
    }

    /// 双方 cgWindowID == nil かつタイトル区別不可・キャッシュ配列順が [奥, 手前] であっても、
    /// 直近 AX スキャン順（未設定時は MRU 降順）に基づき手前ウィンドウが最小 zOrder の CGWindow へ照合されることを検証する
    @Test("matchAXWindowsToCGWindows は双方未確定時にAXスキャン順およびMRU降順で前面CGWindowを割り当てる")
    func matchAXWindowsToCGWindowsOrdersUnconfirmedSameBoundsByAXScanOrderThenMRU() {
        let rect = CGRect(x: 0, y: 25, width: 1440, height: 875)
        let cgEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 302, pid: 600, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil)),
            (zOrder: 1, info: .init(windowID: 301, pid: 600, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil))
        ]

        // 1. AX スキャン順（index 1 が scanOrder=0 で手前、index 0 が scanOrder=1 で奥）が優先される
        let byScanOrder: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 1,
                lastActivatedAt: Date(timeIntervalSince1970: 1_700_000_000),
                preferredCGWindowID: nil
            ),
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                lastActivatedAt: Date(timeIntervalSince1970: 1_700_000_010),
                preferredCGWindowID: nil
            )
        ]
        let scanOrderMatches = WindowService.matchAXWindowsToCGWindows(
            byScanOrder,
            applicationName: "Google Chrome",
            cgEntries: cgEntries
        )
        #expect(scanOrderMatches[0]?.info.windowID == 301)
        #expect(scanOrderMatches[1]?.info.windowID == 302)

        // 2. AX スキャン順が未設定（nil）同士でも、MRU 降順で新しい index 1 が最小 zOrder(302) を確保する
        let byMRU: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: nil,
                lastActivatedAt: Date(timeIntervalSince1970: 1_700_000_000),
                preferredCGWindowID: nil
            ),
            .init(
                bounds: rect,
                title: "新しいタブ - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: nil,
                lastActivatedAt: Date(timeIntervalSince1970: 1_700_000_020),
                preferredCGWindowID: nil
            )
        ]
        let mruMatches = WindowService.matchAXWindowsToCGWindows(
            byMRU,
            applicationName: "Google Chrome",
            cgEntries: cgEntries
        )
        #expect(mruMatches[0]?.info.windowID == 301)
        #expect(mruMatches[1]?.info.windowID == 302)
    }

    /// タイトル一致する候補と未一致・無名候補が混在する場合に、タイトル一致候補が先に正しい CGWindow を確保し、
    /// 他候補の nonEmptyNamePriority 等によって奪われないこと、また別スペース履歴窓より現在スペース表示中窓が優先されることを検証する
    @Test("matchAXWindowsToCGWindows はタイトル一致候補を優先確保し別スペース同矩形履歴窓の奪取も防ぐ")
    func matchAXWindowsToCGWindowsPrioritizesTitleMatchAndProtectsActiveSpaceOverOffscreenHistory() {
        let rect = CGRect(x: 100, y: 100, width: 1200, height: 800)

        // 1. index 0（手前・タイトル未一致）と index 1（奥・タイトル一致）が混在し、
        //    CG 側が [無名 zOrder=0 (401), "Docs" zOrder=1 (402)] のとき、
        //    index 1 が "Docs" (402) を先に確保し、index 0 が残りの 401 を得る
        let mixedTitleCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 401, pid: 700, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "")),
            (zOrder: 1, info: .init(windowID: 402, pid: 700, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "Docs"))
        ]
        let mixedTitleAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "Loading... - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: nil
            ),
            .init(
                bounds: rect,
                title: "Docs - Google Chrome - Work",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 1,
                preferredCGWindowID: nil
            )
        ]
        let mixedTitleMatches = WindowService.matchAXWindowsToCGWindows(
            mixedTitleAXWindows,
            applicationName: "Google Chrome",
            cgEntries: mixedTitleCGEntries
        )
        #expect(mixedTitleMatches[1]?.info.windowID == 402)
        #expect(mixedTitleMatches[0]?.info.windowID == 401)

        // 2. 別スペース履歴窓（isPresentInLatestAXScan == false）が配列先頭かつ古い on-screen ID を持っていても、
        //    現在スペース表示中窓（isPresentInLatestAXScan == true）が優先して on-screen CGWindow を確保する
        let crossSpaceCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 501, pid: 800, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil)),
            (zOrder: 1, info: .init(windowID: 502, pid: 800, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: false, name: nil))
        ]
        let crossSpaceAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "Other Space",
                isMinimized: false,
                isPresentInLatestAXScan: false,
                latestAXScanOrderIndex: nil,
                preferredCGWindowID: 501
            ),
            .init(
                bounds: rect,
                title: "Current Space",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: nil
            )
        ]
        let crossSpaceMatches = WindowService.matchAXWindowsToCGWindows(
            crossSpaceAXWindows,
            applicationName: "Google Chrome",
            cgEntries: crossSpaceCGEntries
        )
        #expect(crossSpaceMatches[1]?.info.windowID == 501)
        #expect(crossSpaceMatches[0]?.info.windowID == 502)

        // 3. 過去に誤って逆転していた preferredCGWindowID があっても、タイトル一致が成立すれば第 1 段階で自動修復される
        let recoveryCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 602, pid: 900, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "Page B")),
            (zOrder: 1, info: .init(windowID: 601, pid: 900, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: "Page A"))
        ]
        let recoveryAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "Page A - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 1,
                preferredCGWindowID: 602
            ),
            .init(
                bounds: rect,
                title: "Page B - Google Chrome",
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: 601
            )
        ]
        let recoveryMatches = WindowService.matchAXWindowsToCGWindows(
            recoveryAXWindows,
            applicationName: "Google Chrome",
            cgEntries: recoveryCGEntries
        )
        #expect(recoveryMatches[0]?.info.windowID == 601)
        #expect(recoveryMatches[1]?.info.windowID == 602)

        // 4. 表示中ウィンドウの preferredCGWindowID がオフスクリーン CGWindow を指していても、
        //    第 2 段階でオフスクリーン ID に誤固定されず第 3 段階で on-screen CGWindow へ正しく再照合される
        let onscreenRebindCGEntries: [(zOrder: Int, info: WindowService.CGWindowMeta)] = [
            (zOrder: 0, info: .init(windowID: 701, pid: 950, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: false, name: nil)),
            (zOrder: 1, info: .init(windowID: 702, pid: 950, layer: 0, bounds: rect, alpha: 1.0, isOnscreen: true, name: nil))
        ]
        let onscreenRebindAXWindows: [WindowService.AXWindowMatchInput] = [
            .init(
                bounds: rect,
                title: "Active Window",
                isMinimized: false,
                isPresentInLatestAXScan: true,
                latestAXScanOrderIndex: 0,
                preferredCGWindowID: 701
            )
        ]
        let onscreenRebindMatches = WindowService.matchAXWindowsToCGWindows(
            onscreenRebindAXWindows,
            applicationName: "Google Chrome",
            cgEntries: onscreenRebindCGEntries
        )
        #expect(onscreenRebindMatches[0]?.info.windowID == 702)
    }
}
