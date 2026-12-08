import CoreGraphics
import Foundation
import QuartzCore

/// ステージマネージャ型カード 1 枚に適用する 3D 傾き・拡大率・影の視覚状態を表す値型
public struct SwitcherStageManagerCardVisualState: Equatable, Sendable {
    /// Y 軸まわりの 3D 回転角度（度・正の値で左辺が手前、右辺が奥へ傾くステージマネージャ風パース）
    public let rotationDegrees: Double

    /// カードの拡大率
    public let scale: CGFloat

    /// カード外側のドロップシャドウ半径（ポイント）
    public let shadowRadius: CGFloat

    /// カード外側のドロップシャドウ垂直オフセット（ポイント）
    public let shadowYOffset: CGFloat

    /// カード視覚状態を初期化する
    /// - Parameters:
    ///   - rotationDegrees: Y 軸まわりの 3D 回転角度（度）
    ///   - scale: カードの拡大率
    ///   - shadowRadius: ドロップシャドウ半径（ポイント）
    ///   - shadowYOffset: ドロップシャドウ垂直オフセット（ポイント）
    public init(
        rotationDegrees: Double,
        scale: CGFloat,
        shadowRadius: CGFloat,
        shadowYOffset: CGFloat
    ) {
        self.rotationDegrees = rotationDegrees
        self.scale = scale
        self.shadowRadius = shadowRadius
        self.shadowYOffset = shadowYOffset
    }

    /// 選択状態・ホバー状態・OS の視差効果軽減設定からカードの視覚状態を算出する
    /// サムネイル移動時に大きさや奥行きが変わってぎこちなく見えないよう、拡大率（1.0 倍）と 3D 傾き角度は状態間で一定に保ち、
    /// 選択・ホバーの区別は影の強さと枠線・タイトルハイライトで表現する
    /// - Parameters:
    ///   - isSelected: カードが現在選択中かどうか
    ///   - isHovered: マウスカーソルがカード上にあるかどうか
    ///   - reduceMotion: OS の「視差効果を減らす」設定が有効かどうか
    /// - Returns: 適用すべき 3D 傾き・スケール・影パラメータ
    public static func resolve(
        isSelected: Bool,
        isHovered: Bool,
        reduceMotion: Bool
    ) -> SwitcherStageManagerCardVisualState {
        let fixedRotationDegrees: Double = reduceMotion ? 14 : 22
        if reduceMotion {
            if isSelected {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: fixedRotationDegrees,
                    scale: 1.0,
                    shadowRadius: 12,
                    shadowYOffset: 4
                )
            }
            if isHovered {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: fixedRotationDegrees,
                    scale: 1.0,
                    shadowRadius: 9,
                    shadowYOffset: 4
                )
            }
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: 1.0,
                shadowRadius: 8,
                shadowYOffset: 4
            )
        }

        if isSelected {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: 1.0,
                shadowRadius: 14,
                shadowYOffset: 6
            )
        }
        if isHovered {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: 1.0,
                shadowRadius: 12,
                shadowYOffset: 5
            )
        }
        return SwitcherStageManagerCardVisualState(
            rotationDegrees: fixedRotationDegrees,
            scale: 1.0,
            shadowRadius: 10,
            shadowYOffset: 5
        )
    }
}

/// ステージマネージャ型一覧内に配置する個別ウィンドウカードのスナップショットモデル
public struct SwitcherStageManagerCardItem: Identifiable, Equatable, Sendable {
    /// 全体表示配列上の統一インデックス
    public let index: Int

    /// 表示対象のウィンドウ検索結果
    public let result: WindowSearchResult

    /// `ForEach` および `ScrollViewReader` で共通利用する一意識別子
    public var id: String {
        SwitcherStageManagerLayout.windowScrollID(for: result.id)
    }

    /// ウィンドウカード項目を初期化する
    /// - Parameters:
    ///   - index: 全体表示配列上の統一インデックス
    ///   - result: 表示対象のウィンドウ検索結果
    public init(index: Int, result: WindowSearchResult) {
        self.index = index
        self.result = result
    }
}

/// ステージマネージャ型一覧内の個別ウィンドウカードにおけるアイコン・タイトル配置ロールを表す値型
public struct SwitcherStageManagerCardPresentation: Equatable, Sendable {
    /// カード自身の左下にアプリアイコンを重ねて表示するかどうか（単体カード時のみ true）
    public let showsOverlayAppIcon: Bool

    /// カード自身の左下アプリアイコン右上に通知バッジを表示するかどうか（単体カード時のみ true）
    public let showsOverlayBadge: Bool

    /// カード内サムネイルの左余白（ポイント・単体カードは 6pt、グループ内カードは背面枠パディングと揃えるため 0pt）
    public let thumbnailLeadingPadding: CGFloat

    /// タイトルカプセルのカード内左インセット（ポイント・グループ末尾カードのみグループ左下アイコン回避分を確保）
    public let titlePillLeadingInset: CGFloat

    /// グループ枠左下角に集約された代表アプリアイコンを回避する末尾カードロールかどうか
    public let avoidsGroupOverlayIcon: Bool

    /// 単体ウィンドウカード（グルーピング OFF または 1 枚のみのアプリ）向けの基本表示ロール
    public static let standalone = SwitcherStageManagerCardPresentation(
        showsOverlayAppIcon: true,
        showsOverlayBadge: true,
        thumbnailLeadingPadding: SwitcherStageManagerLayout.standaloneThumbnailLeadingPadding,
        titlePillLeadingInset: 0,
        avoidsGroupOverlayIcon: false
    )

    /// カード表示ロールを初期化する
    /// - Parameters:
    ///   - showsOverlayAppIcon: カード自身の左下アプリアイコンを表示する場合は true
    ///   - showsOverlayBadge: カード自身の左下アプリアイコン右上に通知バッジを表示する場合は true
    ///   - thumbnailLeadingPadding: カード内サムネイルの左余白（ポイント）
    ///   - titlePillLeadingInset: タイトルカプセルのカード内左インセット（ポイント）
    ///   - avoidsGroupOverlayIcon: グループ枠左下アイコンを回避する末尾カードの場合は true
    public init(
        showsOverlayAppIcon: Bool,
        showsOverlayBadge: Bool,
        thumbnailLeadingPadding: CGFloat,
        titlePillLeadingInset: CGFloat,
        avoidsGroupOverlayIcon: Bool
    ) {
        self.showsOverlayAppIcon = showsOverlayAppIcon
        self.showsOverlayBadge = showsOverlayBadge
        self.thumbnailLeadingPadding = thumbnailLeadingPadding
        self.titlePillLeadingInset = titlePillLeadingInset
        self.avoidsGroupOverlayIcon = avoidsGroupOverlayIcon
    }
}

/// 折りたたみスタック内の各重なりサムネイルレイヤーの配置・奥行き表現パラメータ
public struct SwitcherStageManagerStackLayerMetrics: Equatable, Sendable {
    /// スタック内での重なり順（0 = 最前面の先頭ウィンドウ、1 = 2 枚目、2 = 3 枚目）
    public let layerIndex: Int

    /// スタック左基準位置からの水平オフセット（ポイント・最奥が 0、手前ほど右へずらす）
    public let leadingOffset: CGFloat

    /// 奥行き表現としてサムネイル上へ重ねる暗色ティントの不透明度（最前面は 0.0）
    public let dimmingOpacity: Double

    /// スタックレイヤーパラメータを初期化する
    /// - Parameters:
    ///   - layerIndex: 重なり順インデックス（0 が最前面）
    ///   - leadingOffset: 左基準位置からの水平オフセット（ポイント）
    ///   - dimmingOpacity: 暗色ティントの不透明度（0.0〜1.0）
    public init(
        layerIndex: Int,
        leadingOffset: CGFloat,
        dimmingOpacity: Double
    ) {
        self.layerIndex = layerIndex
        self.leadingOffset = leadingOffset
        self.dimmingOpacity = dimmingOpacity
    }
}

/// ステージマネージャ型一覧の 1 表示セクション（単体ウィンドウまたは複数ウィンドウを持つアプリグループ）
public struct SwitcherStageManagerSection: Identifiable, Equatable, Sendable {
    /// セクションの一意識別子
    public let id: String

    /// 見出しに表示するアプリケーション名
    public let applicationName: String

    /// アプリアイコン・通知バッジ表示に使用する代表ウィンドウ項目
    public let representativeEntry: WindowEntry

    /// 検索一致時のアプリ名ハイライト範囲
    public let matchedAppNameRanges: [Range<String.Index>]

    /// このセクションに属するウィンドウカード一覧（縦 1 列に並べる）
    public let items: [SwitcherStageManagerCardItem]

    /// グルーピング ON かつ同一アプリに 2 枚以上ウィンドウを持つアプリグループかどうか
    public let isMultiWindowGroup: Bool

    /// 複数ウィンドウグループが非選択のため 1 スロット分の重なりスタックとして折りたたまれているかどうか
    public let isCollapsed: Bool

    /// 複数ウィンドウグループが展開表示中（透過背面枠＋縦 1 列カード）かどうか
    public var isExpandedMultiWindowGroup: Bool {
        isMultiWindowGroup && !isCollapsed
    }

    /// 複数ウィンドウグループが折りたたみスタック表示中かどうか
    public var isCollapsedStack: Bool {
        isMultiWindowGroup && isCollapsed
    }

    /// 展開中のグループ枠左下角へ代表アプリアイコン（＋通知バッジ）を 1 つ集約表示するかどうか
    public var showsGroupOverlayAppIcon: Bool {
        isExpandedMultiWindowGroup
    }

    /// 折りたたみスタック表示時に重なり描画する先頭ウィンドウ一覧（最大 `maxCollapsedStackVisibleCards` 枚）
    public var stackPreviewItems: [SwitcherStageManagerCardItem] {
        Array(items.prefix(SwitcherStageManagerLayout.maxCollapsedStackVisibleCards))
    }

    /// セクションに属するウィンドウ総数
    public var windowCount: Int {
        items.count
    }

    /// グループの代表（先頭 MRU）ウィンドウカード項目
    public var primaryItem: SwitcherStageManagerCardItem? {
        items.first
    }

    /// ステージマネージャセクションを初期化する
    /// - Parameters:
    ///   - id: セクションの一意識別子
    ///   - applicationName: 見出しに表示するアプリケーション名
    ///   - representativeEntry: アイコン・バッジ参照用の代表ウィンドウ項目
    ///   - matchedAppNameRanges: 検索一致時のアプリ名ハイライト範囲
    ///   - items: セクションに属するウィンドウカード一覧
    ///   - isMultiWindowGroup: 同一アプリに 2 枚以上のウィンドウを持つグループの場合は true
    ///   - isCollapsed: 非選択の複数ウィンドウグループをスタック表示へ折りたたむ場合は true（既定は false）
    public init(
        id: String,
        applicationName: String,
        representativeEntry: WindowEntry,
        matchedAppNameRanges: [Range<String.Index>],
        items: [SwitcherStageManagerCardItem],
        isMultiWindowGroup: Bool,
        isCollapsed: Bool = false
    ) {
        self.id = id
        self.applicationName = applicationName
        self.representativeEntry = representativeEntry
        self.matchedAppNameRanges = matchedAppNameRanges
        self.items = items
        self.isMultiWindowGroup = isMultiWindowGroup
        self.isCollapsed = isMultiWindowGroup && isCollapsed
    }

    /// 指定された統一選択インデックスがこのセクション内のいずれかのウィンドウに一致するかどうか
    /// - Parameter selectedIndex: 現在の選択インデックス
    /// - Returns: セクション内のいずれかのウィンドウが選択中の場合は true
    public func containsSelectedIndex(_ selectedIndex: Int) -> Bool {
        items.contains(where: { $0.index == selectedIndex })
    }
}

/// ドラムロール 1 ステップ移動時に、押し出される退場カード／セクションと新しく現れる登場カード／セクションを表す値型
public struct SwitcherStageManagerDrumRollTransition: Equatable, Sendable {
    /// 退場要素が押し出される側の端
    public enum Edge: Equatable, Sendable {
        /// 上端（次候補へ上方向スライド時の退場側）
        case top
        /// 下端（前候補へ下方向スライド時の退場側）
        case bottom
    }

    /// 押し出されて移動しながらフェードアウトする一時退場カード（単体カード退場時のみ設定、不要時は nil）
    public let exitingCard: SwitcherStageManagerCardItem?

    /// 一時退場カードに適用する表示ロール（移動前と同じアイコン表示・サムネイル左余白を引き継ぐ）
    public let exitingCardPresentation: SwitcherStageManagerCardPresentation

    /// 押し出されて移動しながらフェードアウトする一時退場セクション（スタック／展開グループ含む退場時に設定）
    public let exitingSection: SwitcherStageManagerSection?

    /// 退場要素が押し出される側の端（上端または下端）
    public let exitingEdge: Edge

    /// 退場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）。描画時はスライドオフセットを加算する
    public let exitingCardTargetY: CGFloat

    /// 退場セクション上端の移動完了時目標 Y 座標（ビューポート上端基準、ポイント）。描画時はスライドオフセットを加算する
    public let exitingSectionTargetY: CGFloat

    /// 反対側から新しく見えてフェードインする登場カードのウィンドウ ID（単体カード登場時、不要時は nil）
    public let enteringWindowID: String?

    /// 反対側から新しく見えてフェードインする登場セクションの ID（スタック含むセクション単位フェードイン時、不要時は nil）
    public let enteringSectionID: String?

    /// ドラムロール遷移モデルを初期化する
    /// - Parameters:
    ///   - exitingCard: 押し出されてフェードアウトする一時退場カード（不要時は nil）
    ///   - exitingCardPresentation: 一時退場カードの表示ロール
    ///   - exitingSection: 押し出されてフェードアウトする一時退場セクション（不要時は nil）
    ///   - exitingEdge: 退場要素が押し出される端
    ///   - exitingCardTargetY: 退場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）
    ///   - exitingSectionTargetY: 退場セクション上端の移動完了時目標 Y 座標（既定は `exitingCardTargetY`）
    ///   - enteringWindowID: 新たに見えてフェードインする登場カードのウィンドウ ID（不要時は nil）
    ///   - enteringSectionID: 新たに見えてフェードインする登場セクションの ID（不要時は nil）
    public init(
        exitingCard: SwitcherStageManagerCardItem?,
        exitingCardPresentation: SwitcherStageManagerCardPresentation = .standalone,
        exitingSection: SwitcherStageManagerSection? = nil,
        exitingEdge: Edge,
        exitingCardTargetY: CGFloat,
        exitingSectionTargetY: CGFloat? = nil,
        enteringWindowID: String?,
        enteringSectionID: String? = nil
    ) {
        self.exitingCard = exitingCard
        self.exitingCardPresentation = exitingCardPresentation
        self.exitingSection = exitingSection
        self.exitingEdge = exitingEdge
        self.exitingCardTargetY = exitingCardTargetY
        self.exitingSectionTargetY = exitingSectionTargetY ?? exitingCardTargetY
        self.enteringWindowID = enteringWindowID
        self.enteringSectionID = enteringSectionID
    }
}

/// 通常スイッチャーのステージマネージャ型における選択カード中央固定・無限ループ（ドラムロール）の計算済みレイアウトモデル
public struct SwitcherStageManagerDrumRollLayout: Equatable, Sendable {
    /// 描画対象の上から下へのセクション一覧（グルーピング ON 時はグループ単位リングで非選択複数グループをスタック化）
    public let sections: [SwitcherStageManagerSection]

    /// 描画対象セクション全体のコンテンツ高さ（ポイント）
    public let totalContentHeight: CGFloat

    /// `sections` 上端から現在選択中ウィンドウカード中心までの垂直距離（ポイント）
    public let selectedCardCenterY: CGFloat

    /// 選択カード中心基準で上下対称かつ上限クランプされたビューポート高さ（ポイント）
    public let viewportHeight: CGFloat

    /// 選択中ウィンドウカード中心を `viewportHeight / 2` へ一致させるためのコンテンツ上端オフセット（ポイント）
    public let contentTopOffsetY: CGFloat

    /// コンテンツがビューポート高さを超えており上下端クリップ・ソフトフェードが必要な状態かどうか
    public let isOverflowingViewport: Bool

    /// 次候補（`Tab` / `↓`）へ 1 ステップ進んだ際に使用するスライド基準距離（ポイント）
    public let forwardStepDistance: CGFloat

    /// 前候補（`Shift + Tab` / `↑`）へ 1 ステップ戻った際に使用するスライド基準距離（ポイント）
    public let backwardStepDistance: CGFloat

    /// 環状リング全体の先頭セクションがオーバースキャン削減されず `sections` 先頭に含まれているかどうか
    public let isFirstRingCardIncluded: Bool

    /// 環状リング全体の末尾セクションがオーバースキャン削減されず `sections` 末尾に含まれているかどうか
    public let isLastRingCardIncluded: Bool

    /// ビューポート上端を 0 としたときの `sections` 先頭カードの上端 Y 座標（候補 0 件時は nil）
    public let firstCardTopY: CGFloat?

    /// ビューポート上端を 0 としたときの `sections` 末尾カードの上端 Y 座標（候補 0 件時は nil）
    public let lastCardTopY: CGFloat?

    /// ビューポート上端を 0 としたときの `sections` 先頭セクションの上端 Y 座標（候補 0 件時は nil）
    public let firstSectionTopY: CGFloat?

    /// ビューポート上端を 0 としたときの `sections` 末尾セクションの上端 Y 座標（候補 0 件時は nil）
    public let lastSectionTopY: CGFloat?

    /// `sections` 先頭セクションの描画高さ（候補 0 件時は nil）
    public let firstSectionHeight: CGFloat?

    /// `sections` 末尾セクションの描画高さ（候補 0 件時は nil）
    public let lastSectionHeight: CGFloat?

    /// ドラムロールレイアウトモデルを初期化する
    /// - Parameters:
    ///   - sections: 上から下への表示セクション一覧
    ///   - totalContentHeight: 描画対象セクション全体の高さ（ポイント）
    ///   - selectedCardCenterY: コンテンツ上端から選択中カード中心までの距離（ポイント）
    ///   - viewportHeight: 選択中カード中心を縦中央に保つビューポート高さ（ポイント）
    ///   - contentTopOffsetY: 選択中カード中心をビューポート縦中央へ合わせる上端オフセット（ポイント）
    ///   - isOverflowingViewport: コンテンツがビューポート高さを超過している場合は true
    ///   - forwardStepDistance: 次候補移動時のスライド距離（ポイント）
    ///   - backwardStepDistance: 前候補移動時のスライド距離（ポイント）
    ///   - isFirstRingCardIncluded: リング全体の先頭セクションが `sections` に含まれている場合は true
    ///   - isLastRingCardIncluded: リング全体の末尾セクションが `sections` に含まれている場合は true
    ///   - firstCardTopY: ビューポート上端基準の先頭カード上端 Y 座標（ポイント）
    ///   - lastCardTopY: ビューポート上端基準の末尾カード上端 Y 座標（ポイント）
    ///   - firstSectionTopY: ビューポート上端基準の先頭セクション上端 Y 座標（ポイント）
    ///   - lastSectionTopY: ビューポート上端基準の末尾セクション上端 Y 座標（ポイント）
    ///   - firstSectionHeight: 先頭セクションの高さ（ポイント）
    ///   - lastSectionHeight: 末尾セクションの高さ（ポイント）
    public init(
        sections: [SwitcherStageManagerSection],
        totalContentHeight: CGFloat,
        selectedCardCenterY: CGFloat,
        viewportHeight: CGFloat,
        contentTopOffsetY: CGFloat,
        isOverflowingViewport: Bool,
        forwardStepDistance: CGFloat,
        backwardStepDistance: CGFloat,
        isFirstRingCardIncluded: Bool = true,
        isLastRingCardIncluded: Bool = true,
        firstCardTopY: CGFloat? = nil,
        lastCardTopY: CGFloat? = nil,
        firstSectionTopY: CGFloat? = nil,
        lastSectionTopY: CGFloat? = nil,
        firstSectionHeight: CGFloat? = nil,
        lastSectionHeight: CGFloat? = nil
    ) {
        self.sections = sections
        self.totalContentHeight = totalContentHeight
        self.selectedCardCenterY = selectedCardCenterY
        self.viewportHeight = viewportHeight
        self.contentTopOffsetY = contentTopOffsetY
        self.isOverflowingViewport = isOverflowingViewport
        self.forwardStepDistance = forwardStepDistance
        self.backwardStepDistance = backwardStepDistance
        self.isFirstRingCardIncluded = isFirstRingCardIncluded
        self.isLastRingCardIncluded = isLastRingCardIncluded
        self.firstCardTopY = firstCardTopY
        self.lastCardTopY = lastCardTopY
        self.firstSectionTopY = firstSectionTopY ?? firstCardTopY
        self.lastSectionTopY = lastSectionTopY ?? lastCardTopY
        self.firstSectionHeight = firstSectionHeight
        self.lastSectionHeight = lastSectionHeight
    }

    /// 候補 0 件時の空ドラムロールレイアウト
    public static let empty = SwitcherStageManagerDrumRollLayout(
        sections: [],
        totalContentHeight: 0,
        selectedCardCenterY: 0,
        viewportHeight: SwitcherStageManagerLayout.scrollVerticalPadding * 2,
        contentTopOffsetY: 0,
        isOverflowingViewport: false,
        forwardStepDistance: SwitcherStageManagerLayout.defaultCardStepDistance,
        backwardStepDistance: SwitcherStageManagerLayout.defaultCardStepDistance,
        isFirstRingCardIncluded: false,
        isLastRingCardIncluded: false,
        firstCardTopY: nil,
        lastCardTopY: nil,
        firstSectionTopY: nil,
        lastSectionTopY: nil,
        firstSectionHeight: nil,
        lastSectionHeight: nil
    )
}

/// ステージマネージャ型一覧内の各セクション（グループ背面枠）および各カードのコンテンツ上端基準レイアウト座標
public struct SwitcherStageManagerContentLayoutMetrics: Equatable, Sendable {
    /// 1 セクション（グループ背面枠）のコンテンツ上端基準フレーム情報
    public struct SectionFrame: Equatable, Sendable {
        /// コンテンツ上端からのセクション開始 Y 座標（ポイント）
        public let minY: CGFloat

        /// セクション全体の高さ（ポイント）
        public let height: CGFloat

        /// コンテンツ上端からのセクション縦中央 Y 座標（ポイント）
        public var midY: CGFloat {
            minY + height / 2.0
        }

        /// セクションフレーム情報を初期化する
        /// - Parameters:
        ///   - minY: コンテンツ上端からの開始 Y 座標（ポイント）
        ///   - height: セクション全体の高さ（ポイント）
        public init(minY: CGFloat, height: CGFloat) {
            self.minY = minY
            self.height = height
        }
    }

    /// セクション ID ごとのコンテンツ上端基準フレーム辞書
    public let sectionFramesByID: [String: SectionFrame]

    /// カード識別子（`SwitcherStageManagerCardItem.id`）ごとのコンテンツ上端基準サムネイル下端 Y 座標辞書
    public let thumbnailBottomYByCardID: [String: CGFloat]

    /// 全セクションの合計コンテンツ高さ（ポイント）
    public let totalHeight: CGFloat

    /// コンテンツレイアウト座標モデルを初期化する
    /// - Parameters:
    ///   - sectionFramesByID: セクション ID ごとのフレーム辞書
    ///   - thumbnailBottomYByCardID: カード ID ごとのサムネイル下端 Y 座標辞書
    ///   - totalHeight: 全セクションの合計高さ（ポイント）
    public init(
        sectionFramesByID: [String: SectionFrame],
        thumbnailBottomYByCardID: [String: CGFloat],
        totalHeight: CGFloat
    ) {
        self.sectionFramesByID = sectionFramesByID
        self.thumbnailBottomYByCardID = thumbnailBottomYByCardID
        self.totalHeight = totalHeight
    }

    /// 空のレイアウト座標モデル
    public static let empty = SwitcherStageManagerContentLayoutMetrics(
        sectionFramesByID: [:],
        thumbnailBottomYByCardID: [:],
        totalHeight: 0
    )
}

/// ステージマネージャ型表示のセクション構築・スクロール先解決・高さ推定を行う純粋ビジネスロジック群
public enum SwitcherStageManagerLayout {
    /// カード内プレビュー領域の固定最大高さ（ポイント）
    public static let previewHeight: CGFloat = 104

    /// サムネイル左下に重ねるアプリアイコンのサイズ（ポイント）
    public static let overlayAppIconSize: CGFloat = 32

    /// 単体カードでサムネイル左下にアイコンを重ねるためのサムネイル左余白（ポイント）
    public static let standaloneThumbnailLeadingPadding: CGFloat = 6

    /// 左下アプリアイコンとタイトルカプセルの水平間隔（ポイント）
    public static let overlayIconTitleSpacing: CGFloat = 5

    /// 複数ウィンドウグループの末尾カードでグループ左下アイコンを回避するためのタイトル左インセット（ポイント）
    /// グループ背面枠の左パディング（6pt）と合わせて単体カードのタイトル開始位置（32 + 5 = 37pt）と縦ラインを揃える
    public static var groupedTailTitleLeadingInset: CGFloat {
        max(overlayAppIconSize + overlayIconTitleSpacing - groupInnerPadding, 0)
    }

    /// カード下部タイトルカプセルの目安高さ（ポイント）
    public static let cardTitleHeight: CGFloat = 18

    /// プレビュー領域とタイトル領域の重なり・余白を含む下部オーバーハング高さ（ポイント）
    public static let cardBottomOverhang: CGFloat = 10

    /// 1 ウィンドウカードあたりの基本高さ（プレビュー + 下部オーバーハング = 114pt）
    public static var cardBodyHeight: CGFloat {
        previewHeight + cardBottomOverhang
    }

    /// 単体カード同士が隣接する際の 1 ステップあたりの基準垂直移動距離（ポイント）
    public static var defaultCardStepDistance: CGFloat {
        cardBodyHeight + sectionSpacing
    }

    /// セクション間の垂直間隔（ポイント）
    public static let sectionSpacing: CGFloat = 12

    /// 複数ウィンドウグループ内のカード間垂直間隔（ポイント）
    public static let groupCardSpacing: CGFloat = 9

    /// 複数ウィンドウグループ背面枠の内側パディング（ポイント）
    public static let groupInnerPadding: CGFloat = 6

    /// 折りたたみスタックで視覚的に重ねて描画するウィンドウサムネイルの最大枚数
    public static let maxCollapsedStackVisibleCards: Int = 3

    /// 折りたたみスタック内で背面から前面へ 1 枚ごとに右へずらす水平オフセット幅（ポイント）
    public static let collapsedStackHorizontalStep: CGFloat = 11

    /// 折りたたみスタックの重なり枚数に応じた各レイヤーの水平オフセットと暗色ティント（最前面インデックス 0 から背面順）を算出する
    /// - Parameter visibleCardCount: スタック内に重ねて描画するウィンドウ枚数（1〜3 へクランプ）
    /// - Returns: 最前面（index 0）から最奥（index count - 1）までのレイヤー配置パラメータ配列
    public static func collapsedStackLayerMetrics(
        visibleCardCount: Int
    ) -> [SwitcherStageManagerStackLayerMetrics] {
        let clampedCount = min(max(visibleCardCount, 1), maxCollapsedStackVisibleCards)
        let dimmingLevels: [Double] = [0.0, 0.16, 0.30]
        return (0..<clampedCount).map { layerIndex in
            // 最奥レイヤーを左端基準（0pt）とし、手前のレイヤーほど右へずらして左端の重なり帯を明確に露出させる
            let leadingOffset = CGFloat(clampedCount - 1 - layerIndex) * collapsedStackHorizontalStep
            let dimmingOpacity = dimmingLevels[min(layerIndex, dimmingLevels.count - 1)]
            return SwitcherStageManagerStackLayerMetrics(
                layerIndex: layerIndex,
                leadingOffset: leadingOffset,
                dimmingOpacity: dimmingOpacity
            )
        }
    }

    /// 折りたたみスタック内の各サムネイルが使用可能な最大横幅を算出する
    /// - Parameters:
    ///   - panelWidth: ステージマネージャ型左サイドパネルの横幅（ポイント）
    ///   - visibleCardCount: スタック内に重ねて描画するウィンドウ枚数（最大 `maxCollapsedStackVisibleCards`）
    /// - Returns: 重なりオフセットを考慮して右端フェード領域へはみ出さない最大プレビュー横幅（ポイント）
    public static func collapsedStackMaxPreviewWidth(
        panelWidth: CGFloat,
        visibleCardCount: Int
    ) -> CGFloat {
        let baseMaxWidth = maxPreviewWidth(panelWidth: panelWidth, isMultiWindowGroup: false)
        let clampedCount = min(max(visibleCardCount, 1), maxCollapsedStackVisibleCards)
        let totalHorizontalOffset = CGFloat(clampedCount - 1) * collapsedStackHorizontalStep
        return max(baseMaxWidth - totalHorizontalOffset, 64)
    }

    /// 1 セクション（単体カード・折りたたみスタック・展開済み複数ウィンドウグループ）の描画高さを算出する
    /// - Parameter section: 対象のステージマネージャセクション
    /// - Returns: セクション全体の高さ（ポイント）
    public static func sectionHeight(for section: SwitcherStageManagerSection) -> CGFloat {
        guard !section.items.isEmpty else { return 0 }
        if section.isExpandedMultiWindowGroup {
            let cardsHeight = CGFloat(section.items.count) * cardBodyHeight
                + CGFloat(max(section.items.count - 1, 0)) * groupCardSpacing
            return cardsHeight + groupInnerPadding * 2
        }
        // 単体カードおよび折りたたみスタックはいずれも 1 カードスロット分の高さで揃える
        return cardBodyHeight
    }

    /// スクロールコンテンツの左余白（ポイント・画面左端からの視覚的余白および左下アイコン重ね・影のクリップ防止）
    public static let scrollLeadingPadding: CGFloat = 14

    /// スクロールコンテンツの右余白（ポイント・背景グラデーションが透明へ滑らかに溶けるフェード領域）
    public static let scrollTrailingPadding: CGFloat = 30

    /// スクロールコンテンツの基準水平余白（互換用）
    public static let scrollHorizontalPadding: CGFloat = scrollLeadingPadding

    /// スクロールコンテンツの上部・下部余白（各 14pt・背景の上下ソフトフェード領域を含む）
    public static let scrollVerticalPadding: CGFloat = 14

    /// 共通消失点 1 点透視のカメラ焦点距離（ポイント・大きいほど遠近感が穏やかになる）
    public static let sharedPerspectiveCameraDistance: CGFloat = 520

    /// ビューポート高さに対する共通消失点オフセット安全クランプ比率（ビューポート内要素には非介入、画面外の極端位置のみ保護）
    public static let sharedPerspectiveMaxOffsetRatio: CGFloat = 0.85

    /// 極小ビューポート時でも共通消失点オフセットが過剰に頭打ちにならない最小安全クランプ距離（ポイント）
    public static let sharedPerspectiveMinMaxOffset: CGFloat = 480

    /// 共通消失点 3D 回転角度の安全クランプ上限（度）
    public static let sharedPerspectiveMaxRotationDegrees: Double = 60

    /// 共通回転軸の水平オフセット許容上限（ポイント・透視除算の分母反転を防止）
    public static let sharedPerspectiveMaxAxisOffsetX: CGFloat = 64

    /// 要素中心のビューポート縦中央からの垂直オフセットを安全な範囲へクランプする
    /// ビューポート内の要素はそのまま厳密な 1 点透視を維持し、オーバースキャンや極端なスクロール位置での射影破綻を防ぐ
    /// - Parameters:
    ///   - elementCenterY: ビューポート上端を 0 とした要素の垂直中心 Y 座標（ポイント）
    ///   - viewportHeight: 共通消失点の基準となるビューポート高さ（ポイント）
    /// - Returns: 安全範囲内へクランプされた垂直オフセット（中央より上は負、下は正、未確定・異常値時は 0）
    public static func clampedVanishingPointOffsetY(
        elementCenterY: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat {
        guard viewportHeight.isFinite, viewportHeight > 0, elementCenterY.isFinite else {
            return 0
        }
        let vanishingPointY = viewportHeight / 2.0
        let rawDeltaY = elementCenterY - vanishingPointY
        let maxAbsDeltaY = max(
            viewportHeight * sharedPerspectiveMaxOffsetRatio,
            sharedPerspectiveMinMaxOffset
        )
        return min(max(rawDeltaY, -maxAbsDeltaY), maxAbsDeltaY)
    }

    /// ビューポート縦中央を共通消失点とした 1 点透視 3D 射影変換（`CATransform3D`）を生成する
    /// 共通の左辺回転軸（`rotationAxisOffsetX`）を基準に右辺を奥へ傾け、全サムネイルおよびグループ背面枠の水平辺延長線を同一消失点へ収束させる
    /// - Parameters:
    ///   - elementHeight: 変換対象要素のローカル高さ（ポイント）
    ///   - elementCenterY: ビューポート上端を 0 とした対象要素の中心 Y 座標（ポイント）
    ///   - viewportHeight: ビューポート全体の高さ（ポイント・0 以下の場合は中央対称フォールバック）
    ///   - rotationDegrees: Y 軸まわりの回転角度（度・正の値で左辺が手前、右辺が奥へ傾く）
    ///   - rotationAxisOffsetX: 要素ローカル左端から共通回転軸までの水平オフセット（サムネイルは 0、グループ背面枠は `groupInnerPadding`）
    ///   - cameraDistance: カメラから投影面までの焦点距離（ポイント）
    /// - Returns: SwiftUI `ProjectionTransform` へ直接適用可能な 3D 射影変換行列
    public static func sharedVanishingPointTransform3D(
        elementHeight: CGFloat,
        elementCenterY: CGFloat,
        viewportHeight: CGFloat,
        rotationDegrees: Double,
        rotationAxisOffsetX: CGFloat = 0,
        cameraDistance: CGFloat = sharedPerspectiveCameraDistance
    ) -> CATransform3D {
        guard rotationDegrees.isFinite, abs(rotationDegrees) >= 0.001 else {
            return CATransform3DIdentity
        }

        let clampedDegrees = min(
            max(rotationDegrees, -sharedPerspectiveMaxRotationDegrees),
            sharedPerspectiveMaxRotationDegrees
        )
        let safeHeight = (elementHeight.isFinite && elementHeight > 0) ? elementHeight : 0
        let safeCameraDistance = (cameraDistance.isFinite && cameraDistance > 0)
            ? max(cameraDistance, 120)
            : sharedPerspectiveCameraDistance
        let rawAxisX = rotationAxisOffsetX.isFinite ? rotationAxisOffsetX : 0
        let maxSafeAxisX = min(sharedPerspectiveMaxAxisOffsetX, safeCameraDistance * 0.25)
        let axisX = min(max(rawAxisX, 0), maxSafeAxisX)

        // 要素ローカル座標での共通消失点 Y 座標（中央カードは safeHeight / 2、上部カードは > safeHeight / 2、下部カードは < safeHeight / 2）
        let deltaY = clampedVanishingPointOffsetY(
            elementCenterY: elementCenterY,
            viewportHeight: viewportHeight
        )
        let localVanishingPointY = (safeHeight / 2.0) - deltaY
        let radians = CGFloat(clampedDegrees * .pi / 180.0)

        // 行ベクトル変換（CATransform3DConcat(A, B) は A の後に B を適用）:
        // 1. 共通回転軸・消失点 Y を原点へ移動 → 2. Y 軸回転 → 3. 透視投影 → 4. 元の位置へ戻す
        let moveToOrigin = CATransform3DMakeTranslation(-axisX, -localVanishingPointY, 0)
        let rotateY = CATransform3DMakeRotation(radians, 0, 1, 0)
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / safeCameraDistance
        let moveBack = CATransform3DMakeTranslation(axisX, localVanishingPointY, 0)

        let rotated = CATransform3DConcat(moveToOrigin, rotateY)
        let projected = CATransform3DConcat(rotated, perspective)
        return CATransform3DConcat(projected, moveBack)
    }

    /// 2D ローカル座標上の点へ `CATransform3D` の透視射影（`z = 0`）を適用し、投影後の 2D 座標を返す
    /// - Parameters:
    ///   - point: 変換前の 2D ローカル座標
    ///   - transform: 適用する `CATransform3D` 射影行列
    /// - Returns: 同次除算後の投影 2D 座標（特異値時は元の座標）
    public static func projectPoint(
        _ point: CGPoint,
        using transform: CATransform3D
    ) -> CGPoint {
        let x = point.x * transform.m11 + point.y * transform.m21 + transform.m41
        let y = point.x * transform.m12 + point.y * transform.m22 + transform.m42
        let w = point.x * transform.m14 + point.y * transform.m24 + transform.m44
        guard w.isFinite, abs(w) > 1e-6 else {
            return point
        }
        return CGPoint(x: x / w, y: y / w)
    }

    /// セクション配列から、各セクション（グループ背面枠）および各カードサムネイルのコンテンツ上端基準 Y 座標を算出する
    /// - Parameter sections: 上から下へ並ぶ表示セクション配列
    /// - Returns: 各セクションのフレームおよび各カードサムネイル下端 Y 座標の辞書
    public static func contentLayoutMetrics(
        for sections: [SwitcherStageManagerSection]
    ) -> SwitcherStageManagerContentLayoutMetrics {
        guard !sections.isEmpty else { return .empty }

        var sectionFramesByID: [String: SwitcherStageManagerContentLayoutMetrics.SectionFrame] = [:]
        sectionFramesByID.reserveCapacity(sections.count)
        var thumbnailBottomYByCardID: [String: CGFloat] = [:]
        var currentY: CGFloat = 0

        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 {
                currentY += sectionSpacing
            }
            let sectionMinY = currentY
            if section.isExpandedMultiWindowGroup {
                currentY += groupInnerPadding
                for (itemOffset, item) in section.items.enumerated() {
                    if itemOffset > 0 {
                        currentY += groupCardSpacing
                    }
                    // カード本体は下端揃えで下部オーバーハング分を空けてサムネイルを配置するため、サムネイル下端は cardMinY + previewHeight
                    thumbnailBottomYByCardID[item.id] = currentY + previewHeight
                    currentY += cardBodyHeight
                }
                currentY += groupInnerPadding
            } else if !section.items.isEmpty {
                // 単体カードおよび折りたたみスタックは 1 スロット分のサムネイル下端座標を共有する
                let bottomY = currentY + previewHeight
                for item in section.items {
                    thumbnailBottomYByCardID[item.id] = bottomY
                }
                currentY += cardBodyHeight
            }
            sectionFramesByID[section.id] = SwitcherStageManagerContentLayoutMetrics.SectionFrame(
                minY: sectionMinY,
                height: currentY - sectionMinY
            )
        }

        return SwitcherStageManagerContentLayoutMetrics(
            sectionFramesByID: sectionFramesByID,
            thumbnailBottomYByCardID: thumbnailBottomYByCardID,
            totalHeight: currentY
        )
    }

    /// ドラムロール 1 ステップ移動時のスライドおよびフェードアニメーション時間（秒）
    public static let drumRollSlideDuration: TimeInterval = 0.16

    /// 連続キー押下時に累積を許容する最大オフセット倍率（1 ステップ距離に対する倍率）
    public static let drumRollMaxAccumulatedStepMultiplier: CGFloat = 2.5

    /// 進行中のドラムロールスライドについて、経過時間から現在時点の推定残り移動量を算出する
    /// - Parameters:
    ///   - previousStartOffset: 直前のスライド開始時に設定されたオフセット値（未スライド時は 0）
    ///   - elapsedTime: 直前の復帰アニメーション開始からの経過秒数（未開始のまま連続移動した場合は nil）
    ///   - duration: スライドアニメーションの基準時間（秒）
    /// - Returns: 現時点の推定残り垂直オフセット（ポイント）
    public static func estimatedRemainingDrumRollOffset(
        previousStartOffset: CGFloat,
        elapsedTime: TimeInterval?,
        duration: TimeInterval = drumRollSlideDuration
    ) -> CGFloat {
        guard previousStartOffset != 0 else { return 0 }
        guard let elapsedTime else {
            // 直前の復帰アニメーション開始前に次のキー入力が届いた場合は全量を引き継ぐ
            return previousStartOffset
        }
        guard duration > 0, elapsedTime >= 0, elapsedTime < duration else {
            return 0
        }
        // easeOut に近い減速カーブで現在の推定残り移動量を求める
        let normalizedProgress = elapsedTime / duration
        let remainingFraction = pow(1.0 - normalizedProgress, 3.0)
        return previousStartOffset * CGFloat(remainingFraction)
    }

    /// 連続キー移動時にも直前のスライド途中位置を途切れず引き継ぐための開始オフセットを算出する
    /// - Parameters:
    ///   - stepOffset: 今回の 1 ステップ移動に伴うオフセット増分（次へ: 正、前へ: 負）
    ///   - previousStartOffset: 直前のスライド開始時に設定されたオフセット値（未スライド時は 0）
    ///   - elapsedTime: 直前の復帰アニメーション開始からの経過秒数（未開始のまま連続移動した場合は nil）
    ///   - duration: スライドアニメーションの基準時間（秒）
    /// - Returns: 今回のスライド開始点として適用すべきオフセット値（ポイント）
    public static func resolvedDrumRollStartOffset(
        stepOffset: CGFloat,
        previousStartOffset: CGFloat,
        elapsedTime: TimeInterval?,
        duration: TimeInterval = drumRollSlideDuration
    ) -> CGFloat {
        guard stepOffset != 0 else { return 0 }
        let remainingOffset = estimatedRemainingDrumRollOffset(
            previousStartOffset: previousStartOffset,
            elapsedTime: elapsedTime,
            duration: duration
        )
        guard remainingOffset != 0 else { return stepOffset }

        let combined = remainingOffset + stepOffset
        let maxAbsOffset = abs(stepOffset) * drumRollMaxAccumulatedStepMultiplier
        return min(max(combined, -maxAbsOffset), maxAbsOffset)
    }

    /// ドラムロールの移動進捗（0.0 = 移動開始、1.0 = 移動完了）から退場カードの不透明度を算出する
    /// - Parameter progress: アニメーション進捗（0.0〜1.0）
    /// - Returns: 退場カードへ適用する不透明度（1.0 → 0.0）
    public static func drumRollExitingOpacity(progress: Double) -> Double {
        let clamped = min(max(progress, 0.0), 1.0)
        return 1.0 - clamped
    }

    /// ドラムロールの移動進捗（0.0 = 移動開始、1.0 = 移動完了）から登場カードの不透明度を算出する
    /// - Parameter progress: アニメーション進捗（0.0〜1.0）
    /// - Returns: 登場カードへ適用する不透明度（0.0 → 1.0）
    public static func drumRollEnteringOpacity(progress: Double) -> Double {
        min(max(progress, 0.0), 1.0)
    }

    /// ドラムロールビューポートの上下端に適用するソフトフェード帯の割合（0.0〜0.5）を算出する
    /// - Parameters:
    ///   - viewportHeight: 現在のビューポート高さ（ポイント）
    ///   - isOverflowing: コンテンツがビューポート高さを超過しているかどうか
    /// - Returns: 上端および下端に適用するソフトフェード領域の割合
    public static func drumRollEdgeFadeFraction(
        viewportHeight: CGFloat,
        isOverflowing: Bool
    ) -> Double {
        let safeHeight = max(viewportHeight, 1.0)
        if isOverflowing {
            // 多数枚超過時は上下端を出入りするカードが移動しながら徐々に薄く・濃くなるよう広めのフェード帯を確保する
            return Double(min(72.0 / safeHeight, 0.14))
        }
        // 非超過時は静止中のカード本体（上下余白 scrollVerticalPadding の内側）に影響しない幅のみ柔らかくフェードさせ、
        // 移動中の退場・登場カードがパネル端で直線的に切れるのを防ぐ
        let nonOverflowFadeHeight = max(scrollVerticalPadding - 2.0, 0.0)
        return Double(min(nonOverflowFadeHeight / safeHeight, 0.08))
    }

    /// 移動前後のドラムロールレイアウトとスライドオフセットから、一時退場カードおよび登場フェード対象を算出する
    /// - Parameters:
    ///   - previousLayout: 選択移動前のドラムロールレイアウト
    ///   - nextLayout: 選択移動後のドラムロールレイアウト
    ///   - direction: キー移動方向（次へ: +1、前へ: -1）
    ///   - previousSlideOffset: 今回のキー入力直前の推定残りスライドオフセット（ポイント）
    ///   - resolvedSlideOffset: 今回のキー入力で適用された新しいスライド開始オフセット（ポイント）
    /// - Returns: 退場カードまたは登場フェード対象が存在する場合は遷移モデル、不要時は nil
    public static func buildDrumRollTransition(
        previousLayout: SwitcherStageManagerDrumRollLayout,
        nextLayout: SwitcherStageManagerDrumRollLayout,
        direction: Int,
        previousSlideOffset: CGFloat,
        resolvedSlideOffset: CGFloat
    ) -> SwitcherStageManagerDrumRollTransition? {
        guard direction != 0,
              !previousLayout.sections.isEmpty,
              !nextLayout.sections.isEmpty else {
            return nil
        }

        // 候補が 1 枚のみの場合はリング回転が発生しないため遷移演出を行わない
        let previousCardCount = previousLayout.sections.reduce(0) { $0 + $1.items.count }
        guard previousCardCount >= 2 else { return nil }

        // 逆方向連打で残存オフセットが移動方向と反対向きのままになった場合は、退場カードが逆走しないよう遷移演出を抑止する
        if direction > 0, resolvedSlideOffset <= 0 {
            return nil
        }
        if direction < 0, resolvedSlideOffset >= 0 {
            return nil
        }

        let exitingEdge: SwitcherStageManagerDrumRollTransition.Edge = direction > 0 ? .top : .bottom
        var exitingCard: SwitcherStageManagerCardItem?
        var exitingPresentation: SwitcherStageManagerCardPresentation = .standalone
        var exitingSection: SwitcherStageManagerSection?
        var exitingCardTargetY: CGFloat = 0
        var exitingSectionTargetY: CGFloat = 0
        var enteringWindowID: String?
        var enteringSectionID: String?

        if direction > 0 {
            // 次へ（上方向スライド）: リング先頭セクションが入れ替わり、直前の先頭がビューポート内に見えていた場合は上端へ一時退場させる
            if previousLayout.isFirstRingCardIncluded,
               let previousFirst = previousLayout.sections.first,
               let nextFirst = nextLayout.sections.first,
               previousFirst.id != nextFirst.id,
               let firstSectionTopY = previousLayout.firstSectionTopY {
                let sectionHeight = previousLayout.firstSectionHeight ?? sectionHeight(for: previousFirst)
                let visualSectionY = firstSectionTopY + previousSlideOffset
                let isVisibleBeforeMove = (visualSectionY + sectionHeight) > 0 && visualSectionY < previousLayout.viewportHeight
                if isVisibleBeforeMove {
                    exitingSection = previousFirst
                    exitingSectionTargetY = visualSectionY - resolvedSlideOffset
                    if !previousFirst.isMultiWindowGroup,
                       let firstItem = previousFirst.items.first,
                       let firstCardTopY = previousLayout.firstCardTopY {
                        exitingCard = firstItem
                        exitingPresentation = cardPresentation(in: previousFirst, itemOffset: 0)
                        exitingCardTargetY = (firstCardTopY + previousSlideOffset) - resolvedSlideOffset
                    } else {
                        exitingCardTargetY = exitingSectionTargetY
                    }
                }
            }

            // 反対側（下端）へ新しく回り込んだリング末尾セクションがビューポート内に見えている場合はフェードイン対象とする
            if nextLayout.isLastRingCardIncluded,
               let previousLast = previousLayout.sections.last,
               let nextLast = nextLayout.sections.last,
               nextLast.id != previousLast.id,
               let lastSectionTopY = nextLayout.lastSectionTopY {
                let sectionHeight = nextLayout.lastSectionHeight ?? sectionHeight(for: nextLast)
                let isVisibleAfterMove = (lastSectionTopY + sectionHeight) > 0 && lastSectionTopY < nextLayout.viewportHeight
                if isVisibleAfterMove {
                    enteringSectionID = nextLast.id
                    if !nextLast.isMultiWindowGroup, let lastItem = nextLast.items.last {
                        enteringWindowID = lastItem.result.entry.id
                    }
                }
            }
        } else {
            // 前へ（下方向スライド）: リング末尾セクションが入れ替わり、直前の末尾がビューポート内に見えていた場合は下端へ一時退場させる
            if previousLayout.isLastRingCardIncluded,
               let previousLast = previousLayout.sections.last,
               let nextLast = nextLayout.sections.last,
               previousLast.id != nextLast.id,
               let lastSectionTopY = previousLayout.lastSectionTopY {
                let sectionHeight = previousLayout.lastSectionHeight ?? sectionHeight(for: previousLast)
                let visualSectionY = lastSectionTopY + previousSlideOffset
                let isVisibleBeforeMove = (visualSectionY + sectionHeight) > 0 && visualSectionY < previousLayout.viewportHeight
                if isVisibleBeforeMove {
                    exitingSection = previousLast
                    exitingSectionTargetY = visualSectionY - resolvedSlideOffset
                    if !previousLast.isMultiWindowGroup,
                       let lastItem = previousLast.items.last,
                       let lastCardTopY = previousLayout.lastCardTopY {
                        exitingCard = lastItem
                        exitingPresentation = cardPresentation(
                            in: previousLast,
                            itemOffset: max(previousLast.items.count - 1, 0)
                        )
                        exitingCardTargetY = (lastCardTopY + previousSlideOffset) - resolvedSlideOffset
                    } else {
                        exitingCardTargetY = exitingSectionTargetY
                    }
                }
            }

            // 反対側（上端）へ新しく回り込んだリング先頭セクションがビューポート内に見えている場合はフェードイン対象とする
            if nextLayout.isFirstRingCardIncluded,
               let previousFirst = previousLayout.sections.first,
               let nextFirst = nextLayout.sections.first,
               nextFirst.id != previousFirst.id,
               let firstSectionTopY = nextLayout.firstSectionTopY {
                let sectionHeight = nextLayout.firstSectionHeight ?? sectionHeight(for: nextFirst)
                let isVisibleAfterMove = (firstSectionTopY + sectionHeight) > 0 && firstSectionTopY < nextLayout.viewportHeight
                if isVisibleAfterMove {
                    enteringSectionID = nextFirst.id
                    if !nextFirst.isMultiWindowGroup, let firstItem = nextFirst.items.first {
                        enteringWindowID = firstItem.result.entry.id
                    }
                }
            }
        }

        guard exitingCard != nil || exitingSection != nil || enteringWindowID != nil || enteringSectionID != nil else {
            return nil
        }

        return SwitcherStageManagerDrumRollTransition(
            exitingCard: exitingCard,
            exitingCardPresentation: exitingPresentation,
            exitingSection: exitingSection,
            exitingEdge: exitingEdge,
            exitingCardTargetY: exitingCardTargetY,
            exitingSectionTargetY: exitingSectionTargetY,
            enteringWindowID: enteringWindowID,
            enteringSectionID: enteringSectionID
        )
    }

    /// パネル横幅およびグループ所属有無から、カード内サムネイルが使用可能な最大横幅を算出する
    /// - Parameters:
    ///   - panelWidth: ステージマネージャ型左サイドパネルの横幅（ポイント）
    ///   - isMultiWindowGroup: 複数ウィンドウグループ背面枠内のカードかどうか
    /// - Returns: サムネイル描画に利用可能な最大横幅（ポイント）
    public static func maxPreviewWidth(
        panelWidth: CGFloat,
        isMultiWindowGroup: Bool
    ) -> CGFloat {
        let contentWidth = max(panelWidth - scrollLeadingPadding - scrollTrailingPadding, 80)
        if isMultiWindowGroup {
            return max(contentWidth - groupInnerPadding * 2, 64)
        }
        return max(contentWidth - standaloneThumbnailLeadingPadding, 64)
    }

    /// 元画像のアスペクト比を維持したまま指定最大枠（幅・高さ）へぴったり収まる描画寸法を算出する
    /// - Parameters:
    ///   - imageSize: 元画像のサイズ（ポイントまたはピクセル）
    ///   - maxWidth: 許容される最大横幅（ポイント）
    ///   - maxHeight: 許容される最大高さ（ポイント）
    /// - Returns: 画像比率と一致し角丸枠とズレが生じない整数ポイント描画サイズ
    public static func fittedThumbnailSize(
        imageSize: CGSize,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> CGSize {
        let safeMaxWidth = max(maxWidth, 1)
        let safeMaxHeight = max(maxHeight, 1)
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: safeMaxWidth.rounded(), height: safeMaxHeight.rounded())
        }
        let scale = min(safeMaxWidth / imageSize.width, safeMaxHeight / imageSize.height)
        return CGSize(
            width: max((imageSize.width * scale).rounded(), 1),
            height: max((imageSize.height * scale).rounded(), 1)
        )
    }

    /// ウィンドウ検索結果 ID からステージマネージャ用スクロール識別子を生成する
    /// - Parameter windowID: ウィンドウ検索結果の一意識別子
    /// - Returns: 名前空間を分離したスクロール識別子
    public static func windowScrollID(for windowID: String) -> String {
        "stage-window-\(windowID)"
    }

    /// アプリ起動候補 ID からステージマネージャ用スクロール識別子を生成する
    /// - Parameter appID: アプリ検索結果の一意識別子
    /// - Returns: 名前空間を分離したスクロール識別子
    public static func appLaunchScrollID(for appID: String) -> String {
        "stage-app-\(appID)"
    }

    /// ウィンドウ候補とアプリグループ情報からステージマネージャ型の縦セクション一覧を構築する
    /// - Parameters:
    ///   - windowResults: 表示対象のウィンドウ検索結果一覧
    ///   - windowGroups: アプリグルーピング有効時のグループ一覧（無効時は nil）
    ///   - selectedIndex: 現在選択中の統一インデックス（非選択グループ折りたたみ判定に使用、省略時は nil）
    ///   - collapsesUnselectedGroups: 非選択の複数ウィンドウグループをスタック表示へ折りたたむ場合は true（既定は false）
    /// - Returns: 縦 1 列描画用のセクション配列
    public static func buildSections(
        windowResults: [WindowSearchResult],
        windowGroups: [WindowAppGroup]?,
        selectedIndex: Int? = nil,
        collapsesUnselectedGroups: Bool = false
    ) -> [SwitcherStageManagerSection] {
        guard !windowResults.isEmpty else { return [] }

        if let windowGroups, !windowGroups.isEmpty {
            return windowGroups.compactMap { group in
                guard let representative = group.results.first?.entry else { return nil }
                let items = group.results.enumerated().map { offset, result in
                    SwitcherStageManagerCardItem(
                        index: group.startIndex + offset,
                        result: result
                    )
                }
                let isMultiWindowGroup = items.count >= 2
                let containsSelection = selectedIndex.map { selected in
                    items.contains(where: { $0.index == selected })
                } ?? false
                let isCollapsed = isMultiWindowGroup && collapsesUnselectedGroups && !containsSelection
                return SwitcherStageManagerSection(
                    id: "stage-group-\(group.id)",
                    applicationName: group.applicationName,
                    representativeEntry: representative,
                    matchedAppNameRanges: group.matchedAppNameRanges,
                    items: items,
                    isMultiWindowGroup: isMultiWindowGroup,
                    isCollapsed: isCollapsed
                )
            }
        }

        return windowResults.enumerated().map { index, result in
            SwitcherStageManagerSection(
                id: "stage-single-\(result.id)",
                applicationName: result.entry.applicationName,
                representativeEntry: result.entry,
                matchedAppNameRanges: result.matchedAppNameRanges,
                items: [SwitcherStageManagerCardItem(index: index, result: result)],
                isMultiWindowGroup: false,
                isCollapsed: false
            )
        }
    }

    /// セクション種別とセクション内位置から個別カードの表示ロール（個別アイコン有無・サムネイル左余白・タイトル回避インセット）を決定する
    /// - Parameters:
    ///   - section: 対象カードが属するステージマネージャセクション
    ///   - itemOffset: セクション内での 0 始まりインデックス
    /// - Returns: 個別カードに適用する表示ロール
    public static func cardPresentation(
        in section: SwitcherStageManagerSection,
        itemOffset: Int
    ) -> SwitcherStageManagerCardPresentation {
        guard section.isExpandedMultiWindowGroup else {
            // 単体ウィンドウ・グルーピング OFF・折りたたみスタック時は単体ロールを返す
            return .standalone
        }

        // 展開中の複数ウィンドウグループでは個別アイコンを省略し、グループ枠左下角の代表アイコンと重なる末尾カードのみタイトル開始位置を右へ避ける
        let isTailCard = itemOffset == section.items.count - 1
        return SwitcherStageManagerCardPresentation(
            showsOverlayAppIcon: false,
            showsOverlayBadge: false,
            thumbnailLeadingPadding: 0,
            titlePillLeadingInset: isTailCard ? groupedTailTitleLeadingInset : 0,
            avoidsGroupOverlayIcon: isTailCard
        )
    }

    /// 統一選択インデックスに対応するスクロール先識別子を返す
    /// - Parameters:
    ///   - index: 現在の選択インデックス
    ///   - windowResults: 表示対象のウィンドウ検索結果一覧
    ///   - appResults: 表示対象のアプリ起動候補一覧
    ///   - isShowingLaunchCandidates: アプリ起動候補セクションを表示しているかどうか
    /// - Returns: 対応する要素のスクロール識別子（範囲外の場合は nil）
    public static func scrollTargetID(
        for index: Int,
        windowResults: [WindowSearchResult],
        appResults: [AppSearchResult],
        isShowingLaunchCandidates: Bool
    ) -> String? {
        if windowResults.indices.contains(index) {
            return windowScrollID(for: windowResults[index].id)
        }
        guard isShowingLaunchCandidates else { return nil }
        let appIndex = index - windowResults.count
        guard appResults.indices.contains(appIndex) else { return nil }
        return appLaunchScrollID(for: appResults[appIndex].id)
    }

    /// ステージマネージャ型一覧の描画に必要な保守的な最小コンテンツ高さを算出する
    /// 実際の描画高さを上回らない下界を返し、上限到達時に固定最大高さ＋`LazyVStack` へ切り替えてリサイズ循環を防ぐ
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション一覧
    ///   - appLaunchCount: 表示対象のアプリ起動候補件数
    ///   - hasLaunchSectionHeader: アプリ起動候補セクション見出しを表示するかどうか
    /// - Returns: 上下余白とスペーシングを含む最小保証高さ（ポイント）
    public static func minimumContentHeight(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int,
        hasLaunchSectionHeader: Bool
    ) -> CGFloat {
        let verticalPadding = scrollVerticalPadding * 2
        let launchRowsCount = hasLaunchSectionHeader ? (appLaunchCount + 1) : 0
        let totalBlocks = sections.count + launchRowsCount
        guard totalBlocks > 0 else { return verticalPadding }

        var totalHeight = verticalPadding + CGFloat(max(sections.count - 1, 0)) * sectionSpacing

        for section in sections {
            totalHeight += sectionHeight(for: section)
        }

        if hasLaunchSectionHeader {
            if !sections.isEmpty {
                totalHeight += sectionSpacing
            }
            // セクション区切り＋見出しの最小高さ
            totalHeight += sections.isEmpty ? 18 : 26
            // コンパクトアプリ起動候補行の最小高さ（各 34pt + 行間 4pt）
            totalHeight += CGFloat(appLaunchCount) * 34 + CGFloat(max(appLaunchCount, 0)) * 4
        }

        return totalHeight
    }

    /// ステージマネージャ型一覧で `ScrollView` を固定最大高さ＋`LazyVStack` で描画すべきか判定する
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション一覧
    ///   - appLaunchCount: 表示対象のアプリ起動候補件数
    ///   - hasLaunchSectionHeader: アプリ起動候補セクション見出しを表示するかどうか
    ///   - maxScrollHeight: スクロール領域の最大高さ（ポイント）
    /// - Returns: 確実に最大高さへ達するため固定最大高さモードを使うべき場合は true
    public static func shouldUseFixedMaxScrollHeight(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int,
        hasLaunchSectionHeader: Bool,
        maxScrollHeight: CGFloat
    ) -> Bool {
        guard maxScrollHeight > 0 else { return false }
        return minimumContentHeight(
            sections: sections,
            appLaunchCount: appLaunchCount,
            hasLaunchSectionHeader: hasLaunchSectionHeader
        ) >= maxScrollHeight
    }

    /// 選択中インデックスを中心として、重複なしで上から下へ展開した環状リングの元配列インデックス列を返す
    /// - Parameters:
    ///   - count: 全ウィンドウ候補件数
    ///   - selectedIndex: 現在選択中のインデックス
    /// - Returns: 上側（前候補）→ 中央（選択中）→ 下側（次候補）の順に並んだ元配列インデックス列
    public static func drumRollRingIndices(
        count: Int,
        selectedIndex: Int
    ) -> [Int] {
        guard count > 0 else { return [] }
        let safeSelected = min(max(selectedIndex, 0), count - 1)
        let aboveCount = (count - 1) / 2
        let belowCount = count - 1 - aboveCount

        var indices: [Int] = []
        indices.reserveCapacity(count)
        for offset in (-aboveCount)...belowCount {
            let wrapped = ((safeSelected + offset) % count + count) % count
            indices.append(wrapped)
        }
        return indices
    }

    /// 通常スイッチャーのステージマネージャ型における選択カード中央固定・無限ループ（ドラムロール）レイアウトを構築する
    /// グルーピング ON 時はアプリグループ単位の環状リングを構築し、選択中グループのみ展開・他の複数ウィンドウグループはスタック表示とする
    /// - Parameters:
    ///   - windowResults: 表示順（グルーピング反映済み）のウィンドウ検索結果配列
    ///   - selectedIndex: 現在選択中の統一インデックス
    ///   - isGrouped: アプリグルーピングが有効かどうか
    ///   - maxViewportHeight: ドラムロール領域に許容される最大高さ（ポイント）
    /// - Returns: 描画用セクション・選択カード中心基準の対称ビューポート高さ・オフセット・ステップ距離を格納したレイアウトモデル
    public static func buildDrumRollLayout(
        windowResults: [WindowSearchResult],
        selectedIndex: Int,
        isGrouped: Bool,
        maxViewportHeight: CGFloat
    ) -> SwitcherStageManagerDrumRollLayout {
        guard !windowResults.isEmpty else { return .empty }

        let count = windowResults.count
        let safeSelected = min(max(selectedIndex, 0), count - 1)

        let fullSections: [SwitcherStageManagerSection]
        if isGrouped {
            fullSections = buildGroupedRingSections(
                windowResults: windowResults,
                selectedIndex: safeSelected
            )
        } else {
            let ringIndices = drumRollRingIndices(count: count, selectedIndex: safeSelected)
            fullSections = buildFlatRingSections(
                windowResults: windowResults,
                ringIndices: ringIndices
            )
        }
        guard !fullSections.isEmpty else { return .empty }

        // 全セクションおよび各視覚スロット（単体カード・スタック・展開グループ内個別カード）の Y 座標を正確に計測する
        var sectionBounds: [(minY: CGFloat, maxY: CGFloat)] = []
        sectionBounds.reserveCapacity(fullSections.count)
        var slotCenters: [CGFloat] = []
        var currentY: CGFloat = 0
        var selectedSlotPosition: Int?
        var selectedCardCenterY: CGFloat = cardBodyHeight / 2.0
        var selectedSectionIndex = 0

        for (sectionIndex, section) in fullSections.enumerated() {
            if sectionIndex > 0 {
                currentY += sectionSpacing
            }
            let sectionMinY = currentY
            if section.isExpandedMultiWindowGroup {
                currentY += groupInnerPadding
                for (itemOffset, item) in section.items.enumerated() {
                    if itemOffset > 0 {
                        currentY += groupCardSpacing
                    }
                    let cardCenterY = currentY + cardBodyHeight / 2.0
                    let slotPosition = slotCenters.count
                    slotCenters.append(cardCenterY)
                    if item.index == safeSelected {
                        selectedSlotPosition = slotPosition
                        selectedCardCenterY = cardCenterY
                        selectedSectionIndex = sectionIndex
                    }
                    currentY += cardBodyHeight
                }
                currentY += groupInnerPadding
            } else {
                // 単体カードまたは折りたたみスタックは 1 スロットとして計測する
                let slotCenterY = currentY + cardBodyHeight / 2.0
                let slotPosition = slotCenters.count
                slotCenters.append(slotCenterY)
                if section.containsSelectedIndex(safeSelected) {
                    selectedSlotPosition = slotPosition
                    selectedCardCenterY = slotCenterY
                    selectedSectionIndex = sectionIndex
                }
                currentY += cardBodyHeight
            }
            sectionBounds.append((minY: sectionMinY, maxY: currentY))
        }

        let previousCardCenterY: CGFloat? = selectedSlotPosition.flatMap { pos in
            pos > 0 ? slotCenters[pos - 1] : nil
        }
        let nextCardCenterY: CGFloat? = selectedSlotPosition.flatMap { pos in
            pos + 1 < slotCenters.count ? slotCenters[pos + 1] : nil
        }

        let fullTotalHeight = currentY
        let aboveCenterHeight = selectedCardCenterY
        let belowCenterHeight = max(fullTotalHeight - selectedCardCenterY, 0)
        // 偶数枚・展開グループの上下差を含め、選択カードがビューポート縦中央に収まるよう対称高さを算出する
        let requiredHalfHeight = (max(aboveCenterHeight, belowCenterHeight) + scrollVerticalPadding).rounded()
        let idealViewportHeight = requiredHalfHeight * 2.0
        let safeMaxHeight = max(maxViewportHeight, cardBodyHeight)
        let viewportHeight = min(idealViewportHeight, safeMaxHeight).rounded()
        let isOverflowingViewport = idealViewportHeight > safeMaxHeight + 0.5

        let rawForwardStep = previousCardCenterY.map { selectedCardCenterY - $0 }
        let rawBackwardStep = nextCardCenterY.map { $0 - selectedCardCenterY }
        let forwardStepDistance = rawForwardStep ?? rawBackwardStep ?? defaultCardStepDistance
        let backwardStepDistance = rawBackwardStep ?? rawForwardStep ?? defaultCardStepDistance

        let keptSections: [SwitcherStageManagerSection]
        let localSelectedCardCenterY: CGFloat
        let localTotalContentHeight: CGFloat
        let isFirstRingCardIncluded: Bool
        let isLastRingCardIncluded: Bool

        if isOverflowingViewport {
            // ウィンドウ数が多い場合はビューポート外側のオーバースキャン範囲のみを保持し、グループ枠を途中で分断せずに描画負荷を抑える
            let overscanHalfHeight = (viewportHeight / 2.0) + defaultCardStepDistance * 2.5
            let minKeepY = selectedCardCenterY - overscanHalfHeight
            let maxKeepY = selectedCardCenterY + overscanHalfHeight

            var firstKeptIndex = selectedSectionIndex
            var lastKeptIndex = selectedSectionIndex
            for (index, bounds) in sectionBounds.enumerated() {
                if bounds.maxY >= minKeepY && bounds.minY <= maxKeepY {
                    firstKeptIndex = min(firstKeptIndex, index)
                    lastKeptIndex = max(lastKeptIndex, index)
                }
            }

            keptSections = Array(fullSections[firstKeptIndex...lastKeptIndex])
            let originShiftY = sectionBounds[firstKeptIndex].minY
            localSelectedCardCenterY = selectedCardCenterY - originShiftY
            localTotalContentHeight = sectionBounds[lastKeptIndex].maxY - originShiftY
            isFirstRingCardIncluded = firstKeptIndex == 0
            isLastRingCardIncluded = lastKeptIndex == fullSections.count - 1
        } else {
            keptSections = fullSections
            localSelectedCardCenterY = selectedCardCenterY
            localTotalContentHeight = fullTotalHeight
            isFirstRingCardIncluded = true
            isLastRingCardIncluded = true
        }

        let contentTopOffsetY = ((viewportHeight / 2.0) - localSelectedCardCenterY).rounded()
        let firstSectionHeight = keptSections.first.map { sectionHeight(for: $0) }
        let lastSectionHeight = keptSections.last.map { sectionHeight(for: $0) }
        let firstSectionTopY: CGFloat? = keptSections.isEmpty ? nil : contentTopOffsetY
        let lastSectionTopY: CGFloat? = lastSectionHeight.map { height in
            contentTopOffsetY + localTotalContentHeight - height
        }
        let firstCardTopY: CGFloat? = keptSections.first.map { firstSection in
            contentTopOffsetY + (firstSection.isExpandedMultiWindowGroup ? groupInnerPadding : 0)
        }
        let lastCardTopY: CGFloat? = keptSections.last.map { lastSection in
            contentTopOffsetY + localTotalContentHeight
                - (lastSection.isExpandedMultiWindowGroup ? groupInnerPadding : 0)
                - cardBodyHeight
        }

        return SwitcherStageManagerDrumRollLayout(
            sections: keptSections,
            totalContentHeight: localTotalContentHeight,
            selectedCardCenterY: localSelectedCardCenterY,
            viewportHeight: viewportHeight,
            contentTopOffsetY: contentTopOffsetY,
            isOverflowingViewport: isOverflowingViewport,
            forwardStepDistance: forwardStepDistance,
            backwardStepDistance: backwardStepDistance,
            isFirstRingCardIncluded: isFirstRingCardIncluded,
            isLastRingCardIncluded: isLastRingCardIncluded,
            firstCardTopY: firstCardTopY,
            lastCardTopY: lastCardTopY,
            firstSectionTopY: firstSectionTopY,
            lastSectionTopY: lastSectionTopY,
            firstSectionHeight: firstSectionHeight,
            lastSectionHeight: lastSectionHeight
        )
    }

    /// グルーピング OFF 時に環状リング展開済みのインデックス列から単体カードセクション配列を構築する
    /// - Parameters:
    ///   - windowResults: 表示順のウィンドウ検索結果配列
    ///   - ringIndices: 上から下へ並んだ環状インデックス列
    /// - Returns: 描画用セクション配列
    private static func buildFlatRingSections(
        windowResults: [WindowSearchResult],
        ringIndices: [Int]
    ) -> [SwitcherStageManagerSection] {
        ringIndices.map { sourceIndex in
            let result = windowResults[sourceIndex]
            return SwitcherStageManagerSection(
                id: "stage-ring-single-\(result.id)",
                applicationName: result.entry.applicationName,
                representativeEntry: result.entry,
                matchedAppNameRanges: result.matchedAppNameRanges,
                items: [SwitcherStageManagerCardItem(index: sourceIndex, result: result)],
                isMultiWindowGroup: false,
                isCollapsed: false
            )
        }
    }

    /// グルーピング ON 時にアプリグループ単位の環状リングを構築し、選択中グループのみ展開・他複数グループをスタック化する
    /// - Parameters:
    ///   - windowResults: グルーピング反映済みのウィンドウ検索結果配列
    ///   - selectedIndex: 現在選択中の統一インデックス
    /// - Returns: グループ分断のない描画用セクション配列
    private static func buildGroupedRingSections(
        windowResults: [WindowSearchResult],
        selectedIndex: Int
    ) -> [SwitcherStageManagerSection] {
        guard !windowResults.isEmpty else { return [] }

        // 連続する同一アプリ区間をアプリグループとして抽出する（通常はグルーピング済みのため 1 アプリ 1 グループ）
        struct RawGroup {
            let groupKey: String
            let stableID: String
            let firstResult: WindowSearchResult
            let items: [SwitcherStageManagerCardItem]
        }

        var rawGroups: [RawGroup] = []
        var keyOccurrenceCount: [String: Int] = [:]
        var runStart = 0

        while runStart < windowResults.count {
            let firstResult = windowResults[runStart]
            let groupKey = WindowAppGrouping.groupKey(for: firstResult.entry)
            var runEnd = runStart + 1
            while runEnd < windowResults.count {
                let candidateKey = WindowAppGrouping.groupKey(for: windowResults[runEnd].entry)
                guard candidateKey == groupKey else { break }
                runEnd += 1
            }

            let occurrence = keyOccurrenceCount[groupKey, default: 0]
            keyOccurrenceCount[groupKey] = occurrence + 1
            let stableID = occurrence == 0
                ? "stage-ring-group-\(groupKey)"
                : "stage-ring-group-\(groupKey)-\(occurrence)"

            let items = (runStart..<runEnd).map { sourceIndex in
                SwitcherStageManagerCardItem(
                    index: sourceIndex,
                    result: windowResults[sourceIndex]
                )
            }
            rawGroups.append(
                RawGroup(
                    groupKey: groupKey,
                    stableID: stableID,
                    firstResult: firstResult,
                    items: items
                )
            )
            runStart = runEnd
        }

        guard !rawGroups.isEmpty else { return [] }

        let selectedGroupIndex = rawGroups.firstIndex { group in
            group.items.contains(where: { $0.index == selectedIndex })
        } ?? 0
        let groupRingIndices = drumRollRingIndices(
            count: rawGroups.count,
            selectedIndex: selectedGroupIndex
        )

        return groupRingIndices.map { groupIndex in
            let group = rawGroups[groupIndex]
            let isMultiWindow = group.items.count >= 2
            let isCollapsed = isMultiWindow && groupIndex != selectedGroupIndex
            return SwitcherStageManagerSection(
                id: group.stableID,
                applicationName: group.firstResult.entry.applicationName,
                representativeEntry: group.firstResult.entry,
                matchedAppNameRanges: group.firstResult.matchedAppNameRanges,
                items: group.items,
                isMultiWindowGroup: isMultiWindow,
                isCollapsed: isCollapsed
            )
        }
    }
}
