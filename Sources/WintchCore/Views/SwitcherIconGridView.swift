import AppKit
import SwiftUI

/// 画面中央のフローティングパネル内に表示される macOS Command+Tab 風の大型ウィンドウアイコングリッドビュー
public struct SwitcherIconGridView: View {
    /// 現在の環境カラースキーム
    @Environment(\.colorScheme) private var colorScheme

    /// パネル外枠の連続角丸半径（`SwitcherPanel` 側のレイヤー角丸と単一参照で同期する）
    internal static let panelCornerRadius: CGFloat = SwitcherPanelLayout.iconPanelCornerRadius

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
            + CGFloat(max(columnsCount - 1, 0)) * SwitcherGridLayout.iconTileSpacing
    }

    /// グリッドコンテンツの全体横幅
    private var panelWidth: CGFloat {
        tilesWidth + SwitcherGridLayout.iconGridPadding * 2
    }

    /// グリッド領域の最大スクロール高さ（中央配置基準でディスプレイ有効高さから動的に算出する）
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
            .clipShape(RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous))
            .overlay {
                ZStack {
                    // 明るい背景でも大角丸の輪郭を視認できる外側の暗色ボーダー
                    RoundedRectangle(cornerRadius: Self.panelCornerRadius, style: .continuous)
                        .strokeBorder(.black.opacity(colorScheme == .dark ? 0.30 : 0.14), lineWidth: 1)
                    // ガラス調の奥行きと輪郭を際立たせる内側の明色ハイライト
                    RoundedRectangle(cornerRadius: Self.panelCornerRadius - 1, style: .continuous)
                        .strokeBorder(.white.opacity(colorScheme == .dark ? 0.22 : 0.36), lineWidth: 1)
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
                LazyVStack(alignment: .center, spacing: SwitcherGridLayout.iconTileSpacing) {
                    ForEach(rows) { row in
                        gridRowView(
                            row: row,
                            highlightedGroupID: activeGroupID
                        )
                        .id(Self.rowScrollID(for: row.rowIndex))
                    }
                }
                .padding(SwitcherGridLayout.iconGridPadding)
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
                    itemHeight: SwitcherGridLayout.iconTileHeight,
                    spacing: SwitcherGridLayout.iconTileSpacing,
                    frameInset: SwitcherGridLayout.iconGroupFrameInset
                )
                SwitcherGridGroupFrameView(
                    segment: segment,
                    isHighlighted: segment.groupID == highlightedGroupID,
                    style: .icon
                )
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            }

            HStack(spacing: SwitcherGridLayout.iconTileSpacing) {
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

/// アイコングリッド内の 1 ウィンドウ分タイル（大型 96pt アプリアイコン・Command+Tab 風選択枠・下部テキスト）を表すビュー
internal struct SwitcherIconTileView: View {
    /// アプリアイコンの表示サイズ（ポイント）
    internal static let iconDisplaySize: CGFloat = 96
    /// 選択中アイコンを囲う正方形ハイライト枠の一辺サイズ（ポイント）
    internal static let iconHighlightSize: CGFloat = 116
    /// 選択中アイコンハイライト枠の連続角丸半径（ポイント）
    internal static let iconHighlightCornerRadius: CGFloat = 22
    /// アイコン未取得時に表示する `macwindow` フォールバックシンボルサイズ（ポイント）
    internal static let fallbackSymbolSize: CGFloat = 68
    /// ウィンドウ終了処理中に重ねる暗色円形オーバーレイの直径（ポイント）
    internal static let closingOverlayDiameter: CGFloat = 48
    /// テキスト 1 行分の固定高さ（ポイント）
    internal static let labelLineHeight: CGFloat = 16
    /// アプリ名とウィンドウタイトルの行間（ポイント）
    internal static let labelLineSpacing: CGFloat = 2
    /// 選択・非選択でアイコン位置とタイル高さが変動しないよう確保する下部 2 行分テキスト領域の固定高さ（ポイント）
    internal static let textAreaHeight: CGFloat = labelLineHeight * 2 + labelLineSpacing

    /// 現在の環境カラースキーム
    @Environment(\.colorScheme) private var colorScheme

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

    /// 選択中アイコンハイライト枠の塗りつぶし色（ライト／ダーク両外観モード対応の落ち着いた半透明グレー）
    private var selectionFillColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.11)
    }

    /// 選択中アイコンハイライト枠の輪郭線色
    private var selectionStrokeColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.18)
    }

    /// タイルビューの本体構築
    var body: some View {
        VStack(spacing: 6) {
            iconContainer
            labelArea
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .frame(
            width: SwitcherGridLayout.iconTileWidth,
            height: SwitcherGridLayout.iconTileHeight,
            alignment: .top
        )
    }

    /// アイコン周囲の正方形ハイライト枠（選択中のみニュートラル半透明グレー角丸枠を描画・非選択時は背景なし）
    private var iconContainer: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: Self.iconHighlightCornerRadius, style: .continuous)
                    .fill(selectionFillColor)
                    .overlay {
                        RoundedRectangle(cornerRadius: Self.iconHighlightCornerRadius, style: .continuous)
                            .strokeBorder(selectionStrokeColor, lineWidth: 1)
                    }
            }

            appIconArea
                .frame(width: Self.iconDisplaySize, height: Self.iconDisplaySize)
                .overlay(alignment: .topTrailing) {
                    if let badgeLabel {
                        NotificationBadgeView(
                            label: badgeLabel,
                            style: .iconOverlay,
                            isOnSelectedBackground: false
                        )
                        .offset(x: 2, y: -2)
                    }
                }
                .opacity(isClosing ? 0.35 : 1.0)
                .overlay {
                    if isClosing {
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.45))
                                .frame(
                                    width: Self.closingOverlayDiameter,
                                    height: Self.closingOverlayDiameter
                                )
                            SwitcherClosingIndicatorView(
                                usesLightAppearance: true,
                                controlSize: .regular
                            )
                        }
                    }
                }
        }
        .frame(width: Self.iconHighlightSize, height: Self.iconHighlightSize)
    }

    /// タイル下部の固定 2 行高さテキスト領域
    /// 選択中タイルは「アプリ名（太字）＋ウィンドウタイトル」、非選択タイルは「ウィンドウタイトルのみ（控えめ 1 行）」を表示する
    private var labelArea: some View {
        VStack(spacing: Self.labelLineSpacing) {
            if isSelected {
                Text(entry.displayApplicationName(in: language))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: Self.labelLineHeight,
                        maxHeight: Self.labelLineHeight,
                        alignment: .center
                    )

                Text(entry.displayTitle(in: language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(titleTruncationMode)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: Self.labelLineHeight,
                        maxHeight: Self.labelLineHeight,
                        alignment: .center
                    )
            } else {
                Text(entry.displayTitle(in: language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(titleTruncationMode)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: Self.labelLineHeight,
                        maxHeight: Self.labelLineHeight,
                        alignment: .center
                    )
            }
        }
        .padding(.horizontal, 4)
        .frame(
            maxWidth: .infinity,
            minHeight: Self.textAreaHeight,
            maxHeight: Self.textAreaHeight,
            alignment: .top
        )
    }

    /// タイル上部中央に配置する大型アプリアイコン（未取得時は macwindow シンボルフォールバック）
    @ViewBuilder
    private var appIconArea: some View {
        if let icon {
            Image(nsImage: Self.highResolutionIcon(from: icon))
                .resizable()
                .interpolation(.high)
                .frame(width: Self.iconDisplaySize, height: Self.iconDisplaySize)
        } else {
            Image(systemName: "macwindow")
                .resizable()
                .scaledToFit()
                .frame(width: Self.fallbackSymbolSize, height: Self.fallbackSymbolSize)
                .foregroundStyle(isSelected ? Color.primary.opacity(0.85) : Color.secondary)
        }
    }

    /// `NSRunningApplication.icon` 等（既定サイズ 32×32pt）が大型表示時に低解像度表現で描画されるのを防ぐため、
    /// 元キャッシュを変更せず描画目標サイズを `iconDisplaySize` 以上へ合わせたコピーを返す
    /// - Parameter icon: 元のアプリアイコン画像
    /// - Returns: 大型描画向けのサイズを持つアイコン画像
    private static func highResolutionIcon(from icon: NSImage) -> NSImage {
        guard !icon.representations.isEmpty,
              icon.size.width < iconDisplaySize || icon.size.height < iconDisplaySize,
              let copied = icon.copy() as? NSImage else {
            return icon
        }
        copied.size = NSSize(width: iconDisplaySize, height: iconDisplaySize)
        return copied
    }
}
