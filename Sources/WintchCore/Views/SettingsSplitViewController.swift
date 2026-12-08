import AppKit
import SwiftUI

/// OS 標準の分割ウィンドウ構造（常時表示・固定幅サイドバー＋統合タイトルバー）で設定画面を構築するコントローラ
@MainActor
public final class SettingsSplitViewController: NSSplitViewController, NSToolbarDelegate {
    /// 設定ウィンドウ用ツールバーの識別子
    public static let toolbarIdentifier = NSToolbar.Identifier("dev.wintch.settings.toolbar")

    /// サイドバーと右ペインの境界に追従するトラッキングセパレータの識別子
    public static let sidebarTrackingSeparatorIdentifier = NSToolbarItem.Identifier(
        "dev.wintch.settings.sidebarTrackingSeparator"
    )

    /// 右ペインの最小横幅（macOS 26 の浮遊サイドバー外側マージンを考慮しつつ最小ウィンドウ幅を阻害しない下限）
    private static let detailMinimumThickness: CGFloat = 400

    /// 左サイドバー用スプリット項目（テスト検証・状態参照用）
    public let sidebarSplitViewItem: NSSplitViewItem

    /// 右ペイン用スプリット項目（テスト検証・状態参照用）
    public let detailSplitViewItem: NSSplitViewItem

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

        let detailItem = NSSplitViewItem(viewController: detailHostingController)
        detailItem.canCollapse = false
        detailItem.minimumThickness = Self.detailMinimumThickness
        detailItem.allowsFullHeightLayout = true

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

    // MARK: - NSSplitViewDelegate

    /// いずれのペインも折りたたみを禁止し、左サイドバーの常時表示を保証する
    /// - Parameters:
    ///   - splitView: 対象のスプリットビュー
    ///   - subview: 折りたたみ可否を問い合わせる対象サブビュー
    /// - Returns: 常に false
    public override func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        false
    }

    // MARK: - NSToolbarDelegate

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
