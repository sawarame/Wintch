import AppKit
import Observation
import SwiftUI

/// 非キー状態のフローティングパネル上でも最初のクリックで即座にタップイベントを受け取るための NSHostingView サブクラス
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    /// パネルが非キー状態であっても最初のマウスクリックをそのままビュー側へ通す
    /// - Parameter event: 受信したマウスイベント
    /// - Returns: 常に true
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// 右側プレビューパネルの描画寸法を SwiftUI ビューへリアクティブに伝達する状態モデル
@MainActor
@Observable
internal final class StageManagerPreviewPanelState {
    /// 現在のプレビュー画像／スケルトン領域サイズ（ポイント）
    var imageBoxSize: CGSize = CGSize(width: 560, height: 350)
    /// 外周のドロップシャドウ用透明パディング（ポイント）
    var shadowPadding: CGFloat = StageManagerSidePreviewLayout.shadowPadding
}

/// ステージマネージャ型で別スペース・最小化・検索ランチャー等の選択中ウィンドウを
/// 左サイドリストの右側に大きめサイズで表示するフローティングプレビュービュー
public struct StageManagerPreviewView: View {
    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// パネル側から伝達される最新の描画寸法状態
    private let panelState: StageManagerPreviewPanelState

    /// プレビュークリック時に選択中ウィンドウへの切り替えを確定するコールバック
    private let onConfirm: () -> Void

    /// 取得済みサムネイル画像のアスペクト比が変化した際にパネル側へ再配置を促すコールバック
    private let onAspectRatioChanged: ((CGFloat?) -> Void)?

    /// 右側プレビュービューを初期化する
    /// - Parameters:
    ///   - viewModel: スイッチャー ViewModel
    ///   - panelState: パネルの寸法状態モデル
    ///   - onConfirm: プレビュークリック時の確定コールバック
    ///   - onAspectRatioChanged: 画像アスペクト比変化時の通知クロージャ
    internal init(
        viewModel: SwitcherViewModel,
        panelState: StageManagerPreviewPanelState,
        onConfirm: @escaping () -> Void,
        onAspectRatioChanged: ((CGFloat?) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.panelState = panelState
        self.onConfirm = onConfirm
        self.onAspectRatioChanged = onAspectRatioChanged
    }

    /// プレビュービューの本体構築
    public var body: some View {
        Group {
            if let result = viewModel.stageManagerSidePreviewResult {
                let thumbnail = viewModel.isCaptureActiveForCurrentMode
                    ? viewModel.thumbnail(for: result.entry)
                    : nil
                let resolvedAspect = Self.aspectRatio(for: thumbnail)

                VStack(spacing: StageManagerSidePreviewLayout.imageFooterSpacing) {
                    previewSurface(for: result, thumbnail: thumbnail)
                    infoFooter(for: result, badge: viewModel.stageManagerSidePreviewBadge)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onConfirm()
                }
                .padding(panelState.shadowPadding)
                .onChange(of: resolvedAspect, initial: true) { _, newAspect in
                    onAspectRatioChanged?(newAspect)
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// キャプチャ画像または静止型スケルトンスクリーンを角丸・細枠・ドロップシャドウ付きで描画する
    /// - Parameters:
    ///   - result: プレビュー対象のウィンドウ検索結果
    ///   - thumbnail: メモリ上のキャプチャ画像（未取得・未許可時は nil）
    /// - Returns: プレビュー本体ビュー
    @ViewBuilder
    internal func previewSurface(
        for result: WindowSearchResult,
        thumbnail: NSImage?
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let boxSize = panelState.imageBoxSize
        let isClosing = viewModel.isClosingWindow(id: result.entry.id)

        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: boxSize.width, height: boxSize.height)
                .overlay { closingOverlay(isClosing: isClosing) }
                .clipShape(shape)
                .overlay {
                    ZStack {
                        shape.strokeBorder(.black.opacity(0.24), lineWidth: 1)
                        shape.strokeBorder(.white.opacity(0.28), lineWidth: 1)
                            .padding(1)
                    }
                }
                .shadow(color: .black.opacity(0.36), radius: 16, x: 0, y: 8)
        } else {
            ZStack {
                shape.fill(.ultraThinMaterial)
                WindowCaptureSkeletonView(
                    style: .standard,
                    surface: .stageManager,
                    isOnSelectedBackground: true
                )
            }
            .frame(width: boxSize.width, height: boxSize.height)
            .overlay { closingOverlay(isClosing: isClosing) }
            .clipShape(shape)
            .overlay {
                ZStack {
                    shape.strokeBorder(.black.opacity(0.22), lineWidth: 1)
                    shape.strokeBorder(.white.opacity(0.26), lineWidth: 1)
                        .padding(1)
                }
            }
            .shadow(color: .black.opacity(0.32), radius: 14, x: 0, y: 7)
        }
    }

    /// ウィンドウ終了処理中の半透明暗色オーバーレイおよびスピナー
    /// - Parameter isClosing: 対象ウィンドウをクローズ処理中かどうか
    /// - Returns: 必要時のみ表示するオーバーレイビュー
    @ViewBuilder
    private func closingOverlay(isClosing: Bool) -> some View {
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

    /// プレビュー下部に表示する控えめな情報ヘッダ（アプリアイコン・アプリ名・タイトル・状態ラベル）
    /// - Parameters:
    ///   - result: プレビュー対象のウィンドウ検索結果
    ///   - badge: 別スペース／最小化の状態ラベル（現在スペース通常表示時は nil）
    /// - Returns: 半透明ガラス調の下部情報ヘッダビュー
    internal func infoFooter(
        for result: WindowSearchResult,
        badge: StageManagerPreviewWindowStatusBadge?
    ) -> some View {
        let icon = viewModel.icon(for: result.entry.pid)
        let notificationBadge = viewModel.badgeLabel(for: result.entry)
        let language = viewModel.resolvedLanguage
        let showsHighlights = viewModel.mode == .launcher
        let appName = result.entry.displayApplicationName(in: language)
        let windowTitle = result.entry.displayTitle(in: language)
        let footerShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return HStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                SwitcherRowStyling.iconView(icon: icon, fallbackSymbol: "macwindow", size: 20)
                if let notificationBadge {
                    NotificationBadgeView(
                        label: notificationBadge,
                        style: .compactInline,
                        isOnSelectedBackground: true
                    )
                    .offset(x: 4, y: -4)
                }
            }

            HStack(spacing: 5) {
                Text(
                    SwitcherRowStyling.highlightedText(
                        appName,
                        ranges: showsHighlights ? result.matchedAppNameRanges : [],
                        fontSize: 12.5,
                        baseWeight: .semibold,
                        baseColor: .primary,
                        highlightColor: .accentColor
                    )
                )
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

                Text("·")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Text(
                    SwitcherRowStyling.highlightedText(
                        windowTitle,
                        ranges: showsHighlights ? result.matchedTitleRanges : [],
                        fontSize: 12.5,
                        baseWeight: .regular,
                        baseColor: .secondary,
                        highlightColor: .accentColor
                    )
                )
                .lineLimit(1)
                .truncationMode(viewModel.windowTitleTruncationMode.swiftUITruncationMode)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let badge {
                statusBadgeView(badge: badge, language: language)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: max(panelState.imageBoxSize.width, StageManagerSidePreviewLayout.preferredMinContentWidth))
        .background(
            footerShape
                .fill(.ultraThinMaterial)
                .overlay {
                    ZStack {
                        footerShape.strokeBorder(.black.opacity(0.16), lineWidth: 1)
                        footerShape.strokeBorder(.white.opacity(0.22), lineWidth: 1)
                            .padding(1)
                    }
                }
        )
        .shadow(color: .black.opacity(0.22), radius: 8, x: 0, y: 3)
    }

    /// 別スペース・最小化を示す控えめな状態バッジビュー
    /// - Parameters:
    ///   - badge: 表示する状態バッジ種別
    ///   - language: 解決済みの表示言語
    /// - Returns: アイコン付きカプセルバッジビュー
    private func statusBadgeView(
        badge: StageManagerPreviewWindowStatusBadge,
        language: ResolvedAppLanguage
    ) -> some View {
        let symbolName: String = switch badge {
        case .otherSpace:
            "rectangle.on.rectangle"
        case .minimized:
            "minus.rectangle"
        }

        return HStack(spacing: 4) {
            Image(systemName: symbolName)
                .font(.system(size: 10.5, weight: .medium))
            Text(badge.label(in: language))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(.primary.opacity(0.08))
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 0.75)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// サムネイル画像のピクセル寸法からアスペクト比（幅 / 高さ）を算出する
    /// - Parameter image: 対象のサムネイル画像
    /// - Returns: 有効なアスペクト比（未取得・無効サイズ時は nil）
    internal static func aspectRatio(for image: NSImage?) -> CGFloat? {
        guard let image else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        return size.width / size.height
    }
}

/// ステージマネージャ型で左サイドパネルの右側へ独立表示する非フォーカス・クリック確定対応のフローティング NSPanel
@MainActor
public final class StageManagerPreviewPanel: NSPanel {
    /// ビューへ伝達するレイアウト寸法状態
    private let panelState: StageManagerPreviewPanelState

    /// 直近の配置計算に用いたディスプレイ有効表示領域
    private var lastVisibleFrame: CGRect?

    /// 直近の配置計算に用いた左サイドパネル幅
    private var lastLeftPanelWidth: CGFloat = SwitcherPanelLayout.stageManagerPanelWidth

    /// 直近の画像アスペクト比
    private var lastContentAspectRatio: CGFloat?

    /// 右側プレビューパネルを初期化する
    /// - Parameters:
    ///   - viewModel: スイッチャー ViewModel
    ///   - onConfirm: プレビュークリック時の確定コールバック
    public init(
        viewModel: SwitcherViewModel,
        onConfirm: @escaping () -> Void
    ) {
        let panelState = StageManagerPreviewPanelState()
        self.panelState = panelState

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 420),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isReleasedWhenClosed = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.hidesOnDeactivate = false

        let rootView = StageManagerPreviewView(
            viewModel: viewModel,
            panelState: panelState,
            onConfirm: onConfirm,
            onAspectRatioChanged: { [weak self] newAspect in
                self?.updateContentAspectRatio(newAspect)
            }
        )
        let hostingView = FirstMouseHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        self.contentView = hostingView
    }

    /// 左パネルや検索入力欄のキーボードフォーカスを奪わないようキーウィンドウ化を禁止する
    public override var canBecomeKey: Bool { false }

    /// メインウィンドウにならないよう制限する
    public override var canBecomeMain: Bool { false }

    /// 指定ディスプレイ領域および左サイドパネル幅に合わせて右側プレビューパネルを配置・表示する
    /// - Parameters:
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域（AppKit グローバル座標系）
    ///   - leftPanelWidth: 左サイドのステージマネージャパネル横幅（ポイント）
    ///   - contentAspectRatio: プレビュー画像のアスペクト比（未取得時は nil）
    public func showPreview(
        in visibleFrame: CGRect,
        leftPanelWidth: CGFloat,
        contentAspectRatio: CGFloat?
    ) {
        lastVisibleFrame = visibleFrame
        lastLeftPanelWidth = leftPanelWidth
        lastContentAspectRatio = contentAspectRatio

        guard applyMetrics(
            in: visibleFrame,
            leftPanelWidth: leftPanelWidth,
            contentAspectRatio: contentAspectRatio
        ) else {
            hidePreview()
            return
        }

        orderFrontRegardless()
    }

    /// 表示中に非同期キャプチャ到着等で画像アスペクト比が変化した際、パネル位置とサイズを再計算する
    /// - Parameter aspectRatio: 新しい画像アスペクト比（未取得時は nil）
    private func updateContentAspectRatio(_ aspectRatio: CGFloat?) {
        guard isVisible, let visibleFrame = lastVisibleFrame else {
            lastContentAspectRatio = aspectRatio
            return
        }
        let changed: Bool
        switch (lastContentAspectRatio, aspectRatio) {
        case (nil, nil):
            changed = false
        case let (lhs?, rhs?):
            changed = abs(lhs - rhs) >= 0.01
        default:
            changed = true
        }
        guard changed else { return }
        lastContentAspectRatio = aspectRatio
        _ = applyMetrics(
            in: visibleFrame,
            leftPanelWidth: lastLeftPanelWidth,
            contentAspectRatio: aspectRatio
        )
    }

    /// 配置メトリクスを計算してパネルフレームおよび SwiftUI 寸法状態へ適用する
    /// - Parameters:
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    ///   - leftPanelWidth: 左サイドパネル横幅
    ///   - contentAspectRatio: 対象画像のアスペクト比
    /// - Returns: 画面内に配置できた場合は true、空間不足で表示不可の場合は false
    @discardableResult
    private func applyMetrics(
        in visibleFrame: CGRect,
        leftPanelWidth: CGFloat,
        contentAspectRatio: CGFloat?
    ) -> Bool {
        guard let metrics = StageManagerSidePreviewLayout.calculateMetrics(
            in: visibleFrame,
            leftPanelWidth: leftPanelWidth,
            contentAspectRatio: contentAspectRatio
        ) else {
            return false
        }

        panelState.imageBoxSize = metrics.imageBoxSize
        panelState.shadowPadding = metrics.shadowPadding

        let targetFrame = NSRect(
            x: metrics.panelFrame.origin.x,
            y: metrics.panelFrame.origin.y,
            width: metrics.panelFrame.size.width,
            height: metrics.panelFrame.size.height
        )
        if frame != targetFrame {
            setFrame(targetFrame, display: isVisible)
        }
        return true
    }

    /// 右側プレビューパネルを即座に非表示にする
    public func hidePreview() {
        lastVisibleFrame = nil
        lastContentAspectRatio = nil
        if isVisible {
            orderOut(nil)
        }
    }
}
