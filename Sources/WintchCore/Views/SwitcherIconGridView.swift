import SwiftUI

/// フローティングパネル内に表示される macOS Command+Tab 風のウィンドウアイコングリッドビュー
public struct SwitcherIconGridView: View {
    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// コンテンツサイズ変化時にパネル側へリサイズを通知するコールバック
    private let onContentSizeChanged: ((CGSize) -> Void)?

    /// アイコングリッドビューを初期化する
    /// - Parameters:
    ///   - viewModel: スイッチャー ViewModel
    ///   - onContentSizeChanged: コンテンツサイズ変化時の通知クロージャ
    public init(
        viewModel: SwitcherViewModel,
        onContentSizeChanged: ((CGSize) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.onContentSizeChanged = onContentSizeChanged
    }

    /// 現在の項目数と画面幅から算出されたグリッド列数
    private var columnsCount: Int {
        SwitcherGridLayout.columnsCount(
            itemCount: viewModel.displayedResults.count,
            availableScreenWidth: viewModel.availableScreenSize.width,
            style: .icon
        )
    }

    /// グリッド内のタイル領域の合計横幅
    private var tilesWidth: CGFloat {
        CGFloat(columnsCount) * SwitcherGridLayout.iconTileWidth
            + CGFloat(max(columnsCount - 1, 0)) * SwitcherGridLayout.cardSpacing
    }

    /// グリッドコンテンツの全体横幅
    private var panelWidth: CGFloat {
        tilesWidth + SwitcherGridLayout.gridPadding * 2
    }

    /// グリッド領域の最大スクロール高さ（上寄せ配置に合わせてディスプレイ有効高さから動的に算出する）
    private var maxScrollHeight: CGFloat {
        SwitcherPanelLayout.maxIconGridScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height
        )
    }

    /// 固定タイル高さから確定算出されるスクロール領域の表示高さ
    private var scrollHeight: CGFloat {
        min(
            SwitcherGridLayout.contentHeight(
                itemCount: viewModel.displayedResults.count,
                columns: columnsCount,
                style: .icon
            ),
            maxScrollHeight
        )
    }

    /// 現在の表示結果・列数・グルーピング状態から構築した安全な行スナップショット配列
    private var gridRows: [SwitcherGridRowModel] {
        let segmentsByRow: [Int: [SwitcherGridGroupSegment]]
        if viewModel.isGroupingActiveForCurrentMode {
            segmentsByRow = SwitcherGridLayout.groupSegmentsByRow(
                for: viewModel.displayedGroups,
                columns: columnsCount
            )
        } else {
            segmentsByRow = [:]
        }
        return SwitcherGridRowModel.buildRows(
            from: viewModel.displayedResults,
            columns: columnsCount,
            segmentsByRow: segmentsByRow
        )
    }

    /// グルーピング ON 時に現在選択中タイルが属する複数ウィンドウグループの ID
    private var highlightedGroupID: String? {
        guard viewModel.isGroupingActiveForCurrentMode else { return nil }
        return SwitcherGridLayout.selectedMultiWindowGroupID(
            selectedIndex: viewModel.selectedIndex,
            in: viewModel.displayedGroups
        )
    }

    /// ビューの本体構築
    public var body: some View {
        gridScrollView
            .frame(width: panelWidth)
            .background(
                GeometryReader { proxy in
                    let roundedSize = CGSize(
                        width: proxy.size.width.rounded(),
                        height: proxy.size.height.rounded()
                    )
                    Color.clear
                        .onChange(of: roundedSize, initial: true) { _, newSize in
                            onContentSizeChanged?(newSize)
                        }
                }
            )
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                ZStack {
                    // 明るい背景でも角丸の輪郭を視認できる外側の暗色ボーダー
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.black.opacity(0.16), lineWidth: 1)
                    // 暗い背景でガラス調の輪郭を際立たせる内側の明色ハイライト
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.white.opacity(0.20), lineWidth: 1)
                        .padding(1)
                }
            }
            .onAppear {
                viewModel.updateGridColumnCount(columnsCount)
            }
            .onChange(of: columnsCount) { _, newColumns in
                viewModel.updateGridColumnCount(newColumns)
            }
    }

    /// スクロール追従付きの複数行アイコンタイルグリッド（グルーピング ON 時は複数ウィンドウグループのみ背面枠でまとめる）
    private var gridScrollView: some View {
        let rows = gridRows
        let activeGroupID = highlightedGroupID

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .center, spacing: SwitcherGridLayout.cardSpacing) {
                    ForEach(rows) { row in
                        gridRowView(
                            row: row,
                            highlightedGroupID: activeGroupID
                        )
                        .id(Self.rowScrollID(for: row.rowIndex))
                    }
                }
                .padding(SwitcherGridLayout.gridPadding)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(height: scrollHeight)
            .onAppear {
                scrollToSelectedItem(using: proxy, animated: false)
            }
            .onChange(of: viewModel.selectedIndex) { _, newIndex in
                scrollToItem(at: newIndex, using: proxy, animated: true)
            }
        }
    }

    /// グリッドの 1 行分（複数ウィンドウのグループ背面枠＋前面アイコンタイル列）を構築する
    /// - Parameters:
    ///   - row: 描画対象の行スナップショットモデル
    ///   - highlightedGroupID: 現在選択中のタイルが属する複数ウィンドウグループ ID（該当なし時は nil）
    /// - Returns: 1 行分のグリッドビュー
    private func gridRowView(
        row: SwitcherGridRowModel,
        highlightedGroupID: String?
    ) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(row.segments) { segment in
                let frame = SwitcherGridLayout.segmentFrameInRow(
                    for: segment,
                    itemWidth: SwitcherGridLayout.iconTileWidth,
                    itemHeight: SwitcherGridLayout.iconTileHeight
                )
                SwitcherGridGroupFrameView(
                    segment: segment,
                    isHighlighted: segment.groupID == highlightedGroupID
                )
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            }

            HStack(spacing: SwitcherGridLayout.cardSpacing) {
                ForEach(row.items) { item in
                    SwitcherIconTileView(
                        entry: item.result.entry,
                        icon: viewModel.icon(for: item.result.entry.pid),
                        badgeLabel: viewModel.badgeLabel(for: item.result.entry),
                        isSelected: item.index == viewModel.selectedIndex,
                        isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
                        titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
                        language: viewModel.resolvedLanguage
                    )
                    .id(item.id)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectAndActivate(at: item.index)
                    }
                }
            }
        }
        .frame(width: tilesWidth, height: SwitcherGridLayout.iconTileHeight, alignment: .topLeading)
    }

    /// 行インデックスに対応する ScrollViewReader 用アンカー ID を返す
    /// - Parameter rowIndex: 行インデックス（0 始まり）
    /// - Returns: 行単位のスクロール識別子
    private static func rowScrollID(for rowIndex: Int) -> String {
        "icon-grid-row-\(rowIndex)"
    }

    /// 現在選択中のタイルへスクロール位置を追従させる
    /// - Parameters:
    ///   - proxy: 制御対象の `ScrollViewProxy`
    ///   - animated: 短いアニメーションを適用する場合は true
    private func scrollToSelectedItem(using proxy: ScrollViewProxy, animated: Bool) {
        scrollToItem(at: viewModel.selectedIndex, using: proxy, animated: animated)
    }

    /// 指定インデックスのタイルを含む行へスクロール位置を追従させる
    /// - Parameters:
    ///   - index: 対象の選択インデックス
    ///   - proxy: 制御対象の `ScrollViewProxy`
    ///   - animated: 短いアニメーションを適用する場合は true
    private func scrollToItem(at index: Int, using proxy: ScrollViewProxy, animated: Bool) {
        guard viewModel.displayedResults.indices.contains(index) else { return }
        let targetRow = index / max(columnsCount, 1)
        let targetID = Self.rowScrollID(for: targetRow)
        if animated {
            withAnimation(.easeOut(duration: 0.08)) {
                proxy.scrollTo(targetID, anchor: .center)
            }
        } else {
            proxy.scrollTo(targetID, anchor: .center)
        }
    }
}

/// アイコングリッド内の 1 ウィンドウ分タイル（大型アプリアイコン・アプリ名・ウィンドウタイトル）を表すビュー
private struct SwitcherIconTileView: View {
    /// 表示対象のウィンドウ項目
    let entry: WindowEntry
    /// 所有アプリアイコン
    let icon: NSImage?
    /// 所有アプリの通知バッジ文字列（バッジなし・設定 OFF 時は nil）
    let badgeLabel: String?
    /// 現在選択状態として強調表示するか
    let isSelected: Bool
    /// 現在クローズ／終了処理を実行中かどうか
    let isClosing: Bool
    /// ウィンドウタイトルに適用する省略位置モード
    let titleTruncationMode: Text.TruncationMode
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage

    /// タイルビューの本体構築
    var body: some View {
        VStack(spacing: 6) {
            appIconArea
                .frame(width: 60, height: 60)
                .overlay(alignment: .topTrailing) {
                    if let badgeLabel {
                        NotificationBadgeView(
                            label: badgeLabel,
                            style: .iconOverlay,
                            isOnSelectedBackground: isSelected
                        )
                        .offset(x: 4, y: -2)
                    }
                }
                .opacity(isClosing ? 0.35 : 1.0)
                .overlay {
                    if isClosing {
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.42))
                                .frame(width: 32, height: 32)
                            SwitcherClosingIndicatorView(usesLightAppearance: true)
                        }
                    }
                }

            VStack(spacing: 2) {
                Text(entry.displayApplicationName(in: language))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text(entry.displayTitle(in: language))
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? .white.opacity(0.88) : .secondary)
                    .lineLimit(1)
                    .truncationMode(titleTruncationMode)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .frame(width: SwitcherGridLayout.iconTileWidth, height: SwitcherGridLayout.iconTileHeight)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.90) : Color.primary.opacity(0.06))
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1.5)
            }
        }
    }

    /// タイル上部中央に配置する大きなアプリアイコン（未取得時は macwindow シンボルフォールバック）
    @ViewBuilder
    private var appIconArea: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 56, height: 56)
        } else {
            Image(systemName: "macwindow")
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
        }
    }
}
