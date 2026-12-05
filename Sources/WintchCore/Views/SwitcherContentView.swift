import SwiftUI

/// スイッチャーパネル内のルートコンテナビュー
/// 通常モード時は選択中の表示形式（リスト型／アイコン型／キャプチャ表示型／ステージマネージャ型）に応じたビューを描画し、
/// 検索ランチャー時はリスト型・キャプチャ表示型（サムネイル付き縦型リスト）・ステージマネージャ型に応じたビューを描画する
public struct SwitcherContentView: View {
    /// スイッチャーの状態管理を行う ViewModel
    private let viewModel: SwitcherViewModel

    /// コンテンツサイズ変化時にパネル側へリサイズを通知するコールバック
    private let onContentSizeChanged: ((CGSize) -> Void)?

    /// コンテンツビューを初期化する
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

    /// 現在の表示モードでステージマネージャ型を使用中かどうか
    private var usesStageManagerStyle: Bool {
        switch viewModel.mode {
        case .normal:
            viewModel.normalDisplayStyle == .stageManager
        case .launcher:
            viewModel.launcherDisplayStyle == .stageManager
        case .inactive:
            false
        }
    }

    /// 現在のモードと表示形式に応じて表示ビューを切り替える本体構築
    public var body: some View {
        Group {
            if usesStageManagerStyle {
                SwitcherStageManagerView(
                    viewModel: viewModel,
                    onContentSizeChanged: onContentSizeChanged
                )
            } else if viewModel.usesGridLayoutForCurrentMode {
                // 通常スイッチャーのアイコン型・キャプチャ表示型はグルーピング ON/OFF ともに固定グリッドで表示する
                switch viewModel.normalDisplayStyle {
                case .icon:
                    SwitcherIconGridView(
                        viewModel: viewModel,
                        onContentSizeChanged: onContentSizeChanged
                    )
                case .capture:
                    SwitcherCaptureGridView(
                        viewModel: viewModel,
                        onContentSizeChanged: onContentSizeChanged
                    )
                case .list, .stageManager:
                    SwitcherListView(
                        viewModel: viewModel,
                        onContentSizeChanged: onContentSizeChanged
                    )
                }
            } else {
                SwitcherListView(
                    viewModel: viewModel,
                    onContentSizeChanged: onContentSizeChanged
                )
            }
        }
    }
}
