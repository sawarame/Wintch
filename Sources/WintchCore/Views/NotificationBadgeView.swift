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
            return 16
        case .compactInline:
            return 15
        case .iconOverlay:
            return 18
        }
    }

    /// 1 文字表示時に正円に近い形状を保つ最小横幅（ポイント）
    var minWidth: CGFloat {
        height
    }

    /// 極端に長いバッジ文字列でレイアウトが崩れないようにする最大横幅（ポイント）
    var maxWidth: CGFloat {
        switch self {
        case .inline:
            return 44
        case .compactInline:
            return 40
        case .iconOverlay:
            return 48
        }
    }

    /// バッジ内ラベルのフォントサイズ（ポイント）
    var fontSize: CGFloat {
        switch self {
        case .inline:
            return 10
        case .compactInline:
            return 9.5
        case .iconOverlay:
            return 10.5
        }
    }

    /// バッジ内ラベルの左右余白（ポイント）
    var horizontalPadding: CGFloat {
        switch self {
        case .inline:
            return 4.5
        case .compactInline:
            return 4
        case .iconOverlay:
            return 5
        }
    }

    /// オーバーレイ表示時に背景アイコンとの立体分離を助けるドロップシャドウを付与するか
    var usesShadow: Bool {
        self == .iconOverlay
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
        Text(label)
            .font(.system(size: style.fontSize, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, style.horizontalPadding)
            .frame(minWidth: style.minWidth, minHeight: style.height, maxHeight: style.height)
            .frame(maxWidth: style.maxWidth)
            .background(
                Capsule(style: .continuous)
                    .fill(Color(nsColor: .systemRed))
            )
            .overlay {
                // 選択中行のアクセントカラー背景やアイコン上でもバッジ輪郭を明瞭に識別できる縁取り
                Capsule(style: .continuous)
                    .strokeBorder(
                        .white.opacity(isOnSelectedBackground ? 0.72 : (style == .iconOverlay ? 0.35 : 0.22)),
                        lineWidth: isOnSelectedBackground ? 1 : 0.75
                    )
            }
            .shadow(
                color: style.usesShadow ? .black.opacity(0.28) : .clear,
                radius: style.usesShadow ? 1.5 : 0,
                x: 0,
                y: style.usesShadow ? 1 : 0
            )
            .layoutPriority(1)
            .accessibilityLabel(label)
    }
}
