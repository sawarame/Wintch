import CoreGraphics
import Foundation

/// ステージマネージャ型の右側プレビュー下部に表示するウィンドウ状態ラベル種別
public enum StageManagerPreviewWindowStatusBadge: Equatable, Sendable {
    /// 別操作スペースまたは非表示状態にあるウィンドウ
    case otherSpace
    /// Dock へ最小化されているウィンドウ
    case minimized

    /// ウィンドウ項目の表示状態から付与すべき状態ラベル種別を解決する
    /// - Parameter entry: 判定対象のウィンドウ項目
    /// - Returns: 状態ラベルを表示すべき場合は該当種別、現在スペースで通常表示中の場合は nil
    public static func resolve(for entry: WindowEntry) -> StageManagerPreviewWindowStatusBadge? {
        if entry.isMinimized {
            return .minimized
        }
        if entry.isOnScreen != true {
            return .otherSpace
        }
        return nil
    }

    /// 指定言語でのローカライズ済み状態ラベル文字列を返す
    /// - Parameter language: 表示対象の解決済み言語
    /// - Returns: 状態ラベル文字列
    public func label(in language: ResolvedAppLanguage) -> String {
        let strings = AppStrings(language: language)
        switch self {
        case .otherSpace:
            return strings.stageManagerPreviewOtherSpaceBadge
        case .minimized:
            return strings.stageManagerPreviewMinimizedBadge
        }
    }
}

/// ステージマネージャ型で選択中ウィンドウに対して適用するプレビュー動作種別
public enum StageManagerPreviewAction: Equatable, Sendable {
    /// プレビューを実行しない（非ステージマネージャ型・非表示・アプリ起動候補選択中・空状態等）
    case none
    /// 現在の操作スペースに表示中の実ウィンドウを最前面へライブ表示する
    case liveBringToFront(WindowEntry)
    /// 左サイドパネルの右側に大きめサイズのキャプチャプレビューを表示する
    case sideCapture(WindowSearchResult, badge: StageManagerPreviewWindowStatusBadge?)
}

/// ステージマネージャ型のライブ前面表示およびキャンセル復元直前のリアルタイム再検証結果
public enum StageManagerLivePreviewVerificationResult: Equatable, Sendable {
    /// 対象ウィンドウが現在操作スペース上に実表示中であると確証でき、ライブ前面表示または復元を実行してよい
    case eligible
    /// 現在操作スペース上に実表示中であると確証できない、またはスペース切替直後の不安定期間中のため実行を抑止する
    /// - Parameters:
    ///   - updatedIsOnScreen: 再検証で確定した最新の画面表示状態（更新不要・不明時は nil）
    ///   - updatedIsMinimized: 再検証で確定した最新の最小化状態（更新不要・不明時は nil）
    case blocked(updatedIsOnScreen: Bool? = nil, updatedIsMinimized: Bool? = nil)
}

/// ステージマネージャ型のライブ前面表示・右側プレビュー・キャプチャ解像度を決定する純粋ポリシーロジック群
public enum StageManagerPreviewPolicy {
    /// 従来のキャプチャ表示型（中央グリッド／ランチャー小型サムネイル）向け上限ピクセルサイズ
    public static let standardCaptureMaxPixelSize = CGSize(width: 432, height: 270)

    /// ステージマネージャ型の右側大きめプレビュー向け上限ピクセルサイズ（長辺 1200px 基準）
    public static let stageManagerCaptureMaxPixelSize = CGSize(width: 1200, height: 800)

    /// 瞬時切り替えや連続移動時のチラつきを防ぐためのプレビュー発動デバウンス時間（既定値 100ms）
    public static let defaultPreviewDebounceDuration: Duration = .milliseconds(100)

    /// 指定ウィンドウが現在操作スペース（別ディスプレイ含む）で実表示中かどうかを判定する
    /// - Parameter entry: 判定対象のウィンドウ項目
    /// - Returns: 非最小化かつ `isOnScreen == true` であれば true
    public static func isWindowVisibleInCurrentSpace(_ entry: WindowEntry) -> Bool {
        entry.isOnScreen == true && !entry.isMinimized
    }

    /// 操作スペース切替直後の不安定期間（バックグラウンド全体再走査未完了、または視覚効果あり時の切替アニメーション保護期間）により
    /// ライブ前面表示およびキャンセル復元を抑止すべきか判定する
    /// - Parameters:
    ///   - hasPendingSpaceChange: スペース切替に伴うバックグラウンド全体再走査が未完了かどうか
    ///   - now: 現在の単調増加時刻
    ///   - lastSpaceChangeAt: 直近の操作スペース切替検知時刻（未検知時は nil）
    ///   - spaceChangeCooldown: 視覚効果あり環境でスペース切替直後に保護するクールダウン時間
    ///   - isReduceMotionEnabled: OS の「視差効果を減らす」が有効かどうか
    /// - Returns: ライブ前面表示を抑止し右側プレビューへフォールバックすべき場合は true
    public static func isLivePreviewBlockedBySpaceChange(
        hasPendingSpaceChange: Bool,
        now: ContinuousClock.Instant,
        lastSpaceChangeAt: ContinuousClock.Instant?,
        spaceChangeCooldown: Duration,
        isReduceMotionEnabled: Bool
    ) -> Bool {
        if hasPendingSpaceChange {
            return true
        }
        guard !isReduceMotionEnabled,
              let lastSpaceChangeAt,
              spaceChangeCooldown > .zero else {
            return false
        }
        return now < (lastSpaceChangeAt + spaceChangeCooldown)
    }

    /// 公開 API から収集した実行直前の最新状態をもとに、対象ウィンドウをライブ前面表示／復元して安全か純粋判定する
    /// - Parameters:
    ///   - isBlockedBySpaceChange: スペース切替直後の保護期間中・再走査未完了中かどうか
    ///   - isApplicationRunning: 所有アプリケーションが稼働中かつ未終了かどうか
    ///   - isApplicationHidden: 所有アプリケーションが非表示（Cmd+H）状態かどうか
    ///   - isEntryMinimized: エントリ上の最小化状態
    ///   - hasCachedAXWindow: 対象ウィンドウに対応するキャッシュ済み AXUIElement が存在するか
    ///   - isPresentInLatestAXScan: 直近の AX スキャンで対象ウィンドウが捕捉されていたか
    ///   - isInPrimaryAXWindowsList: 直近の AX スキャンで `kAXWindowsAttribute` 本体に直接含まれていたか
    ///   - isFloatingAXWindow: フローティングウィンドウ系の AX サブロールか
    ///   - isCachedAXMinimized: キャッシュ済み AX 上の最小化状態
    ///   - isCGWindowOnScreenNow: 最新の `CGWindowListCopyWindowInfo`（オン画面のみ）で確認した画面表示状態（未確認・取得失敗時は nil）
    /// - Returns: ライブ前面表示／復元を安全に実行できる場合は `.eligible`、それ以外は `.blocked`
    public static func evaluateLivePreviewVerification(
        isBlockedBySpaceChange: Bool,
        isApplicationRunning: Bool,
        isApplicationHidden: Bool,
        isEntryMinimized: Bool,
        hasCachedAXWindow: Bool,
        isPresentInLatestAXScan: Bool,
        isInPrimaryAXWindowsList: Bool,
        isFloatingAXWindow: Bool,
        isCachedAXMinimized: Bool,
        isCGWindowOnScreenNow: Bool?
    ) -> StageManagerLivePreviewVerificationResult {
        if isBlockedBySpaceChange {
            return .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        }
        if !isApplicationRunning {
            return .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        }
        if isEntryMinimized || isCachedAXMinimized {
            return .blocked(updatedIsOnScreen: false, updatedIsMinimized: true)
        }
        if isApplicationHidden {
            return .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        }
        if isCGWindowOnScreenNow == false {
            return .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        }
        guard hasCachedAXWindow else {
            return .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        }
        guard isPresentInLatestAXScan else {
            return .blocked(updatedIsOnScreen: false, updatedIsMinimized: nil)
        }
        guard isInPrimaryAXWindowsList || isFloatingAXWindow else {
            return .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        }
        guard isCGWindowOnScreenNow == true else {
            return .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        }
        return .eligible
    }

    /// 現在の表示形式設定に応じてキャプチャ取得時の上限ピクセルサイズを決定する
    /// - Parameters:
    ///   - normalDisplayStyle: 通常スイッチャーの表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの表示形式
    /// - Returns: いずれかがステージマネージャ型であれば高解像度上限、それ以外は標準上限
    public static func captureMaxPixelSize(
        normalDisplayStyle: SwitcherDisplayStyle,
        launcherDisplayStyle: LauncherDisplayStyle
    ) -> CGSize {
        if normalDisplayStyle == .stageManager || launcherDisplayStyle == .stageManager {
            return stageManagerCaptureMaxPixelSize
        }
        return standardCaptureMaxPixelSize
    }

    /// 表示モード・表示形式・起動種別・スペース切替保護状態・選択中ウィンドウ結果から適用すべきプレビュー動作を決定する
    /// - Parameters:
    ///   - mode: 現在のスイッチャー表示モード
    ///   - normalDisplayStyle: 通常スイッチャーの表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの表示形式
    ///   - isDragSession: ファイルドラッグ中の Tab 単独起動セッションかどうか
    ///   - isLivePreviewBlockedBySpaceChange: スペース切替直後の不安定期間によりライブ前面表示を抑止すべきかどうか
    ///   - selectedWindowResult: 現在選択中のウィンドウ検索結果（アプリ起動候補や空状態時は nil）
    /// - Returns: 実行すべきプレビュー動作種別
    public static func resolveAction(
        mode: SwitcherMode,
        normalDisplayStyle: SwitcherDisplayStyle,
        launcherDisplayStyle: LauncherDisplayStyle,
        isDragSession: Bool,
        isLivePreviewBlockedBySpaceChange: Bool = false,
        selectedWindowResult: WindowSearchResult?
    ) -> StageManagerPreviewAction {
        guard let selectedWindowResult else {
            return .none
        }

        switch mode {
        case .normal:
            guard normalDisplayStyle == .stageManager else {
                return .none
            }
            // ファイルドラッグ起動時およびスペース切替直後の不安定期間中は安全側に倒し右側プレビューへフォールバックする
            if isDragSession || isLivePreviewBlockedBySpaceChange {
                return .sideCapture(
                    selectedWindowResult,
                    badge: StageManagerPreviewWindowStatusBadge.resolve(for: selectedWindowResult.entry)
                )
            }
            if isWindowVisibleInCurrentSpace(selectedWindowResult.entry) {
                return .liveBringToFront(selectedWindowResult.entry)
            }
            return .sideCapture(
                selectedWindowResult,
                badge: StageManagerPreviewWindowStatusBadge.resolve(for: selectedWindowResult.entry)
            )

        case .launcher:
            guard launcherDisplayStyle == .stageManager else {
                return .none
            }
            // 検索ランチャーでは検索入力フォーカスおよび日本語 IME 保護のため常に右側プレビューを使用する
            return .sideCapture(
                selectedWindowResult,
                badge: StageManagerPreviewWindowStatusBadge.resolve(for: selectedWindowResult.entry)
            )

        case .inactive:
            return .none
        }
    }

    /// パネル起動直前の MRU 順一覧から、キャンセル時に復元対象となる最前面表示中ウィンドウを特定する
    /// - Parameter mruSortedEntries: MRU 順に並んだ表示対象ウィンドウ項目一覧
    /// - Returns: 現在操作スペース上に表示中の最上位ウィンドウ（存在しない場合は nil）
    public static func resolveOriginalFrontmostWindow(from mruSortedEntries: [WindowEntry]) -> WindowEntry? {
        mruSortedEntries.first(where: { isWindowVisibleInCurrentSpace($0) })
    }
}

/// ステージマネージャ型右側プレビューパネルの配置フレームおよび内部領域寸法を表す値型
public struct StageManagerSidePreviewMetrics: Equatable, Sendable {
    /// ドロップシャドウ用の透明余白を含むパネル全体のフレーム（AppKit グローバル座標系）
    public let panelFrame: CGRect

    /// プレビュー画像またはスケルトンスクリーンを表示する領域の寸法（ポイント）
    public let imageBoxSize: CGSize

    /// パネル外周に確保するシャドウ用透明余白（ポイント）
    public let shadowPadding: CGFloat

    /// 下部情報ヘッダ領域の基準高さ（ポイント）
    public let footerHeight: CGFloat

    /// 配置メトリクスを初期化する
    /// - Parameters:
    ///   - panelFrame: パネル全体のフレーム
    ///   - imageBoxSize: プレビュー画像枠のサイズ
    ///   - shadowPadding: 外周シャドウ用透明余白
    ///   - footerHeight: 下部情報ヘッダの基準高さ
    public init(
        panelFrame: CGRect,
        imageBoxSize: CGSize,
        shadowPadding: CGFloat,
        footerHeight: CGFloat
    ) {
        self.panelFrame = panelFrame
        self.imageBoxSize = imageBoxSize
        self.shadowPadding = shadowPadding
        self.footerHeight = footerHeight
    }
}

/// ステージマネージャ型の右側大きめキャプチャプレビューの寸法・配置座標を算出する純粋レイアウト計算群
public enum StageManagerSidePreviewLayout {
    /// アクティブディスプレイ有効横幅に対するプレビュー横幅の基準比率（45%〜55% の中央値 50%）
    public static let targetScreenWidthRatio: CGFloat = 0.50

    /// アクティブディスプレイ有効高さに対するプレビュー全体の最大高さ比率
    public static let maxScreenHeightRatio: CGFloat = 0.72

    /// 左サイドのステージマネージャパネル右端と右側プレビュー本体との最小水平間隔（ポイント）
    public static let leadingGapFromLeftPanel: CGFloat = 16

    /// ディスプレイ右端からの安全余白（ポイント）
    public static let trailingScreenMargin: CGFloat = 24

    /// ディスプレイ上下端からの安全余白（ポイント）
    public static let verticalScreenMargin: CGFloat = 32

    /// 通常幅ディスプレイ時に維持する右側プレビュー本体の最小目標横幅（ポイント）
    public static let preferredMinContentWidth: CGFloat = 280

    /// 右側プレビューの表示を成立させるための絶対最小横幅（ポイント）
    public static let absoluteMinContentWidth: CGFloat = 120

    /// キャプチャ未取得・スケルトン表示時に適用する既定のウィンドウアスペクト比（16:10）
    public static let defaultAspectRatio: CGFloat = 16.0 / 10.0

    /// プレビュー画像と下部情報ヘッダの垂直間隔（ポイント）
    public static let imageFooterSpacing: CGFloat = 10

    /// 下部情報ヘッダの目安高さ（ポイント）
    public static let footerHeight: CGFloat = 46

    /// ドロップシャドウがパネル境界でクリップされないための透明外側余白（ポイント）
    public static let shadowPadding: CGFloat = 20

    /// 大画面時に左リストから離れすぎない範囲で右側空間へ穏やかに寄せる水平オフセット上限（ポイント）
    public static let maxCenteringOffset: CGFloat = 44

    /// アクティブディスプレイ有効領域・左サイドパネル幅・画像アスペクト比から右側プレビューパネルの座標とサイズを算出する
    /// - Parameters:
    ///   - visibleFrame: 配置先ディスプレイの有効表示領域（AppKit グローバル座標系）
    ///   - leftPanelWidth: 左サイドのステージマネージャパネル横幅（ポイント）
    ///   - contentAspectRatio: 対象キャプチャ画像のアスペクト比（幅 / 高さ。未取得時は nil で 16:10 を適用）
    /// - Returns: 画面内に安全に収まる配置メトリクス（描画領域を確保できない極小画面時は nil）
    public static func calculateMetrics(
        in visibleFrame: CGRect,
        leftPanelWidth: CGFloat,
        contentAspectRatio: CGFloat? = nil
    ) -> StageManagerSidePreviewMetrics? {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return nil
        }

        let safeLeftPanelWidth = max(leftPanelWidth, 0)
        let leftBoundaryX = visibleFrame.minX + safeLeftPanelWidth + leadingGapFromLeftPanel
        let rightBoundaryX = visibleFrame.maxX - trailingScreenMargin
        let availableRightWidth = rightBoundaryX - leftBoundaryX
        guard availableRightWidth >= absoluteMinContentWidth else {
            return nil
        }

        let targetWidth = (visibleFrame.width * targetScreenWidthRatio).rounded()
        let desiredWidth = max(targetWidth, min(preferredMinContentWidth, availableRightWidth))
        let maxContentWidth = min(desiredWidth, availableRightWidth).rounded()

        let usableScreenHeight = max(visibleFrame.height - verticalScreenMargin * 2, 0)
        let maxTotalContentHeight = min(
            (visibleFrame.height * maxScreenHeightRatio).rounded(),
            usableScreenHeight
        )
        let reservedFooterArea = imageFooterSpacing + footerHeight
        let maxImageHeight = maxTotalContentHeight - reservedFooterArea
        guard maxImageHeight >= 80 else {
            return nil
        }

        // 極端な縦長・横長ウィンドウでも視認性が破綻しない範囲にアスペクト比をクランプする
        let rawAspect = contentAspectRatio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? defaultAspectRatio
        let clampedAspect = min(max(rawAspect, 0.55), 2.4)

        var imageWidth = maxContentWidth
        var imageHeight = (imageWidth / clampedAspect).rounded()
        if imageHeight > maxImageHeight {
            imageHeight = maxImageHeight.rounded()
            imageWidth = min((imageHeight * clampedAspect).rounded(), maxContentWidth)
        }
        imageWidth = max(imageWidth, min(absoluteMinContentWidth, maxContentWidth))
        imageHeight = max(imageHeight, 80)

        let contentWidth = max(imageWidth, min(preferredMinContentWidth, maxContentWidth)).rounded()
        let contentHeight = (imageHeight + reservedFooterArea).rounded()

        // 左リスト右端を基準としつつ、右側空間に余裕がある場合は控えめにバランス配置する
        let remainingHorizontalSpace = max(availableRightWidth - contentWidth, 0)
        let horizontalOffset = min((remainingHorizontalSpace * 0.35).rounded(), maxCenteringOffset)
        let contentOriginX = min(
            max(leftBoundaryX + horizontalOffset, leftBoundaryX),
            rightBoundaryX - contentWidth
        ).rounded()

        // 垂直方向はディスプレイ有効領域の中央へ配置し、上下安全余白内に収める
        let idealOriginY = (visibleFrame.midY - contentHeight / 2.0).rounded()
        let minOriginY = visibleFrame.minY + verticalScreenMargin
        let maxOriginY = max(visibleFrame.maxY - verticalScreenMargin - contentHeight, minOriginY)
        let contentOriginY = min(max(idealOriginY, minOriginY), maxOriginY).rounded()

        // パネル自体はドロップシャドウ分の透明余白を外周に含める
        let panelFrame = CGRect(
            x: (contentOriginX - shadowPadding).rounded(),
            y: (contentOriginY - shadowPadding).rounded(),
            width: (contentWidth + shadowPadding * 2).rounded(),
            height: (contentHeight + shadowPadding * 2).rounded()
        )

        return StageManagerSidePreviewMetrics(
            panelFrame: panelFrame,
            imageBoxSize: CGSize(width: imageWidth, height: imageHeight),
            shadowPadding: shadowPadding,
            footerHeight: footerHeight
        )
    }
}
