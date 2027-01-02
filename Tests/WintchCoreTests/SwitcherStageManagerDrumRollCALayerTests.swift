import AppKit
import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI
import Testing
@testable import WintchCore

/// 通常スイッチャーのステージマネージャ型 Core Animation（`CALayer`）ドラムロール描画エンジンを検証するテストスイート
@Suite("ステージマネージャ型 Core Animation ドラムロールテスト")
struct SwitcherStageManagerDrumRollCALayerTests {
    /// テスト用の `WindowSearchResult` を生成するヘルパー
    /// - Parameters:
    ///   - id: ウィンドウ ID
    ///   - cgWindowID: CGWindow ID
    ///   - pid: プロセス ID
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    ///   - date: 最終アクティブ日時
    /// - Returns: 生成された `WindowSearchResult`
    private static func makeResult(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        appName: String,
        title: String,
        date: Date
    ) -> WindowSearchResult {
        WindowSearchResult(
            entry: WindowEntry(
                id: id,
                cgWindowID: cgWindowID,
                pid: pid,
                bundleIdentifier: "com.example.\(appName.lowercased())",
                applicationName: appName,
                windowTitle: title,
                isOnScreen: true,
                lastActivatedAt: date
            )
        )
    }

    /// テスト用の `StageManagerDrumRollRenderSnapshot` を生成するヘルパー
    @MainActor
    private static func makeSnapshot(
        results: [WindowSearchResult],
        selectedIndex: Int,
        selectionStepSequence: Int,
        direction: Int,
        startSlideOffset: CGFloat,
        transition: SwitcherStageManagerDrumRollTransition? = nil,
        position: StageManagerPosition = .left,
        isGrouped: Bool = false,
        closingWindowIDs: Set<String> = [],
        hoveredWindowID: String? = nil,
        isDarkMode: Bool = true,
        reduceMotion: Bool = false,
        thumbnails: [String: NSImage] = [:],
        icons: [Int32: NSImage] = [:],
        badges: [String: String] = [:]
    ) -> StageManagerDrumRollRenderSnapshot {
        let screenSize = CGSize(width: 1440, height: 900)
        let panelWidth = SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: screenSize.width)
        let maxViewportExtent: CGFloat = position.isHorizontal
            ? SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: screenSize.width)
            : SwitcherPanelLayout.maxStageManagerScrollHeight(
                availableScreenHeight: screenSize.height,
                hasSearchHeader: false,
                hasPermissionBanner: false
            )
        let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: results,
            selectedIndex: selectedIndex,
            isGrouped: isGrouped,
            maxViewportHeight: maxViewportExtent,
            position: position
        )
        return StageManagerDrumRollRenderSnapshot(
            position: position,
            panelWidth: panelWidth,
            layout: layout,
            selectedIndex: selectedIndex,
            selectionStepSequence: selectionStepSequence,
            lastSelectionStepDirection: direction,
            drumRollSlideStartOffsetY: startSlideOffset,
            drumRollTransition: transition,
            hoveredWindowID: hoveredWindowID,
            closingWindowIDs: closingWindowIDs,
            isCaptureActive: true,
            isDarkMode: isDarkMode,
            reduceMotion: reduceMotion,
            titleTruncationMode: .middle,
            language: .japanese,
            thumbnailsByWindowID: thumbnails,
            iconsByPID: icons,
            badgesByWindowID: badges,
            badgesBySectionID: [:]
        )
    }

    /// 折り返しカード・新規カード・継続移動カードのアニメーション開始座標が仕様通り解決されることを検証する
    @Test("resolveAnimationStartAxisOrigin が継続スライドと反対端折り返しを正確に判別する")
    func resolveAnimationStartAxisOriginHandlesWrapAroundAndContinuousSlide() {
        let step = SwitcherStageManagerLayout.defaultCardStepDistance

        // 次へ（+1、上方向スライド）で継続移動するカードは現在表示位置（target + step 付近）を引き継ぐこと
        let continuousForward = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
            isNewNode: false,
            isEnteringCard: false,
            presentedOrPreviousAxis: 300,
            targetAxis: 180,
            startSlideOffset: step,
            direction: 1
        )
        #expect(continuousForward == 300)

        // 次へ（+1）なのに前回位置が目標より上にある場合（上端から下端へ折り返したカード）は target + startSlideOffset となること
        let wrappedForward = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
            isNewNode: false,
            isEnteringCard: false,
            presentedOrPreviousAxis: 40,
            targetAxis: 320,
            startSlideOffset: step,
            direction: 1
        )
        #expect(wrappedForward == 320 + step)

        // 前へ（-1、下方向スライド）で下端から上端へ折り返したカードは target + startSlideOffset（負方向）となること
        let wrappedBackward = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
            isNewNode: false,
            isEnteringCard: false,
            presentedOrPreviousAxis: 360,
            targetAxis: 40,
            startSlideOffset: -step,
            direction: -1
        )
        #expect(wrappedBackward == 40 - step)

        // 個別登場カードおよび新規ノードは常に target + startSlideOffset から登場すること
        let entering = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
            isNewNode: false,
            isEnteringCard: true,
            presentedOrPreviousAxis: 250,
            targetAxis: 180,
            startSlideOffset: step,
            direction: 1
        )
        #expect(entering == 180 + step)
    }

    /// 3D 射影＋1.10 倍選択拡大キーフレームが開始・終了値と一致し、4 辺すべてで有効な変換行列を生成することを検証する
    @Test("StageManagerDrumRollCALayerGeometry が全 4 辺で 3D 射影キーフレームとスポットライト矩形を正確に算出する")
    func geometryComputesValid3DKeyframesAndSpotlightAcrossAllPositions() {
        let size = CGSize(width: 180, height: 104)
        for position in StageManagerPosition.allCases {
            let keyframes = StageManagerDrumRollCALayerGeometry.sampledCaptureTransformKeyframes(
                elementSize: size,
                startCenterOnAxis: 120,
                endCenterOnAxis: 240,
                viewportExtent: 480,
                rotationDegrees: 22,
                startScale: 1.0,
                endScale: SwitcherStageManagerCardVisualState.selectedScale,
                position: position
            )
            #expect(keyframes.count == StageManagerDrumRollCALayerGeometry.animationKeyframeSamples + 1)

            let expectedStart = StageManagerDrumRollCALayerGeometry.cardCaptureTransform3D(
                elementSize: size,
                elementCenterOnAxis: 120,
                viewportExtent: 480,
                rotationDegrees: 22,
                scale: 1.0,
                position: position
            )
            let expectedEnd = StageManagerDrumRollCALayerGeometry.cardCaptureTransform3D(
                elementSize: size,
                elementCenterOnAxis: 240,
                viewportExtent: 480,
                rotationDegrees: 22,
                scale: SwitcherStageManagerCardVisualState.selectedScale,
                position: position
            )
            #expect(abs(keyframes.first!.m11 - expectedStart.m11) < 1e-6)
            #expect(abs(keyframes.first!.m34 - expectedStart.m34) < 1e-6)
            #expect(abs(keyframes.last!.m11 - expectedEnd.m11) < 1e-6)
            #expect(abs(keyframes.last!.m34 - expectedEnd.m34) < 1e-6)

            let spotlight = SwitcherStageManagerSpotlightGeometry(centerY: 240, height: 114)
            let barRect = StageManagerDrumRollCALayerGeometry.spotlightBarFrame(
                spotlight: spotlight,
                panelWidth: 248,
                position: position
            )
            #expect(barRect.width > 0)
            #expect(barRect.height > 0)
        }
    }

    /// 候補移動時に `CALayer` ノードが破棄されず再利用され、単一ターン内で GPU アニメーションが即座に付与されることを検証する
    @Test("StageManagerDrumRollHostView が候補移動時に CALayer を再利用し単一ターンで GPU アニメーションを発行する")
    @MainActor
    func hostViewReusesLayersAndStartsGPUAnimationInSingleTurn() {
        let now = Date()
        let results = [
            Self.makeResult(id: "w1", cgWindowID: 1, pid: 10, appName: "Safari", title: "Alpha", date: now),
            Self.makeResult(id: "w2", cgWindowID: 2, pid: 20, appName: "Xcode", title: "Beta", date: now.addingTimeInterval(-1)),
            Self.makeResult(id: "w3", cgWindowID: 3, pid: 30, appName: "Terminal", title: "Gamma", date: now.addingTimeInterval(-2))
        ]
        let thumb = NSImage(size: CGSize(width: 320, height: 200))
        let icon = NSImage(size: CGSize(width: 32, height: 32))

        let hostView = StageManagerDrumRollHostView(frame: .zero)

        // 初期描画（静止状態）
        let initialSnapshot = Self.makeSnapshot(
            results: results,
            selectedIndex: 1,
            selectionStepSequence: 0,
            direction: 0,
            startSlideOffset: 0,
            thumbnails: ["w1": thumb, "w2": thumb, "w3": thumb],
            icons: [10: icon, 20: icon, 30: icon],
            badges: ["w2": "5"]
        )
        hostView.apply(snapshot: initialSnapshot)

        #expect(hostView.captureNodeCountForTesting == 3)
        #expect(hostView.overlayNodeCountForTesting == 3)
        #expect(hostView.hasActiveAnimationForTesting(windowID: "w1") == false)
        let w1IDBefore = hostView.captureNodeObjectIdentifierForTesting(windowID: "w1")
        let w2IDBefore = hostView.captureNodeObjectIdentifierForTesting(windowID: "w2")
        let w3IDBefore = hostView.captureNodeObjectIdentifierForTesting(windowID: "w3")

        // 次候補へ 1 ステップ移動（DispatchQueue.main.async を挟まず単一ターンで適用）
        let nextLayout = Self.makeSnapshot(
            results: results,
            selectedIndex: 2,
            selectionStepSequence: 1,
            direction: 1,
            startSlideOffset: SwitcherStageManagerLayout.defaultCardStepDistance
        ).layout
        let transition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: initialSnapshot.layout,
            nextLayout: nextLayout,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: nextLayout.forwardStepDistance
        )
        let stepSnapshot = Self.makeSnapshot(
            results: results,
            selectedIndex: 2,
            selectionStepSequence: 1,
            direction: 1,
            startSlideOffset: nextLayout.forwardStepDistance,
            transition: transition,
            thumbnails: ["w1": thumb, "w2": thumb, "w3": thumb],
            icons: [10: icon, 20: icon, 30: icon],
            badges: ["w2": "5"]
        )
        hostView.apply(snapshot: stepSnapshot)

        // 全カードの CALayer ノードが破棄されずそのまま再利用されていること
        #expect(hostView.captureNodeObjectIdentifierForTesting(windowID: "w1") == w1IDBefore)
        #expect(hostView.captureNodeObjectIdentifierForTesting(windowID: "w2") == w2IDBefore)
        #expect(hostView.captureNodeObjectIdentifierForTesting(windowID: "w3") == w3IDBefore)
        // 単一ターン内で GPU アニメーションが即座に付与されていること
        #expect(hostView.hasActiveAnimationForTesting(windowID: "w2") == true)
        #expect(hostView.hasActiveAnimationForTesting(windowID: "w3") == true)
        // 退場・個別登場カード用の単一合成ノードが生成されていること
        #expect(hostView.activeTransitionNodeCountForTesting >= 1)

        // クリーンアップで全レイヤー・遷移ノードが安全に解放されること
        hostView.cleanup()
        #expect(hostView.captureNodeCountForTesting == 0)
        #expect(hostView.overlayNodeCountForTesting == 0)
        #expect(hostView.activeTransitionNodeCountForTesting == 0)
    }

    /// 全 4 辺配置・グルーピング ON・終了スピナー・ホバー／クリック判定・クリーンアップが一貫して動作することを検証する
    @Test("全 4 辺配置・グルーピング・終了スピナー・ホバー・クリーンアップが正常に動作する")
    @MainActor
    func hostViewSupportsAllPositionsGroupingClosingSpinnerHoverAndCleanup() {
        let now = Date()
        let results = [
            Self.makeResult(id: "g1", cgWindowID: 101, pid: 100, appName: "Xcode", title: "Window A", date: now),
            Self.makeResult(id: "g2", cgWindowID: 102, pid: 100, appName: "Xcode", title: "Window B", date: now.addingTimeInterval(-1)),
            Self.makeResult(id: "s1", cgWindowID: 103, pid: 200, appName: "Safari", title: "Docs", date: now.addingTimeInterval(-2))
        ]

        let hostView = StageManagerDrumRollHostView(frame: CGRect(x: 0, y: 0, width: 248, height: 500))
        hostView.updateTrackingAreas()
        #expect(hostView.trackingAreaCountForTesting == 1)

        var hoveredEvents: [(String, Bool)] = []
        hostView.onHoverChanged = { id, hovering in
            hoveredEvents.append((id, hovering))
        }

        for position in StageManagerPosition.allCases {
            let snapshot = Self.makeSnapshot(
                results: results,
                selectedIndex: 0,
                selectionStepSequence: 0,
                direction: 0,
                startSlideOffset: 0,
                position: position,
                isGrouped: true,
                closingWindowIDs: ["g1"],
                isDarkMode: position == .left || position == .top
            )
            hostView.apply(snapshot: snapshot)

            #expect(hostView.captureNodeCountForTesting == 3)
            #expect(hostView.groupBackdropNodeCountForTesting == 1)
            #expect(hostView.activeClosingSpinnerCountForTesting == 1)
            #expect(hostView.hitTestCardCountForTesting == 3)
            #expect(hostView.intrinsicContentSize == snapshot.viewportSize)
        }

        // ホバー検知および離脱通知が正しく発火すること
        let lastSnapshot = Self.makeSnapshot(
            results: results,
            selectedIndex: 0,
            selectionStepSequence: 0,
            direction: 0,
            startSlideOffset: 0,
            position: .left,
            isGrouped: true,
            closingWindowIDs: []
        )
        hostView.apply(snapshot: lastSnapshot)
        #expect(hostView.activeClosingSpinnerCountForTesting == 0)

        let centerPoint = CGPoint(
            x: lastSnapshot.viewportSize.width / 2.0,
            y: lastSnapshot.viewportSize.height / 2.0
        )
        let hit = hostView.hitTestCardAtPointForTesting(centerPoint)
        #expect(hit != nil)
        hostView.simulateHoverForTesting(at: centerPoint)
        hostView.simulateHoverForTesting(at: nil)
        #expect(hoveredEvents.count == 2)
        #expect(hoveredEvents[0].1 == true)
        #expect(hoveredEvents[1].1 == false)

        // クリーンアップ後に全ノード・スピナー・トラッキングエリアが解放されること
        hostView.cleanup()
        #expect(hostView.captureNodeCountForTesting == 0)
        #expect(hostView.overlayNodeCountForTesting == 0)
        #expect(hostView.groupBackdropNodeCountForTesting == 0)
        #expect(hostView.activeClosingSpinnerCountForTesting == 0)
        #expect(hostView.trackingAreaCountForTesting == 0)
        #expect(hostView.hitTestCardCountForTesting == 0)
    }

    /// `StageManagerDrumRollHostView` の全 4 辺配置・選択／ホバー／非選択・グループ透過背面枠・Reduce Motion ON・独立遷移ノードで
    /// 奥行きフェード用 `CAGradientLayer` マスクが仕様通り適用され、前面 2D 層やドロップシャドウを損なわないことを検証する
    @Test("CALayer ドラムロールで全 4 辺・状態別・グループ背面枠・遷移ノードへ奥行きフェードマスクが正しく適用される")
    @MainActor
    func hostViewAppliesDepthFadeMaskToCardsGroupsAndTransitionsAcrossAllPositions() {
        let now = Date()
        let results = [
            Self.makeResult(id: "g1-a", cgWindowID: 201, pid: 300, appName: "Xcode", title: "Editor", date: now),
            Self.makeResult(id: "g1-b", cgWindowID: 202, pid: 300, appName: "Xcode", title: "Simulator", date: now.addingTimeInterval(-1)),
            Self.makeResult(id: "g2-a", cgWindowID: 203, pid: 400, appName: "Safari", title: "Docs", date: now.addingTimeInterval(-2)),
            Self.makeResult(id: "g2-b", cgWindowID: 204, pid: 400, appName: "Safari", title: "Search", date: now.addingTimeInterval(-3)),
            Self.makeResult(id: "s1", cgWindowID: 205, pid: 500, appName: "Terminal", title: "zsh", date: now.addingTimeInterval(-4))
        ]

        let hostView = StageManagerDrumRollHostView(frame: CGRect(x: 0, y: 0, width: 248, height: 600))
        defer { hostView.cleanup() }

        /// `CAGradientLayer` マスクが期待する奥行きフェードスタイルと一致するかを検証するヘルパー
        func assertMask(
            _ maskLayer: CAGradientLayer?,
            matches expected: SwitcherStageManagerDepthFadeStyle
        ) {
            guard let maskLayer else {
                Issue.record("奥行きフェード用の CAGradientLayer マスクが設定されていない")
                return
            }
            #expect(maskLayer.startPoint == expected.startPoint)
            #expect(maskLayer.endPoint == expected.endPoint)
            #expect(maskLayer.bounds.width > 0)
            #expect(maskLayer.bounds.height > 0)

            let locations = (maskLayer.locations ?? []).map(\.doubleValue)
            #expect(locations.count == expected.stops.count)
            for (actualLoc, expectedStop) in zip(locations, expected.stops) {
                #expect(abs(actualLoc - expectedStop.location) < 0.0001)
            }

            let cgColors = (maskLayer.colors as? [CGColor]) ?? []
            #expect(cgColors.count == expected.stops.count)
            for (actualColor, expectedStop) in zip(cgColors, expected.stops) {
                #expect(abs(Double(actualColor.alpha) - expectedStop.opacity) < 0.001)
            }
        }

        // 1. 全 4 辺配置・選択中／ホバー中／非選択・グループ背面枠（選択・非選択）・Reduce Motion ON を検証
        for position in StageManagerPosition.allCases {
            let snapshot = Self.makeSnapshot(
                results: results,
                selectedIndex: 0, // g1-a を選択（Xcode グループがハイライト）
                selectionStepSequence: 0,
                direction: 0,
                startSlideOffset: 0,
                position: position,
                isGrouped: true,
                closingWindowIDs: ["g1-a"],
                hoveredWindowID: "s1", // s1 をホバー
                reduceMotion: position == .right || position == .bottom
            )
            hostView.apply(snapshot: snapshot)

            // 選択中カード: 奥辺 0.85
            assertMask(
                hostView.captureDepthFadeMaskLayerForTesting(windowID: "g1-a"),
                matches: .resolveForCard(isSelected: true, isHovered: false, position: position)
            )
            // ホバー中カード: 奥辺 0.72
            assertMask(
                hostView.captureDepthFadeMaskLayerForTesting(windowID: "s1"),
                matches: .resolveForCard(isSelected: false, isHovered: true, position: position)
            )
            // 非選択カード: 奥辺 0.60
            assertMask(
                hostView.captureDepthFadeMaskLayerForTesting(windowID: "g2-a"),
                matches: .resolveForCard(isSelected: false, isHovered: false, position: position)
            )

            // 複数ウィンドウグループの透過背面枠（選択グループ 0.85、非選択グループ 0.60）
            for section in snapshot.layout.sections where section.isMultiWindowGroup {
                let isHighlighted = section.containsSelectedIndex(snapshot.selectedIndex)
                assertMask(
                    hostView.groupBackdropDepthFadeMaskLayerForTesting(groupID: section.id),
                    matches: .resolveForGroupBackdrop(isHighlighted: isHighlighted, position: position)
                )
            }

            // 前面 2D オーバーレイ層にはマスクが掛かっていないこと、ドロップシャドウと終了スピナーが維持されること
            for result in results {
                #expect(!hostView.overlayNodeHasMaskForTesting(windowID: result.entry.id))
                #expect(hostView.captureHasActiveShadowForTesting(windowID: result.entry.id))
            }
            #expect(hostView.activeClosingSpinnerCountForTesting == 1)
        }

        // 2. ドラムロール移動で生成される独立退場・登場合成ノードのキャプチャ層にも奥行きフェードマスクが適用されること
        let initialSnapshot = Self.makeSnapshot(
            results: results,
            selectedIndex: 0,
            selectionStepSequence: 0,
            direction: 0,
            startSlideOffset: 0,
            position: .left,
            isGrouped: false
        )
        hostView.apply(snapshot: initialSnapshot)

        let nextLayout = Self.makeSnapshot(
            results: results,
            selectedIndex: 1,
            selectionStepSequence: 1,
            direction: 1,
            startSlideOffset: SwitcherStageManagerLayout.defaultCardStepDistance,
            position: .left,
            isGrouped: false
        ).layout
        let transition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: initialSnapshot.layout,
            nextLayout: nextLayout,
            direction: 1,
            previousSlideOffset: 0,
            resolvedSlideOffset: nextLayout.forwardStepDistance
        )
        let stepSnapshot = Self.makeSnapshot(
            results: results,
            selectedIndex: 1,
            selectionStepSequence: 1,
            direction: 1,
            startSlideOffset: nextLayout.forwardStepDistance,
            transition: transition,
            position: .left,
            isGrouped: false
        )
        hostView.apply(snapshot: stepSnapshot)

        let transitionMasks = hostView.transitionCaptureDepthFadeMaskLayersForTesting
        #expect(!transitionMasks.isEmpty)
        for mask in transitionMasks {
            #expect(mask.startPoint == CGPoint(x: 0.0, y: 0.5))
            #expect(mask.endPoint == CGPoint(x: 1.0, y: 0.5))
            #expect((mask.colors as? [CGColor])?.count == 4)
        }
    }

    /// 退場カードの開始・目標座標解決ロジックが、直前の実表示位置を優先して他カード上へのワープを防止することを検証する
    @Test("resolveExitingCardAxisRange が直前の実表示位置から進行方向外側へ確実に押し出す")
    func resolveExitingCardAxisRangeUsesPreviousPresentedAxisAndPreventsWarp() {
        let step = SwitcherStageManagerLayout.defaultCardStepDistance

        // 1. 通常の前進（direction = +1）: 直前の先頭カード実位置からそのまま 1 ステップ外側へ退場する
        let normalForward = StageManagerDrumRollCALayerGeometry.resolveExitingCardAxisRange(
            previousPresentedAxis: 72,
            transitionTargetAxis: 72 - step,
            startSlideOffset: step,
            stepDistance: step,
            direction: 1
        )
        #expect(normalForward.start == 72)
        #expect(normalForward.target == 72 - step)

        // 2. 仮に過大なオフセット（2.5 倍相当）が渡されても、実位置が 72 なら必ず 72 から開始し中央側へワープしない
        let guardedForward = StageManagerDrumRollCALayerGeometry.resolveExitingCardAxisRange(
            previousPresentedAxis: 72,
            transitionTargetAxis: 72,
            startSlideOffset: step * 2.5,
            stepDistance: step,
            direction: 1
        )
        #expect(guardedForward.start == 72)
        #expect(guardedForward.target == 72 - step)

        // 3. 逆方向移動（direction = -1）: 直前の末尾カード実位置から末尾外側（正方向）へ最低 1 ステップ押し出す
        let guardedBackward = StageManagerDrumRollCALayerGeometry.resolveExitingCardAxisRange(
            previousPresentedAxis: 520,
            transitionTargetAxis: 520,
            startSlideOffset: -step * 2.5,
            stepDistance: step,
            direction: -1
        )
        #expect(guardedBackward.start == 520)
        #expect(guardedBackward.target == 520 + step)

        // 4. 直前ノードが存在しない場合（nil）は遷移モデルの目標座標＋開始オフセットへフォールバックする
        let fallback = StageManagerDrumRollCALayerGeometry.resolveExitingCardAxisRange(
            previousPresentedAxis: nil,
            transitionTargetAxis: -40,
            startSlideOffset: step,
            stepDistance: step,
            direction: 1
        )
        #expect(fallback.start == -40 + step)
        #expect(fallback.target == -40)
    }

    /// アニメーション時間（0.16s）経過後の連続移動でスライドオフセットが 2.5 倍へ誤累積せず、
    /// 静止後の逆方向切替・高速連打時の減衰・完了後自動クリーンアップが正しく機能することを検証する
    @Test("SwitcherViewModel のドラムロールスライド開始時刻が即時記録されオフセット誤累積と逆方向崩れが起きない")
    @MainActor
    func viewModelSlideOffsetDoesNotAccumulateAfterAnimationDurationAndHandlesReverse() async {
        final class MutableUptimeClock: @unchecked Sendable {
            var now: TimeInterval = 100.0
        }

        let clock = MutableUptimeClock()
        let baseDate = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "ant1", cgWindowID: 901, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "index.html", lastActivatedAt: baseDate),
            RawWindowCandidate(id: "ant2", cgWindowID: 902, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "package.json", lastActivatedAt: baseDate.addingTimeInterval(-1)),
            RawWindowCandidate(id: "ant3", cgWindowID: 903, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "keymap.keymap", lastActivatedAt: baseDate.addingTimeInterval(-2)),
            RawWindowCandidate(id: "chr1", cgWindowID: 904, pid: 200, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "Refactor", lastActivatedAt: baseDate.addingTimeInterval(-3)),
            RawWindowCandidate(id: "fnd1", cgWindowID: 905, pid: 300, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "ダウンロード", lastActivatedAt: baseDate.addingTimeInterval(-4))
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
            normalStageManagerPosition: .bottom,
            isNormalSwitcherGroupedByApp: true,
            isLauncherGroupedByApp: true,
            normalPanelPresentationDelay: .zero,
            uptimeProvider: { clock.now }
        )
        viewModel.updateAvailableScreenSize(CGSize(width: 1440, height: 900))
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

        let maxHorizontalWidth = SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: 1440)

        // 1. 0.20s（> 0.16s）間隔で 6 回連続 Tab 移動しても、毎回オフセットが 1 ステップ分のみで累積しないこと
        for _ in 0..<6 {
            clock.now += 0.20
            viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
            let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                windowResults: viewModel.displayedResults,
                selectedIndex: viewModel.selectedIndex,
                isGrouped: true,
                maxViewportHeight: maxHorizontalWidth,
                position: .bottom
            )
            #expect(abs(viewModel.drumRollSlideStartOffsetY - layout.forwardStepDistance) < 0.001)
            #expect(viewModel.drumRollTransition?.exitingEdge == .top)
            #expect(viewModel.drumRollTransition?.exitingCard != nil)
        }

        // 2. 静止後（0.20s 経過）に逆方向（Shift+Tab）へ切り替えても負の 1 ステップ分で正しく遷移が発火すること
        clock.now += 0.20
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        let reverseLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: viewModel.displayedResults,
            selectedIndex: viewModel.selectedIndex,
            isGrouped: true,
            maxViewportHeight: maxHorizontalWidth,
            position: .bottom
        )
        #expect(abs(viewModel.drumRollSlideStartOffsetY - (-reverseLayout.backwardStepDistance)) < 0.001)
        #expect(viewModel.drumRollTransition?.exitingEdge == .bottom)
        #expect(viewModel.drumRollTransition?.exitingCard != nil)

        // 3. 高速連打（0.05s 間隔）時は 100% 累積ではなく減衰後の残りオフセットのみが引き継がれること
        let firstReverseOffset = viewModel.drumRollSlideStartOffsetY
        clock.now += 0.05
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
        let secondReverseLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: viewModel.displayedResults,
            selectedIndex: viewModel.selectedIndex,
            isGrouped: true,
            maxViewportHeight: maxHorizontalWidth,
            position: .bottom
        )
        let expectedRemaining = SwitcherStageManagerLayout.estimatedRemainingDrumRollOffset(
            previousStartOffset: firstReverseOffset,
            elapsedTime: 0.05
        )
        let expectedCombined = max(
            min(expectedRemaining - secondReverseLayout.backwardStepDistance, secondReverseLayout.backwardStepDistance * SwitcherStageManagerLayout.drumRollMaxAccumulatedStepMultiplier),
            -secondReverseLayout.backwardStepDistance * SwitcherStageManagerLayout.drumRollMaxAccumulatedStepMultiplier
        )
        #expect(abs(viewModel.drumRollSlideStartOffsetY - expectedCombined) < 0.001)
        #expect(abs(viewModel.drumRollSlideStartOffsetY) < abs(firstReverseOffset) + secondReverseLayout.backwardStepDistance)

        // 4. アニメーション完了待機後は自動クリーンアップによりオフセットと遷移モデルがクリアされること
        try? await Task.sleep(for: .milliseconds(240))
        #expect(viewModel.drumRollSlideStartOffsetY == 0)
        #expect(viewModel.drumRollTransition == nil)
    }

    /// 動画再現構成（5 枚・グルーピング ON/OFF・全 4 辺配置）で複数回連続移動しても、
    /// `StageManagerDrumRollHostView` の退場カードが常に直前の端の実表示位置から外側へ退場し別カード上へワープしないことを検証する
    @Test("StageManagerDrumRollHostView が全 4 辺・グルーピング ON/OFF の連続切替で退場カードを端の実位置から押し出す")
    @MainActor
    func hostViewExitingCardStartsAtPreviousRealEdgePositionWithoutWarpingOverOtherCards() {
        final class MutableUptimeClock: @unchecked Sendable {
            var now: TimeInterval = 50.0
        }

        let baseDate = Date()
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            RawWindowCandidate(id: "ant1", cgWindowID: 911, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "index.html", lastActivatedAt: baseDate),
            RawWindowCandidate(id: "ant2", cgWindowID: 912, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "package.json", lastActivatedAt: baseDate.addingTimeInterval(-1)),
            RawWindowCandidate(id: "ant3", cgWindowID: 913, pid: 100, bundleIdentifier: "com.google.Antigravity", applicationName: "Antigravity", title: "keymap.keymap", lastActivatedAt: baseDate.addingTimeInterval(-2)),
            RawWindowCandidate(id: "chr1", cgWindowID: 914, pid: 200, bundleIdentifier: "com.google.Chrome", applicationName: "Chrome", title: "Refactor", lastActivatedAt: baseDate.addingTimeInterval(-3)),
            RawWindowCandidate(id: "fnd1", cgWindowID: 915, pid: 300, bundleIdentifier: "com.apple.finder", applicationName: "Finder", title: "ダウンロード", lastActivatedAt: baseDate.addingTimeInterval(-4))
        ]

        let screenSize = CGSize(width: 1440, height: 900)
        let panelWidth = SwitcherPanelLayout.stageManagerPanelWidth(availableScreenWidth: screenSize.width)

        for isGrouped in [true, false] {
            for position in StageManagerPosition.allCases {
                let clock = MutableUptimeClock()
                let viewModel = SwitcherViewModel(
                    windowService: windowService,
                    hotKeyMonitor: MockHotKeyMonitor(),
                    permissionService: MockAccessibilityPermissionService(),
                    iconProvider: MockIconProvider(),
                    screenRecordingPermissionService: MockScreenRecordingPermissionService(),
                    windowCaptureService: MockWindowCaptureService(),
                    normalDisplayStyle: .stageManager,
                    launcherDisplayStyle: .stageManager,
                    normalStageManagerPosition: position,
                    isNormalSwitcherGroupedByApp: isGrouped,
                    isLauncherGroupedByApp: isGrouped,
                    normalPanelPresentationDelay: .zero,
                    uptimeProvider: { clock.now }
                )
                viewModel.updateAvailableScreenSize(screenSize)
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))

                let hostView = StageManagerDrumRollHostView(frame: .zero)
                defer { hostView.cleanup() }

                let maxExtent: CGFloat = position.isHorizontal
                    ? SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(availableScreenWidth: screenSize.width)
                    : SwitcherPanelLayout.maxStageManagerScrollHeight(
                        availableScreenHeight: screenSize.height,
                        hasSearchHeader: false,
                        hasPermissionBanner: false
                    )

                func currentSnapshot() -> StageManagerDrumRollRenderSnapshot {
                    let layout = SwitcherStageManagerLayout.buildDrumRollLayout(
                        windowResults: viewModel.displayedResults,
                        selectedIndex: viewModel.selectedIndex,
                        isGrouped: isGrouped,
                        maxViewportHeight: maxExtent,
                        position: position
                    )
                    return StageManagerDrumRollRenderSnapshot(
                        position: position,
                        panelWidth: panelWidth,
                        layout: layout,
                        selectedIndex: viewModel.selectedIndex,
                        selectionStepSequence: viewModel.selectionStepSequence,
                        lastSelectionStepDirection: viewModel.lastSelectionStepDirection,
                        drumRollSlideStartOffsetY: viewModel.drumRollSlideStartOffsetY,
                        drumRollTransition: viewModel.drumRollTransition,
                        hoveredWindowID: nil,
                        closingWindowIDs: [],
                        isCaptureActive: true,
                        isDarkMode: true,
                        reduceMotion: false,
                        titleTruncationMode: .middle,
                        language: .japanese,
                        thumbnailsByWindowID: [:],
                        iconsByPID: [:],
                        badgesByWindowID: [:],
                        badgesBySectionID: [:]
                    )
                }

                // 初期表示を描画
                var previousSnapshot = currentSnapshot()
                hostView.apply(snapshot: previousSnapshot)

                // 6 ステップ連続で 0.20s 間隔移動（リング 1 周以上して Finder 退場を含む全カード退場を網羅）
                for _ in 0..<6 {
                    let expectedExitingAxis = previousSnapshot.layout.firstCardTopY
                    let expectedExitingWindowID = previousSnapshot.layout.sections.first?.items.first?.result.entry.id

                    clock.now += 0.20
                    viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
                    let nextSnapshot = currentSnapshot()
                    hostView.apply(snapshot: nextSnapshot)

                    if let expectedExitingAxis, let expectedExitingWindowID {
                        guard let range = hostView.latestExitingCardAnimationAxisRangeForTesting else {
                            Issue.record("退場カードアニメーション範囲が記録されていない (position=\(position), grouped=\(isGrouped))")
                            continue
                        }
                        #expect(range.windowID == expectedExitingWindowID)
                        // 退場カードの開始座標が直前の先頭端カード実位置に一致し、中央の別カード側へワープしないこと
                        #expect(abs(range.start - expectedExitingAxis) < 0.5)
                        // 退場カードの目標座標が開始位置より先頭外側（小さい値）へ向かっていること
                        #expect(range.target < range.start - 10)
                    }
                    previousSnapshot = nextSnapshot
                }

                // 静止後に逆方向へ 1 ステップ移動しても、末尾端の実位置から末尾外側（大きい値）へ退場すること
                let expectedBackwardExitingAxis = previousSnapshot.layout.lastCardTopY
                let expectedBackwardExitingWindowID = previousSnapshot.layout.sections.last?.items.last?.result.entry.id
                clock.now += 0.20
                viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: true))
                let backwardSnapshot = currentSnapshot()
                hostView.apply(snapshot: backwardSnapshot)

                if let expectedBackwardExitingAxis, let expectedBackwardExitingWindowID {
                    guard let range = hostView.latestExitingCardAnimationAxisRangeForTesting else {
                        Issue.record("逆方向移動時の退場カードアニメーション範囲が記録されていない (position=\(position), grouped=\(isGrouped))")
                        continue
                    }
                    #expect(range.windowID == expectedBackwardExitingWindowID)
                    #expect(abs(range.start - expectedBackwardExitingAxis) < 0.5)
                    #expect(range.target > range.start + 10)
                }
            }
        }
    }
}
