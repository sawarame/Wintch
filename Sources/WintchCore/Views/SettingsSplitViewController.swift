import AppKit
import SwiftUI

/// タイトルバー領域でのウィンドウドラッグやマウス操作を阻害しないヒットテスト透過の視覚効果ビュー
@MainActor
private final class NonInteractiveHeaderVisualEffectView: NSVisualEffectView {
    /// マウスイベントを透過させ、背後のタイトルバー操作やウィンドウ移動を妨げないようにする
    /// - Parameter point: 判定対象の座標
    /// - Returns: 常に nil
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// 動的システムセパレータ色で 1pt の水平区切り線を描画するヒットテスト透過ビュー
@MainActor
private final class SettingsTitlebarSeparatorView: NSView {
    /// レイヤー更新ベースでシステムカラーを描画することを示す
    override var wantsUpdateLayer: Bool {
        true
    }

    /// 水平セパレータビューを初期化する
    /// - Parameter frameRect: 初期フレーム矩形
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) はサポートされていません")
    }

    /// 現在の外観（ライト／ダークモード）に対応するシステムセパレータ色をレイヤーへ反映する
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.separatorColor.cgColor
        }
    }

    /// ライトモード／ダークモード切替時にセパレータ色を即時再描画する
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// マウスイベントを透過させ、タイトルバー周辺の操作を妨げないようにする
    /// - Parameter point: 判定対象の座標
    /// - Returns: 常に nil
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// 右ペインの SwiftUI フォームを内包し、縦区切り線に厳密一致する統合タイトルバー背景帯と水平セパレータを描画するコンテナコントローラ
@MainActor
private final class SettingsDetailContainerViewController: NSViewController {
    /// 内包する SwiftUI 右ペイン設定フォームのホスティングコントローラ
    private let contentHostingController: NSViewController

    /// 右ペイン上部タイトルバー領域の背景帯（OS 標準の統合タイトルバーと同一マテリアル）
    let headerBackgroundView: NSVisualEffectView

    /// 右ペイン上部タイトルバー背景帯の直下に配置する 1pt の水平セパレータ
    let separatorView: NSView

    /// 右ペインコンテナを初期化する
    /// - Parameter contentHostingController: 右ペインに表示する SwiftUI ホスティングコントローラ
    init(contentHostingController: NSViewController) {
        self.contentHostingController = contentHostingController

        let backgroundView = NonInteractiveHeaderVisualEffectView()
        backgroundView.material = .titlebar
        backgroundView.blendingMode = .withinWindow
        backgroundView.state = .followsWindowActiveState
        self.headerBackgroundView = backgroundView

        self.separatorView = SettingsTitlebarSeparatorView(frame: .zero)

        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) はサポートされていません")
    }

    /// フルハイトの設定フォームと、右ペイン左端〜右端および上部セーフエリアへ制約されたタイトルバー背景帯・水平セパレータを構築する
    override func loadView() {
        let rootView = NSView()
        rootView.translatesAutoresizingMaskIntoConstraints = false
        self.view = rootView

        addChild(contentHostingController)
        let contentView = contentHostingController.view
        contentView.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(contentView)

        headerBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(headerBackgroundView)

        separatorView.translatesAutoresizingMaskIntoConstraints = false
        rootView.addSubview(separatorView)

        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: rootView.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),

            headerBackgroundView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            headerBackgroundView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            headerBackgroundView.topAnchor.constraint(equalTo: rootView.topAnchor),
            headerBackgroundView.bottomAnchor.constraint(equalTo: rootView.safeAreaLayoutGuide.topAnchor),

            separatorView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
            separatorView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
            separatorView.bottomAnchor.constraint(equalTo: headerBackgroundView.bottomAnchor),
            separatorView.heightAnchor.constraint(equalToConstant: 1)
        ])
    }
}

/// OS 標準の分割ウィンドウ構造（常時表示・固定幅サイドバー＋統合タイトルバー）で設定画面を構築するコントローラ
@MainActor
public final class SettingsSplitViewController: NSSplitViewController, NSToolbarDelegate {
    /// 設定ウィンドウ用ツールバーの識別子
    public static let toolbarIdentifier = NSToolbar.Identifier("dev.wintch.settings.toolbar")

    /// サイドバーと右ペインの境界に追従するトラッキングセパレータの識別子（Apple 標準識別子を使用）
    public static let sidebarTrackingSeparatorIdentifier: NSToolbarItem.Identifier = .sidebarTrackingSeparator

    /// 右ペインの最小横幅（macOS 26 の浮遊サイドバー外側マージンを考慮しつつ最小ウィンドウ幅を阻害しない下限）
    private static let detailMinimumThickness: CGFloat = 400

    /// 右ペインの SwiftUI コンテンツと上部統合タイトルバー背景帯を管理するコンテナ
    private let detailContainerViewController: SettingsDetailContainerViewController

    /// 左サイドバー用スプリット項目（テスト検証・状態参照用）
    public let sidebarSplitViewItem: NSSplitViewItem

    /// 右ペイン用スプリット項目（テスト検証・状態参照用）
    public let detailSplitViewItem: NSSplitViewItem

    /// 右ペイン上部タイトルバー領域の背景帯ビュー（テスト検証・状態参照用）
    public var detailHeaderBackgroundView: NSVisualEffectView {
        detailContainerViewController.headerBackgroundView
    }

    /// 右ペイン上部タイトルバー直下の水平セパレータビュー（テスト検証・状態参照用）
    public var detailHeaderSeparatorView: NSView {
        detailContainerViewController.separatorView
    }

    /// 設定画面の 2 ペインを OS 標準の NSSplitViewController として初期化する
    /// - Parameters:
    ///   - viewModel: 設定 ViewModel
    ///   - appIdentity: 表示するアプリ識別情報
    ///   - versionInfo: 表示するアプリバージョン情報
    public init(
        viewModel: SettingsViewModel,
        appIdentity: AppIdentity = .current,
        versionInfo: AppVersionInfo = .current
    ) {
        let sidebarHostingController = NSHostingController(
            rootView: SettingsSidebarView(viewModel: viewModel)
        )
        let detailHostingController = NSHostingController(
            rootView: SettingsDetailView(
                viewModel: viewModel,
                appIdentity: appIdentity,
                versionInfo: versionInfo
            )
        )
        // NSWindow 側の最小サイズ・初期サイズ制約と競合しないよう自動リサイズ伝播を無効化する
        sidebarHostingController.sizingOptions = []
        detailHostingController.sizingOptions = []

        // OS 標準のサイドバー項目として生成し、macOS 14/15 の半透明フルハイトおよび macOS 26 の浮遊角丸サイドバーを自動適用させる
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHostingController)
        sidebarItem.canCollapse = false
        sidebarItem.minimumThickness = SettingsView.sidebarWidth
        sidebarItem.maximumThickness = SettingsView.sidebarWidth
        sidebarItem.allowsFullHeightLayout = true

        let detailContainerViewController = SettingsDetailContainerViewController(
            contentHostingController: detailHostingController
        )
        let detailItem = NSSplitViewItem(viewController: detailContainerViewController)
        detailItem.canCollapse = false
        detailItem.minimumThickness = Self.detailMinimumThickness
        detailItem.allowsFullHeightLayout = true

        self.detailContainerViewController = detailContainerViewController
        self.sidebarSplitViewItem = sidebarItem
        self.detailSplitViewItem = detailItem

        super.init(nibName: nil, bundle: nil)

        addSplitViewItem(sidebarItem)
        addSplitViewItem(detailItem)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) はサポートされていません")
    }

    /// サイドバー境界に追従する統合タイトルバー用の NSToolbar を生成する
    /// サイドバー折りたたみボタン（.toggleSidebar）は意図的に含めず、常時表示を維持する
    /// - Returns: 構成済みの NSToolbar
    public func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    // MARK: - スプリットビューデリゲート

    /// いずれのペインも折りたたみを禁止し、左サイドバーの常時表示を保証する
    /// - Parameters:
    ///   - splitView: 対象のスプリットビュー
    ///   - subview: 折りたたみ可否を問い合わせる対象サブビュー
    /// - Returns: 常に false
    public override func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    // MARK: - ツールバーデリゲート

    /// ツールバーに許可する項目識別子一覧を返す
    /// - Parameter toolbar: 対象のツールバー
    /// - Returns: サイドバートラッキングセパレータのみの配列
    public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.sidebarTrackingSeparatorIdentifier]
    }

    /// ツールバーの既定項目識別子一覧を返す
    /// - Parameter toolbar: 対象のツールバー
    /// - Returns: サイドバートラッキングセパレータのみの配列
    public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.sidebarTrackingSeparatorIdentifier]
    }

    /// サイドバーと右ペインの区切り線に連動し、右ペイン上部へウィンドウタイトルを配置するトラッキングセパレータを生成する
    /// - Parameters:
    ///   - toolbar: 対象のツールバー
    ///   - itemIdentifier: 生成要求された項目識別子
    ///   - flag: 実際にツールバーへ挿入されるかどうか
    /// - Returns: 対応する NSTrackingSeparatorToolbarItem、対象外識別子の場合は nil
    public func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == Self.sidebarTrackingSeparatorIdentifier else { return nil }
        return NSTrackingSeparatorToolbarItem(
            identifier: itemIdentifier,
            splitView: splitView,
            dividerIndex: 0
        )
    }
}
