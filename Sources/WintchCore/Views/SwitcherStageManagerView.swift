import AppKit
import SwiftUI

/// 画面左端に薄い灰色のグラデーション背景の上でウィンドウキャプチャを 3D パース表示し、左下にアプリアイコンを重ねるステージマネージャ型ビュー
public struct SwitcherStageManagerView: View {
    /// 現在の外観モード（ライト／ダークに応じて背面グレーグラデーションの濃度を調整）
    @Environment(\.colorScheme) private var colorScheme

    /// OS の「視差効果を減らす」アクセシビリティ設定（有効時は複数ウィンドウグループ背面枠の 3D パース角度を控えめにする）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// コンテンツサイズ変化時にパネル側へリサイズを通知するコールバック
    private let onContentSizeChanged: ((CGSize) -> Void)?

    /// 最上部（上部余白を含む y == 0）へ確実に復帰するための固定スクロールアンカー ID
    private static let topScrollAnchorID = "__wintch_stage_manager_top_anchor__"

    /// パネル上端基準でスクロール領域の開始位置を計測するための座標空間名
    private static let panelCoordinateSpaceName = "__wintch_stage_manager_panel__"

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

    /// 現在の表示モードで適用中のステージマネージャ配置位置（左／右／上／下）
    internal var position: StageManagerPosition {
        viewModel.activeStageManagerPosition
    }

    /// アクティブディスプレイ幅に応じた縦配置（左・右）サイドパネルの横幅
    internal var panelWidth: CGFloat {
        SwitcherPanelLayout.stageManagerPanelWidth(
            availableScreenWidth: viewModel.availableScreenSize.width
        )
    }

    /// アクティブディスプレイ高さおよび上部ヘッダ有無に応じた縦配置スクロール領域の最大高さ
    internal var maxScrollHeight: CGFloat {
        SwitcherPanelLayout.maxStageManagerScrollHeight(
            availableScreenHeight: viewModel.availableScreenSize.height,
            hasSearchHeader: viewModel.mode == .launcher,
            hasPermissionBanner: showsScreenRecordingPermissionBanner
        )
    }

    /// アクティブディスプレイ幅に応じた横配置（上・下）スクロール／ドラムロール領域の最大横幅
    internal var maxHorizontalScrollWidth: CGFloat {
        SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(
            availableScreenWidth: viewModel.availableScreenSize.width
        )
    }

    /// 横配置（上・下）の検索ランチャーにおける検索バーおよび補助バナーの推奨横幅
    internal var horizontalSearchBarWidth: CGFloat {
        SwitcherPanelLayout.stageManagerHorizontalSearchBarWidth(
            availableScreenWidth: viewModel.availableScreenSize.width
        )
    }

    /// 縦配置時の左余白（左配置は 14pt、右配置は左へ溶けるフェード余白 30pt）
    private var verticalLeadingPadding: CGFloat {
        position.isTrailingAligned
            ? SwitcherStageManagerLayout.scrollTrailingPadding
            : SwitcherStageManagerLayout.scrollLeadingPadding
    }

    /// 縦配置時の右余白（左配置は右へ溶けるフェード余白 30pt、右配置は 14pt）
    private var verticalTrailingPadding: CGFloat {
        position.isTrailingAligned
            ? SwitcherStageManagerLayout.scrollLeadingPadding
            : SwitcherStageManagerLayout.scrollTrailingPadding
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
        let maxViewportExtent = position.isHorizontal ? maxHorizontalScrollWidth : maxScrollHeight
        return SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: viewModel.displayedResults,
            selectedIndex: viewModel.selectedIndex,
            isGrouped: isGrouped,
            maxViewportHeight: maxViewportExtent,
            position: position
        )
    }

    /// 表示対象のウィンドウセクション配列
    internal var sections: [SwitcherStageManagerSection] {
        if usesDrumRollLayout {
            return drumRollLayout.sections
        }
        return SwitcherStageManagerLayout.buildSections(
            windowResults: viewModel.displayedResults,
            windowGroups: isGrouped ? viewModel.displayedGroups : nil
        )
    }

    /// ビューの本体構築（配置位置の画面端から内側方向へ滑らかに溶ける薄い灰色のグラデーション背景の上にカードや検索欄を浮かせる）
    public var body: some View {
        Group {
            if position.isHorizontal {
                horizontalBodyContent
            } else {
                verticalBodyContent
            }
        }
        .coordinateSpace(name: Self.panelCoordinateSpaceName)
        .background(
            GeometryReader { proxy in
                let roundedSize = CGSize(
                    width: proxy.size.width.rounded(),
                    height: proxy.size.height.rounded()
                )
                Color.clear
                    .onChange(of: roundedSize, initial: true) { _, newSize in
                        if viewModel.mode == .launcher {
                            viewModel.updateStageManagerLauncherPanelHeight(newSize.height)
                            viewModel.updateStageManagerLauncherPanelWidth(newSize.width)
                        }
                        onContentSizeChanged?(newSize)
                    }
            }
        )
    }

    /// 縦配置（左・右）用の本体コンテナ
    private var verticalBodyContent: some View {
        let resolvedDrumRollLayout: SwitcherStageManagerDrumRollLayout? =
            (usesDrumRollLayout && viewModel.emptyState == nil) ? drumRollLayout : nil
        return VStack(spacing: 8) {
            if viewModel.mode == .launcher {
                searchHeaderView
                    .padding(.leading, verticalLeadingPadding)
                    .padding(.trailing, verticalTrailingPadding)
                    .padding(.top, 12)
            }

            if showsScreenRecordingPermissionBanner {
                permissionBannerView
                    .padding(.leading, verticalLeadingPadding)
                    .padding(.trailing, verticalTrailingPadding)
                    .padding(.top, viewModel.mode == .launcher ? 0 : 12)
                    .zIndex(1)
            }

            if let emptyState = viewModel.emptyState {
                emptyResultView(for: emptyState)
                    .padding(.leading, verticalLeadingPadding)
                    .padding(.trailing, verticalTrailingPadding)
                    .padding(.bottom, 16)
            } else if let resolvedDrumRollLayout {
                drumRollStageView(layout: resolvedDrumRollLayout)
            } else {
                stageScrollView
            }
        }
        .frame(width: panelWidth)
        .background {
            let geometry = backdropGeometry(for: resolvedDrumRollLayout)
            stageBackdropGradient
                .padding(.top, geometry.topInset)
                .padding(.bottom, geometry.bottomInset)
                .animation(
                    shouldAnimateBackdropTransition
                        ? .easeOut(duration: SwitcherStageManagerLayout.drumRollSlideDuration)
                        : nil,
                    value: geometry
                )
        }
    }

    /// 横配置（上・下）用の本体コンテナ
    /// 上配置は「上端密着カード列 → 下側検索バー＆起動候補縦リスト」、下配置は「上側起動候補縦リスト＆検索バー → 下端密着カード列」で画面端へ常にカード列を密着させる
    /// 背面グラデーションはカード帯のみへ適用し、検索バーやアプリ起動候補の開閉時に背景が引き伸ばされてガタつくのを防ぐ
    private var horizontalBodyContent: some View {
        let resolvedDrumRollLayout: SwitcherStageManagerDrumRollLayout? =
            (usesDrumRollLayout && viewModel.emptyState == nil) ? drumRollLayout : nil
        let hasWindowBand = viewModel.emptyState == nil && (resolvedDrumRollLayout != nil || !sections.isEmpty)
        return VStack(spacing: 8) {
            if position == .bottom {
                horizontalAuxiliaryControls(hasWindowBand: hasWindowBand)
            }

            if hasWindowBand {
                Group {
                    if let resolvedDrumRollLayout {
                        horizontalDrumRollStageView(layout: resolvedDrumRollLayout)
                    } else {
                        horizontalStageScrollView
                    }
                }
                .background {
                    let geometry = backdropGeometry(for: resolvedDrumRollLayout)
                    stageBackdropGradient
                        .padding(.leading, geometry.topInset)
                        .padding(.trailing, geometry.bottomInset)
                        .animation(
                            shouldAnimateBackdropTransition
                                ? .easeOut(duration: SwitcherStageManagerLayout.drumRollSlideDuration)
                                : nil,
                            value: geometry
                        )
                }
            }

            if position == .top {
                horizontalAuxiliaryControls(hasWindowBand: hasWindowBand)
            }
        }
    }

    /// 横配置（上・下）でカード列の反対側（画面内側）へ配置する検索バー・権限バナー・アプリ起動候補縦リスト・空状態案内群
    /// - Parameter hasWindowBand: 画面端側に 3D ウィンドウカード帯を表示しているかどうか
    @ViewBuilder
    private func horizontalAuxiliaryControls(hasWindowBand: Bool) -> some View {
        let showsLauncherArea = viewModel.mode == .launcher
        if showsLauncherArea || showsScreenRecordingPermissionBanner {
            VStack(spacing: 8) {
                if position == .bottom {
                    if let emptyState = viewModel.emptyState {
                        emptyResultView(for: emptyState)
                    } else if viewModel.isShowingLaunchCandidates {
                        horizontalAppLaunchListView
                    }
                    if showsLauncherArea {
                        searchHeaderView
                    }
                    if showsScreenRecordingPermissionBanner {
                        permissionBannerView
                    }
                } else {
                    if showsScreenRecordingPermissionBanner {
                        permissionBannerView
                    }
                    if showsLauncherArea {
                        searchHeaderView
                    }
                    if let emptyState = viewModel.emptyState {
                        emptyResultView(for: emptyState)
                    } else if viewModel.isShowingLaunchCandidates {
                        horizontalAppLaunchListView
                    }
                }
            }
            .frame(width: horizontalSearchBarWidth)
            .padding(.top, position == .bottom ? 10 : (hasWindowBand ? 0 : 12))
            .padding(.bottom, position == .top ? 10 : (hasWindowBand ? 0 : 12))
            .padding(.horizontal, SwitcherStageManagerLayout.scrollVerticalPadding)
            .zIndex(1)
        }
    }

    /// 上・下配置の検索ランチャーで検索バー直下（下配置時は直上）に独立表示する「アプリを起動」縦リストビュー
    /// 横スクロール列から分離して縦リストで表示し、レガシースクロールバーを廃した極細半透明オーバーレイインジケーターと
    /// AppKit `NSScrollView` 直接スクロール追従により、`Option + Tab` や矢印キー移動でも確実に追従する
    private var horizontalAppLaunchListView: some View {
        let appResults = viewModel.displayedAppResults
        let maxListHeight = SwitcherStageManagerLayout.maxHorizontalAppLaunchListHeight(
            availableScreenHeight: viewModel.availableScreenSize.height
        )
        let contentHeight = SwitcherStageManagerLayout.horizontalAppLaunchListContentHeight(
            appCount: appResults.count
        )
        let needsVerticalScroll = contentHeight > maxListHeight + 0.5
        let indicatorTrackInset: CGFloat = 4
        let indicatorTrackLength = max(maxListHeight - indicatorTrackInset * 2, 0)
        let indicatorMetrics: SwitcherStageManagerOverlayScrollIndicatorMetrics? = needsVerticalScroll
            ? SwitcherStageManagerLayout.overlayScrollIndicatorMetrics(
                scrollOrigin: viewModel.stageManagerHorizontalAppLaunchScrollOriginY,
                viewportExtent: maxListHeight,
                contentExtent: contentHeight,
                trackLength: indicatorTrackLength
            )
            : nil

        return VStack(alignment: .leading, spacing: 6) {
            appLaunchSectionHeader(title: viewModel.launchSectionHeaderTitle)

            Group {
                if needsVerticalScroll {
                    ScrollView(.vertical, showsIndicators: false) {
                        horizontalAppLaunchRows(
                            appResults: appResults,
                            trailingInsetForIndicator: 8
                        )
                        .background(
                            StageManagerScrollOffsetObserverView(
                                scrollRequest: viewModel.stageManagerHorizontalAppLaunchScrollRequest,
                                onScrollOriginChanged: { origin in
                                    viewModel.updateStageManagerHorizontalAppLaunchScrollOriginY(origin.y)
                                }
                            )
                        )
                    }
                    .frame(height: maxListHeight)
                    .clipped()
                    .mask {
                        launcherViewportMask(
                            viewportHeight: maxListHeight,
                            isScrollable: true
                        )
                    }
                    .overlay(alignment: .topTrailing) {
                        if let indicatorMetrics {
                            Capsule(style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.34 : 0.24))
                                .frame(
                                    width: SwitcherStageManagerLayout.overlayScrollIndicatorWidth,
                                    height: indicatorMetrics.thumbLength
                                )
                                .offset(y: indicatorTrackInset + indicatorMetrics.thumbOffset)
                                .padding(.trailing, 1.5)
                                .allowsHitTesting(false)
                        }
                    }
                } else {
                    horizontalAppLaunchRows(
                        appResults: appResults,
                        trailingInsetForIndicator: 0
                    )
                }
            }
            .onAppear {
                viewModel.updateStageManagerHorizontalAppLaunchScrollOriginY(0)
                requestHorizontalAppLaunchScroll(
                    forSelectedIndex: viewModel.selectedIndex,
                    viewportHeight: maxListHeight,
                    contentHeight: contentHeight,
                    animated: false
                )
            }
            .onChange(of: viewModel.selectedIndex) { _, newIndex in
                requestHorizontalAppLaunchScroll(
                    forSelectedIndex: newIndex,
                    viewportHeight: maxListHeight,
                    contentHeight: contentHeight,
                    animated: true
                )
            }
            .onChange(of: viewModel.searchQuery) { _, _ in
                viewModel.updateStageManagerHorizontalAppLaunchScrollOriginY(0)
                requestHorizontalAppLaunchScroll(
                    forSelectedIndex: viewModel.selectedIndex,
                    viewportHeight: maxListHeight,
                    contentHeight: contentHeight,
                    animated: false,
                    forceResetToTopIfUnselected: true
                )
            }
            .onChange(of: appResults.count) { _, _ in
                requestHorizontalAppLaunchScroll(
                    forSelectedIndex: viewModel.selectedIndex,
                    viewportHeight: maxListHeight,
                    contentHeight: contentHeight,
                    animated: false
                )
            }
        }
        .padding(8)
        .background(floatingGlassSurface(cornerRadius: 10))
    }

    /// 上・下配置の検索ランチャー内「アプリを起動」縦リストの行一覧を構築する
    /// - Parameters:
    ///   - appResults: 表示対象のアプリ起動候補一覧
    ///   - trailingInsetForIndicator: 右端オーバーレイインジケーターと重ならないよう確保する右余白（ポイント）
    /// - Returns: 縦並びの起動候補行スタック
    private func horizontalAppLaunchRows(
        appResults: [AppSearchResult],
        trailingInsetForIndicator: CGFloat
    ) -> some View {
        VStack(spacing: SwitcherStageManagerLayout.horizontalAppLaunchRowSpacing) {
            ForEach(Array(appResults.enumerated()), id: \.element.id) { appOffset, appResult in
                let unifiedIndex = viewModel.displayedResults.count + appOffset
                StageManagerAppLaunchRowView(
                    result: appResult,
                    icon: viewModel.icon(forAppURL: appResult.app.bundleURL),
                    badgeLabel: viewModel.badgeLabel(for: appResult.app),
                    isSelected: unifiedIndex == viewModel.selectedIndex,
                    launchBadgeTitle: viewModel.strings.launcherLaunchBadge,
                    fixedHeight: SwitcherStageManagerLayout.horizontalAppLaunchRowHeight
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.selectAndActivate(at: unifiedIndex)
                }
            }
        }
        .padding(.trailing, trailingInsetForIndicator)
    }

    /// 独立した「アプリを起動」縦リストに対し、選択中候補が確実に可視領域へ収まる AppKit スクロール要求を発行する
    /// - Parameters:
    ///   - selectedIndex: 現在の統一選択インデックス
    ///   - viewportHeight: 縦リストの可視高さ（ポイント）
    ///   - contentHeight: 縦リスト全体のコンテンツ高さ（ポイント）
    ///   - animated: 滑らかなアニメーション付きでスクロールする場合は true
    ///   - forceResetToTopIfUnselected: アプリ起動候補以外が選択中のとき先頭（0）へ戻す場合は true
    private func requestHorizontalAppLaunchScroll(
        forSelectedIndex selectedIndex: Int,
        viewportHeight: CGFloat,
        contentHeight: CGFloat,
        animated: Bool,
        forceResetToTopIfUnselected: Bool = false
    ) {
        guard contentHeight > viewportHeight + 0.5 else { return }
        let appIndex = selectedIndex - viewModel.displayedResults.count
        let targetOffsetY: CGFloat
        if viewModel.displayedAppResults.indices.contains(appIndex) {
            let rowPitch = SwitcherStageManagerLayout.horizontalAppLaunchRowHeight
                + SwitcherStageManagerLayout.horizontalAppLaunchRowSpacing
            let itemMinY = CGFloat(appIndex) * rowPitch
            let currentOffset = max(-viewModel.stageManagerHorizontalAppLaunchScrollOriginY, 0)
            targetOffsetY = SwitcherStageManagerLayout.verticalScrollTargetOffsetY(
                itemMinY: itemMinY,
                itemHeight: SwitcherStageManagerLayout.horizontalAppLaunchRowHeight,
                currentOffsetY: currentOffset,
                viewportHeight: viewportHeight,
                contentHeight: contentHeight,
                edgeMargin: 6
            )
        } else if forceResetToTopIfUnselected {
            targetOffsetY = 0
        } else {
            return
        }

        viewModel.requestStageManagerHorizontalAppLaunchScroll(
            offsetFromStart: targetOffsetY,
            animated: animated
        )
    }

    /// デスクトップの視認性確保のため、画面端から内側方向および交差軸の両端へ向かって滑らかに透明へ溶ける薄い灰色のグラデーション背景
    private var stageBackdropGradient: some View {
        let baseWhite: Double = colorScheme == .dark ? 0.24 : 0.48
        let leadingOpacity: Double = colorScheme == .dark ? 0.50 : 0.36
        let midOpacity: Double = colorScheme == .dark ? 0.34 : 0.24
        let trailingOpacity: Double = colorScheme == .dark ? 0.12 : 0.08

        let gradientPoints: (start: UnitPoint, end: UnitPoint) = switch position {
        case .left: (.leading, .trailing)
        case .right: (.trailing, .leading)
        case .top: (.top, .bottom)
        case .bottom: (.bottom, .top)
        }
        let maskPoints: (start: UnitPoint, end: UnitPoint) = position.isHorizontal
            ? (.leading, .trailing)
            : (.top, .bottom)

        return LinearGradient(
            stops: [
                .init(color: Color(white: baseWhite, opacity: leadingOpacity), location: 0.0),
                .init(color: Color(white: baseWhite, opacity: midOpacity), location: 0.58),
                .init(color: Color(white: baseWhite, opacity: trailingOpacity), location: 0.84),
                .init(color: Color(white: baseWhite, opacity: 0.0), location: 1.0)
            ],
            startPoint: gradientPoints.start,
            endPoint: gradientPoints.end
        )
        .mask {
            // 進行方向の両端も柔らかくフェードさせ、四角い境界線が出ないようにする
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.94),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: maskPoints.start,
                endPoint: maskPoints.end
            )
        }
        // 二重グラデーションマスクの合成結果を GPU（Metal）テクスチャへ事前合成してフレームごとの負荷を抑える
        .drawingGroup()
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

    /// 通常スイッチャーのドラムロールビューポートに表示するスポットライト横帯ジオメトリ（候補 0 件・非ドラムロール時は nil）
    internal var drumRollSpotlightGeometry: SwitcherStageManagerSpotlightGeometry? {
        guard usesDrumRollLayout else { return nil }
        return SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: drumRollLayout)
    }

    /// 現在の表示モード・候補構成に応じた背面薄い灰色グラデーションの描画範囲（上下インセット）
    /// 通常スイッチャーのドラムロール表示時はカード列の上下端＋均等余白へフィットさせ、ランチャー・空状態時はパネル全面とする
    internal var backdropGeometry: SwitcherStageManagerBackdropGeometry {
        backdropGeometry(
            for: (usesDrumRollLayout && viewModel.emptyState == nil) ? drumRollLayout : nil
        )
    }

    /// 計算済みのドラムロールレイアウトから背面薄い灰色グラデーションの描画範囲を算出する
    /// - Parameter resolvedDrumRollLayout: 1 回の body 評価内で事前算出したドラムロールレイアウト（非ドラムロール・空状態時は nil）
    /// - Returns: 背面グラデーションの上下／左右インセット
    private func backdropGeometry(
        for resolvedDrumRollLayout: SwitcherStageManagerDrumRollLayout?
    ) -> SwitcherStageManagerBackdropGeometry {
        guard let resolvedDrumRollLayout else {
            return .full()
        }
        return SwitcherStageManagerLayout.drumRollBackdropGeometry(
            for: resolvedDrumRollLayout,
            hasPermissionBanner: position.isVertical && showsScreenRecordingPermissionBanner
        )
    }

    /// 背面グラデーションの上下インセット変化へドラムロール同期アニメーションを適用すべきかどうか
    /// 初回表示・モード切替時は即時反映とし、候補移動に伴うグループ高さ変化時のみ滑らかに追従させる
    internal var shouldAnimateBackdropTransition: Bool {
        usesDrumRollLayout
            && viewModel.emptyState == nil
            && viewModel.selectionStepSequence > 0
    }

    /// 検索ランチャーのスクロールコンテンツ座標系におけるスポットライト横帯ジオメトリを返す（空状態・アプリ起動候補選択時は nil）
    /// - Parameters:
    ///   - sections: 表示対象のウィンドウセクション配列
    ///   - layoutMetrics: 事前計算済みのコンテンツレイアウト座標（省略時は内部で算出）
    /// - Returns: ウィンドウ候補選択時は横帯ジオメトリ、非表示条件時は nil
    internal func launcherSpotlightGeometry(
        for sections: [SwitcherStageManagerSection],
        layoutMetrics: SwitcherStageManagerContentLayoutMetrics? = nil
    ) -> SwitcherStageManagerSpotlightGeometry? {
        guard viewModel.mode == .launcher, viewModel.emptyState == nil else {
            return nil
        }
        return SwitcherStageManagerLayout.launcherSpotlightGeometry(
            sections: sections,
            selectedIndex: viewModel.selectedIndex,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            layoutMetrics: layoutMetrics,
            position: position
        )
    }

    /// ドラムロール描画へ適用する現在の退場・登場フェード遷移モデル（OS の「視差効果を減らす」設定にかかわらず適用する）
    internal var activeDrumRollTransition: SwitcherStageManagerDrumRollTransition? {
        viewModel.drumRollTransition
    }

    /// ドラムロール描画へ適用する現在の垂直スライドオフセット（OS の「視差効果を減らす」設定にかかわらず適用する）
    internal var activeDrumRollSlideOffsetY: CGFloat {
        viewModel.drumRollSlideOffsetY
    }

    /// 通常スイッチャー用の選択カード中央固定・無限ループ（ドラムロール）ビュー
    /// マウスホイールによる手動スクロールを無効化し、キー移動時にキャプチャ列全体の上下スライドと対称ソフトフェード・奥行き縮小ロールを行う
    /// - Parameter layout: 現在の表示状態から 1 回のみ算出されたドラムロールレイアウト
    private func drumRollStageView(layout: SwitcherStageManagerDrumRollLayout) -> some View {
        let fadeGeometry = SwitcherStageManagerLayout.drumRollFadeGeometry(for: layout)
        let activeTransition = activeDrumRollTransition
        let currentSlideOffset = activeDrumRollSlideOffsetY
        let startSlideOffset = viewModel.drumRollSlideStartOffsetY
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: layout.sections, position: position)
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: layout.viewportHeight,
            contentOriginY: layout.contentTopOffsetY,
            dynamicOffsetY: currentSlideOffset,
            layoutMetrics: layoutMetrics,
            position: position
        )

        return Color.clear
            .frame(width: panelWidth, height: layout.viewportHeight)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // 最背面スポットライト層: 選択カード中心（ビューポート縦中央）へ固定配置し、キー移動時はカード列が中へ滑り込む
                    if let spotlight = SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: layout) {
                        StageManagerSpotlightHighlightView(height: spotlight.height, position: position)
                            .frame(
                                width: panelWidth,
                                height: spotlight.height,
                                alignment: position.isTrailingAligned ? .trailing : .leading
                            )
                            .offset(y: spotlight.topY)
                            .allowsHitTesting(false)
                    }

                    // 背面レイヤー: すべてのグループ背面枠および 3D パース付きウィンドウキャプチャ
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly,
                                drumRollTransition: activeTransition,
                                drumRollFadeGeometry: fadeGeometry,
                                drumRollStartSlideOffset: startSlideOffset
                            )
                            .zIndex(
                                SwitcherStageManagerLayout.captureSectionZIndex(
                                    containsSelected: section.containsSelectedIndex(viewModel.selectedIndex)
                                )
                            )
                        }
                    }
                    .padding(.leading, verticalLeadingPadding)
                    .padding(.trailing, verticalTrailingPadding)
                    .frame(width: panelWidth, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: layout.contentTopOffsetY + currentSlideOffset)

                    // 中間独立合成レイヤー: 退場カードおよび個別半透明フェードイン中の登場カードを
                    // 単一合成グループ（.compositingGroup()）で描画し、自身のサムネイルとタイトル間の二重透けを解消しつつ
                    // 他カードの 3D キャプチャより前面・他カードのタイトルより背面に配置する
                    if let activeTransition, let exitingCard = activeTransition.exitingCard {
                        let exitingAnchor = StageManagerCardPerspectiveAnchor(
                            viewportHeight: layout.viewportHeight,
                            baseThumbnailBottomY: activeTransition.exitingCardTargetY + SwitcherStageManagerLayout.previewHeight,
                            dynamicOffsetY: currentSlideOffset
                        )
                        let exitingEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                            role: .exiting,
                            usesOpacityFade: activeTransition.usesExitingOpacity,
                            scaleIntensity: 1.0
                        )
                        compositeDrumRollTransitionCardView(
                            item: exitingCard,
                            presentation: activeTransition.exitingCardPresentation,
                            perspectiveAnchor: exitingAnchor,
                            edgeEffect: exitingEffect,
                            isSelected: false
                        )
                        .offset(y: activeTransition.exitingCardTargetY + currentSlideOffset)
                        .allowsHitTesting(false)
                        .id("stage-drumroll-exiting-\(viewModel.drumRollSlideToken)-\(exitingCard.id)")
                    }

                    if let activeTransition,
                       activeTransition.usesCompositeEnteringCard,
                       let enteringCard = activeTransition.enteringCard {
                        let enteringAnchor = StageManagerCardPerspectiveAnchor(
                            viewportHeight: layout.viewportHeight,
                            baseThumbnailBottomY: activeTransition.enteringCardTargetY + SwitcherStageManagerLayout.previewHeight,
                            dynamicOffsetY: currentSlideOffset
                        )
                        let enteringEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                            role: .entering,
                            usesOpacityFade: activeTransition.usesEnteringOpacity,
                            scaleIntensity: 1.0
                        )
                        compositeDrumRollTransitionCardView(
                            item: enteringCard,
                            presentation: activeTransition.enteringCardPresentation,
                            perspectiveAnchor: enteringAnchor,
                            edgeEffect: enteringEffect,
                            isSelected: enteringCard.index == viewModel.selectedIndex
                        )
                        .offset(y: activeTransition.enteringCardTargetY + currentSlideOffset)
                        .allowsHitTesting(false)
                        .id("stage-drumroll-entering-\(viewModel.drumRollSlideToken)-\(enteringCard.id)")
                    }

                    // 前面レイヤー: すべての正面向きアプリアイコンおよびウィンドウタイトル（上下カードの 3D キャプチャより必ず前面に描画）
                    VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .overlayOnly,
                                drumRollTransition: activeTransition,
                                drumRollFadeGeometry: fadeGeometry,
                                drumRollStartSlideOffset: startSlideOffset
                            )
                        }
                    }
                    .padding(.leading, verticalLeadingPadding)
                    .padding(.trailing, verticalTrailingPadding)
                    .frame(width: panelWidth, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: layout.contentTopOffsetY + currentSlideOffset)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .mask {
                drumRollViewportMask(for: fadeGeometry)
            }
            .onAppear {
                if viewModel.selectionStepSequence == 0 {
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

    /// 通常スイッチャー用（上・下配置）の選択カード水平中央固定・無限ループ（横向きドラムロール）ビュー
    /// - Parameter layout: 現在の表示状態から 1 回のみ算出されたドラムロールレイアウト
    private func horizontalDrumRollStageView(layout: SwitcherStageManagerDrumRollLayout) -> some View {
        let fadeGeometry = SwitcherStageManagerLayout.drumRollFadeGeometry(for: layout)
        let activeTransition = activeDrumRollTransition
        let currentSlideOffset = activeDrumRollSlideOffsetY
        let startSlideOffset = viewModel.drumRollSlideStartOffsetY
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: layout.sections, position: position)
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: layout.viewportHeight,
            contentOriginY: layout.contentTopOffsetY,
            dynamicOffsetY: currentSlideOffset,
            layoutMetrics: layoutMetrics,
            position: position
        )
        let bandHeight = SwitcherStageManagerLayout.horizontalStageBandHeight
        let bandTopPadding = position == .top
            ? SwitcherStageManagerLayout.scrollLeadingPadding
            : SwitcherStageManagerLayout.scrollTrailingPadding
        let bandBottomPadding = position == .top
            ? SwitcherStageManagerLayout.scrollTrailingPadding
            : SwitcherStageManagerLayout.scrollLeadingPadding
        let verticalStackAlignment: VerticalAlignment = position == .top ? .top : .bottom
        let frameAlignment: Alignment = position == .top ? .topLeading : .bottomLeading

        return Color.clear
            .frame(width: layout.viewportHeight, height: bandHeight)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // 最背面スポットライト層: 選択カード中心（ビューポート水平中央）へ横向きアクセントバーを固定配置する
                    if let spotlight = SwitcherStageManagerLayout.drumRollSpotlightGeometry(for: layout) {
                        StageManagerSpotlightHighlightView(height: spotlight.height, position: position)
                            .frame(
                                width: spotlight.height,
                                height: bandHeight,
                                alignment: position == .top ? .top : .bottom
                            )
                            .offset(x: spotlight.topY)
                            .allowsHitTesting(false)
                    }

                    // 背面レイヤー: すべてのグループ背面枠および X 軸 3D パース付きウィンドウキャプチャ
                    HStack(alignment: verticalStackAlignment, spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly,
                                drumRollTransition: activeTransition,
                                drumRollFadeGeometry: fadeGeometry,
                                drumRollStartSlideOffset: startSlideOffset
                            )
                            .zIndex(
                                SwitcherStageManagerLayout.captureSectionZIndex(
                                    containsSelected: section.containsSelectedIndex(viewModel.selectedIndex)
                                )
                            )
                        }
                    }
                    .padding(.top, bandTopPadding)
                    .padding(.bottom, bandBottomPadding)
                    .frame(height: bandHeight, alignment: frameAlignment)
                    .fixedSize(horizontal: true, vertical: false)
                    .offset(x: layout.contentTopOffsetY + currentSlideOffset)

                    // 中間独立合成レイヤー: 退場カードおよび個別半透明フェードイン中の登場カード
                    if let activeTransition, let exitingCard = activeTransition.exitingCard {
                        let exitingAnchor = StageManagerCardPerspectiveAnchor(
                            viewportHeight: layout.viewportHeight,
                            baseThumbnailBottomY: activeTransition.exitingCardTargetY + SwitcherStageManagerLayout.horizontalCardBodyWidth / 2.0,
                            dynamicOffsetY: currentSlideOffset
                        )
                        let exitingEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                            role: .exiting,
                            usesOpacityFade: activeTransition.usesExitingOpacity,
                            scaleIntensity: 1.0
                        )
                        compositeHorizontalDrumRollTransitionCardView(
                            item: exitingCard,
                            presentation: activeTransition.exitingCardPresentation,
                            perspectiveAnchor: exitingAnchor,
                            edgeEffect: exitingEffect,
                            isSelected: false,
                            bandTopPadding: bandTopPadding,
                            bandBottomPadding: bandBottomPadding
                        )
                        .offset(x: activeTransition.exitingCardTargetY + currentSlideOffset)
                        .allowsHitTesting(false)
                        .id("stage-hdrumroll-exiting-\(viewModel.drumRollSlideToken)-\(exitingCard.id)")
                    }

                    if let activeTransition,
                       activeTransition.usesCompositeEnteringCard,
                       let enteringCard = activeTransition.enteringCard {
                        let enteringAnchor = StageManagerCardPerspectiveAnchor(
                            viewportHeight: layout.viewportHeight,
                            baseThumbnailBottomY: activeTransition.enteringCardTargetY + SwitcherStageManagerLayout.horizontalCardBodyWidth / 2.0,
                            dynamicOffsetY: currentSlideOffset
                        )
                        let enteringEffect = SwitcherStageManagerDrumRollCardEdgeEffect(
                            role: .entering,
                            usesOpacityFade: activeTransition.usesEnteringOpacity,
                            scaleIntensity: 1.0
                        )
                        compositeHorizontalDrumRollTransitionCardView(
                            item: enteringCard,
                            presentation: activeTransition.enteringCardPresentation,
                            perspectiveAnchor: enteringAnchor,
                            edgeEffect: enteringEffect,
                            isSelected: enteringCard.index == viewModel.selectedIndex,
                            bandTopPadding: bandTopPadding,
                            bandBottomPadding: bandBottomPadding
                        )
                        .offset(x: activeTransition.enteringCardTargetY + currentSlideOffset)
                        .allowsHitTesting(false)
                        .id("stage-hdrumroll-entering-\(viewModel.drumRollSlideToken)-\(enteringCard.id)")
                    }

                    // 前面レイヤー: すべての正面向きアプリアイコンおよびウィンドウタイトル
                    HStack(alignment: verticalStackAlignment, spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(layout.sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .overlayOnly,
                                drumRollTransition: activeTransition,
                                drumRollFadeGeometry: fadeGeometry,
                                drumRollStartSlideOffset: startSlideOffset
                            )
                        }
                    }
                    .padding(.top, bandTopPadding)
                    .padding(.bottom, bandBottomPadding)
                    .frame(height: bandHeight, alignment: frameAlignment)
                    .fixedSize(horizontal: true, vertical: false)
                    .offset(x: layout.contentTopOffsetY + currentSlideOffset)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .clipped()
            .mask {
                drumRollViewportMask(for: fadeGeometry)
            }
            .onAppear {
                if viewModel.selectionStepSequence == 0 {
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

    /// 横向きドラムロール移動中の退場・登場カードを単一合成グループで描画するビュー
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - presentation: 適用するカード表示ロール
    ///   - perspectiveAnchor: 共通消失点 3D 射影アンカー
    ///   - edgeEffect: 端遷移エフェクト
    ///   - isSelected: 選択状態かどうか
    ///   - bandTopPadding: カード帯の上余白
    ///   - bandBottomPadding: カード帯の下余白
    /// - Returns: 垂直位置を通常カードと一致させた独立合成カードビュー
    private func compositeHorizontalDrumRollTransitionCardView(
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect,
        isSelected: Bool,
        bandTopPadding: CGFloat,
        bandBottomPadding: CGFloat
    ) -> some View {
        let edgeGroupAlignInset = SwitcherStageManagerLayout.groupInnerPadding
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
                isMultiWindowGroup: !presentation.showsOverlayAppIcon,
                position: position
            ),
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: .all,
            position: position,
            isSelected: isSelected,
            isHovered: false,
            isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
            showsAppNameHighlight: false,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { _ in }
        )
        .compositingGroup()
        .modifier(
            StageManagerDrumRollEdgeTransitionModifier(
                progress: viewModel.drumRollTransitionProgress,
                effect: edgeEffect,
                reduceMotion: reduceMotion,
                position: position
            )
        )
        .padding(.top, bandTopPadding + (position == .top ? edgeGroupAlignInset : 0))
        .padding(.bottom, bandBottomPadding + (position == .bottom ? edgeGroupAlignInset : 0))
        .frame(
            width: SwitcherStageManagerLayout.horizontalCardBodyWidth,
            height: SwitcherStageManagerLayout.horizontalStageBandHeight,
            alignment: position == .top ? .topLeading : .bottomLeading
        )
    }

    /// ドラムロール移動中の退場カード・個別登場カードを単一合成グループ（`.compositingGroup()`）として描画するビュー
    /// 自身の 3D キャプチャと正面向きアイコン・タイトルを不透明のまま先に合成してから対称フェードと左辺アンカー縮小を適用し、半透明時の二重透けを防ぐ
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - presentation: 適用するカード表示ロール（個別アイコン有無・サムネイル左余白）
    ///   - perspectiveAnchor: 移動位置に追従する共通消失点 3D 射影アンカー
    ///   - edgeEffect: 適用する端遷移ロール・不透明度フェード有無・縮小強度
    ///   - isSelected: 選択状態として強調表示するかどうか
    /// - Returns: 水平位置を通常カードと完全一致させた独立合成カードビュー
    private func compositeDrumRollTransitionCardView(
        item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect,
        isSelected: Bool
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
                isMultiWindowGroup: !presentation.showsOverlayAppIcon,
                position: position
            ),
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: .all,
            position: position,
            isSelected: isSelected,
            isHovered: false,
            isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
            showsAppNameHighlight: false,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { _ in }
        )
        .compositingGroup()
        .modifier(
            StageManagerDrumRollEdgeTransitionModifier(
                progress: viewModel.drumRollTransitionProgress,
                effect: edgeEffect,
                reduceMotion: reduceMotion,
                position: position
            )
        )
        .padding(.leading, verticalLeadingPadding + extraGroupInset)
        .padding(.trailing, verticalTrailingPadding + extraGroupInset)
        .frame(width: panelWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// ドラムロール領域のカード列両端（またはビューポート両端）へ滑らかな S 字カーブの対称ソフトフェードを適用するマスク
    /// - Parameter fadeGeometry: 計算済みのソフトフェード帯ジオメトリ
    /// - Returns: クリップ用マスクビュー
    @ViewBuilder
    private func drumRollViewportMask(
        for fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry
    ) -> some View {
        let stops = SwitcherStageManagerLayout.drumRollMaskStops(for: fadeGeometry)
        if !stops.isEmpty {
            LinearGradient(
                stops: stops.map { stop in
                    Gradient.Stop(color: .black.opacity(stop.opacity), location: stop.location)
                },
                startPoint: position.isHorizontal ? .leading : .top,
                endPoint: position.isHorizontal ? .trailing : .bottom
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

    /// 指定された選択ステップシーケンスでドラムロールのスライドおよびフェードアニメーションを実行すべきか判定する
    /// OS の「視差効果を減らす」設定が ON の環境でも候補切替の移動方向を直感的に追えるよう、常時スムーズに実行する
    /// - Parameter newSequence: `SwitcherViewModel.selectionStepSequence` の最新値
    /// - Returns: スライドアニメーションを実行する場合は true、即時配置・リセットすべき場合は false
    internal func shouldTriggerDrumRollSlide(forSequence newSequence: Int) -> Bool {
        usesDrumRollLayout
            && newSequence > 0
            && viewModel.displayedResults.count >= 2
            && viewModel.lastSelectionStepDirection != 0
    }

    /// キー操作による選択移動方向に応じてキャプチャ列全体を連続方向へ上下スライドさせ、退場・登場カードのフェードを同期実行する
    /// OS の「視差効果を減らす」設定が ON の場合でも通常時と同様に滑らかなスライドとフェードを実行する
    /// - Parameter newSequence: `SwitcherViewModel.selectionStepSequence` の最新値
    internal func triggerDrumRollSlide(forSequence newSequence: Int) {
        guard shouldTriggerDrumRollSlide(forSequence: newSequence) else {
            resetDrumRollSlideImmediately()
            return
        }

        let direction = viewModel.lastSelectionStepDirection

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
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: currentSections, position: position)
        let fallbackScrollViewportMinY: CGFloat =
            (viewModel.mode == .launcher ? SwitcherPanelLayout.searchHeaderReservedHeight : 0)
            + (showsScreenRecordingPermissionBanner ? SwitcherPanelLayout.permissionBannerReservedHeight : 0)
        let resolvedScrollViewportMinY = viewModel.stageManagerLauncherScrollViewportMinY > 0
            ? viewModel.stageManagerLauncherScrollViewportMinY
            : fallbackScrollViewportMinY
        let measuredPanelHeight = viewModel.stageManagerLauncherPanelHeight
        let initialScreenCenteredVanishingPointY = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: viewModel.availableScreenSize.height,
            panelHeight: measuredPanelHeight,
            scrollViewportMinYInPanel: resolvedScrollViewportMinY
        )
        let currentRotationDegrees = SwitcherStageManagerCardVisualState.resolve(
            isSelected: false,
            isHovered: false,
            reduceMotion: reduceMotion
        ).rotationDegrees
        let initialReferenceHeight = max(maxScrollHeight, viewModel.availableScreenSize.height)
        // 画面中央より上に残ったグループ枠やカードの右下がり 3D 突き出しで下端が切れないよう追加下余白を算出する
        let windowSectionsExtraBottomPadding = SwitcherStageManagerLayout.launcherWindowSectionsExtraBottomPadding(
            sections: currentSections,
            panelWidth: panelWidth,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            viewportHeight: initialReferenceHeight,
            vanishingPointY: initialScreenCenteredVanishingPointY,
            rotationDegrees: currentRotationDegrees
        )
        let usesFixedHeight = SwitcherStageManagerLayout.shouldUseFixedMaxScrollHeight(
            sections: currentSections,
            appLaunchCount: viewModel.displayedAppResults.count,
            hasLaunchSectionHeader: viewModel.isShowingLaunchCandidates,
            maxScrollHeight: maxScrollHeight,
            extraBottomPadding: windowSectionsExtraBottomPadding
        )
        let fallbackViewportHeight: CGFloat = usesFixedHeight
            ? maxScrollHeight
            : min(
                SwitcherStageManagerLayout.minimumContentHeight(
                    sections: currentSections,
                    appLaunchCount: viewModel.displayedAppResults.count,
                    hasLaunchSectionHeader: viewModel.isShowingLaunchCandidates,
                    extraBottomPadding: windowSectionsExtraBottomPadding
                ),
                maxScrollHeight
            )
        let resolvedViewportHeight = viewModel.stageManagerLauncherViewportHeight > 0
            ? viewModel.stageManagerLauncherViewportHeight
            : fallbackViewportHeight
        let resolvedPanelHeight = measuredPanelHeight > 0
            ? measuredPanelHeight
            : (resolvedScrollViewportMinY + resolvedViewportHeight)
        let screenCenteredVanishingPointY = SwitcherStageManagerLayout.screenCenteredVanishingPointY(
            availableScreenHeight: viewModel.availableScreenSize.height,
            panelHeight: resolvedPanelHeight,
            scrollViewportMinYInPanel: resolvedScrollViewportMinY
        )
        let perspectiveReferenceHeight = max(resolvedViewportHeight, viewModel.availableScreenSize.height)
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: perspectiveReferenceHeight,
            vanishingPointY: screenCenteredVanishingPointY,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            dynamicOffsetY: viewModel.stageManagerLauncherScrollOriginY,
            layoutMetrics: layoutMetrics,
            position: position
        )

        let launcherSpotlight = launcherSpotlightGeometry(
            for: currentSections,
            layoutMetrics: layoutMetrics
        )

        return ScrollViewReader { proxy in
            Group {
                if usesFixedHeight {
                    // 最大高さへ達する件数時は固定高さ＋LazyVStack として再計測循環を遮断する
                    ScrollView(.vertical, showsIndicators: false) {
                        stageScrollContent(
                            sections: currentSections,
                            perspectiveContext: perspectiveContext,
                            usesLazyStack: true,
                            windowSectionsExtraBottomPadding: windowSectionsExtraBottomPadding,
                            spotlightGeometry: launcherSpotlight
                        )
                    }
                    .frame(height: maxScrollHeight)
                } else {
                    // 少数件数時は非遅延 VStack で 1 パス確定計測し、高さ振動を防ぐ
                    ScrollView(.vertical, showsIndicators: false) {
                        stageScrollContent(
                            sections: currentSections,
                            perspectiveContext: perspectiveContext,
                            usesLazyStack: false,
                            windowSectionsExtraBottomPadding: windowSectionsExtraBottomPadding,
                            spotlightGeometry: launcherSpotlight
                        )
                    }
                    .frame(maxHeight: maxScrollHeight)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .clipped()
            .mask {
                launcherViewportMask(
                    viewportHeight: resolvedViewportHeight,
                    isScrollable: usesFixedHeight
                )
            }
            .background(
                GeometryReader { proxy in
                    let measuredHeight = proxy.size.height.rounded()
                    let measuredMinYInPanel = max(
                        proxy.frame(in: .named(Self.panelCoordinateSpaceName)).minY.rounded(),
                        0
                    )
                    Color.clear
                        .onChange(of: measuredHeight, initial: true) { _, newHeight in
                            viewModel.updateStageManagerLauncherViewportHeight(newHeight)
                        }
                        .onChange(of: measuredMinYInPanel, initial: true) { _, newMinY in
                            viewModel.updateStageManagerLauncherScrollViewportMinY(newMinY)
                        }
                }
            )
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

    /// 上部余白を兼ねる最上部復帰用スクロールアンカー
    private var topScrollAnchorView: some View {
        Color.clear
            .frame(height: SwitcherStageManagerLayout.scrollVerticalPadding)
            .id(Self.topScrollAnchorID)
    }

    /// 検索ランチャーのスクロール領域内コンテンツ（スポットライト横帯背面レイヤーおよびスクロール監視アンカー付き）を構築する
    /// 横帯をドキュメント座標系へ配置することで手動・自動スクロール時の位置ズレをゼロにし、選択変更時のみ滑らかに追従させる
    /// - Parameters:
    ///   - sections: 構築済みのウィンドウセクション配列
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - usesLazyStack: 多数件数時に遅延スタックを使用する場合は true
    ///   - windowSectionsExtraBottomPadding: 3D 射影の下方向突き出し回避用に確保する追加下余白（ポイント）
    ///   - spotlightGeometry: 選択中ウィンドウカードへ追従させるスポットライト横帯ジオメトリ（非表示時は nil）
    /// - Returns: スクロール領域内の全幅コンテンツビュー
    private func stageScrollContent(
        sections: [SwitcherStageManagerSection],
        perspectiveContext: StageManagerPerspectiveContext,
        usesLazyStack: Bool,
        windowSectionsExtraBottomPadding: CGFloat,
        spotlightGeometry: SwitcherStageManagerSpotlightGeometry?
    ) -> some View {
        VStack(spacing: 0) {
            topScrollAnchorView
            VStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                stageContentBlocks(
                    sections: sections,
                    perspectiveContext: perspectiveContext,
                    usesLazyStack: usesLazyStack,
                    windowSectionsExtraBottomPadding: windowSectionsExtraBottomPadding
                )
            }
            .padding(.leading, verticalLeadingPadding)
            .padding(.trailing, verticalTrailingPadding)
            .padding(.bottom, SwitcherStageManagerLayout.scrollVerticalPadding)
        }
        .frame(width: panelWidth, alignment: .topLeading)
        .background(alignment: .topLeading) {
            // スクロールコンテンツ最背面（stageBackdropGradient の上・キャプチャ層の下）に選択中カード 1 枚分のスポットライトを配置
            ZStack(alignment: .topLeading) {
                if let spotlightGeometry {
                    StageManagerSpotlightHighlightView(height: spotlightGeometry.height, position: position)
                        .frame(
                            width: panelWidth,
                            height: spotlightGeometry.height,
                            alignment: position.isTrailingAligned ? .trailing : .leading
                        )
                        .offset(y: spotlightGeometry.topY)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .animation(
                reduceMotion ? nil : .easeOut(duration: SwitcherStageManagerLayout.spotlightTransitionDuration),
                value: spotlightGeometry
            )
        }
        .background(
            StageManagerScrollOffsetObserverView { origin in
                viewModel.updateStageManagerLauncherScrollOriginY(origin.y)
            }
        )
    }

    /// 横配置（上・下）の検索ランチャー用：横 1 列の 3D ウィンドウキャプチャ一覧を表示する透過横スクロール領域
    /// アプリ起動候補は検索バー直結の縦リストへ分離し、ウィンドウカード列の実計算幅へ厳密にクランプすることで右端の見切れとスクロール破綻を防ぐ
    private var horizontalStageScrollView: some View {
        let currentSections = sections
        let layoutMetrics = SwitcherStageManagerLayout.contentLayoutMetrics(for: currentSections, position: position)
        let exactContentWidth = SwitcherStageManagerLayout.horizontalWindowSectionsContentWidth(
            sections: currentSections
        )
        let isScrollable = exactContentWidth > maxHorizontalScrollWidth + 0.5
        let clampedViewportWidth = min(exactContentWidth, maxHorizontalScrollWidth).rounded()
        let resolvedViewportWidth = clampedViewportWidth > 0 ? clampedViewportWidth : maxHorizontalScrollWidth
        let measuredPanelWidth = viewModel.stageManagerLauncherPanelWidth
        let resolvedPanelWidth = measuredPanelWidth > 0
            ? measuredPanelWidth
            : max(resolvedViewportWidth, horizontalSearchBarWidth)
        let resolvedScrollViewportMinX = viewModel.stageManagerLauncherScrollViewportMinX
        let screenCenteredVanishingPointX = SwitcherStageManagerLayout.screenCenteredVanishingPointX(
            availableScreenWidth: viewModel.availableScreenSize.width,
            panelWidth: resolvedPanelWidth,
            scrollViewportMinXInPanel: resolvedScrollViewportMinX
        )
        let perspectiveReferenceWidth = max(resolvedViewportWidth, viewModel.availableScreenSize.width)
        let perspectiveContext = StageManagerPerspectiveContext(
            viewportHeight: perspectiveReferenceWidth,
            vanishingPointY: screenCenteredVanishingPointX,
            contentOriginY: SwitcherStageManagerLayout.scrollVerticalPadding,
            dynamicOffsetY: viewModel.stageManagerLauncherScrollOriginX,
            layoutMetrics: layoutMetrics,
            position: position
        )
        let launcherSpotlight = launcherSpotlightGeometry(
            for: currentSections,
            layoutMetrics: layoutMetrics
        )
        let bandHeight = SwitcherStageManagerLayout.horizontalStageBandHeight

        return ScrollView(.horizontal, showsIndicators: false) {
            horizontalStageScrollContent(
                sections: currentSections,
                perspectiveContext: perspectiveContext,
                spotlightGeometry: launcherSpotlight
            )
        }
        .frame(width: resolvedViewportWidth, height: bandHeight)
        .clipped()
        .mask {
            horizontalLauncherViewportMask(
                viewportWidth: resolvedViewportWidth,
                isScrollable: isScrollable
            )
        }
        .background(
            GeometryReader { proxy in
                let measuredWidth = proxy.size.width.rounded()
                let measuredMinXInPanel = max(
                    proxy.frame(in: .named(Self.panelCoordinateSpaceName)).minX.rounded(),
                    0
                )
                Color.clear
                    .onChange(of: measuredWidth, initial: true) { _, newWidth in
                        viewModel.updateStageManagerLauncherViewportWidth(newWidth)
                    }
                    .onChange(of: measuredMinXInPanel, initial: true) { _, newMinX in
                        viewModel.updateStageManagerLauncherScrollViewportMinX(newMinX)
                    }
            }
        )
        .onAppear {
            requestHorizontalWindowBandScroll(
                forSelectedIndex: viewModel.selectedIndex,
                layoutMetrics: layoutMetrics,
                viewportWidth: resolvedViewportWidth,
                contentWidth: exactContentWidth,
                animated: false
            )
        }
        .onChange(of: viewModel.selectedIndex) { _, newIndex in
            requestHorizontalWindowBandScroll(
                forSelectedIndex: newIndex,
                layoutMetrics: layoutMetrics,
                viewportWidth: resolvedViewportWidth,
                contentWidth: exactContentWidth,
                animated: true
            )
        }
        .onChange(of: viewModel.searchQuery) { _, _ in
            viewModel.resetStageManagerLauncherScrollOriginY()
            requestHorizontalWindowBandScroll(
                forSelectedIndex: viewModel.selectedIndex,
                layoutMetrics: layoutMetrics,
                viewportWidth: resolvedViewportWidth,
                contentWidth: exactContentWidth,
                animated: false
            )
        }
        .onChange(of: viewModel.mode) { _, newMode in
            guard newMode != .inactive else { return }
            viewModel.resetStageManagerLauncherScrollOriginY()
            requestHorizontalWindowBandScroll(
                forSelectedIndex: viewModel.selectedIndex,
                layoutMetrics: layoutMetrics,
                viewportWidth: resolvedViewportWidth,
                contentWidth: exactContentWidth,
                animated: false
            )
        }
    }

    /// 横配置ウィンドウ帯において指定インデックスのウィンドウカードが中央付近へ収まる AppKit 横スクロール要求を発行する
    /// アプリ起動候補（縦リスト側）が選択中の場合はウィンドウ帯のスクロール位置を変えない
    /// - Parameters:
    ///   - selectedIndex: 対象の統一選択インデックス
    ///   - layoutMetrics: 計算済みの横配置レイアウトメトリクス
    ///   - viewportWidth: 横スクロール領域の可視横幅（ポイント）
    ///   - contentWidth: 横スクロールコンテンツの全体横幅（ポイント）
    ///   - animated: 滑らかなアニメーション付きでスクロールする場合は true
    private func requestHorizontalWindowBandScroll(
        forSelectedIndex selectedIndex: Int,
        layoutMetrics: SwitcherStageManagerContentLayoutMetrics,
        viewportWidth: CGFloat,
        contentWidth: CGFloat,
        animated: Bool
    ) {
        guard viewModel.displayedResults.indices.contains(selectedIndex) else { return }
        let targetOffsetX: CGFloat
        if selectedIndex == 0 {
            targetOffsetX = 0
        } else if let cardCenterInSections = layoutMetrics.cardCenterYByIndex[selectedIndex] {
            let cardCenterX = SwitcherStageManagerLayout.scrollVerticalPadding + cardCenterInSections
            targetOffsetX = SwitcherStageManagerLayout.horizontalScrollTargetOffsetX(
                cardCenterX: cardCenterX,
                viewportWidth: viewportWidth,
                contentWidth: contentWidth
            )
        } else {
            return
        }

        viewModel.requestStageManagerHorizontalWindowScroll(
            offsetFromStart: targetOffsetX,
            animated: animated
        )
    }

    /// 横配置（上・下）の検索ランチャー横スクロール内コンテンツ（横向きアクセントバー背面層・横スクロール監視付き）を構築する
    /// - Parameters:
    ///   - sections: 構築済みのウィンドウセクション配列
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - spotlightGeometry: 選択中ウィンドウカードへ追従させる横向きスポットライトジオメトリ（非表示時は nil）
    /// - Returns: 横スクロール領域内のコンテンツビュー
    private func horizontalStageScrollContent(
        sections: [SwitcherStageManagerSection],
        perspectiveContext: StageManagerPerspectiveContext,
        spotlightGeometry: SwitcherStageManagerSpotlightGeometry?
    ) -> some View {
        let bandHeight = SwitcherStageManagerLayout.horizontalStageBandHeight
        let bandTopPadding = position == .top
            ? SwitcherStageManagerLayout.scrollLeadingPadding
            : SwitcherStageManagerLayout.scrollTrailingPadding
        let bandBottomPadding = position == .top
            ? SwitcherStageManagerLayout.scrollTrailingPadding
            : SwitcherStageManagerLayout.scrollLeadingPadding
        let verticalAlignment: VerticalAlignment = position == .top ? .top : .bottom

        return HStack(alignment: verticalAlignment, spacing: 0) {
            Color.clear
                .frame(width: SwitcherStageManagerLayout.scrollVerticalPadding, height: 1)
                .id(Self.topScrollAnchorID)

            horizontalStageContentBlocks(
                sections: sections,
                perspectiveContext: perspectiveContext
            )
            .padding(.top, bandTopPadding)
            .padding(.bottom, bandBottomPadding)
            .padding(.trailing, SwitcherStageManagerLayout.scrollVerticalPadding)
        }
        .frame(height: bandHeight, alignment: position == .top ? .topLeading : .bottomLeading)
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if let spotlightGeometry {
                    StageManagerSpotlightHighlightView(height: spotlightGeometry.height, position: position)
                        .frame(
                            width: spotlightGeometry.height,
                            height: bandHeight,
                            alignment: position == .top ? .top : .bottom
                        )
                        .offset(x: spotlightGeometry.topY)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .animation(
                reduceMotion ? nil : .easeOut(duration: SwitcherStageManagerLayout.spotlightTransitionDuration),
                value: spotlightGeometry
            )
        }
        .background(
            StageManagerScrollOffsetObserverView(
                scrollRequest: viewModel.stageManagerHorizontalWindowScrollRequest,
                onScrollOriginChanged: { origin in
                    viewModel.updateStageManagerLauncherScrollOriginX(origin.x)
                }
            )
        )
    }

    /// 横配置（上・下）の検索ランチャースクロール領域左右端へソフトフェードを適用するマスク
    /// - Parameters:
    ///   - viewportWidth: 横スクロール領域の横幅（ポイント）
    ///   - isScrollable: 横スクロールが発生しているかどうか
    /// - Returns: クリップ用マスクビュー
    @ViewBuilder
    private func horizontalLauncherViewportMask(
        viewportWidth: CGFloat,
        isScrollable: Bool
    ) -> some View {
        let fadeFraction = SwitcherStageManagerLayout.launcherScrollEdgeFadeFraction(
            viewportHeight: viewportWidth,
            isScrollable: isScrollable
        )
        if fadeFraction > 0 {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.45), location: fadeFraction * 0.45),
                    .init(color: .black, location: fadeFraction),
                    .init(color: .black, location: 1.0 - fadeFraction),
                    .init(color: .black.opacity(0.45), location: 1.0 - fadeFraction * 0.45),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        } else {
            Rectangle()
        }
    }

    /// 横配置（上・下）のウィンドウセクション一覧を背面 3D キャプチャ層と前面 2D オーバーレイ層の 2 層で描画する
    /// 非遅延 `HStack` を使用することで、横スクロール時の `ScrollViewReader.scrollTo` が未レイアウト要素で空振りするのを防ぐ
    /// - Parameters:
    ///   - sections: 構築済みのウィンドウセクション配列
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    @ViewBuilder
    private func horizontalStageContentBlocks(
        sections: [SwitcherStageManagerSection],
        perspectiveContext: StageManagerPerspectiveContext
    ) -> some View {
        let verticalAlignment: VerticalAlignment = position == .top ? .top : .bottom
        if !sections.isEmpty {
            ZStack(alignment: position == .top ? .topLeading : .bottomLeading) {
                // 背面レイヤー: 全ウィンドウの X 軸 3D キャプチャおよびグループ背面枠
                HStack(alignment: verticalAlignment, spacing: SwitcherStageManagerLayout.sectionSpacing) {
                    ForEach(sections) { section in
                        sectionView(
                            for: section,
                            perspectiveContext: perspectiveContext,
                            renderLayer: .captureOnly
                        )
                        .zIndex(
                            SwitcherStageManagerLayout.captureSectionZIndex(
                                containsSelected: section.containsSelectedIndex(viewModel.selectedIndex)
                            )
                        )
                    }
                }

                // 前面レイヤー: 全ウィンドウの正面向きアプリアイコンおよびタイトルカプセル
                HStack(alignment: verticalAlignment, spacing: SwitcherStageManagerLayout.sectionSpacing) {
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
    }

    /// 検索ランチャーのスクロール領域上下端へソフトフェードを適用し、検索欄・権限バナーへのはみ出しを防ぐマスク
    /// - Parameters:
    ///   - viewportHeight: スクロール領域の高さ（ポイント）
    ///   - isScrollable: 縦スクロールが発生しているかどうか
    /// - Returns: クリップ用マスクビュー
    @ViewBuilder
    private func launcherViewportMask(
        viewportHeight: CGFloat,
        isScrollable: Bool
    ) -> some View {
        let fadeFraction = SwitcherStageManagerLayout.launcherScrollEdgeFadeFraction(
            viewportHeight: viewportHeight,
            isScrollable: isScrollable
        )
        if fadeFraction > 0 {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.45), location: fadeFraction * 0.45),
                    .init(color: .black, location: fadeFraction),
                    .init(color: .black, location: 1.0 - fadeFraction),
                    .init(color: .black.opacity(0.45), location: 1.0 - fadeFraction * 0.45),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            Rectangle()
        }
    }

    /// ウィンドウセクション一覧とランチャーのアプリ起動候補セクションを描画する
    /// ウィンドウセクション群は「3D キャプチャ背面層」と「2D アイコン・タイトル前面層」の 2 層に分離し、
    /// 隣接カードの 3D 傾きキャプチャによってウィンドウタイトルが裏に隠れるのを防ぐ
    /// - Parameters:
    ///   - sections: 構築済みのウィンドウセクション配列
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - usesLazyStack: 多数件数時に遅延スタック（`LazyVStack`）を使用する場合は true
    ///   - windowSectionsExtraBottomPadding: 3D 射影の下方向突き出し回避用に確保する追加下余白（ポイント）
    @ViewBuilder
    private func stageContentBlocks(
        sections: [SwitcherStageManagerSection],
        perspectiveContext: StageManagerPerspectiveContext,
        usesLazyStack: Bool,
        windowSectionsExtraBottomPadding: CGFloat
    ) -> some View {
        if !sections.isEmpty {
            ZStack(alignment: .topLeading) {
                // 背面レイヤー: 全ウィンドウの 3D キャプチャおよびグループ背面枠
                if usesLazyStack {
                    LazyVStack(spacing: SwitcherStageManagerLayout.sectionSpacing) {
                        ForEach(sections) { section in
                            sectionView(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: .captureOnly
                            )
                            .zIndex(
                                SwitcherStageManagerLayout.captureSectionZIndex(
                                    containsSelected: section.containsSelectedIndex(viewModel.selectedIndex)
                                )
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
                            .zIndex(
                                SwitcherStageManagerLayout.captureSectionZIndex(
                                    containsSelected: section.containsSelectedIndex(viewModel.selectedIndex)
                                )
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
            .padding(.bottom, windowSectionsExtraBottomPadding)
        }

        if viewModel.isShowingLaunchCandidates {
            let launchRows = viewModel.displayedAppResults.enumerated().map { offset, result in
                StageManagerIndexedAppLaunchRow(
                    id: SwitcherStageManagerLayout.appLaunchScrollID(for: result.id),
                    unifiedIndex: viewModel.displayedResults.count + offset,
                    result: result
                )
            }
            VStack(alignment: .leading, spacing: 6) {
                appLaunchSectionHeader(title: viewModel.launchSectionHeaderTitle)

                VStack(spacing: 4) {
                    ForEach(launchRows) { row in
                        StageManagerAppLaunchRowView(
                            result: row.result,
                            icon: viewModel.icon(forAppURL: row.result.app.bundleURL),
                            badgeLabel: viewModel.badgeLabel(for: row.result.app),
                            isSelected: row.unifiedIndex == viewModel.selectedIndex,
                            launchBadgeTitle: viewModel.strings.launcherLaunchBadge
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.selectAndActivate(at: row.unifiedIndex)
                        }
                    }
                }
            }
            .padding(7)
            .background(floatingGlassSurface(cornerRadius: 10))
        }
    }

    /// 単体ウィンドウまたは複数ウィンドウグループの 1 セクションを構築する
    /// - Parameters:
    ///   - section: 描画対象のセクションモデル
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - renderLayer: 描画対象レイヤー（背面キャプチャ層または前面タイトル・アイコン層）
    ///   - drumRollTransition: ドラムロール移動中の退場・登場フェード遷移モデル（ランチャー時・静止時は nil）
    ///   - drumRollFadeGeometry: ドラムロールの上下対称ソフトフェード帯ジオメトリ（ランチャー時は nil）
    ///   - drumRollStartSlideOffset: 現在進行中スライドの開始オフセット（ランチャー時・静止時は 0）
    /// - Returns: グルーピング有無に応じたセクションビュー
    @ViewBuilder
    private func sectionView(
        for section: SwitcherStageManagerSection,
        perspectiveContext: StageManagerPerspectiveContext,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        drumRollTransition: SwitcherStageManagerDrumRollTransition? = nil,
        drumRollFadeGeometry: SwitcherStageManagerDrumRollFadeGeometry? = nil,
        drumRollStartSlideOffset: CGFloat = 0
    ) -> some View {
        if section.isMultiWindowGroup {
            let isGroupHighlighted = section.containsSelectedIndex(viewModel.selectedIndex)
            let groupRotationDegrees = SwitcherStageManagerCardVisualState.resolve(
                isSelected: false,
                isHovered: false,
                reduceMotion: reduceMotion
            ).rotationDegrees
            let groupOverlayAlignment: Alignment = position.isTrailingAligned ? .bottomTrailing : .bottomLeading
            ZStack(alignment: groupOverlayAlignment) {
                Group {
                    if position.isHorizontal {
                        HStack(spacing: SwitcherStageManagerLayout.groupCardSpacing) {
                            sectionGroupCards(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: renderLayer,
                                drumRollTransition: drumRollTransition,
                                drumRollFadeGeometry: drumRollFadeGeometry,
                                drumRollStartSlideOffset: drumRollStartSlideOffset
                            )
                        }
                    } else {
                        VStack(spacing: SwitcherStageManagerLayout.groupCardSpacing) {
                            sectionGroupCards(
                                for: section,
                                perspectiveContext: perspectiveContext,
                                renderLayer: renderLayer,
                                drumRollTransition: drumRollTransition,
                                drumRollFadeGeometry: drumRollFadeGeometry,
                                drumRollStartSlideOffset: drumRollStartSlideOffset
                            )
                        }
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
                                    anchorMode: .midY,
                                    effectiveAnchorY: perspectiveContext.sectionBackdropEffectiveMidY(for: section.id),
                                    viewportHeight: perspectiveContext.viewportHeight,
                                    vanishingPointY: perspectiveContext.vanishingPointY,
                                    rotationDegrees: groupRotationDegrees,
                                    rotationAxisOffsetX: SwitcherStageManagerLayout.groupInnerPadding,
                                    position: position
                                )
                            )
                    }
                }

                if renderLayer != .captureOnly && section.showsGroupOverlayAppIcon {
                    // 複数ウィンドウグループでは代表アプリアイコン（および通知バッジ）をグループ枠角（右配置は右下、その他は左下）へ 1 つだけ正面向きで重ねる
                    StageManagerOverlayAppIconView(
                        icon: viewModel.icon(for: section.representativeEntry.pid),
                        badgeLabel: viewModel.badgeLabel(for: section.representativeEntry)
                    )
                    .padding(.bottom, 2)
                    .allowsHitTesting(false)
                }
            }
        } else if let item = section.items.first {
            let presentation = SwitcherStageManagerLayout.cardPresentation(
                in: section,
                itemOffset: 0,
                position: position
            )
            let hidesForCompositeEntering = isRenderedInCompositeEnteringLayer(
                item: item,
                transition: drumRollTransition
            )
            let edgeEffect = sectionCardEdgeEffect(
                for: item,
                perspectiveContext: perspectiveContext,
                transition: drumRollTransition,
                fadeGeometry: drumRollFadeGeometry,
                startSlideOffset: drumRollStartSlideOffset
            )
            // 単体ウィンドウおよびグルーピング OFF 時は外枠背景を一切持たず、3D キャプチャ＋アプリアイコンのみを浮かせる
            // 横配置時はグループ枠パディング分（6pt）を画面端側へ揃え、単体カードとグループ内カードの 3D 回転軸を一直線に一致させる
            windowCard(
                for: item,
                presentation: presentation,
                perspectiveAnchor: perspectiveContext.cardAnchor(for: item.id),
                renderLayer: renderLayer,
                edgeEffect: edgeEffect,
                isHiddenForCompositeLayer: hidesForCompositeEntering
            )
            .padding(.top, position == .top ? SwitcherStageManagerLayout.groupInnerPadding : 0)
            .padding(.bottom, position == .bottom ? SwitcherStageManagerLayout.groupInnerPadding : 0)
        }
    }

    /// 複数ウィンドウグループ内のカード列（縦配置・横配置共通）を構築する
    /// - Parameters:
    ///   - section: 描画対象の複数ウィンドウグループセクション
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト
    ///   - renderLayer: 描画対象レイヤー
    ///   - drumRollTransition: ドラムロール遷移モデル
    ///   - drumRollFadeGeometry: ドラムロールソフトフェード帯ジオメトリ
    ///   - drumRollStartSlideOffset: 現在スライドの開始オフセット
    @ViewBuilder
    private func sectionGroupCards(
        for section: SwitcherStageManagerSection,
        perspectiveContext: StageManagerPerspectiveContext,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        drumRollTransition: SwitcherStageManagerDrumRollTransition?,
        drumRollFadeGeometry: SwitcherStageManagerDrumRollFadeGeometry?,
        drumRollStartSlideOffset: CGFloat
    ) -> some View {
        ForEach(Array(section.items.enumerated()), id: \.element.id) { offset, item in
            let presentation = SwitcherStageManagerLayout.cardPresentation(
                in: section,
                itemOffset: offset,
                position: position
            )
            let hidesForCompositeEntering = isRenderedInCompositeEnteringLayer(
                item: item,
                transition: drumRollTransition
            )
            let edgeEffect = sectionCardEdgeEffect(
                for: item,
                perspectiveContext: perspectiveContext,
                transition: drumRollTransition,
                fadeGeometry: drumRollFadeGeometry,
                startSlideOffset: drumRollStartSlideOffset
            )
            windowCard(
                for: item,
                presentation: presentation,
                perspectiveAnchor: perspectiveContext.cardAnchor(for: item.id),
                renderLayer: renderLayer,
                edgeEffect: edgeEffect,
                isHiddenForCompositeLayer: hidesForCompositeEntering
            )
            .zIndex(
                renderLayer == .captureOnly
                    ? SwitcherStageManagerLayout.captureCardZIndex(
                        isSelected: item.index == viewModel.selectedIndex
                    )
                    : SwitcherStageManagerLayout.defaultCaptureZIndex
            )
        }
    }

    /// 指定カードが二重透け防止のための独立合成登場レイヤーで描画されているかどうかを判定する
    /// - Parameters:
    ///   - item: 判定対象のウィンドウカード項目
    ///   - transition: 現在のドラムロール遷移モデル（静止時は nil）
    /// - Returns: 独立合成登場レイヤーで描画するため通常レイヤーでは透過プレースホルダーとする場合は true
    private func isRenderedInCompositeEnteringLayer(
        item: SwitcherStageManagerCardItem,
        transition: SwitcherStageManagerDrumRollTransition?
    ) -> Bool {
        guard let transition,
              transition.usesCompositeEnteringCard,
              let enteringWindowID = transition.enteringWindowID else {
            return false
        }
        return enteringWindowID == item.result.entry.id
    }

    /// セクション内の通常カードへ適用するドラムロール端遷移エフェクト（超過時の端通過縮小ロール含む）を解決する
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - perspectiveContext: 共通消失点 3D パース計算用コンテキスト（カード座標参照兼用）
    ///   - transition: 現在のドラムロール遷移モデル（静止時・ランチャー時は nil）
    ///   - fadeGeometry: ドラムロールの上下対称ソフトフェード帯ジオメトリ（ランチャー時は nil）
    ///   - startSlideOffset: 現在進行中スライドの開始オフセット（静止時・ランチャー時は 0）
    /// - Returns: カードへ適用する端遷移エフェクト
    private func sectionCardEdgeEffect(
        for item: SwitcherStageManagerCardItem,
        perspectiveContext: StageManagerPerspectiveContext,
        transition: SwitcherStageManagerDrumRollTransition?,
        fadeGeometry: SwitcherStageManagerDrumRollFadeGeometry?,
        startSlideOffset: CGFloat
    ) -> SwitcherStageManagerDrumRollCardEdgeEffect {
        guard let fadeGeometry else {
            return .none
        }

        // 独立合成レイヤーを使わない互換遷移モデルで個別登場フェードが指定された場合のフォールバック
        if let transition,
           transition.usesEnteringOpacity,
           !transition.usesCompositeEnteringCard,
           transition.enteringWindowID == item.result.entry.id {
            return SwitcherStageManagerDrumRollCardEdgeEffect(
                role: .entering,
                usesOpacityFade: true,
                scaleIntensity: 1.0
            )
        }

        guard let thumbnailBottomY = perspectiveContext.layoutMetrics.thumbnailBottomYByCardID[item.id] else {
            return .none
        }
        let cardExtent = SwitcherStageManagerLayout.cardAxisExtent(for: position)
        let baseCardTopY: CGFloat = position.isHorizontal
            ? (perspectiveContext.contentOriginY + thumbnailBottomY - cardExtent / 2.0)
            : (perspectiveContext.contentOriginY + thumbnailBottomY - SwitcherStageManagerLayout.previewHeight)
        return SwitcherStageManagerLayout.drumRollSectionCardEdgeEffect(
            baseCardTopY: baseCardTopY,
            startSlideOffset: startSlideOffset,
            fadeGeometry: fadeGeometry,
            reduceMotion: reduceMotion,
            cardExtent: cardExtent
        )
    }

    /// 個別ウィンドウカードを生成してタップ・ホバー操作を接続する
    /// - Parameters:
    ///   - item: 描画対象のウィンドウカード項目
    ///   - presentation: セクション内位置に応じた個別アイコン表示有無・余白・タイトル回避インセット定義
    ///   - perspectiveAnchor: 共通消失点 3D 射影変換に使用する位置アンカー
    ///   - renderLayer: 描画対象レイヤー（背面キャプチャ層でタップ・ホバー・スクロール ID を一元管理）
    ///   - edgeEffect: ドラムロール端通過時に適用するフェード・縮小エフェクト（既定 `.none`）
    ///   - isHiddenForCompositeLayer: 独立合成登場レイヤーで描画するため通常レイヤー側を透明プレースホルダーとする場合は true
    /// - Returns: インタラクション接続済みのステージマネージャカードビュー
    @ViewBuilder
    private func windowCard(
        for item: SwitcherStageManagerCardItem,
        presentation: SwitcherStageManagerCardPresentation,
        perspectiveAnchor: StageManagerCardPerspectiveAnchor,
        renderLayer: StageManagerWindowCardView.RenderLayer,
        edgeEffect: SwitcherStageManagerDrumRollCardEdgeEffect = .none,
        isHiddenForCompositeLayer: Bool = false
    ) -> some View {
        let baseCard = StageManagerWindowCardView(
            result: item.result,
            thumbnail: viewModel.isCaptureActiveForCurrentMode
                ? viewModel.thumbnail(for: item.result.entry)
                : nil,
            icon: presentation.showsOverlayAppIcon ? viewModel.icon(for: item.result.entry.pid) : nil,
            badgeLabel: presentation.showsOverlayBadge ? viewModel.badgeLabel(for: item.result.entry) : nil,
            presentation: presentation,
            maxPreviewWidth: SwitcherStageManagerLayout.maxPreviewWidth(
                panelWidth: panelWidth,
                isMultiWindowGroup: !presentation.showsOverlayAppIcon,
                position: position
            ),
            perspectiveAnchor: perspectiveAnchor,
            renderLayer: renderLayer,
            position: position,
            isSelected: item.index == viewModel.selectedIndex,
            isHovered: viewModel.hoveredWindowID == item.result.entry.id,
            isClosing: viewModel.isClosingWindow(id: item.result.entry.id),
            showsAppNameHighlight: viewModel.mode == .launcher && !item.result.matchedAppNameRanges.isEmpty,
            titleTruncationMode: viewModel.windowTitleTruncationMode.swiftUITruncationMode,
            language: viewModel.resolvedLanguage,
            onHoverChanged: { hovering in
                viewModel.updateHoveredWindow(id: item.result.entry.id, isHovered: hovering)
            }
        )
        let effectiveEdgeEffect = isHiddenForCompositeLayer ? .none : edgeEffect
        let edgeTransitionProgress = Self.effectiveDrumRollEdgeTransitionProgress(
            rawProgress: viewModel.drumRollTransitionProgress,
            effect: effectiveEdgeEffect
        )
        let card = baseCard
            .modifier(
                StageManagerDrumRollEdgeTransitionModifier(
                    progress: edgeTransitionProgress,
                    effect: effectiveEdgeEffect,
                    reduceMotion: reduceMotion,
                    position: position
                )
            )
            .opacity(isHiddenForCompositeLayer ? 0.0 : 1.0)

        if renderLayer == .overlayOnly {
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

    /// 端遷移エフェクトが不要（`.none`）なカードで不要な毎フレーム `Animatable` 補間を避けるため、
    /// モディファイアへ渡す実効進捗値を解決する
    /// - Parameters:
    ///   - rawProgress: ViewModel が保持する現在のドラムロール遷移進捗（0.0〜1.0）
    ///   - effect: 対象カードへ適用する端遷移エフェクト
    /// - Returns: `.none` の場合は定数 `1.0`、端遷移対象カードの場合は `rawProgress`
    internal static func effectiveDrumRollEdgeTransitionProgress(
        rawProgress: Double,
        effect: SwitcherStageManagerDrumRollCardEdgeEffect
    ) -> Double {
        effect.role == .none ? 1.0 : rawProgress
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
            anchor = position.isHorizontal ? .leading : .top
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

/// `ScrollViewReader` のスクロール ID と `ForEach` の要素 ID を厳密一致させるためのアプリ起動候補ラッパー
private struct StageManagerIndexedAppLaunchRow: Identifiable {
    /// `SwitcherStageManagerLayout.appLaunchScrollID(for:)` に一致するスクロール ID
    let id: String
    /// 全体表示配列上の統一インデックス
    let unifiedIndex: Int
    /// アプリ検索結果モデル
    let result: AppSearchResult
}

/// SwiftUI `ScrollView` 内部の `NSScrollView` / `NSClipView` を標準通知で監視し、
/// 縦横スクロール量のリアルタイム通知およびキーボード選択移動に伴う直接アニメーションスクロールを実行する非インタラクティブオブザーバー
private struct StageManagerScrollOffsetObserverView: NSViewRepresentable {
    /// プログラム側からの直接スクロール要求（不要時は nil）
    let scrollRequest: StageManagerScrollRequest?

    /// ビューポート先頭端基準のスクロールオフセット（X: 左端基準、Y: 上端基準、先頭 0、進行方向へ負）が変化した際の通知クロージャ
    let onScrollOriginChanged: (CGPoint) -> Void

    /// オブザーバービューを初期化する
    /// - Parameters:
    ///   - scrollRequest: 直接スクロール要求（既定値は nil）
    ///   - onScrollOriginChanged: スクロールオフセット変化時の通知クロージャ
    init(
        scrollRequest: StageManagerScrollRequest? = nil,
        onScrollOriginChanged: @escaping (CGPoint) -> Void
    ) {
        self.scrollRequest = scrollRequest
        self.onScrollOriginChanged = onScrollOriginChanged
    }

    /// 親階層の変化を検知してオブザーバーを張り替えるための透明アンカービュー
    final class AnchorView: NSView {
        /// ビュー階層やウィンドウへの接続状態が変化した際のコールバック
        var onHierarchyChanged: (() -> Void)?

        /// クリックやスクロールイベントを一切遮らないようヒットテストを透過する
        /// - Parameter point: 判定対象の座標
        /// - Returns: 常に nil
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        /// 親ビュー変更時に `NSScrollView` 監視を再アタッチする
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            onHierarchyChanged?()
        }

        /// ウィンドウ接続状態変更時に `NSScrollView` 監視を再アタッチする
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onHierarchyChanged?()
        }

        /// レイアウト更新時に未接続の `NSScrollView` があれば接続を補完する
        override func layout() {
            super.layout()
            onHierarchyChanged?()
        }
    }

    /// `NSScrollView` / `NSClipView` のスクロールおよびフレーム変化通知を購読・解除するコーディネーター
    @MainActor
    final class Coordinator: NSObject {
        /// 最新のオフセット通知クロージャ
        var onScrollOriginChanged: (CGPoint) -> Void

        /// 現在監視中の親 `NSScrollView`
        private weak var observedScrollView: NSScrollView?

        /// 現在監視中の `NSClipView`
        private weak var observedClipView: NSClipView?

        /// 現在監視中の `documentView`
        private weak var observedDocumentView: NSView?

        /// SwiftUI の `updateNSView` 実行中かどうか（ビュー更新中の同期状態変更を抑止するためのガード）
        var isInUpdateNSView: Bool = false

        /// 次ランループターンでの非同期オフセット同期が予約済みかどうか
        private var hasScheduledAsyncSync: Bool = false

        /// すでに適用済みの最新スクロール要求トークン
        private var lastAppliedScrollToken: Int = -1

        /// `NSScrollView` 接続待ちまたは次ランループ適用待ちのスクロール要求
        private var pendingScrollRequest: StageManagerScrollRequest?

        /// コーディネーターを初期化する
        /// - Parameter onScrollOriginChanged: スクロールオフセット変化時の通知クロージャ
        init(onScrollOriginChanged: @escaping (CGPoint) -> Void) {
            self.onScrollOriginChanged = onScrollOriginChanged
            super.init()
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        /// 指定アンカービューを内包する `NSScrollView` を検出し、必要なら通知購読を張り替える
        /// - Parameter anchorView: `ScrollView` コンテンツ内に配置されたアンカービュー
        func attachIfNeeded(for anchorView: NSView) {
            guard let scrollView = anchorView.enclosingScrollView else {
                detachObservers()
                return
            }

            let clipView = scrollView.contentView
            let documentView = scrollView.documentView

            if observedScrollView === scrollView,
               observedClipView === clipView,
               observedDocumentView === documentView {
                return
            }

            detachObservers()

            observedScrollView = scrollView
            observedClipView = clipView
            observedDocumentView = documentView

            // `NSClipView` の bounds 変化通知は既定で無効な場合があるため明示的に有効化する
            clipView.postsBoundsChangedNotifications = true
            clipView.postsFrameChangedNotifications = true
            documentView?.postsFrameChangedNotifications = true

            let center = NotificationCenter.default
            center.addObserver(
                self,
                selector: #selector(handleScrollDidChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: clipView
            )
            center.addObserver(
                self,
                selector: #selector(handleScrollDidChange(_:)),
                name: NSScrollView.didLiveScrollNotification,
                object: scrollView
            )
            center.addObserver(
                self,
                selector: #selector(handleScrollDidChange(_:)),
                name: NSScrollView.didEndLiveScrollNotification,
                object: scrollView
            )
            center.addObserver(
                self,
                selector: #selector(handleLayoutFrameDidChange(_:)),
                name: NSView.frameDidChangeNotification,
                object: clipView
            )
            if let documentView {
                center.addObserver(
                    self,
                    selector: #selector(handleLayoutFrameDidChange(_:)),
                    name: NSView.frameDidChangeNotification,
                    object: documentView
                )
            }

            scheduleAsyncSync()
            if pendingScrollRequest != nil {
                schedulePendingScrollApplication()
            }
        }

        /// 登録済みの通知オブザーバーをすべて解除し、参照をクリアする
        func detachObservers() {
            NotificationCenter.default.removeObserver(self)
            observedScrollView = nil
            observedClipView = nil
            observedDocumentView = nil
        }

        /// ビュー更新パスを抜けた直後の次ランループターンで現在のスクロールオフセットを同期する
        func scheduleAsyncSync() {
            guard !hasScheduledAsyncSync else { return }
            hasScheduledAsyncSync = true
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hasScheduledAsyncSync = false
                    self.emitCurrentScrollOriginY()
                }
            }
        }

        /// スクロールイベント通知を受信し、リアルタイムにオフセットを反映する
        /// - Parameter notification: 受信したスクロール関連通知
        @objc
        private func handleScrollDidChange(_ notification: Notification) {
            if isInUpdateNSView {
                scheduleAsyncSync()
                return
            }
            emitCurrentScrollOriginY()
        }

        /// ビューポートまたはドキュメントのフレーム変化時にスクロール位置クランプ結果を非同期同期する
        /// - Parameter notification: 受信したフレーム変化通知
        @objc
        private func handleLayoutFrameDidChange(_ notification: Notification) {
            scheduleAsyncSync()
            if pendingScrollRequest != nil {
                schedulePendingScrollApplication()
            }
        }

        /// 新しいプログラムスクロール要求を受領し、未適用であれば次ランループターンで `NSScrollView` へ直接反映する
        /// - Parameter request: 適用対象のスクロール要求（nil 時は何もしない）
        func enqueueScrollRequest(_ request: StageManagerScrollRequest?) {
            guard let request, request.token != lastAppliedScrollToken else { return }
            pendingScrollRequest = request
            schedulePendingScrollApplication()
        }

        /// 保留中のスクロール要求を次ランループターン（レイアウト確定後）で安全に適用する
        private func schedulePendingScrollApplication() {
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated {
                    self?.applyPendingScrollRequestIfPossible()
                }
            }
        }

        /// 監視中 `NSScrollView` に対して保留中のスクロール要求を座標系（`isFlipped`）を考慮して適用する
        private func applyPendingScrollRequestIfPossible() {
            guard let request = pendingScrollRequest,
                  request.token != lastAppliedScrollToken,
                  let scrollView = observedScrollView,
                  let documentView = scrollView.documentView else {
                return
            }

            let clipView = scrollView.contentView
            let docBounds = documentView.bounds
            let visibleRect = scrollView.documentVisibleRect
            guard docBounds.width.isFinite, docBounds.height.isFinite,
                  docBounds.width > 0, docBounds.height > 0,
                  visibleRect.width.isFinite, visibleRect.height.isFinite,
                  visibleRect.width > 0, visibleRect.height > 0 else {
                return
            }

            lastAppliedScrollToken = request.token
            pendingScrollRequest = nil

            var targetOrigin = clipView.bounds.origin
            switch request.axis {
            case .horizontal:
                let maxX = max(docBounds.maxX - visibleRect.width, docBounds.minX)
                let desiredX = docBounds.minX + max(request.offsetFromStart, 0)
                targetOrigin.x = min(max(desiredX, docBounds.minX), maxX)
            case .vertical:
                let clampedDistance = max(request.offsetFromStart, 0)
                if documentView.isFlipped {
                    let maxY = max(docBounds.maxY - visibleRect.height, docBounds.minY)
                    targetOrigin.y = min(max(docBounds.minY + clampedDistance, docBounds.minY), maxY)
                } else {
                    let topY = max(docBounds.maxY - visibleRect.height, docBounds.minY)
                    targetOrigin.y = min(max(topY - clampedDistance, docBounds.minY), topY)
                }
            }

            if request.animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    context.allowsImplicitAnimation = true
                    clipView.animator().setBoundsOrigin(targetOrigin)
                } completionHandler: { [weak self, weak scrollView, weak clipView] in
                    Task { @MainActor in
                        if let scrollView, let clipView {
                            scrollView.reflectScrolledClipView(clipView)
                        }
                        self?.emitCurrentScrollOriginY()
                    }
                }
            } else {
                clipView.setBoundsOrigin(targetOrigin)
                scrollView.reflectScrolledClipView(clipView)
                emitCurrentScrollOriginY()
            }
        }

        /// 監視中 `NSScrollView` の現在位置からビューポート基準の縦横スクロールオフセットを算出し通知する
        private func emitCurrentScrollOriginY() {
            guard let scrollView = observedScrollView,
                  let documentView = scrollView.documentView else {
                return
            }
            let originX = SwitcherStageManagerLayout.launcherScrollOriginX(
                documentBounds: documentView.bounds,
                documentVisibleRect: scrollView.documentVisibleRect
            )
            let originY = SwitcherStageManagerLayout.launcherScrollOriginY(
                documentBounds: documentView.bounds,
                documentVisibleRect: scrollView.documentVisibleRect,
                isDocumentFlipped: documentView.isFlipped
            )
            onScrollOriginChanged(CGPoint(x: originX, y: originY))
        }
    }

    /// コーディネーターを生成する
    /// - Returns: 生成されたスクロール監視コーディネーター
    func makeCoordinator() -> Coordinator {
        Coordinator(onScrollOriginChanged: onScrollOriginChanged)
    }

    /// 監視用アンカービューを生成する
    /// - Parameter context: Representable コンテキスト
    /// - Returns: 透過アンカービュー
    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        let coordinator = context.coordinator
        view.onHierarchyChanged = { [weak view, weak coordinator] in
            guard let view, let coordinator else { return }
            coordinator.attachIfNeeded(for: view)
        }
        return view
    }

    /// SwiftUI 更新時にクロージャと `NSScrollView` 監視接続を最新化する
    /// - Parameters:
    ///   - nsView: 監視用アンカービュー
    ///   - context: Representable コンテキスト
    func updateNSView(_ nsView: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.isInUpdateNSView = true
        defer { coordinator.isInUpdateNSView = false }

        coordinator.onScrollOriginChanged = onScrollOriginChanged
        coordinator.attachIfNeeded(for: nsView)
        coordinator.enqueueScrollRequest(scrollRequest)
        coordinator.scheduleAsyncSync()
    }

    /// ビュー破棄時に通知オブザーバーを確実に解除する
    /// - Parameters:
    ///   - nsView: 破棄されるアンカービュー
    ///   - coordinator: 対応するコーディネーター
    static func dismantleNSView(_ nsView: AnchorView, coordinator: Coordinator) {
        nsView.onHierarchyChanged = nil
        coordinator.detachObservers()
    }
}

/// ステージマネージャ型一覧の共通消失点 3D 射影に必要なビューポート座標コンテキスト
internal struct StageManagerPerspectiveContext: Equatable, Sendable {
    /// 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    let viewportHeight: CGFloat
    /// 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0` を使用）
    let vanishingPointY: CGFloat?
    /// ビューポート上端からセクション一覧上端までの静的基準 Y 座標（ポイント）
    let contentOriginY: CGFloat
    /// ドラムロールスライド中またはスクロール中の動的垂直オフセット（ポイント）
    let dynamicOffsetY: CGFloat
    /// 各セクションおよび各カードのコンテンツ先頭端基準レイアウト座標
    let layoutMetrics: SwitcherStageManagerContentLayoutMetrics
    /// 適用対象のステージマネージャ配置位置（既定値は `.left`）
    let position: StageManagerPosition

    /// コンテキストを初期化する
    /// - Parameters:
    ///   - viewportHeight: 共通消失点の既定基準およびクランプ基準となる主軸サイズ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点座標（未指定時は `viewportHeight / 2.0`）
    ///   - contentOriginY: ビューポート先頭端からセクション一覧先頭端までの静的基準座標（ポイント）
    ///   - dynamicOffsetY: ドラムロールスライド中またはスクロール中の動的オフセット（ポイント）
    ///   - layoutMetrics: 各セクションおよび各カードのコンテンツ先頭端基準レイアウト座標
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    init(
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat? = nil,
        contentOriginY: CGFloat,
        dynamicOffsetY: CGFloat,
        layoutMetrics: SwitcherStageManagerContentLayoutMetrics,
        position: StageManagerPosition = .left
    ) {
        self.viewportHeight = viewportHeight
        self.vanishingPointY = vanishingPointY
        self.contentOriginY = contentOriginY
        self.dynamicOffsetY = dynamicOffsetY
        self.layoutMetrics = layoutMetrics
        self.position = position
    }

    /// 解決済みの共通消失点座標（フォールバック計算用）
    private var resolvedVanishingPointY: CGFloat {
        if let vanishingPointY, vanishingPointY.isFinite {
            return vanishingPointY
        }
        return viewportHeight / 2.0
    }

    /// 指定カード ID に対応する共通消失点 3D 射影アンカーを返す
    /// - Parameter cardID: 対象カードの一意識別子（`SwitcherStageManagerCardItem.id`）
    /// - Returns: 射影アンカー
    func cardAnchor(for cardID: String) -> StageManagerCardPerspectiveAnchor {
        let fallbackAnchor: CGFloat = position.isHorizontal
            ? resolvedVanishingPointY
            : (resolvedVanishingPointY + SwitcherStageManagerLayout.previewHeight / 2.0)
        let baseAnchor = layoutMetrics.thumbnailBottomYByCardID[cardID]
            .map { contentOriginY + $0 }
            ?? fallbackAnchor
        return StageManagerCardPerspectiveAnchor(
            viewportHeight: viewportHeight,
            vanishingPointY: vanishingPointY,
            baseThumbnailBottomY: baseAnchor,
            dynamicOffsetY: dynamicOffsetY
        )
    }

    /// 指定セクション ID に対応するグループ背面枠の静的縦中央 Y 座標（ビューポート上端基準）を返す
    /// - Parameter sectionID: 対象セクションの一意識別子
    /// - Returns: グループ背面枠の静的縦中央 Y 座標（ポイント）
    func sectionBackdropBaseMidY(for sectionID: String) -> CGFloat {
        layoutMetrics.sectionFramesByID[sectionID]
            .map { contentOriginY + $0.midY }
            ?? resolvedVanishingPointY
    }

    /// 指定セクション ID に対応するグループ背面枠の合成済み縦中央 Y 座標（ビューポート上端基準）を返す
    /// - Parameter sectionID: 対象セクションの一意識別子
    /// - Returns: 静的縦中央 Y 座標へ動的オフセットを加算した合成済み縦中央 Y 座標（ポイント）
    func sectionBackdropEffectiveMidY(for sectionID: String) -> CGFloat {
        sectionBackdropBaseMidY(for: sectionID) + dynamicOffsetY
    }
}

/// 個別ウィンドウカードのサムネイル層へ渡す共通消失点 3D 射影アンカー情報
internal struct StageManagerCardPerspectiveAnchor: Equatable, Sendable {
    /// 共通消失点の既定基準およびクランプ基準となる高さ（ポイント・0 以下の場合は中央対称フォールバック）
    let viewportHeight: CGFloat
    /// 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0` を使用）
    let vanishingPointY: CGFloat?
    /// ビューポート上端を 0 としたサムネイル配置領域下端の静的 Y 座標（ポイント）
    let baseThumbnailBottomY: CGFloat
    /// ドラムロールスライド中またはスクロール中の動的垂直オフセット（ポイント）
    let dynamicOffsetY: CGFloat

    /// 静的基準座標と動的オフセットを合成したビューポート上端基準のサムネイル下端 Y 座標（ポイント）
    var effectiveThumbnailBottomY: CGFloat {
        baseThumbnailBottomY + dynamicOffsetY
    }

    /// カード射影アンカーを初期化する
    /// - Parameters:
    ///   - viewportHeight: 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点 Y 座標（未指定時は `viewportHeight / 2.0`）
    ///   - baseThumbnailBottomY: ビューポート上端基準のサムネイル配置領域下端 Y 座標（ポイント）
    ///   - dynamicOffsetY: ドラムロールスライド中またはスクロール中の動的垂直オフセット（ポイント）
    init(
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat? = nil,
        baseThumbnailBottomY: CGFloat,
        dynamicOffsetY: CGFloat
    ) {
        self.viewportHeight = viewportHeight
        self.vanishingPointY = vanishingPointY
        self.baseThumbnailBottomY = baseThumbnailBottomY
        self.dynamicOffsetY = dynamicOffsetY
    }

    /// ビューポート中央対称パースへフォールバックする既定アンカー（単体プレビュー・テスト互換用）
    static let centered = StageManagerCardPerspectiveAnchor(
        viewportHeight: 0,
        vanishingPointY: nil,
        baseThumbnailBottomY: 0,
        dynamicOffsetY: 0
    )
}

/// 共通消失点とした 1 点透視 3D 射影変換を適用するアニメーション対応 GeometryEffect
/// 基準位置と動的オフセットを合成したビューポート上端基準のアンカー Y 座標を `animatableData` として扱うことで、
/// ドラムロール候補切替直後に基準座標だけ先行変化して 3D 角度がジャンプする現象を防ぎ、スライド移動と完全に同期させる
internal struct StageManagerSharedPerspectiveEffect: GeometryEffect {
    /// 合成済みアンカー Y 座標の要素内参照位置
    internal enum AnchorMode: Equatable, Sendable {
        /// ビューポート上端基準の要素下端 Y 座標（アスペクト比で実描画高さが変わるサムネイル向け）
        case bottomY
        /// ビューポート上端基準の要素中心 Y 座標（グループ背面枠向け）
        case midY
    }

    /// 要素内の縦位置参照方式
    let anchorMode: AnchorMode
    /// ビューポート上端基準の合成済みアンカー Y 座標（`baseAnchorY + dynamicOffsetY`・ポイント）
    var effectiveAnchorY: CGFloat
    /// 共通消失点の既定基準およびクランプ基準となる高さ（ポイント）
    let viewportHeight: CGFloat
    /// 任意の共通消失点 Y 座標（ビューポート上端基準・nil の場合は `viewportHeight / 2.0` を使用）
    let vanishingPointY: CGFloat?
    /// 3D 回転角度の大きさ（度）
    let rotationDegrees: Double
    /// 要素の画面端辺から共通回転軸までの内側オフセット（ポイント）
    let rotationAxisOffsetX: CGFloat
    /// 適用対象のステージマネージャ配置位置（既定値は `.left`）
    let position: StageManagerPosition

    /// 合成済みアンカー座標を指定して共通消失点 3D 射影エフェクトを初期化する
    /// - Parameters:
    ///   - anchorMode: 要素内の位置参照方式（`.bottomY` または `.midY`）
    ///   - effectiveAnchorY: ビューポート先頭端基準の合成済みアンカー座標（ポイント）
    ///   - viewportHeight: 基準主軸サイズ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点座標（未指定時は `viewportHeight / 2.0`）
    ///   - rotationDegrees: 3D 回転角度の大きさ（度）
    ///   - rotationAxisOffsetX: 要素の画面端辺から共通回転軸までの内側オフセット（ポイント）
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    init(
        anchorMode: AnchorMode,
        effectiveAnchorY: CGFloat,
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat? = nil,
        rotationDegrees: Double,
        rotationAxisOffsetX: CGFloat,
        position: StageManagerPosition = .left
    ) {
        self.anchorMode = anchorMode
        self.effectiveAnchorY = effectiveAnchorY
        self.viewportHeight = viewportHeight
        self.vanishingPointY = vanishingPointY
        self.rotationDegrees = rotationDegrees
        self.rotationAxisOffsetX = rotationAxisOffsetX
        self.position = position
    }

    /// 静的基準座標と動的オフセットから合成済みアンカー座標を算出して初期化する
    /// - Parameters:
    ///   - anchorMode: 要素内の位置参照方式（`.bottomY` または `.midY`）
    ///   - baseAnchorY: ビューポート先頭端基準の静的基準座標（ポイント）
    ///   - dynamicOffsetY: ドラムロール移動中またはスクロール中の動的オフセット（ポイント）
    ///   - viewportHeight: 基準主軸サイズ（ポイント）
    ///   - vanishingPointY: 任意の共通消失点座標（未指定時は `viewportHeight / 2.0`）
    ///   - rotationDegrees: 3D 回転角度の大きさ（度）
    ///   - rotationAxisOffsetX: 要素の画面端辺から共通回転軸までの内側オフセット（ポイント）
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    init(
        anchorMode: AnchorMode,
        baseAnchorY: CGFloat,
        dynamicOffsetY: CGFloat,
        viewportHeight: CGFloat,
        vanishingPointY: CGFloat? = nil,
        rotationDegrees: Double,
        rotationAxisOffsetX: CGFloat,
        position: StageManagerPosition = .left
    ) {
        self.init(
            anchorMode: anchorMode,
            effectiveAnchorY: baseAnchorY + dynamicOffsetY,
            viewportHeight: viewportHeight,
            vanishingPointY: vanishingPointY,
            rotationDegrees: rotationDegrees,
            rotationAxisOffsetX: rotationAxisOffsetX,
            position: position
        )
    }

    /// ドラムロールのスライド移動と毎フレーム同期させるビューポート先頭端基準の合成済みアンカー座標
    var animatableData: CGFloat {
        get { effectiveAnchorY }
        set { effectiveAnchorY = newValue }
    }

    /// 対象要素の実描画サイズと現在の合成済みアンカー座標から共通消失点 3D 射影変換を算出する
    /// - Parameter size: 対象ビューの実際の描画サイズ
    /// - Returns: 適用する `ProjectionTransform`
    func effectValue(size: CGSize) -> ProjectionTransform {
        let elementCenterOnAxis: CGFloat
        if position.isHorizontal {
            // 横配置ではサムネイル・グループ背面枠ともに中心 X 座標を保持している
            elementCenterOnAxis = effectiveAnchorY
        } else {
            switch anchorMode {
            case .bottomY:
                elementCenterOnAxis = effectiveAnchorY - size.height / 2.0
            case .midY:
                elementCenterOnAxis = effectiveAnchorY
            }
        }

        let transform3D = SwitcherStageManagerLayout.sharedVanishingPointTransform3D(
            elementSize: size,
            elementCenterOnAxis: elementCenterOnAxis,
            viewportExtent: viewportHeight,
            rotationDegrees: rotationDegrees,
            position: position,
            rotationAxisInset: rotationAxisOffsetX,
            vanishingPointOnAxis: vanishingPointY
        )
        return ProjectionTransform(transform3D)
    }
}

/// ドラムロール移動中の端カードに対して、スライド進捗と毎フレーム同期する対称 S 字不透明度および画面端辺アンカー縮小を適用する Animatable Modifier
internal struct StageManagerDrumRollEdgeTransitionModifier: ViewModifier, Animatable {
    /// ドラムロールの移動進捗（0.0 = 移動開始、1.0 = 移動完了・静止）
    nonisolated var progress: Double

    /// カードへ適用する端遷移ロール・不透明度フェード有無・縮小強度
    let effect: SwitcherStageManagerDrumRollCardEdgeEffect

    /// OS の「視差効果を減らす」が有効かどうか（有効時は縮小を等倍 1.0 に固定）
    let reduceMotion: Bool

    /// 適用対象のステージマネージャ配置位置（既定値は `.left`）
    let position: StageManagerPosition

    /// 端遷移モディファイアを初期化する
    /// - Parameters:
    ///   - progress: アニメーション進捗（0.0〜1.0）
    ///   - effect: 端遷移エフェクト
    ///   - reduceMotion: 視差効果軽減設定が有効かどうか
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    init(
        progress: Double,
        effect: SwitcherStageManagerDrumRollCardEdgeEffect,
        reduceMotion: Bool,
        position: StageManagerPosition = .left
    ) {
        self.progress = progress
        self.effect = effect
        self.reduceMotion = reduceMotion
        self.position = position
    }

    /// 毎フレーム補間する進捗値
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// 配置位置に応じた画面端辺の拡大縮小アンカー
    private var scaleAnchor: UnitPoint {
        switch position {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
    }

    /// 現在の補間進捗から対称不透明度と画面端辺アンカー縮小を算出して適用する
    /// - Parameter content: 対象のカードビュー
    /// - Returns: 画面端辺アンカー縮小および不透明度を適用したビュー
    func body(content: Content) -> some View {
        let resolvedScale = SwitcherStageManagerLayout.drumRollCardScale(
            role: effect.role,
            progress: progress,
            intensity: effect.scaleIntensity,
            reduceMotion: reduceMotion
        )
        let resolvedOpacity = SwitcherStageManagerLayout.drumRollCardOpacity(
            role: effect.role,
            progress: progress,
            usesOpacityFade: effect.usesOpacityFade
        )
        content
            .scaleEffect(resolvedScale, anchor: scaleAnchor)
            .opacity(resolvedOpacity)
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
                    .interpolation(.medium)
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
    /// ステージマネージャ配置位置（既定値は `.left`）
    let position: StageManagerPosition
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
        position: StageManagerPosition = .left,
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
        self.position = position
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isClosing = isClosing
        self.showsAppNameHighlight = showsAppNameHighlight
        self.titleTruncationMode = titleTruncationMode
        self.language = language
        self.onHoverChanged = onHoverChanged
    }

    /// 現在の状態に応じた 3D 傾き・拡大率・影パラメータ
    internal var visualState: SwitcherStageManagerCardVisualState {
        SwitcherStageManagerCardVisualState.resolve(
            isSelected: isSelected,
            isHovered: isHovered,
            reduceMotion: reduceMotion
        )
    }

    /// 選択状態の視覚強調（キャプチャ拡大縮小・枠線・スケルトン・タイトルカプセル）へ限定適用するアニメーション（視差効果を減らす設定時は無効）
    internal var selectionHighlightAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.14)
    }

    /// ホバー状態の視覚強調（枠線）へ限定適用するアニメーション（視差効果を減らす設定時は無効）
    private var hoverHighlightAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.12)
    }

    /// ドロップシャドウ変化へスコープ限定で適用するアニメーション（視差効果を減らす設定時は無効）
    private var shadowHighlightAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: isSelected ? 0.14 : 0.12)
    }

    /// 配置位置に応じた選択中キャプチャ拡大時のアンカー
    private var selectionScaleAnchor: UnitPoint {
        switch position {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
    }

    /// 配置位置に応じたサムネイルのカード内アライメント
    private var thumbnailAlignment: Alignment {
        switch position {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
    }

    /// 配置位置に応じたドロップシャドウの水平・垂直オフセット
    private var shadowOffset: CGSize {
        switch position {
        case .left:
            CGSize(width: 2, height: visualState.shadowYOffset)
        case .right:
            CGSize(width: -2, height: visualState.shadowYOffset)
        case .top:
            CGSize(width: 0, height: visualState.shadowYOffset)
        case .bottom:
            CGSize(width: 0, height: -visualState.shadowYOffset)
        }
    }

    /// カードビューの本体構築
    var body: some View {
        let cardAlignment: Alignment = position.isTrailingAligned ? .bottomTrailing : .bottomLeading
        let content = ZStack(alignment: cardAlignment) {
            if renderLayer != .overlayOnly {
                // レイヤー 1: ウィンドウキャプチャ自体を共通消失点・画面端軸の 3D パースで描画（余計な外枠ボックスなし）
                perspectiveThumbnailLayer
                    .padding(.leading, position.isTrailingAligned ? 0 : presentation.thumbnailLeadingPadding)
                    .padding(.trailing, position.isTrailingAligned ? presentation.thumbnailLeadingPadding : 0)
                    .padding(.bottom, SwitcherStageManagerLayout.cardBottomOverhang)
            }

            if renderLayer != .captureOnly {
                // レイヤー 2: 右配置は右下アイコン＋左隣タイトル、その他は左下アイコン＋右隣タイトル
                bottomOverlayRow
            }
        }
        .frame(
            minWidth: position.isHorizontal ? SwitcherStageManagerLayout.horizontalCardBodyWidth : nil,
            maxWidth: position.isHorizontal ? SwitcherStageManagerLayout.horizontalCardBodyWidth : .infinity,
            minHeight: SwitcherStageManagerLayout.cardBodyHeight,
            maxHeight: SwitcherStageManagerLayout.cardBodyHeight,
            alignment: cardAlignment
        )

        if renderLayer == .overlayOnly {
            content
        } else {
            content
                .onHover { hovering in
                    onHoverChanged(hovering)
                }
        }
    }

    /// 右配置は右下アプリアイコン＋左隣タイトルカプセル、その他は左下アプリアイコン＋右隣タイトルカプセルを表示する下部オーバーレイ行
    internal var bottomOverlayRow: some View {
        HStack(alignment: .bottom, spacing: SwitcherStageManagerLayout.overlayIconTitleSpacing) {
            if position.isTrailingAligned {
                Spacer(minLength: 0)
                floatingTitlePill
                    .padding(.trailing, presentation.titlePillLeadingInset)
                if presentation.showsOverlayAppIcon {
                    StageManagerOverlayAppIconView(
                        icon: icon,
                        badgeLabel: badgeLabel
                    )
                }
            } else {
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
        }
        .padding(.bottom, 2)
    }

    /// 共通消失点 3D パースおよび選択強調枠を適用したウィンドウキャプチャ本体
    private var perspectiveThumbnailLayer: some View {
        previewContent
            .animation(selectionHighlightAnimation) { content in
                // スコープ限定アニメーションにより外側の 3D 射影エフェクトへ干渉せず、選択中キャプチャの拡大縮小のみを補間する
                content.scaleEffect(visualState.scale, anchor: selectionScaleAnchor)
            }
            .modifier(
                StageManagerSharedPerspectiveEffect(
                    anchorMode: position.isHorizontal ? .midY : .bottomY,
                    effectiveAnchorY: perspectiveAnchor.effectiveThumbnailBottomY,
                    viewportHeight: perspectiveAnchor.viewportHeight,
                    vanishingPointY: perspectiveAnchor.vanishingPointY,
                    rotationDegrees: visualState.rotationDegrees,
                    rotationAxisOffsetX: 0,
                    position: position
                )
            )
            .animation(shadowHighlightAnimation) { content in
                // スコープ限定アニメーションにより内側の 3D 射影エフェクトへ干渉せず、ドロップシャドウ変化のみを補間する
                content.shadow(
                    color: .black.opacity(isSelected ? 0.38 : 0.28),
                    radius: visualState.shadowRadius,
                    x: shadowOffset.width,
                    y: shadowOffset.height
                )
            }
            .frame(
                maxWidth: .infinity,
                maxHeight: position.isHorizontal ? SwitcherStageManagerLayout.previewHeight : nil,
                alignment: thumbnailAlignment
            )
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
            // 元画像比率と完全一致する実描画サイズへ角丸クリップ・枠線オーバーレイを適用し、
            // GPU（Metal）テクスチャへ事前合成してから 3D 射影へ渡すことで毎フレームの描画負荷を軽減する
            // （AppKit スピナーを含む closingOverlay は .drawingGroup() の外側へ配置して描画崩れを防ぐ）
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.medium)
                .frame(width: fittedSize.width, height: fittedSize.height)
                .clipShape(shape)
                .overlay {
                    // 枠線の選択・ホバー変化のみを 3D 射影エフェクトの内側で独立アニメーションさせる
                    thumbnailBorderOverlay(shape: shape)
                        .animation(selectionHighlightAnimation, value: isSelected)
                        .animation(hoverHighlightAnimation, value: isHovered)
                }
                .drawingGroup()
                .overlay {
                    closingOverlay
                        .clipShape(shape)
                }
        } else {
            ZStack {
                shape
                    .fill(.ultraThinMaterial)
                WindowCaptureSkeletonView(
                    style: .standard,
                    surface: .stageManager,
                    isOnSelectedBackground: isSelected
                )
                .animation(selectionHighlightAnimation, value: isSelected)
            }
            .frame(maxWidth: .infinity)
            .frame(height: SwitcherStageManagerLayout.previewHeight)
            .overlay { closingOverlay }
            .clipShape(shape)
            .overlay {
                // 枠線の選択・ホバー変化のみを 3D 射影エフェクトの内側で独立アニメーションさせる
                thumbnailBorderOverlay(shape: shape)
                    .animation(selectionHighlightAnimation, value: isSelected)
                    .animation(hoverHighlightAnimation, value: isHovered)
            }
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
        .animation(selectionHighlightAnimation, value: isSelected)
    }
}

/// ステージマネージャ型で選択中ウィンドウカードの画面端側へ配置するアクセントカラーインジケーターバービュー
/// 左・右配置は縦向きバー、上・下配置は横向きバーを描画し、透過・3D パースの世界観を損なわずに選択位置を一目で判別できるようにする
internal struct StageManagerSpotlightHighlightView: View {
    /// 現在の外観モード（ライト／ダークに応じてアクセントバーのドロップシャドウ濃度を調整）
    @Environment(\.colorScheme) private var colorScheme

    /// 選択インジケータースロットの主軸サイズ（縦配置は高さ、横配置は幅・ポイント）
    let height: CGFloat

    /// 適用対象のステージマネージャ配置位置（既定値は `.left`）
    let position: StageManagerPosition

    /// アクセントインジケーターバービューを初期化する
    /// - Parameters:
    ///   - height: 選択インジケータースロットの主軸サイズ（既定は `SwitcherStageManagerLayout.spotlightHeight`）
    ///   - position: ステージマネージャ配置位置（既定値は `.left`）
    init(
        height: CGFloat = SwitcherStageManagerLayout.spotlightHeight,
        position: StageManagerPosition = .left
    ) {
        self.height = height
        self.position = position
    }

    /// ビューの本体構築
    var body: some View {
        let shadowColor = Color.accentColor.opacity(colorScheme == .dark ? 0.45 : 0.30)
        Group {
            switch position {
            case .left:
                Capsule(style: .continuous)
                    .fill(Color.accentColor)
                    .frame(width: SwitcherStageManagerLayout.spotlightAccentBarWidth)
                    .padding(.vertical, SwitcherStageManagerLayout.spotlightAccentBarVerticalInset)
                    .padding(.leading, SwitcherStageManagerLayout.spotlightAccentBarLeadingInset)
                    .shadow(color: shadowColor, radius: 3, x: 0, y: 0)
                    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
            case .right:
                Capsule(style: .continuous)
                    .fill(Color.accentColor)
                    .frame(width: SwitcherStageManagerLayout.spotlightAccentBarWidth)
                    .padding(.vertical, SwitcherStageManagerLayout.spotlightAccentBarVerticalInset)
                    .padding(.trailing, SwitcherStageManagerLayout.spotlightAccentBarLeadingInset)
                    .shadow(color: shadowColor, radius: 3, x: 0, y: 0)
                    .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .trailing)
            case .top:
                Capsule(style: .continuous)
                    .fill(Color.accentColor)
                    .frame(height: SwitcherStageManagerLayout.spotlightAccentBarWidth)
                    .padding(.horizontal, SwitcherStageManagerLayout.spotlightAccentBarVerticalInset)
                    .padding(.top, SwitcherStageManagerLayout.spotlightAccentBarLeadingInset)
                    .shadow(color: shadowColor, radius: 3, x: 0, y: 0)
                    .frame(minWidth: height, maxWidth: height, maxHeight: .infinity, alignment: .top)
            case .bottom:
                Capsule(style: .continuous)
                    .fill(Color.accentColor)
                    .frame(height: SwitcherStageManagerLayout.spotlightAccentBarWidth)
                    .padding(.horizontal, SwitcherStageManagerLayout.spotlightAccentBarVerticalInset)
                    .padding(.bottom, SwitcherStageManagerLayout.spotlightAccentBarLeadingInset)
                    .shadow(color: shadowColor, radius: 3, x: 0, y: 0)
                    .frame(minWidth: height, maxWidth: height, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .allowsHitTesting(false)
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
    /// 任意で行の高さを固定する場合の高さ（ポイント・nil 時はコンテンツ自然高さ）
    let fixedHeight: CGFloat?

    /// コンパクトアプリ起動候補行を初期化する
    /// - Parameters:
    ///   - result: 表示対象のアプリ検索結果項目
    ///   - icon: アプリケーションアイコン画像
    ///   - badgeLabel: アプリケーションの通知バッジ文字列
    ///   - isSelected: 現在選択状態として強調表示する場合は true
    ///   - launchBadgeTitle: 右端に表示する「起動」バッジ文言
    ///   - fixedHeight: 固定行高さ（省略時は nil）
    init(
        result: AppSearchResult,
        icon: NSImage?,
        badgeLabel: String?,
        isSelected: Bool,
        launchBadgeTitle: String,
        fixedHeight: CGFloat? = nil
    ) {
        self.result = result
        self.icon = icon
        self.badgeLabel = badgeLabel
        self.isSelected = isSelected
        self.launchBadgeTitle = launchBadgeTitle
        self.fixedHeight = fixedHeight
    }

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
        .padding(.vertical, fixedHeight == nil ? 6 : 0)
        .frame(height: fixedHeight)
        .background(SwitcherRowStyling.rowBackground(isSelected: isSelected))
    }
}
