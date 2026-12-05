import SwiftUI

/// キャプチャ未取得・画面収録権限未許可時に表示するスケルトンスクリーンの密度スタイル
public enum WindowCaptureSkeletonStyle: Equatable, Sendable {
    /// 通常スイッチャー「キャプチャ表示型」やステージマネージャ型向けの標準レイアウト
    case standard
    /// 検索ランチャー「キャプチャ表示型」の小型プレビュー枠（80 × 50pt）向けのコンパクトレイアウト
    case compact
}

/// スケルトンスクリーンを描画するサーフェス種別
public enum WindowCaptureSkeletonSurface: Equatable, Sendable {
    /// 既存の角丸プレビュー枠内に配置するカード／リスト行向けサーフェス
    case card
    /// ステージマネージャ型の 3D パース付き独立カード向けサーフェス
    case stageManager
}

/// 外観モード・サーフェス・選択状態に応じたスケルトンスクリーンの配色パレット
internal struct WindowCaptureSkeletonPalette: Equatable, Sendable {
    /// ウィンドウ背景面のグレースケール値（0.0〜1.0）
    let canvasWhite: Double
    /// ウィンドウ背景面の不透明度
    let canvasOpacity: Double
    /// 上部タイトルバー背景のグレースケール値
    let titleBarWhite: Double
    /// 上部タイトルバー背景の不透明度
    let titleBarOpacity: Double
    /// 左サイドバー背景のグレースケール値
    let sidebarWhite: Double
    /// 左サイドバー背景の不透明度
    let sidebarOpacity: Double
    /// 区切り線のグレースケール値
    let dividerWhite: Double
    /// 区切り線の不透明度
    let dividerOpacity: Double
    /// 信号機風ドット 3 点のグレースケール値
    let trafficLightWhite: Double
    /// 信号機風ドット 3 点の不透明度
    let trafficLightOpacity: Double
    /// 見出し・タイトルバー用ダミーバーのグレースケール値
    let primaryBarWhite: Double
    /// 見出し・タイトルバー用ダミーバーの不透明度
    let primaryBarOpacity: Double
    /// 本文・サイドバー項目用ダミーバーのグレースケール値
    let secondaryBarWhite: Double
    /// 本文・サイドバー項目用ダミーバーの不透明度
    let secondaryBarOpacity: Double
    /// 下部コンテンツブロック面のグレースケール値
    let contentBlockWhite: Double
    /// 下部コンテンツブロック面の不透明度
    let contentBlockOpacity: Double

    /// ウィンドウ背景面の SwiftUI カラー
    var canvasColor: Color {
        Color(white: canvasWhite, opacity: canvasOpacity)
    }

    /// 上部タイトルバー背景の SwiftUI カラー
    var titleBarColor: Color {
        Color(white: titleBarWhite, opacity: titleBarOpacity)
    }

    /// 左サイドバー背景の SwiftUI カラー
    var sidebarColor: Color {
        Color(white: sidebarWhite, opacity: sidebarOpacity)
    }

    /// 区切り線の SwiftUI カラー
    var dividerColor: Color {
        Color(white: dividerWhite, opacity: dividerOpacity)
    }

    /// 信号機風ドット 3 点の SwiftUI カラー
    var trafficLightColor: Color {
        Color(white: trafficLightWhite, opacity: trafficLightOpacity)
    }

    /// 見出し・タイトルバー用ダミーバーの SwiftUI カラー
    var primaryBarColor: Color {
        Color(white: primaryBarWhite, opacity: primaryBarOpacity)
    }

    /// 本文・サイドバー項目用ダミーバーの SwiftUI カラー
    var secondaryBarColor: Color {
        Color(white: secondaryBarWhite, opacity: secondaryBarOpacity)
    }

    /// 下部コンテンツブロック面の SwiftUI カラー
    var contentBlockColor: Color {
        Color(white: contentBlockWhite, opacity: contentBlockOpacity)
    }

    /// 外観モード・サーフェス・選択状態に応じた配色パレットを解決する
    /// - Parameters:
    ///   - colorScheme: 現在のシステム外観モード（ライト／ダーク）
    ///   - surface: 描画先のサーフェス種別
    ///   - isOnSelectedBackground: 選択ハイライト背景上に配置されているかどうか
    /// - Returns: 各部位のコントラストを調整済みの配色パレット
    static func resolve(
        colorScheme: ColorScheme,
        surface: WindowCaptureSkeletonSurface,
        isOnSelectedBackground: Bool
    ) -> WindowCaptureSkeletonPalette {
        switch (colorScheme, surface) {
        case (.dark, .card):
            // 暗色プレビュー枠上でウィンドウ輪郭とダミー要素が落ち着いて浮かび上がる配色
            return WindowCaptureSkeletonPalette(
                canvasWhite: 1.0,
                canvasOpacity: isOnSelectedBackground ? 0.11 : 0.08,
                titleBarWhite: 1.0,
                titleBarOpacity: isOnSelectedBackground ? 0.17 : 0.13,
                sidebarWhite: 1.0,
                sidebarOpacity: isOnSelectedBackground ? 0.07 : 0.05,
                dividerWhite: 1.0,
                dividerOpacity: isOnSelectedBackground ? 0.18 : 0.14,
                trafficLightWhite: 1.0,
                trafficLightOpacity: isOnSelectedBackground ? 0.42 : 0.34,
                primaryBarWhite: 1.0,
                primaryBarOpacity: isOnSelectedBackground ? 0.30 : 0.24,
                secondaryBarWhite: 1.0,
                secondaryBarOpacity: isOnSelectedBackground ? 0.18 : 0.14,
                contentBlockWhite: 1.0,
                contentBlockOpacity: isOnSelectedBackground ? 0.12 : 0.09
            )

        case (.light, .card):
            // ライトモードでは明るいウィンドウ面と控えめな暗色ダミーバーで構成する
            return WindowCaptureSkeletonPalette(
                canvasWhite: 1.0,
                canvasOpacity: isOnSelectedBackground ? 0.78 : 0.68,
                titleBarWhite: 0.96,
                titleBarOpacity: isOnSelectedBackground ? 0.92 : 0.88,
                sidebarWhite: 0.92,
                sidebarOpacity: isOnSelectedBackground ? 0.65 : 0.56,
                dividerWhite: 0.0,
                dividerOpacity: isOnSelectedBackground ? 0.12 : 0.10,
                trafficLightWhite: 0.0,
                trafficLightOpacity: isOnSelectedBackground ? 0.26 : 0.22,
                primaryBarWhite: 0.0,
                primaryBarOpacity: isOnSelectedBackground ? 0.20 : 0.17,
                secondaryBarWhite: 0.0,
                secondaryBarOpacity: isOnSelectedBackground ? 0.12 : 0.10,
                contentBlockWhite: 0.0,
                contentBlockOpacity: isOnSelectedBackground ? 0.07 : 0.06
            )

        case (.dark, .stageManager):
            // 透過背景＋3D パース上でも 1 枚のダークウィンドウとして立体感を保つ配色
            return WindowCaptureSkeletonPalette(
                canvasWhite: 0.15,
                canvasOpacity: isOnSelectedBackground ? 0.78 : 0.68,
                titleBarWhite: 0.24,
                titleBarOpacity: isOnSelectedBackground ? 0.86 : 0.78,
                sidebarWhite: 0.19,
                sidebarOpacity: isOnSelectedBackground ? 0.62 : 0.52,
                dividerWhite: 1.0,
                dividerOpacity: isOnSelectedBackground ? 0.20 : 0.16,
                trafficLightWhite: 1.0,
                trafficLightOpacity: isOnSelectedBackground ? 0.42 : 0.34,
                primaryBarWhite: 1.0,
                primaryBarOpacity: isOnSelectedBackground ? 0.30 : 0.24,
                secondaryBarWhite: 1.0,
                secondaryBarOpacity: isOnSelectedBackground ? 0.18 : 0.14,
                contentBlockWhite: 1.0,
                contentBlockOpacity: isOnSelectedBackground ? 0.12 : 0.09
            )

        case (.light, .stageManager):
            // 透過背景＋3D パース上でも明るい macOS ウィンドウとして自然に視認できる配色
            return WindowCaptureSkeletonPalette(
                canvasWhite: 0.98,
                canvasOpacity: isOnSelectedBackground ? 0.86 : 0.78,
                titleBarWhite: 0.94,
                titleBarOpacity: isOnSelectedBackground ? 0.94 : 0.88,
                sidebarWhite: 0.91,
                sidebarOpacity: isOnSelectedBackground ? 0.74 : 0.65,
                dividerWhite: 0.0,
                dividerOpacity: isOnSelectedBackground ? 0.13 : 0.10,
                trafficLightWhite: 0.0,
                trafficLightOpacity: isOnSelectedBackground ? 0.26 : 0.22,
                primaryBarWhite: 0.0,
                primaryBarOpacity: isOnSelectedBackground ? 0.21 : 0.18,
                secondaryBarWhite: 0.0,
                secondaryBarOpacity: isOnSelectedBackground ? 0.12 : 0.10,
                contentBlockWhite: 0.0,
                contentBlockOpacity: isOnSelectedBackground ? 0.07 : 0.06
            )

        @unknown default:
            return WindowCaptureSkeletonPalette.resolve(
                colorScheme: .dark,
                surface: surface,
                isOnSelectedBackground: isOnSelectedBackground
            )
        }
    }
}

/// キャプチャ未取得・画面収録権限未許可時に表示する、静止型の macOS ウィンドウ風スケルトンスクリーンビュー
/// 外部依存やアニメーションを使わず、SwiftUI 標準図形のみで軽量にダミーウィンドウを描画する
public struct WindowCaptureSkeletonView: View {
    /// 現在の外観モード（ライト／ダーク切替の追従用）
    @Environment(\.colorScheme) private var colorScheme

    /// スケルトンの密度スタイル（標準／コンパクト）
    public let style: WindowCaptureSkeletonStyle

    /// 描画先のサーフェス種別
    public let surface: WindowCaptureSkeletonSurface

    /// 選択ハイライト背景上に表示されているかどうか
    public let isOnSelectedBackground: Bool

    /// スケルトンスクリーンビューを初期化する
    /// - Parameters:
    ///   - style: プレビュー枠サイズに応じた密度スタイル（既定値は `.standard`）
    ///   - surface: 描画先のサーフェス種別（既定値は `.card`）
    ///   - isOnSelectedBackground: 選択ハイライト背景上に配置されているか（既定値は `false`）
    public init(
        style: WindowCaptureSkeletonStyle = .standard,
        surface: WindowCaptureSkeletonSurface = .card,
        isOnSelectedBackground: Bool = false
    ) {
        self.style = style
        self.surface = surface
        self.isOnSelectedBackground = isOnSelectedBackground
    }

    /// 現在の環境と設定から解決した配色パレット
    private var palette: WindowCaptureSkeletonPalette {
        WindowCaptureSkeletonPalette.resolve(
            colorScheme: colorScheme,
            surface: surface,
            isOnSelectedBackground: isOnSelectedBackground
        )
    }

    /// ビューの本体構築
    public var body: some View {
        Group {
            switch style {
            case .standard:
                standardWindowSkeleton
            case .compact:
                compactWindowSkeleton
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvasColor)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 通常サイズ（キャプチャグリッド・ステージマネージャ型）向けの macOS ウィンドウ風スケルトン
    private var standardWindowSkeleton: some View {
        VStack(spacing: 0) {
            // 上部タイトルバー（信号機風ドット 3 点＋中央タイトルバー要素）
            HStack(spacing: 3.5) {
                trafficLightDots(diameter: 5, spacing: 3.5)

                Spacer(minLength: 8)

                Capsule(style: .continuous)
                    .fill(palette.primaryBarColor)
                    .frame(width: 56, height: 4.5)

                Spacer(minLength: 8)

                // 左端ドット群と視覚的バランスを取るためのダミースペーサ
                Color.clear
                    .frame(width: 22, height: 1)
            }
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(palette.titleBarColor)

            Rectangle()
                .fill(palette.dividerColor)
                .frame(height: 0.5)

            // 本文領域（左サイドバー＋右メインコンテンツ）
            HStack(spacing: 0) {
                // 左サイドバー風領域
                VStack(alignment: .leading, spacing: 6) {
                    Capsule(style: .continuous)
                        .fill(palette.primaryBarColor)
                        .frame(height: 4.5)
                        .padding(.trailing, 4)

                    Capsule(style: .continuous)
                        .fill(palette.secondaryBarColor)
                        .frame(height: 4)
                        .padding(.trailing, 10)

                    Capsule(style: .continuous)
                        .fill(palette.secondaryBarColor)
                        .frame(height: 4)
                        .padding(.trailing, 6)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 8)
                .frame(width: 44)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .background(palette.sidebarColor)

                Rectangle()
                    .fill(palette.dividerColor)
                    .frame(width: 0.5)

                // 右メインコンテンツ領域（見出し＋本文行＋2 カラムコンテンツブロック）
                VStack(alignment: .leading, spacing: 6) {
                    Capsule(style: .continuous)
                        .fill(palette.primaryBarColor)
                        .frame(height: 6)
                        .padding(.trailing, 42)

                    Capsule(style: .continuous)
                        .fill(palette.secondaryBarColor)
                        .frame(height: 4.5)
                        .padding(.trailing, 10)

                    Capsule(style: .continuous)
                        .fill(palette.secondaryBarColor)
                        .frame(height: 4.5)
                        .padding(.trailing, 26)

                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(palette.contentBlockColor)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(palette.contentBlockColor)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 小型サイズ（検索ランチャー「キャプチャ表示型」80 × 50pt）向けの簡略化ウィンドウ風スケルトン
    private var compactWindowSkeleton: some View {
        VStack(spacing: 0) {
            // 小型タイトルバー（極小の信号機風ドット 3 点＋短いタイトルバー要素）
            HStack(spacing: 2) {
                trafficLightDots(diameter: 2.5, spacing: 2)

                Spacer(minLength: 4)

                Capsule(style: .continuous)
                    .fill(palette.primaryBarColor)
                    .frame(width: 22, height: 2.5)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)
            .frame(height: 11)
            .background(palette.titleBarColor)

            Rectangle()
                .fill(palette.dividerColor)
                .frame(height: 0.5)

            // 潰れを防ぐため要素数を抑えた本文ダミーバー群
            VStack(alignment: .leading, spacing: 5) {
                Capsule(style: .continuous)
                    .fill(palette.primaryBarColor)
                    .frame(height: 4.5)
                    .padding(.trailing, 22)

                Capsule(style: .continuous)
                    .fill(palette.secondaryBarColor)
                    .frame(height: 3.5)
                    .padding(.trailing, 4)

                Capsule(style: .continuous)
                    .fill(palette.secondaryBarColor)
                    .frame(height: 3.5)
                    .padding(.trailing, 14)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// タイトルバー左端の信号機風ドット 3 点を軽量に描画する
    /// - Parameters:
    ///   - diameter: 各ドットの直径（ポイント）
    ///   - spacing: ドット間の水平間隔（ポイント）
    /// - Returns: 3 点横並びのドットビュー
    private func trafficLightDots(diameter: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Circle()
                .fill(palette.trafficLightColor)
                .frame(width: diameter, height: diameter)
            Circle()
                .fill(palette.trafficLightColor)
                .frame(width: diameter, height: diameter)
            Circle()
                .fill(palette.trafficLightColor)
                .frame(width: diameter, height: diameter)
        }
    }
}
