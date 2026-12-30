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
}
