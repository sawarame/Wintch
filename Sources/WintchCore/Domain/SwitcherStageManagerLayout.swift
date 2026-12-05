import CoreGraphics
import Foundation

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
        if reduceMotion {
            if isSelected {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: 0,
                    scale: 1.0,
                    shadowRadius: 8,
                    shadowYOffset: 3
                )
            }
            if isHovered {
                return SwitcherStageManagerCardVisualState(
                    rotationDegrees: 3,
                    scale: 1.0,
                    shadowRadius: 5,
                    shadowYOffset: 2
                )
            }
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: 6,
                scale: 1.0,
                shadowRadius: 4,
                shadowYOffset: 2
            )
        }

        if isSelected {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: 0,
                scale: 1.02,
                shadowRadius: 10,
                shadowYOffset: 4
            )
        }
        if isHovered {
            return SwitcherStageManagerCardVisualState(
                rotationDegrees: 5,
                scale: 1.01,
                shadowRadius: 7,
                shadowYOffset: 3
            )
        }
        return SwitcherStageManagerCardVisualState(
            rotationDegrees: 12,
            scale: 1.0,
            shadowRadius: 5,
            shadowYOffset: 2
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

    /// グルーピング ON かつ同一アプリに 2 枚以上ウィンドウがあるため背面枠＋共通見出しでまとめるかどうか
    public let isMultiWindowGroup: Bool

    /// ステージマネージャセクションを初期化する
    /// - Parameters:
    ///   - id: セクションの一意識別子
    ///   - applicationName: 見出しに表示するアプリケーション名
    ///   - representativeEntry: アイコン・バッジ参照用の代表ウィンドウ項目
    ///   - matchedAppNameRanges: 検索一致時のアプリ名ハイライト範囲
    ///   - items: セクションに属するウィンドウカード一覧
    ///   - isMultiWindowGroup: 背面枠＋共通見出しで複数ウィンドウをまとめる場合は true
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

/// ステージマネージャ型表示のセクション構築・スクロール先解決・高さ推定を行う純粋ビジネスロジック群
public enum SwitcherStageManagerLayout {
    /// カード内プレビュー領域の固定高さ（ポイント）
    public static let previewHeight: CGFloat = 122

    /// カード下部ウィンドウタイトル行の固定高さ（ポイント）
    public static let cardTitleHeight: CGFloat = 16

    /// カード内の上下パディング合計（上 6pt + 下 6pt = 12pt）
    public static let cardVerticalPadding: CGFloat = 12

    /// プレビュー領域とタイトル行の垂直間隔（ポイント）
    public static let cardInternalSpacing: CGFloat = 5

    /// 選択カード本体の固定高さ（プレビュー + 間隔 + タイトル + 上下余白 = 155pt）
    public static var cardBodyHeight: CGFloat {
        previewHeight + cardInternalSpacing + cardTitleHeight + cardVerticalPadding
    }

    /// カード／グループ上部のアプリ見出し行の固定高さ（ポイント）
    public static let headerHeight: CGFloat = 20

    /// 見出し行とカード本体の垂直間隔（ポイント）
    public static let headerToCardSpacing: CGFloat = 4

    /// セクション間の垂直間隔（ポイント）
    public static let sectionSpacing: CGFloat = 10

    /// 複数ウィンドウグループ内のカード間垂直間隔（ポイント）
    public static let groupCardSpacing: CGFloat = 8

    /// 複数ウィンドウグループ背面枠の内側パディング（ポイント）
    public static let groupInnerPadding: CGFloat = 7

    /// スクロールコンテンツの左右余白（ポイント・3D 回転時のクリップ防止を含む）
    public static let scrollHorizontalPadding: CGFloat = 12

    /// スクロールコンテンツの上部・下部余白（各 10pt）
    public static let scrollVerticalPadding: CGFloat = 10

    /// 3D 回転時の透視投影の強さ（perspective）
    public static let cardPerspective: CGFloat = 0.45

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
            let cardsHeight = CGFloat(section.items.count) * cardBodyHeight
                + CGFloat(max(section.items.count - 1, 0)) * groupCardSpacing
            let headerAndGap = headerHeight + headerToCardSpacing
            if section.isMultiWindowGroup {
                totalHeight += headerAndGap + cardsHeight + groupInnerPadding * 2
            } else {
                totalHeight += headerAndGap + cardsHeight
            }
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
}
