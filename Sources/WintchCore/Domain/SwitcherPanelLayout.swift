import CoreGraphics

/// スイッチャー／検索ランチャーパネルのディスプレイに対する配置スタイル
public enum SwitcherPanelVerticalPlacement: Equatable, Sendable {
    /// ディスプレイ上部寄りにパネル上端を配置し、下方向へ広く一覧を表示するモード（水平中央）
    case upperAnchored
    /// ディスプレイ有効領域の中央に配置するモード（通常スイッチャーのアイコン型・キャプチャ表示型）
    case centered
    /// ディスプレイ有効領域の左端・縦中央に配置するモード（通常スイッチャーのステージマネージャ型・左配置）
    case leftCentered
    /// ディスプレイ有効領域の左端・上寄せ上端固定で配置するモード（検索ランチャーのステージマネージャ型・左配置）
    case leftUpperAnchored
    /// ディスプレイ有効領域の右端・縦中央に配置するモード（通常スイッチャーのステージマネージャ型・右配置）
    case rightCentered
    /// ディスプレイ有効領域の右端・上寄せ上端固定で配置するモード（検索ランチャーのステージマネージャ型・右配置）
    case rightUpperAnchored
    /// ディスプレイ有効領域の上端・水平中央に配置するモード（ステージマネージャ型・上配置）
    case topCentered
    /// ディスプレイ有効領域の下端・水平中央に配置するモード（ステージマネージャ型・下配置）
    case bottomCentered

    /// 水平方向を画面左端アンカーで配置・リサイズするスタイルかどうか
    public var isLeftAnchored: Bool {
        switch self {
        case .leftCentered, .leftUpperAnchored:
            true
        case .upperAnchored, .centered, .rightCentered, .rightUpperAnchored, .topCentered, .bottomCentered:
            false
        }
    }

    /// 水平方向を画面右端アンカーで配置・リサイズするスタイルかどうか
    public var isRightAnchored: Bool {
        switch self {
        case .rightCentered, .rightUpperAnchored:
            true
        case .upperAnchored, .centered, .leftCentered, .leftUpperAnchored, .topCentered, .bottomCentered:
            false
        }
    }

    /// 垂直方向を画面下端アンカーで配置・リサイズするスタイルかどうか
    public var isBottomAnchoredOnResize: Bool {
        self == .bottomCentered
    }

    /// ステージマネージャ型（4 辺のいずれかへ密着配置する透過背景スタイル）かどうか
    public var isStageManagerEdgeAnchored: Bool {
        switch self {
        case .leftCentered, .leftUpperAnchored, .rightCentered, .rightUpperAnchored, .topCentered, .bottomCentered:
            true
        case .upperAnchored, .centered:
            false
        }
    }

    /// リサイズ時に垂直方向の中央座標を維持するスタイルかどうか（通常スイッチャーのアイコン型・キャプチャ表示型・左右ステージマネージャ型）
    public var isVerticallyCenteredOnResize: Bool {
        switch self {
        case .centered, .leftCentered, .rightCentered:
            true
        case .upperAnchored, .leftUpperAnchored, .rightUpperAnchored, .topCentered, .bottomCentered:
            false
        }
    }
}

/// スイッチャー／検索ランチャーパネルの垂直配置判定・座標計算・パネル横幅／一覧最大高さ算出を行う純粋ロジック群
public enum SwitcherPanelLayout {
    /// リスト表示パネルの基準とするディスプレイ有効幅比率
    public static let listWidthScreenRatio: CGFloat = 0.50

    /// リスト表示パネルの標準的な最小目標横幅（ポイント）
    public static let minListPanelWidth: CGFloat = 680

    /// リスト表示パネルの最大横幅上限（ポイント）
    public static let maxListPanelWidth: CGFloat = 800

    /// リスト表示パネルがディスプレイ有効幅に対して占有可能な最大比率（狭い画面での画面外はみ出し防止）
    public static let maxListScreenWidthRatio: CGFloat = 0.85

    /// 極小ディスプレイ時でもリスト表示が破綻しないように保護する絶対最小横幅（ポイント）
    public static let absoluteMinListPanelWidth: CGFloat = 320

    /// 上寄せ配置時にディスプレイ有効高さに対して確保する上端オフセット比率
    public static let upperTopOffsetRatio: CGFloat = 0.14

    /// 上寄せ配置時に確保する上端オフセットの最小値（ポイント）
    public static let minUpperTopOffset: CGFloat = 32

    /// 上寄せ配置時にディスプレイ有効高さに対して確保する下端余白比率
    public static let upperBottomMarginRatio: CGFloat = 0.10

    /// 上寄せ配置時に確保する下端余白の最小値（ポイント）
    public static let minUpperBottomMargin: CGFloat = 24

    /// 検索ランチャーの検索入力ヘッダおよび区切り線のために予約する高さ（ポイント）
    public static let searchHeaderReservedHeight: CGFloat = 50

    /// 画面収録権限未許可バナーおよび区切り線のために予約する高さ（ポイント）
    public static let permissionBannerReservedHeight: CGFloat = 56

    /// スクロール領域として最低限確保する高さの下限（ポイント）
    public static let minScrollHeight: CGFloat = 220

    /// 標準パネル（リスト型・キャプチャ表示型・検索ランチャー）の外枠連続角丸半径（ポイント）
    public static let standardPanelCornerRadius: CGFloat = 14

    /// 通常スイッチャーのアイコン型パネル（macOS Command+Tab 風）の外枠連続角丸半径（ポイント）
    public static let iconPanelCornerRadius: CGFloat = 30

    /// 中央配置のアイコン型グリッドにおけるディスプレイ有効高さ比率
    public static let centeredIconGridHeightRatio: CGFloat = 0.72

    /// 中央配置のアイコン型グリッドにおける上下安全余白の基準値（ポイント）
    public static let centeredIconGridVerticalMargin: CGFloat = 24

    /// 従来の中央配置キャプチャ表示型グリッドにおけるディスプレイ有効高さ比率
    public static let centeredCaptureGridHeightRatio: CGFloat = 0.72

    /// 従来の中央配置キャプチャ表示型グリッドにおける最大スクロール高さ上限（ポイント）
    public static let centeredCaptureGridMaxScrollHeight: CGFloat = 560

    /// ステージマネージャ型サイドパネルの標準横幅（ポイント：左余白＋カード列＋右端フェード余白）
    public static let stageManagerPanelWidth: CGFloat = 248

    /// 極小ディスプレイ時でもステージマネージャ型パネルが破綻しない最小横幅（ポイント）
    public static let absoluteMinStageManagerPanelWidth: CGFloat = 200

    /// ステージマネージャ型サイドパネルのディスプレイ有効領域端からの余白（ポイント・背景グラデーションを画面端へ密着させるため 0）
    public static let stageManagerLeftMargin: CGFloat = 0

    /// ステージマネージャ型サイドパネルの上下安全余白の基準値（ポイント）
    public static let stageManagerVerticalMargin: CGFloat = 24

    /// ステージマネージャ型上下配置パネルの左右安全余白の基準値（ポイント）
    public static let stageManagerHorizontalMargin: CGFloat = 24

    /// ステージマネージャ型上下配置時の検索バー最小横幅（ポイント）
    public static let minStageManagerHorizontalSearchBarWidth: CGFloat = 340

    /// ステージマネージャ型上下配置時の検索バー最大横幅（ポイント）
    public static let maxStageManagerHorizontalSearchBarWidth: CGFloat = 460

    /// 現在の表示モード・通常スイッチャー表示形式・検索ランチャー表示形式・グルーピング設定・ステージマネージャ配置位置からパネルの配置スタイルを決定する
    /// - Parameters:
    ///   - mode: 現在のスイッチャー表示モード
    ///   - normalDisplayStyle: 通常スイッチャーの表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの表示形式（既定値は `.list`）
    ///   - isNormalSwitcherGroupedByApp: 通常スイッチャーでアプリごとのグルーピングが有効か（互換引数）
    ///   - normalStageManagerPosition: 通常スイッチャーのステージマネージャ配置位置（既定値は `.left`）
    ///   - launcherStageManagerPosition: 検索ランチャーのステージマネージャ配置位置（既定値は `.left`）
    /// - Returns: 適用するパネルの配置スタイル
    public static func verticalPlacement(
        mode: SwitcherMode,
        normalDisplayStyle: SwitcherDisplayStyle,
        launcherDisplayStyle: LauncherDisplayStyle = .list,
        isNormalSwitcherGroupedByApp: Bool,
        normalStageManagerPosition: StageManagerPosition = .left,
        launcherStageManagerPosition: StageManagerPosition = .left
    ) -> SwitcherPanelVerticalPlacement {
        switch mode {
        case .normal:
            switch normalDisplayStyle {
            case .icon, .capture:
                // 通常スイッチャーのアイコン型・キャプチャ表示型はグルーピング ON/OFF ともにディスプレイ中央に配置する
                return .centered
            case .stageManager:
                switch normalStageManagerPosition {
                case .left:
                    return .leftCentered
                case .right:
                    return .rightCentered
                case .top:
                    return .topCentered
                case .bottom:
                    return .bottomCentered
                }
            case .list:
                return .upperAnchored
            }
        case .launcher:
            if launcherDisplayStyle == .stageManager {
                switch launcherStageManagerPosition {
                case .left:
                    return .leftUpperAnchored
                case .right:
                    return .rightUpperAnchored
                case .top:
                    return .topCentered
                case .bottom:
                    return .bottomCentered
                }
            }
            return .upperAnchored
        case .inactive:
            return .upperAnchored
        }
    }

    /// 現在の表示モード・通常スイッチャー表示形式・検索ランチャー表示形式からパネル外枠の連続角丸半径を決定する
    /// - Parameters:
    ///   - mode: 現在のスイッチャー表示モード
    ///   - normalDisplayStyle: 通常スイッチャーの表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの表示形式（既定値は `.list`）
    /// - Returns: パネル外枠および `NSHostingView` レイヤーに適用する連続角丸半径（ポイント、透過背景時は `0`）
    public static func panelCornerRadius(
        mode: SwitcherMode,
        normalDisplayStyle: SwitcherDisplayStyle,
        launcherDisplayStyle: LauncherDisplayStyle = .list
    ) -> CGFloat {
        switch mode {
        case .normal:
            switch normalDisplayStyle {
            case .icon:
                return iconPanelCornerRadius
            case .stageManager:
                return 0
            case .list, .capture:
                return standardPanelCornerRadius
            }
        case .launcher:
            return launcherDisplayStyle == .stageManager ? 0 : standardPanelCornerRadius
        case .inactive:
            return standardPanelCornerRadius
        }
    }

    /// リスト表示パネル（通常スイッチャー縦型リストおよび検索ランチャー）の横幅をディスプレイ有効幅に応じて算出する
    /// - Parameter availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    /// - Returns: 画面幅比率と上下限に基づき安全にクランプされたパネル横幅（整数ポイント）
    public static func listPanelWidth(availableScreenWidth: CGFloat) -> CGFloat {
        guard availableScreenWidth > 0 else { return minListPanelWidth }
        let proportional = availableScreenWidth * listWidthScreenRatio
        let preferredWidth = min(max(proportional, minListPanelWidth), maxListPanelWidth)
        let screenCap = availableScreenWidth * maxListScreenWidthRatio
        let safeFloor = min(absoluteMinListPanelWidth, availableScreenWidth)
        return max(min(preferredWidth, screenCap), safeFloor).rounded()
    }

    /// 上寄せ配置時にディスプレイ有効領域の上端から空けるオフセット距離を算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: ディスプレイ上端からパネル上端までのオフセット距離（ポイント）
    public static func upperTopOffset(for availableScreenHeight: CGFloat) -> CGFloat {
        guard availableScreenHeight > 0 else { return 0 }
        let proportional = availableScreenHeight * upperTopOffsetRatio
        // 極小ディスプレイでも上端余白が画面の 1/4 を圧迫しないよう上限をクランプする
        return min(max(proportional, minUpperTopOffset), availableScreenHeight * 0.25)
    }

    /// 上寄せ配置時にディスプレイ有効領域の下端に確保する最低余白を算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: パネル下端からディスプレイ有効下端までの余白（ポイント）
    public static func upperBottomMargin(for availableScreenHeight: CGFloat) -> CGFloat {
        guard availableScreenHeight > 0 else { return 0 }
        let proportional = availableScreenHeight * upperBottomMarginRatio
        // 極小ディスプレイでも下端余白が画面の 1/5 を圧迫しないよう上限をクランプする
        return min(max(proportional, minUpperBottomMargin), availableScreenHeight * 0.20)
    }

    /// 上寄せ配置時にパネル全体として使用可能な最大高さを算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: 上端オフセットと下端余白を除いたパネル最大高さ（ポイント）
    public static func maxUpperAnchoredPanelHeight(availableScreenHeight: CGFloat) -> CGFloat {
        let usableHeight = availableScreenHeight
            - upperTopOffset(for: availableScreenHeight)
            - upperBottomMargin(for: availableScreenHeight)
        let floorHeight = min(minScrollHeight, max(availableScreenHeight, 48))
        return max(usableHeight, floorHeight)
    }

    /// リスト表示パネル（通常スイッチャー縦型リストおよび検索ランチャー）のスクロール領域最大高さを算出する
    /// - Parameters:
    ///   - availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    ///   - hasSearchHeader: 検索入力ヘッダを表示中かどうか
    ///   - hasPermissionBanner: 画面収録権限未許可バナーを表示中かどうか
    /// - Returns: リストの ScrollView に適用する最大高さ（ポイント）
    public static func maxListScrollHeight(
        availableScreenHeight: CGFloat,
        hasSearchHeader: Bool,
        hasPermissionBanner: Bool
    ) -> CGFloat {
        let maxPanelHeight = maxUpperAnchoredPanelHeight(availableScreenHeight: availableScreenHeight)
        let reservedHeaderHeight = (hasSearchHeader ? searchHeaderReservedHeight : 0)
            + (hasPermissionBanner ? permissionBannerReservedHeight : 0)
        let floorHeight = min(minScrollHeight, max(availableScreenHeight - reservedHeaderHeight, 48))
        return max(maxPanelHeight - reservedHeaderHeight, floorHeight)
    }

    /// 中央配置のアイコン型グリッド（グルーピング ON/OFF 共通）におけるスクロール領域最大高さを算出する
    /// 有効高さの 72% を基準に最小 `minScrollHeight`（220pt）を確保しつつ、画面上下の安全余白内に収まるようクランプする
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: アイコングリッドの ScrollView に適用する最大高さ（ポイント）
    public static func maxIconGridScrollHeight(availableScreenHeight: CGFloat) -> CGFloat {
        guard availableScreenHeight > 0 else { return 48 }
        // 極小ディスプレイでも上下余白が画面高さの 20% を圧迫しないよう上限をクランプする
        let verticalMargin = min(centeredIconGridVerticalMargin, availableScreenHeight * 0.10)
        let maxUsableHeight = max(availableScreenHeight - verticalMargin * 2, 0)
        guard maxUsableHeight >= minScrollHeight else {
            return max(maxUsableHeight, min(availableScreenHeight, 48))
        }
        let proportional = availableScreenHeight * centeredIconGridHeightRatio
        return min(max(proportional, minScrollHeight), maxUsableHeight)
    }

    /// 中央配置のキャプチャ表示型グリッド（グルーピング ON/OFF 共通）におけるスクロール領域最大高さを算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: キャプチャグリッドの ScrollView に適用する最大高さ（ポイント）
    public static func maxCenteredCaptureGridScrollHeight(availableScreenHeight: CGFloat) -> CGFloat {
        min(
            max(availableScreenHeight * centeredCaptureGridHeightRatio, minScrollHeight),
            centeredCaptureGridMaxScrollHeight
        )
    }

    /// ステージマネージャ型左サイドパネルの横幅をディスプレイ有効幅に応じて算出する
    /// - Parameter availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    /// - Returns: 狭いディスプレイでも画面外へはみ出さないようクランプされたパネル横幅（整数ポイント）
    public static func stageManagerPanelWidth(availableScreenWidth: CGFloat) -> CGFloat {
        guard availableScreenWidth > 0 else { return stageManagerPanelWidth }
        let screenCap = availableScreenWidth * maxListScreenWidthRatio
        let safeFloor = min(absoluteMinStageManagerPanelWidth, availableScreenWidth)
        return max(min(stageManagerPanelWidth, screenCap), safeFloor).rounded()
    }

    /// ステージマネージャ型サイドパネルの上下安全余白を算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: パネル上下それぞれに確保する余白（ポイント）
    public static func stageManagerVerticalMargin(for availableScreenHeight: CGFloat) -> CGFloat {
        guard availableScreenHeight > 0 else { return 0 }
        // 極小ディスプレイでも上下余白が画面高さの 20% を圧迫しないよう上限をクランプする
        return min(stageManagerVerticalMargin, availableScreenHeight * 0.10)
    }

    /// ステージマネージャ型サイドパネル全体として使用可能な最大高さを算出する
    /// - Parameter availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    /// - Returns: 上下余白を除いたパネル最大高さ（ポイント）
    public static func maxStageManagerPanelHeight(availableScreenHeight: CGFloat) -> CGFloat {
        let margin = stageManagerVerticalMargin(for: availableScreenHeight)
        let usableHeight = availableScreenHeight - margin * 2
        let floorHeight = min(minScrollHeight, max(availableScreenHeight, 48))
        return max(usableHeight, floorHeight)
    }

    /// ステージマネージャ型サイドパネルのスクロール領域最大高さを算出する
    /// - Parameters:
    ///   - availableScreenHeight: アクティブディスプレイの有効高さ（ポイント）
    ///   - hasSearchHeader: 検索入力ヘッダを表示中かどうか
    ///   - hasPermissionBanner: 画面収録権限未許可バナーを表示中かどうか
    /// - Returns: ステージマネージャ一覧の ScrollView に適用する最大高さ（ポイント）
    public static func maxStageManagerScrollHeight(
        availableScreenHeight: CGFloat,
        hasSearchHeader: Bool,
        hasPermissionBanner: Bool
    ) -> CGFloat {
        let maxPanelHeight = maxStageManagerPanelHeight(availableScreenHeight: availableScreenHeight)
        let reservedHeaderHeight = (hasSearchHeader ? searchHeaderReservedHeight : 0)
            + (hasPermissionBanner ? permissionBannerReservedHeight : 0)
        let floorHeight = min(minScrollHeight, max(availableScreenHeight - reservedHeaderHeight, 48))
        return max(maxPanelHeight - reservedHeaderHeight, floorHeight)
    }

    /// ステージマネージャ型上下配置パネルの左右安全余白を算出する
    /// - Parameter availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    /// - Returns: パネル左右それぞれに確保する余白（ポイント）
    public static func stageManagerHorizontalMargin(for availableScreenWidth: CGFloat) -> CGFloat {
        guard availableScreenWidth > 0 else { return 0 }
        // 極小ディスプレイでも左右余白が画面幅の 20% を圧迫しないよう上限をクランプする
        return min(stageManagerHorizontalMargin, availableScreenWidth * 0.10)
    }

    /// ステージマネージャ型上下配置パネルの横スクロール／ドラムロール領域として使用可能な最大横幅を算出する
    /// - Parameter availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    /// - Returns: 左右安全余白を除いた最大横幅（整数ポイント）
    public static func maxStageManagerHorizontalScrollWidth(availableScreenWidth: CGFloat) -> CGFloat {
        let margin = stageManagerHorizontalMargin(for: availableScreenWidth)
        let usableWidth = availableScreenWidth - margin * 2
        let floorWidth = min(absoluteMinStageManagerPanelWidth, max(availableScreenWidth, 48))
        return max(usableWidth, floorWidth).rounded()
    }

    /// ステージマネージャ型上下配置時の検索バーおよび補助バナーの推奨横幅を算出する
    /// - Parameter availableScreenWidth: アクティブディスプレイの有効横幅（ポイント）
    /// - Returns: 狭いディスプレイでもはみ出さないようクランプされた横幅（整数ポイント）
    public static func stageManagerHorizontalSearchBarWidth(availableScreenWidth: CGFloat) -> CGFloat {
        let maxUsable = max(maxStageManagerHorizontalScrollWidth(availableScreenWidth: availableScreenWidth) - 28, 160)
        guard availableScreenWidth > 0 else { return minStageManagerHorizontalSearchBarWidth }
        let proportional = availableScreenWidth * 0.34
        let preferred = min(
            max(proportional, minStageManagerHorizontalSearchBarWidth),
            maxStageManagerHorizontalSearchBarWidth
        )
        return min(preferred, maxUsable).rounded()
    }

    /// パネルサイズ・配置先ディスプレイ有効領域・配置スタイルからパネルの左下原点座標を算出する
    /// - Parameters:
    ///   - panelSize: 配置対象パネルの幅・高さ
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域（AppKit グローバル座標系）
    ///   - placement: 適用するパネル配置スタイル
    /// - Returns: 画面外へのはみ出しを防いでクランプされた左下原点座標
    public static func panelOrigin(
        panelSize: CGSize,
        in visibleFrame: CGRect,
        placement: SwitcherPanelVerticalPlacement
    ) -> CGPoint {
        let centered = WindowPlacement.centeredOrigin(windowSize: panelSize, in: visibleFrame)
        switch placement {
        case .centered:
            return centered
        case .upperAnchored:
            let topOffset = upperTopOffset(for: visibleFrame.height)
            let idealTopY = visibleFrame.maxY - topOffset
            let idealOriginY = idealTopY - panelSize.height

            let clampedY: CGFloat
            if panelSize.height >= visibleFrame.height {
                // パネル高さが有効領域を超える場合でも上端がメニューバー下に収まるよう調整する
                clampedY = visibleFrame.maxY - panelSize.height
            } else {
                let maxY = visibleFrame.maxY - panelSize.height
                clampedY = min(max(idealOriginY, visibleFrame.minY), maxY)
            }

            return CGPoint(x: centered.x, y: clampedY)
        case .leftCentered:
            let clampedX = clampedLeftOriginX(panelWidth: panelSize.width, in: visibleFrame)
            return CGPoint(x: clampedX, y: centered.y)
        case .leftUpperAnchored:
            let clampedX = clampedLeftOriginX(panelWidth: panelSize.width, in: visibleFrame)
            let clampedY = clampedStageManagerUpperOriginY(panelHeight: panelSize.height, in: visibleFrame)
            return CGPoint(x: clampedX, y: clampedY)
        case .rightCentered:
            let clampedX = clampedRightOriginX(panelWidth: panelSize.width, in: visibleFrame)
            return CGPoint(x: clampedX, y: centered.y)
        case .rightUpperAnchored:
            let clampedX = clampedRightOriginX(panelWidth: panelSize.width, in: visibleFrame)
            let clampedY = clampedStageManagerUpperOriginY(panelHeight: panelSize.height, in: visibleFrame)
            return CGPoint(x: clampedX, y: clampedY)
        case .topCentered:
            let clampedY = clampedTopOriginY(panelHeight: panelSize.height, in: visibleFrame)
            return CGPoint(x: centered.x, y: clampedY)
        case .bottomCentered:
            let clampedY = clampedBottomOriginY(panelHeight: panelSize.height, in: visibleFrame)
            return CGPoint(x: centered.x, y: clampedY)
        }
    }

    /// 画面左端余白を考慮しつつ有効領域内へ収まる左端原点 X 座標を算出する
    /// - Parameters:
    ///   - panelWidth: パネルの横幅（ポイント）
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    /// - Returns: クランプ済みの X 座標
    private static func clampedLeftOriginX(panelWidth: CGFloat, in visibleFrame: CGRect) -> CGFloat {
        if panelWidth >= visibleFrame.width {
            return visibleFrame.minX
        }
        let idealX = visibleFrame.minX + stageManagerLeftMargin
        let maxX = visibleFrame.maxX - panelWidth
        return min(max(idealX, visibleFrame.minX), maxX)
    }

    /// 画面右端余白を考慮しつつ有効領域内へ収まる右端密着原点 X 座標を算出する
    /// - Parameters:
    ///   - panelWidth: パネルの横幅（ポイント）
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    /// - Returns: クランプ済みの X 座標
    private static func clampedRightOriginX(panelWidth: CGFloat, in visibleFrame: CGRect) -> CGFloat {
        if panelWidth >= visibleFrame.width {
            return visibleFrame.minX
        }
        let idealX = visibleFrame.maxX - panelWidth - stageManagerLeftMargin
        let maxX = visibleFrame.maxX - panelWidth
        return min(max(idealX, visibleFrame.minX), maxX)
    }

    /// 左右ステージマネージャ型検索ランチャーの上寄せ原点 Y 座標を算出する
    /// - Parameters:
    ///   - panelHeight: パネルの高さ（ポイント）
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    /// - Returns: クランプ済みの Y 座標
    private static func clampedStageManagerUpperOriginY(panelHeight: CGFloat, in visibleFrame: CGRect) -> CGFloat {
        let topMargin = stageManagerVerticalMargin(for: visibleFrame.height)
        let idealTopY = visibleFrame.maxY - topMargin
        let idealOriginY = idealTopY - panelHeight

        if panelHeight >= visibleFrame.height {
            return visibleFrame.maxY - panelHeight
        }
        let maxY = visibleFrame.maxY - panelHeight
        return min(max(idealOriginY, visibleFrame.minY), maxY)
    }

    /// 画面上端密着原点 Y 座標を算出する
    /// - Parameters:
    ///   - panelHeight: パネルの高さ（ポイント）
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    /// - Returns: クランプ済みの Y 座標
    private static func clampedTopOriginY(panelHeight: CGFloat, in visibleFrame: CGRect) -> CGFloat {
        let idealY = visibleFrame.maxY - panelHeight - stageManagerLeftMargin
        if panelHeight >= visibleFrame.height {
            return visibleFrame.maxY - panelHeight
        }
        let maxY = visibleFrame.maxY - panelHeight
        return min(max(idealY, visibleFrame.minY), maxY)
    }

    /// 画面下端密着原点 Y 座標を算出する
    /// - Parameters:
    ///   - panelHeight: パネルの高さ（ポイント）
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域
    /// - Returns: クランプ済みの Y 座標
    private static func clampedBottomOriginY(panelHeight: CGFloat, in visibleFrame: CGRect) -> CGFloat {
        if panelHeight >= visibleFrame.height {
            return visibleFrame.minY
        }
        let idealY = visibleFrame.minY + stageManagerLeftMargin
        let maxY = visibleFrame.maxY - panelHeight
        return min(max(idealY, visibleFrame.minY), maxY)
    }

    /// リスト行配列の描画に必要な保守的な最小コンテンツ高さを算出する
    /// 実際の描画高さを決して上回らない下界を返すため、結果が `maxScrollHeight` 以上であれば確実にスクロールが発生する
    /// - Parameters:
    ///   - rows: 表示対象の統合リスト行配列
    ///   - isGrouped: アプリグルーピング表示が有効かどうか
    ///   - usesTallWindowRow: ウィンドウ行に検索ランチャーのキャプチャサムネイル行を使用しているかどうか
    /// - Returns: 上下余白と行間スペーシングを含む最小保証高さ（ポイント）
    public static func minimumListContentHeight(
        rows: [SwitcherListRow],
        isGrouped: Bool,
        usesTallWindowRow: Bool
    ) -> CGFloat {
        // 上部アンカー余白（10pt）と下部余白（10pt）
        let verticalPadding: CGFloat = 20
        guard !rows.isEmpty else { return verticalPadding }

        let rowSpacing: CGFloat = 4
        var totalHeight = verticalPadding + CGFloat(max(rows.count - 1, 0)) * rowSpacing

        for row in rows {
            switch row {
            case let .appGroupHeader(_, _, _, _, _, isFirstGroup):
                totalHeight += isFirstGroup ? 20 : 28
            case .window:
                if usesTallWindowRow {
                    totalHeight += 60
                } else if isGrouped {
                    totalHeight += 26
                } else {
                    totalHeight += 38
                }
            case let .launchSectionHeader(_, hasPrecedingWindows):
                totalHeight += hasPrecedingWindows ? 24 : 16
            case .appLaunch:
                totalHeight += 38
            }
        }

        return totalHeight
    }

    /// リスト表示で `ScrollView` を固定最大高さ（`LazyVStack` 併用・`.fixedSize` なし）にすべきか判定する
    /// 最小保証高さが `maxScrollHeight` 以上の場合は必ず上限に達するため固定高さへ切り替え、
    /// `LazyVStack` の遅延推定高さと `NSWindow` リサイズの循環依存を構造的に遮断する
    /// - Parameters:
    ///   - rows: 表示対象の統合リスト行配列
    ///   - isGrouped: アプリグルーピング表示が有効かどうか
    ///   - usesTallWindowRow: ウィンドウ行に検索ランチャーのキャプチャサムネイル行を使用しているかどうか
    ///   - maxScrollHeight: リストの最大スクロール高さ（ポイント）
    /// - Returns: 固定最大高さモードで描画すべき場合は true
    public static func shouldUseFixedMaxScrollHeight(
        rows: [SwitcherListRow],
        isGrouped: Bool,
        usesTallWindowRow: Bool,
        maxScrollHeight: CGFloat
    ) -> Bool {
        guard maxScrollHeight > 0 else { return false }
        return minimumListContentHeight(
            rows: rows,
            isGrouped: isGrouped,
            usesTallWindowRow: usesTallWindowRow
        ) >= maxScrollHeight
    }
}

/// パネルリサイズ要求を整数ポイントへ正規化し、往復振動や過剰な連続更新を遮断して有限回数で収束させる純粋ロジック
public struct SwitcherPanelResizeStabilizer: Equatable, Sendable {
    /// 整数ポイント正規化後のサイズを一意に識別するハッシュキー
    private struct SizeKey: Hashable, Sendable {
        /// 整数ポイント幅
        let width: Int
        /// 整数ポイント高さ
        let height: Int

        /// 正規化済みサイズからハッシュキーを生成する
        /// - Parameter size: 整数ポイントへ丸められたサイズ
        init(_ size: CGSize) {
            self.width = Int(size.width.rounded())
            self.height = Int(size.height.rounded())
        }
    }

    /// リサイズ時に保証する最小パネル横幅（ポイント）
    public static let minimumWidth: CGFloat = 200

    /// リサイズ時に保証する最小パネル高さ（ポイント）
    public static let minimumHeight: CGFloat = 48

    /// 正規化後の現在サイズと要求サイズで更新を発火させる最小差分（ポイント）
    public static let minimumDeltaThreshold: CGFloat = 1.0

    /// 1 回のコンテンツ更新サイクル内で許容する連続リサイズ回数の既定上限
    public static let defaultMaxUpdatesPerCycle: Int = 6

    /// 1 サイクルあたりの最大許容リサイズ回数
    public let maxUpdatesPerCycle: Int

    /// 現在のサイクルで既に経由したパネルサイズ集合（往復振動検出用）
    private var visitedSizes: Set<SizeKey> = []

    /// 現在のサイクルで適用したリサイズ回数
    public private(set) var appliedCountInCycle: Int = 0

    /// リサイズ安定化器を初期化する
    /// - Parameter maxUpdatesPerCycle: 1 コンテンツ更新サイクル内で許可する最大リサイズ回数
    public init(maxUpdatesPerCycle: Int = defaultMaxUpdatesPerCycle) {
        self.maxUpdatesPerCycle = max(maxUpdatesPerCycle, 1)
    }

    /// 要求サイズを非 Retina 環境（`backingScale = 1.0`）でも端数ズレしない安全な整数ポイントサイズへ正規化する
    /// - Parameter rawSize: ビューから通知された生の要求サイズ
    /// - Returns: 下限クランプおよび整数ポイント丸めを適用したサイズ
    public static func normalizedSize(from rawSize: CGSize) -> CGSize {
        let safeWidth = rawSize.width.isFinite ? rawSize.width : minimumWidth
        let safeHeight = rawSize.height.isFinite ? rawSize.height : minimumHeight
        return CGSize(
            width: max(safeWidth.rounded(), minimumWidth),
            height: max(safeHeight.rounded(), minimumHeight)
        )
    }

    /// 要求サイズを評価し、実際にパネルへ適用すべき正規化済みサイズを返す（不要・振動・上限超過時は nil）
    /// - Parameters:
    ///   - requestedSize: コンテンツ側から通知された要求サイズ
    ///   - currentFrameSize: 現在のパネルウィンドウのフレームサイズ
    /// - Returns: リサイズを実行すべき場合は正規化済みサイズ、抑止すべき場合は nil
    public mutating func resolveTargetSize(
        requestedSize: CGSize,
        currentFrameSize: CGSize
    ) -> CGSize? {
        let target = Self.normalizedSize(from: requestedSize)
        let current = CGSize(
            width: currentFrameSize.width.isFinite ? currentFrameSize.width.rounded() : 0,
            height: currentFrameSize.height.isFinite ? currentFrameSize.height.rounded() : 0
        )

        // 整数ポイント丸め後に 1pt 未満の差であればリサイズ不要
        guard abs(current.width - target.width) >= Self.minimumDeltaThreshold
            || abs(current.height - target.height) >= Self.minimumDeltaThreshold else {
            return nil
        }

        // 同一サイクル内の連続リサイズ上限に達した場合は暴走を防ぐため打ち切る
        guard appliedCountInCycle < maxUpdatesPerCycle else {
            return nil
        }

        // 初回判定時は開始時の現在サイズも訪問済みへ記録し、A → B → A の往復振動を即座に検知できるようにする
        if visitedSizes.isEmpty {
            visitedSizes.insert(SizeKey(current))
        }

        let targetKey = SizeKey(target)
        guard !visitedSizes.contains(targetKey) else {
            return nil
        }

        visitedSizes.insert(targetKey)
        appliedCountInCycle += 1
        return target
    }

    /// 新しい検索結果・表示形式変更・パネル再表示などの正当なコンテンツ更新開始時にサイクル状態を初期化する
    public mutating func resetCycle() {
        visitedSizes.removeAll()
        appliedCountInCycle = 0
    }
}
