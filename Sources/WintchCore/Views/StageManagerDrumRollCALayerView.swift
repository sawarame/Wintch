import AppKit
import CoreGraphics
import QuartzCore
import SwiftUI

/// Core Animation（`CALayer`）ベースのステージマネージャ型ドラムロール描画に渡す 1 フレーム分のイミュータブルスナップショット
internal struct StageManagerDrumRollRenderSnapshot {
    /// 現在のステージマネージャ配置位置（左／右／上／下）
    let position: StageManagerPosition
    /// 縦配置（左・右）時のパネル横幅（ポイント）
    let panelWidth: CGFloat
    /// 計算済みのドラムロールレイアウト（環状リングセクション・ビューポートサイズ・開始位置）
    let layout: SwitcherStageManagerDrumRollLayout
    /// 現在選択中の統一インデックス
    let selectedIndex: Int
    /// キー移動による選択ステップ単調増加カウンタ（増加時に単一ターン GPU アニメーションを起動）
    let selectionStepSequence: Int
    /// 直近のキー選択移動方向（次へ: +1、前へ: -1、初期表示・リセット直後: 0）
    let lastSelectionStepDirection: Int
    /// ViewModel が算出したドラムロール開始スライドオフセット（ポイント）
    let drumRollSlideStartOffsetY: CGFloat
    /// ドラムロール移動時の退場・登場遷移モデル（静止時は nil）
    let drumRollTransition: SwitcherStageManagerDrumRollTransition?
    /// 現在マウスホバー中のウィンドウ ID
    let hoveredWindowID: String?
    /// 現在クローズ／終了処理を実行中のウィンドウ ID 集合
    let closingWindowIDs: Set<String>
    /// 現在の表示モードでキャプチャ表示が有効かどうか
    let isCaptureActive: Bool
    /// ダークモードかどうか
    let isDarkMode: Bool
    /// OS の「視差効果を減らす」アクセシビリティ設定が有効かどうか
    let reduceMotion: Bool
    /// ウィンドウタイトルの省略位置設定
    let titleTruncationMode: WindowTitleTruncationMode
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage
    /// 対象ウィンドウ ID ごとのメモリ内キャプチャサムネイル画像
    let thumbnailsByWindowID: [String: NSImage]
    /// プロセス ID ごとのアプリアイコン画像
    let iconsByPID: [Int32: NSImage]
    /// ウィンドウ ID ごとの通知バッジ文字列
    let badgesByWindowID: [String: String]
    /// 複数ウィンドウグループセクション ID ごとの代表通知バッジ文字列
    let badgesBySectionID: [String: String]

    /// ビューポート全体の描画サイズ（縦配置は `panelWidth × viewportHeight`、横配置は `viewportHeight × horizontalStageBandHeight`）
    var viewportSize: CGSize {
        if position.isHorizontal {
            return CGSize(
                width: max(layout.viewportHeight, 1),
                height: SwitcherStageManagerLayout.horizontalStageBandHeight
            )
        }
        return CGSize(
            width: max(panelWidth, 1),
            height: max(layout.viewportHeight, 1)
        )
    }
}

/// Core Animation（`CALayer`）ドラムロールの各カード・グループ背面枠・3D 射影・キーフレームを算出する純粋ジオメトリ計算群
internal enum StageManagerDrumRollCALayerGeometry {
    /// 3D 射影・拡大縮小・フェードを GPU キーフレーム補間する際のサンプル区間数（`keyframeSamples + 1` 点を生成）
    static let animationKeyframeSamples: Int = 8

    /// 配置位置に応じた左パディング（縦配置用・ポイント）
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 左余白（ポイント）
    static func verticalLeadingPadding(for position: StageManagerPosition) -> CGFloat {
        position.isTrailingAligned
            ? SwitcherStageManagerLayout.scrollTrailingPadding
            : SwitcherStageManagerLayout.scrollLeadingPadding
    }

    /// 配置位置に応じた右パディング（縦配置用・ポイント）
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 右余白（ポイント）
    static func verticalTrailingPadding(for position: StageManagerPosition) -> CGFloat {
        position.isTrailingAligned
            ? SwitcherStageManagerLayout.scrollLeadingPadding
            : SwitcherStageManagerLayout.scrollTrailingPadding
    }

    /// 横配置（上・下）時のカード帯の上パディング（ポイント）
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 上余白（ポイント）
    static func horizontalBandTopPadding(for position: StageManagerPosition) -> CGFloat {
        position == .top
            ? SwitcherStageManagerLayout.scrollLeadingPadding
            : SwitcherStageManagerLayout.scrollTrailingPadding
    }

    /// 横配置（上・下）時のカード帯の下パディング（ポイント）
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 下余白（ポイント）
    static func horizontalBandBottomPadding(for position: StageManagerPosition) -> CGFloat {
        position == .top
            ? SwitcherStageManagerLayout.scrollTrailingPadding
            : SwitcherStageManagerLayout.scrollLeadingPadding
    }

    /// 指定カードスロットのビューポート上原点座標系におけるフレーム（矩形）を算出する
    /// - Parameters:
    ///   - axisOrigin: ビューポート先頭端（上端または左端）からのカード主軸開始座標（ポイント）
    ///   - isMultiWindowGroup: 複数ウィンドウグループに属するカードかどうか
    ///   - panelWidth: 縦配置時のパネル横幅（ポイント）
    ///   - position: ステージマネージャ配置位置
    /// - Returns: ビューポート座標系でのカードスロット矩形
    static func cardSlotFrame(
        axisOrigin: CGFloat,
        isMultiWindowGroup: Bool,
        panelWidth: CGFloat,
        position: StageManagerPosition
    ) -> CGRect {
        let groupInset: CGFloat = isMultiWindowGroup ? SwitcherStageManagerLayout.groupInnerPadding : 0
        if position.isHorizontal {
            let bandTop = horizontalBandTopPadding(for: position)
            let bandBottom = horizontalBandBottomPadding(for: position)
            let bandHeight = SwitcherStageManagerLayout.horizontalStageBandHeight
            let cardHeight = SwitcherStageManagerLayout.cardBodyHeight
            let edgeAlignInset = SwitcherStageManagerLayout.groupInnerPadding
            let originY: CGFloat
            if position == .top {
                originY = bandTop + edgeAlignInset
            } else {
                originY = bandHeight - bandBottom - edgeAlignInset - cardHeight
            }
            return CGRect(
                x: axisOrigin,
                y: originY,
                width: SwitcherStageManagerLayout.horizontalCardBodyWidth,
                height: cardHeight
            )
        } else {
            let leading = verticalLeadingPadding(for: position) + groupInset
            let trailing = verticalTrailingPadding(for: position) + groupInset
            let width = max(panelWidth - leading - trailing, 40)
            return CGRect(
                x: leading,
                y: axisOrigin,
                width: width,
                height: SwitcherStageManagerLayout.cardBodyHeight
            )
        }
    }

    /// 複数ウィンドウグループの透過背面枠のビューポート上原点座標系におけるフレームを算出する
    /// - Parameters:
    ///   - sectionFrame: `contentLayoutMetrics` で算出されたセクション主軸範囲
    ///   - contentTopOffset: ビューポート先頭端からセクション群先頭までのオフセット（ポイント）
    ///   - panelWidth: 縦配置時のパネル横幅（ポイント）
    ///   - position: ステージマネージャ配置位置
    /// - Returns: グループ透過背面枠の矩形
    static func groupBackdropFrame(
        sectionFrame: SwitcherStageManagerContentLayoutMetrics.SectionFrame,
        contentTopOffset: CGFloat,
        panelWidth: CGFloat,
        position: StageManagerPosition
    ) -> CGRect {
        if position.isHorizontal {
            let bandTop = horizontalBandTopPadding(for: position)
            let bandBottom = horizontalBandBottomPadding(for: position)
            let bandHeight = SwitcherStageManagerLayout.horizontalStageBandHeight
            let totalHeight = SwitcherStageManagerLayout.cardBodyHeight + SwitcherStageManagerLayout.groupInnerPadding * 2
            let originY: CGFloat = (position == .top)
                ? bandTop
                : (bandHeight - bandBottom - totalHeight)
            return CGRect(
                x: contentTopOffset + sectionFrame.minY,
                y: originY,
                width: sectionFrame.height,
                height: totalHeight
            )
        } else {
            let leading = verticalLeadingPadding(for: position)
            let trailing = verticalTrailingPadding(for: position)
            let width = max(panelWidth - leading - trailing, 40)
            return CGRect(
                x: leading,
                y: contentTopOffset + sectionFrame.minY,
                width: width,
                height: sectionFrame.height
            )
        }
    }

    /// カードスロット内におけるサムネイル（またはスケルトン）のローカル配置矩形を算出する
    /// - Parameters:
    ///   - cardSize: カードスロットのサイズ
    ///   - presentation: カード表示ロール（サムネイル左余白等）
    ///   - imageSize: 実サムネイル画像サイズ（未取得スケルトン時は nil）
    ///   - maxPreviewWidth: サムネイルが使用可能な最大横幅（ポイント）
    ///   - position: ステージマネージャ配置位置
    /// - Returns: カード左上原点基準のサムネイル配置矩形
    static func thumbnailFrameInCard(
        cardSize: CGSize,
        presentation: SwitcherStageManagerCardPresentation,
        imageSize: CGSize?,
        maxPreviewWidth: CGFloat,
        position: StageManagerPosition
    ) -> CGRect {
        let previewHeight = SwitcherStageManagerLayout.previewHeight
        let leadingPad = position.isTrailingAligned ? 0 : presentation.thumbnailLeadingPadding
        let trailingPad = position.isTrailingAligned ? presentation.thumbnailLeadingPadding : 0
        let availableWidth = max(cardSize.width - leadingPad - trailingPad, 24)
        let targetMaxWidth = min(availableWidth, maxPreviewWidth)

        let drawSize: CGSize
        if let imageSize, imageSize.width > 0, imageSize.height > 0 {
            drawSize = SwitcherStageManagerLayout.fittedThumbnailSize(
                imageSize: imageSize,
                maxWidth: targetMaxWidth,
                maxHeight: previewHeight
            )
        } else {
            drawSize = CGSize(width: targetMaxWidth, height: previewHeight)
        }

        let originX: CGFloat
        let originY: CGFloat
        switch position {
        case .left:
            originX = leadingPad
            originY = previewHeight - drawSize.height
        case .right:
            originX = cardSize.width - trailingPad - drawSize.width
            originY = previewHeight - drawSize.height
        case .top:
            originX = leadingPad + (availableWidth - drawSize.width) / 2.0
            originY = 0
        case .bottom:
            originX = leadingPad + (availableWidth - drawSize.width) / 2.0
            originY = previewHeight - drawSize.height
        }
        return CGRect(origin: CGPoint(x: originX, y: originY), size: drawSize)
    }

    /// 画面端辺基準の選択拡大（`scale`）と共通消失点 3D 射影変換を合成した `CATransform3D`（`anchorPoint = (0, 0)` 用）を算出する
    /// - Parameters:
    ///   - elementSize: 変換対象要素（サムネイルまたはグループ枠）のローカルサイズ
    ///   - elementCenterOnAxis: ビューポート先頭端基準の要素主軸中心座標（左右配置は Y、上下配置は X）
    ///   - viewportExtent: ビューポートの主軸基準サイズ
    ///   - rotationDegrees: 3D 回転角度の大きさ（度）
    ///   - scale: 画面端辺アンカーの拡大率（非選択 `1.0`、選択中 `1.10`）
    ///   - position: ステージマネージャ配置位置
    ///   - rotationAxisInset: 要素端から共通回転軸までの内側インセット（サムネイル `0`、グループ枠 `groupInnerPadding`）
    /// - Returns: `anchorPoint = (0, 0)` の `CALayer.transform` へ直接適用可能な 3D 射影変換行列
    static func cardCaptureTransform3D(
        elementSize: CGSize,
        elementCenterOnAxis: CGFloat,
        viewportExtent: CGFloat,
        rotationDegrees: Double,
        scale: CGFloat,
        position: StageManagerPosition,
        rotationAxisInset: CGFloat = 0
    ) -> CATransform3D {
        let perspective = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: elementSize,
            elementCenterOnAxis: elementCenterOnAxis,
            viewportExtent: viewportExtent,
            rotationDegrees: rotationDegrees,
            position: position,
            rotationAxisInset: rotationAxisInset
        )
        guard abs(scale - 1.0) > 0.0001 else {
            return perspective
        }

        let anchor: CGPoint
        switch position {
        case .left:
            anchor = CGPoint(x: 0, y: elementSize.height / 2.0)
        case .right:
            anchor = CGPoint(x: elementSize.width, y: elementSize.height / 2.0)
        case .top:
            anchor = CGPoint(x: elementSize.width / 2.0, y: 0)
        case .bottom:
            anchor = CGPoint(x: elementSize.width / 2.0, y: elementSize.height)
        }
        let moveToAnchor = CATransform3DMakeTranslation(-anchor.x, -anchor.y, 0)
        let scaleMatrix = CATransform3DMakeScale(scale, scale, 1.0)
        let moveBack = CATransform3DMakeTranslation(anchor.x, anchor.y, 0)
        let scaleAroundAnchor = CATransform3DConcat(CATransform3DConcat(moveToAnchor, scaleMatrix), moveBack)
        // SwiftUI と同じく、ローカル拡大の後に 3D 射影を適用する
        return CATransform3DConcat(scaleAroundAnchor, perspective)
    }

    /// 端カード縮小ロール用の画面端辺アンカー拡大縮小行列（`anchorPoint = (0, 0)` 用）を算出する
    /// - Parameters:
    ///   - containerSize: カードスロットのサイズ
    ///   - scale: 端縮小スケール（`0.93`〜`1.0`）
    ///   - position: ステージマネージャ配置位置
    /// - Returns: 画面端辺アンカーの `CATransform3D`
    static func edgeRollScaleTransform(
        containerSize: CGSize,
        scale: CGFloat,
        position: StageManagerPosition
    ) -> CATransform3D {
        guard abs(scale - 1.0) > 0.0001 else {
            return CATransform3DIdentity
        }
        let anchor: CGPoint
        switch position {
        case .left:
            anchor = CGPoint(x: 0, y: containerSize.height / 2.0)
        case .right:
            anchor = CGPoint(x: containerSize.width, y: containerSize.height / 2.0)
        case .top:
            anchor = CGPoint(x: containerSize.width / 2.0, y: 0)
        case .bottom:
            anchor = CGPoint(x: containerSize.width / 2.0, y: containerSize.height)
        }
        let moveToAnchor = CATransform3DMakeTranslation(-anchor.x, -anchor.y, 0)
        let scaleMatrix = CATransform3DMakeScale(scale, scale, 1.0)
        let moveBack = CATransform3DMakeTranslation(anchor.x, anchor.y, 0)
        return CATransform3DConcat(CATransform3DConcat(moveToAnchor, scaleMatrix), moveBack)
    }

    /// 開始位置・開始スケールから目標位置・目標スケールまでの 3D 射影変換キーフレーム配列を生成する
    /// 複数サンプルを事前算出して `CAKeyframeAnimation` へ渡すことで、Core Animation の行列分解誤差を防ぎつつ
    /// GPU 単独でスライド移動と 1 点透視パース角度を完全に同期補間する
    /// - Parameters:
    ///   - elementSize: 要素のローカルサイズ
    ///   - startCenterOnAxis: 開始時のビューポート先頭端基準主軸中心座標
    ///   - endCenterOnAxis: 目標時のビューポート先頭端基準主軸中心座標
    ///   - viewportExtent: ビューポートの主軸基準サイズ
    ///   - rotationDegrees: 3D 回転角度の大きさ（度）
    ///   - startScale: 開始時の拡大率
    ///   - endScale: 目標時の拡大率
    ///   - position: ステージマネージャ配置位置
    ///   - rotationAxisInset: 回転軸の内側インセット
    ///   - samples: 分割サンプル数（既定値 `animationKeyframeSamples`）
    /// - Returns: `[CATransform3D]` キーフレーム配列
    static func sampledCaptureTransformKeyframes(
        elementSize: CGSize,
        startCenterOnAxis: CGFloat,
        endCenterOnAxis: CGFloat,
        viewportExtent: CGFloat,
        rotationDegrees: Double,
        startScale: CGFloat,
        endScale: CGFloat,
        position: StageManagerPosition,
        rotationAxisInset: CGFloat = 0,
        samples: Int = animationKeyframeSamples
    ) -> [CATransform3D] {
        let count = max(samples, 2)
        var values: [CATransform3D] = []
        values.reserveCapacity(count + 1)
        for step in 0...count {
            let t = CGFloat(step) / CGFloat(count)
            let center = startCenterOnAxis + (endCenterOnAxis - startCenterOnAxis) * t
            let scale = startScale + (endScale - startScale) * t
            values.append(
                cardCaptureTransform3D(
                    elementSize: elementSize,
                    elementCenterOnAxis: center,
                    viewportExtent: viewportExtent,
                    rotationDegrees: rotationDegrees,
                    scale: scale,
                    position: position,
                    rotationAxisInset: rotationAxisInset
                )
            )
        }
        return values
    }

    /// 端遷移エフェクトの対称 S 字不透明度キーフレーム配列を生成する
    /// - Parameters:
    ///   - effect: 対象カードへ適用する端遷移エフェクト
    ///   - samples: 分割サンプル数（既定値 `animationKeyframeSamples`）
    /// - Returns: `[Double]` 不透明度キーフレーム配列
    static func sampledEdgeOpacityKeyframes(
        effect: SwitcherStageManagerDrumRollCardEdgeEffect,
        samples: Int = animationKeyframeSamples
    ) -> [Double] {
        let count = max(samples, 2)
        var values: [Double] = []
        values.reserveCapacity(count + 1)
        for step in 0...count {
            let progress = Double(step) / Double(count)
            values.append(
                SwitcherStageManagerLayout.drumRollCardOpacity(
                    role: effect.role,
                    progress: progress,
                    usesOpacityFade: effect.usesOpacityFade
                )
            )
        }
        return values
    }

    /// 端遷移エフェクトの画面端辺アンカー縮小キーフレーム配列を生成する
    /// - Parameters:
    ///   - containerSize: カードスロットのサイズ
    ///   - effect: 対象カードへ適用する端遷移エフェクト
    ///   - reduceMotion: 視差効果軽減設定が有効かどうか
    ///   - position: ステージマネージャ配置位置
    ///   - samples: 分割サンプル数（既定値 `animationKeyframeSamples`）
    /// - Returns: `[CATransform3D]` 端縮小キーフレーム配列
    static func sampledEdgeScaleKeyframes(
        containerSize: CGSize,
        effect: SwitcherStageManagerDrumRollCardEdgeEffect,
        reduceMotion: Bool,
        position: StageManagerPosition,
        samples: Int = animationKeyframeSamples
    ) -> [CATransform3D] {
        let count = max(samples, 2)
        var values: [CATransform3D] = []
        values.reserveCapacity(count + 1)
        for step in 0...count {
            let progress = Double(step) / Double(count)
            let scale = SwitcherStageManagerLayout.drumRollCardScale(
                role: effect.role,
                progress: progress,
                intensity: effect.scaleIntensity,
                reduceMotion: reduceMotion
            )
            values.append(
                edgeRollScaleTransform(
                    containerSize: containerSize,
                    scale: scale,
                    position: position
                )
            )
        }
        return values
    }

    /// 候補移動時に各ノード（カード・グループ背面枠・アイコン）のアニメーション開始主軸座標を解決する
    /// 継続スライドするノードは `presentation()` 由来の現在表示位置を引き継ぎ、
    /// 新規ノード・個別登場ノード・リングの反対端へ折り返したノードは `targetAxis + startSlideOffset` を起点として
    /// 画面全体を逆走ワープするのを防ぐ
    /// - Parameters:
    ///   - isNewNode: 今回のステップで新たにプールへ追加されたノードかどうか
    ///   - isEnteringCard: 遷移モデルで登場カードとして指定されているかどうか
    ///   - presentedOrPreviousAxis: `presentation()` または前回モデル層から得た現在主軸座標
    ///   - targetAxis: 今回の目標主軸座標
    ///   - startSlideOffset: ViewModel が算出した開始スライドオフセット（次へ: 正、前へ: 負）
    ///   - direction: 移動方向（次へ: +1、前へ: -1、静止: 0）
    /// - Returns: GPU アニメーションの開始主軸座標
    static func resolveAnimationStartAxisOrigin(
        isNewNode: Bool,
        isEnteringCard: Bool,
        presentedOrPreviousAxis: CGFloat,
        targetAxis: CGFloat,
        startSlideOffset: CGFloat,
        direction: Int
    ) -> CGFloat {
        let wrappedFromOppositeEdge: Bool
        if direction > 0 {
            wrappedFromOppositeEdge = presentedOrPreviousAxis < targetAxis - 1.0
        } else if direction < 0 {
            wrappedFromOppositeEdge = presentedOrPreviousAxis > targetAxis + 1.0
        } else {
            wrappedFromOppositeEdge = false
        }

        if isNewNode || isEnteringCard || wrappedFromOppositeEdge {
            return targetAxis + startSlideOffset
        }
        return presentedOrPreviousAxis
    }

    /// ドラムロール退場カードのアニメーション開始・目標主軸座標を解決する
    /// 直前まで画面上に存在していた実レイヤーの主軸座標（`previousPresentedAxis`）が取得できる場合は、
    /// それを開始位置として優先利用し、他カード上へワープ出現して横切る現象を構造的に防止する
    /// - Parameters:
    ///   - previousPresentedAxis: 直前のステップで実表示されていた退場対象ノードの主軸座標（未存在時は nil）
    ///   - transitionTargetAxis: `SwitcherStageManagerDrumRollTransition.exitingCardTargetY` の算出目標座標
    ///   - startSlideOffset: 現在ステップの開始スライドオフセット（次へ: 正、前へ: 負）
    ///   - stepDistance: 現在レイアウトにおける 1 ステップの基準移動距離（正値）
    ///   - direction: 移動方向（次へ: +1、前へ: -1）
    /// - Returns: 退場アニメーションの開始主軸座標および目標主軸座標のタプル
    static func resolveExitingCardAxisRange(
        previousPresentedAxis: CGFloat?,
        transitionTargetAxis: CGFloat,
        startSlideOffset: CGFloat,
        stepDistance: CGFloat,
        direction: Int
    ) -> (start: CGFloat, target: CGFloat) {
        guard let previousPresentedAxis, previousPresentedAxis.isFinite else {
            return (
                start: transitionTargetAxis + startSlideOffset,
                target: transitionTargetAxis
            )
        }

        let safeStep = max(abs(stepDistance), 1)
        let targetAxis: CGFloat
        if direction > 0 {
            // 次へ移動（先頭端へ押し出し）時は必ず実表示位置から先頭外側方向へ最低 1 ステップ押し出す
            targetAxis = min(transitionTargetAxis, previousPresentedAxis - safeStep)
        } else if direction < 0 {
            // 前へ移動（末尾端へ押し出し）時は必ず実表示位置から末尾外側方向へ最低 1 ステップ押し出す
            targetAxis = max(transitionTargetAxis, previousPresentedAxis + safeStep)
        } else {
            targetAxis = transitionTargetAxis
        }
        return (start: previousPresentedAxis, target: targetAxis)
    }

    /// スポットライトアクセントバーの描画矩形を算出する
    /// - Parameters:
    ///   - spotlight: 計算済みのスポットライトジオメトリ
    ///   - panelWidth: 縦配置時のパネル横幅（ポイント）
    ///   - position: ステージマネージャ配置位置
    /// - Returns: アクセントバーの矩形
    static func spotlightBarFrame(
        spotlight: SwitcherStageManagerSpotlightGeometry,
        panelWidth: CGFloat,
        position: StageManagerPosition
    ) -> CGRect {
        let barThickness = SwitcherStageManagerLayout.spotlightAccentBarWidth
        let leadingInset = SwitcherStageManagerLayout.spotlightAccentBarLeadingInset
        let axisInset = SwitcherStageManagerLayout.spotlightAccentBarVerticalInset
        let barLength = max(spotlight.height - axisInset * 2, 4)

        switch position {
        case .left:
            return CGRect(
                x: leadingInset,
                y: spotlight.topY + axisInset,
                width: barThickness,
                height: barLength
            )
        case .right:
            return CGRect(
                x: panelWidth - leadingInset - barThickness,
                y: spotlight.topY + axisInset,
                width: barThickness,
                height: barLength
            )
        case .top:
            return CGRect(
                x: spotlight.topY + axisInset,
                y: leadingInset,
                width: barLength,
                height: barThickness
            )
        case .bottom:
            return CGRect(
                x: spotlight.topY + axisInset,
                y: SwitcherStageManagerLayout.horizontalStageBandHeight - leadingInset - barThickness,
                width: barLength,
                height: barThickness
            )
        }
    }
}

/// タイトルカプセル・通知バッジ・スケルトン・アイコンフォールバックを Retina オフスクリーン `CGImage` として生成・キャッシュするレンダラー
@MainActor
private final class StageManagerDrumRollAssetCache {
    /// タイトルカプセルのキャッシュキー
    private struct TitlePillKey: Hashable {
        let title: String
        let isSelected: Bool
        let truncationMode: WindowTitleTruncationMode
        let maxWidthBucket: Int
        let scaleBucket: Int
        let accentRGBA: UInt32
    }

    /// 通知バッジのキャッシュキー
    private struct BadgeKey: Hashable {
        let label: String
        let scaleBucket: Int
    }

    /// スケルトンスクリーンのキャッシュキー
    private struct SkeletonKey: Hashable {
        let widthBucket: Int
        let heightBucket: Int
        let isDarkMode: Bool
        let isSelected: Bool
        let scaleBucket: Int
    }

    /// フォールバックアイコンのキャッシュキー
    private struct FallbackIconKey: Hashable {
        let isDarkMode: Bool
        let scaleBucket: Int
    }

    /// タイトルカプセル画像のキャッシュ（サイズ上限付き）
    private var titlePillCache: [TitlePillKey: (image: CGImage, size: CGSize)] = [:]
    /// 通知バッジ画像のキャッシュ
    private var badgeCache: [BadgeKey: (image: CGImage, size: CGSize)] = [:]
    /// スケルトンスクリーン画像のキャッシュ
    private var skeletonCache: [SkeletonKey: CGImage] = [:]
    /// フォールバックアプリアイコン画像のキャッシュ
    private var fallbackIconCache: [FallbackIconKey: CGImage] = [:]

    /// キャッシュ肥大防止のための最大保持件数
    private let maxTitlePillCacheCount = 96

    /// キャッシュをすべて解放する
    func clear() {
        titlePillCache.removeAll()
        badgeCache.removeAll()
        skeletonCache.removeAll()
        fallbackIconCache.removeAll()
    }

    /// 現在のシステムアクセントカラーを RGBA 32bit 値として識別子化する（外観やアクセント設定変更への自動追従用）
    private static func currentAccentRGBA() -> UInt32 {
        guard let rgb = NSColor.controlAccentColor.usingColorSpace(.sRGB) else { return 0 }
        let r = UInt32(max(min(rgb.redComponent * 255.0, 255), 0))
        let g = UInt32(max(min(rgb.greenComponent * 255.0, 255), 0))
        let b = UInt32(max(min(rgb.blueComponent * 255.0, 255), 0))
        let a = UInt32(max(min(rgb.alphaComponent * 255.0, 255), 0))
        return (r << 24) | (g << 16) | (b << 8) | a
    }

    /// Retina スケールでオフスクリーン描画を行い、`CGImage` を生成するヘルパー
    /// - Parameters:
    ///   - pointSize: 論理ポイントサイズ
    ///   - scale: バッキングスケール（例: 2.0）
    ///   - draw: 上原点（flipped）の `NSGraphicsContext` / `CGContext` へ描画するクロージャ
    /// - Returns: 生成された `CGImage`（サイズ不正時は nil）
    private static func renderRetinaCGImage(
        pointSize: CGSize,
        scale: CGFloat,
        draw: (CGContext) -> Void
    ) -> CGImage? {
        let safeScale = max(scale.isFinite ? scale : 2.0, 1.0)
        let pixelWidth = max(Int((pointSize.width * safeScale).rounded(.up)), 1)
        let pixelHeight = max(Int((pointSize.height * safeScale).rounded(.up)), 1)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let cgContext = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        cgContext.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        // 上原点座標系へ反転し、ポイント座標で描画できるようにスケールする
        cgContext.translateBy(x: 0, y: CGFloat(pixelHeight))
        cgContext.scaleBy(x: safeScale, y: -safeScale)

        let previousContext = NSGraphicsContext.current
        let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
        NSGraphicsContext.current = nsContext
        defer { NSGraphicsContext.current = previousContext }

        draw(cgContext)
        return cgContext.makeImage()
    }

    /// コンパクトなタイトルカプセル画像をキャッシュ参照または新規生成して返す
    /// - Parameters:
    ///   - title: 表示タイトル文字列
    ///   - isSelected: 選択状態かどうか
    ///   - truncationMode: タイトル省略位置モード
    ///   - maxWidth: 許容される最大横幅（ポイント）
    ///   - scale: バッキングスケール
    /// - Returns: 描画済み `CGImage` と論理ポイントサイズの組
    func titlePillImage(
        title: String,
        isSelected: Bool,
        truncationMode: WindowTitleTruncationMode,
        maxWidth: CGFloat,
        scale: CGFloat
    ) -> (image: CGImage, size: CGSize)? {
        let clampedMaxWidth = max(maxWidth.rounded(.down), 24)
        let key = TitlePillKey(
            title: title,
            isSelected: isSelected,
            truncationMode: truncationMode,
            maxWidthBucket: Int(clampedMaxWidth),
            scaleBucket: Int((scale * 10).rounded()),
            accentRGBA: isSelected ? Self.currentAccentRGBA() : 0
        )
        if let cached = titlePillCache[key] {
            return cached
        }
        if titlePillCache.count >= maxTitlePillCacheCount {
            titlePillCache.removeAll(keepingCapacity: true)
        }

        let font = NSFont.systemFont(ofSize: 10, weight: isSelected ? .semibold : .medium)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = truncationMode == .middle ? .byTruncatingMiddle : .byTruncatingTail
        paragraphStyle.alignment = .left
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraphStyle
        ]
        let attributed = NSAttributedString(string: title, attributes: attributes)

        let horizontalPad: CGFloat = 6.0
        let verticalPad: CGFloat = 2.5
        let maxTextWidth = max(clampedMaxWidth - horizontalPad * 2, 12)
        let measured = attributed.boundingRect(
            with: CGSize(width: maxTextWidth, height: 20),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
        let textWidth = min(ceil(measured.width), maxTextWidth)
        let textHeight = ceil(font.ascender - font.descender + font.leading)
        let pillWidth = min(textWidth + horizontalPad * 2, clampedMaxWidth)
        let pillHeight = max(ceil(textHeight + verticalPad * 2), 17)
        let pillSize = CGSize(width: pillWidth, height: pillHeight)

        guard let image = Self.renderRetinaCGImage(pointSize: pillSize, scale: scale, draw: { ctx in
            let rect = CGRect(origin: .zero, size: pillSize)
            let radius = pillHeight / 2.0
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            let fillColor: NSColor = isSelected
                ? NSColor.controlAccentColor.withAlphaComponent(0.92)
                : NSColor.black.withAlphaComponent(0.68)
            ctx.addPath(path)
            ctx.setFillColor(fillColor.cgColor)
            ctx.fillPath()

            let borderRect = rect.insetBy(dx: 0.375, dy: 0.375)
            let borderPath = CGPath(
                roundedRect: borderRect,
                cornerWidth: max(radius - 0.375, 0),
                cornerHeight: max(radius - 0.375, 0),
                transform: nil
            )
            ctx.addPath(borderPath)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(isSelected ? 0.45 : 0.18).cgColor)
            ctx.setLineWidth(0.75)
            ctx.strokePath()

            let textRect = CGRect(
                x: horizontalPad,
                y: (pillHeight - textHeight) / 2.0,
                width: pillWidth - horizontalPad * 2,
                height: textHeight
            )
            attributed.draw(
                with: textRect,
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            )
        }) else {
            return nil
        }

        let entry = (image: image, size: pillSize)
        titlePillCache[key] = entry
        return entry
    }

    /// 通知バッジ（`.compactInline` 相当）画像をキャッシュ参照または新規生成して返す
    /// - Parameters:
    ///   - label: 通知バッジ文字列
    ///   - scale: バッキングスケール
    /// - Returns: 描画済み `CGImage` と論理ポイントサイズの組
    func badgeImage(label: String, scale: CGFloat) -> (image: CGImage, size: CGSize)? {
        let key = BadgeKey(label: label, scaleBucket: Int((scale * 10).rounded()))
        if let cached = badgeCache[key] {
            return cached
        }

        let style = NotificationBadgeStyle.compactInline
        let font = NSFont.monospacedDigitSystemFont(ofSize: style.fontSize, weight: .semibold)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byTruncatingTail
        paragraphStyle.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraphStyle
        ]
        let attributed = NSAttributedString(string: label, attributes: attributes)
        let maxTextWidth = max(style.maxWidth - style.horizontalPadding * 2, 6)
        let measured = attributed.boundingRect(
            with: CGSize(width: maxTextWidth, height: style.height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
        let width = min(max(ceil(measured.width) + style.horizontalPadding * 2, style.minWidth), style.maxWidth)
        let size = CGSize(width: width, height: style.height)

        guard let image = Self.renderRetinaCGImage(pointSize: size, scale: scale, draw: { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let radius = size.height / 2.0
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.systemRed.cgColor)
            ctx.fillPath()

            let borderRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let borderPath = CGPath(
                roundedRect: borderRect,
                cornerWidth: max(radius - 0.5, 0),
                cornerHeight: max(radius - 0.5, 0),
                transform: nil
            )
            ctx.addPath(borderPath)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(1.0)
            ctx.strokePath()

            let textHeight = ceil(font.ascender - font.descender)
            let textRect = CGRect(
                x: style.horizontalPadding,
                y: (size.height - textHeight) / 2.0,
                width: size.width - style.horizontalPadding * 2,
                height: textHeight
            )
            attributed.draw(
                with: textRect,
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            )
        }) else {
            return nil
        }

        let entry = (image: image, size: size)
        badgeCache[key] = entry
        return entry
    }

    /// キャプチャ未取得・権限未許可時の静止型 macOS ウィンドウ風スケルトン画像を生成・キャッシュして返す
    /// - Parameters:
    ///   - size: 描画サイズ（ポイント）
    ///   - isDarkMode: ダーク外観かどうか
    ///   - isSelected: 選択状態かどうか
    ///   - scale: バッキングスケール
    /// - Returns: 描画済み `CGImage`
    func skeletonImage(
        size: CGSize,
        isDarkMode: Bool,
        isSelected: Bool,
        scale: CGFloat
    ) -> CGImage? {
        let safeW = max(size.width.rounded(), 24)
        let safeH = max(size.height.rounded(), 24)
        let key = SkeletonKey(
            widthBucket: Int(safeW),
            heightBucket: Int(safeH),
            isDarkMode: isDarkMode,
            isSelected: isSelected,
            scaleBucket: Int((scale * 10).rounded())
        )
        if let cached = skeletonCache[key] {
            return cached
        }

        let palette = WindowCaptureSkeletonPalette.resolve(
            colorScheme: isDarkMode ? .dark : .light,
            surface: .stageManager,
            isOnSelectedBackground: isSelected
        )
        let targetSize = CGSize(width: safeW, height: safeH)

        guard let image = Self.renderRetinaCGImage(pointSize: targetSize, scale: scale, draw: { ctx in
            // 1. ベースキャンバス背景
            ctx.setFillColor(CGColor(gray: palette.canvasWhite, alpha: palette.canvasOpacity))
            ctx.fill(CGRect(origin: .zero, size: targetSize))

            // 2. 上部タイトルバー
            let titleBarHeight: CGFloat = 17
            ctx.setFillColor(CGColor(gray: palette.titleBarWhite, alpha: palette.titleBarOpacity))
            ctx.fill(CGRect(x: 0, y: 0, width: safeW, height: titleBarHeight))

            // 信号機風ドット 3 点
            ctx.setFillColor(CGColor(gray: palette.trafficLightWhite, alpha: palette.trafficLightOpacity))
            let dotSize: CGFloat = 5
            for idx in 0..<3 {
                let dx = 8 + CGFloat(idx) * (dotSize + 3.5)
                let dy = (titleBarHeight - dotSize) / 2.0
                ctx.fillEllipse(in: CGRect(x: dx, y: dy, width: dotSize, height: dotSize))
            }

            // タイトルバー中央のダミーバー
            let titleBarPillW = min(max(safeW * 0.28, 28), 54)
            let titleBarPillRect = CGRect(
                x: (safeW - titleBarPillW) / 2.0,
                y: (titleBarHeight - 4.5) / 2.0,
                width: titleBarPillW,
                height: 4.5
            )
            ctx.setFillColor(CGColor(gray: palette.primaryBarWhite, alpha: palette.primaryBarOpacity))
            ctx.addPath(CGPath(roundedRect: titleBarPillRect, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil))
            ctx.fillPath()

            // タイトルバー下区切り線
            ctx.setFillColor(CGColor(gray: palette.dividerWhite, alpha: palette.dividerOpacity))
            ctx.fill(CGRect(x: 0, y: titleBarHeight, width: safeW, height: 0.75))

            // 3. 左サイドバー＋メインコンテンツ領域
            let bodyTop = titleBarHeight + 0.75
            let bodyHeight = max(safeH - bodyTop, 0)
            let sidebarWidth = max(min(safeW * 0.26, 46), 28)

            ctx.setFillColor(CGColor(gray: palette.sidebarWhite, alpha: palette.sidebarOpacity))
            ctx.fill(CGRect(x: 0, y: bodyTop, width: sidebarWidth, height: bodyHeight))

            // サイドバー内ダミー項目 3 行
            ctx.setFillColor(CGColor(gray: palette.secondaryBarWhite, alpha: palette.secondaryBarOpacity))
            for row in 0..<3 {
                let barW = max(sidebarWidth - 14 - CGFloat(row % 2) * 5, 10)
                let barRect = CGRect(x: 7, y: bodyTop + 10 + CGFloat(row) * 11, width: barW, height: 4)
                ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: 2, cornerHeight: 2, transform: nil))
                ctx.fillPath()
            }

            // サイドバー右区切り線
            ctx.setFillColor(CGColor(gray: palette.dividerWhite, alpha: palette.dividerOpacity))
            ctx.fill(CGRect(x: sidebarWidth, y: bodyTop, width: 0.75, height: bodyHeight))

            // メインコンテンツ側ダミー行とブロック
            let mainLeft = sidebarWidth + 10
            let mainWidth = max(safeW - mainLeft - 10, 20)
            ctx.setFillColor(CGColor(gray: palette.primaryBarWhite, alpha: palette.primaryBarOpacity))
            let headingRect = CGRect(x: mainLeft, y: bodyTop + 10, width: mainWidth * 0.58, height: 5.5)
            ctx.addPath(CGPath(roundedRect: headingRect, cornerWidth: 2.75, cornerHeight: 2.75, transform: nil))
            ctx.fillPath()

            ctx.setFillColor(CGColor(gray: palette.secondaryBarWhite, alpha: palette.secondaryBarOpacity))
            let line1Rect = CGRect(x: mainLeft, y: bodyTop + 22, width: mainWidth * 0.88, height: 4)
            let line2Rect = CGRect(x: mainLeft, y: bodyTop + 31, width: mainWidth * 0.72, height: 4)
            ctx.addPath(CGPath(roundedRect: line1Rect, cornerWidth: 2, cornerHeight: 2, transform: nil))
            ctx.addPath(CGPath(roundedRect: line2Rect, cornerWidth: 2, cornerHeight: 2, transform: nil))
            ctx.fillPath()

            let blockTop = bodyTop + 43
            let blockHeight = max(safeH - blockTop - 10, 12)
            ctx.setFillColor(CGColor(gray: palette.contentBlockWhite, alpha: palette.contentBlockOpacity))
            let blockRect = CGRect(x: mainLeft, y: blockTop, width: mainWidth, height: blockHeight)
            ctx.addPath(CGPath(roundedRect: blockRect, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.fillPath()
        }) else {
            return nil
        }

        skeletonCache[key] = image
        return image
    }

    /// アプリアイコン未取得時に表示するフォールバックアイコン画像を生成・キャッシュして返す
    /// - Parameters:
    ///   - isDarkMode: ダーク外観かどうか
    ///   - scale: バッキングスケール
    /// - Returns: 描画済み `CGImage`
    func fallbackAppIconImage(isDarkMode: Bool, scale: CGFloat) -> CGImage? {
        let key = FallbackIconKey(isDarkMode: isDarkMode, scaleBucket: Int((scale * 10).rounded()))
        if let cached = fallbackIconCache[key] {
            return cached
        }
        let iconSize = SwitcherStageManagerLayout.overlayAppIconSize
        let size = CGSize(width: iconSize, height: iconSize)
        guard let image = Self.renderRetinaCGImage(pointSize: size, scale: scale, draw: { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let path = CGPath(roundedRect: rect, cornerWidth: 7.5, cornerHeight: 7.5, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(CGColor(gray: isDarkMode ? 0.22 : 0.92, alpha: 0.90))
            ctx.fillPath()

            if let symbol = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil) {
                let tinted = symbol.withSymbolConfiguration(
                    NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
                        .applying(.init(hierarchicalColor: isDarkMode ? .white : .black))
                ) ?? symbol
                let symSize = CGSize(width: 18, height: 18)
                let symRect = CGRect(
                    x: (iconSize - symSize.width) / 2.0,
                    y: (iconSize - symSize.height) / 2.0,
                    width: symSize.width,
                    height: symSize.height
                )
                tinted.draw(in: symRect)
            }
        }) else {
            return nil
        }
        fallbackIconCache[key] = image
        return image
    }
}

/// Core Animation（`CALayer`）でステージマネージャ型ドラムロールを描画・アニメーション制御する AppKit ホストビュー
/// すべてのカード・グループ背面枠・スポットライト・ソフトフェードマスクをレイヤープールとして再利用し、
/// 単一ターン内で `presentation()` 起点の GPU アニメーションを発行することで 1 フレーム停止と CPU 毎フレーム再計算を排除する
@MainActor
internal final class StageManagerDrumRollHostView: NSView {
    /// 複数ウィンドウグループの透過背面枠を保持する再利用レイヤーノード
    private final class GroupBackdropNode {
        let groupID: String
        let layer: CALayer
        /// 3D 傾き背面枠へ手前辺→奥辺の奥行きフェードを適用するグラデーションマスクレイヤー
        let depthFadeMaskLayer: CAGradientLayer
        var lastAxisOrigin: CGFloat
        var lastAxisExtent: CGFloat

        init(groupID: String) {
            self.groupID = groupID
            self.layer = CALayer()
            self.layer.anchorPoint = .zero
            self.layer.cornerRadius = 11
            self.layer.cornerCurve = .continuous
            self.layer.masksToBounds = true
            self.depthFadeMaskLayer = CAGradientLayer()
            self.depthFadeMaskLayer.anchorPoint = .zero
            self.layer.mask = self.depthFadeMaskLayer
            self.lastAxisOrigin = 0
            self.lastAxisExtent = 0
        }
    }

    /// 背面 3D キャプチャ層（カード 1 枚分）を保持する再利用レイヤーノード
    private final class CardCaptureNode {
        let windowID: String
        /// ビューポート内のスロット位置と端縮小を担当する外側コンテナレイヤー（`anchorPoint = (0, 0)`）
        let slotLayer: CALayer
        /// 3D 射影・選択拡大・`shadowPath` ドロップシャドウを担当するレイヤー（`anchorPoint = (0, 0)`）
        let perspectiveLayer: CALayer
        /// 角丸クリップと実画像／スケルトン・枠線を描画するコンテンツレイヤー
        let contentLayer: CALayer
        /// 3D キャプチャ本体（実画像／スケルトン・枠線）へ手前辺→奥辺の奥行きフェードを適用するグラデーションマスクレイヤー
        let depthFadeMaskLayer: CAGradientLayer
        /// サムネイルまたはスケルトン `CGImage` レイヤー
        let imageLayer: CALayer
        /// 外側枠線レイヤー
        let outerBorderLayer: CALayer
        /// 選択時の内側白ハイライト枠線レイヤー
        let innerBorderLayer: CALayer
        /// 終了処理中の暗色幕レイヤー
        let closingBackdropLayer: CALayer
        /// 終了処理中のスピナー（`isClosing` 時のみ生成・表示）
        var closingSpinner: NSProgressIndicator?
        /// 前回の主軸開始座標（`presentation()` 未生成時のフォールバック用）
        var lastAxisOrigin: CGFloat = 0
        /// 前回のカード内サムネイル中心主軸オフセット
        var lastThumbLocalCenterOnAxis: CGFloat = 0
        /// 前回の選択拡大率
        var lastScale: CGFloat = 1.0
        /// 前回の描画済みサムネイル参照（不要な再代入回避用）
        weak var lastThumbnailRef: NSImage?
        /// 前回スケルトン状態だったか
        var wasSkeleton: Bool = true
        /// 前回の選択状態
        var lastIsSelected: Bool = false
        /// 前回のダークモード状態
        var lastIsDarkMode: Bool = false
        /// 前回のサムネイルサイズ
        var lastThumbnailSize: CGSize = .zero

        init(windowID: String) {
            self.windowID = windowID
            self.slotLayer = CALayer()
            self.slotLayer.anchorPoint = .zero

            self.perspectiveLayer = CALayer()
            self.perspectiveLayer.anchorPoint = .zero

            self.contentLayer = CALayer()
            self.contentLayer.anchorPoint = .zero
            self.contentLayer.cornerRadius = 8.5
            self.contentLayer.cornerCurve = .continuous
            self.contentLayer.masksToBounds = true

            self.depthFadeMaskLayer = CAGradientLayer()
            self.depthFadeMaskLayer.anchorPoint = .zero
            self.contentLayer.mask = self.depthFadeMaskLayer

            self.imageLayer = CALayer()
            self.imageLayer.anchorPoint = .zero
            self.imageLayer.contentsGravity = .resize

            self.outerBorderLayer = CALayer()
            self.outerBorderLayer.anchorPoint = .zero
            self.outerBorderLayer.cornerRadius = 8.5
            self.outerBorderLayer.cornerCurve = .continuous

            self.innerBorderLayer = CALayer()
            self.innerBorderLayer.anchorPoint = .zero
            self.innerBorderLayer.cornerRadius = 6.75
            self.innerBorderLayer.cornerCurve = .continuous

            self.closingBackdropLayer = CALayer()
            self.closingBackdropLayer.anchorPoint = .zero
            self.closingBackdropLayer.backgroundColor = NSColor.black.withAlphaComponent(0.38).cgColor
            self.closingBackdropLayer.isHidden = true

            self.contentLayer.addSublayer(self.imageLayer)
            self.contentLayer.addSublayer(self.closingBackdropLayer)
            self.contentLayer.addSublayer(self.outerBorderLayer)
            self.contentLayer.addSublayer(self.innerBorderLayer)
            self.perspectiveLayer.addSublayer(self.contentLayer)
            self.slotLayer.addSublayer(self.perspectiveLayer)
        }
    }

    /// 前面 2D オーバーレイ層（単体アプリアイコン＋バッジ＋タイトルカプセル）を保持する再利用レイヤーノード
    private final class CardOverlayNode {
        let windowID: String
        let slotLayer: CALayer
        let iconShadowLayer: CALayer
        let iconImageLayer: CALayer
        let badgeLayer: CALayer
        let titleShadowLayer: CALayer
        let titleImageLayer: CALayer
        var lastAxisOrigin: CGFloat = 0

        init(windowID: String) {
            self.windowID = windowID
            self.slotLayer = CALayer()
            self.slotLayer.anchorPoint = .zero

            self.iconShadowLayer = CALayer()
            self.iconShadowLayer.anchorPoint = .zero
            self.iconShadowLayer.shadowColor = NSColor.black.cgColor
            self.iconShadowLayer.shadowOpacity = 0.34
            self.iconShadowLayer.shadowRadius = 4
            self.iconShadowLayer.shadowOffset = CGSize(width: 0, height: 1.5)

            self.iconImageLayer = CALayer()
            self.iconImageLayer.anchorPoint = .zero
            self.iconImageLayer.contentsGravity = .resizeAspect
            self.iconShadowLayer.addSublayer(self.iconImageLayer)

            self.badgeLayer = CALayer()
            self.badgeLayer.anchorPoint = .zero
            self.badgeLayer.contentsGravity = .resize
            self.badgeLayer.isHidden = true

            self.titleShadowLayer = CALayer()
            self.titleShadowLayer.anchorPoint = .zero
            self.titleShadowLayer.shadowColor = NSColor.black.cgColor
            self.titleShadowLayer.shadowOpacity = 0.24
            self.titleShadowLayer.shadowRadius = 3.5
            self.titleShadowLayer.shadowOffset = CGSize(width: 0, height: 1.5)

            self.titleImageLayer = CALayer()
            self.titleImageLayer.anchorPoint = .zero
            self.titleImageLayer.contentsGravity = .resize
            self.titleShadowLayer.addSublayer(self.titleImageLayer)

            self.slotLayer.addSublayer(self.iconShadowLayer)
            self.slotLayer.addSublayer(self.badgeLayer)
            self.slotLayer.addSublayer(self.titleShadowLayer)
        }
    }

    /// 複数ウィンドウグループの代表アプリアイコン（＋通知バッジ）を保持する再利用レイヤーノード
    private final class GroupOverlayIconNode {
        let groupID: String
        let containerLayer: CALayer
        let iconShadowLayer: CALayer
        let iconImageLayer: CALayer
        let badgeLayer: CALayer
        var lastAxisOrigin: CGFloat = 0

        init(groupID: String) {
            self.groupID = groupID
            self.containerLayer = CALayer()
            self.containerLayer.anchorPoint = .zero

            self.iconShadowLayer = CALayer()
            self.iconShadowLayer.anchorPoint = .zero
            self.iconShadowLayer.shadowColor = NSColor.black.cgColor
            self.iconShadowLayer.shadowOpacity = 0.34
            self.iconShadowLayer.shadowRadius = 4
            self.iconShadowLayer.shadowOffset = CGSize(width: 0, height: 1.5)

            self.iconImageLayer = CALayer()
            self.iconImageLayer.anchorPoint = .zero
            self.iconImageLayer.contentsGravity = .resizeAspect
            self.iconShadowLayer.addSublayer(self.iconImageLayer)

            self.badgeLayer = CALayer()
            self.badgeLayer.anchorPoint = .zero
            self.badgeLayer.contentsGravity = .resize
            self.badgeLayer.isHidden = true

            self.containerLayer.addSublayer(self.iconShadowLayer)
            self.containerLayer.addSublayer(self.badgeLayer)
        }
    }

    /// 退場・個別登場カード用の単一合成ノード（`allowsGroupOpacity = true` で自身のキャプチャとタイトルの二重透けを防ぐ）
    private final class CompositeTransitionCardNode {
        let token: Int
        let slotLayer: CALayer
        let captureNode: CardCaptureNode
        let overlayNode: CardOverlayNode

        init(token: Int, windowID: String) {
            self.token = token
            self.slotLayer = CALayer()
            self.slotLayer.anchorPoint = .zero
            self.slotLayer.allowsGroupOpacity = true
            self.captureNode = CardCaptureNode(windowID: windowID)
            self.overlayNode = CardOverlayNode(windowID: windowID)
            self.slotLayer.addSublayer(self.captureNode.slotLayer)
            self.slotLayer.addSublayer(self.overlayNode.slotLayer)
        }
    }

    /// ヒットテスト用の現在表示カード矩形エントリ
    private struct HitTestCardEntry {
        let index: Int
        let windowID: String
        let frame: CGRect
    }

    /// マウスホバー変化時の通知コールバック（ウィンドウ ID、ホバー状態）
    var onHoverChanged: ((String, Bool) -> Void)?

    /// カードクリック時の直接選択・確定コールバック（統一インデックス）
    var onSelectAndActivate: ((Int) -> Void)?

    /// テスト検証用：現在プールに保持されている背面キャプチャカードノード数
    internal var captureNodeCountForTesting: Int {
        captureCardNodes.count
    }

    /// テスト検証用：現在プールに保持されている前面オーバーレイカードノード数
    internal var overlayNodeCountForTesting: Int {
        overlayCardNodes.count
    }

    /// テスト検証用：現在プールに保持されているグループ背面枠ノード数
    internal var groupBackdropNodeCountForTesting: Int {
        groupBackdropNodes.count
    }

    /// テスト検証用：指定ウィンドウ ID の背面キャプチャノードの一意識別子（レイヤー再利用検証用）
    /// - Parameter windowID: 対象のウィンドウ ID
    /// - Returns: ノードが存在する場合はオブジェクト識別子、存在しない場合は nil
    internal func captureNodeObjectIdentifierForTesting(windowID: String) -> ObjectIdentifier? {
        captureCardNodes[windowID].map { ObjectIdentifier($0.slotLayer) }
    }

    /// テスト検証用：指定ウィンドウ ID の背面キャプチャスロットまたは 3D レイヤーに進行中アニメーションが付与されているか
    /// - Parameter windowID: 対象のウィンドウ ID
    /// - Returns: GPU アニメーションキーが存在する場合は true
    internal func hasActiveAnimationForTesting(windowID: String) -> Bool {
        guard let node = captureCardNodes[windowID] else { return false }
        let slotHasAnim = !(node.slotLayer.animationKeys() ?? []).isEmpty
        let perspectiveHasAnim = !(node.perspectiveLayer.animationKeys() ?? []).isEmpty
        return slotHasAnim || perspectiveHasAnim
    }

    /// テスト検証用：現在の退場・登場一時合成ノード数
    internal var activeTransitionNodeCountForTesting: Int {
        exitingTransitionNodes.count + (enteringCompositeNode != nil ? 1 : 0)
    }

    /// テスト検証用：直近で生成した退場カード合成ノードのウィンドウ ID とアニメーション開始・目標主軸座標
    internal private(set) var latestExitingCardAnimationAxisRangeForTesting: (
        windowID: String,
        start: CGFloat,
        target: CGFloat
    )?

    /// テスト検証用：現在表示中の終了スピナー数
    internal var activeClosingSpinnerCountForTesting: Int {
        captureCardNodes.values.compactMap(\.closingSpinner).count
    }

    /// テスト検証用：現在登録されている `NSTrackingArea` の数
    internal var trackingAreaCountForTesting: Int {
        trackingAreas.count
    }

    /// テスト検証用：現在キャッシュされているヒットテスト対象カード矩形一覧
    internal var hitTestCardCountForTesting: Int {
        hitTestCards.count
    }

    /// テスト検証用：指定ウィンドウ ID の背面キャプチャ層へ適用中の奥行きフェードマスクレイヤーを返す
    /// - Parameter windowID: 対象のウィンドウ ID
    /// - Returns: `contentLayer.mask` として設定された `CAGradientLayer`（未存在時は nil）
    internal func captureDepthFadeMaskLayerForTesting(windowID: String) -> CAGradientLayer? {
        captureCardNodes[windowID]?.contentLayer.mask as? CAGradientLayer
    }

    /// テスト検証用：指定グループ ID の透過背面枠へ適用中の奥行きフェードマスクレイヤーを返す
    /// - Parameter groupID: 対象のグループセクション ID
    /// - Returns: グループ背面枠の `mask` として設定された `CAGradientLayer`（未存在時は nil）
    internal func groupBackdropDepthFadeMaskLayerForTesting(groupID: String) -> CAGradientLayer? {
        groupBackdropNodes[groupID]?.layer.mask as? CAGradientLayer
    }

    /// テスト検証用：指定ウィンドウ ID の前面 2D オーバーレイ層に奥行きフェードマスクが掛かっていないことを確認する
    /// - Parameter windowID: 対象のウィンドウ ID
    /// - Returns: 前面 2D オーバーレイ層にマスクが存在する場合は true
    internal func overlayNodeHasMaskForTesting(windowID: String) -> Bool {
        guard let node = overlayCardNodes[windowID] else { return false }
        return node.slotLayer.mask != nil
            || node.iconShadowLayer.mask != nil
            || node.titleShadowLayer.mask != nil
    }

    /// テスト検証用：指定ウィンドウ ID の背面 3D キャプチャ層にドロップシャドウパスが維持されているかを返す
    /// - Parameter windowID: 対象のウィンドウ ID
    /// - Returns: `perspectiveLayer.shadowPath != nil` かつ `shadowOpacity > 0` の場合は true
    internal func captureHasActiveShadowForTesting(windowID: String) -> Bool {
        guard let node = captureCardNodes[windowID] else { return false }
        return node.perspectiveLayer.shadowPath != nil && node.perspectiveLayer.shadowOpacity > 0
    }

    /// テスト検証用：現在アニメーション中の退場・個別登場合成ノードの奥行きフェードマスクレイヤー一覧を返す
    internal var transitionCaptureDepthFadeMaskLayersForTesting: [CAGradientLayer] {
        var masks: [CAGradientLayer] = []
        for node in exitingTransitionNodes.values {
            if let mask = node.captureNode.contentLayer.mask as? CAGradientLayer {
                masks.append(mask)
            }
        }
        if let entering = enteringCompositeNode,
           let mask = entering.captureNode.contentLayer.mask as? CAGradientLayer {
            masks.append(mask)
        }
        return masks
    }

    /// 上原点座標系を有効化し、SwiftUI および `SwitcherStageManagerLayout` の座標系と完全一致させる
    override var isFlipped: Bool { true }

    /// パネルサイズ計測（`NSHostingView.fittingSize`）へ現在の正確なビューポートサイズを返す
    override var intrinsicContentSize: NSSize {
        currentViewportSize
    }

    /// 現在のビューポートサイズ（`intrinsicContentSize` 返却用）
    private var currentViewportSize: CGSize = .zero

    /// ビューポート両端ソフトフェード用のグラデーションマスクレイヤー
    private let fadeMaskLayer = CAGradientLayer()

    /// 選択中カード主軸中央へ固定配置するアクセントインジケーターバーレイヤー
    private let spotlightLayer = CALayer()

    /// 複数ウィンドウグループの 3D 傾き透過背面枠コンテナレイヤー
    private let groupBackdropContainerLayer = CALayer()

    /// 全ウィンドウカードの 3D キャプチャコンテナレイヤー
    private let captureCardsContainerLayer = CALayer()

    /// 退場・個別登場カード用の単一合成コンテナレイヤー
    private let compositeTransitionContainerLayer = CALayer()

    /// 全ウィンドウカードの前面 2D（アプリアイコン・通知バッジ・タイトル）コンテナレイヤー
    private let overlayCardsContainerLayer = CALayer()

    /// グループ ID ごとの透過背面枠プール
    private var groupBackdropNodes: [String: GroupBackdropNode] = [:]

    /// ウィンドウ ID ごとの背面 3D キャプチャノードプール
    private var captureCardNodes: [String: CardCaptureNode] = [:]

    /// ウィンドウ ID ごとの前面 2D オーバーレイノードプール
    private var overlayCardNodes: [String: CardOverlayNode] = [:]

    /// グループ ID ごとの代表アプリアイコンノードプール
    private var groupOverlayIconNodes: [String: GroupOverlayIconNode] = [:]

    /// 退場アニメーション中の一時合成ノード群（完了時に自動解放）
    private var exitingTransitionNodes: [Int: CompositeTransitionCardNode] = [:]

    /// 個別不透明度フェードイン中の登場カード用単一合成ノード
    private var enteringCompositeNode: CompositeTransitionCardNode?

    /// 退場・登場一時ノード識別の単調増加トークン
    private var transitionNodeToken: Int = 0

    /// 前回適用済みスナップショットのステップシーケンス番号
    private var lastAppliedStepSequence: Int = 0

    /// 前回適用時の配置位置（配置切替時は即時再配置とする）
    private var lastAppliedPosition: StageManagerPosition?

    /// 直近のヒットテスト対象カード矩形一覧
    private var hitTestCards: [HitTestCardEntry] = []

    /// 現在ホバー中として通知済みのウィンドウ ID
    private var currentHoveredWindowID: String?

    /// 登録済みのマウス追跡トラッキングエリア
    private var activeTrackingArea: NSTrackingArea?

    /// タイトル・バッジ・スケルトン画像の Retina オフスクリーンキャッシュ
    private let assetCache = StageManagerDrumRollAssetCache()

    /// ホストビューを初期化する
    /// - Parameter frameRect: 初期フレーム矩形
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureRootLayerHierarchy()
    }

    /// Interface Builder からの復元は未サポート
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// ルートレイヤーおよび描画サブレイヤー階層を構成する
    private func configureRootLayerHierarchy() {
        wantsLayer = true
        let rootLayer = CALayer()
        rootLayer.anchorPoint = .zero
        rootLayer.isGeometryFlipped = true
        rootLayer.masksToBounds = true
        rootLayer.backgroundColor = NSColor.clear.cgColor

        spotlightLayer.anchorPoint = .zero
        spotlightLayer.cornerCurve = .continuous

        for container in [
            groupBackdropContainerLayer,
            captureCardsContainerLayer,
            compositeTransitionContainerLayer,
            overlayCardsContainerLayer
        ] {
            container.anchorPoint = .zero
            rootLayer.addSublayer(container)
        }
        // スポットライトを最背面へ配置し、その上にグループ背面枠 → キャプチャ → 退場登場合成 → 前面 2D を重ねる
        rootLayer.insertSublayer(spotlightLayer, at: 0)

        fadeMaskLayer.anchorPoint = .zero
        self.layer = rootLayer
    }

    /// トラッキングエリアを最新ビューサイズに合わせて更新する
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let activeTrackingArea {
            removeTrackingArea(activeTrackingArea)
            self.activeTrackingArea = nil
        }
        guard bounds.width > 0, bounds.height > 0 else { return }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        activeTrackingArea = area
    }

    /// マウス移動イベントを受け、現在表示中のカード矩形に対するホバー状態を更新する
    /// - Parameter event: 受信したマウスイベント
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)
    }

    /// マウス離脱イベントを受け、保持中のホバー状態を解除する
    /// - Parameter event: 受信したマウスイベント
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        clearHoverIfNeeded()
    }

    /// クリック操作を受け、該当カードを直接選択してアクティブ化コールバックを通知する
    /// - Parameter event: 受信したマウスダウンイベント
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = hitTestCard(at: point) {
            onSelectAndActivate?(hit.index)
        } else {
            super.mouseDown(with: event)
        }
    }

    /// 指定座標（ビュー上原点ローカル座標）に該当するカードを判定する（テストからも呼び出し可能）
    /// - Parameter point: ビュー内ローカル座標
    /// - Returns: 一致したカード情報（該当なし時は nil）
    internal func hitTestCardAtPointForTesting(_ point: CGPoint) -> (index: Int, windowID: String)? {
        guard let hit = hitTestCard(at: point) else { return nil }
        return (hit.index, hit.windowID)
    }

    /// 指定座標に対するホバー更新をテストから直接実行する
    /// - Parameter point: ビュー内ローカル座標
    internal func simulateHoverForTesting(at point: CGPoint?) {
        if let point {
            updateHover(at: point)
        } else {
            clearHoverIfNeeded()
        }
    }

    /// 指定座標に重なるカード矩形を検索する
    /// - Parameter point: ビュー内ローカル座標
    /// - Returns: ヒットしたカードエントリ（該当なし時は nil）
    private func hitTestCard(at point: CGPoint) -> HitTestCardEntry? {
        // 手前描画される要素を優先するため逆順で判定する
        for entry in hitTestCards.reversed() where entry.frame.contains(point) {
            return entry
        }
        return nil
    }

    /// 指定座標のホバー状態を差分通知する
    /// - Parameter point: ビュー内ローカル座標
    private func updateHover(at point: CGPoint) {
        let nextWindowID = hitTestCard(at: point)?.windowID
        guard nextWindowID != currentHoveredWindowID else { return }
        if let previous = currentHoveredWindowID {
            onHoverChanged?(previous, false)
        }
        currentHoveredWindowID = nextWindowID
        if let nextWindowID {
            onHoverChanged?(nextWindowID, true)
        }
    }

    /// 保持中のホバー状態をクリアして通知する
    private func clearHoverIfNeeded() {
        guard let previous = currentHoveredWindowID else { return }
        currentHoveredWindowID = nil
        onHoverChanged?(previous, false)
    }

    /// 最新スナップショットをレイヤー階層へ反映し、キー移動時は単一ターン内で GPU アニメーションを発行する
    /// - Parameter snapshot: 描画すべき最新のドラムロールスナップショット
    func apply(snapshot: StageManagerDrumRollRenderSnapshot) {
        guard let rootLayer = self.layer else { return }

        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let viewportSize = snapshot.viewportSize
        let sizeChanged = abs(currentViewportSize.width - viewportSize.width) >= 0.5
            || abs(currentViewportSize.height - viewportSize.height) >= 0.5
        if sizeChanged {
            currentViewportSize = viewportSize
            invalidateIntrinsicContentSize()
        }

        let positionChanged = lastAppliedPosition != nil && lastAppliedPosition != snapshot.position
        let shouldAnimateStep = !positionChanged
            && snapshot.selectionStepSequence > lastAppliedStepSequence
            && snapshot.selectionStepSequence > 0
            && snapshot.lastSelectionStepDirection != 0

        lastAppliedPosition = snapshot.position
        lastAppliedStepSequence = snapshot.selectionStepSequence

        let layout = snapshot.layout
        let position = snapshot.position
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(
            for: layout.sections,
            position: position
        )
        let fadeGeometry = SwitcherStageManagerLayout.drumRollFadeGeometry(for: layout)
        let baseRotationDegrees = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: snapshot.reduceMotion
        ).rotationDegrees
        let slideDuration = SwitcherStageManagerLayout.drumRollSlideDuration
        let easeOutTiming = CAMediaTimingFunction(name: .easeOut)

        // 暗黙アニメーションを抑止した単一 CATransaction 内でモデル値を更新し、明示的な GPU アニメーションを付与する
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let viewportRect = CGRect(origin: .zero, size: viewportSize)
        rootLayer.bounds = viewportRect
        rootLayer.position = .zero
        for container in [
            groupBackdropContainerLayer,
            captureCardsContainerLayer,
            compositeTransitionContainerLayer,
            overlayCardsContainerLayer
        ] {
            container.bounds = viewportRect
            container.position = .zero
        }

        // 1. ビューポート両端ソフトフェードマスクを更新する
        updateFadeMask(
            on: rootLayer,
            viewportRect: viewportRect,
            fadeGeometry: fadeGeometry,
            position: position
        )

        // 2. 主軸中央固定のスポットライトアクセントバーを更新する
        updateSpotlightLayer(
            layout: layout,
            panelWidth: snapshot.panelWidth,
            position: position,
            isDarkMode: snapshot.isDarkMode
        )

        // 3. 退場・個別登場遷移の算出（アニメーション発生時のみ）
        let activeTransition = shouldAnimateStep ? snapshot.drumRollTransition : nil
        let startSlideOffset: CGFloat = shouldAnimateStep ? snapshot.drumRollSlideStartOffsetY : 0

        // 4. 複数ウィンドウグループの透過背面枠および集約アプリアイコンを更新する
        var activeGroupIDs: Set<String> = []
        for section in layout.sections where section.isMultiWindowGroup {
            guard let sectionFrame = layoutMetrics.sectionFramesByID[section.id] else { continue }
            activeGroupIDs.insert(section.id)

            let targetBackdropRect = StageManagerDrumRollCALayerGeometry.groupBackdropFrame(
                sectionFrame: sectionFrame,
                contentTopOffset: layout.contentTopOffsetY,
                panelWidth: snapshot.panelWidth,
                position: position
            )
            let isHighlighted = section.containsSelectedIndex(snapshot.selectedIndex)
            let groupNode: GroupBackdropNode
            let isNewGroup: Bool
            if let existing = groupBackdropNodes[section.id] {
                groupNode = existing
                isNewGroup = false
            } else {
                groupNode = GroupBackdropNode(groupID: section.id)
                groupBackdropNodes[section.id] = groupNode
                groupBackdropContainerLayer.addSublayer(groupNode.layer)
                isNewGroup = true
            }

            let presentedGroupAxis = currentPresentedAxisOrigin(
                for: groupNode.layer,
                fallback: groupNode.lastAxisOrigin,
                position: position
            )
            let targetAxisOrigin = axisOrigin(of: targetBackdropRect, position: position)
            let currentAxisOrigin = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
                isNewNode: isNewGroup,
                isEnteringCard: false,
                presentedOrPreviousAxis: presentedGroupAxis,
                targetAxis: targetAxisOrigin,
                startSlideOffset: startSlideOffset,
                direction: snapshot.lastSelectionStepDirection
            )
            let targetCenterOnAxis = targetAxisOrigin + axisExtent(of: targetBackdropRect, position: position) / 2.0
            let startCenterOnAxis = currentAxisOrigin + axisExtent(of: targetBackdropRect, position: position) / 2.0

            groupNode.layer.backgroundColor = isHighlighted
                ? NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
                : NSColor.black.withAlphaComponent(0.18).cgColor
            groupNode.layer.borderColor = isHighlighted
                ? NSColor.controlAccentColor.withAlphaComponent(0.65).cgColor
                : NSColor.white.withAlphaComponent(0.20).cgColor
            groupNode.layer.borderWidth = isHighlighted ? 1.5 : 1.0
            groupNode.layer.zPosition = CGFloat(
                SwitcherStageManagerLayout.captureSectionZIndex(containsSelected: isHighlighted)
            )
            let groupBackdropLocalRect = CGRect(origin: .zero, size: targetBackdropRect.size)
            groupNode.layer.bounds = groupBackdropLocalRect
            groupNode.layer.position = targetBackdropRect.origin
            applyDepthFadeMask(
                groupNode.depthFadeMaskLayer,
                style: SwitcherStageManagerDepthFadeStyle.resolveForGroupBackdrop(
                    isHighlighted: isHighlighted,
                    position: position
                ),
                bounds: groupBackdropLocalRect
            )

            let targetTransform = StageManagerDrumRollCALayerGeometry.cardCaptureTransform3D(
                elementSize: targetBackdropRect.size,
                elementCenterOnAxis: targetCenterOnAxis,
                viewportExtent: layout.viewportHeight,
                rotationDegrees: baseRotationDegrees,
                scale: 1.0,
                position: position,
                rotationAxisInset: SwitcherStageManagerLayout.groupInnerPadding
            )
            groupNode.layer.transform = targetTransform
            groupNode.lastAxisOrigin = targetAxisOrigin
            groupNode.lastAxisExtent = axisExtent(of: targetBackdropRect, position: position)

            if shouldAnimateStep && abs(currentAxisOrigin - targetAxisOrigin) > 0.25 {
                let startOrigin = replaceAxisOrigin(
                    in: targetBackdropRect.origin,
                    value: currentAxisOrigin,
                    position: position
                )
                addPositionAnimation(
                    to: groupNode.layer,
                    from: startOrigin,
                    to: targetBackdropRect.origin,
                    duration: slideDuration,
                    timingFunction: easeOutTiming
                )
                let keyframes = StageManagerDrumRollCALayerGeometry.sampledCaptureTransformKeyframes(
                    elementSize: targetBackdropRect.size,
                    startCenterOnAxis: startCenterOnAxis,
                    endCenterOnAxis: targetCenterOnAxis,
                    viewportExtent: layout.viewportHeight,
                    rotationDegrees: baseRotationDegrees,
                    startScale: 1.0,
                    endScale: 1.0,
                    position: position,
                    rotationAxisInset: SwitcherStageManagerLayout.groupInnerPadding
                )
                addTransformKeyframeAnimation(
                    to: groupNode.layer,
                    values: keyframes,
                    duration: slideDuration,
                    timingFunction: easeOutTiming
                )
            } else if !shouldAnimateStep {
                groupNode.layer.removeAnimation(forKey: "drumroll.position")
                groupNode.layer.removeAnimation(forKey: "drumroll.transform")
            }

            // 複数ウィンドウグループの代表アプリアイコンを前面 2D レイヤーへ配置・追従する
            if section.showsGroupOverlayAppIcon {
                let iconNode: GroupOverlayIconNode
                let isNewIconNode: Bool
                if let existing = groupOverlayIconNodes[section.id] {
                    iconNode = existing
                    isNewIconNode = false
                } else {
                    iconNode = GroupOverlayIconNode(groupID: section.id)
                    groupOverlayIconNodes[section.id] = iconNode
                    overlayCardsContainerLayer.addSublayer(iconNode.containerLayer)
                    isNewIconNode = true
                }

                let iconSize = SwitcherStageManagerLayout.overlayAppIconSize
                let iconOriginX: CGFloat = position.isTrailingAligned
                    ? (targetBackdropRect.maxX - iconSize)
                    : targetBackdropRect.minX
                let iconOriginY = targetBackdropRect.maxY - iconSize - 2
                let targetIconOrigin = CGPoint(x: iconOriginX, y: iconOriginY)

                let presentedIconAxis = currentPresentedAxisOrigin(
                    for: iconNode.containerLayer,
                    fallback: iconNode.lastAxisOrigin,
                    position: position
                )
                let targetIconAxis = axisOrigin(of: targetIconOrigin, position: position)
                let currentIconAxis = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
                    isNewNode: isNewIconNode,
                    isEnteringCard: false,
                    presentedOrPreviousAxis: presentedIconAxis,
                    targetAxis: targetIconAxis,
                    startSlideOffset: startSlideOffset,
                    direction: snapshot.lastSelectionStepDirection
                )

                configureOverlayIconLayers(
                    iconShadowLayer: iconNode.iconShadowLayer,
                    iconImageLayer: iconNode.iconImageLayer,
                    badgeLayer: iconNode.badgeLayer,
                    icon: snapshot.iconsByPID[section.representativeEntry.pid],
                    badgeLabel: snapshot.badgesBySectionID[section.id],
                    isDarkMode: snapshot.isDarkMode,
                    scale: scale
                )
                iconNode.containerLayer.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
                iconNode.containerLayer.position = targetIconOrigin
                iconNode.lastAxisOrigin = targetIconAxis

                if shouldAnimateStep && abs(currentIconAxis - targetIconAxis) > 0.25 {
                    let startIconOrigin = replaceAxisOrigin(
                        in: targetIconOrigin,
                        value: currentIconAxis,
                        position: position
                    )
                    addPositionAnimation(
                        to: iconNode.containerLayer,
                        from: startIconOrigin,
                        to: targetIconOrigin,
                        duration: slideDuration,
                        timingFunction: easeOutTiming
                    )
                } else if !shouldAnimateStep {
                    iconNode.containerLayer.removeAnimation(forKey: "drumroll.position")
                }
            }
        }

        // 表示対象から外れたグループノードをプールから整理する
        for groupID in Array(groupBackdropNodes.keys) where !activeGroupIDs.contains(groupID) {
            if let removed = groupBackdropNodes.removeValue(forKey: groupID) {
                removed.layer.removeAllAnimations()
                removed.layer.removeFromSuperlayer()
            }
        }
        for groupID in Array(groupOverlayIconNodes.keys) where !activeGroupIDs.contains(groupID) {
            if let removed = groupOverlayIconNodes.removeValue(forKey: groupID) {
                removed.containerLayer.removeAllAnimations()
                removed.containerLayer.removeFromSuperlayer()
            }
        }

        // 5. 各ウィンドウカード（背面 3D キャプチャ層 ＋ 前面 2D オーバーレイ層）を更新・GPU アニメーション投入する
        // 退場カードの開始位置を直前の実表示位置へ整合させるため、通常ノードのモデル座標を上書きする前に全既存ノードの実主軸位置を退避する
        var previousCardAxisByWindowID: [String: CGFloat] = [:]
        previousCardAxisByWindowID.reserveCapacity(captureCardNodes.count)
        for (windowID, node) in captureCardNodes {
            previousCardAxisByWindowID[windowID] = currentPresentedAxisOrigin(
                for: node.slotLayer,
                fallback: node.lastAxisOrigin,
                position: position
            )
        }

        var activeWindowIDs: Set<String> = []
        var nextHitTestCards: [HitTestCardEntry] = []
        let cardExtent = SwitcherStageManagerLayout.cardAxisExtent(for: position)

        for section in layout.sections {
            let sectionZIndex = SwitcherStageManagerLayout.captureSectionZIndex(
                containsSelected: section.containsSelectedIndex(snapshot.selectedIndex)
            )
            for (itemOffset, item) in section.items.enumerated() {
                let windowID = item.result.entry.id
                activeWindowIDs.insert(windowID)

                guard let thumbnailMetric = layoutMetrics.thumbnailBottomYByCardID[item.id] else {
                    continue
                }
                let cardAxisOrigin: CGFloat = position.isHorizontal
                    ? (layout.contentTopOffsetY + thumbnailMetric - cardExtent / 2.0)
                    : (layout.contentTopOffsetY + thumbnailMetric - SwitcherStageManagerLayout.previewHeight)

                let presentation = SwitcherStageManagerLayout.cardPresentation(
                    in: section,
                    itemOffset: itemOffset,
                    position: position
                )
                let slotRect = StageManagerDrumRollCALayerGeometry.cardSlotFrame(
                    axisOrigin: cardAxisOrigin,
                    isMultiWindowGroup: section.isMultiWindowGroup,
                    panelWidth: snapshot.panelWidth,
                    position: position
                )
                nextHitTestCards.append(
                    HitTestCardEntry(index: item.index, windowID: windowID, frame: slotRect)
                )

                let isSelected = item.index == snapshot.selectedIndex
                let isHovered = snapshot.hoveredWindowID == windowID
                let isClosing = snapshot.closingWindowIDs.contains(windowID)
                let isCompositeEntering = (activeTransition?.usesCompositeEnteringCard == true)
                    && (activeTransition?.enteringWindowID == windowID)

                let edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect
                if shouldAnimateStep {
                    if let activeTransition,
                       activeTransition.usesEnteringOpacity,
                       !activeTransition.usesCompositeEnteringCard,
                       activeTransition.enteringWindowID == windowID {
                        edgeEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                            role: .entering,
                            usesOpacityFade: true,
                            scaleIntensity: 1.0
                        )
                    } else {
                        edgeEffect = SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
                            baseCardTopY: cardAxisOrigin,
                            startSlideOffset: startSlideOffset,
                            fadeGeometry: fadeGeometry,
                            reduceMotion: snapshot.reduceMotion,
                            cardExtent: cardExtent
                        )
                    }
                } else {
                    edgeEffect = .none
                }

                let captureNode: CardCaptureNode
                let isNewCaptureNode: Bool
                if let existing = captureCardNodes[windowID] {
                    captureNode = existing
                    isNewCaptureNode = false
                } else {
                    captureNode = CardCaptureNode(windowID: windowID)
                    captureCardNodes[windowID] = captureNode
                    captureCardsContainerLayer.addSublayer(captureNode.slotLayer)
                    isNewCaptureNode = true
                }

                let overlayNode: CardOverlayNode
                let isNewOverlayNode: Bool
                if let existing = overlayCardNodes[windowID] {
                    overlayNode = existing
                    isNewOverlayNode = false
                } else {
                    overlayNode = CardOverlayNode(windowID: windowID)
                    overlayCardNodes[windowID] = overlayNode
                    overlayCardsContainerLayer.addSublayer(overlayNode.slotLayer)
                    isNewOverlayNode = true
                }

                let cardZPosition = CGFloat(
                    sectionZIndex * 10.0 + SwitcherStageManagerLayout.captureCardZIndex(isSelected: isSelected)
                )
                captureNode.slotLayer.zPosition = cardZPosition
                overlayNode.slotLayer.zPosition = isSelected ? 10 : 0

                let isEnteringWindow = activeTransition?.enteringWindowID == windowID
                let presentedCaptureAxis = currentPresentedAxisOrigin(
                    for: captureNode.slotLayer,
                    fallback: captureNode.lastAxisOrigin,
                    position: position
                )
                let startAxisForCapture = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
                    isNewNode: isNewCaptureNode,
                    isEnteringCard: isEnteringWindow,
                    presentedOrPreviousAxis: presentedCaptureAxis,
                    targetAxis: cardAxisOrigin,
                    startSlideOffset: startSlideOffset,
                    direction: snapshot.lastSelectionStepDirection
                )
                let presentedOverlayAxis = currentPresentedAxisOrigin(
                    for: overlayNode.slotLayer,
                    fallback: overlayNode.lastAxisOrigin,
                    position: position
                )
                let startAxisForOverlay = StageManagerDrumRollCALayerGeometry.resolveAnimationStartAxisOrigin(
                    isNewNode: isNewOverlayNode,
                    isEnteringCard: isEnteringWindow,
                    presentedOrPreviousAxis: presentedOverlayAxis,
                    targetAxis: cardAxisOrigin,
                    startSlideOffset: startSlideOffset,
                    direction: snapshot.lastSelectionStepDirection
                )

                updateCaptureNodeAppearanceAndTransform(
                    node: captureNode,
                    item: item,
                    presentation: presentation,
                    isMultiWindowGroup: section.isMultiWindowGroup,
                    slotRect: slotRect,
                    startAxisOrigin: startAxisForCapture,
                    targetAxisOrigin: cardAxisOrigin,
                    viewportExtent: layout.viewportHeight,
                    panelWidth: snapshot.panelWidth,
                    position: position,
                    thumbnail: snapshot.isCaptureActive ? snapshot.thumbnailsByWindowID[windowID] : nil,
                    isSelected: isSelected,
                    isHovered: isHovered,
                    isClosing: isClosing,
                    isDarkMode: snapshot.isDarkMode,
                    reduceMotion: snapshot.reduceMotion,
                    edgeEffect: isCompositeEntering ? .none : edgeEffect,
                    shouldAnimateStep: shouldAnimateStep,
                    duration: slideDuration,
                    timingFunction: easeOutTiming,
                    scale: scale
                )

                updateOverlayNodeAppearanceAndPosition(
                    node: overlayNode,
                    item: item,
                    presentation: presentation,
                    slotRect: slotRect,
                    startAxisOrigin: startAxisForOverlay,
                    targetAxisOrigin: cardAxisOrigin,
                    position: position,
                    icon: presentation.showsOverlayAppIcon ? snapshot.iconsByPID[item.result.entry.pid] : nil,
                    badgeLabel: presentation.showsOverlayBadge ? snapshot.badgesByWindowID[windowID] : nil,
                    isSelected: isSelected,
                    isDarkMode: snapshot.isDarkMode,
                    titleTruncationMode: snapshot.titleTruncationMode,
                    language: snapshot.language,
                    edgeEffect: isCompositeEntering ? .none : edgeEffect,
                    reduceMotion: snapshot.reduceMotion,
                    shouldAnimateStep: shouldAnimateStep,
                    duration: slideDuration,
                    timingFunction: easeOutTiming,
                    scale: scale
                )

                // 個別不透明度フェードイン中は独立合成レイヤーで描画し、通常レイヤー側は完了まで透過させる
                if isCompositeEntering {
                    captureNode.slotLayer.opacity = 0
                    overlayNode.slotLayer.opacity = 0
                } else {
                    captureNode.slotLayer.opacity = 1
                    overlayNode.slotLayer.opacity = 1
                }
            }
        }

        hitTestCards = nextHitTestCards

        // 表示対象から外れたカードノードをプールから解放（終了スピナーも確実に停止・除去）
        for windowID in Array(captureCardNodes.keys) where !activeWindowIDs.contains(windowID) {
            if let removed = captureCardNodes.removeValue(forKey: windowID) {
                removeClosingSpinner(from: removed)
                removed.slotLayer.removeAllAnimations()
                removed.perspectiveLayer.removeAllAnimations()
                removed.slotLayer.removeFromSuperlayer()
            }
        }
        for windowID in Array(overlayCardNodes.keys) where !activeWindowIDs.contains(windowID) {
            if let removed = overlayCardNodes.removeValue(forKey: windowID) {
                removed.slotLayer.removeAllAnimations()
                removed.slotLayer.removeFromSuperlayer()
            }
        }

        // 6. 退場カード・個別登場カードの独立単一合成レイヤー（二重透け防止）を投入する
        if let activeTransition {
            spawnCompositeTransitionNodes(
                transition: activeTransition,
                startSlideOffset: startSlideOffset,
                previousCardAxisByWindowID: previousCardAxisByWindowID,
                snapshot: snapshot,
                duration: slideDuration,
                timingFunction: easeOutTiming,
                scale: scale
            )
        } else if !shouldAnimateStep {
            clearCompositeTransitionNodes()
        }

        CATransaction.commit()
    }

    /// すべてのレイヤー参照・アニメーション・スピナー・トラッキングエリア・キャッシュを安全に解放する
    func cleanup() {
        clearHoverIfNeeded()
        hitTestCards.removeAll()
        lastAppliedStepSequence = 0
        lastAppliedPosition = nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        spotlightLayer.removeAllAnimations()
        fadeMaskLayer.removeAllAnimations()

        for node in groupBackdropNodes.values {
            node.layer.removeAllAnimations()
            node.layer.removeFromSuperlayer()
        }
        groupBackdropNodes.removeAll()

        for node in captureCardNodes.values {
            removeClosingSpinner(from: node)
            node.slotLayer.removeAllAnimations()
            node.perspectiveLayer.removeAllAnimations()
            node.slotLayer.removeFromSuperlayer()
        }
        captureCardNodes.removeAll()

        for node in overlayCardNodes.values {
            node.slotLayer.removeAllAnimations()
            node.slotLayer.removeFromSuperlayer()
        }
        overlayCardNodes.removeAll()

        for node in groupOverlayIconNodes.values {
            node.containerLayer.removeAllAnimations()
            node.containerLayer.removeFromSuperlayer()
        }
        groupOverlayIconNodes.removeAll()

        clearCompositeTransitionNodes()
        CATransaction.commit()

        if let activeTrackingArea {
            removeTrackingArea(activeTrackingArea)
            self.activeTrackingArea = nil
        }
        assetCache.clear()
    }

    /// 3D キャプチャまたはグループ透過背面枠のマスクレイヤーへ奥行きフェードスタイルを適用する
    /// - Parameters:
    ///   - maskLayer: 更新対象の `CAGradientLayer` マスク
    ///   - style: 適用する奥行きフェードスタイル
    ///   - bounds: マスク対象レイヤーのローカル矩形
    private func applyDepthFadeMask(
        _ maskLayer: CAGradientLayer,
        style: SwitcherStageManagerDepthFadeStyle,
        bounds: CGRect
    ) {
        maskLayer.frame = bounds
        maskLayer.startPoint = style.startPoint
        maskLayer.endPoint = style.endPoint
        maskLayer.colors = style.stops.map {
            NSColor.black.withAlphaComponent(CGFloat($0.opacity)).cgColor
        }
        maskLayer.locations = style.stops.map { NSNumber(value: $0.location) }
    }

    /// ビューポート両端の S 字ソフトフェードグラデーションマスクを更新する
    private func updateFadeMask(
        on rootLayer: CALayer,
        viewportRect: CGRect,
        fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry,
        position: StageManagerPosition
    ) {
        let stops = SwitcherStageManagerLayout.drumRollMaskStops(for: fadeGeometry)
        guard !stops.isEmpty else {
            rootLayer.mask = nil
            return
        }

        fadeMaskLayer.frame = viewportRect
        fadeMaskLayer.colors = stops.map { NSColor.black.withAlphaComponent(CGFloat($0.opacity)).cgColor }
        fadeMaskLayer.locations = stops.map { NSNumber(value: $0.location) }
        if position.isHorizontal {
            fadeMaskLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
            fadeMaskLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        } else {
            fadeMaskLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
            fadeMaskLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        }
        if rootLayer.mask !== fadeMaskLayer {
            rootLayer.mask = fadeMaskLayer
        }
    }

    /// 選択カード主軸中央へ固定配置するアクセントインジケーターバーを更新する
    private func updateSpotlightLayer(
        layout: SwitcherStageManagerDrumRollLayout,
        panelWidth: CGFloat,
        position: StageManagerPosition,
        isDarkMode: Bool
    ) {
        guard let spotlight = SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: layout) else {
            spotlightLayer.isHidden = true
            return
        }

        let barRect = StageManagerDrumRollCALayerGeometry.spotlightBarFrame(
            spotlight: spotlight,
            panelWidth: panelWidth,
            position: position
        )
        let cornerRadius = min(barRect.width, barRect.height) / 2.0
        spotlightLayer.isHidden = false
        spotlightLayer.bounds = CGRect(origin: .zero, size: barRect.size)
        spotlightLayer.position = barRect.origin
        spotlightLayer.cornerRadius = cornerRadius
        spotlightLayer.backgroundColor = NSColor.controlAccentColor.cgColor
        spotlightLayer.shadowColor = NSColor.controlAccentColor.cgColor
        spotlightLayer.shadowOpacity = isDarkMode ? 0.45 : 0.30
        spotlightLayer.shadowRadius = 3
        spotlightLayer.shadowOffset = .zero
        spotlightLayer.shadowPath = CGPath(
            roundedRect: CGRect(origin: .zero, size: barRect.size),
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
    }

    /// 背面 3D キャプチャノードの見た目・3D 変換・スピナー・GPU アニメーションを更新する
    private func updateCaptureNodeAppearanceAndTransform(
        node: CardCaptureNode,
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        isMultiWindowGroup: Bool,
        slotRect: CGRect,
        startAxisOrigin: CGFloat,
        targetAxisOrigin: CGFloat,
        viewportExtent: CGFloat,
        panelWidth: CGFloat,
        position: StageManagerPosition,
        thumbnail: NSImage?,
        isSelected: Bool,
        isHovered: Bool,
        isClosing: Bool,
        isDarkMode: Bool,
        reduceMotion: Bool,
        edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect,
        shouldAnimateStep: Bool,
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction,
        scale: CGFloat
    ) {
        let visualState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: isSelected,
            isHovered: isHovered,
            reduceMotion: reduceMotion
        )
        let maxPreviewWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: panelWidth,
            isMultiWindowGroup: isMultiWindowGroup,
            position: position
        )
        let thumbRect = StageManagerDrumRollCALayerGeometry.thumbnailFrameInCard(
            cardSize: slotRect.size,
            presentation: presentation,
            imageSize: thumbnail?.size,
            maxPreviewWidth: maxPreviewWidth,
            position: position
        )
        let thumbLocalRect = CGRect(origin: .zero, size: thumbRect.size)

        // スロット位置とサイズを適用する
        node.slotLayer.bounds = CGRect(origin: .zero, size: slotRect.size)
        node.slotLayer.position = slotRect.origin
        node.slotLayer.transform = CATransform3DIdentity

        // 3D 射影＋選択拡大対象レイヤーの配置と `shadowPath` 事前指定シャドウを更新する
        node.perspectiveLayer.bounds = thumbLocalRect
        node.perspectiveLayer.position = thumbRect.origin
        node.perspectiveLayer.shadowColor = NSColor.black.cgColor
        node.perspectiveLayer.shadowOpacity = isSelected ? 0.38 : 0.28
        node.perspectiveLayer.shadowRadius = visualState.shadowRadius
        switch position {
        case .left:
            node.perspectiveLayer.shadowOffset = CGSize(width: 2, height: visualState.shadowYOffset)
        case .right:
            node.perspectiveLayer.shadowOffset = CGSize(width: -2, height: visualState.shadowYOffset)
        case .top:
            node.perspectiveLayer.shadowOffset = CGSize(width: 0, height: visualState.shadowYOffset)
        case .bottom:
            node.perspectiveLayer.shadowOffset = CGSize(width: 0, height: -visualState.shadowYOffset)
        }
        node.perspectiveLayer.shadowPath = CGPath(
            roundedRect: thumbLocalRect,
            cornerWidth: 8.5,
            cornerHeight: 8.5,
            transform: nil
        )

        node.contentLayer.frame = thumbLocalRect
        applyDepthFadeMask(
            node.depthFadeMaskLayer,
            style: SwitcherStageManagerDepthFadeStyle.resolveForCard(
                isSelected: isSelected,
                isHovered: isHovered,
                position: position
            ),
            bounds: thumbLocalRect
        )
        node.imageLayer.frame = thumbLocalRect
        node.imageLayer.contentsScale = scale

        // サムネイル実画像または静止型スケルトン画像を適用する（差分時のみ再設定）
        if let thumbnail {
            let needsImageRefresh = node.wasSkeleton
                || node.lastThumbnailRef !== thumbnail
                || node.lastThumbnailSize != thumbRect.size
            if needsImageRefresh {
                var proposed = CGRect(origin: .zero, size: thumbnail.size)
                node.imageLayer.contents = thumbnail.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
                node.lastThumbnailRef = thumbnail
                node.wasSkeleton = false
                node.lastThumbnailSize = thumbRect.size
            }
        } else {
            let needsSkeletonRefresh = !node.wasSkeleton
                || node.lastIsDarkMode != isDarkMode
                || node.lastIsSelected != isSelected
                || node.lastThumbnailSize != thumbRect.size
            if needsSkeletonRefresh {
                node.imageLayer.contents = assetCache.skeletonImage(
                    size: thumbRect.size,
                    isDarkMode: isDarkMode,
                    isSelected: isSelected,
                    scale: scale
                )
                node.lastThumbnailRef = nil
                node.wasSkeleton = true
                node.lastThumbnailSize = thumbRect.size
            }
        }

        // 外側・内側枠線（選択・ホバー・通常）を更新する
        node.outerBorderLayer.frame = thumbLocalRect
        if isSelected {
            node.outerBorderLayer.borderColor = NSColor.controlAccentColor.cgColor
            node.outerBorderLayer.borderWidth = 2.2
            node.innerBorderLayer.isHidden = false
            node.innerBorderLayer.frame = thumbLocalRect.insetBy(dx: 1.75, dy: 1.75)
            node.innerBorderLayer.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
            node.innerBorderLayer.borderWidth = 1.0
        } else if isHovered {
            node.outerBorderLayer.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
            node.outerBorderLayer.borderWidth = 1.4
            node.innerBorderLayer.isHidden = true
        } else {
            node.outerBorderLayer.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
            node.outerBorderLayer.borderWidth = 0.75
            node.innerBorderLayer.isHidden = true
        }

        // 終了処理中の暗色幕と `NSProgressIndicator` スピナーを同期する
        node.closingBackdropLayer.frame = thumbLocalRect
        node.closingBackdropLayer.isHidden = !isClosing
        if isClosing {
            ensureClosingSpinner(
                on: node,
                cardOriginInHost: slotRect.origin,
                thumbRectInCard: thumbRect
            )
        } else {
            removeClosingSpinner(from: node)
        }

        // 共通消失点 3D 射影＋選択拡大行列を目標状態へ設定する
        let targetThumbCenterOnAxis: CGFloat = position.isHorizontal
            ? (targetAxisOrigin + thumbRect.midX)
            : (targetAxisOrigin + thumbRect.midY)
        let startThumbCenterOnAxis: CGFloat = position.isHorizontal
            ? (startAxisOrigin + thumbRect.midX)
            : (startAxisOrigin + thumbRect.midY)
        let startScale = node.lastScale
        let targetTransform = StageManagerDrumRollCALayerGeometry.cardCaptureTransform3D(
            elementSize: thumbRect.size,
            elementCenterOnAxis: targetThumbCenterOnAxis,
            viewportExtent: viewportExtent,
            rotationDegrees: visualState.rotationDegrees,
            scale: visualState.scale,
            position: position,
            rotationAxisInset: 0
        )
        node.perspectiveLayer.transform = targetTransform

        // キー移動時は単一ターン内で GPU アニメーションを発行する
        if shouldAnimateStep {
            if abs(startAxisOrigin - targetAxisOrigin) > 0.25 {
                let startOrigin = replaceAxisOrigin(
                    in: slotRect.origin,
                    value: startAxisOrigin,
                    position: position
                )
                addPositionAnimation(
                    to: node.slotLayer,
                    from: startOrigin,
                    to: slotRect.origin,
                    duration: duration,
                    timingFunction: timingFunction
                )
            }
            if abs(startThumbCenterOnAxis - targetThumbCenterOnAxis) > 0.25
                || abs(startScale - visualState.scale) > 0.001 {
                let keyframes = StageManagerDrumRollCALayerGeometry.sampledCaptureTransformKeyframes(
                    elementSize: thumbRect.size,
                    startCenterOnAxis: startThumbCenterOnAxis,
                    endCenterOnAxis: targetThumbCenterOnAxis,
                    viewportExtent: viewportExtent,
                    rotationDegrees: visualState.rotationDegrees,
                    startScale: reduceMotion ? visualState.scale : startScale,
                    endScale: visualState.scale,
                    position: position,
                    rotationAxisInset: 0
                )
                addTransformKeyframeAnimation(
                    to: node.perspectiveLayer,
                    values: keyframes,
                    duration: duration,
                    timingFunction: timingFunction
                )
            }
            if edgeEffect.role != .none {
                let scaleKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeScaleKeyframes(
                    containerSize: slotRect.size,
                    effect: edgeEffect,
                    reduceMotion: reduceMotion,
                    position: position
                )
                addTransformKeyframeAnimation(
                    to: node.slotLayer,
                    values: scaleKeyframes,
                    duration: duration,
                    timingFunction: timingFunction,
                    key: "drumroll.edgeScale"
                )
                if edgeEffect.usesOpacityFade {
                    let opacityKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeOpacityKeyframes(
                        effect: edgeEffect
                    )
                    addOpacityKeyframeAnimation(
                        to: node.slotLayer,
                        values: opacityKeyframes,
                        duration: duration,
                        timingFunction: timingFunction
                    )
                }
            }
        } else {
            node.slotLayer.removeAnimation(forKey: "drumroll.position")
            node.slotLayer.removeAnimation(forKey: "drumroll.edgeScale")
            node.slotLayer.removeAnimation(forKey: "drumroll.opacity")
            // 選択変更のみ（ホバー・ウィンドウ終了に伴う選択切替）で Reduce Motion OFF の場合は滑らかに拡大補間
            if !reduceMotion && abs(startScale - visualState.scale) > 0.001 {
                let keyframes = StageManagerDrumRollCALayerGeometry.sampledCaptureTransformKeyframes(
                    elementSize: thumbRect.size,
                    startCenterOnAxis: targetThumbCenterOnAxis,
                    endCenterOnAxis: targetThumbCenterOnAxis,
                    viewportExtent: viewportExtent,
                    rotationDegrees: visualState.rotationDegrees,
                    startScale: startScale,
                    endScale: visualState.scale,
                    position: position,
                    rotationAxisInset: 0
                )
                addTransformKeyframeAnimation(
                    to: node.perspectiveLayer,
                    values: keyframes,
                    duration: 0.14,
                    timingFunction: timingFunction
                )
            } else {
                node.perspectiveLayer.removeAnimation(forKey: "drumroll.transform")
            }
        }

        node.lastAxisOrigin = targetAxisOrigin
        node.lastThumbLocalCenterOnAxis = position.isHorizontal ? thumbRect.midX : thumbRect.midY
        node.lastScale = visualState.scale
        node.lastIsSelected = isSelected
        node.lastIsDarkMode = isDarkMode
    }

    /// 前面 2D オーバーレイノード（単体アプリアイコン＋通知バッジ＋タイトルカプセル）を更新・GPU アニメーション投入する
    private func updateOverlayNodeAppearanceAndPosition(
        node: CardOverlayNode,
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        slotRect: CGRect,
        startAxisOrigin: CGFloat,
        targetAxisOrigin: CGFloat,
        position: StageManagerPosition,
        icon: NSImage?,
        badgeLabel: String?,
        isSelected: Bool,
        isDarkMode: Bool,
        titleTruncationMode: WindowTitleTruncationMode,
        language: ResolvedAppLanguage,
        edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect,
        reduceMotion: Bool,
        shouldAnimateStep: Bool,
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction,
        scale: CGFloat
    ) {
        node.slotLayer.bounds = CGRect(origin: .zero, size: slotRect.size)
        node.slotLayer.position = slotRect.origin
        node.slotLayer.transform = CATransform3DIdentity

        let iconSize = SwitcherStageManagerLayout.overlayAppIconSize
        let spacing = SwitcherStageManagerLayout.overlayIconTitleSpacing
        let bottomInset: CGFloat = 2

        if presentation.showsOverlayAppIcon {
            node.iconShadowLayer.isHidden = false
            configureOverlayIconLayers(
                iconShadowLayer: node.iconShadowLayer,
                iconImageLayer: node.iconImageLayer,
                badgeLayer: node.badgeLayer,
                icon: icon,
                badgeLabel: badgeLabel,
                isDarkMode: isDarkMode,
                scale: scale
            )
            let iconX: CGFloat = position.isTrailingAligned ? (slotRect.width - iconSize) : 0
            let iconY = slotRect.height - iconSize - bottomInset
            node.iconShadowLayer.position = CGPoint(x: iconX, y: iconY)
            if !node.badgeLayer.isHidden {
                let badgeSize = node.badgeLayer.bounds.size
                node.badgeLayer.position = CGPoint(
                    x: iconX + iconSize - badgeSize.width + 3,
                    y: iconY - 3
                )
            }
        } else {
            node.iconShadowLayer.isHidden = true
            node.badgeLayer.isHidden = true
        }

        // タイトルカプセルの配置幅と位置を算出する
        let iconReservedWidth: CGFloat = presentation.showsOverlayAppIcon ? (iconSize + spacing) : 0
        let availableTitleWidth = max(slotRect.width - iconReservedWidth - presentation.titlePillLeadingInset, 28)
        let titleText = item.result.entry.displayTitle(in: language)
        if let pill = assetCache.titlePillImage(
            title: titleText,
            isSelected: isSelected,
            truncationMode: titleTruncationMode,
            maxWidth: availableTitleWidth,
            scale: scale
        ) {
            node.titleShadowLayer.isHidden = false
            let pillSize = pill.size
            let pillRect = CGRect(origin: .zero, size: pillSize)
            let pillX: CGFloat
            if position.isTrailingAligned {
                pillX = slotRect.width - iconReservedWidth - presentation.titlePillLeadingInset - pillSize.width
            } else {
                pillX = iconReservedWidth + presentation.titlePillLeadingInset
            }
            let pillY = slotRect.height - pillSize.height - bottomInset
            node.titleShadowLayer.bounds = pillRect
            node.titleShadowLayer.position = CGPoint(x: pillX, y: pillY)
            node.titleShadowLayer.shadowPath = CGPath(
                roundedRect: pillRect,
                cornerWidth: pillSize.height / 2.0,
                cornerHeight: pillSize.height / 2.0,
                transform: nil
            )
            node.titleImageLayer.frame = pillRect
            node.titleImageLayer.contentsScale = scale
            node.titleImageLayer.contents = pill.image
        } else {
            node.titleShadowLayer.isHidden = true
        }

        if shouldAnimateStep {
            if abs(startAxisOrigin - targetAxisOrigin) > 0.25 {
                let startOrigin = replaceAxisOrigin(
                    in: slotRect.origin,
                    value: startAxisOrigin,
                    position: position
                )
                addPositionAnimation(
                    to: node.slotLayer,
                    from: startOrigin,
                    to: slotRect.origin,
                    duration: duration,
                    timingFunction: timingFunction
                )
            }
            if edgeEffect.role != .none {
                let scaleKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeScaleKeyframes(
                    containerSize: slotRect.size,
                    effect: edgeEffect,
                    reduceMotion: reduceMotion,
                    position: position
                )
                addTransformKeyframeAnimation(
                    to: node.slotLayer,
                    values: scaleKeyframes,
                    duration: duration,
                    timingFunction: timingFunction,
                    key: "drumroll.edgeScale"
                )
                if edgeEffect.usesOpacityFade {
                    let opacityKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeOpacityKeyframes(
                        effect: edgeEffect
                    )
                    addOpacityKeyframeAnimation(
                        to: node.slotLayer,
                        values: opacityKeyframes,
                        duration: duration,
                        timingFunction: timingFunction
                    )
                }
            }
        } else {
            node.slotLayer.removeAnimation(forKey: "drumroll.position")
            node.slotLayer.removeAnimation(forKey: "drumroll.edgeScale")
            node.slotLayer.removeAnimation(forKey: "drumroll.opacity")
        }

        node.lastAxisOrigin = targetAxisOrigin
    }

    /// アプリアイコンおよび通知バッジのサブレイヤーを設定する
    private func configureOverlayIconLayers(
        iconShadowLayer: CALayer,
        iconImageLayer: CALayer,
        badgeLayer: CALayer,
        icon: NSImage?,
        badgeLabel: String?,
        isDarkMode: Bool,
        scale: CGFloat
    ) {
        let iconSize = SwitcherStageManagerLayout.overlayAppIconSize
        let iconRect = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
        iconShadowLayer.bounds = iconRect
        iconShadowLayer.shadowPath = CGPath(
            roundedRect: iconRect,
            cornerWidth: 7.5,
            cornerHeight: 7.5,
            transform: nil
        )
        iconImageLayer.frame = iconRect
        iconImageLayer.contentsScale = scale
        if let icon {
            var proposed = CGRect(origin: .zero, size: CGSize(width: iconSize * scale, height: iconSize * scale))
            iconImageLayer.contents = icon.cgImage(forProposedRect: &proposed, context: nil, hints: nil)
        } else {
            iconImageLayer.contents = assetCache.fallbackAppIconImage(isDarkMode: isDarkMode, scale: scale)
        }

        if let badgeLabel, let badge = assetCache.badgeImage(label: badgeLabel, scale: scale) {
            badgeLayer.isHidden = false
            badgeLayer.bounds = CGRect(origin: .zero, size: badge.size)
            badgeLayer.contentsScale = scale
            badgeLayer.contents = badge.image
            badgeLayer.position = CGPoint(
                x: iconSize - badge.size.width + 3,
                y: -3
            )
        } else {
            badgeLayer.isHidden = true
            badgeLayer.contents = nil
        }
    }

    /// 退場カードおよび個別フェードイン中の登場カードを単一合成ノード（`allowsGroupOpacity = true`）で生成し GPU アニメーションさせる
    /// - Parameters:
    ///   - transition: 適用するドラムロール遷移モデル
    ///   - startSlideOffset: 現在ステップの開始スライドオフセット
    ///   - previousCardAxisByWindowID: 同一ステップで通常ノードを更新する直前の各ウィンドウ実表示主軸座標マップ
    ///   - snapshot: 現在の描画スナップショット
    ///   - duration: アニメーション時間（秒）
    ///   - timingFunction: タイミング関数
    ///   - scale: バッキングスケール
    private func spawnCompositeTransitionNodes(
        transition: SwitcherStageManagerDrumRollTransition,
        startSlideOffset: CGFloat,
        previousCardAxisByWindowID: [String: CGFloat],
        snapshot: StageManagerDrumRollRenderSnapshot,
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction,
        scale: CGFloat
    ) {
        clearCompositeTransitionNodes()

        let position = snapshot.position
        let viewportExtent = snapshot.layout.viewportHeight

        // 1. 退場カード
        if let exitingCard = transition.exitingCard {
            transitionNodeToken &+= 1
            let token = transitionNodeToken
            let windowID = exitingCard.result.entry.id
            let isMultiGroup = !transition.exitingCardPresentation.showsOverlayAppIcon
            let stepDistance = snapshot.lastSelectionStepDirection >= 0
                ? snapshot.layout.forwardStepDistance
                : snapshot.layout.backwardStepDistance
            let exitingAxisRange = StageManagerDrumRollCALayerGeometry.resolveExitingCardAxisRange(
                previousPresentedAxis: previousCardAxisByWindowID[windowID],
                transitionTargetAxis: transition.exitingCardTargetY,
                startSlideOffset: startSlideOffset,
                stepDistance: stepDistance,
                direction: snapshot.lastSelectionStepDirection
            )
            let startAxis = exitingAxisRange.start
            let targetAxis = exitingAxisRange.target
            latestExitingCardAnimationAxisRangeForTesting = (
                windowID: windowID,
                start: startAxis,
                target: targetAxis
            )
            let targetSlotRect = StageManagerDrumRollCALayerGeometry.cardSlotFrame(
                axisOrigin: targetAxis,
                isMultiWindowGroup: isMultiGroup,
                panelWidth: snapshot.panelWidth,
                position: position
            )
            let localSlotRect = CGRect(origin: .zero, size: targetSlotRect.size)
            let node = CompositeTransitionCardNode(token: token, windowID: windowID)
            node.slotLayer.bounds = localSlotRect
            node.slotLayer.position = targetSlotRect.origin
            compositeTransitionContainerLayer.addSublayer(node.slotLayer)
            exitingTransitionNodes[token] = node

            let exitingEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                role: .exiting,
                usesOpacityFade: transition.usesExitingOpacity,
                scaleIntensity: 1.0
            )
            configureCompositeNodeChildren(
                node: node,
                item: exitingCard,
                presentation: transition.exitingCardPresentation,
                isMultiWindowGroup: isMultiGroup,
                localSlotRect: localSlotRect,
                startAxisOrigin: startAxis,
                targetAxisOrigin: targetAxis,
                viewportExtent: viewportExtent,
                snapshot: snapshot,
                isSelected: false,
                duration: duration,
                timingFunction: timingFunction,
                scale: scale
            )

            let startOrigin = replaceAxisOrigin(in: targetSlotRect.origin, value: startAxis, position: position)
            addPositionAnimation(
                to: node.slotLayer,
                from: startOrigin,
                to: targetSlotRect.origin,
                duration: duration,
                timingFunction: timingFunction
            )
            let scaleKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeScaleKeyframes(
                containerSize: localSlotRect.size,
                effect: exitingEffect,
                reduceMotion: snapshot.reduceMotion,
                position: position
            )
            addTransformKeyframeAnimation(
                to: node.slotLayer,
                values: scaleKeyframes,
                duration: duration,
                timingFunction: timingFunction,
                key: "drumroll.edgeScale"
            )
            if exitingEffect.usesOpacityFade {
                node.slotLayer.opacity = 0
                let opacityKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeOpacityKeyframes(
                    effect: exitingEffect
                )
                addOpacityKeyframeAnimation(
                    to: node.slotLayer,
                    values: opacityKeyframes,
                    duration: duration,
                    timingFunction: timingFunction
                )
            }

            // アニメーション完了後に一時退場ノードを安全に解放する
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
                guard let self, let finished = self.exitingTransitionNodes.removeValue(forKey: token) else {
                    return
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                finished.slotLayer.removeAllAnimations()
                finished.slotLayer.removeFromSuperlayer()
                CATransaction.commit()
            }
        }

        // 2. 個別半透明フェードイン中の登場カード
        if transition.usesCompositeEnteringCard,
           let enteringCard = transition.enteringCard,
           let enteringWindowID = transition.enteringWindowID {
            transitionNodeToken &+= 1
            let token = transitionNodeToken
            let isMultiGroup = !transition.enteringCardPresentation.showsOverlayAppIcon
            let targetAxis = transition.enteringCardTargetY
            let startAxis = targetAxis + startSlideOffset
            let targetSlotRect = StageManagerDrumRollCALayerGeometry.cardSlotFrame(
                axisOrigin: targetAxis,
                isMultiWindowGroup: isMultiGroup,
                panelWidth: snapshot.panelWidth,
                position: position
            )
            let localSlotRect = CGRect(origin: .zero, size: targetSlotRect.size)
            let node = CompositeTransitionCardNode(token: token, windowID: enteringWindowID)
            node.slotLayer.bounds = localSlotRect
            node.slotLayer.position = targetSlotRect.origin
            compositeTransitionContainerLayer.addSublayer(node.slotLayer)
            enteringCompositeNode = node

            let enteringEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                role: .entering,
                usesOpacityFade: transition.usesEnteringOpacity,
                scaleIntensity: 1.0
            )
            configureCompositeNodeChildren(
                node: node,
                item: enteringCard,
                presentation: transition.enteringCardPresentation,
                isMultiWindowGroup: isMultiGroup,
                localSlotRect: localSlotRect,
                startAxisOrigin: startAxis,
                targetAxisOrigin: targetAxis,
                viewportExtent: viewportExtent,
                snapshot: snapshot,
                isSelected: enteringCard.index == snapshot.selectedIndex,
                duration: duration,
                timingFunction: timingFunction,
                scale: scale
            )

            let startOrigin = replaceAxisOrigin(in: targetSlotRect.origin, value: startAxis, position: position)
            addPositionAnimation(
                to: node.slotLayer,
                from: startOrigin,
                to: targetSlotRect.origin,
                duration: duration,
                timingFunction: timingFunction
            )
            let scaleKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeScaleKeyframes(
                containerSize: localSlotRect.size,
                effect: enteringEffect,
                reduceMotion: snapshot.reduceMotion,
                position: position
            )
            addTransformKeyframeAnimation(
                to: node.slotLayer,
                values: scaleKeyframes,
                duration: duration,
                timingFunction: timingFunction,
                key: "drumroll.edgeScale"
            )
            if enteringEffect.usesOpacityFade {
                node.slotLayer.opacity = 1
                let opacityKeyframes = StageManagerDrumRollCALayerGeometry.sampledEdgeOpacityKeyframes(
                    effect: enteringEffect
                )
                addOpacityKeyframeAnimation(
                    to: node.slotLayer,
                    values: opacityKeyframes,
                    duration: duration,
                    timingFunction: timingFunction
                )
            }

            // 登場完了後に独立合成ノードを除去し、通常レイヤー側の不透明度を 1 へ復帰させる
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
                guard let self, let current = self.enteringCompositeNode, current.token == token else {
                    return
                }
                self.enteringCompositeNode = nil
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                current.slotLayer.removeAllAnimations()
                current.slotLayer.removeFromSuperlayer()
                self.captureCardNodes[enteringWindowID]?.slotLayer.opacity = 1
                self.overlayCardNodes[enteringWindowID]?.slotLayer.opacity = 1
                CATransaction.commit()
            }
        }
    }

    /// 独立単一合成ノード内部のキャプチャ層＋オーバーレイ層を構築し 3D 射影キーフレームを付与する
    private func configureCompositeNodeChildren(
        node: CompositeTransitionCardNode,
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        isMultiWindowGroup: Bool,
        localSlotRect: CGRect,
        startAxisOrigin: CGFloat,
        targetAxisOrigin: CGFloat,
        viewportExtent: CGFloat,
        snapshot: StageManagerDrumRollRenderSnapshot,
        isSelected: Bool,
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction,
        scale: CGFloat
    ) {
        let windowID = item.result.entry.id
        let position = snapshot.position
        let visualState = SwitcherStageManagerCardVisualState.resolve(
            isSelected: isSelected,
            isHovered: false,
            reduceMotion: snapshot.reduceMotion
        )
        let maxPreviewWidth = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: snapshot.panelWidth,
            isMultiWindowGroup: isMultiWindowGroup,
            position: position
        )
        let thumbnail = snapshot.isCaptureActive ? snapshot.thumbnailsByWindowID[windowID] : nil
        let thumbRect = StageManagerDrumRollCALayerGeometry.thumbnailFrameInCard(
            cardSize: localSlotRect.size,
            presentation: presentation,
            imageSize: thumbnail?.size,
            maxPreviewWidth: maxPreviewWidth,
            position: position
        )

        updateCaptureNodeAppearanceAndTransform(
            node: node.captureNode,
            item: item,
            presentation: presentation,
            isMultiWindowGroup: isMultiWindowGroup,
            slotRect: localSlotRect,
            startAxisOrigin: 0,
            targetAxisOrigin: 0,
            viewportExtent: viewportExtent,
            panelWidth: snapshot.panelWidth,
            position: position,
            thumbnail: thumbnail,
            isSelected: isSelected,
            isHovered: false,
            isClosing: false,
            isDarkMode: snapshot.isDarkMode,
            reduceMotion: snapshot.reduceMotion,
            edgeEffect: .none,
            shouldAnimateStep: false,
            duration: duration,
            timingFunction: timingFunction,
            scale: scale
        )

        // 単一合成カード自身は外側 `node.slotLayer` で移動するため、3D 射影のみグローバル座標基準で追従させる
        let startThumbCenter = position.isHorizontal
            ? (startAxisOrigin + thumbRect.midX)
            : (startAxisOrigin + thumbRect.midY)
        let targetThumbCenter = position.isHorizontal
            ? (targetAxisOrigin + thumbRect.midX)
            : (targetAxisOrigin + thumbRect.midY)
        let finalTransform = StageManagerDrumRollCALayerGeometry.cardCaptureTransform3D(
            elementSize: thumbRect.size,
            elementCenterOnAxis: targetThumbCenter,
            viewportExtent: viewportExtent,
            rotationDegrees: visualState.rotationDegrees,
            scale: visualState.scale,
            position: position,
            rotationAxisInset: 0
        )
        node.captureNode.perspectiveLayer.transform = finalTransform
        if abs(startThumbCenter - targetThumbCenter) > 0.25 {
            let keyframes = StageManagerDrumRollCALayerGeometry.sampledCaptureTransformKeyframes(
                elementSize: thumbRect.size,
                startCenterOnAxis: startThumbCenter,
                endCenterOnAxis: targetThumbCenter,
                viewportExtent: viewportExtent,
                rotationDegrees: visualState.rotationDegrees,
                startScale: visualState.scale,
                endScale: visualState.scale,
                position: position,
                rotationAxisInset: 0
            )
            addTransformKeyframeAnimation(
                to: node.captureNode.perspectiveLayer,
                values: keyframes,
                duration: duration,
                timingFunction: timingFunction
            )
        }

        updateOverlayNodeAppearanceAndPosition(
            node: node.overlayNode,
            item: item,
            presentation: presentation,
            slotRect: localSlotRect,
            startAxisOrigin: 0,
            targetAxisOrigin: 0,
            position: position,
            icon: presentation.showsOverlayAppIcon ? snapshot.iconsByPID[item.result.entry.pid] : nil,
            badgeLabel: presentation.showsOverlayBadge ? snapshot.badgesByWindowID[windowID] : nil,
            isSelected: isSelected,
            isDarkMode: snapshot.isDarkMode,
            titleTruncationMode: snapshot.titleTruncationMode,
            language: snapshot.language,
            edgeEffect: .none,
            reduceMotion: snapshot.reduceMotion,
            shouldAnimateStep: false,
            duration: duration,
            timingFunction: timingFunction,
            scale: scale
        )
    }

    /// 残存中の独立退場・登場合成ノードをすべて解放する
    private func clearCompositeTransitionNodes() {
        for node in exitingTransitionNodes.values {
            node.slotLayer.removeAllAnimations()
            node.slotLayer.removeFromSuperlayer()
        }
        exitingTransitionNodes.removeAll()
        latestExitingCardAnimationAxisRangeForTesting = nil

        if let entering = enteringCompositeNode {
            entering.slotLayer.removeAllAnimations()
            entering.slotLayer.removeFromSuperlayer()
            enteringCompositeNode = nil
        }
    }

    /// 終了処理中カードの中央へ `NSProgressIndicator` スピナーを配置・開始する
    private func ensureClosingSpinner(
        on node: CardCaptureNode,
        cardOriginInHost: CGPoint,
        thumbRectInCard: CGRect
    ) {
        let spinnerSize: CGFloat = 24
        let spinnerFrame = CGRect(
            x: cardOriginInHost.x + thumbRectInCard.midX - spinnerSize / 2.0,
            y: cardOriginInHost.y + thumbRectInCard.midY - spinnerSize / 2.0,
            width: spinnerSize,
            height: spinnerSize
        )
        if let existing = node.closingSpinner {
            existing.frame = spinnerFrame
            return
        }
        let spinner = NSProgressIndicator(frame: spinnerFrame)
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isIndeterminate = true
        spinner.appearance = NSAppearance(named: .darkAqua)
        spinner.startAnimation(nil)
        addSubview(spinner)
        node.closingSpinner = spinner
    }

    /// カードから終了スピナーを停止・除去する
    private func removeClosingSpinner(from node: CardCaptureNode) {
        guard let spinner = node.closingSpinner else { return }
        spinner.stopAnimation(nil)
        spinner.removeFromSuperview()
        node.closingSpinner = nil
    }

    /// レイヤーの現在表示中（`presentation()`）主軸開始座標を取得する（未レンダー時は `fallback` を返す）
    private func currentPresentedAxisOrigin(
        for layer: CALayer,
        fallback: CGFloat,
        position: StageManagerPosition
    ) -> CGFloat {
        if let presented = layer.presentation() {
            return axisOrigin(of: presented.position, position: position)
        }
        return fallback
    }

    /// 矩形から配置軸に応じた開始座標（横配置は `minX`、縦配置は `minY`）を取り出す
    private func axisOrigin(of rect: CGRect, position: StageManagerPosition) -> CGFloat {
        position.isHorizontal ? rect.minX : rect.minY
    }

    /// 座標点から配置軸に応じた値（横配置は `x`、縦配置は `y`）を取り出す
    private func axisOrigin(of point: CGPoint, position: StageManagerPosition) -> CGFloat {
        position.isHorizontal ? point.x : point.y
    }

    /// 矩形から配置軸に応じたサイズ（横配置は `width`、縦配置は `height`）を取り出す
    private func axisExtent(of rect: CGRect, position: StageManagerPosition) -> CGFloat {
        position.isHorizontal ? rect.width : rect.height
    }

    /// 座標点の主軸成分のみ指定値へ差し替える
    private func replaceAxisOrigin(
        in point: CGPoint,
        value: CGFloat,
        position: StageManagerPosition
    ) -> CGPoint {
        position.isHorizontal
            ? CGPoint(x: value, y: point.y)
            : CGPoint(x: point.x, y: value)
    }

    /// レイヤーへ GPU 主導の位置遷移 `CABasicAnimation` を追加する
    private func addPositionAnimation(
        to layer: CALayer,
        from: CGPoint,
        to: CGPoint,
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction
    ) {
        let animation = CABasicAnimation(keyPath: "position")
        animation.fromValue = NSValue(point: from)
        animation.toValue = NSValue(point: to)
        animation.duration = duration
        animation.timingFunction = timingFunction
        animation.isRemovedOnCompletion = true
        layer.add(animation, forKey: "drumroll.position")
    }

    /// レイヤーへ GPU 主導の `CATransform3D` キーフレームアニメーションを追加する
    private func addTransformKeyframeAnimation(
        to layer: CALayer,
        values: [CATransform3D],
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction,
        key: String = "drumroll.transform"
    ) {
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = values.map { NSValue(caTransform3D: $0) }
        animation.duration = duration
        animation.timingFunction = timingFunction
        animation.calculationMode = .linear
        animation.isRemovedOnCompletion = true
        layer.add(animation, forKey: key)
    }

    /// レイヤーへ GPU 主導の対称 S 字不透明度キーフレームアニメーションを追加する
    private func addOpacityKeyframeAnimation(
        to layer: CALayer,
        values: [Double],
        duration: TimeInterval,
        timingFunction: CAMediaTimingFunction
    ) {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = values.map { NSNumber(value: $0) }
        animation.duration = duration
        animation.timingFunction = timingFunction
        animation.calculationMode = .linear
        animation.isRemovedOnCompletion = true
        layer.add(animation, forKey: "drumroll.opacity")
    }
}

/// Core Animation（`CALayer`）ベースのステージマネージャ型ドラムロールを SwiftUI ビュー階層へ統合する `NSViewRepresentable` ラッパー
internal struct StageManagerDrumRollCALayerView: NSViewRepresentable {
    /// 描画対象のドラムロールスナップショット
    let snapshot: StageManagerDrumRollRenderSnapshot
    /// マウスホバー状態変化時のコールバック
    let onHoverChanged: (String, Bool) -> Void
    /// カードクリック時の直接選択・確定コールバック
    let onSelectAndActivate: (Int) -> Void

    /// AppKit ホストビューを生成する
    /// - Parameter context: `NSViewRepresentable` コンテキスト
    /// - Returns: 構成済みの `StageManagerDrumRollHostView`
    func makeNSView(context: Context) -> StageManagerDrumRollHostView {
        let view = StageManagerDrumRollHostView(
            frame: CGRect(origin: .zero, size: snapshot.viewportSize)
        )
        view.onHoverChanged = onHoverChanged
        view.onSelectAndActivate = onSelectAndActivate
        view.apply(snapshot: snapshot)
        return view
    }

    /// SwiftUI 状態更新時に同一ターン内でホストビューへ差分適用・GPU アニメーション発行を行う
    /// - Parameters:
    ///   - nsView: 既存の `StageManagerDrumRollHostView`
    ///   - context: `NSViewRepresentable` コンテキスト
    func updateNSView(_ nsView: StageManagerDrumRollHostView, context: Context) {
        nsView.onHoverChanged = onHoverChanged
        nsView.onSelectAndActivate = onSelectAndActivate
        nsView.apply(snapshot: snapshot)
    }

    /// ビュー破棄時にレイヤー参照・アニメーション・スピナー・トラッキングエリアを確実に解放する
    /// - Parameters:
    ///   - nsView: 破棄対象の `StageManagerDrumRollHostView`
    ///   - coordinator: Coordinator
    static func dismantleNSView(_ nsView: StageManagerDrumRollHostView, coordinator: ()) {
        nsView.cleanup()
    }
}
