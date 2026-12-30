import CoreGraphics
import Foundation

/// ステージマネージャ型で選択中ウィンドウに対して適用するプレビュー動作種別
public enum StageManagerPreviewAction: Equatable, Sendable {
    /// ライブ前面表示を実行しない（非ステージマネージャ型・非表示・別スペース・最小化・ドラッグ起動・スペース切替保護中・検索ランチャー・空状態等）
    case none
    /// 現在の操作スペースに表示中の実ウィンドウを最前面へライブ表示する
    case liveBringToFront(WindowEntry)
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

/// ステージマネージャ型のライブ前面表示・リアルタイム再検証・キャプチャ解像度を決定する純粋ポリシーロジック群
public enum StageManagerPreviewPolicy {
    /// 全キャプチャ使用表示形式（キャプチャ表示型・ステージマネージャ型）共通の上限ピクセルサイズ
    public static let standardCaptureMaxPixelSize = CGSize(width: 432, height: 270)

    /// 瞬時切り替えや連続移動時のチラつき、およびドラムロール移動中（160ms）の割り込みを防ぐためのライブ前面表示デバウンス時間（既定値 180ms）
    public static let defaultPreviewDebounceDuration: Duration = .milliseconds(180)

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
    /// - Returns: ライブ前面表示を抑止すべき場合は true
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

    /// 現在の表示形式設定に応じたキャプチャ取得時の上限ピクセルサイズを返す
    /// - Parameters:
    ///   - normalDisplayStyle: 通常スイッチャーの表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの表示形式
    /// - Returns: 全キャプチャ使用表示形式で統一された標準上限ピクセルサイズ（`432 × 270px`）
    public static func captureMaxPixelSize(
        normalDisplayStyle: SwitcherDisplayStyle,
        launcherDisplayStyle: LauncherDisplayStyle
    ) -> CGSize {
        _ = (normalDisplayStyle, launcherDisplayStyle)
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
            // ファイルドラッグ起動時およびスペース切替直後の不安定期間中はライブ前面表示を行わない
            guard !isDragSession, !isLivePreviewBlockedBySpaceChange else {
                return .none
            }
            if isWindowVisibleInCurrentSpace(selectedWindowResult.entry) {
                return .liveBringToFront(selectedWindowResult.entry)
            }
            return .none

        case .launcher:
            // 検索ランチャーでは検索入力フォーカスおよび日本語 IME 保護のため他アプリのライブ前面表示を行わない
            _ = launcherDisplayStyle
            return .none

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
