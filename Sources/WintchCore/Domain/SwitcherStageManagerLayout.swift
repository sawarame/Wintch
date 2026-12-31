import CoreGraphics
import Foundation
import QuartzCore

/// ステージマネージャ型カード 1 枚に適用する 3D 傾き・拡大率・影の視覚状態を表す値型
public struct SwitcherStageManagerCardVisualState: Equatable, Sendable {
    /// 非選択カードに適用する基準拡大率（等倍 1.0）
    public static let defaultScale: CGFloat = 1.0

    /// 選択中カードのキャプチャ本体に適用する拡大率（1.10 倍）
    public static let selectedScale: CGFloat = 1.10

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
    /// 3D 傾き角度は状態間で一定に保ちつつ、選択中候補のキャプチャ本体のみ視覚的に `selectedScale`（1.10 倍）へ拡大して視認性を高める
    /// 非選択（ホバー含む）は等倍 `defaultScale`（1.0 倍）を維持し、Reduce Motion ON 時もサイズ差自体は維持する（アニメーションのみビュー側で抑止）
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
        let resolvedScale: CGFloat = isSelected ? selectedScale : defaultScale
        if reduceMotion {
            if isSelected {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: fixedRotationDegrees,
                    scale: resolvedScale,
                    shadowRadius: 12,
                    shadowYOffset: 4
                )
            }
            if isHovered {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: fixedRotationDegrees,
                    scale: resolvedScale,
                    shadowRadius: 9,
                    shadowYOffset: 4
                )
            }
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: resolvedScale,
                shadowRadius: 8,
                shadowYOffset: 4
            )
        }

        if isSelected {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: resolvedScale,
                shadowRadius: 14,
                shadowYOffset: 6
            )
        }
        if isHovered {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: fixedRotationDegrees,
                scale: resolvedScale,
                shadowRadius: 12,
                shadowYOffset: 5
            )
        }
        return SwitcherStageManagerCardVisualState(
            rotationDegrees: fixedRotationDegrees,
            scale: resolvedScale,
            shadowRadius: 10,
            shadowYOffset: 5
        )
    }
}

/// ステージマネージャ型の奥行きフェードマスクを構成するグラデーションストップ値
public struct SwitcherStageManagerDepthFadeStop: Equatable, Sendable {
    /// 手前辺（0.0）〜奥辺（1.0）の正規化位置
    public let location: Double

    /// マスク不透明度（0.0 = 完全透明、1.0 = 完全不透明）
    public let opacity: Double

    /// 奥行きフェードのグラデーションストップを初期化する
    /// - Parameters:
    ///   - location: 手前辺基準の正規化位置（0.0〜1.0）
    ///   - opacity: マスク不透明度（0.0〜1.0）
    public init(location: Double, opacity: Double) {
        self.location = location.isFinite ? min(max(location, 0.0), 1.0) : 0.0
        self.opacity = opacity.isFinite ? min(max(opacity, 0.0), 1.0) : 0.0
    }
}

/// ステージマネージャ型の 3D キャプチャおよびグループ透過背面枠へ適用する奥行きフェードスタイル（手前辺 → 奥辺へなだらかに薄くなるマスク定義）
public struct SwitcherStageManagerDepthFadeStyle: Equatable, Sendable {
    /// 画面端側（手前辺）の基準不透明度（完全不透明）
    public static let nearEdgeOpacity: Double = 1.0

    /// 非選択カードおよび非選択グループ背面枠の画面内側（奥辺）不透明度
    public static let defaultFarEdgeOpacity: Double = 0.60

    /// ホバー中カード（非選択）の画面内側（奥辺）不透明度
    public static let hoveredFarEdgeOpacity: Double = 0.72

    /// 選択中カードおよび選択中グループ背面枠の画面内側（奥辺）不透明度
    public static let selectedFarEdgeOpacity: Double = 0.85

    /// 手前側を十分に鮮明に保つ前半中間ストップ位置
    public static let midNearLocation: Double = 0.35

    /// 前半中間ストップでの減衰係数（手前〜中盤の鮮明さを維持）
    public static let midNearAttenuation: Double = 0.14

    /// 中盤から奥辺にかけて自然減衰させる後半中間ストップ位置
    public static let midFarLocation: Double = 0.72

    /// 後半中間ストップでの減衰係数
    public static let midFarAttenuation: Double = 0.56

    /// 適用対象のステージマネージャ配置位置
    public let position: StageManagerPosition

    /// グラデーション開始点（手前辺・上原点 `[0, 1] × [0, 1]` 正規化座標）
    public let startPoint: CGPoint

    /// グラデーション終了点（奥辺・上原点 `[0, 1] × [0, 1]` 正規化座標）
    public let endPoint: CGPoint

    /// 画面内側（奥辺）の最終不透明度
    public let farEdgeOpacity: Double

    /// 手前辺（0.0）〜奥辺（1.0）の 4 段階グラデーションストップ配列
    public let stops: [SwitcherStageManagerDepthFadeStop]

    /// 奥行きフェードスタイルを初期化する
    /// - Parameters:
    ///   - position: ステージマネージャ配置位置
    ///   - startPoint: 手前辺側の正規化開始座標
    ///   - endPoint: 奥辺側の正規化終了座標
    ///   - farEdgeOpacity: 奥辺の目標不透明度
    ///   - stops: 正規化位置昇順のグラデーションストップ配列
    public init(
        position: StageManagerPosition,
        startPoint: CGPoint,
        endPoint: CGPoint,
        farEdgeOpacity: Double,
        stops: [SwitcherStageManagerDepthFadeStop]
    ) {
        self.position = position
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.farEdgeOpacity = farEdgeOpacity.isFinite ? min(max(farEdgeOpacity, 0.0), 1.0) : Self.nearEdgeOpacity
        self.stops = stops
    }

    /// 配置位置に応じた「画面端側（手前辺）→ 画面内側（奥辺）」の正規化グラデーション始点・終点を返す
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 上原点 `[0, 1] × [0, 1]` 座標系の始点・終点ペア
    public static func gradientEndpoints(
        for position: StageManagerPosition
    ) -> (startPoint: CGPoint, endPoint: CGPoint) {
        switch position {
        case .left:
            return (CGPoint(x: 0.0, y: 0.5), CGPoint(x: 1.0, y: 0.5))
        case .right:
            return (CGPoint(x: 1.0, y: 0.5), CGPoint(x: 0.0, y: 0.5))
        case .top:
            return (CGPoint(x: 0.5, y: 0.0), CGPoint(x: 0.5, y: 1.0))
        case .bottom:
            return (CGPoint(x: 0.5, y: 1.0), CGPoint(x: 0.5, y: 0.0))
        }
    }

    /// 奥辺の目標不透明度から、手前側を鮮明に保ちながら奥辺へなだらかに薄くなる 4 ストップ配列を生成する
    /// - Parameter farEdgeOpacity: 奥辺（`location == 1.0`）の目標不透明度（0.0〜1.0）
    /// - Returns: 4 点のグラデーションストップ配列
    public static func makeStops(farEdgeOpacity: Double) -> [SwitcherStageManagerDepthFadeStop] {
        let clampedFar = farEdgeOpacity.isFinite ? min(max(farEdgeOpacity, 0.0), 1.0) : nearEdgeOpacity
        let drop = nearEdgeOpacity - clampedFar
        return [
            SwitcherStageManagerDepthFadeStop(location: 0.0, opacity: nearEdgeOpacity),
            SwitcherStageManagerDepthFadeStop(location: midNearLocation, opacity: nearEdgeOpacity - drop * midNearAttenuation),
            SwitcherStageManagerDepthFadeStop(location: midFarLocation, opacity: nearEdgeOpacity - drop * midFarAttenuation),
            SwitcherStageManagerDepthFadeStop(location: 1.0, opacity: clampedFar)
        ]
    }

    /// 個別ウィンドウカードの選択・ホバー状態と配置位置から適用すべき奥行きフェードスタイルを算出する
    /// - Parameters:
    ///   - isSelected: カードが現在選択中かどうか
    ///   - isHovered: マウスカーソルがカード上にあるかどうか
    ///   - position: ステージマネージャ配置位置
    /// - Returns: カードのキャプチャ本体（実画像／スケルトン・枠線）へ適用する奥行きフェードスタイル
    public static func resolveForCard(
        isSelected: Bool,
        isHovered: Bool,
        position: StageManagerPosition
    ) -> SwitcherStageManagerDepthFadeStyle {
        let farOpacity: Double
        if isSelected {
            farOpacity = selectedFarEdgeOpacity
        } else if isHovered {
            farOpacity = hoveredFarEdgeOpacity
        } else {
            farOpacity = defaultFarEdgeOpacity
        }
        let endpoints = gradientEndpoints(for: position)
        return SwitcherStageManagerDepthFadeStyle(
            position: position,
            startPoint: endpoints.startPoint,
            endPoint: endpoints.endPoint,
            farEdgeOpacity: farOpacity,
            stops: makeStops(farEdgeOpacity: farOpacity)
        )
    }

    /// 複数ウィンドウグループの 3D 透過背面枠に適用する奥行きフェードスタイルを算出する
    /// - Parameters:
    ///   - isHighlighted: グループ内に選択中ウィンドウを含むかどうか
    ///   - position: ステージマネージャ配置位置
    /// - Returns: グループ透過背面枠へ適用する奥行きフェードスタイル
    public static func resolveForGroupBackdrop(
        isHighlighted: Bool,
        position: StageManagerPosition
    ) -> SwitcherStageManagerDepthFadeStyle {
        let farOpacity = isHighlighted ? selectedFarEdgeOpacity : defaultFarEdgeOpacity
        let endpoints = gradientEndpoints(for: position)
        return SwitcherStageManagerDepthFadeStyle(
            position: position,
            startPoint: endpoints.startPoint,
            endPoint: endpoints.endPoint,
            farEdgeOpacity: farOpacity,
            stops: makeStops(farEdgeOpacity: farOpacity)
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

    /// グルーピング ON かつ同一アプリに 2 枚以上ウィンドウがあるため透過背面枠＋集約アイコンでまとめるかどうか
    public let isMultiWindowGroup: Bool

    /// グループ枠の左下角へ代表アプリアイコン（＋通知バッジ）を 1 つ集約表示するかどうか
    public var showsGroupOverlayAppIcon: Bool {
        isMultiWindowGroup
    }

    /// ステージマネージャセクションを初期化する
    /// - Parameters:
    ///   - id: セクションの一意識別子
    ///   - applicationName: 見出しに表示するアプリケーション名
    ///   - representativeEntry: アイコン・バッジ参照用の代表ウィンドウ項目
    ///   - matchedAppNameRanges: 検索一致時のアプリ名ハイライト範囲
    ///   - items: セクションに属するウィンドウカード一覧
    ///   - isMultiWindowGroup: 透過背面枠＋集約アイコンで複数ウィンドウをまとめる場合は true
    public init(
        id: String,
        applicationName: String,
        representativeEntry: WindowEntry,
        matchedAppNameRanges: [Range<String.Index>],
        items: [SwitcherStageManagerCardItem],
        isMultiWindowGroup: Bool
    ) {
        self.id = id
        self.applicationName = applicationName
        self.representativeEntry = representativeEntry
        self.matchedAppNameRanges = matchedAppNameRanges
        self.items = items
        self.isMultiWindowGroup = isMultiWindowGroup
    }

    /// 指定された統一選択インデックスがこのセクション内のいずれかのウィンドウに一致するかどうか
    /// - Parameter selectedIndex: 現在の選択インデックス
    /// - Returns: セクション内のいずれかのウィンドウが選択中の場合は true
    public func containsSelectedIndex(_ selectedIndex: Int) -> Bool {
        items.contains(where: { $0.index == selectedIndex })
    }
}

/// ドラムロール移動中の個別カードに適用する端遷移ロール
public enum SwitcherStageManagerDrumRollEdgeRole: Equatable, Sendable {
    /// 静止中または内側移動中の通常カード（端フェード・端縮小なし）
    case none
    /// 上端または下端から外側へ退場するカード
    case exiting
    /// 上端または下端の外側から内側へ登場するカード
    case entering
}

/// ドラムロール移動中の個別カードへ適用する端フェード・端縮小パラメータ
public struct SwitcherStageManagerDrumRollCardEdgeEffect: Equatable, Sendable {
    /// カードの端遷移ロール（退場・登場・なし）
    public let role: SwitcherStageManagerDrumRollEdgeRole

    /// 時間ベースの個別不透明度フェードを適用するかどうか（超過端で空間マスクのみの場合は false）
    public let usesOpacityFade: Bool

    /// 端縮小の強度係数（0.0〜1.0、標準の完全端通過時は 1.0）
    public let scaleIntensity: CGFloat

    /// 端遷移エフェクトなし（不透明度 1.0・等倍 1.0）を表す既定値
    public static let none = SwitcherStageManagerDrumRollCardEdgeEffect(
        role: .none,
        usesOpacityFade: false,
        scaleIntensity: 0
    )

    /// 端遷移エフェクトモデルを初期化する
    /// - Parameters:
    ///   - role: カードの端遷移ロール
    ///   - usesOpacityFade: 時間ベースの個別不透明度フェードを適用する場合は true
    ///   - scaleIntensity: 端縮小の強度係数（0.0〜1.0）
    public init(
        role: SwitcherStageManagerDrumRollEdgeRole,
        usesOpacityFade: Bool,
        scaleIntensity: CGFloat
    ) {
        self.role = role
        self.usesOpacityFade = usesOpacityFade
        self.scaleIntensity = scaleIntensity.isFinite ? min(max(scaleIntensity, 0), 1) : 0
    }
}

/// ドラムロールの空間ソフトフェードマスクを構成するグラデーションストップ値
public struct SwitcherStageManagerDrumRollMaskStop: Equatable, Sendable {
    /// ビューポート上端（0.0）〜下端（1.0）の正規化位置
    public let location: Double

    /// マスク不透明度（0.0 = 完全透明、1.0 = 完全不透明）
    public let opacity: Double

    /// マスクストップを初期化する
    /// - Parameters:
    ///   - location: ビューポート上端基準の正規化位置（0.0〜1.0）
    ///   - opacity: マスク不透明度（0.0〜1.0）
    public init(location: Double, opacity: Double) {
        self.location = location.isFinite ? min(max(location, 0.0), 1.0) : 0.0
        self.opacity = opacity.isFinite ? min(max(opacity, 0.0), 1.0) : 0.0
    }
}

/// ドラムロールビューポートの上下端に適用する対称ソフトフェード帯のジオメトリ
public struct SwitcherStageManagerDrumRollFadeGeometry: Equatable, Sendable {
    /// 基準となるドラムロールビューポート高さ（ポイント）
    public let viewportHeight: CGFloat

    /// 上端側で完全透明（opacity = 0.0）へ到達する Y 座標（ビューポート上端基準、ポイント）
    public let topTransparentY: CGFloat

    /// 上端側で完全不透明（opacity = 1.0）へ到達する Y 座標（ビューポート上端基準、ポイント）
    public let topOpaqueY: CGFloat

    /// 下端側で完全不透明（opacity = 1.0）が終了する Y 座標（ビューポート上端基準、ポイント）
    public let bottomOpaqueY: CGFloat

    /// 下端側で完全透明（opacity = 0.0）へ到達する Y 座標（ビューポート上端基準、ポイント）
    public let bottomTransparentY: CGFloat

    /// 上端ソフトフェード帯の幅（ポイント）
    public var topFadeBandHeight: CGFloat {
        max(topOpaqueY - topTransparentY, 0)
    }

    /// 下端ソフトフェード帯の幅（ポイント）
    public var bottomFadeBandHeight: CGFloat {
        max(bottomTransparentY - bottomOpaqueY, 0)
    }

    /// 上下いずれかに有効なソフトフェード帯が存在するかどうか
    public var hasFade: Bool {
        topFadeBandHeight > 0.001 || bottomFadeBandHeight > 0.001
    }

    /// フェードなし（全面不透明）を表すジオメトリを生成する
    /// - Parameter viewportHeight: 基準ビューポート高さ（ポイント）
    /// - Returns: 上下フェード幅 0 のジオメトリ
    public static func none(viewportHeight: CGFloat) -> SwitcherStageManagerDrumRollFadeGeometry {
        let safeHeight = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 0
        return SwitcherStageManagerDrumRollFadeGeometry(
            viewportHeight: safeHeight,
            topTransparentY: 0,
            topOpaqueY: 0,
            bottomOpaqueY: safeHeight,
            bottomTransparentY: safeHeight
        )
    }

    /// フェードジオメトリを初期化する
    /// - Parameters:
    ///   - viewportHeight: 基準ビューポート高さ（ポイント）
    ///   - topTransparentY: 上端側の完全透明 Y 座標（ポイント）
    ///   - topOpaqueY: 上端側の完全不透明開始 Y 座標（ポイント）
    ///   - bottomOpaqueY: 下端側の完全不透明終了 Y 座標（ポイント）
    ///   - bottomTransparentY: 下端側の完全透明 Y 座標（ポイント）
    public init(
        viewportHeight: CGFloat,
        topTransparentY: CGFloat,
        topOpaqueY: CGFloat,
        bottomOpaqueY: CGFloat,
        bottomTransparentY: CGFloat
    ) {
        let safeHeight = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 0
        let safeTopTransparent = topTransparentY.isFinite ? min(max(topTransparentY, 0), safeHeight) : 0
        let safeTopOpaque = topOpaqueY.isFinite ? min(max(topOpaqueY, safeTopTransparent), safeHeight) : safeTopTransparent
        let safeBottomOpaque = bottomOpaqueY.isFinite ? min(max(bottomOpaqueY, safeTopOpaque), safeHeight) : safeHeight
        let safeBottomTransparent = bottomTransparentY.isFinite ? min(max(bottomTransparentY, safeBottomOpaque), safeHeight) : safeHeight
        self.viewportHeight = safeHeight
        self.topTransparentY = safeTopTransparent
        self.topOpaqueY = safeTopOpaque
        self.bottomOpaqueY = safeBottomOpaque
        self.bottomTransparentY = safeBottomTransparent
    }
}

/// ドラムロール 1 ステップ移動時に、押し出される退場カードと新しく現れる登場カードを表す値型
public struct SwitcherStageManagerDrumRollTransition: Equatable, Sendable {
    /// 退場カードが押し出される側の端
    public enum Edge: Equatable, Sendable {
        /// 上端（次候補へ上方向スライド時の退場側）
        case top
        /// 下端（前候補へ下方向スライド時の退場側）
        case bottom
    }

    /// 押し出されて移動しながら退場する一時退場カード（ビューポート外で切り替わる場合は nil）
    public let exitingCard: SwitcherStageManagerCardItem?

    /// 一時退場カードに適用する表示ロール（移動前と同じアイコン表示・サムネイル左余白を引き継ぐ）
    public let exitingCardPresentation: SwitcherStageManagerCardPresentation

    /// 退場カードが押し出される側の端（上端または下端）
    public let exitingEdge: Edge

    /// 退場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）。描画時はスライドオフセットを加算する
    public let exitingCardTargetY: CGFloat

    /// 一時退場カードへ時間ベースの個別不透明度フェードアウトを適用するかどうか（超過端で空間マスクのみで消え切る場合は false）
    public let usesExitingOpacity: Bool

    /// 反対側から新しく見えて時間ベース個別フェードイン対象となる登場カードのウィンドウ ID（空間マスクのみで登場する場合や画面外時は nil）
    public let enteringWindowID: String?

    /// 独立合成グループとしてフェードイン描画する登場カード項目（二重透け防止用、個別フェードイン不要時は nil）
    public let enteringCard: SwitcherStageManagerCardItem?

    /// 独立合成描画する登場カードに適用する表示ロール
    public let enteringCardPresentation: SwitcherStageManagerCardPresentation

    /// 登場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）。描画時はスライドオフセットを加算する
    public let enteringCardTargetY: CGFloat

    /// 登場カードへ時間ベースの個別不透明度フェードインを適用するかどうか（超過端で空間マスクのみで現れる場合は false）
    public let usesEnteringOpacity: Bool

    /// 登場カードを独立合成グループ（`.compositingGroup()`）で描画すべきかどうか
    public var usesCompositeEnteringCard: Bool {
        usesEnteringOpacity && enteringCard != nil && enteringWindowID != nil
    }

    /// ドラムロール遷移モデルを初期化する
    /// - Parameters:
    ///   - exitingCard: 押し出されて退場する一時退場カード（不要時は nil）
    ///   - exitingCardPresentation: 一時退場カードの表示ロール
    ///   - exitingEdge: 退場カードが押し出される端
    ///   - exitingCardTargetY: 退場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）
    ///   - usesExitingOpacity: 一時退場カードへ時間ベースの個別不透明度フェードアウトを適用する場合は true
    ///   - enteringWindowID: 時間ベース個別フェードイン対象となる登場カードのウィンドウ ID（不要時は nil）
    ///   - enteringCard: 独立合成グループ描画する登場カード項目（不要時は nil）
    ///   - enteringCardPresentation: 登場カードの表示ロール
    ///   - enteringCardTargetY: 登場カードの移動完了時目標 Y 座標（ビューポート上端基準、ポイント）
    ///   - usesEnteringOpacity: 登場カードへ時間ベースの個別不透明度フェードインを適用する場合は true
    public init(
        exitingCard: SwitcherStageManagerCardItem?,
        exitingCardPresentation: SwitcherStageManagerCardPresentation = .standalone,
        exitingEdge: Edge,
        exitingCardTargetY: CGFloat,
        usesExitingOpacity: Bool = true,
        enteringWindowID: String?,
        enteringCard: SwitcherStageManagerCardItem? = nil,
        enteringCardPresentation: SwitcherStageManagerCardPresentation = .standalone,
        enteringCardTargetY: CGFloat = 0,
        usesEnteringOpacity: Bool = true
    ) {
        self.exitingCard = exitingCard
        self.exitingCardPresentation = exitingCardPresentation
        self.exitingEdge = exitingEdge
        self.exitingCardTargetY = exitingCardTargetY
        self.usesExitingOpacity = usesExitingOpacity
        self.enteringWindowID = enteringWindowID
        self.enteringCard = enteringCard
        self.enteringCardPresentation = enteringCardPresentation
        self.enteringCardTargetY = enteringCardTargetY
        self.usesEnteringOpacity = usesEnteringOpacity
    }
}

/// 通常スイッチャーのステージマネージャ型における選択カード中央固定・無限ループ（ドラムロール）の計算済みレイアウトモデル
public struct SwitcherStageManagerDrumRollLayout: Equatable, Sendable {
    /// 描画対象の上から下へのセクション一覧（表示上で連続する同一アプリのみグループ枠として構築）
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

    /// ビューポート先頭端（縦は上端、横は左端）を 0 としたときの `sections` 先頭カードの開始座標（候補 0 件時は nil）
    public let firstCardTopY: CGFloat?

    /// ビューポート先頭端（縦は上端、横は左端）を 0 としたときの `sections` 末尾カードの開始座標（候補 0 件時は nil）
    public let lastCardTopY: CGFloat?

    /// このドラムロールレイアウトが対象とするステージマネージャ配置位置（既定値は `.left`）
    public let position: StageManagerPosition

    /// ドラムロールレイアウトモデルを初期化する
    /// - Parameters:
    ///   - sections: 先頭から末尾への表示セクション一覧
    ///   - totalContentHeight: 描画対象セクション全体の主軸サイズ（縦配置は高さ、横配置は幅・ポイント）
    ///   - selectedCardCenterY: コンテンツ先頭端から選択中カード中心までの主軸距離（ポイント）
    ///   - viewportHeight: 選択中カード中心を主軸中央に保つビューポートサイズ（縦配置は高さ、横配置は幅・ポイント）
    ///   - contentTopOffsetY: 選択中カード中心をビューポート主軸中央へ合わせる先頭オフセット（ポイント）
    ///   - isOverflowingViewport: コンテンツがビューポートサイズを超過している場合は true
    ///   - forwardStepDistance: 次候補移動時のスライド距離（ポイント）
    ///   - backwardStepDistance: 前候補移動時のスライド距離（ポイント）
    ///   - isFirstRingCardIncluded: リング全体の先頭カードが `sections` に含まれている場合は true
    ///   - isLastRingCardIncluded: リング全体の末尾カードが `sections` に含まれている場合は true
    ///   - firstCardTopY: ビューポート先頭端基準の先頭カード開始座標（ポイント）
    ///   - lastCardTopY: ビューポート先頭端基準の末尾カード開始座標（ポイント）
    ///   - position: 適用対象のステージマネージャ配置位置（既定値は `.left`）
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
        position: StageManagerPosition = .left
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
        self.position = position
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
        position: .left
    )
}

/// ステージマネージャ型の選択候補背後に敷くスポットライト横帯ハイライトの配置ジオメトリを表す値型
public struct SwitcherStageManagerSpotlightGeometry: Equatable, Sendable {
    /// 基準座標系（通常スイッチャーはビューポート上端基準、検索ランチャーはスクロールコンテンツ上端基準）における横帯の縦中央 Y 座標（ポイント）
    public let centerY: CGFloat

    /// 横帯の縦幅（ポイント・1 カードスロット高さ＋上下余白）
    public let height: CGFloat

    /// 基準座標系における横帯の上端 Y 座標（ポイント）
    public var topY: CGFloat {
        centerY - height / 2.0
    }

    /// 基準座標系における横帯の下端 Y 座標（ポイント）
    public var bottomY: CGFloat {
        centerY + height / 2.0
    }

    /// スポットライト横帯ジオメトリを初期化する
    /// - Parameters:
    ///   - centerY: 基準座標系での縦中央 Y 座標（ポイント）
    ///   - height: 横帯の高さ（ポイント）
    public init(centerY: CGFloat, height: CGFloat) {
        self.centerY = centerY
        self.height = height
    }
}

/// ステージマネージャ型（通常スイッチャー・ドラムロール式）の薄い灰色背景グラデーション描画範囲を表す値型
public struct SwitcherStageManagerBackdropGeometry: Equatable, Sendable {
    /// パネル上端から背景グラデーション開始位置までの上側インセット（ポイント・0 以上）
    public let topInset: CGFloat

    /// パネル下端から背景グラデーション終了位置までの下側インセット（ポイント・0 以上）
    public let bottomInset: CGFloat

    /// 基準となるドラムロールビューポート高さ（ポイント）
    public let viewportHeight: CGFloat

    /// ビューポート上端基準での背景グラデーション下端 Y 座標（ポイント）
    public var bottomY: CGFloat {
        max(viewportHeight - bottomInset, topInset)
    }

    /// ビューポート基準での背景グラデーション描画高さ（ポイント）
    public var height: CGFloat {
        max(bottomY - topInset, 0)
    }

    /// インセットなし（パネル全面）を表す背景ジオメトリを生成する
    /// - Parameter viewportHeight: 基準ビューポート高さ（ポイント・既定値 0）
    /// - Returns: 上下インセット 0 の背景ジオメトリ
    public static func full(viewportHeight: CGFloat = 0) -> SwitcherStageManagerBackdropGeometry {
        let safeHeight = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 0
        return SwitcherStageManagerBackdropGeometry(
            topInset: 0,
            bottomInset: 0,
            viewportHeight: safeHeight
        )
    }

    /// 背景ジオメトリを初期化する
    /// - Parameters:
    ///   - topInset: パネル上端からの上側インセット（ポイント）
    ///   - bottomInset: パネル下端からの下側インセット（ポイント）
    ///   - viewportHeight: 基準となるビューポート高さ（ポイント）
    public init(topInset: CGFloat, bottomInset: CGFloat, viewportHeight: CGFloat) {
        let safeViewportHeight = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 0
        let safeTop = topInset.isFinite ? max(topInset, 0) : 0
        let safeBottom = bottomInset.isFinite ? max(bottomInset, 0) : 0
        self.topInset = safeTop
        self.bottomInset = safeBottom
        self.viewportHeight = safeViewportHeight
    }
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

    /// 統一インデックス（`SwitcherStageManagerCardItem.index`）ごとのコンテンツ上端基準カード中心 Y 座標辞書
    public let cardCenterYByIndex: [Int: CGFloat]

    /// 全セクションの合計コンテンツ高さ（ポイント）
    public let totalHeight: CGFloat

    /// コンテンツレイアウト座標モデルを初期化する
    /// - Parameters:
    ///   - sectionFramesByID: セクション ID ごとのフレーム辞書
    ///   - thumbnailBottomYByCardID: カード ID ごとのサムネイル下端 Y 座標辞書
    ///   - cardCenterYByIndex: 統一インデックスごとのカード中心 Y 座標辞書
    ///   - totalHeight: 全セクションの合計高さ（ポイント）
    public init(
        sectionFramesByID: [String: SectionFrame],
        thumbnailBottomYByCardID: [String: CGFloat],
        cardCenterYByIndex: [Int: CGFloat] = [:],
        totalHeight: CGFloat
    ) {
        self.sectionFramesByID = sectionFramesByID
        self.thumbnailBottomYByCardID = thumbnailBottomYByCardID
        self.cardCenterYByIndex = cardCenterYByIndex
        self.totalHeight = totalHeight
    }

    /// 空のレイアウト座標モデル
    public static let empty = SwitcherStageManagerContentLayoutMetrics(
        sectionFramesByID: [:],
        thumbnailBottomYByCardID: [:],
        cardCenterYByIndex: [:],
        totalHeight: 0
    )
}

/// AppKit `NSScrollView` へ直接適用するプログラムスクロール要求の軸種別
public enum StageManagerScrollAxis: Equatable, Sendable {
    /// 横方向（X 軸）スクロール
    case horizontal
    /// 縦方向（Y 軸）スクロール
    case vertical
}

/// AppKit `NSScrollView` の表示原点へ直接追従させるためのプログラムスクロール要求モデル
public struct StageManagerScrollRequest: Equatable, Sendable {
    /// 同一目標座標への再要求を区別するための単調増加トークン
    public let token: Int
    /// スクロール対象軸
    public let axis: StageManagerScrollAxis
    /// コンテンツ先頭端（左端または上端）からの正の目標スクロール距離（ポイント）
    public let offsetFromStart: CGFloat
    /// 滑らかなイージングアニメーションを適用する場合は true
    public let animated: Bool

    /// スクロール要求モデルを初期化する
    /// - Parameters:
    ///   - token: 要求を識別する単調増加トークン
    ///   - axis: スクロール対象軸
    ///   - offsetFromStart: 先頭端からの目標スクロール距離（ポイント）
    ///   - animated: アニメーション付きでスクロールする場合は true
    public init(
        token: Int,
        axis: StageManagerScrollAxis,
        offsetFromStart: CGFloat,
        animated: Bool
    ) {
        self.token = token
        self.axis = axis
        self.offsetFromStart = offsetFromStart
        self.animated = animated
    }
}

/// ステージマネージャ型検索ランチャーのオーバーレイスクロールインジケーター描画ジオメトリ
public struct SwitcherStageManagerOverlayScrollIndicatorMetrics: Equatable, Sendable {
    /// インジケーターのつまみ（サム）の長さ（ポイント）
    public let thumbLength: CGFloat

    /// トラック先頭端からのつまみ開始オフセット（ポイント）
    public let thumbOffset: CGFloat

    /// インジケーター描画ジオメトリを初期化する
    /// - Parameters:
    ///   - thumbLength: つまみの長さ（ポイント）
    ///   - thumbOffset: トラック先頭端からのオフセット（ポイント）
    public init(thumbLength: CGFloat, thumbOffset: CGFloat) {
        self.thumbLength = thumbLength
        self.thumbOffset = thumbOffset
    }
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

    /// 横 1 列（上・下配置）における 1 ウィンドウカードあたりの基本横幅（ポイント）
    public static let horizontalCardBodyWidth: CGFloat = 188

    /// 横 1 列（上・下配置）におけるカード帯の固定高さ（画面端余白 14pt + グループ枠上下パディング 12pt + カード本体 114pt + 内側フェード余白 30pt = 170pt）
    public static var horizontalStageBandHeight: CGFloat {
        scrollLeadingPadding + groupInnerPadding * 2 + cardBodyHeight + scrollTrailingPadding
    }

    /// 横 1 列（上・下配置）の検索ランチャーにおける検索バー直結「アプリを起動」縦リストの最大高さ上限（ポイント・約 5 行分）
    public static let maxHorizontalAppLaunchListHeight: CGFloat = 200

    /// 横 1 列（上・下配置）の検索ランチャーにおける「アプリを起動」縦リスト 1 行あたりの固定高さ（ポイント）
    public static let horizontalAppLaunchRowHeight: CGFloat = 42

    /// 横 1 列（上・下配置）の検索ランチャーにおける「アプリを起動」縦リストの行間（ポイント）
    public static let horizontalAppLaunchRowSpacing: CGFloat = 4

    /// 横 1 列（上・下配置）の検索ランチャーにおける「アプリを起動」縦リスト 1 行あたりの目安高さ（互換用）
    public static var horizontalAppLaunchRowEstimatedHeight: CGFloat {
        horizontalAppLaunchRowHeight
    }

    /// オーバーレイスクロールインジケーターの横幅（ポイント）
    public static let overlayScrollIndicatorWidth: CGFloat = 3.5

    /// オーバーレイスクロールインジケーターの最小つまみ長さ（ポイント）
    public static let overlayScrollIndicatorMinThumbLength: CGFloat = 24

    /// 横 1 列（上・下配置）の検索ランチャーにおける「アプリを起動」縦リストのコンテンツ全高を算出する
    /// - Parameter appCount: アプリ起動候補の件数
    /// - Returns: 全行と行間を含むコンテンツ合計高さ（ポイント）
    public static func horizontalAppLaunchListContentHeight(appCount: Int) -> CGFloat {
        guard appCount > 0 else { return 0 }
        return CGFloat(appCount) * horizontalAppLaunchRowHeight
            + CGFloat(max(appCount - 1, 0)) * horizontalAppLaunchRowSpacing
    }

    /// 横 1 列（上・下配置）のウィンドウ帯で選択カード中心をビューポート中央へ収めるための目標スクロール X オフセット（正の値）を算出する
    /// - Parameters:
    ///   - cardCenterX: コンテンツ左端基準の選択カード中心 X 座標（ポイント）
    ///   - viewportWidth: 横スクロール領域の可視横幅（ポイント）
    ///   - contentWidth: 横スクロールコンテンツの全体横幅（ポイント）
    /// - Returns: `[0, maxScrollX]` へクランプされた目標スクロール位置（ポイント）
    public static func horizontalScrollTargetOffsetX(
        cardCenterX: CGFloat,
        viewportWidth: CGFloat,
        contentWidth: CGFloat
    ) -> CGFloat {
        guard cardCenterX.isFinite,
              viewportWidth.isFinite, viewportWidth > 0,
              contentWidth.isFinite else {
            return 0
        }
        let maxOffset = max(contentWidth - viewportWidth, 0)
        guard maxOffset > 0 else { return 0 }
        let idealOffset = cardCenterX - viewportWidth / 2.0
        return min(max(idealOffset, 0), maxOffset)
    }

    /// 縦スクロールリストで選択行を可視領域内へ収めるための目標スクロール Y オフセット（上端 0 からの正の距離）を算出する
    /// すでに可視領域内にある場合は現在位置を維持し、上側／下側へはみ出している場合のみ最小限に追従する
    /// - Parameters:
    ///   - itemMinY: コンテンツ上端基準の選択行上端 Y 座標（ポイント）
    ///   - itemHeight: 選択行の高さ（ポイント）
    ///   - currentOffsetY: 現在のスクロール量（上端 0 からの正の距離、ポイント）
    ///   - viewportHeight: スクロール領域の可視高さ（ポイント）
    ///   - contentHeight: コンテンツ全体の高さ（ポイント）
    ///   - edgeMargin: 上下端のソフトフェード等を避けるための追加余白（ポイント・既定値 4）
    /// - Returns: `[0, maxScrollY]` へクランプされた目標スクロール位置（ポイント）
    public static func verticalScrollTargetOffsetY(
        itemMinY: CGFloat,
        itemHeight: CGFloat,
        currentOffsetY: CGFloat,
        viewportHeight: CGFloat,
        contentHeight: CGFloat,
        edgeMargin: CGFloat = 4
    ) -> CGFloat {
        guard itemMinY.isFinite,
              itemHeight.isFinite, itemHeight > 0,
              currentOffsetY.isFinite,
              viewportHeight.isFinite, viewportHeight > 0,
              contentHeight.isFinite else {
            return 0
        }
        let maxOffset = max(contentHeight - viewportHeight, 0)
        guard maxOffset > 0 else { return 0 }

        let safeCurrent = min(max(currentOffsetY, 0), maxOffset)
        let safeMargin = edgeMargin.isFinite ? max(edgeMargin, 0) : 0
        let itemMaxY = itemMinY + itemHeight

        let visibleTop = safeCurrent + safeMargin
        let visibleBottom = safeCurrent + viewportHeight - safeMargin

        if itemMinY < visibleTop {
            return min(max(itemMinY - safeMargin, 0), maxOffset)
        }
        if itemMaxY > visibleBottom {
            return min(max(itemMaxY + safeMargin - viewportHeight, 0), maxOffset)
        }
        return safeCurrent
    }

    /// スクロール量・可視サイズ・全体サイズから極細オーバーレイスクロールインジケーターの描画ジオメトリを算出する
    /// - Parameters:
    ///   - scrollOrigin: ビューポート基準のスクロールオフセット（先頭 0、進行方向へ負の値）
    ///   - viewportExtent: 可視領域サイズ（ポイント）
    ///   - contentExtent: コンテンツ全体サイズ（ポイント）
    ///   - trackLength: インジケーターを描画可能なトラック長さ（ポイント）
    ///   - minThumbLength: つまみの最小長さ（ポイント）
    /// - Returns: スクロール可能な場合はインジケータージオメトリ、スクロール不要時は nil
    public static func overlayScrollIndicatorMetrics(
        scrollOrigin: CGFloat,
        viewportExtent: CGFloat,
        contentExtent: CGFloat,
        trackLength: CGFloat,
        minThumbLength: CGFloat = overlayScrollIndicatorMinThumbLength
    ) -> SwitcherStageManagerOverlayScrollIndicatorMetrics? {
        guard scrollOrigin.isFinite,
              viewportExtent.isFinite, viewportExtent > 0,
              contentExtent.isFinite, contentExtent > viewportExtent + 0.5,
              trackLength.isFinite, trackLength > 0 else {
            return nil
        }

        let ratio = min(max(viewportExtent / contentExtent, 0), 1)
        let safeMinThumb = min(max(minThumbLength, 8), trackLength)
        let thumbLength = min(max((trackLength * ratio).rounded(), safeMinThumb), trackLength)
        let maxScroll = max(contentExtent - viewportExtent, 1)
        let scrolledDistance = min(max(-scrollOrigin, 0), maxScroll)
        let progress = scrolledDistance / maxScroll
        let thumbOffset = (trackLength - thumbLength) * progress
        return SwitcherStageManagerOverlayScrollIndicatorMetrics(
            thumbLength: thumbLength,
            thumbOffset: thumbOffset
        )
    }

    /// 横 1 列（上・下配置）の検索ランチャーにおける「アプリを起動」縦リストの最大スクロール高さを算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: 狭いディスプレイでも画面外へはみ出さないようクランプされた最大高さ（ポイント）
    public static func maxHorizontalAppLaunchListHeight(availableScreenHeight: CGFloat) -> CGFloat {
        guard availableScreenHeight.isFinite, availableScreenHeight > 0 else {
            return maxHorizontalAppLaunchListHeight
        }
        let reserved = horizontalStageBandHeight + SwitcherPanelLayout.searchHeaderReservedHeight + 88
        let usable = max(availableScreenHeight - reserved, 88)
        return min(maxHorizontalAppLaunchListHeight, usable).rounded()
    }

    /// 横 1 列（上・下配置）のウィンドウセクション群に必要な厳密なコンテンツ横幅を算出する
    /// - Parameter sections: 表示対象のウィンドウセクション一覧
    /// - Returns: 左右余白とスペーシングを含む正確なコンテンツ横幅（候補 0 件時は 0）
    public static func horizontalWindowSectionsContentWidth(
        sections: [SwitcherStageManagerSection]
    ) -> CGFloat {
        guard !sections.isEmpty else { return 0 }
        var totalWidth = scrollVerticalPadding * 2 + CGFloat(max(sections.count - 1, 0)) * sectionSpacing
        for section in sections {
            let cardsWidth = CGFloat(section.items.count) * horizontalCardBodyWidth
                + CGFloat(max(section.items.count - 1, 0)) * groupCardSpacing
            if section.isMultiWindowGroup {
                totalWidth += cardsWidth + groupInnerPadding * 2
            } else {
                totalWidth += cardsWidth
            }
        }
        return totalWidth
    }

    /// 配置位置に応じた 1 ウィンドウカードあたりの主軸サイズ（左・右配置は高さ 114pt、上・下配置は幅 188pt）を返す
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 主軸方向の 1 カードサイズ（ポイント）
    public static func cardAxisExtent(for position: StageManagerPosition) -> CGFloat {
        position.isHorizontal ? horizontalCardBodyWidth : cardBodyHeight
    }

    /// 配置位置に応じた単体カード同士の 1 ステップ基準移動距離（ポイント）を返す
    /// - Parameter position: ステージマネージャ配置位置
    /// - Returns: 1 ステップの基準移動距離（ポイント）
    public static func defaultCardStepDistance(for position: StageManagerPosition) -> CGFloat {
        cardAxisExtent(for: position) + sectionSpacing
    }

    /// 選択インジケーター領域が 1 ウィンドウカードスロットの上下に加える余白（左端バーのみのため 0pt）
    public static let spotlightVerticalPadding: CGFloat = 0

    /// 選択インジケーター領域の縦幅（1 カードスロット 114pt）
    public static var spotlightHeight: CGFloat {
        cardBodyHeight + spotlightVerticalPadding * 2
    }

    /// 左端に配置するアクセントインジケーターバーの横幅（ポイント）
    public static let spotlightAccentBarWidth: CGFloat = 3.5

    /// 左端アクセントバーの左端インセット（ポイント）
    public static let spotlightAccentBarLeadingInset: CGFloat = 2

    /// 左端アクセントバーの上下インセット（ポイント・カードスロット上下に余白を残して収める）
    public static let spotlightAccentBarVerticalInset: CGFloat = 6

    /// 検索ランチャーで左端アクセントバーの位置・表示切替を追従させる際のアニメーション時間（秒）
    public static let spotlightTransitionDuration: TimeInterval = 0.14

    /// 検索ランチャーのスクロール領域上下端に適用するソフトフェード帯の高さ（ポイント・先頭カード上端 14pt を損なわない 8pt 幅）
    public static let launcherScrollEdgeFadeHeight: CGFloat = 8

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

    /// 3D 射影によって下方向へ突き出したグループ枠・カードに対して枠線・影・角丸クリップを回避するための安全余裕マージン（ポイント）
    public static let bottomPerspectiveSafetyMargin: CGFloat = 8

    /// 背面キャプチャ層（`.captureOnly`）において非選択のセクションおよびカードへ割り当てる既定の Z 順
    public static let defaultCaptureZIndex: Double = 0

    /// 背面キャプチャ層（`.captureOnly`）において選択中カードおよびその所属セクションへ割り当てる手前描画用の Z 順
    public static let selectedCaptureZIndex: Double = 1

    /// 背面キャプチャ層（`.captureOnly`）でセクションへ適用する Z 順を返す
    /// 選択中カードを含むセクションを非選択セクションより手前に描画し、拡大したキャプチャや影が隣接カードの裏に隠れるのを防ぐ
    /// - Parameter containsSelected: セクション内に現在選択中のウィンドウカードが含まれる場合は true
    /// - Returns: 適用すべき Z 順
    public static func captureSectionZIndex(containsSelected: Bool) -> Double {
        containsSelected ? selectedCaptureZIndex : defaultCaptureZIndex
    }

    /// 背面キャプチャ層（`.captureOnly`）で複数ウィンドウグループ内の個別カードへ適用する Z 順を返す
    /// 選択中の個別カード 1 枚のみを同一グループ内の非選択カードおよびグループ背面枠より手前に描画する
    /// - Parameter isSelected: 対象カードが現在選択中である場合は true
    /// - Returns: 適用すべき Z 順
    public static func captureCardZIndex(isSelected: Bool) -> Double {
        isSelected ? selectedCaptureZIndex : defaultCaptureZIndex
    }

    /// アクティブディスプレイ有効領域の縦中央（画面中央）を、スクロール領域上端を 0 とした座標系の消失点 Y 座標へ変換する
    /// 検索ランチャー（左端・上寄せ上端固定）では、上端余白・検索バー・権限未許可バナー・候補件数に伴うパネル高さ変化を考慮し、
    /// 常に画面全体の縦中央へ 3D パースを収束させるために使用する
    /// - Parameters:
    ///   - availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    ///   - panelHeight: パネル全体の現在の高さ（ポイント・0 以下の場合は標準の上端余白を前提に算出）
    ///   - scrollViewportMinYInPanel: パネル上端からスクロール領域上端までの垂直距離（ポイント）
    /// - Returns: スクロール領域上端を 0 としたときの画面中央（共通消失点）の Y 座標（ポイント・異常入力時は nil）
    public static func screenCenteredVanishingPointY(
        availableScreenHeight: CGFloat,
        panelHeight: CGFloat,
        scrollViewportMinYInPanel: CGFloat
    ) -> CGFloat? {
        guard availableScreenHeight.isFinite, availableScreenHeight > 0 else {
            return nil
        }

        let topMargin = SwitcherPanelLayout.stageManagerVerticalMargin(for: availableScreenHeight)
        let panelTopOffsetInScreen: CGFloat
        if panelHeight.isFinite, panelHeight > 0 {
            if panelHeight >= availableScreenHeight {
                // パネル高さがディスプレイ有効高さ以上のときは上端がディスプレイ上端（オフセット 0）へクランプされる
                panelTopOffsetInScreen = 0
            } else {
                // 下端クランプが発生する大サイズ時は上端オフセットが縮むため最小値で一致させる
                panelTopOffsetInScreen = min(topMargin, max(availableScreenHeight - panelHeight, 0))
            }
        } else {
            panelTopOffsetInScreen = topMargin
        }

        let safeViewportMinY = scrollViewportMinYInPanel.isFinite ? max(scrollViewportMinYInPanel, 0) : 0
        return (availableScreenHeight / 2.0) - panelTopOffsetInScreen - safeViewportMinY
    }

    /// アクティブディスプレイ有効領域の水平中央（画面中央）を、横スクロール領域左端を 0 とした座標系の消失点 X 座標へ変換する
    /// 上・下配置の検索ランチャー（水平中央配置）において、画面全体の水平中央へ 3D パースを収束させるために使用する
    /// - Parameters:
    ///   - availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    ///   - panelWidth: パネル全体の現在の横幅（ポイント・0 以下の場合は利用可能幅全体とみなす）
    ///   - scrollViewportMinXInPanel: パネル左端から横スクロール領域左端までの水平距離（ポイント）
    /// - Returns: 横スクロール領域左端を 0 としたときの画面水平中央（共通消失点）の X 座標（ポイント・異常入力時は nil）
    public static func screenCenteredVanishingPointX(
        availableScreenWidth: CGFloat,
        panelWidth: CGFloat,
        scrollViewportMinXInPanel: CGFloat
    ) -> CGFloat? {
        guard availableScreenWidth.isFinite, availableScreenWidth > 0 else {
            return nil
        }

        let resolvedPanelWidth: CGFloat
        if panelWidth.isFinite, panelWidth > 0 {
            resolvedPanelWidth = min(panelWidth, availableScreenWidth)
        } else {
            resolvedPanelWidth = availableScreenWidth
        }

        let panelLeftOffsetInScreen = max((availableScreenWidth - resolvedPanelWidth) / 2.0, 0)
        let safeViewportMinX = scrollViewportMinXInPanel.isFinite ? max(scrollViewportMinXInPanel, 0) : 0
        return (availableScreenWidth / 2.0) - panelLeftOffsetInScreen - safeViewportMinX
    }

    /// `NSScrollView` のドキュメント領域および可視領域から、ビューポート左端基準の横スクロールオフセット（先頭 0、右スクロールで負）を算出する
    /// - Parameters:
    ///   - documentBounds: `NSScrollView.documentView.bounds`
    ///   - documentVisibleRect: `NSScrollView.documentVisibleRect`（ドキュメント座標系での可視矩形）
    /// - Returns: ビューポート左端を 0 としたコンテンツ左端の水平オフセット（ポイント・異常入力時は 0）
    public static func launcherScrollOriginX(
        documentBounds: CGRect,
        documentVisibleRect: CGRect
    ) -> CGFloat {
        guard documentBounds.minX.isFinite,
              documentBounds.width.isFinite,
              documentVisibleRect.minX.isFinite,
              documentVisibleRect.width.isFinite else {
            return 0
        }
        let scrolledDistance = documentVisibleRect.minX - documentBounds.minX
        return scrolledDistance.isFinite ? -scrolledDistance : 0
    }

    /// `NSScrollView` のドキュメント領域および可視領域から、ビューポート上端基準のスクロールオフセット（先頭 0、下スクロールで負）を算出する
    /// - Parameters:
    ///   - documentBounds: `NSScrollView.documentView.bounds`
    ///   - documentVisibleRect: `NSScrollView.documentVisibleRect`（ドキュメント座標系での可視矩形）
    ///   - isDocumentFlipped: ドキュメントビューが上原点（`isFlipped == true`）かどうか
    /// - Returns: ビューポート上端を 0 としたコンテンツ上端の垂直オフセット（ポイント・異常入力時は 0）
    public static func launcherScrollOriginY(
        documentBounds: CGRect,
        documentVisibleRect: CGRect,
        isDocumentFlipped: Bool
    ) -> CGFloat {
        guard documentBounds.minY.isFinite,
              documentBounds.maxY.isFinite,
              documentBounds.height.isFinite,
              documentVisibleRect.minY.isFinite,
              documentVisibleRect.height.isFinite else {
            return 0
        }

        if isDocumentFlipped {
            // 上原点（SwiftUI 標準）: 下方向へスクロールするほど visibleRect.minY が増加するため符号を反転する
            let scrolledDistance = documentVisibleRect.minY - documentBounds.minY
            return scrolledDistance.isFinite ? -scrolledDistance : 0
        }

        // 下原点（AppKit 既定）: 先頭表示時の visibleRect.minY は max(documentBounds.maxY - visibleRect.height, documentBounds.minY)
        let topVisibleMinY = max(documentBounds.maxY - documentVisibleRect.height, documentBounds.minY)
        let scrolledDistance = topVisibleMinY - documentVisibleRect.minY
        return scrolledDistance.isFinite ? -scrolledDistance : 0
    }

    /// 要素中心の共通消失点からの垂直オフセットを安全な範囲へクランプする
    /// ビューポート内の要素はそのまま厳密な 1 点透視を維持し、オーバースキャンや極端なスクロール位置での射影破綻を防ぐ
    /// - Parameters:
    ///   - elementCenterY: ビューポート上端を 0 とした要素の垂直中心 Y 座標（ポイント）
    ///   - viewportHeight: 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点 Y 座標（ビューポート上端基準・nil または非有限値の場合は `viewportHeight / 2.0` を使用）
    /// - Returns: 安全範囲内へクランプされた垂直オフセット（消失点より上は負、下は正、未確定・異常値時は 0）
    public static func clampedVanishingPointOffsetY(
        elementCenterY: CGFloat,
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat? = nil
    ) -> CGFloat {
        guard viewportHeight.isFinite, viewportHeight > 0, elementCenterY.isFinite else {
            return 0
        }
        let resolvedVanishingPointY: CGFloat
        if let vanishingPointY, vanishingPointY.isFinite {
            resolvedVanishingPointY = vanishingPointY
        } else {
            resolvedVanishingPointY = viewportHeight / 2.0
        }
        let rawDeltaY = elementCenterY - resolvedVanishingPointY
        let maxAbsDeltaY = max(
            viewportHeight * sharedPerspectiveMaxOffsetRatio,
            sharedPerspectiveMinMaxOffset
        )
        return min(max(rawDeltaY, -maxAbsDeltaY), maxAbsDeltaY)
    }

    /// 共通消失点とした 1 点透視 3D 射影変換（`CATransform3D`）を生成する
    /// 共通の左辺回転軸（`rotationAxisOffsetX`）を基準に右辺を奥へ傾け、全サムネイルおよびグループ背面枠の水平辺延長線を同一消失点へ収束させる
    /// - Parameters:
    ///   - elementHeight: 変換対象要素のローカル高さ（ポイント）
    ///   - elementCenterY: ビューポート上端を 0 とした対象要素の中心 Y 座標（ポイント）
    ///   - viewportHeight: ビューポートまたは画面の基準高さ（ポイント・0 以下の場合は中央対称フォールバック）
    ///   - rotationDegrees: Y 軸まわりの回転角度（度・正の値で左辺が手前、右辺が奥へ傾く）
    ///   - rotationAxisOffsetX: 要素ローカル左端から共通回転軸までの水平オフセット（サムネイルは 0、グループ背面枠は `groupInnerPadding`）
    ///   - cameraDistance: カメラから投影面までの焦点距離（ポイント）
    ///   - vanishingPointY: 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0` を使用）
    /// - Returns: SwiftUI `ProjectionTransform` へ直接適用可能な 3D 射影変換行列
    public static func sharedVanishingPointTransform3D(
        elementHeight: CGFloat,
        elementCenterY: CGFloat,
        viewportHeight: CGFloat,
        rotationDegrees: Double,
        rotationAxisOffsetX: CGFloat = 0,
        cameraDistance: CGFloat = sharedPerspectiveCameraDistance,
        vanishingPointY: CGFloat? = nil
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
            viewportHeight: viewportHeight,
            vanishingPointY: vanishingPointY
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

    /// 配置位置（上下左右 4 辺）に応じた共通消失点 1 点透視 3D 射影変換（`CATransform3D`）を生成する
    /// - `.left`: 左辺回転軸・Y 軸 `+θ`（左辺が手前・右辺が奥、縦中央が共通消失点）
    /// - `.right`: 右辺回転軸・Y 軸 `-θ`（右辺が手前・左辺が奥、縦中央が共通消失点）
    /// - `.top`: 上辺回転軸・X 軸 `-θ`（上辺が手前・下辺が奥、横中央が共通消失点）
    /// - `.bottom`: 下辺回転軸・X 軸 `+θ`（下辺が手前・上辺が奥、横中央が共通消失点）
    /// - Parameters:
    ///   - elementSize: 変換対象要素のローカル幅・高さ（ポイント）
    ///   - elementCenterOnAxis: ビューポート先頭端を 0 とした対象要素の主軸中心座標（左右配置は Y、上下配置は X・ポイント）
    ///   - viewportExtent: ビューポートまたは画面の主軸基準サイズ（左右配置は高さ、上下配置は幅・ポイント）
    ///   - rotationDegrees: 3D 回転角度の大きさ（度・正の値を渡す）
    ///   - position: ステージマネージャ配置位置
    ///   - rotationAxisInset: 要素の画面端辺から共通回転軸までの内側オフセット（サムネイルは 0、グループ背面枠は `groupInnerPadding`）
    ///   - cameraDistance: カメラから投影面までの焦点距離（ポイント）
    ///   - vanishingPointOnAxis: 任意の共通消失点座標（ビューポート先頭端基準・nil の場合は `viewportExtent / 2.0`）
    /// - Returns: SwiftUI `ProjectionTransform` へ直接適用可能な 3D 射影変換行列
    public static func sharedVanishingPointTransform3D(
        elementSize: CGSize,
        elementCenterOnAxis: CGFloat,
        viewportExtent: CGFloat,
        rotationDegrees: Double,
        position: StageManagerPosition,
        rotationAxisInset: CGFloat = 0,
        cameraDistance: CGFloat = sharedPerspectiveCameraDistance,
        vanishingPointOnAxis: CGFloat? = nil
    ) -> CATransform3D {
        guard rotationDegrees.isFinite, abs(rotationDegrees) >= 0.001 else {
            return CATransform3DIdentity
        }

        let clampedDegrees = min(
            max(rotationDegrees, -sharedPerspectiveMaxRotationDegrees),
            sharedPerspectiveMaxRotationDegrees
        )
        let safeWidth = (elementSize.width.isFinite && elementSize.width > 0) ? elementSize.width : 0
        let safeHeight = (elementSize.height.isFinite && elementSize.height > 0) ? elementSize.height : 0
        let safeCameraDistance = (cameraDistance.isFinite && cameraDistance > 0)
            ? max(cameraDistance, 120)
            : sharedPerspectiveCameraDistance
        let rawInset = rotationAxisInset.isFinite ? rotationAxisInset : 0
        let maxSafeAxisInset = min(sharedPerspectiveMaxAxisOffsetX, safeCameraDistance * 0.25)
        let clampedInset = min(max(rawInset, 0), maxSafeAxisInset)

        let delta = clampedVanishingPointOffsetY(
            elementCenterY: elementCenterOnAxis,
            viewportHeight: viewportExtent,
            vanishingPointY: vanishingPointOnAxis
        )
        let radians = CGFloat(clampedDegrees * .pi / 180.0)

        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / safeCameraDistance

        switch position {
        case .left:
            let axisX = clampedInset
            let localVanishingY = (safeHeight / 2.0) - delta
            let moveToOrigin = CATransform3DMakeTranslation(-axisX, -localVanishingY, 0)
            let rotateY = CATransform3DMakeRotation(radians, 0, 1, 0)
            let moveBack = CATransform3DMakeTranslation(axisX, localVanishingY, 0)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(moveToOrigin, rotateY), perspective), moveBack)

        case .right:
            let axisX = max(safeWidth - clampedInset, 0)
            let localVanishingY = (safeHeight / 2.0) - delta
            let moveToOrigin = CATransform3DMakeTranslation(-axisX, -localVanishingY, 0)
            let rotateY = CATransform3DMakeRotation(-radians, 0, 1, 0)
            let moveBack = CATransform3DMakeTranslation(axisX, localVanishingY, 0)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(moveToOrigin, rotateY), perspective), moveBack)

        case .top:
            let axisY = clampedInset
            let localVanishingX = (safeWidth / 2.0) - delta
            let moveToOrigin = CATransform3DMakeTranslation(-localVanishingX, -axisY, 0)
            let rotateX = CATransform3DMakeRotation(-radians, 1, 0, 0)
            let moveBack = CATransform3DMakeTranslation(localVanishingX, axisY, 0)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(moveToOrigin, rotateX), perspective), moveBack)

        case .bottom:
            let axisY = max(safeHeight - clampedInset, 0)
            let localVanishingX = (safeWidth / 2.0) - delta
            let moveToOrigin = CATransform3DMakeTranslation(-localVanishingX, -axisY, 0)
            let rotateX = CATransform3DMakeRotation(radians, 1, 0, 0)
            let moveBack = CATransform3DMakeTranslation(localVanishingX, axisY, 0)
            return CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(moveToOrigin, rotateX), perspective), moveBack)
        }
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

    /// ステージマネージャ型一覧のウィンドウセクション群が共通消失点 3D 射影によって
    /// 2D レイアウト下端より下方向へ突き出す最大距離（ポイント）を算出する
    /// 選択切替時にパネル高さが伸縮しないよう、どのカードが選択されても安全に収まる最悪ケース（`maxCardScale` 適用時）を含めて算出する
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション配列
    ///   - panelWidth: ステージマネージャ型パネルの横幅（ポイント）
    ///   - contentOriginY: ビューポート上端からセクション一覧上端までの基準 Y 座標（ポイント）
    ///   - viewportHeight: 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0`）
    ///   - rotationDegrees: Y 軸まわりの 3D 回転角度（度）
    ///   - maxCardScale: 選択中キャプチャの最大拡大率（既定は `SwitcherStageManagerCardVisualState.selectedScale`）
    /// - Returns: 2D コンテンツ下端から下方向への最大突き出し距離（0 以上の整数ポイント・切り上げ）
    public static func projectedBottomOverhang(
        sections: [SwitcherStageManagerSection],
        panelWidth: CGFloat,
        contentOriginY: CGFloat,
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat?,
        rotationDegrees: Double,
        maxCardScale: CGFloat = SwitcherStageManagerCardVisualState.selectedScale
    ) -> CGFloat {
        guard !sections.isEmpty,
              panelWidth.isFinite, panelWidth > 0,
              contentOriginY.isFinite,
              viewportHeight.isFinite, viewportHeight > 0,
              rotationDegrees.isFinite, abs(rotationDegrees) >= 0.001 else {
            return 0
        }

        let metrics = contentLayoutMetrics(for: sections)
        guard metrics.totalHeight > 0 else { return 0 }

        let safeCardScale: CGFloat = (maxCardScale.isFinite && maxCardScale > 0)
            ? maxCardScale
            : SwitcherStageManagerCardVisualState.defaultScale
        // 左辺アンカー（anchor: .leading = (0, previewHeight / 2)）で拡大したときのローカル下端 Y 座標
        let scaledPreviewBottomY = previewHeight * (1.0 + safeCardScale) / 2.0
        let listBottomY = contentOriginY + metrics.totalHeight
        let contentWidth = max(panelWidth - scrollLeadingPadding - scrollTrailingPadding, 80)
        let standaloneThumbMaxWidth = maxPreviewWidth(panelWidth: panelWidth, isMultiWindowGroup: false)
        let groupedThumbMaxWidth = maxPreviewWidth(panelWidth: panelWidth, isMultiWindowGroup: true)

        var maxOverhang: CGFloat = 0

        for section in sections {
            guard let frame = metrics.sectionFramesByID[section.id] else { continue }
            let elementTopY = contentOriginY + frame.minY

            if section.isMultiWindowGroup {
                // 複数ウィンドウグループの透過背面枠（等倍・全幅・回転軸 = groupInnerPadding）の下端 2 頂点を射影する
                let transform = sharedVanishingPointTransform3D(
                    elementHeight: frame.height,
                    elementCenterY: elementTopY + frame.height / 2.0,
                    viewportHeight: viewportHeight,
                    rotationDegrees: rotationDegrees,
                    rotationAxisOffsetX: groupInnerPadding,
                    vanishingPointY: vanishingPointY
                )
                let projectedBL = projectPoint(CGPoint(x: 0, y: frame.height), using: transform)
                let projectedBR = projectPoint(CGPoint(x: contentWidth, y: frame.height), using: transform)
                let projectedMaxY = elementTopY + max(projectedBL.y, projectedBR.y)
                if projectedMaxY.isFinite {
                    maxOverhang = max(maxOverhang, projectedMaxY - listBottomY)
                }

                // グループ内の個別カードが選択中拡大された場合の下端 2 頂点も射影して見切れを防ぐ
                for item in section.items {
                    guard let thumbnailBottomY = metrics.thumbnailBottomYByCardID[item.id] else { continue }
                    let cardTopY = contentOriginY + thumbnailBottomY - previewHeight
                    let cardTransform = sharedVanishingPointTransform3D(
                        elementHeight: previewHeight,
                        elementCenterY: cardTopY + previewHeight / 2.0,
                        viewportHeight: viewportHeight,
                        rotationDegrees: rotationDegrees,
                        rotationAxisOffsetX: 0,
                        vanishingPointY: vanishingPointY
                    )
                    let projectedCardBL = projectPoint(CGPoint(x: 0, y: scaledPreviewBottomY), using: cardTransform)
                    let projectedCardBR = projectPoint(
                        CGPoint(x: groupedThumbMaxWidth * safeCardScale, y: scaledPreviewBottomY),
                        using: cardTransform
                    )
                    let projectedCardMaxY = cardTopY + max(projectedCardBL.y, projectedCardBR.y)
                    if projectedCardMaxY.isFinite {
                        maxOverhang = max(maxOverhang, projectedCardMaxY - listBottomY)
                    }
                }
            } else {
                // 単体カードは拡大時のプレビュー領域下端 2 頂点を射影する
                let transform = sharedVanishingPointTransform3D(
                    elementHeight: previewHeight,
                    elementCenterY: elementTopY + previewHeight / 2.0,
                    viewportHeight: viewportHeight,
                    rotationDegrees: rotationDegrees,
                    rotationAxisOffsetX: 0,
                    vanishingPointY: vanishingPointY
                )
                let projectedBL = projectPoint(CGPoint(x: 0, y: scaledPreviewBottomY), using: transform)
                let projectedBR = projectPoint(
                    CGPoint(x: standaloneThumbMaxWidth * safeCardScale, y: scaledPreviewBottomY),
                    using: transform
                )
                let projectedMaxY = elementTopY + max(projectedBL.y, projectedBR.y)
                if projectedMaxY.isFinite {
                    maxOverhang = max(maxOverhang, projectedMaxY - listBottomY)
                }
            }
        }

        return maxOverhang > 0 ? ceil(maxOverhang) : 0
    }

    /// 検索ランチャーのウィンドウセクション群下端に確保すべき 3D 射影突き出し分の追加下余白（ポイント）を算出する
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション配列
    ///   - panelWidth: ステージマネージャ型パネルの横幅（ポイント）
    ///   - contentOriginY: ビューポート上端からセクション一覧上端までの基準 Y 座標（ポイント）
    ///   - viewportHeight: 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0`）
    ///   - rotationDegrees: Y 軸まわりの 3D 回転角度（度）
    ///   - maxCardScale: 選択中キャプチャの最大拡大率（既定は `SwitcherStageManagerCardVisualState.selectedScale`）
    /// - Returns: 突き出しが発生する場合は突き出し量＋安全余裕マージン、発生しない場合は 0
    public static func launcherWindowSectionsExtraBottomPadding(
        sections: [SwitcherStageManagerSection],
        panelWidth: CGFloat,
        contentOriginY: CGFloat,
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat?,
        rotationDegrees: Double,
        maxCardScale: CGFloat = SwitcherStageManagerCardVisualState.selectedScale
    ) -> CGFloat {
        let overhang = projectedBottomOverhang(
            sections: sections,
            panelWidth: panelWidth,
            contentOriginY: contentOriginY,
            viewportHeight: viewportHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: rotationDegrees,
            maxCardScale: maxCardScale
        )
        guard overhang > 0 else { return 0 }
        return overhang + bottomPerspectiveSafetyMargin
    }

    /// セクション配列から、各セクション（グループ背面枠）および各カードのコンテンツ先頭端基準主軸座標を算出する
    /// - Parameters:
    ///   - sections: 先頭から末尾へ並ぶ表示セクション配列
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: 各セクションのフレーム、各カードサムネイル基準座標、および統一インデックス別カード中心座標の辞書
    public static func contentLayoutMetrics(
        for sections: [SwitcherStageManagerSection],
        position: StageManagerPosition = .left
    ) -> SwitcherStageManagerContentLayoutMetrics {
        guard !sections.isEmpty else { return .empty }

        let cardExtent = cardAxisExtent(for: position)
        let isHorizontal = position.isHorizontal
        var sectionFramesByID: [String: SwitcherStageManagerContentLayoutMetrics.SectionFrame] = [:]
        sectionFramesByID.reserveCapacity(sections.count)
        var thumbnailBottomYByCardID: [String: CGFloat] = [:]
        var cardCenterYByIndex: [Int: CGFloat] = [:]
        var currentPos: CGFloat = 0

        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 {
                currentPos += sectionSpacing
            }
            let sectionMin = currentPos
            if section.isMultiWindowGroup {
                currentPos += groupInnerPadding
            }
            for (itemOffset, item) in section.items.enumerated() {
                if itemOffset > 0 {
                    currentPos += groupCardSpacing
                }
                if isHorizontal {
                    // 横配置ではカード中心 X 座標を保持する
                    thumbnailBottomYByCardID[item.id] = currentPos + cardExtent / 2.0
                } else {
                    // 縦配置ではカード本体が下端揃えで下部オーバーハング分を空けるため、サムネイル下端は cardMinY + previewHeight
                    thumbnailBottomYByCardID[item.id] = currentPos + previewHeight
                }
                cardCenterYByIndex[item.index] = currentPos + cardExtent / 2.0
                currentPos += cardExtent
            }
            if section.isMultiWindowGroup {
                currentPos += groupInnerPadding
            }
            sectionFramesByID[section.id] = SwitcherStageManagerContentLayoutMetrics.SectionFrame(
                minY: sectionMin,
                height: currentPos - sectionMin
            )
        }

        return SwitcherStageManagerContentLayoutMetrics(
            sectionFramesByID: sectionFramesByID,
            thumbnailBottomYByCardID: thumbnailBottomYByCardID,
            cardCenterYByIndex: cardCenterYByIndex,
            totalHeight: currentPos
        )
    }

    /// 通常スイッチャー（ドラムロール式）でビューポート主軸中央へ固定表示するスポットライトジオメトリを算出する
    /// - Parameter layout: 計算済みのドラムロールレイアウト
    /// - Returns: 候補が 1 件以上ある場合は主軸中央固定のジオメトリ、候補 0 件または異常サイズ時は nil
    public static func drumRollSpotlightGeometry(
        for layout: SwitcherStageManagerDrumRollLayout
    ) -> SwitcherStageManagerSpotlightGeometry? {
        guard layout.viewportHeight.isFinite,
              layout.viewportHeight > 0,
              layout.sections.contains(where: { !$0.items.isEmpty }) else {
            return nil
        }
        let slotExtent = layout.position.isHorizontal ? horizontalCardBodyWidth : spotlightHeight
        return SwitcherStageManagerSpotlightGeometry(
            centerY: layout.viewportHeight / 2.0,
            height: slotExtent
        )
    }

    /// 通常スイッチャー（ドラムロール式）の薄い灰色背景グラデーション描画範囲（上下インセット）を算出する
    /// 偶数枚時やグルーピング ON 時の上下高さ差がある場合でも、選択中カードの縦中央固定と 3D 共通消失点を維持したまま、
    /// 先頭セクション上端および末尾セクション下端の背景余白を均等（`scrollVerticalPadding`）へ揃える
    /// - Parameters:
    ///   - layout: 計算済みのドラムロールレイアウト
    ///   - hasPermissionBanner: パネル上部に画面収録権限未許可バナーを表示しているかどうか
    /// - Returns: パネル背景へ適用する上下インセットおよびビューポート基準ジオメトリ
    public static func drumRollBackdropGeometry(
        for layout: SwitcherStageManagerDrumRollLayout,
        hasPermissionBanner: Bool = false
    ) -> SwitcherStageManagerBackdropGeometry {
        guard layout.viewportHeight.isFinite,
              layout.viewportHeight > 0,
              layout.contentTopOffsetY.isFinite,
              layout.totalContentHeight.isFinite,
              layout.totalContentHeight > 0,
              layout.sections.contains(where: { !$0.items.isEmpty }) else {
            return .full(viewportHeight: layout.viewportHeight)
        }

        // オーバースキャン削減済み端は必ずビューポート外までコンテンツが続くため端インセット 0、
        // そうでなければ実際のカード／セクション列端から均等余白（scrollVerticalPadding）へフィットさせることで、
        // 透明フェード滑走路や片側超過時の空き領域による背景間延びを防ぐ
        let rawTopY: CGFloat = layout.isFirstRingCardIncluded
            ? (layout.contentTopOffsetY - scrollVerticalPadding)
            : 0
        let rawBottomY: CGFloat = layout.isLastRingCardIncluded
            ? (layout.contentTopOffsetY + layout.totalContentHeight + scrollVerticalPadding)
            : layout.viewportHeight
        let clampedTopY = min(max(rawTopY, 0), layout.viewportHeight)
        let clampedBottomY = min(max(rawBottomY, clampedTopY), layout.viewportHeight)

        // 異常入力等で有効な描画高さが得られない場合は全面表示へ安全フォールバックする
        guard clampedBottomY > clampedTopY else {
            return .full(viewportHeight: layout.viewportHeight)
        }

        // 権限未許可バナー表示時はバナー背面から末尾セクション下端＋余白まで背景が途切れないよう上側インセットを 0 とする
        let topInset: CGFloat = hasPermissionBanner ? 0 : clampedTopY
        let bottomInset = max(layout.viewportHeight - clampedBottomY, 0)

        return SwitcherStageManagerBackdropGeometry(
            topInset: topInset,
            bottomInset: bottomInset,
            viewportHeight: layout.viewportHeight
        )
    }

    /// 検索ランチャー（スクロール式）で選択中ウィンドウカードの主軸位置へ追従するスポットライトジオメトリを算出する
    /// ウィンドウ候補が 0 件の場合や、アプリ起動候補行の統一インデックスを選択中の場合は nil（非表示）を返す
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション配列
    ///   - selectedIndex: 現在の統一選択インデックス
    ///   - contentOriginY: 基準座標系におけるセクション一覧先頭端の座標（既定は `scrollVerticalPadding`）
    ///   - layoutMetrics: 事前計算済みのコンテンツレイアウト座標（省略時は内部で算出）
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: ウィンドウ候補選択時は 1 カード分のジオメトリ、非表示条件に該当する場合は nil
    public static func launcherSpotlightGeometry(
        sections: [SwitcherStageManagerSection],
        selectedIndex: Int,
        contentOriginY: CGFloat = scrollVerticalPadding,
        layoutMetrics: SwitcherStageManagerContentLayoutMetrics? = nil,
        position: StageManagerPosition = .left
    ) -> SwitcherStageManagerSpotlightGeometry? {
        guard !sections.isEmpty,
              selectedIndex >= 0,
              contentOriginY.isFinite else {
            return nil
        }
        let metrics = layoutMetrics ?? contentLayoutMetrics(for: sections, position: position)
        guard let cardCenter = metrics.cardCenterYByIndex[selectedIndex],
              cardCenter.isFinite else {
            return nil
        }
        let slotExtent = position.isHorizontal ? horizontalCardBodyWidth : spotlightHeight
        return SwitcherStageManagerSpotlightGeometry(
            centerY: contentOriginY + cardCenter,
            height: slotExtent
        )
    }

    /// 検索ランチャーのスクロール領域上下端に適用するソフトフェード帯の割合（0.0〜0.08）を算出する
    /// - Parameters:
    ///   - viewportHeight: スクロール領域の現在の高さ（ポイント）
    ///   - isScrollable: コンテンツが最大高さに達し縦スクロールが発生しているかどうか
    /// - Returns: 上端および下端に適用するソフトフェード帯の割合（非スクロール時は 0.0）
    public static func launcherScrollEdgeFadeFraction(
        viewportHeight: CGFloat,
        isScrollable: Bool
    ) -> Double {
        guard isScrollable, viewportHeight.isFinite, viewportHeight > 0 else {
            return 0
        }
        return Double(min(launcherScrollEdgeFadeHeight / viewportHeight, 0.08))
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

    /// ドラムロール上下端ソフトフェード帯および非超過時透明フェード滑走路の基準幅（ポイント）
    public static let drumRollEdgeFadeBandHeight: CGFloat = 72

    /// 超過時のビューポート高さに対する上下端ソフトフェード帯割合の安全上限
    public static let drumRollMaxOverflowEdgeFadeFraction: Double = 0.14

    /// 空間ソフトフェードマスクの S 字カーブ分割数（片側 `samples + 1` 点でサンプリング）
    public static let drumRollMaskFadeStopSamples: Int = 8

    /// ドラムロール上下端を移動中のカードへ適用する最小縮小率（左辺アンカー・奥行きロール感）
    public static let drumRollEdgeRollMinScale: CGFloat = 0.93

    /// 超過端で空間マスクの完全透明境界付近まで抜け切る場合に二重フェードを抑止するための安全許容幅（ポイント）
    public static let drumRollSpatialMaskClearanceMargin: CGFloat = 8

    /// 入力値（0.0〜1.0）へ 3 次 smoothstep の対称 S 字カーブを適用する
    /// - Parameter value: 正規化進捗（0.0〜1.0、範囲外はクランプ）
    /// - Returns: 両端勾配 0・中央点対称（`f(t) + f(1 - t) == 1`）の補間値
    public static func drumRollSmoothstep(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        let t = min(max(value, 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    /// 入力値（0.0〜1.0）へ 5 次 smootherstep の滑らかな S 字カーブを適用する（空間グラデーションマスク用）
    /// - Parameter value: 正規化位置（0.0〜1.0、範囲外はクランプ）
    /// - Returns: 両端 1 階・2 階微分が 0 となる滑らかな S 字補間値
    public static func drumRollSmootherstep(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        let t = min(max(value, 0.0), 1.0)
        return t * t * t * (t * (6.0 * t - 15.0) + 10.0)
    }

    /// ドラムロールの移動進捗（0.0 = 移動開始、1.0 = 移動完了）から退場カードの対称 S 字不透明度を算出する
    /// - Parameter progress: アニメーション進捗（0.0〜1.0）
    /// - Returns: 退場カードへ適用する不透明度（1.0 → 0.0、`entering(1 - p)` と完全対称）
    public static func drumRollExitingOpacity(progress: Double) -> Double {
        1.0 - drumRollSmoothstep(progress)
    }

    /// ドラムロールの移動進捗（0.0 = 移動開始、1.0 = 移動完了）から登場カードの対称 S 字不透明度を算出する
    /// - Parameter progress: アニメーション進捗（0.0〜1.0）
    /// - Returns: 登場カードへ適用する不透明度（0.0 → 1.0、`exiting(1 - p)` と完全対称）
    public static func drumRollEnteringOpacity(progress: Double) -> Double {
        drumRollSmoothstep(progress)
    }

    /// カードの端遷移ロール・進捗・個別フェード有効フラグから適用すべき不透明度を算出する
    /// - Parameters:
    ///   - role: カードの端遷移ロール
    ///   - progress: アニメーション進捗（0.0〜1.0）
    ///   - usesOpacityFade: 時間ベースの個別不透明度フェードを適用する場合は true（超過端で空間マスクのみの場合は false）
    /// - Returns: カードへ適用する不透明度（0.0〜1.0）
    public static func drumRollCardOpacity(
        role: SwitcherStageManagerDrumRollEdgeRole,
        progress: Double,
        usesOpacityFade: Bool
    ) -> Double {
        guard usesOpacityFade else { return 1.0 }
        switch role {
        case .none:
            return 1.0
        case .exiting:
            return drumRollExitingOpacity(progress: progress)
        case .entering:
            return drumRollEnteringOpacity(progress: progress)
        }
    }

    /// カードの端遷移ロール・進捗・進入強度・視差効果軽減設定から左辺アンカー縮小スケールを算出する
    /// - Parameters:
    ///   - role: カードの端遷移ロール
    ///   - progress: アニメーション進捗（0.0〜1.0）
    ///   - intensity: 縮小強度係数（0.0〜1.0、標準の完全端通過時は 1.0）
    ///   - reduceMotion: OS の「視差効果を減らす」設定が有効かどうか（有効時は常に等倍 1.0）
    /// - Returns: カードへ適用する拡大率（静止時・Reduce Motion ON 時は 1.0、端通過中は `drumRollEdgeRollMinScale`〜1.0）
    public static func drumRollCardScale(
        role: SwitcherStageManagerDrumRollEdgeRole,
        progress: Double,
        intensity: CGFloat = 1.0,
        reduceMotion: Bool = false
    ) -> CGFloat {
        guard !reduceMotion, intensity.isFinite else { return 1.0 }
        let safeIntensity = min(max(intensity, 0.0), 1.0)
        guard safeIntensity > 0 else { return 1.0 }

        let maxShrink = (1.0 - drumRollEdgeRollMinScale) * safeIntensity
        let eased = CGFloat(drumRollSmoothstep(progress))
        switch role {
        case .none:
            return 1.0
        case .exiting:
            return 1.0 - maxShrink * eased
        case .entering:
            return (1.0 - maxShrink) + maxShrink * eased
        }
    }

    /// ドラムロールレイアウトからカード列上下端および超過状態に応じた上下対称のソフトフェード帯ジオメトリを算出する
    /// - Parameter layout: 計算済みのドラムロールレイアウト
    /// - Returns: 上下同一幅のソフトフェード帯ジオメトリ（候補 1 件以下時はフェードなし）
    public static func drumRollFadeGeometry(
        for layout: SwitcherStageManagerDrumRollLayout
    ) -> SwitcherStageManagerDrumRollFadeGeometry {
        guard layout.viewportHeight.isFinite,
              layout.viewportHeight > 0,
              layout.contentTopOffsetY.isFinite,
              layout.totalContentHeight.isFinite,
              layout.totalContentHeight > 0 else {
            return .none(viewportHeight: layout.viewportHeight)
        }

        let cardCount = layout.sections.reduce(0) { $0 + $1.items.count }
        guard cardCount >= 2 else {
            return .none(viewportHeight: layout.viewportHeight)
        }

        let contentTopY = layout.contentTopOffsetY
        let contentBottomY = layout.contentTopOffsetY + layout.totalContentHeight

        if !layout.isOverflowingViewport {
            // 非超過時は静止中カード列 [contentTopY, contentBottomY] を完全不透明ゾーンに保ちつつ、
            // 両側で確保可能な実空き最小値へクランプした上下同一幅のソフトフェード帯をカード列の外側へ配置する
            let availableTop = max(contentTopY, 0)
            let availableBottom = max(layout.viewportHeight - contentBottomY, 0)
            let availableSide = min(availableTop, availableBottom)
            let bandHeight = min(drumRollEdgeFadeBandHeight, availableSide)
            guard bandHeight > 0.001 else {
                return .none(viewportHeight: layout.viewportHeight)
            }
            return SwitcherStageManagerDrumRollFadeGeometry(
                viewportHeight: layout.viewportHeight,
                topTransparentY: contentTopY - bandHeight,
                topOpaqueY: contentTopY,
                bottomOpaqueY: contentBottomY,
                bottomTransparentY: contentBottomY + bandHeight
            )
        }

        // 超過時は中央選択カード領域を侵食しない上限内で両端同一幅の広幅ソフトフェード帯を確保する
        let cardExtent = cardAxisExtent(for: layout.position)
        let maxSafeHalfBand = max((layout.viewportHeight - cardExtent) / 2.0, 0)
        let bandHeight = min(
            drumRollEdgeFadeBandHeight,
            layout.viewportHeight * CGFloat(drumRollMaxOverflowEdgeFadeFraction),
            maxSafeHalfBand
        )
        guard bandHeight > 0.001 else {
            return .none(viewportHeight: layout.viewportHeight)
        }

        let halfHeight = layout.viewportHeight / 2.0
        // 片側のみリング端がビューポート内側に十分空いている場合（例: 6 枚片側超過の上側）はカード列端基準へ揃え、
        // そうでない場合はビューポート端基準で上下同一幅のフェード帯を適用する
        let topOpaqueY: CGFloat = (layout.isFirstRingCardIncluded && contentTopY > bandHeight)
            ? min(contentTopY, halfHeight)
            : bandHeight
        let topTransparentY = max(topOpaqueY - bandHeight, 0)

        let bottomSpace = layout.viewportHeight - contentBottomY
        let bottomOpaqueY: CGFloat = (layout.isLastRingCardIncluded && bottomSpace > bandHeight)
            ? max(contentBottomY, halfHeight)
            : (layout.viewportHeight - bandHeight)
        let bottomTransparentY = min(bottomOpaqueY + bandHeight, layout.viewportHeight)

        return SwitcherStageManagerDrumRollFadeGeometry(
            viewportHeight: layout.viewportHeight,
            topTransparentY: topTransparentY,
            topOpaqueY: topOpaqueY,
            bottomOpaqueY: bottomOpaqueY,
            bottomTransparentY: bottomTransparentY
        )
    }

    /// ドラムロールのフェードジオメトリから滑らかな S 字カーブ（smootherstep）のマスクグラデーションストップ列を生成する
    /// - Parameter fadeGeometry: 計算済みのフェード帯ジオメトリ
    /// - Returns: ビューポート上端（0.0）〜下端（1.0）へ単調非減少に並ぶマスクストップ配列（フェードなし時は空配列）
    public static func drumRollMaskStops(
        for fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry
    ) -> [SwitcherStageManagerDrumRollMaskStop] {
        guard fadeGeometry.hasFade,
              fadeGeometry.viewportHeight.isFinite,
              fadeGeometry.viewportHeight > 0 else {
            return []
        }

        let height = Double(fadeGeometry.viewportHeight)
        let samples = max(drumRollMaskFadeStopSamples, 2)
        var stops: [SwitcherStageManagerDrumRollMaskStop] = []
        stops.reserveCapacity((samples + 1) * 2 + 2)

        if fadeGeometry.topTransparentY > 0.001 {
            stops.append(SwitcherStageManagerDrumRollMaskStop(location: 0.0, opacity: 0.0))
        }

        if fadeGeometry.topFadeBandHeight > 0.001 {
            for stepIndex in 0...samples {
                let t = Double(stepIndex) / Double(samples)
                let y = fadeGeometry.topTransparentY + fadeGeometry.topFadeBandHeight * CGFloat(t)
                stops.append(
                    SwitcherStageManagerDrumRollMaskStop(
                        location: Double(y) / height,
                        opacity: drumRollSmootherstep(t)
                    )
                )
            }
        } else {
            stops.append(
                SwitcherStageManagerDrumRollMaskStop(
                    location: Double(fadeGeometry.topOpaqueY) / height,
                    opacity: 1.0
                )
            )
        }

        if fadeGeometry.bottomFadeBandHeight > 0.001 {
            for stepIndex in 0...samples {
                let t = Double(stepIndex) / Double(samples)
                let y = fadeGeometry.bottomOpaqueY + fadeGeometry.bottomFadeBandHeight * CGFloat(t)
                stops.append(
                    SwitcherStageManagerDrumRollMaskStop(
                        location: Double(y) / height,
                        opacity: 1.0 - drumRollSmootherstep(t)
                    )
                )
            }
        } else {
            stops.append(
                SwitcherStageManagerDrumRollMaskStop(
                    location: Double(fadeGeometry.bottomOpaqueY) / height,
                    opacity: 1.0
                )
            )
        }

        if fadeGeometry.bottomTransparentY < fadeGeometry.viewportHeight - 0.001 {
            stops.append(SwitcherStageManagerDrumRollMaskStop(location: 1.0, opacity: 0.0))
        }

        return stops
    }

    /// 指定カードの両端フェード帯への進入度（0.0 = 完全不透明ゾーン内、1.0 = 完全透明境界到達・外側）を算出する
    /// - Parameters:
    ///   - cardTopY: ビューポート先頭端基準のカード開始座標（ポイント）
    ///   - fadeGeometry: 適用中のソフトフェード帯ジオメトリ
    ///   - cardExtent: 1 カードの主軸サイズ（既定値は `cardBodyHeight`）
    /// - Returns: フェード帯への進入度（0.0〜1.0）
    public static func drumRollEdgePenetration(
        cardTopY: CGFloat,
        fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry,
        cardExtent: CGFloat = cardBodyHeight
    ) -> CGFloat {
        guard fadeGeometry.hasFade, cardTopY.isFinite else { return 0 }
        let cardBottomY = cardTopY + cardExtent
        if cardBottomY <= fadeGeometry.topTransparentY || cardTopY >= fadeGeometry.bottomTransparentY {
            return 1.0
        }

        let cardMidY = cardTopY + cardExtent / 2.0
        let topPenetration: CGFloat
        if fadeGeometry.topFadeBandHeight > 0.001, cardMidY < fadeGeometry.topOpaqueY {
            topPenetration = min(max((fadeGeometry.topOpaqueY - cardMidY) / fadeGeometry.topFadeBandHeight, 0), 1)
        } else {
            topPenetration = 0
        }

        let bottomPenetration: CGFloat
        if fadeGeometry.bottomFadeBandHeight > 0.001, cardMidY > fadeGeometry.bottomOpaqueY {
            bottomPenetration = min(max((cardMidY - fadeGeometry.bottomOpaqueY) / fadeGeometry.bottomFadeBandHeight, 0), 1)
        } else {
            bottomPenetration = 0
        }

        return max(topPenetration, bottomPenetration)
    }

    /// ドラムロールのセクション内通常カードについて、超過時の両端通過に伴う端縮小エフェクトを算出する
    /// 静止中（`startSlideOffset == 0`）および Reduce Motion ON 時、ならびに内側移動カードは `.none`（等倍 1.0）を返す
    /// - Parameters:
    ///   - baseCardTopY: 移動完了時（静止時）のビューポート先頭端基準カード開始座標（ポイント）
    ///   - startSlideOffset: 現在進行中スライドの開始オフセット（次へ: 正、前へ: 負、静止時は 0）
    ///   - fadeGeometry: 適用中のソフトフェード帯ジオメトリ
    ///   - reduceMotion: OS の「視差効果を減らす」設定が有効かどうか
    ///   - cardExtent: 1 カードの主軸サイズ（既定値は `cardBodyHeight`）
    /// - Returns: カードへ適用する端縮小エフェクト（時間ベース個別不透明度は常に false とし空間マスクへ委ねる）
    public static func drumRollSectionCardEdgeEffect(
        baseCardTopY: CGFloat,
        startSlideOffset: CGFloat,
        fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry,
        reduceMotion: Bool = false,
        cardExtent: CGFloat = cardBodyHeight
    ) -> SwitcherStageManagerDrumRollCardEdgeEffect {
        guard !reduceMotion,
              fadeGeometry.hasFade,
              baseCardTopY.isFinite,
              startSlideOffset.isFinite,
              abs(startSlideOffset) >= 0.5 else {
            return .none
        }

        let startTopY = baseCardTopY + startSlideOffset
        let endTopY = baseCardTopY
        let startBottomY = startTopY + cardExtent
        let endBottomY = endTopY + cardExtent
        let clearance = drumRollSpatialMaskClearanceMargin

        if startSlideOffset > 0 {
            // 次へスライド（縦は上、横は左）: 先頭端から透明境界外へ抜け切る退場カード
            if startBottomY > fadeGeometry.topTransparentY,
               endBottomY <= fadeGeometry.topTransparentY + clearance {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .exiting,
                    usesOpacityFade: false,
                    scaleIntensity: 1.0
                )
            }
            // 末尾端の透明境界外から可視領域へ入ってくる登場カード
            if startTopY >= fadeGeometry.bottomTransparentY - clearance,
               endTopY < fadeGeometry.bottomTransparentY {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .entering,
                    usesOpacityFade: false,
                    scaleIntensity: 1.0
                )
            }
            // 末尾端フェード帯の途中から内側へ入ってくるカードは進入度に応じた穏やかな復元を行う
            let startPenetration = drumRollEdgePenetration(cardTopY: startTopY, fadeGeometry: fadeGeometry, cardExtent: cardExtent)
            let endPenetration = drumRollEdgePenetration(cardTopY: endTopY, fadeGeometry: fadeGeometry, cardExtent: cardExtent)
            if startTopY > fadeGeometry.bottomOpaqueY - cardExtent / 2.0,
               startPenetration > 0.01,
               endPenetration < startPenetration {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .entering,
                    usesOpacityFade: false,
                    scaleIntensity: startPenetration
                )
            }
        } else {
            // 前へスライド（縦は下、横は右）: 末尾端から透明境界外へ抜け切る退場カード
            if startTopY < fadeGeometry.bottomTransparentY,
               endTopY >= fadeGeometry.bottomTransparentY - clearance {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .exiting,
                    usesOpacityFade: false,
                    scaleIntensity: 1.0
                )
            }
            // 先頭端の透明境界外から可視領域へ入ってくる登場カード
            if startBottomY <= fadeGeometry.topTransparentY + clearance,
               endBottomY > fadeGeometry.topTransparentY {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .entering,
                    usesOpacityFade: false,
                    scaleIntensity: 1.0
                )
            }
            // 先頭端フェード帯の途中から内側へ入ってくるカードは進入度に応じた穏やかな復元を行う
            let startPenetration = drumRollEdgePenetration(cardTopY: startTopY, fadeGeometry: fadeGeometry, cardExtent: cardExtent)
            let endPenetration = drumRollEdgePenetration(cardTopY: endTopY, fadeGeometry: fadeGeometry, cardExtent: cardExtent)
            if startBottomY < fadeGeometry.topOpaqueY + cardExtent / 2.0,
               startPenetration > 0.01,
               endPenetration < startPenetration {
                return SwitcherStageManagerDrumRollCardEdgeEffect(
                    role: .entering,
                    usesOpacityFade: false,
                    scaleIntensity: startPenetration
                )
            }
        }

        return .none
    }

    /// ドラムロールビューポートの上下端に適用するソフトフェード帯の基準割合（0.0〜0.5）を算出する（互換・診断用）
    /// 実際の描画ではカード列上下端基準の `drumRollFadeGeometry(for:)` および `drumRollMaskStops(for:)` を使用する
    /// - Parameters:
    ///   - viewportHeight: 現在のビューポート高さ（ポイント）
    ///   - isOverflowing: コンテンツがビューポート高さを超過しているかどうか
    /// - Returns: 上端および下端に適用するソフトフェード帯の基準割合
    public static func drumRollEdgeFadeFraction(
        viewportHeight: CGFloat,
        isOverflowing: Bool
    ) -> Double {
        let safeHeight = max(viewportHeight, 1.0)
        if isOverflowing {
            return Double(min(drumRollEdgeFadeBandHeight / safeHeight, CGFloat(drumRollMaxOverflowEdgeFadeFraction)))
        }
        return Double(min(drumRollEdgeFadeBandHeight / safeHeight, 0.25))
    }

    /// 移動前後のドラムロールレイアウトとスライドオフセットから、一時退場カードおよび登場フェード対象を算出する
    /// 超過端で空間マスクのみにより完全にフェードアウト／フェードインが完結する場合は時間ベース個別 `opacity` を抑止し二重フェードを防ぐ
    /// - Parameters:
    ///   - previousLayout: 選択移動前のドラムロールレイアウト
    ///   - nextLayout: 選択移動後のドラムロールレイアウト
    ///   - direction: キー移動方向（次へ: +1、前へ: -1）
    ///   - previousSlideOffset: 今回のキー入力直前の推定残りスライドオフセット（ポイント）
    ///   - resolvedSlideOffset: 今回のキー入力で適用された新しいスライド開始オフセット（ポイント）
    /// - Returns: 退場カードまたは個別登場フェード対象が存在する場合は遷移モデル、不要時は nil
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

        let position = nextLayout.position
        let cardExtent = cardAxisExtent(for: position)
        let previousFade = drumRollFadeGeometry(for: previousLayout)
        let nextFade = drumRollFadeGeometry(for: nextLayout)
        let previousVisibleTop = previousFade.hasFade ? previousFade.topTransparentY : 0
        let previousVisibleBottom = previousFade.hasFade ? previousFade.bottomTransparentY : previousLayout.viewportHeight
        let nextVisibleTop = nextFade.hasFade ? nextFade.topTransparentY : 0
        let nextVisibleBottom = nextFade.hasFade ? nextFade.bottomTransparentY : nextLayout.viewportHeight
        let clearance = drumRollSpatialMaskClearanceMargin

        let exitingEdge: SwitcherStageManagerDrumRollTransition.Edge = direction > 0 ? .top : .bottom
        var exitingCard: SwitcherStageManagerCardItem?
        var exitingPresentation: SwitcherStageManagerCardPresentation = .standalone
        var exitingTargetY: CGFloat = 0
        var usesExitingOpacity = true

        var enteringWindowID: String?
        var enteringCard: SwitcherStageManagerCardItem?
        var enteringPresentation: SwitcherStageManagerCardPresentation = .standalone
        var enteringTargetY: CGFloat = 0
        var usesEnteringOpacity = false

        if direction > 0 {
            // 次へスライド（縦は上、横は左）: 直前のリング先頭カードが可視領域内に見えていた場合は先頭端へ一時退場させる
            if previousLayout.isFirstRingCardIncluded,
               let firstSection = previousLayout.sections.first,
               let firstItem = firstSection.items.first,
               let firstCardTopY = previousLayout.firstCardTopY {
                let visualY = firstCardTopY + previousSlideOffset
                let isVisibleBeforeMove = (visualY + cardExtent) > previousVisibleTop && visualY < previousVisibleBottom
                if isVisibleBeforeMove {
                    let targetY = visualY - resolvedSlideOffset
                    exitingCard = firstItem
                    exitingPresentation = cardPresentation(in: firstSection, itemOffset: 0, position: position)
                    exitingTargetY = targetY
                    // 移動完了時点で空間マスクの完全透明境界より外へ抜け切る場合は個別不透明度を掛けず二重フェードを防ぐ
                    let clearedBySpatialMask = previousFade.hasFade
                        && (targetY + cardExtent) <= (previousFade.topTransparentY + clearance)
                    usesExitingOpacity = !clearedBySpatialMask
                }
            }

            // 反対側（末尾端）へ新しく回り込んだリング末尾カードが可視領域内に見えている場合、
            // 空間マスクの外側から出発して空間マスクのみで現れる超過端を除き、個別フェードイン対象とする
            if nextLayout.isLastRingCardIncluded,
               let lastSection = nextLayout.sections.last,
               let lastItem = lastSection.items.last,
               let lastCardTopY = nextLayout.lastCardTopY {
                let isVisibleAfterMove = (lastCardTopY + cardExtent) > nextVisibleTop && lastCardTopY < nextVisibleBottom
                if isVisibleAfterMove {
                    let enteringStartY = lastCardTopY + resolvedSlideOffset
                    let startsOutsideSpatialMask = nextFade.hasFade
                        && enteringStartY >= (nextFade.bottomTransparentY - clearance)
                    if !startsOutsideSpatialMask {
                        enteringWindowID = lastItem.result.entry.id
                        enteringCard = lastItem
                        enteringPresentation = cardPresentation(
                            in: lastSection,
                            itemOffset: max(lastSection.items.count - 1, 0),
                            position: position
                        )
                        enteringTargetY = lastCardTopY
                        usesEnteringOpacity = true
                    }
                }
            }
        } else {
            // 前へスライド（縦は下、横は右）: 直前のリング末尾カードが可視領域内に見えていた場合は末尾端へ一時退場させる
            if previousLayout.isLastRingCardIncluded,
               let lastSection = previousLayout.sections.last,
               let lastItem = lastSection.items.last,
               let lastCardTopY = previousLayout.lastCardTopY {
                let visualY = lastCardTopY + previousSlideOffset
                let isVisibleBeforeMove = (visualY + cardExtent) > previousVisibleTop && visualY < previousVisibleBottom
                if isVisibleBeforeMove {
                    let targetY = visualY - resolvedSlideOffset
                    exitingCard = lastItem
                    exitingPresentation = cardPresentation(
                        in: lastSection,
                        itemOffset: max(lastSection.items.count - 1, 0),
                        position: position
                    )
                    exitingTargetY = targetY
                    let clearedBySpatialMask = previousFade.hasFade
                        && targetY >= (previousFade.bottomTransparentY - clearance)
                    usesExitingOpacity = !clearedBySpatialMask
                }
            }

            // 反対側（先頭端）へ新しく回り込んだリング先頭カードが可視領域内に見えている場合、
            // 空間マスクの外側から出発して空間マスクのみで現れる超過端を除き、個別フェードイン対象とする
            if nextLayout.isFirstRingCardIncluded,
               let firstSection = nextLayout.sections.first,
               let firstItem = firstSection.items.first,
               let firstCardTopY = nextLayout.firstCardTopY {
                let isVisibleAfterMove = (firstCardTopY + cardExtent) > nextVisibleTop && firstCardTopY < nextVisibleBottom
                if isVisibleAfterMove {
                    let enteringStartY = firstCardTopY + resolvedSlideOffset
                    let startsOutsideSpatialMask = nextFade.hasFade
                        && (enteringStartY + cardExtent) <= (nextFade.topTransparentY + clearance)
                    if !startsOutsideSpatialMask {
                        enteringWindowID = firstItem.result.entry.id
                        enteringCard = firstItem
                        enteringPresentation = cardPresentation(in: firstSection, itemOffset: 0, position: position)
                        enteringTargetY = firstCardTopY
                        usesEnteringOpacity = true
                    }
                }
            }
        }

        guard exitingCard != nil || enteringWindowID != nil else {
            return nil
        }

        return SwitcherStageManagerDrumRollTransition(
            exitingCard: exitingCard,
            exitingCardPresentation: exitingPresentation,
            exitingEdge: exitingEdge,
            exitingCardTargetY: exitingTargetY,
            usesExitingOpacity: usesExitingOpacity,
            enteringWindowID: enteringWindowID,
            enteringCard: enteringCard,
            enteringCardPresentation: enteringPresentation,
            enteringCardTargetY: enteringTargetY,
            usesEnteringOpacity: usesEnteringOpacity
        )
    }

    /// パネル横幅・グループ所属有無・配置位置から、カード内サムネイルが使用可能な最大横幅を算出する
    /// - Parameters:
    ///   - panelWidth: ステージマネージャ型サイドパネルの横幅（ポイント）
    ///   - isMultiWindowGroup: 複数ウィンドウグループ背面枠内のカードかどうか
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: サムネイル描画に利用可能な最大横幅（ポイント）
    public static func maxPreviewWidth(
        panelWidth: CGFloat,
        isMultiWindowGroup: Bool,
        position: StageManagerPosition = .left
    ) -> CGFloat {
        if position.isHorizontal {
            if isMultiWindowGroup {
                return max(horizontalCardBodyWidth, 64)
            }
            return max(horizontalCardBodyWidth - standaloneThumbnailLeadingPadding, 64)
        }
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
    /// - Returns: 縦 1 列描画用のセクション配列
    public static func buildSections(
        windowResults: [WindowSearchResult],
        windowGroups: [WindowAppGroup]?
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
                return SwitcherStageManagerSection(
                    id: "stage-group-\(group.id)",
                    applicationName: group.applicationName,
                    representativeEntry: representative,
                    matchedAppNameRanges: group.matchedAppNameRanges,
                    items: items,
                    isMultiWindowGroup: items.count >= 2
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
                isMultiWindowGroup: false
            )
        }
    }

    /// セクション種別・セクション内位置・配置位置から個別カードの表示ロール（個別アイコン有無・サムネイル余白・タイトル回避インセット）を決定する
    /// - Parameters:
    ///   - section: 対象カードが属するステージマネージャセクション
    ///   - itemOffset: セクション内での 0 始まりインデックス
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: 個別カードに適用する表示ロール
    public static func cardPresentation(
        in section: SwitcherStageManagerSection,
        itemOffset: Int,
        position: StageManagerPosition = .left
    ) -> SwitcherStageManagerCardPresentation {
        guard section.isMultiWindowGroup else {
            // 単体ウィンドウおよびグルーピング OFF 時は各カード角にアイコン＋通知バッジを表示する
            return .standalone
        }

        // 複数ウィンドウグループでは個別アイコンを省略し、代表アプリアイコンと重なる位置のカードのみタイトル回避インセットを適用する
        // 縦配置（左・右）ではグループ下端の末尾カード、横配置（上・下）ではグループ左下角に接する先頭カードが対象
        let avoidsGroupIcon: Bool = position.isHorizontal
            ? (itemOffset == 0)
            : (itemOffset == section.items.count - 1)
        return SwitcherStageManagerCardPresentation(
            showsOverlayAppIcon: false,
            showsOverlayBadge: false,
            thumbnailLeadingPadding: 0,
            titlePillLeadingInset: avoidsGroupIcon ? groupedTailTitleLeadingInset : 0,
            avoidsGroupOverlayIcon: avoidsGroupIcon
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
    ///   - extraBottomPadding: 3D 射影の下方向突き出し回避用に確保する追加下余白（ポイント・既定値 0）
    /// - Returns: 上下余白とスペーシングを含む最小保証高さ（ポイント）
    public static func minimumContentHeight(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int,
        hasLaunchSectionHeader: Bool,
        extraBottomPadding: CGFloat = 0
    ) -> CGFloat {
        let safeExtraBottom = (extraBottomPadding.isFinite && extraBottomPadding > 0) ? extraBottomPadding : 0
        let verticalPadding = scrollVerticalPadding * 2
        let launchRowsCount = hasLaunchSectionHeader ? (appLaunchCount + 1) : 0
        let totalBlocks = sections.count + launchRowsCount
        guard totalBlocks > 0 else { return verticalPadding }

        var totalHeight = verticalPadding + CGFloat(max(sections.count - 1, 0)) * sectionSpacing

        for section in sections {
            let cardsHeight = CGFloat(section.items.count) * cardBodyHeight
                + CGFloat(max(section.items.count - 1, 0)) * groupCardSpacing
            if section.isMultiWindowGroup {
                totalHeight += cardsHeight + groupInnerPadding * 2
            } else {
                totalHeight += cardsHeight
            }
        }

        if !sections.isEmpty {
            totalHeight += safeExtraBottom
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
    ///   - extraBottomPadding: 3D 射影の下方向突き出し回避用に確保する追加下余白（ポイント・既定値 0）
    /// - Returns: 確実に最大高さへ達するため固定最大高さモードを使うべき場合は true
    public static func shouldUseFixedMaxScrollHeight(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int,
        hasLaunchSectionHeader: Bool,
        maxScrollHeight: CGFloat,
        extraBottomPadding: CGFloat = 0
    ) -> Bool {
        guard maxScrollHeight > 0 else { return false }
        return minimumContentHeight(
            sections: sections,
            appLaunchCount: appLaunchCount,
            hasLaunchSectionHeader: hasLaunchSectionHeader,
            extraBottomPadding: extraBottomPadding
        ) >= maxScrollHeight
    }

    /// 横 1 列（上・下配置）のステージマネージャ型検索ランチャーのウィンドウカード列に必要な最小コンテンツ横幅を算出する
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション一覧
    ///   - appLaunchCount: 互換引数（上・下配置ではアプリ起動候補を検索バー直結の縦リストへ分離するためウィンドウ列幅には含めない）
    ///   - hasLaunchSectionHeader: 互換引数
    /// - Returns: 左右余白とスペーシングを含むウィンドウカード列の横幅（ポイント）
    public static func minimumHorizontalContentWidth(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int = 0,
        hasLaunchSectionHeader: Bool = false
    ) -> CGFloat {
        _ = (appLaunchCount, hasLaunchSectionHeader)
        let width = horizontalWindowSectionsContentWidth(sections: sections)
        return width > 0 ? width : (scrollVerticalPadding * 2)
    }

    /// 横 1 列（上・下配置）の検索ランチャーでウィンドウカード列が横スクロール可能か判定する
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション一覧
    ///   - appLaunchCount: 互換引数
    ///   - hasLaunchSectionHeader: 互換引数
    ///   - maxScrollWidth: 横スクロール領域の最大横幅（ポイント）
    /// - Returns: コンテンツ幅が最大横幅を超過して横スクロールが発生する場合は true
    public static func shouldUseFixedMaxScrollWidth(
        sections: [SwitcherStageManagerSection],
        appLaunchCount: Int = 0,
        hasLaunchSectionHeader: Bool = false,
        maxScrollWidth: CGFloat
    ) -> Bool {
        guard maxScrollWidth > 0, !sections.isEmpty else { return false }
        return horizontalWindowSectionsContentWidth(sections: sections) > maxScrollWidth + 0.5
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
    /// - Parameters:
    ///   - windowResults: 表示順（グルーピング反映済み）のウィンドウ検索結果配列
    ///   - selectedIndex: 現在選択中の統一インデックス
    ///   - isGrouped: アプリグルーピングが有効かどうか
    ///   - maxViewportHeight: ドラムロール領域に許容される主軸最大サイズ（縦配置は高さ、横配置は幅・ポイント）
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: 描画用セクション・選択カード中心基準の対称ビューポートサイズ・オフセット・ステップ距離を格納したレイアウトモデル
    public static func buildDrumRollLayout(
        windowResults: [WindowSearchResult],
        selectedIndex: Int,
        isGrouped: Bool,
        maxViewportHeight: CGFloat,
        position: StageManagerPosition = .left
    ) -> SwitcherStageManagerDrumRollLayout {
        guard !windowResults.isEmpty else {
            return SwitcherStageManagerDrumRollLayout(
                sections: [],
                totalContentHeight: 0,
                selectedCardCenterY: 0,
                viewportHeight: scrollVerticalPadding * 2,
                contentTopOffsetY: 0,
                isOverflowingViewport: false,
                forwardStepDistance: defaultCardStepDistance(for: position),
                backwardStepDistance: defaultCardStepDistance(for: position),
                isFirstRingCardIncluded: false,
                isLastRingCardIncluded: false,
                firstCardTopY: nil,
                lastCardTopY: nil,
                position: position
            )
        }

        let cardExtent = cardAxisExtent(for: position)
        let defaultStep = defaultCardStepDistance(for: position)
        let count = windowResults.count
        let safeSelected = min(max(selectedIndex, 0), count - 1)
        let ringIndices = drumRollRingIndices(count: count, selectedIndex: safeSelected)
        let selectedRingPosition = (count - 1) / 2

        let fullSections = buildRingSections(
            windowResults: windowResults,
            ringIndices: ringIndices,
            isGrouped: isGrouped
        )
        guard !fullSections.isEmpty else { return .empty }

        // 全セクションおよび各カードの開始・中心主軸座標を正確に計測する
        var sectionBounds: [(minY: CGFloat, maxY: CGFloat)] = []
        sectionBounds.reserveCapacity(fullSections.count)
        var currentY: CGFloat = 0
        var flatPosition = 0
        var selectedCardCenterY: CGFloat = cardExtent / 2.0
        var previousCardCenterY: CGFloat?
        var nextCardCenterY: CGFloat?
        var selectedSectionIndex = 0

        for (sectionIndex, section) in fullSections.enumerated() {
            if sectionIndex > 0 {
                currentY += sectionSpacing
            }
            let sectionMinY = currentY
            if section.isMultiWindowGroup {
                currentY += groupInnerPadding
            }
            for (itemOffset, _) in section.items.enumerated() {
                if itemOffset > 0 {
                    currentY += groupCardSpacing
                }
                let cardCenterY = currentY + cardExtent / 2.0
                if flatPosition == selectedRingPosition {
                    selectedCardCenterY = cardCenterY
                    selectedSectionIndex = sectionIndex
                } else if flatPosition == selectedRingPosition - 1 {
                    previousCardCenterY = cardCenterY
                } else if flatPosition == selectedRingPosition + 1 {
                    nextCardCenterY = cardCenterY
                }
                currentY += cardExtent
                flatPosition += 1
            }
            if section.isMultiWindowGroup {
                currentY += groupInnerPadding
            }
            sectionBounds.append((minY: sectionMinY, maxY: currentY))
        }

        let fullTotalHeight = currentY
        let aboveCenterHeight = selectedCardCenterY
        let belowCenterHeight = max(fullTotalHeight - selectedCardCenterY, 0)
        // 静止中の全カード列（＋基本両端余白）が最大ビューポートサイズ内に収まるかで超過状態を判定する
        let maxSideContentHeight = max(aboveCenterHeight, belowCenterHeight)
        let baseRequiredHalfHeight = (maxSideContentHeight + scrollVerticalPadding).rounded()
        let baseViewportHeight = baseRequiredHalfHeight * 2.0
        let safeMaxHeight = max(maxViewportHeight, cardExtent)
        let isOverflowingViewport = baseViewportHeight > safeMaxHeight + 0.5

        // 候補 2 枚以上の非超過時は、静止中カードを完全不透明ゾーンに保ったまま外側へ両端対称な透明フェード滑走路を確保し、
        // 退場・登場カードが硬いクリップ境界にぶつかる前に滑らかに溶け切れるようにする（1 枚のみ時は最小サイズを維持）
        let viewportHeight: CGFloat
        if count <= 1 {
            viewportHeight = min(baseViewportHeight, safeMaxHeight).rounded()
        } else if isOverflowingViewport {
            viewportHeight = safeMaxHeight.rounded()
        } else {
            let runwayHalfHeight = (maxSideContentHeight + drumRollEdgeFadeBandHeight).rounded()
            viewportHeight = min(runwayHalfHeight * 2.0, safeMaxHeight).rounded()
        }

        let rawForwardStep = previousCardCenterY.map { selectedCardCenterY - $0 }
        let rawBackwardStep = nextCardCenterY.map { $0 - selectedCardCenterY }
        let forwardStepDistance = rawForwardStep ?? rawBackwardStep ?? defaultStep
        let backwardStepDistance = rawBackwardStep ?? rawForwardStep ?? defaultStep

        let keptSections: [SwitcherStageManagerSection]
        let localSelectedCardCenterY: CGFloat
        let localTotalContentHeight: CGFloat
        let isFirstRingCardIncluded: Bool
        let isLastRingCardIncluded: Bool

        if isOverflowingViewport {
            // ウィンドウ数が多い場合はビューポート外側のオーバースキャン範囲のみを保持し、グループ枠を途中で分断せずに描画負荷を抑える
            let overscanHalfHeight = (viewportHeight / 2.0) + defaultStep * 2.5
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
        let firstCardTopY: CGFloat? = keptSections.first.map { firstSection in
            contentTopOffsetY + (firstSection.isMultiWindowGroup ? groupInnerPadding : 0)
        }
        let lastCardTopY: CGFloat? = keptSections.last.map { lastSection in
            contentTopOffsetY + localTotalContentHeight
                - (lastSection.isMultiWindowGroup ? groupInnerPadding : 0)
                - cardExtent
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
            position: position
        )
    }

    /// 環状リング展開済みのインデックス列から、表示上で隣接する同一アプリ区間のみをグループ枠としてセクション構築する
    /// - Parameters:
    ///   - windowResults: 表示順のウィンドウ検索結果配列
    ///   - ringIndices: 上から下へ並んだ環状インデックス列
    ///   - isGrouped: アプリグルーピングが有効かどうか
    /// - Returns: 描画用セクション配列
    private static func buildRingSections(
        windowResults: [WindowSearchResult],
        ringIndices: [Int],
        isGrouped: Bool
    ) -> [SwitcherStageManagerSection] {
        guard !ringIndices.isEmpty else { return [] }

        if !isGrouped {
            return ringIndices.map { sourceIndex in
                let result = windowResults[sourceIndex]
                return SwitcherStageManagerSection(
                    id: "stage-ring-single-\(result.id)",
                    applicationName: result.entry.applicationName,
                    representativeEntry: result.entry,
                    matchedAppNameRanges: result.matchedAppNameRanges,
                    items: [SwitcherStageManagerCardItem(index: sourceIndex, result: result)],
                    isMultiWindowGroup: false
                )
            }
        }

        var sections: [SwitcherStageManagerSection] = []
        var runStart = 0

        while runStart < ringIndices.count {
            let firstIndex = ringIndices[runStart]
            let firstResult = windowResults[firstIndex]
            let groupKey = WindowAppGrouping.groupKey(for: firstResult.entry)

            var runEnd = runStart + 1
            while runEnd < ringIndices.count {
                let candidateResult = windowResults[ringIndices[runEnd]]
                guard WindowAppGrouping.groupKey(for: candidateResult.entry) == groupKey else {
                    break
                }
                runEnd += 1
            }

            let runItems = (runStart..<runEnd).map { position in
                let sourceIndex = ringIndices[position]
                return SwitcherStageManagerCardItem(
                    index: sourceIndex,
                    result: windowResults[sourceIndex]
                )
            }
            let isMultiWindow = runItems.count >= 2
            // ループ境界で同一アプリが上下に分断された場合も一意な ID になるよう先頭ウィンドウ ID を含める
            let sectionID = isMultiWindow
                ? "stage-ring-group-\(groupKey)-\(firstResult.id)"
                : "stage-ring-single-\(firstResult.id)"

            sections.append(
                SwitcherStageManagerSection(
                    id: sectionID,
                    applicationName: firstResult.entry.applicationName,
                    representativeEntry: firstResult.entry,
                    matchedAppNameRanges: firstResult.matchedAppNameRanges,
                    items: runItems,
                    isMultiWindowGroup: isMultiWindow
                )
            )
            runStart = runEnd
        }

        return sections
    }
}
