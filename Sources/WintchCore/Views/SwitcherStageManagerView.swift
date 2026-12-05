import SwiftUI

/// 画面左端にウィンドウのキャプチャサムネイルを縦一列で表示するステージマネージャ型スイッチャー／検索ランチャービュー
public struct SwitcherStageManagerView: View {
    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// コンテンツサイズ変化時にパネル側へリサイズを通知するコールバック
    private let onContentSizeChanged: ((CGSize) -> Void)?

    /// 最上部（上部余白・先頭見出しを含む y == 0）へ確実に復帰するための固定スクロールアンカー ID
    private static let topScrollAnchorID = "__wintch_stage_manager_top_anchor__"

    /// ステージマネージャ型ビューを初期化する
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

    /// 検索文字列の双方向バインディング
    private var searchQueryBinding: Binding<String> {
        Binding(
            get: { viewModel.searchQuery },
            set: { viewModel.updateSearchQuery($0) }
        )
    }

    /// 画面収録権限未許可バナーを表示すべきかどうか
    private var showsScreenRecordingPermissionBanner: Bool {
        viewModel.isCaptureActiveForCurrentMode && !viewModel.isScreenRecordingGranted
    }

    /// アクティブディスプレイ幅に応じた左サイドパネルの横幅
    internal var panelWidth: CGFloat {
        SwitcherPanelLayout.stageManagerPanelWidth(
            availableScreenWidth: viewModel.availableScreenSize.width
        )
    }

    /// アクティブディスプレイ高さおよび上部ヘッダ有無に応じたスクロール領域の最大高さ
    internal var maxScrollHeight: CGFloat {
        SwitcherPanelLayout.maxStageManagerScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height,
            hasSearchHeader: viewModel.mode == .launcher,
            hasPermissionBanner: showsScreenRecordingPermissionBanner
        )
    }

    /// 現在の表示モードでアプリグルーピング表示が有効かどうか
    private var isGrouped: Bool {
        viewModel.isGroupingActiveForCurrentMode && !viewModel.displayedGroups.isEmpty
    }

    /// 表示対象のウィンドウセクション配列
    internal var sections: [SwitcherStageManagerSection] {
        SwitcherStageManagerLayout.buildSections(
            windowResults: viewModel.displayedResults,
            windowGroups: isGrouped ? viewModel.displayedGroups : nil
        )
    }

    /// 確実に最大高さへ到達するため固定高さ＋遅延スタックを使うべきかどうか
    private var usesFixedMaxScrollHeight: Bool {
        SwitcherStageManagerLayout.shouldUseFixedMaxScrollHeight(
            sections: sections,
            appLaunchCount: viewModel.displayedAppResults.count,
            hasLaunchSectionHeader: viewModel.isShowingLaunchCandidates,
            maxScrollHeight: maxScrollHeight
        )
    }

    /// ビューの本体構築
    public var body: some View {
        VStack(spacing: 0) {
            if viewModel.mode == .launcher {
                searchHeaderView
                Divider()
                    .overlay(.white.opacity(0.14))
            }

            if showsScreenRecordingPermissionBanner {
                permissionBannerView
                Divider()
                    .overlay(.white.opacity(0.14))
            }

            if let emptyState = viewModel.emptyState {
                emptyResultView(for: emptyState)
            } else {
                stageScrollView
            }
        }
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
    }

    /// ランチャーモード最上部に一体化するコンパクトな検索入力ヘッダ
    private var searchHeaderView: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)

            LauncherSearchField(
                text: searchQueryBinding,
                isActive: viewModel.mode == .launcher,
                placeholder: viewModel.strings.launcherSearchPlaceholder,
                onMoveSelection: { direction in
                    viewModel.moveSelection(direction)
                },
                onConfirm: {
                    viewModel.confirmSelection()
                },
                onCancel: {
                    viewModel.cancel(reason: .cancelled)
                }
            )
            .frame(height: 24)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }

    /// 画面収録権限が未許可のときに表示する非インタラクティブな警告バナー
    internal var permissionBannerView: some View {
        ScreenRecordingPermissionBannerView(
            message: viewModel.strings.screenRecordingDeniedBanner,
            horizontalPadding: 12
        )
    }

    /// 候補 0 件時の案内表示
    /// - Parameter state: 現在の空状態種別
    /// - Returns: 左サイドパネル幅に収まる空状態案内ビュー
    private func emptyResultView(for state: LauncherEmptyState) -> some View {
        HStack {
            Spacer(minLength: 0)
            Text(state.message(in: viewModel.resolvedLanguage))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 24)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    /// 縦 1 列のウィンドウカード一覧および（ランチャー時の）アプリ起動候補を表示するスクロール領域
    private var stageScrollView: some View {
        let currentSections = sections

        return ScrollViewReader { proxy in
            Group {
                if usesFixedMaxScrollHeight {
                    // 最大高さへ達する件数時は固定高さ＋LazyVStack として再計測循環を遮断する
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 0) {
                            topScrollAnchorView
                            LazyVStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                                stageContentBlocks(sections: currentSections)
                            }
                            .padding(.horizontal, SwitcherStageManagerLayout.scrollHorizontalPadding)
                            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
                        }
                    }
                    .frame(height: maxScrollHeight)
                } else {
                    // 少数件数時は非遅延 VStack で 1 パス確定計測し、高さ振動を防ぐ
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 0) {
                            topScrollAnchorView
                            VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                                stageContentBlocks(sections: currentSections)
                            }
                            .padding(.horizontal, SwitcherStageManagerLayout.scrollHorizontalPadding)
                            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
                        }
                    }
                    .frame(maxHeight: maxScrollHeight)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onAppear {
                scrollToSelectedItem(using: proxy, animated: false)
            }
            .onChange(of: viewModel.selectedIndex) { _, newIndex in
                scrollToItem(at: newIndex, using: proxy, animated: true)
            }
            .onChange(of: viewModel.searchQuery) { _, _ in
                scrollToSelectedItem(using: proxy, animated: false)
                DispatchQueue.main.async {
                    scrollToSelectedItem(using: proxy, animated: false)
                }
            }
            .onChange(of: viewModel.mode) { _, newMode in
                guard newMode != .inactive else { return }
                scrollToSelectedItem(using: proxy, animated: false)
            }
        }
    }

    /// 上部余白を兼ねる最上部復帰用スクロールアンカー
    private var topScrollAnchorView: some View {
        Color.clear
            .frame(height: SwitcherStageManagerLayout.scrollVerticalPadding)
            .id(Self.topScrollAnchorID)
    }

    /// ウィンドウセクション一覧とランチャーのアプリ起動候補セクションを描画する
    /// - Parameter sections: 構築済みのウィンドウセクション配列
    @ViewBuilder
    private func stageContentBlocks(sections: [SwitcherStageManagerSection]) -> some View {
        ForEach(sections) { section in
            sectionView(for: section)
        }

        if viewModel.isShowingLaunchCandidates {
            appLaunchSectionHeader(
                title: viewModel.launchSectionHeaderTitle,
                hasPrecedingWindows: !sections.isEmpty
            )

            VStack(spacing: 4) {
                ForEach(Array(viewModel.displayedAppResults.enumerated()), id: \.element.id) { appOffset, appResult in
                    let unifiedIndex = viewModel.displayedResults.count + appOffset
                    StageManagerAppLaunchRowView(
                        result: appResult,
                        icon: viewModel.icon(forAppURL: appResult.app.bundleURL),
                        badgeLabel: viewModel.badgeLabel(for: appResult.app),
                        isSelected: unifiedIndex == viewModel.selectedIndex,
                        launchBadgeTitle: viewModel.strings.launcherLaunchBadge
                    )
                    .id(SwitcherStageManagerLayout.appLaunchScrollID(for: appResult.id))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectAndActivate(at: unifiedIndex)
                    }
                }
            }
        }
    }

    /// 単体ウィンドウまたは複数ウィンドウグループの 1 セクションを構築する
    /// - Parameter section: 描画対象のセクションモデル
    /// - Returns: グルーピング有無に応じたセクションビュー
    @ViewBuilder
    private func sectionView(for section: SwitcherStageManagerSection) -> some View {
        let isGroupHighlighted = section.isMultiWindowGroup
            && section.containsSelectedIndex(viewModel.selectedIndex)

        let sectionContent = VStack(
            alignment: .leading,
            spacing: SwitcherStageManagerLayout.headerToCardSpacing
        ) {
            StageManagerAppHeaderView(
                applicationName: section.applicationName,
                icon: viewModel.icon(for: section.representativeEntry.pid),
                badgeLabel: viewModel.badgeLabel(for: section.representativeEntry),
                matchedRanges: section.matchedAppNameRanges,
                language: viewModel.resolvedLanguage
            )
            .frame(height: SwitcherStageManagerLayout.headerHeight, alignment: .leading)

            VStack(spacing: SwitcherStageManagerLayout.groupCardSpacing) {
                ForEach(section.items) { item in
                    StageManagerWindowCardView(
                        result: item.result,
                        thumbnail: viewModel.isCaptureActiveForCurrentMode
                            ? viewModel.thumbnail(for: item.result.entry)
                            : nil,
                        icon: viewModel.icon(for: item.result.entry.pid),
                        isSelected: item.index == viewModel.selectedIndex,
                        isHovered: viewModel.hoveredWindowID == item.result.entry.id,
                        isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
                        titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
                        language: viewModel.resolvedLanguage,
                        onHoverChanged: { hovering in
                            viewModel.updateHoveredWindow(id: item.result.entry.id, isHovered: hovering)
                        }
                    )
                    .id(item.id)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectAndActivate(at: item.index)
                    }
                }
            }
        }

        if section.isMultiWindowGroup {
            sectionContent
                .padding(SwitcherStageManagerLayout.groupInnerPadding)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            isGroupHighlighted
                                ? Color.accentColor.opacity(0.14)
                                : Color.primary.opacity(0.08)
                        )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(
                            isGroupHighlighted
                                ? Color.accentColor.opacity(0.60)
                                : Color.primary.opacity(0.22),
                            lineWidth: isGroupHighlighted ? 1.5 : 1.0
                        )
                }
        } else {
            // 複数ウィンドウグループと横幅・左右ラインを揃えるため同一の水平インセットを適用する
            sectionContent
                .padding(.horizontal, SwitcherStageManagerLayout.groupInnerPadding)
        }
    }

    /// ランチャーのアプリ起動候補セクション見出し
    /// - Parameters:
    ///   - title: セクション見出し文言
    ///   - hasPrecedingWindows: 上部にウィンドウ候補が 1 件以上存在するか
    /// - Returns: セクション区切りと見出しビュー
    private func appLaunchSectionHeader(title: String, hasPrecedingWindows: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasPrecedingWindows {
                Divider()
                    .overlay(.white.opacity(0.14))
                    .padding(.vertical, 4)
            }

            HStack(spacing: 5) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, hasPrecedingWindows ? 2 : 0)
            .padding(.bottom, 2)
        }
    }

    /// 現在選択中の項目へスクロール位置を追従させる
    /// - Parameters:
    ///   - proxy: 制御対象の `ScrollViewProxy`
    ///   - animated: 短いアニメーションを適用する場合は true
    private func scrollToSelectedItem(using proxy: ScrollViewProxy, animated: Bool) {
        scrollToItem(at: viewModel.selectedIndex, using: proxy, animated: animated)
    }

    /// 指定インデックスに対応するウィンドウカードまたはアプリ起動候補へスクロール位置を追従させる
    /// - Parameters:
    ///   - index: 対象の統一インデックス
    ///   - proxy: 制御対象の `ScrollViewProxy`
    ///   - animated: 短いアニメーションを適用する場合は true
    private func scrollToItem(at index: Int, using proxy: ScrollViewProxy, animated: Bool) {
        let hasContent = !viewModel.displayedResults.isEmpty || viewModel.isShowingLaunchCandidates
        let targetID: String
        let anchor: UnitPoint
        if index == 0, hasContent {
            targetID = Self.topScrollAnchorID
            anchor = .top
        } else if let resolvedID = SwitcherStageManagerLayout.scrollTargetID(
            for: index,
            windowResults: viewModel.displayedResults,
            appResults: viewModel.displayedAppResults,
            isShowingLaunchCandidates: viewModel.isShowingLaunchCandidates
        ) {
            targetID = resolvedID
            anchor = .center
        } else {
            return
        }

        if animated {
            withAnimation(.easeOut(duration: 0.08)) {
                proxy.scrollTo(targetID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(targetID, anchor: anchor)
        }
    }
}

/// ステージマネージャ型セクション上部に配置するアプリ見出し（小型アプリアイコン＋ハイライト対応アプリ名＋通知バッジ）
internal struct StageManagerAppHeaderView: View {
    /// 見出しに表示するアプリケーション名
    let applicationName: String
    /// 所有アプリアイコン
    let icon: NSImage?
    /// 所有アプリの通知バッジ文字列（バッジなし・設定 OFF 時は nil）
    let badgeLabel: String?
    /// 検索一致時のアプリ名ハイライト範囲
    let matchedRanges: [Range<String.Index>]
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage

    /// アプリ見出しビューの本体構築
    var body: some View {
        let trimmedName = applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayAppName = trimmedName.isEmpty
            ? AppStrings(language: language).unknownApplication
            : applicationName

        HStack(spacing: 5) {
            SwitcherRowStyling.iconView(icon: icon, fallbackSymbol: "macwindow", size: 16)

            Text(
                SwitcherRowStyling.highlightedText(
                    displayAppName,
                    ranges: trimmedName.isEmpty ? [] : matchedRanges,
                    fontSize: 11.5,
                    baseWeight: .semibold,
                    baseColor: .primary,
                    highlightColor: .accentColor
                )
            )
            .lineLimit(1)
            .truncationMode(.tail)

            if let badgeLabel {
                NotificationBadgeView(label: badgeLabel, style: .compactInline)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .allowsHitTesting(false)
    }
}

/// ステージマネージャ型の 1 ウィンドウ分カード（控えめな 3D 傾き・選択時強調・サムネイル＋1 行タイトル）
internal struct StageManagerWindowCardView: View {
    /// OS の「視差効果を減らす」アクセシビリティ設定
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 表示対象のウィンドウ検索結果
    let result: WindowSearchResult
    /// メモリ上のキャプチャサムネイル（未取得・取得不能時は nil）
    let thumbnail: NSImage?
    /// 所有アプリアイコン（未取得時のプレースホルダーに使用）
    let icon: NSImage?
    /// 現在選択状態として強調表示するか
    let isSelected: Bool
    /// マウスカーソルがカード上にあるかどうか（`@Observable` な ViewModel 側で管理）
    let isHovered: Bool
    /// 現在クローズ／終了処理を実行中かどうか
    let isClosing: Bool
    /// ウィンドウタイトルに適用する省略位置モード
    let titleTruncationMode: Text.TruncationMode
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage
    /// ホバー状態変化時の通知コールバック
    let onHoverChanged: (Bool) -> Void

    /// 現在の状態に応じた 3D 傾き・拡大率・影パラメータ
    private var visualState: SwitcherStageManagerCardVisualState {
        SwitcherStageManagerCardVisualState.resolve(
            isSelected: isSelected,
            isHovered: isHovered,
            reduceMotion: reduceMotion
        )
    }

    /// カードビューの本体構築
    var body: some View {
        VStack(alignment: .leading, spacing: SwitcherStageManagerLayout.cardInternalSpacing) {
            previewArea
                .frame(height: SwitcherStageManagerLayout.previewHeight)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.16))
                .overlay {
                    if isClosing {
                        ZStack {
                            Color.black.opacity(0.38)
                            SwitcherClosingIndicatorView(
                                usesLightAppearance: true,
                                controlSize: .regular
                            )
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                }

            cardTitleArea
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: SwitcherStageManagerLayout.cardBodyHeight, maxHeight: SwitcherStageManagerLayout.cardBodyHeight, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.90) : Color.primary.opacity(0.07))
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.60), lineWidth: 1.5)
            } else if isHovered {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: 1)
            }
        }
        .scaleEffect(visualState.scale)
        .rotation3DEffect(
            .degrees(visualState.rotationDegrees),
            axis: (x: 0, y: 1, z: 0),
            anchor: .center,
            perspective: SwitcherStageManagerLayout.cardPerspective
        )
        .shadow(
            color: .black.opacity(isSelected ? 0.28 : 0.16),
            radius: visualState.shadowRadius,
            x: 0,
            y: visualState.shadowYOffset
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
        .onHover { hovering in
            onHoverChanged(hovering)
        }
    }

    /// カード下部のウィンドウタイトル 1 行（検索一致ハイライトおよび省略位置設定を反映）
    internal var cardTitleArea: some View {
        Text(
            SwitcherRowStyling.highlightedText(
                result.entry.displayTitle(in: language),
                ranges: result.matchedTitleRanges,
                fontSize: 11,
                baseWeight: isSelected ? .medium : .regular,
                baseColor: isSelected ? .white : .primary,
                highlightColor: isSelected ? .white : .accentColor
            )
        )
        .lineLimit(1)
        .truncationMode(titleTruncationMode)
        .frame(
            maxWidth: .infinity,
            minHeight: SwitcherStageManagerLayout.cardTitleHeight,
            maxHeight: SwitcherStageManagerLayout.cardTitleHeight,
            alignment: .leading
        )
    }

    /// キャプチャサムネイルまたはアプリアイコンプレースホルダーを表示するプレビュー領域
    @ViewBuilder
    internal var previewArea: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ZStack {
                Color.clear
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 44, height: 44)
                } else {
                    Image(systemName: "macwindow")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32, height: 32)
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                }
            }
        }
    }
}

/// ステージマネージャ型検索ランチャー下部に配置するコンパクトなアプリ起動候補行
private struct StageManagerAppLaunchRowView: View {
    /// 表示対象のアプリ検索結果項目
    let result: AppSearchResult
    /// アプリケーションアイコン画像
    let icon: NSImage?
    /// アプリケーションの通知バッジ文字列（バッジなし・設定 OFF 時は nil）
    let badgeLabel: String?
    /// 現在選択状態として強調表示するか
    let isSelected: Bool
    /// 右端に表示するローカライズ済み「起動」バッジ文言
    let launchBadgeTitle: String

    /// コンパクト行ビューの本体構築
    var body: some View {
        HStack(spacing: 8) {
            SwitcherRowStyling.iconView(icon: icon, fallbackSymbol: "app", size: 22)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(
                        SwitcherRowStyling.highlightedText(
                            result.app.displayName,
                            ranges: result.matchedDisplayNameRanges,
                            fontSize: 12,
                            baseWeight: .semibold,
                            baseColor: isSelected ? .white : .primary,
                            highlightColor: isSelected ? .white : .accentColor
                        )
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)

                    if let badgeLabel {
                        NotificationBadgeView(
                            label: badgeLabel,
                            style: .compactInline,
                            isOnSelectedBackground: isSelected
                        )
                    }
                }

                if !result.app.alternateName.isEmpty {
                    Text(
                        SwitcherRowStyling.highlightedText(
                            result.app.alternateName,
                            ranges: result.matchedAlternateNameRanges,
                            fontSize: 10.5,
                            baseWeight: .regular,
                            baseColor: isSelected ? .white.opacity(0.88) : .secondary,
                            highlightColor: isSelected ? .white : .accentColor
                        )
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                }
            }

            Spacer(minLength: 4)

            Text(launchBadgeTitle)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isSelected ? .white.opacity(0.95) : .secondary)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(SwitcherRowStyling.rowBackground(isSelected: isSelected))
    }
}
