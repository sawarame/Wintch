import SwiftUI

/// 画面左端に薄い灰色のグラデーション背景の上でウィンドウキャプチャを 3D パース表示し、左下にアプリアイコンを重ねるステージマネージャ型ビュー
public struct SwitcherStageManagerView: View {
    /// 現在の外観モード（ライト／ダークに応じて背面グレーグラデーションの濃度を調整）
    @Environment(\.colorScheme) private var colorScheme

    /// OS の「視差効果を減らす」アクセシビリティ設定（有効時はドラムロールのスライドアニメーションを抑止）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// コンテンツサイズ変化時にパネル側へリサイズを通知するコールバック
    private let onContentSizeChanged: ((CGSize) -> Void)?

    /// 最上部（上部余白を含む y == 0）へ確実に復帰するための固定スクロールアンカー ID
    private static let topScrollAnchorID = "__wintch_stage_manager_top_anchor__"

    /// 検索ランチャーのスクロールビュー表示枠を基準とする座標空間名
    private static let launcherViewportCoordinateSpaceName = "__wintch_stage_manager_launcher_viewport__"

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

    /// 通常スイッチャー向けの選択カード中央固定・無限ループ（ドラムロール）レイアウトを使用すべきかどうか
    internal var usesDrumRollLayout: Bool {
        viewModel.mode == .normal
    }

    /// 通常スイッチャー向けの計算済みドラムロールレイアウト
    internal var drumRollLayout: SwitcherStageManagerDrumRollLayout {
        SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: viewModel.displayedResults,
            selectedIndex: viewModel.selectedIndex,
            isGrouped: isGrouped,
            maxViewportHeight: maxScrollHeight
        )
    }

    /// 検索ランチャーで非選択の複数ウィンドウグループをスタック表示へ折りたたむべきかどうか
    /// 検索キーワード未入力時は選択中グループのみ展開し、検索キーワード入力中は一致タイトル視認のため全グループを展開する
    internal var collapsesUnselectedGroupsInLauncher: Bool {
        isGrouped && !viewModel.hasActiveSearchQuery
    }

    /// 表示対象のウィンドウセクション配列
    internal var sections: [SwitcherStageManagerSection] {
        if usesDrumRollLayout {
            return drumRollLayout.sections
        }
        return SwitcherStageManagerLayout.buildSections(
            windowResults: viewModel.displayedResults,
            windowGroups: isGrouped ? viewModel.displayedGroups : nil,
            selectedIndex: viewModel.selectedIndex,
            collapsesUnselectedGroups: collapsesUnselectedGroupsInLauncher
        )
    }

    /// グループの展開・折りたたみアニメーション発火判定に使用する状態シグネチャ
    private func expansionAnimationKey(for sections: [SwitcherStageManagerSection]) -> [String] {
        sections.map { "\($0.id):\($0.isCollapsed ? 0 : 1):\($0.items.count)" }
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

    /// ビューの本体構築（左端から右方向へ滑らかに溶ける薄い灰色のグラデーション背景の上にカードや検索欄を浮かせる）
    public var body: some View {
        VStack(spacing: 8) {
            if viewModel.mode == .launcher {
                searchHeaderView
                    .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                    .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                    .padding(.top, 12)
            }

            if showsScreenRecordingPermissionBanner {
                permissionBannerView
                    .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                    .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                    .padding(.top, viewModel.mode == .launcher ? 0 : 12)
                    .zIndex(1)
            }

            if let emptyState = viewModel.emptyState {
                emptyResultView(for: emptyState)
                    .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                    .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                    .padding(.bottom, 16)
            } else if usesDrumRollLayout {
                drumRollStageView
            } else {
                stageScrollView
            }
        }
        .frame(width: panelWidth, alignment: .top)
        .background(stageBackdropGradient)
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
    }

    /// デスクトップの視認性確保のため、画面左端から右方向および上下端へ向かって滑らかに透明へ溶ける薄い灰色のグラデーション背景
    private var stageBackdropGradient: some View {
        let baseWhite: Double = colorScheme == .dark ? 0.24 : 0.48
        let leadingOpacity: Double = colorScheme == .dark ? 0.50 : 0.36
        let midOpacity: Double = colorScheme == .dark ? 0.34 : 0.24
        let trailingOpacity: Double = colorScheme == .dark ? 0.12 : 0.08

        return LinearGradient(
            stops: [
                .init(color: Color(white: baseWhite, opacity: leadingOpacity), location: 0.0),
                .init(color: Color(white: baseWhite, opacity: midOpacity), location: 0.58),
                .init(color: Color(white: baseWhite, opacity: trailingOpacity), location: 0.84),
                .init(color: Color(white: baseWhite, opacity: 0.0), location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .mask {
            // 上下端も柔らかくフェードさせ、四角い境界線が出ないようにする
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.94),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }

    /// ランチャーモード最上部に独立して浮かぶ半透明ガラス調の検索入力バー
    private var searchHeaderView: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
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
            .frame(height: 22)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(floatingGlassSurface(cornerRadius: 10))
    }

    /// 画面収録権限が未許可のときに独立して浮かぶ非インタラクティブな警告バナー
    internal var permissionBannerView: some View {
        ScreenRecordingPermissionBannerView(
            message: viewModel.strings.screenRecordingDeniedBanner,
            horizontalPadding: 10
        )
        .background(floatingGlassSurface(cornerRadius: 10))
    }

    /// 候補 0 件時の独立フロート案内表示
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
                .padding(.vertical, 18)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .background(floatingGlassSurface(cornerRadius: 12))
    }

    /// 検索欄・バナー・起動候補など個別パーツに適用する半透明ガラス調サーフェス
    /// - Parameter cornerRadius: 角丸半径（ポイント）
    /// - Returns: ガラス調の背景・細枠・影を備えたサーフェスビュー
    private func floatingGlassSurface(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.black.opacity(0.16), lineWidth: 1)
                    RoundedRectangle(cornerRadius: max(cornerRadius - 1, 0), style: .continuous)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                        .padding(1)
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 3)
    }

    /// 通常スイッチャー用の選択カード中央固定・無限ループ（ドラムロール）ビュー
    /// マウスホイールによる手動スクロールを無効化し、キー移動時にキャプチャ列全体の上下スライド・展開折りたたみ・端要素のフェード退場登場を行う
    private var drumRollStageView: some View {
        let layout = drumRollLayout
        let activeTransition = reduceMotion ? nil : viewModel.drumRollTransition
        let currentSlideOffset: CGFloat = reduceMotion ? 0 : viewModel.drumRollSlideOffsetY
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: layout.sections)
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: layout.viewportHeight,
            contentOriginY: layout.contentTopOffsetY,
            dynamicOffsetY: currentSlideOffset,
            layoutMetrics: layoutMetrics
        )
        let expansionKey = expansionAnimationKey(for: layout.sections)
        let expansionAnimation: Animation? = reduceMotion
            ? nil
            : .easeOut(duration: SwitcherStageManagerLayout.drumRollSlideDuration)

        return Color.clear
            .frame(width: panelWidth, height: layout.viewportHeight)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // 背面レイヤー: すべてのグループ背面枠・スタック・3D パース付きウィンドウキャプチャ
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly,
                                drumRollTransition: activeTransition
                            )
                        }
                    }
                    .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                    .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                    .frame(width: panelWidth, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: layout.contentTopOffsetY + currentSlideOffset)
                    .animation(expansionAnimation, value: expansionKey)

                    if let activeTransition {
                        exitingDrumRollOverlay(
                            transition: activeTransition,
                            viewportHeight: layout.viewportHeight,
                            currentSlideOffset: currentSlideOffset,
                            renderLayer: .captureOnly
                        )
                    }

                    // 前面レイヤー: すべての正面向きアプリアイコンおよびウィンドウタイトル（上下カードの 3D キャプチャより必ず前面に描画）
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .overlayOnly,
                                drumRollTransition: activeTransition
                            )
                        }
                    }
                    .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                    .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                    .frame(width: panelWidth, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: layout.contentTopOffsetY + currentSlideOffset)
                    .animation(expansionAnimation, value: expansionKey)
                    .allowsHitTesting(false)

                    if let activeTransition {
                        exitingDrumRollOverlay(
                            transition: activeTransition,
                            viewportHeight: layout.viewportHeight,
                            currentSlideOffset: currentSlideOffset,
                            renderLayer: .overlayOnly
                        )
                    }
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .mask {
                drumRollViewportMask(
                    viewportHeight: layout.viewportHeight,
                    isOverflowing: layout.isOverflowingViewport
                )
            }
            .onAppear {
                if viewModel.selectionStepSequence == 0 || reduceMotion {
                    resetDrumRollSlideImmediately()
                }
            }
            .onChange(of: reduceMotion) { _, newValue in
                if newValue {
                    resetDrumRollSlideImmediately()
                }
            }
            .onChange(of: viewModel.mode) { _, _ in
                resetDrumRollSlideImmediately()
            }
            .onChange(of: viewModel.selectionStepSequence) { _, newSequence in
                triggerDrumRollSlide(forSequence: newSequence)
            }
    }

    /// ドラムロール移動時にビューポート端へ押し出される一時退場セクション／カードオーバーレイを構築する
    /// - Parameters:
    ///   - transition: 現在のドラムロール遷移モデル
    ///   - viewportHeight: ビューポート全体の高さ（ポイント）
    ///   - currentSlideOffset: 現在の垂直スライドオフセット（ポイント）
    ///   - renderLayer: 描画対象レイヤー（キャプチャ背面層またはタイトル・アイコン前面層）
    /// - Returns: フェードアウトしながらスライドする一時退場オーバーレイ
    @ViewBuilder
    private func exitingDrumRollOverlay(
        transition: SwitcherStageManagerDrumRollTransition,
        viewportHeight: CGFloat,
        currentSlideOffset: CGFloat,
        renderLayer: StageManagerWindowCardView.RenderLayer
    ) -> some View {
        let layerTag = renderLayer == .captureOnly ? "capture" : "overlay"
        let opacity = SwitcherStageManagerLayout.drumRollExitingOpacity(
            progress: viewModel.drumRollTransitionProgress
        )

        if let exitingSection = transition.exitingSection {
            let exitingMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: [exitingSection])
            let exitingContext = StageManagerPerspectiveContext(
                viewportHeight: viewportHeight,
                contentOriginY: transition.exitingSectionTargetY,
                dynamicOffsetY: currentSlideOffset,
                layoutMetrics: exitingMetrics
            )
            sectionView(
                for: exitingSection,
                perspectiveContext: exitingContext,
                renderLayer: renderLayer,
                drumRollTransition: nil,
                isInteractive: false
            )
            .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
            .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
            .frame(width: panelWidth, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: transition.exitingSectionTargetY + currentSlideOffset)
            .opacity(opacity)
            .allowsHitTesting(false)
            .id("stage-drumroll-exiting-\(layerTag)-\(viewModel.drumRollSlideToken)-\(exitingSection.id)")
        } else if let exitingCard = transition.exitingCard {
            let exitingAnchor = StageManagerCardPerspectiveAnchor(
                viewportHeight: viewportHeight,
                baseThumbnailBottomY: transition.exitingCardTargetY + SwitcherStageManagerLayout.previewHeight,
                dynamicOffsetY: currentSlideOffset
            )
            exitingDrumRollCardView(
                item: exitingCard,
                presentation: transition.exitingCardPresentation,
                perspectiveAnchor: exitingAnchor,
                renderLayer: renderLayer
            )
            .offset(y: transition.exitingCardTargetY + currentSlideOffset)
            .opacity(opacity)
            .allowsHitTesting(false)
            .id("stage-drumroll-exiting-\(layerTag)-\(viewModel.drumRollSlideToken)-\(exitingCard.id)")
        }
    }

    /// ドラムロール移動時にビューポート端へ押し出される一時退場カードビュー（クリック透過・独立 ID で描画）
    /// - Parameters:
    ///   - item: 退場対象のウィンドウカード項目
    ///   - presentation: 移動前から引き継ぐカード表示ロール（個別アイコン有無・サムネイル左余白）
    ///   - perspectiveAnchor: 退場カードの移動位置に追従する共通消失点 3D 射影アンカー
    ///   - renderLayer: 描画対象レイヤー（キャプチャ背面層またはタイトル・アイコン前面層）
    /// - Returns: 水平位置を移動前と一致させた退場用カードビュー
    private func exitingDrumRollCardView(
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        renderLayer: StageManagerWindowCardView.RenderLayer
    ) -> some View {
        let extraGroupInset: CGFloat = presentation.showsOverlayAppIcon
            ? 0
            : SwitcherStageManagerLayout.groupInnerPadding
        return StageManagerWindowCardView(
            result: item.result,
            thumbnail: viewModel.isCaptureActiveForCurrentMode
                ? viewModel.thumbnail(for: item.result.entry)
                : nil,
            icon: presentation.showsOverlayAppIcon ? viewModel.icon(for: item.result.entry.pid) : nil,
            badgeLabel: presentation.showsOverlayBadge ? viewModel.badgeLabel(for: item.result.entry) : nil,
            presentation: presentation,
            maxPreviewWidth: SwitcherStageManagerLayout.maxPreviewWidth(
                panelWidth: panelWidth,
                isMultiWindowGroup: !presentation.showsOverlayAppIcon
            ),
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: renderLayer,
            isSelected: false,
            isHovered: false,
            isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
            showsAppNameHighlight: false,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { _ in }
        )
        .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding + extraGroupInset)
        .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding + extraGroupInset)
        .frame(width: panelWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// ドラムロール領域の上下端へ滑らかなソフトフェードを適用するマスク
    /// - Parameters:
    ///   - viewportHeight: 現在のビューポート高さ（ポイント）
    ///   - isOverflowing: コンテンツがビューポート高さを超過しているかどうか
    /// - Returns: クリップ用マスクビュー
    @ViewBuilder
    private func drumRollViewportMask(
        viewportHeight: CGFloat,
        isOverflowing: Bool
    ) -> some View {
        let fadeFraction = SwitcherStageManagerLayout.drumRollEdgeFadeFraction(
            viewportHeight: viewportHeight,
            isOverflowing: isOverflowing
        )
        if fadeFraction > 0 {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.35), location: fadeFraction * 0.35),
                    .init(color: .black.opacity(0.78), location: fadeFraction * 0.72),
                    .init(color: .black, location: fadeFraction),
                    .init(color: .black, location: 1.0 - fadeFraction),
                    .init(color: .black.opacity(0.78), location: 1.0 - fadeFraction * 0.72),
                    .init(color: .black.opacity(0.35), location: 1.0 - fadeFraction * 0.35),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            Rectangle()
        }
    }

    /// 初期表示時やモード切替時にドラムロールのスライドオフセットおよび退場・登場状態をアニメーションなしで即座にリセットする
    private func resetDrumRollSlideImmediately() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            viewModel.resetDrumRollSlideOffset()
        }
    }

    /// キー操作による選択移動方向に応じてキャプチャ列全体を連続方向へ上下スライドさせ、退場・登場カードのフェードを同期実行する
    /// - Parameter newSequence: `SwitcherViewModel.selectionStepSequence` の最新値
    private func triggerDrumRollSlide(forSequence newSequence: Int) {
        guard usesDrumRollLayout,
              newSequence > 0,
              !reduceMotion,
              viewModel.displayedResults.count >= 2 else {
            resetDrumRollSlideImmediately()
            return
        }

        let direction = viewModel.lastSelectionStepDirection
        guard direction != 0 else {
            resetDrumRollSlideImmediately()
            return
        }

        let expectedToken: Int
        if viewModel.drumRollSlideOffsetY != 0 || viewModel.drumRollTransition != nil {
            // ViewModel 側で選択変更と同期して設定済みのオフセット・遷移状態・トークンをそのまま引き継ぐ（1 フレームの逆戻り防止）
            expectedToken = viewModel.drumRollSlideToken
        } else {
            let layout = drumRollLayout
            // 次へ（+1）時は新しい並びを上方向へスライドさせるため +step から 0 へ戻す
            // 前へ（-1）時は新しい並びを下方向へスライドさせるため -step から 0 へ戻す
            let startingOffset: CGFloat = direction > 0
                ? layout.forwardStepDistance
                : -layout.backwardStepDistance

            var instant = Transaction()
            instant.disablesAnimations = true
            expectedToken = withTransaction(instant) {
                viewModel.beginDrumRollSlideOffset(startingOffset)
            }
        }

        // 同一トランザクション内での値相殺を避けるため次ターンで 0 への滑らかなスライドおよびフェード遷移を開始する
        let targetViewModel = viewModel
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: SwitcherStageManagerLayout.drumRollSlideDuration)) {
                targetViewModel.completeDrumRollSlideOffsetIfCurrent(token: expectedToken)
            } completion: {
                Task { @MainActor in
                    targetViewModel.finishDrumRollTransitionIfCurrent(token: expectedToken)
                }
            }
        }
    }

    /// 縦 1 列の 3D ウィンドウキャプチャ一覧および（ランチャー時の）アプリ起動候補を表示する透過スクロール領域
    private var stageScrollView: some View {
        let currentSections = sections
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: currentSections)
        let exactContentHeight = SwitcherStageManagerLayout.minimumContentHeight(
            sections: currentSections,
            appLaunchCount: viewModel.displayedAppResults.count,
            hasLaunchSectionHeader: viewModel.isShowingLaunchCandidates
        )
        let resolvedStaticScrollHeight = min(exactContentHeight, maxScrollHeight).rounded()
        let isOverflowingScrollViewport = usesFixedMaxScrollHeight || exactContentHeight > maxScrollHeight + 0.5
        let fallbackViewportHeight: CGFloat = usesFixedMaxScrollHeight
            ? maxScrollHeight
            : resolvedStaticScrollHeight
        let resolvedViewportHeight = viewModel.stageManagerLauncherViewportHeight > 0
            ? viewModel.stageManagerLauncherViewportHeight
            : fallbackViewportHeight
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: resolvedViewportHeight,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            dynamicOffsetY: viewModel.stageManagerLauncherScrollOriginY,
            layoutMetrics: layoutMetrics
        )

        return ScrollViewReader { proxy in
            Group {
                if !viewModel.isShowingLaunchCandidates {
                    // ウィンドウ候補のみの表示時は各カード・スタック高さが確定しているため固定計算高さで単一 ScrollView を維持し、
                    // 展開・折りたたみアニメーションの中間フレームによるパネルリサイズ連打と ScrollView 再生成を防ぐ
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            topScrollAnchorView
                            VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                                stageContentBlocks(
                                    sections: currentSections,
                                    perspectiveContext: perspectiveContext,
                                    usesLazyStack: false
                                )
                            }
                            .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                            .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
                        }
                    }
                    .frame(height: resolvedStaticScrollHeight)
                } else if usesFixedMaxScrollHeight {
                    // 起動候補併用かつ最大高さ到達時は固定高さ＋LazyVStack として再計測循環を遮断する
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            topScrollAnchorView
                            VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                                stageContentBlocks(
                                    sections: currentSections,
                                    perspectiveContext: perspectiveContext,
                                    usesLazyStack: true
                                )
                            }
                            .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                            .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
                        }
                    }
                    .frame(height: maxScrollHeight)
                } else {
                    // 起動候補併用かつ少数件数時は非遅延 VStack で 1 パス確定計測し、高さ振動を防ぐ
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            topScrollAnchorView
                            VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                                stageContentBlocks(
                                    sections: currentSections,
                                    perspectiveContext: perspectiveContext,
                                    usesLazyStack: false
                                )
                            }
                            .padding(.leading, SwitcherStageManagerLayout.scrollLeadingPadding)
                            .padding(.trailing, SwitcherStageManagerLayout.scrollTrailingPadding)
                            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
                        }
                    }
                    .frame(maxHeight: maxScrollHeight)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .clipped()
            .mask {
                drumRollViewportMask(
                    viewportHeight: resolvedViewportHeight,
                    isOverflowing: isOverflowingScrollViewport
                )
            }
            .coordinateSpace(name: Self.launcherViewportCoordinateSpaceName)
            .background(
                GeometryReader { proxy in
                    let measuredHeight = proxy.size.height.rounded()
                    Color.clear
                        .onChange(of: measuredHeight, initial: true) { _, newHeight in
                            viewModel.updateStageManagerLauncherViewportHeight(newHeight)
                        }
                }
            )
            .onPreferenceChange(StageManagerScrollOriginYPreferenceKey.self) { newOriginY in
                viewModel.updateStageManagerLauncherScrollOriginY(newOriginY)
            }
            .onAppear {
                scrollToSelectedItem(using: proxy, animated: false)
            }
            .onChange(of: viewModel.selectedIndex) { _, newIndex in
                scrollToItem(at: newIndex, using: proxy, animated: true)
            }
            .onChange(of: viewModel.searchQuery) { _, _ in
                viewModel.resetStageManagerLauncherScrollOriginY()
                scrollToSelectedItem(using: proxy, animated: false)
                DispatchQueue.main.async {
                    scrollToSelectedItem(using: proxy, animated: false)
                }
            }
            .onChange(of: viewModel.mode) { _, newMode in
                guard newMode != .inactive else { return }
                viewModel.resetStageManagerLauncherScrollOriginY()
                scrollToSelectedItem(using: proxy, animated: false)
            }
        }
    }

    /// 上部余白を兼ねる最上部復帰用スクロールアンカー（ビューポート基準のスクロールオフセットをリアルタイム伝播する）
    private var topScrollAnchorView: some View {
        Color.clear
            .frame(height: SwitcherStageManagerLayout.scrollVerticalPadding)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: StageManagerScrollOriginYPreferenceKey.self,
                        value: proxy.frame(in: .named(Self.launcherViewportCoordinateSpaceName)).minY
                    )
                }
            )
            .id(Self.topScrollAnchorID)
    }

    /// ウィンドウセクション一覧とランチャーのアプリ起動候補セクションを描画する
    /// ウィンドウセクション群は「3D キャプチャ背面層」と「2D アイコン・タイトル前面層」の 2 層に分離し、
    /// 隣接カードの 3D 傾きキャプチャによってウィンドウタイトルが裏に隠れるのを防ぐ
    /// - Parameters:
    ///   - sections: 構築済みのウィンドウセクション配列
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - usesLazyStack: 多数件数時に遅延スタック（`LazyVStack`）を使用する場合は true
    @ViewBuilder
    private func stageContentBlocks(
        sections: [SwitcherStageManagerSection],
        perspectiveContext: StageManagerPerspectiveContext,
        usesLazyStack: Bool
    ) -> some View {
        if !sections.isEmpty {
            let expansionKey = expansionAnimationKey(for: sections)
            let expansionAnimation: Animation? = reduceMotion
                ? nil
                : .easeOut(duration: SwitcherStageManagerLayout.drumRollSlideDuration)

            ZStack(alignment: .topLeading) {
                // 背面レイヤー: 全ウィンドウの 3D キャプチャ・スタックおよびグループ背面枠
                if usesLazyStack {
                    LazyVStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly
                            )
                        }
                    }
                } else {
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly
                            )
                        }
                    }
                }

                // 前面レイヤー: 全ウィンドウの正面向きアプリアイコンおよびタイトルカプセル
                if usesLazyStack {
                    LazyVStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .overlayOnly
                            )
                        }
                    }
                    .allowsHitTesting(false)
                } else {
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .overlayOnly
                            )
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .animation(expansionAnimation, value: expansionKey)
        }

        if viewModel.isShowingLaunchCandidates {
            VStack(alignment: .leading, spacing: 6) {
                appLaunchSectionHeader(title: viewModel.launchSectionHeaderTitle)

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
            .padding(7)
            .background(floatingGlassSurface(cornerRadius: 10))
        }
    }

    /// 単体ウィンドウ・折りたたみスタック・展開済み複数ウィンドウグループの 1 セクションを構築する
    /// - Parameters:
    ///   - section: 描画対象のセクションモデル
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - renderLayer: 描画対象レイヤー（背面キャプチャ層または前面タイトル・アイコン層）
    ///   - drumRollTransition: ドラムロール移動中の退場・登場フェード遷移モデル（ランチャー時・静止時は nil）
    ///   - isInteractive: タップ・ホバー・選択強調を有効にする場合は true（一時退場オーバーレイ描画時は false）
    /// - Returns: グルーピングおよび折りたたみ状態に応じたセクションビュー
    @ViewBuilder
    private func sectionView(
        for section: SwitcherStageManagerSection,
        perspectiveContext: StageManagerPerspectiveContext,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        drumRollTransition: SwitcherStageManagerDrumRollTransition? = nil,
        isInteractive: Bool = true
    ) -> some View {
        let enteringOpacity = sectionOpacity(for: section, transition: drumRollTransition)

        if section.isCollapsedStack, let primaryItem = section.primaryItem {
            // 非選択の複数ウィンドウグループは最大 3 枚の重なりスタック＋左下代表アイコン＋アプリ名＆枚数カプセルで 1 スロット表示する
            collapsedStackCard(
                for: section,
                primaryItem: primaryItem,
                perspectiveAnchor: perspectiveContext.cardAnchor(for: primaryItem.id),
                renderLayer: renderLayer,
                opacity: enteringOpacity,
                isInteractive: isInteractive
            )
        } else if section.isExpandedMultiWindowGroup {
            let isGroupHighlighted = isInteractive && section.containsSelectedIndex(viewModel.selectedIndex)
            let groupRotationDegrees = SwitcherStageManagerCardVisualState.resolve(
                isSelected: false,
                isHovered: false,
                reduceMotion: reduceMotion
            ).rotationDegrees
            ZStack(alignment: .bottomLeading) {
                VStack(spacing: SwitcherStageManagerLayout.groupCardSpacing) {
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { offset, item in
                        let presentation = SwitcherStageManagerLayout.cardPresentation(
                            in: section,
                            itemOffset: offset
                        )
                        windowCard(
                            for: item,
                            presentation: presentation,
                            perspectiveAnchor: perspectiveContext.cardAnchor(for: item.id),
                            renderLayer: renderLayer,
                            opacity: cardOpacity(for: item, section: section, transition: drumRollTransition),
                            isInteractive: isInteractive
                        )
                    }
                }
                .padding(SwitcherStageManagerLayout.groupInnerPadding)
                .background {
                    if renderLayer != .overlayOnly {
                        // 複数ウィンドウグループの透過背面枠は内部サムネイルと同一 3D 平面・共通消失点で傾けて描画する
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                isGroupHighlighted
                                    ? Color.accentColor.opacity(0.16)
                                    : Color.black.opacity(0.18)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        isGroupHighlighted
                                            ? Color.accentColor.opacity(0.65)
                                            : Color.white.opacity(0.20),
                                        lineWidth: isGroupHighlighted ? 1.5 : 1.0
                                    )
                            }
                            .modifier(
                                StageManagerSharedPerspectiveEffect(
                                    anchorReference: .midY(
                                        perspectiveContext.sectionBackdropBaseMidY(for: section.id)
                                    ),
                                    dynamicOffsetY: perspectiveContext.dynamicOffsetY,
                                    viewportHeight: perspectiveContext.viewportHeight,
                                    rotationDegrees: groupRotationDegrees,
                                    rotationAxisOffsetX: SwitcherStageManagerLayout.groupInnerPadding
                                )
                            )
                    }
                }

                if renderLayer != .captureOnly && section.showsGroupOverlayAppIcon {
                    // 展開済み複数ウィンドウグループでは代表アプリアイコン（および通知バッジ）をグループ枠左下角へ 1 つだけ正面向きで重ねる
                    StageManagerOverlayAppIconView(
                        icon: viewModel.icon(for: section.representativeEntry.pid),
                        badgeLabel: viewModel.badgeLabel(for: section.representativeEntry)
                    )
                    .padding(.bottom, 2)
                    .allowsHitTesting(false)
                }
            }
            .opacity(enteringOpacity)
        } else if let item = section.items.first {
            let presentation = SwitcherStageManagerLayout.cardPresentation(
                in: section,
                itemOffset: 0
            )
            // 単体ウィンドウおよびグルーピング OFF 時は外枠背景を一切持たず、3D キャプチャ＋左下アイコンのみを浮かせる
            windowCard(
                for: item,
                presentation: presentation,
                perspectiveAnchor: perspectiveContext.cardAnchor(for: item.id),
                renderLayer: renderLayer,
                opacity: cardOpacity(for: item, section: section, transition: drumRollTransition),
                isInteractive: isInteractive
            )
        }
    }

    /// ドラムロールのセクション単位フェードイン対象に一致する場合のみ進行度に応じた不透明度を返す
    /// - Parameters:
    ///   - section: 描画対象のセクションモデル
    ///   - transition: 現在のドラムロール遷移モデル（静止時は nil）
    /// - Returns: セクションへ適用する不透明度（通常時は 1.0）
    private func sectionOpacity(
        for section: SwitcherStageManagerSection,
        transition: SwitcherStageManagerDrumRollTransition?
    ) -> Double {
        guard let enteringSectionID = transition?.enteringSectionID,
              enteringSectionID == section.id else {
            return 1.0
        }
        return SwitcherStageManagerLayout.drumRollEnteringOpacity(
            progress: viewModel.drumRollTransitionProgress
        )
    }

    /// ドラムロールのフェードイン対象に一致するカードのみ進行度に応じた不透明度を返す
    /// セクション単位のフェードインが適用済みの場合（重複減衰防止）は 1.0 を返す
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - section: 所属セクション
    ///   - transition: 現在のドラムロール遷移モデル（静止時は nil）
    /// - Returns: カードに適用する不透明度（通常時は 1.0）
    private func cardOpacity(
        for item: SwitcherStageManagerCardItem,
        section: SwitcherStageManagerSection,
        transition: SwitcherStageManagerDrumRollTransition?
    ) -> Double {
        if let enteringSectionID = transition?.enteringSectionID,
           enteringSectionID == section.id {
            if section.isExpandedMultiWindowGroup {
                // 展開グループは外側 ZStack の sectionOpacity で一括フェードインするため個別カードは 1.0 を維持する
                return 1.0
            }
            return SwitcherStageManagerLayout.drumRollEnteringOpacity(
                progress: viewModel.drumRollTransitionProgress
            )
        }
        guard let enteringWindowID = transition?.enteringWindowID,
              enteringWindowID == item.result.entry.id else {
            return 1.0
        }
        return SwitcherStageManagerLayout.drumRollEnteringOpacity(
            progress: viewModel.drumRollTransitionProgress
        )
    }

    /// 折りたたみスタックカードを生成してタップ（先頭ウィンドウ即切替）・ホバー（展開なし）操作を接続する
    /// - Parameters:
    ///   - section: 折りたたみ状態の複数ウィンドウグループセクション
    ///   - primaryItem: グループ先頭（最上位 MRU）のウィンドウカード項目
    ///   - perspectiveAnchor: 共通消失点 3D 射影変換に使用する位置アンカー
    ///   - renderLayer: 描画対象レイヤー
    ///   - opacity: ドラムロール登場フェード時に適用する不透明度
    ///   - isInteractive: タップ・ホバー操作を有効にする場合は true
    /// - Returns: 折りたたみスタックカードビュー
    @ViewBuilder
    private func collapsedStackCard(
        for section: SwitcherStageManagerSection,
        primaryItem: SwitcherStageManagerCardItem,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        opacity: Double = 1.0,
        isInteractive: Bool = true
    ) -> some View {
        let previewItems = section.stackPreviewItems
        let thumbnails: [NSImage?] = previewItems.map { item in
            viewModel.isCaptureActiveForCurrentMode
                ? viewModel.thumbnail(for: item.result.entry)
                : nil
        }
        let stackCard = StageManagerCollapsedStackCardView(
            section: section,
            thumbnails: thumbnails,
            icon: viewModel.icon(for: section.representativeEntry.pid),
            badgeLabel: viewModel.badgeLabel(for: section.representativeEntry),
            panelWidth: panelWidth,
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: renderLayer,
            isHovered: isInteractive && viewModel.hoveredWindowID == section.representativeEntry.id,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { hovering in
                guard isInteractive else { return }
                viewModel.updateHoveredWindow(id: section.representativeEntry.id, isHovered: hovering)
            }
        )
        .opacity(opacity)

        if renderLayer == .overlayOnly || !isInteractive {
            stackCard
        } else {
            stackCard
                .id(primaryItem.id)
                .contentShape(Rectangle())
                .onTapGesture {
                    // 折りたたみスタックのクリックでは展開せず、グループの先頭（最上位 MRU）ウィンドウへ即座に切り替える
                    viewModel.selectAndActivate(at: primaryItem.index)
                }
        }
    }

    /// 個別ウィンドウカードを生成してタップ・ホバー操作を接続する
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - presentation: セクション内位置に応じた個別アイコン表示有無・余白・タイトル回避インセット定義
    ///   - perspectiveAnchor: 共通消失点 3D 射影変換に使用する位置アンカー
    ///   - renderLayer: 描画対象レイヤー（背面キャプチャ層でタップ・ホバー・スクロール ID を一元管理）
    ///   - opacity: ドラムロール登場フェード時に適用する不透明度（既定 1.0）
    ///   - isInteractive: タップ・ホバー・選択強調を有効にする場合は true
    /// - Returns: インタラクション接続済みのステージマネージャカードビュー
    @ViewBuilder
    private func windowCard(
        for item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        opacity: Double = 1.0,
        isInteractive: Bool = true
    ) -> some View {
        let card = StageManagerWindowCardView(
            result: item.result,
            thumbnail: viewModel.isCaptureActiveForCurrentMode
                ? viewModel.thumbnail(for: item.result.entry)
                : nil,
            icon: presentation.showsOverlayAppIcon ? viewModel.icon(for: item.result.entry.pid) : nil,
            badgeLabel: presentation.showsOverlayBadge ? viewModel.badgeLabel(for: item.result.entry) : nil,
            presentation: presentation,
            maxPreviewWidth: SwitcherStageManagerLayout.maxPreviewWidth(
                panelWidth: panelWidth,
                isMultiWindowGroup: !presentation.showsOverlayAppIcon
            ),
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: renderLayer,
            isSelected: isInteractive && item.index == viewModel.selectedIndex,
            isHovered: isInteractive && viewModel.hoveredWindowID == item.result.entry.id,
            isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
            showsAppNameHighlight: viewModel.mode == .launcher && !item.result.matchedAppNameRanges.isEmpty,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { hovering in
                guard isInteractive else { return }
                viewModel.updateHoveredWindow(id: item.result.entry.id, isHovered: hovering)
            }
        )
        .opacity(opacity)

        if renderLayer == .overlayOnly || !isInteractive {
            card
        } else {
            card
                .id(item.id)
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.selectAndActivate(at: item.index)
                }
        }
    }

    /// ランチャーのアプリ起動候補セクション見出し
    /// - Parameter title: セクション見出し文言
    /// - Returns: セクション見出しビュー
    private func appLaunchSectionHeader(title: String) -> some View {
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

/// 検索ランチャーのスクロールビュー内コンテンツ上端 Y 座標（ビューポート基準）を伝播する PreferenceKey
private struct StageManagerScrollOriginYPreferenceKey: PreferenceKey {
    /// 未計測時の既定オフセット（先頭表示）
    static let defaultValue: CGFloat = 0

    /// 最新のスクロール上端座標で値を更新する
    /// - Parameters:
    ///   - value: 現在の集約値
    ///   - nextValue: 子ビューから通知された新しい値
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// ステージマネージャ型一覧の共通消失点 3D 射影に必要なビューポート座標コンテキスト
private struct StageManagerPerspectiveContext: Equatable, Sendable {
    /// 共通消失点の基準となるビューポート高さ（ポイント）
    let viewportHeight: CGFloat
    /// ビューポート上端からセクション一覧上端までの静的基準 Y 座標（ポイント）
    let contentOriginY: CGFloat
    /// ドラムロールスライド中またはスクロール中の動的垂直オフセット（ポイント）
    let dynamicOffsetY: CGFloat
    /// 各セクションおよび各カードのコンテンツ上端基準レイアウト座標
    let layoutMetrics: SwitcherStageManagerContentLayoutMetrics

    /// 指定カード ID に対応する共通消失点 3D 射影アンカーを返す
    /// - Parameter cardID: 対象カードの一意識別子（`SwitcherStageManagerCardItem.id`）
    /// - Returns: サムネイル下端基準の射影アンカー
    func cardAnchor(for cardID: String) -> StageManagerCardPerspectiveAnchor {
        let baseBottomY = layoutMetrics.thumbnailBottomYByCardID[cardID]
            .map { contentOriginY + $0 }
            ?? (viewportHeight / 2.0 + SwitcherStageManagerLayout.previewHeight / 2.0)
        return StageManagerCardPerspectiveAnchor(
            viewportHeight: viewportHeight,
            baseThumbnailBottomY: baseBottomY,
            dynamicOffsetY: dynamicOffsetY
        )
    }

    /// 指定セクション ID に対応するグループ背面枠の静的縦中央 Y 座標（ビューポート上端基準）を返す
    /// - Parameter sectionID: 対象セクションの一意識別子
    /// - Returns: グループ背面枠の静的縦中央 Y 座標（ポイント）
    func sectionBackdropBaseMidY(for sectionID: String) -> CGFloat {
        layoutMetrics.sectionFramesByID[sectionID]
            .map { contentOriginY + $0.midY }
            ?? (viewportHeight / 2.0)
    }
}

/// 個別ウィンドウカードのサムネイル層へ渡す共通消失点 3D 射影アンカー情報
internal struct StageManagerCardPerspectiveAnchor: Equatable, Sendable {
    /// 共通消失点の基準となるビューポート高さ（ポイント・0 以下の場合は中央対称フォールバック）
    let viewportHeight: CGFloat
    /// ビューポート上端を 0 としたサムネイル配置領域下端の静的 Y 座標（ポイント）
    let baseThumbnailBottomY: CGFloat
    /// ドラムロールスライド中またはスクロール中の動的垂直オフセット（ポイント）
    let dynamicOffsetY: CGFloat

    /// ビューポート中央対称パースへフォールバックする既定アンカー（単体プレビュー・テスト互換用）
    static let centered = StageManagerCardPerspectiveAnchor(
        viewportHeight: 0,
        baseThumbnailBottomY: 0,
        dynamicOffsetY: 0
    )
}

/// 表示枠の縦中央を共通消失点とした 1 点透視 3D 射影変換を適用するアニメーション対応 GeometryEffect
private struct StageManagerSharedPerspectiveEffect: GeometryEffect {
    /// 要素の縦位置参照方式
    enum AnchorReference: Equatable {
        /// ビューポート上端基準の要素下端 Y 座標（アスペクト比で実描画高さが変わるサムネイル向け）
        case bottomY(CGFloat)
        /// ビューポート上端基準の要素中心 Y 座標（グループ背面枠向け）
        case midY(CGFloat)
    }

    /// ビューポート上端基準の静的 Y 位置参照
    let anchorReference: AnchorReference
    /// ドラムロール移動中またはスクロール中の動的垂直オフセット（ポイント）
    var dynamicOffsetY: CGFloat
    /// 共通消失点の基準となるビューポート高さ（ポイント）
    let viewportHeight: CGFloat
    /// Y 軸まわりの 3D 回転角度（度）
    let rotationDegrees: Double
    /// 要素ローカル左端から共通回転軸までの水平オフセット（ポイント）
    let rotationAxisOffsetX: CGFloat

    /// ドラムロールのスライドアニメーションに毎フレーム追従させるアニメーションデータ
    var animatableData: CGFloat {
        get { dynamicOffsetY }
        set { dynamicOffsetY = newValue }
    }

    /// 対象要素の実描画サイズと現在位置から共通消失点 3D 射影変換を算出する
    /// - Parameter size: 対象ビューの実際の描画サイズ
    /// - Returns: 適用する `ProjectionTransform`
    func effectValue(size: CGSize) -> ProjectionTransform {
        let elementCenterY: CGFloat
        switch anchorReference {
        case let .bottomY(baseBottomY):
            elementCenterY = baseBottomY + dynamicOffsetY - size.height / 2.0
        case let .midY(baseMidY):
            elementCenterY = baseMidY + dynamicOffsetY
        }

        let transform3D = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementHeight: size.height,
            elementCenterY: elementCenterY,
            viewportHeight: viewportHeight,
            rotationDegrees: rotationDegrees,
            rotationAxisOffsetX: rotationAxisOffsetX
        )
        return ProjectionTransform(transform3D)
    }
}

/// ステージマネージャ型の単体カード左下および複数ウィンドウグループ枠左下に重ねて表示する正面向きアプリアイコンビュー
internal struct StageManagerOverlayAppIconView: View {
    /// 表示対象のアプリケーションアイコン画像（未取得時は macwindow シンボルをフォールバック表示）
    let icon: NSImage?
    /// アイコン右上に重ねる通知バッジ文字列（表示不要時は nil）
    let badgeLabel: String?

    /// オーバーレイアプリアイコンビューの本体構築
    var body: some View {
        let iconSize = SwitcherStageManagerLayout.overlayAppIconSize
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(.ultraThinMaterial)
                    Image(systemName: "macwindow")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .foregroundStyle(.primary)
                }
                .frame(width: iconSize, height: iconSize)
            }
        }
        .shadow(color: .black.opacity(0.34), radius: 4, x: 0, y: 1.5)
        .overlay(alignment: .topTrailing) {
            if let badgeLabel {
                NotificationBadgeView(
                    label: badgeLabel,
                    style: .compactInline,
                    isOnSelectedBackground: true
                )
                .offset(x: 3, y: -3)
            }
        }
    }
}

/// ステージマネージャ型の非選択複数ウィンドウグループを 1 スロット分の重なりスタックとして描画するカードビュー
/// 先頭ウィンドウを最前面、2〜3 枚目を左奥へずらして共通消失点 3D パースで重ね、左下に代表アプリアイコン、右隣にアプリ名＋枚数カプセルを表示する
internal struct StageManagerCollapsedStackCardView: View {
    /// OS の「視差効果を減らす」アクセシビリティ設定
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 描画対象の折りたたみ済み複数ウィンドウセクション
    let section: SwitcherStageManagerSection
    /// `section.stackPreviewItems` と同じ順序のサムネイル画像配列（未取得時は nil）
    let thumbnails: [NSImage?]
    /// グループ代表アプリケーションアイコン画像
    let icon: NSImage?
    /// グループ代表アプリケーションの通知バッジ文字列（不要時は nil）
    let badgeLabel: String?
    /// 左サイドパネルの横幅（各スタックレイヤーの最大プレビュー幅算出に使用）
    let panelWidth: CGFloat
    /// 共通消失点 3D 射影変換に使用する位置アンカー
    let perspectiveAnchor: StageManagerCardPerspectiveAnchor
    /// 描画対象レイヤー（既定値は `.all`）
    let renderLayer: StageManagerWindowCardView.RenderLayer
    /// マウスカーソルがスタックカード上にあるかどうか（ホバーでは展開せず軽い視覚強調のみ行う）
    let isHovered: Bool
    /// アプリ名部分に適用する省略位置モード
    let titleTruncationMode: Text.TruncationMode
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage
    /// ホバー状態変化時の通知コールバック
    let onHoverChanged: (Bool) -> Void

    /// 折りたたみスタックカードビューを初期化する
    /// - Parameters:
    ///   - section: 描画対象の複数ウィンドウセクション
    ///   - thumbnails: 先頭最大 3 枚に対応するサムネイル画像配列
    ///   - icon: グループ代表アプリアイコン画像
    ///   - badgeLabel: 通知バッジ文字列（不要時は nil）
    ///   - panelWidth: 左サイドパネルの横幅（ポイント）
    ///   - perspectiveAnchor: 共通消失点 3D 射影アンカー
    ///   - renderLayer: 描画対象レイヤー（既定は `.all`）
    ///   - isHovered: マウスカーソルがスタック上にある場合は true
    ///   - titleTruncationMode: アプリ名省略位置モード
    ///   - language: 解決済み表示言語
    ///   - onHoverChanged: ホバー状態変化時のコールバック
    init(
        section: SwitcherStageManagerSection,
        thumbnails: [NSImage?],
        icon: NSImage?,
        badgeLabel: String?,
        panelWidth: CGFloat = SwitcherPanelLayout.stageManagerPanelWidth,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor = .centered,
        renderLayer: StageManagerWindowCardView.RenderLayer = .all,
        isHovered: Bool,
        titleTruncationMode: Text.TruncationMode,
        language: ResolvedAppLanguage,
        onHoverChanged: @escaping (Bool) -> Void
    ) {
        self.section = section
        self.thumbnails = thumbnails
        self.icon = icon
        self.badgeLabel = badgeLabel
        self.panelWidth = panelWidth
        self.perspectiveAnchor = perspectiveAnchor
        self.renderLayer = renderLayer
        self.isHovered = isHovered
        self.titleTruncationMode = titleTruncationMode
        self.language = language
        self.onHoverChanged = onHoverChanged
    }

    /// 現在のホバー・視差軽減状態に応じた 3D 傾き・影パラメータ
    private var visualState: SwitcherStageManagerCardVisualState {
        SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: isHovered,
            reduceMotion: reduceMotion
        )
    }

    /// スタックカードビューの本体構築
    var body: some View {
        let content = ZStack(alignment: .bottomLeading) {
            if renderLayer != .overlayOnly {
                stackedPerspectiveThumbnailsLayer
                    .padding(.leading, SwitcherStageManagerLayout.standaloneThumbnailLeadingPadding)
                    .padding(.bottom, SwitcherStageManagerLayout.cardBottomOverhang)
            }

            if renderLayer != .captureOnly {
                bottomOverlayRow
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: SwitcherStageManagerLayout.cardBodyHeight,
            maxHeight: SwitcherStageManagerLayout.cardBodyHeight,
            alignment: .bottomLeading
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)

        if renderLayer == .overlayOnly {
            content
        } else {
            content
                .onHover { hovering in
                    onHoverChanged(hovering)
                }
        }
    }

    /// 左奥から右手前へ向かって最大 3 枚のサムネイルを共通消失点 3D パースで重ねる背面レイヤー
    private var stackedPerspectiveThumbnailsLayer: some View {
        let previewItems = section.stackPreviewItems
        let layerMetrics = SwitcherStageManagerLayout.collapsedStackLayerMetrics(
            visibleCardCount: previewItems.count
        )
        let maxLayerWidth = SwitcherStageManagerLayout.collapsedStackMaxPreviewWidth(
            panelWidth: panelWidth,
            visibleCardCount: previewItems.count
        )
        let pairs = Array(zip(previewItems, layerMetrics))

        return ZStack(alignment: .bottomLeading) {
            // 最奥（末尾インデックス）から最前面（インデックス 0）の順に重ねて描画する
            ForEach(Array(pairs.reversed()), id: \.0.id) { item, metrics in
                let thumbnail = metrics.layerIndex < thumbnails.count ? thumbnails[metrics.layerIndex] : nil
                let isFrontLayer = metrics.layerIndex == 0
                let isBackmostLayer = metrics.layerIndex == pairs.count - 1

                stackThumbnailContent(
                    thumbnail: thumbnail,
                    maxLayerWidth: maxLayerWidth,
                    dimmingOpacity: metrics.dimmingOpacity,
                    isFrontLayer: isFrontLayer
                )
                .modifier(
                    StageManagerSharedPerspectiveEffect(
                        anchorReference: .bottomY(perspectiveAnchor.baseThumbnailBottomY),
                        dynamicOffsetY: perspectiveAnchor.dynamicOffsetY,
                        viewportHeight: perspectiveAnchor.viewportHeight,
                        rotationDegrees: visualState.rotationDegrees,
                        rotationAxisOffsetX: 0
                    )
                )
                .shadow(
                    color: .black.opacity(isBackmostLayer ? 0.0 : 0.30),
                    radius: isBackmostLayer ? 0 : 4.5,
                    x: isBackmostLayer ? 0 : -3,
                    y: isBackmostLayer ? 0 : 2
                )
                .padding(.leading, metrics.leadingOffset)
            }
        }
        .shadow(
            color: .black.opacity(0.28),
            radius: visualState.shadowRadius,
            x: 2,
            y: visualState.shadowYOffset
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// スタック内 1 レイヤー分のサムネイルまたはスケルトンスクリーンを構築する
    /// - Parameters:
    ///   - thumbnail: キャプチャ済みサムネイル画像（未取得時は nil）
    ///   - maxLayerWidth: このレイヤーに許容される最大横幅（ポイント）
    ///   - dimmingOpacity: 奥行き表現用の暗色ティント不透明度
    ///   - isFrontLayer: 最前面（先頭 MRU）レイヤーの場合は true
    /// - Returns: 角丸・暗色ティント・縁取り適用済みのサムネイルビュー
    @ViewBuilder
    internal func stackThumbnailContent(
        thumbnail: NSImage?,
        maxLayerWidth: CGFloat,
        dimmingOpacity: Double,
        isFrontLayer: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        let borderOpacity: Double = isFrontLayer
            ? (isHovered ? 0.45 : 0.24)
            : 0.16
        let borderWidth: CGFloat = (isFrontLayer && isHovered) ? 1.4 : 0.75

        Group {
            if let thumbnail {
                let fittedSize = SwitcherStageManagerLayout.fittedThumbnailSize(
                    imageSize: thumbnail.size,
                    maxWidth: maxLayerWidth,
                    maxHeight: SwitcherStageManagerLayout.previewHeight
                )
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: fittedSize.width, height: fittedSize.height)
            } else {
                ZStack {
                    shape
                        .fill(.ultraThinMaterial)
                    WindowCaptureSkeletonView(
                        style: .standard,
                        surface: .stageManager,
                        isOnSelectedBackground: false
                    )
                }
                .frame(width: maxLayerWidth, height: SwitcherStageManagerLayout.previewHeight)
            }
        }
        .overlay {
            if dimmingOpacity > 0 {
                Color.black.opacity(dimmingOpacity)
            }
        }
        .clipShape(shape)
        .overlay {
            shape
                .strokeBorder(.white.opacity(borderOpacity), lineWidth: borderWidth)
        }
    }

    /// スタック左下の代表アプリアイコンおよび右隣の「アプリ名 (枚数)」タイトルカプセル
    internal var bottomOverlayRow: some View {
        HStack(alignment: .bottom, spacing: SwitcherStageManagerLayout.overlayIconTitleSpacing) {
            StageManagerOverlayAppIconView(
                icon: icon,
                badgeLabel: badgeLabel
            )
            stackTitlePill
            Spacer(minLength: 0)
        }
        .padding(.bottom, 2)
    }

    /// スタック表示専用のタイトルカプセル（アプリ名が長い場合もウィンドウ枚数表記を欠けさせずに表示）
    private var stackTitlePill: some View {
        HStack(spacing: 4) {
            Text(section.representativeEntry.displayApplicationName(in: language))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(titleTruncationMode)

            Text("(\(section.windowCount))")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(isHovered ? 0.76 : 0.68))
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(.white.opacity(isHovered ? 0.34 : 0.18), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.24), radius: 3.5, x: 0, y: 1.5)
    }
}

/// ステージマネージャ型の 1 ウィンドウ分カード
/// 外枠背景を持たず、ウィンドウキャプチャ自体を共通消失点の 3D パースで表示し、単体時は左下角に正面向きのアプリアイコンを重ねて表示する
internal struct StageManagerWindowCardView: View {
    /// カード内で描画する対象レイヤー種別（全カードのタイトル・アイコンを全キャプチャより前面へ出す 2 レイヤー合成に使用）
    internal enum RenderLayer: Equatable, Sendable {
        /// キャプチャ層とアイコン・タイトル層の両方を描画する（単体プレビュー・テスト互換用）
        case all
        /// 3D パース付きウィンドウキャプチャ層のみを描画する（背面レイヤー）
        case captureOnly
        /// 正面向きアプリアイコンおよびタイトルカプセルのみを描画する（前面レイヤー）
        case overlayOnly
    }

    /// OS の「視差効果を減らす」アクセシビリティ設定
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 表示対象のウィンドウ検索結果
    let result: WindowSearchResult
    /// メモリ上のキャプチャサムネイル（未取得・取得不能時は nil）
    let thumbnail: NSImage?
    /// 所有アプリアイコン（単体カードの左下オーバーレイに使用、複数ウィンドウグループ内では nil）
    let icon: NSImage?
    /// 所有アプリの通知バッジ文字列（単体カードの左下オーバーレイアイコン右上に表示、不要時は nil）
    let badgeLabel: String?
    /// セクション内位置に応じた個別アイコン表示有無・余白・タイトル回避インセット定義
    let presentation: SwitcherStageManagerCardPresentation
    /// カード内サムネイルが使用可能な最大横幅（ポイント）
    let maxPreviewWidth: CGFloat
    /// 共通消失点 3D 射影変換に使用する位置アンカー
    let perspectiveAnchor: StageManagerCardPerspectiveAnchor
    /// 描画対象レイヤー（既定値は `.all`）
    let renderLayer: RenderLayer
    /// 現在選択状態として強調表示するか
    let isSelected: Bool
    /// マウスカーソルがカード上にあるかどうか（`@Observable` な ViewModel 側で管理）
    let isHovered: Bool
    /// 現在クローズ／終了処理を実行中かどうか
    let isClosing: Bool
    /// 検索ランチャーでアプリ名に一致文字があるためタイトル横へ併記するか
    let showsAppNameHighlight: Bool
    /// ウィンドウタイトルに適用する省略位置モード
    let titleTruncationMode: Text.TruncationMode
    /// 補助表示テキストに使用する解決済み言語
    let language: ResolvedAppLanguage
    /// ホバー状態変化時の通知コールバック
    let onHoverChanged: (Bool) -> Void

    /// ステージマネージャ型の個別ウィンドウカードを初期化する
    /// - Parameters:
    ///   - result: 表示対象のウィンドウ検索結果
    ///   - thumbnail: メモリ上のキャプチャサムネイル（未取得時は nil）
    ///   - icon: 所有アプリアイコン（単体カード時に表示、グループ内カード時は nil）
    ///   - badgeLabel: 所有アプリの通知バッジ文字列（表示不要時は nil）
    ///   - presentation: セクション内位置に応じた表示ロール（既定は単体カード）
    ///   - maxPreviewWidth: カード内サムネイルが使用可能な最大横幅（既定は標準パネル幅の単体カード幅）
    ///   - perspectiveAnchor: 共通消失点 3D 射影変換に使用する位置アンカー（既定は中央対称フォールバック）
    ///   - renderLayer: 描画対象レイヤー（既定は `.all`）
    ///   - isSelected: 現在選択状態として強調表示する場合は true
    ///   - isHovered: マウスカーソルがカード上にある場合は true
    ///   - isClosing: 現在クローズ／終了処理を実行中の場合は true
    ///   - showsAppNameHighlight: 検索ランチャーでアプリ名一致ハイライトを併記する場合は true
    ///   - titleTruncationMode: ウィンドウタイトルに適用する省略位置モード
    ///   - language: 補助表示テキストに使用する解決済み言語
    ///   - onHoverChanged: ホバー状態変化時の通知コールバック
    init(
        result: WindowSearchResult,
        thumbnail: NSImage?,
        icon: NSImage?,
        badgeLabel: String?,
        presentation: SwitcherStageManagerCardPresentation = .standalone,
        maxPreviewWidth: CGFloat = SwitcherStageManagerLayout.maxPreviewWidth(
            panelWidth: SwitcherPanelLayout.stageManagerPanelWidth,
            isMultiWindowGroup: false
        ),
        perspectiveAnchor: StageManagerCardPerspectiveAnchor = .centered,
        renderLayer: RenderLayer = .all,
        isSelected: Bool,
        isHovered: Bool,
        isClosing: Bool,
        showsAppNameHighlight: Bool,
        titleTruncationMode: Text.TruncationMode,
        language: ResolvedAppLanguage,
        onHoverChanged: @escaping (Bool) -> Void
    ) {
        self.result = result
        self.thumbnail = thumbnail
        self.icon = icon
        self.badgeLabel = badgeLabel
        self.presentation = presentation
        self.maxPreviewWidth = maxPreviewWidth
        self.perspectiveAnchor = perspectiveAnchor
        self.renderLayer = renderLayer
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isClosing = isClosing
        self.showsAppNameHighlight = showsAppNameHighlight
        self.titleTruncationMode = titleTruncationMode
        self.language = language
        self.onHoverChanged = onHoverChanged
    }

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
        let content = ZStack(alignment: .bottomLeading) {
            if renderLayer != .overlayOnly {
                // レイヤー 1: ウィンドウキャプチャ自体を共通消失点・左辺軸の 3D パースで描画（余計な外枠ボックスなし）
                perspectiveThumbnailLayer
                    .padding(.leading, presentation.thumbnailLeadingPadding)
                    .padding(.bottom, SwitcherStageManagerLayout.cardBottomOverhang)
            }

            if renderLayer != .captureOnly {
                // レイヤー 2: 単体時は左下アプリアイコン＋右隣タイトルカプセル、グループ内はタイトルカプセルのみ（末尾はグループ左下アイコンを回避）
                bottomOverlayRow
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: SwitcherStageManagerLayout.cardBodyHeight,
            maxHeight: SwitcherStageManagerLayout.cardBodyHeight,
            alignment: .bottomLeading
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isSelected)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)

        if renderLayer == .overlayOnly {
            content
        } else {
            content
                .onHover { hovering in
                    onHoverChanged(hovering)
                }
        }
    }

    /// 単体時は左下アプリアイコン＋右隣タイトルカプセル、グループ内はタイトルカプセルのみを表示する下部オーバーレイ行
    internal var bottomOverlayRow: some View {
        HStack(alignment: .bottom, spacing: SwitcherStageManagerLayout.overlayIconTitleSpacing) {
            if presentation.showsOverlayAppIcon {
                StageManagerOverlayAppIconView(
                    icon: icon,
                    badgeLabel: badgeLabel
                )
            }
            floatingTitlePill
                .padding(.leading, presentation.titlePillLeadingInset)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 2)
    }

    /// 共通消失点 3D パースおよび選択強調枠を適用したウィンドウキャプチャ本体
    private var perspectiveThumbnailLayer: some View {
        previewContent
            .scaleEffect(visualState.scale, anchor: .leading)
            .modifier(
                StageManagerSharedPerspectiveEffect(
                    anchorReference: .bottomY(perspectiveAnchor.baseThumbnailBottomY),
                    dynamicOffsetY: perspectiveAnchor.dynamicOffsetY,
                    viewportHeight: perspectiveAnchor.viewportHeight,
                    rotationDegrees: visualState.rotationDegrees,
                    rotationAxisOffsetX: 0
                )
            )
            .shadow(
                color: .black.opacity(isSelected ? 0.38 : 0.28),
                radius: visualState.shadowRadius,
                x: 2,
                y: visualState.shadowYOffset
            )
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// キャプチャサムネイル画像または未取得時の macOS ウィンドウ風スケルトンスクリーン本体
    @ViewBuilder
    internal var previewContent: some View {
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        if let thumbnail {
            let fittedSize = SwitcherStageManagerLayout.fittedThumbnailSize(
                imageSize: thumbnail.size,
                maxWidth: maxPreviewWidth,
                maxHeight: SwitcherStageManagerLayout.previewHeight
            )
            // 元画像比率と完全一致する実描画サイズへ角丸クリップ・枠線・クローズオーバーレイを適用し、縦長ウィンドウでも枠が右へはみ出さないようにする
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .frame(width: fittedSize.width, height: fittedSize.height)
                .overlay { closingOverlay }
                .clipShape(shape)
                .overlay { thumbnailBorderOverlay(shape: shape) }
        } else {
            ZStack {
                shape
                    .fill(.ultraThinMaterial)
                WindowCaptureSkeletonView(
                    style: .standard,
                    surface: .stageManager,
                    isOnSelectedBackground: isSelected
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: SwitcherStageManagerLayout.previewHeight)
            .overlay { closingOverlay }
            .clipShape(shape)
            .overlay { thumbnailBorderOverlay(shape: shape) }
        }
    }

    /// ウィンドウ終了処理中の半透明暗色オーバーレイおよびスピナー
    @ViewBuilder
    private var closingOverlay: some View {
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

    /// サムネイルの選択・ホバー状態に応じた縁取りオーバーレイ
    /// - Parameter shape: 角丸長方形シェイプ
    /// - Returns: 状態に応じたストロークオーバーレイ
    @ViewBuilder
    private func thumbnailBorderOverlay(shape: RoundedRectangle) -> some View {
        if isSelected {
            ZStack {
                shape
                    .strokeBorder(Color.accentColor, lineWidth: 2.2)
                shape
                    .strokeBorder(.white.opacity(0.55), lineWidth: 1)
                    .padding(1.75)
            }
        } else if isHovered {
            shape
                .strokeBorder(.white.opacity(0.45), lineWidth: 1.4)
        } else {
            shape
                .strokeBorder(.white.opacity(0.20), lineWidth: 0.75)
        }
    }

    /// 左下アプリアイコンの右隣（またはグループ内カード左下）に配置する背景透過でも視認しやすいコンパクトなタイトルカプセル
    private var floatingTitlePill: some View {
        HStack(spacing: 3.5) {
            if showsAppNameHighlight {
                Text(
                    SwitcherRowStyling.highlightedText(
                        result.entry.displayApplicationName(in: language),
                        ranges: result.matchedAppNameRanges,
                        fontSize: 10,
                        baseWeight: .semibold,
                        baseColor: .white.opacity(0.92),
                        highlightColor: isSelected ? .white : .accentColor
                    )
                )
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                Text("·")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
            }

            Text(
                SwitcherRowStyling.highlightedText(
                    result.entry.displayTitle(in: language),
                    ranges: result.matchedTitleRanges,
                    fontSize: 10,
                    baseWeight: isSelected ? .semibold : .medium,
                    baseColor: .white,
                    highlightColor: isSelected ? .white : .accentColor
                )
            )
            .lineLimit(1)
            .truncationMode(titleTruncationMode)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(
            Capsule(style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.92) : Color.black.opacity(0.68))
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(.white.opacity(isSelected ? 0.45 : 0.18), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.24), radius: 3.5, x: 0, y: 1.5)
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
