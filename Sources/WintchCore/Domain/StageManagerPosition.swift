import Foundation

/// ステージマネージャ型（通常スイッチャー／検索ランチャー）の画面端配置位置を表す設定値
public enum StageManagerPosition: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    /// 画面左端に配置（既定値・縦 1 列）
    case left
    /// 画面右端に配置（縦 1 列・左配置の水平ミラー）
    case right
    /// 画面上端に配置（横 1 列）
    case top
    /// 画面下端に配置（横 1 列）
    case bottom

    /// 未設定時または不正値フォールバック時の既定配置位置
    public static let `default`: StageManagerPosition = .left

    /// Identifiable 準拠のための一意識別子
    public var id: String { rawValue }

    /// 横 1 列レイアウト（上端または下端配置）を使用するかどうか
    public var isHorizontal: Bool {
        switch self {
        case .top, .bottom:
            true
        case .left, .right:
            false
        }
    }

    /// 縦 1 列レイアウト（左端または右端配置）を使用するかどうか
    public var isVertical: Bool {
        !isHorizontal
    }

    /// 縦 1 列レイアウトにおいて右端基準の水平ミラー配置を行うかどうか
    public var isTrailingAligned: Bool {
        self == .right
    }

    /// 設定画面・メニューバーの選択 UI に表示するラベル（互換用：日本語既定）
    public var displayName: String {
        displayName(in: .japanese)
    }

    /// 指定言語での配置位置ラベルを返す
    /// - Parameter language: 表示対象の解決済み言語
    /// - Returns: ローカライズ済みの配置位置ラベル
    public func displayName(in language: ResolvedAppLanguage) -> String {
        let strings = AppStrings(language: language)
        switch self {
        case .left:
            return strings.text(for: .stageManagerPositionLeft)
        case .right:
            return strings.text(for: .stageManagerPositionRight)
        case .top:
            return strings.text(for: .stageManagerPositionTop)
        case .bottom:
            return strings.text(for: .stageManagerPositionBottom)
        }
    }
}
