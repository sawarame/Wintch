import AppKit
import SwiftUI

/// 通知バッジの表示スタイル（リスト・見出し・大型アイコンオーバーレイ向け寸法プリセット）
public enum NotificationBadgeStyle: Equatable, Sendable {
    /// リスト見出し行・フラットリスト行・ランチャー起動候補行向けの標準インラインサイズ
    case inline
    /// キャプチャ表示型グリッドの上部アプリ見出し（高さ 20pt）向けのコンパクトサイズ
    case compactInline
    /// アイコン型グリッドの大型アプリアイコン右上オーバーレイ向けの Dock 風サイズ
    case iconOverlay

    /// バッジの固定高さ（ポイント）
    var height: CGFloat {
        switch self {
        case .inline:
            return 18
        case .compactInline:
            return 16
        case .iconOverlay:
            return 26
        }
    }

    /// 1 文字表示時に正円形状を保つ最小横幅（ポイント）
    var minWidth: CGFloat {
        height
    }

    /// 極端に長いバッジ文字列でレイアウトが崩れないようにする最大横幅（ポイント）
    var maxWidth: CGFloat {
        switch self {
        case .inline:
            return 48
        case .compactInline:
            return 42
        case .iconOverlay:
            return 64
        }
    }

    /// バッジ内ラベルのフォントサイズ（ポイント、Dock 風の上下余白を確保するため高さの約 55% に設定）
    var fontSize: CGFloat {
        switch self {
        case .inline:
            return 10
        case .compactInline:
            return 9
        case .iconOverlay:
            return 14
        }
    }

    /// バッジ内ラベルの左右余白（ポイント）
    var horizontalPadding: CGFloat {
        switch self {
        case .inline:
            return 5.5
        case .compactInline:
            return 4.5
        case .iconOverlay:
            return 7.5
        }
    }

    /// オーバーレイ表示時に背景アイコンとの立体分離を助けるドロップシャドウを付与するか
    var usesShadow: Bool {
        self == .iconOverlay
    }
}

/// 子ビューを自然幅のまま配置しつつ、指定した上限幅を超える場合のみ安全にクランプするレイアウト
/// （`frame(maxWidth:)` が親幅いっぱいへ貪欲に引き伸ばされるのを防ぎ、1 文字時の正円形状を保つ）
private struct MaxWidthClampingLayout: Layout {
    /// 許容する最大横幅（ポイント）
    let maxWidth: CGFloat

    /// 子ビューの自然サイズを計測し、最大横幅以内に収めた必要サイズを返す
    /// - Parameters:
    ///   - proposal: 親から提案されたサイズ
    ///   - subviews: 配置対象の子ビュー群
    ///   - cache: レイアウトキャッシュ
    /// - Returns: 上限幅でクランプされた確定サイズ
    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let clampedProposalWidth: CGFloat
        if let proposedWidth = proposal.width {
            clampedProposalWidth = min(proposedWidth, maxWidth)
        } else {
            clampedProposalWidth = maxWidth
        }
        let measured = subview.sizeThatFits(
            ProposedViewSize(width: clampedProposalWidth, height: proposal.height)
        )
        return CGSize(
            width: min(measured.width, clampedProposalWidth),
            height: measured.height
        )
    }

    /// 確定した境界サイズで子ビューを中央配置する
    /// - Parameters:
    ///   - bounds: 配置先の矩形領域
    ///   - proposal: 親から提案されたサイズ
    ///   - subviews: 配置対象の子ビュー群
    ///   - cache: レイアウトキャッシュ
    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

/// macOS 標準（Dock / Command + Tab）風の赤い丸／カプセル通知バッジを描画する共通ビュー
public struct NotificationBadgeView: View {
    /// 表示する通知バッジ文字列（例: "3", "99+", "•"）
    public let label: String

    /// 表示箇所に応じたサイズプリセット
    public let style: NotificationBadgeStyle

    /// 選択中行（アクセントカラー背景）上に配置されているかどうか
    public let isOnSelectedBackground: Bool

    /// 通知バッジビューを初期化する
    /// - Parameters:
    ///   - label: 表示する通知バッジ文字列
    ///   - style: 表示箇所に応じたサイズプリセット（既定値は `.inline`）
    ///   - isOnSelectedBackground: 選択背景上に配置する場合は `true`（既定値は `false`）
    public init(
        label: String,
        style: NotificationBadgeStyle = .inline,
        isOnSelectedBackground: Bool = false
    ) {
        self.label = label
        self.style = style
        self.isOnSelectedBackground = isOnSelectedBackground
    }

    /// ビューの本体構築
    public var body: some View {
        MaxWidthClampingLayout(maxWidth: style.maxWidth) {
            Text(label)
                .font(.system(size: style.fontSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, style.horizontalPadding)
                .frame(minWidth: style.minWidth, minHeight: style.height, maxHeight: style.height)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color(nsColor: .systemRed))
                )
                .overlay {
                    // 選択中行のアクセントカラー背景上でのみ輪郭が溶け込まないよう控えめな縁取りを添える
                    if isOnSelectedBackground {
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(0.70), lineWidth: 1)
                    }
                }
        }
        .shadow(
            color: style.usesShadow ? .black.opacity(0.30) : .clear,
            radius: style.usesShadow ? 2 : 0,
            x: 0,
            y: style.usesShadow ? 1 : 0
        )
        .layoutPriority(1)
        .accessibilityLabel(label)
    }
}
