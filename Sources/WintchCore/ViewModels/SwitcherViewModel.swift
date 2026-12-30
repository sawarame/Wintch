import AppKit
import Observation
import OSLog

/// スイッチャーパネルの現在の表示モード
public enum SwitcherMode: Equatable, Sendable {
    /// 非表示状態
    case inactive
    /// 従来の修飾キー保持式ウィンドウスイッチャーモード
    case normal
    /// 検索入力欄付きのトグル式ランチャーモード
    case launcher
}

/// パネルが閉じられた理由（フォーカス復元制御に利用）
public enum SwitcherDismissReason: Equatable, Sendable {
    /// ウィンドウ選択を確定して閉じた
    case confirmed
    /// Esc キーやトグル再押下などで明示的にキャンセルした
    case cancelled
    /// 外部クリック等でフォーカスを喪失した
    case resignedActive
}

/// スイッチャーパネルの表示状態・検索絞り込み・選択カーソル・確定/キャンセル操作を管理する ViewModel
@MainActor
@Observable
public final class SwitcherViewModel {
    /// バックグラウンドキャプチャ・鮮度更新・キャッシュ整理の診断ログ出力用ロガー
    private static let captureLogger = Logger(subsystem: "dev.wintch.Wintch", category: "SwitcherCapture")

    /// 通常スイッチャー起動後にパネルの実表示を遅延させる既定時間（クイックスイッチ用）
    public static let defaultNormalPanelPresentationDelay: Duration = .milliseconds(120)

    /// 現在の表示モード
    public private(set) var mode: SwitcherMode = .inactive

    /// スイッチャーパネルのセッションがアクティブかどうか
    public var isPresented: Bool { mode != .inactive }

    /// 現在の表示セッションでパネルが実際に画面表示へ遷移済みかどうか（遅延待機中は false）
    public private(set) var isPanelVisible: Bool = false

    /// 現在の検索クエリ文字列（ランチャーモード専用）
    public private(set) var searchQuery: String = ""

    /// 画面に表示する検索・ソート済みウィンドウ結果一覧
    public private(set) var displayedResults: [WindowSearchResult] = []

    /// アプリグルーピング有効時に画面へ表示するアプリグループ一覧（グルーピング無効時は空配列）
    public private(set) var displayedGroups: [WindowAppGroup] = []

    /// ランチャーモードでウィンドウ一覧の下に表示するアプリ起動候補一覧（表示中のウィンドウと同アプリは除外）
    public private(set) var displayedAppResults: [AppSearchResult] = []

    /// 通常スイッチャーの現在の表示形式（リスト型／アイコン型／キャプチャ表示型）
    public private(set) var normalDisplayStyle: SwitcherDisplayStyle

    /// 検索ランチャーの現在の表示形式（検索ランチャー表示中は起動時点の設定で固定し、非表示時は最新設定と一致する）
    public private(set) var launcherDisplayStyle: LauncherDisplayStyle

    /// 検索ランチャーの次回起動時に適用する最新の表示形式設定
    @ObservationIgnored private var configuredLauncherDisplayStyle: LauncherDisplayStyle

    /// 通常スイッチャーのステージマネージャ表示位置設定（左／右／上／下）
    public private(set) var normalStageManagerPosition: StageManagerPosition

    /// 検索ランチャーのステージマネージャ表示位置設定（検索ランチャー表示中は起動時点の設定で固定し、非表示時は最新設定と一致する）
    public private(set) var launcherStageManagerPosition: StageManagerPosition

    /// 検索ランチャーの次回起動時に適用する最新のステージマネージャ表示位置設定
    @ObservationIgnored private var configuredLauncherStageManagerPosition: StageManagerPosition

    /// キャプチャ使用中の検索ランチャーセッション終了後（元ウィンドウキャプチャ待機がある場合は完了後）に一時キャプチャキャッシュを破棄すべきか
    @ObservationIgnored private var hasPendingCaptureCacheCleanup: Bool = false

    /// 現在の表示モードで有効なステージマネージャ表示位置設定
    public var activeStageManagerPosition: StageManagerPosition {
        switch mode {
        case .normal:
            normalStageManagerPosition
        case .launcher:
            launcherStageManagerPosition
        case .inactive:
            .left
        }
    }

    /// 通常スイッチャーでウィンドウをアプリごとにグルーピングするかどうか
    public private(set) var isNormalSwitcherGroupedByApp: Bool

    /// 検索ランチャーでウィンドウをアプリごとにグルーピングするかどうか
    public private(set) var isLauncherGroupedByApp: Bool

    /// 通常スイッチャーで現在の操作スペースのウィンドウのみを表示するかどうか
    public private(set) var isNormalSwitcherCurrentSpaceOnly: Bool

    /// 検索ランチャーで現在の操作スペースのウィンドウのみを表示するかどうか
    public private(set) var isLauncherCurrentSpaceOnly: Bool

    /// ウィンドウタイトルの省略位置設定（スイッチャー・ランチャー共通）
    public private(set) var windowTitleTruncationMode: WindowTitleTruncationMode

    /// スイッチャー・ランチャー共通の通知バッジ表示設定（初期値: true）
    public private(set) var isShowNotificationBadgesEnabled: Bool

    /// 現在適用中のキャプチャ除外ルール一覧（初期値: 空配列）
    public private(set) var captureExclusionRules: [CaptureExclusionRule]

    /// キャプチャ除外ルールのコンパイル済みマッチャー
    @ObservationIgnored private var captureExclusionMatcher: CaptureExclusionMatcher

    /// 現在の表示セッションで Dock から非同期取得された通知バッジスナップショット
    public private(set) var notificationBadges: AppNotificationBadgeSnapshot = .empty

    /// パネル表示に使用する解決済み言語
    public private(set) var resolvedLanguage: ResolvedAppLanguage

    /// 現在の解決済み言語に対応するローカライズ文言テーブル
    public var strings: AppStrings {
        AppStrings(language: resolvedLanguage)
    }

    /// 現在の表示モードでアプリグルーピング表示が有効かどうか
    public var isGroupingActiveForCurrentMode: Bool {
        switch mode {
        case .normal:
            isNormalSwitcherGroupedByApp
        case .launcher:
            isLauncherGroupedByApp
        case .inactive:
            false
        }
    }

    /// 現在の表示モードで「現在の操作スペースのみ表示」が有効かどうか
    public var isCurrentSpaceOnlyActiveForCurrentMode: Bool {
        switch mode {
        case .normal:
            isNormalSwitcherCurrentSpaceOnly
        case .launcher:
            isLauncherCurrentSpaceOnly
        case .inactive:
            false
        }
    }

    /// 現在の表示モード・表示形式でグリッドレイアウト（複数列表示）を使用中かどうか
    /// 通常スイッチャーのアイコン型・キャプチャ表示型はグルーピング ON/OFF ともにグリッドレイアウトを使用する
    public var usesGridLayoutForCurrentMode: Bool {
        mode == .normal && normalDisplayStyle.usesGridLayout
    }

    /// 現在の表示モード・表示形式・グルーピング設定・ステージマネージャ配置位置に応じたパネルの配置スタイル
    public var panelVerticalPlacement: SwitcherPanelVerticalPlacement {
        SwitcherPanelLayout.verticalPlacement(
            mode: mode,
            normalDisplayStyle: normalDisplayStyle,
            launcherDisplayStyle: launcherDisplayStyle,
            isNormalSwitcherGroupedByApp: isNormalSwitcherGroupedByApp,
            normalStageManagerPosition: normalStageManagerPosition,
            launcherStageManagerPosition: launcherStageManagerPosition
        )
    }

    /// 現在の表示モード・表示形式に応じたパネル外枠の連続角丸半径（ポイント）
    /// アイコン型は 30pt、リスト型・キャプチャ表示型・検索ランチャーは 14pt、ステージマネージャ型は 0pt を返す
    public var panelCornerRadius: CGFloat {
        SwitcherPanelLayout.panelCornerRadius(
            mode: mode,
            normalDisplayStyle: normalDisplayStyle,
            launcherDisplayStyle: launcherDisplayStyle
        )
    }

    /// 通常スイッチャーまたは検索ランチャーのいずれかでキャプチャを使用する表示形式（キャプチャ表示型／ステージマネージャ型）が選択されているか
    /// 検索ランチャー表示中に設定が変更された場合も、次回起動および閉鎖後のバックグラウンドキャプチャ要否として最新設定を反映する
    public var usesCaptureDisplayStyle: Bool {
        normalDisplayStyle.usesCapture || configuredLauncherDisplayStyle.usesCapture
    }

    /// 現在の表示モードでキャプチャ表示が有効かどうか
    public var isCaptureActiveForCurrentMode: Bool {
        switch mode {
        case .normal:
            normalDisplayStyle.usesCapture
        case .launcher:
            launcherDisplayStyle.usesCapture
        case .inactive:
            false
        }
    }

    /// キャプチャ表示型で使用するウィンドウごとのサムネイル画像（cgWindowID キー、メモリ限定）
    public private(set) var capturedThumbnails: [UInt32: NSImage] = [:]

    /// キャプチャ表示型における画面収録権限の許可状態（未許可時はバナー案内とプレースホルダー表示へフォールバック）
    public private(set) var isScreenRecordingGranted: Bool = true

    /// ステージマネージャ型で現在マウスホバー中のウィンドウ ID（未ホバー時・閉鎖時は nil）
    public private(set) var hoveredWindowID: String?

    /// 通常スイッチャーのステージマネージャ型ドラムロール移動時に一時適用する垂直スライドオフセット（ポイント）
    public private(set) var drumRollSlideOffsetY: CGFloat = 0

    /// ドラムロールの連続キー入力時に古い非同期スライド復帰・完了コールバックを破棄するための世代トークン
    public private(set) var drumRollSlideToken: Int = 0

    /// ドラムロール移動中に一時表示する退場カードおよびフェードイン対象カードの遷移モデル（静止時は nil）
    public private(set) var drumRollTransition: SwitcherStageManagerDrumRollTransition?

    /// ドラムロール遷移のフェード進捗（0.0 = 移動開始、1.0 = 移動完了・静止状態）
    public private(set) var drumRollTransitionProgress: Double = 1.0

    /// ステージマネージャ型検索ランチャーのスクロール上端 Y 座標（ビューポート上端基準、初期値 0）
    public private(set) var stageManagerLauncherScrollOriginY: CGFloat = 0

    /// ステージマネージャ型検索ランチャーのスクロール領域実測ビューポート高さ（ポイント）
    public private(set) var stageManagerLauncherViewportHeight: CGFloat = 0

    /// ステージマネージャ型検索ランチャーのパネル上端からスクロール領域上端までの実測 Y 座標（ポイント）
    public private(set) var stageManagerLauncherScrollViewportMinY: CGFloat = 0

    /// ステージマネージャ型検索ランチャーのパネル全体実測高さ（ポイント）
    public private(set) var stageManagerLauncherPanelHeight: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）の横スクロール左端 X 座標（ビューポート基準、初期値 0）
    public private(set) var stageManagerLauncherScrollOriginX: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）のスクロール領域実測ビューポート横幅（ポイント）
    public private(set) var stageManagerLauncherViewportWidth: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）のパネル左端から横スクロール領域左端までの実測 X 座標（ポイント）
    public private(set) var stageManagerLauncherScrollViewportMinX: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）のパネル全体実測横幅（ポイント）
    public private(set) var stageManagerLauncherPanelWidth: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）の検索バー直結「アプリを起動」縦リストのスクロール上端 Y 座標（先頭 0、下スクロールで負）
    public private(set) var stageManagerHorizontalAppLaunchScrollOriginY: CGFloat = 0

    /// ステージマネージャ型検索ランチャー（上・下配置）の「アプリを起動」縦リストに対する AppKit 直接スクロール要求
    public private(set) var stageManagerHorizontalAppLaunchScrollRequest: StageManagerScrollRequest?

    /// ステージマネージャ型検索ランチャー（上・下配置）の横ウィンドウ帯に対する AppKit 直接スクロール要求
    public private(set) var stageManagerHorizontalWindowScrollRequest: StageManagerScrollRequest?

    /// 直接スクロール要求の世代トークンカウンタ
    @ObservationIgnored private var stageManagerDirectScrollToken: Int = 0

    /// 直前のドラムロールスライド開始時に適用したオフセット値（連続キー移動時の残り移動量引き継ぎおよび超過端通過判定に使用）
    public private(set) var drumRollSlideStartOffsetY: CGFloat = 0

    /// 直前のドラムロール復帰アニメーション開始時刻（`ProcessInfo.systemUptime`・未開始時は nil）
    @ObservationIgnored private var drumRollSlideAnimationStartedAt: TimeInterval?

    /// アイコン型・キャプチャ表示型グリッドで現在適用中の 1 行あたり列数（上下矢印の行間移動計算に使用）
    public private(set) var gridColumnCount: Int = 1

    /// アクティブディスプレイの利用可能サイズ（グリッド列数および最大高さ算出用）
    public private(set) var availableScreenSize: CGSize = CGSize(width: 1280, height: 800)

    /// 現在アプリ起動候補を表示中かどうか（ランチャーモードかつアプリ起動候補が 1 件以上ある場合）
    public var isShowingLaunchCandidates: Bool {
        mode == .launcher && !displayedAppResults.isEmpty
    }

    /// 現在の表示セッションで保持している有効な通常ウィンドウが 1 件以上存在するか
    public var hasOpenWindows: Bool {
        !allEntries.isEmpty
    }

    /// ランチャー表示中に候補が 0 件の場合の空状態種別（非表示時・通常モード・候補あり時は nil）
    public var emptyState: LauncherEmptyState? {
        guard mode == .launcher else { return nil }
        return LauncherEmptyState.resolve(
            hasOpenWindows: hasOpenWindows,
            searchQuery: searchQuery,
            displayedWindowCount: displayedResults.count,
            displayedAppCount: displayedAppResults.count
        )
    }

    /// アプリ起動候補セクションに表示する見出し文言
    public var launchSectionHeaderTitle: String {
        if hasOpenWindows && displayedResults.isEmpty {
            return strings.launcherLaunchAppFallbackSectionTitle
        }
        return strings.launcherLaunchAppSectionTitle
    }

    /// 現在選択操作の対象となっている全候補（ウィンドウ＋ランチャー時はアプリ起動候補）の合計件数
    private var activeResultCount: Int {
        displayedResults.count + (mode == .launcher ? displayedAppResults.count : 0)
    }

    /// 表示対象のウィンドウ項目一覧（既存ビューおよびテスト互換プロパティ）
    public var entries: [WindowEntry] {
        displayedResults.map(\.entry)
    }

    /// 現在ハイライト選択中のインデックス
    public private(set) var selectedIndex: Int = 0

    /// キー操作による選択カーソル移動の単調増加カウンタ（2 件循環や連続入力時もスライド方向を一意に識別する）
    public private(set) var selectionStepSequence: Int = 0

    /// 直近のキー選択移動方向（次へ: +1、前へ: -1、初期表示・リセット直後: 0）
    public private(set) var lastSelectionStepDirection: Int = 0

    /// パネル表示状態が変化した際に呼ばれる通知ハンドラ（互換用）
    public var onPresentationChanged: ((Bool) -> Void)?

    /// モードと終了理由付きでパネル表示状態の変化を通知するハンドラ
    public var onModePresentationChanged: ((SwitcherMode, SwitcherDismissReason?) -> Void)?

    /// 検索結果や候補件数が変化し、パネルリサイズが必要な際に呼ばれる通知ハンドラ
    public var onSearchResultsUpdated: (() -> Void)?

    /// 権限未許可の状態で起動操作が行われた際に呼ばれる通知ハンドラ
    public var onPermissionDenied: (() -> Void)?

    /// 自動 Space 移動等のクローズ操作完了後にパネルのフォーカス復元が必要な際に呼ばれる通知ハンドラ
    public var onPanelFocusRestoreNeeded: ((SwitcherMode) -> Void)?

    /// ステージマネージャ型のライブ前面表示直後に、自アプリをアクティブ化せずパネルのキー状態のみ復帰させたい際に呼ばれる通知ハンドラ
    public var onPanelKeyRestoreWithoutActivationNeeded: (() -> Void)?

    /// 現在の表示形式設定に応じたキャプチャ取得時の上限ピクセルサイズ
    public var currentCaptureMaxPixelSize: CGSize {
        StageManagerPreviewPolicy.captureMaxPixelSize(
            normalDisplayStyle: normalDisplayStyle,
            launcherDisplayStyle: launcherDisplayStyle
        )
    }

    /// 起動時に取得したスペース絞り込み前の全有効ウィンドウ一覧（MRU ソート済み・終了操作の枚数判定およびキャッシュ保護に使用）
    private var allValidEntries: [WindowEntry] = []

    /// 現在の表示モードおよびスペース絞り込み設定を適用した表示対象のウィンドウ一覧（MRU ソート済み）
    private var allEntries: [WindowEntry] = []

    /// 現在クローズ／終了処理の完了待ち（ローディング表示中）となっているウィンドウ項目 ID 集合
    public private(set) var closingWindowIDs: Set<String> = []

    /// 互換用：処理中のウィンドウが 1 件以上ある場合にその代表 ID を返す（処理中でない場合は nil）
    public var closingWindowID: String? {
        closingWindowIDs.first
    }

    /// 現在いずれかのウィンドウでクローズ／終了処理のローディング表示を実行中かどうか
    public var isClosingWindow: Bool {
        !closingWindowIDs.isEmpty
    }

    /// 表示セッションを識別する世代カウンタ（非同期クローズ復帰時のセッション跨ぎ防止用）
    private var presentationGeneration: Int = 0

    /// 別操作スペース一時遷移を伴い得る単一ウィンドウ終了要求の送出中カウンタ（この間のみ `.resignedActive` を抑止する）
    private var activeCloseRequestCount: Int = 0

    /// 単一ウィンドウ終了要求の送出中に `.resignedActive` による閉鎖を抑止したかどうか
    private var didSuppressResignActiveDuringCloseRequest: Bool = false

    /// 現在の表示セッションで自アプリの一時アクティブ化を行うべきかどうか
    public private(set) var shouldActivateAppForCurrentSession: Bool = false

    /// 現在の表示セッションがファイルドラッグ中の Tab 起動（修飾キー非保持式）かどうか
    public private(set) var isDragSessionForCurrentPresentation: Bool = false

    /// 現在の表示セッションでパネルをキーウィンドウにすべきかどうか（ドラッグ中断防止のためドラッグ起動時は false）
    public var shouldMakeKeyWindowForCurrentSession: Bool {
        !isDragSessionForCurrentPresentation
    }

    /// ウィンドウ取得・アクティブ化サービス
    private let windowService: any WindowServicing
    /// グローバルホットキー監視サービス
    private let hotKeyMonitor: any HotKeyMonitoring
    /// アクセシビリティ権限確認サービス
    private let permissionService: any AccessibilityPermissionServicing
    /// アプリアイコン取得サービス
    private let iconProvider: any IconProviding
    /// インストール済みアプリ取得・起動サービス
    private let installedAppService: (any InstalledAppServicing)?
    /// 画面収録権限確認・遷移サービス（キャプチャ表示型選択時のみ使用）
    private let screenRecordingPermissionService: (any ScreenRecordingPermissionServicing)?
    /// ウィンドウサムネイルキャプチャサービス（キャプチャ表示型選択時のみ使用）
    private let windowCaptureService: (any WindowCaptureServicing)?
    /// アプリ通知バッジ取得サービス（設定 ON のパネル表示時のみ非同期使用）
    private let notificationBadgeProvider: (any AppNotificationBadgeProviding)?

    /// ライブ前面表示に伴う一時的な `resignKey()` を抑止する猶予時間
    private static let livePreviewResignSuppressionDuration: Duration = .milliseconds(350)

    /// 1 ウィンドウ項目あたりのローディングスピナー表示上限時間（既定値は 5 秒）
    private let closeLoadingTimeout: Duration
    /// スピナー表示中のフォールバック生存確認ポーリング間隔（既定値は 80ms）
    private let closePollInterval: Duration
    /// スピナー上限到達後にパネル表示中の遅延完了を検知するための低頻度確認間隔（既定値は 500ms）
    private let postTimeoutPollInterval: Duration
    /// 別スペースへの切り替え直前に切り替え元ウィンドウの最新キャプチャ完了を待機する上限時間（既定値は 250ms）
    private let sourceCaptureWaitTimeout: Duration
    /// フォーカス遷移契機のピンポイントキャプチャ実行前のデバウンス待機時間（既定値は 300ms）
    private let focusCaptureDebounceDuration: Duration
    /// 操作スペース切替後（視覚効果あり／「視差効果を減らす」ON のクロスフェード共通）にフォーカス遷移キャプチャを待機するクールダウン時間（既定値は 600ms）
    private let spaceChangeCaptureCooldownDuration: Duration
    /// パネル表示中・フォーカス遷移時に異常フレームを検知した表示中ウィンドウを 1 回限定で再撮影するまでの待機時間（既定値は 380ms）
    private let partialClipRetryDelay: Duration
    /// ステージマネージャ型のライブ前面表示発動前のデバウンス待機時間（既定値は 100ms）
    private let stageManagerPreviewDebounceDuration: Duration
    /// 通常スイッチャー起動後にパネルの実表示を開始するまでの遅延時間（既定値は 120ms）
    private let normalPanelPresentationDelay: Duration
    /// 通常スイッチャーの遅延表示待機タスク
    private var panelPresentationDelayTask: Task<Void, Never>?
    /// 遅延待機中の通常スイッチャーで、実表示開始時のキャッシュ整理に使用するフィルタ前生ウィンドウ候補
    private var pendingDeferredPresentationRawCandidates: [RawWindowCandidate] = []
    /// ステージマネージャ型のプレビュー発動用デバウンスタスク
    private var stageManagerPreviewTask: Task<Void, Never>?
    /// ステージマネージャ型プレビュータスクの世代カウンタ（古い遅延タスクによる誤発動防止用）
    private var stageManagerPreviewGeneration: Int = 0
    /// 現在の表示セッション中にライブ前面表示を 1 回以上実行したかどうか（キャンセル時復元の判定用）
    private var didLivePreviewInCurrentSession: Bool = false
    /// パネル起動直前に現在操作スペース上で最前面だった元ウィンドウ（キャンセル時の復元先）
    private var livePreviewOriginalWindow: WindowEntry?
    /// 現在の表示セッションで直近に最前面へ表示済みとみなすウィンドウ ID（同一ウィンドウへの重複前面化防止用）
    private var lastLivePreviewedWindowID: String?
    /// ライブ前面表示に起因する `.resignedActive` 閉鎖を一時抑止する期限
    private var livePreviewResignSuppressionUntil: ContinuousClock.Instant?
    /// インストール済みアプリ一覧のバックグラウンド更新タスク
    private var installedAppsRefreshTask: Task<Void, Never>?
    /// パネル表示中のウィンドウサムネイル非同期取得タスク（通常はパネル閉鎖時に即キャンセル）
    private var captureRefreshTask: Task<Void, Never>?
    /// パネル由来キャプチャタスクの世代カウンタ（旧タスク完了時の状態上書き防止用）
    private var captureRefreshGeneration: Int = 0
    /// フォーカス遷移契機キャプチャのデバウンス待機・対象 ID 集約器
    private var focusCaptureAccumulator = WindowFocusCaptureAccumulator()
    /// フォーカス遷移契機のピンポイントサムネイル非同期取得タスク
    private var focusCaptureTask: Task<Void, Never>?
    /// フォーカス遷移契機キャプチャタスクの世代カウンタ（キャンセル・再スケジュール後の古い結果反映防止用）
    private var focusCaptureGeneration: Int = 0
    /// 直近の操作スペース切り替え（`.activeSpaceDidChange`）を検知した単調増加時刻
    private var lastSpaceChangeAt: ContinuousClock.Instant?
    /// パネル表示中に部分見切れとなった表示中ウィンドウの 1 回限定リトライタスク
    private var partialClipRetryTask: Task<Void, Never>?
    /// 部分見切れリトライタスクの世代カウンタ（パネル閉鎖・再オープン時の古い結果反映防止用）
    private var partialClipRetryGeneration: Int = 0
    /// 現在の表示セッションでリトライ待機中のウィンドウ ID 配列
    private var pendingPartialClipRetryWindowIDs: [UInt32] = []
    /// 現在の表示セッションですでに部分見切れリトライを予約・実行済みのウィンドウ ID 集合（最大 1 回制限用）
    private var retriedPartialClipWindowIDsInSession: Set<UInt32> = []
    /// パネル表示中の通知バッジ非同期取得タスク（パネル閉鎖・再オープン・設定 OFF 時に即キャンセル）
    private var badgeRefreshTask: Task<Void, Never>?
    /// 通知バッジ取得タスクの世代カウンタ（旧セッション完了時の状態上書き防止用）
    private var badgeRefreshGeneration: Int = 0
    /// 現在の表示セッションにおける切り替え元ウィンドウ（画面表示中の最前面ウィンドウ）の CGWindow ID
    private var sourceWindowIDForCurrentSession: UInt32?
    /// 現在の表示セッション中に切り替え元ウィンドウの最新キャプチャ試行が完了したかどうか
    private var isSourceWindowCaptureFinishedInSession: Bool = false
    /// 別スペース切り替え直前に切り替え元ウィンドウの完了を待つ非同期待機タスク
    private var pendingActivationTask: Task<Void, Never>?
    /// 切り替え直前の待機タスクを識別する世代カウンタ（再起動・停止・設定変更時の古い切替誤実行防止用）
    private var pendingActivationGeneration: Int = 0
    /// 切り替え直前の待機タスクが発生した表示モード（対象モードの非キャプチャ変更時にキャンセルするため）
    private var pendingActivationMode: SwitcherMode?
    /// 切り替え元ウィンドウの最新化完了を待っている継続クロージャ
    private var sourceCaptureWaitContinuation: CheckedContinuation<Void, Never>?
    /// 終了要求送出済みウィンドウ ID ごとの非同期完了監視タスク
    private var closeMonitorTasksByWindowID: [String: Task<Void, Never>] = [:]

    /// スイッチャー ViewModel を初期化する
    /// - Parameters:
    ///   - windowService: ウィンドウ情報サービス
    ///   - hotKeyMonitor: ホットキー監視サービス
    ///   - permissionService: 権限確認サービス
    ///   - iconProvider: アイコン取得サービス
    ///   - installedAppService: インストール済みアプリ取得・起動サービス（省略時はアプリ起動候補なし）
    ///   - screenRecordingPermissionService: 画面収録権限サービス（省略時は未設定）
    ///   - windowCaptureService: ウィンドウキャプチャサービス（省略時は未設定）
    ///   - notificationBadgeProvider: アプリ通知バッジ取得サービス（省略時は未設定）
    ///   - normalDisplayStyle: 通常スイッチャーの初期表示形式
    ///   - launcherDisplayStyle: 検索ランチャーの初期表示形式
    ///   - normalStageManagerPosition: 通常スイッチャーのステージマネージャ初期表示位置（既定値は `.left`）
    ///   - launcherStageManagerPosition: 検索ランチャーのステージマネージャ初期表示位置（既定値は `.left`）
    ///   - isNormalSwitcherGroupedByApp: 通常スイッチャーの初期アプリグルーピング設定（既定値は true）
    ///   - isLauncherGroupedByApp: 検索ランチャーの初期アプリグルーピング設定（既定値は true）
    ///   - isNormalSwitcherCurrentSpaceOnly: 通常スイッチャーの「現在の操作スペースのみ表示」初期設定（既定値は false）
    ///   - isLauncherCurrentSpaceOnly: 検索ランチャーの「現在の操作スペースのみ表示」初期設定（既定値は false）
    ///   - windowTitleTruncationMode: ウィンドウタイトルの初期省略位置設定（既定値は .middle）
    ///   - isShowNotificationBadgesEnabled: 通知バッジ表示の初期設定（既定値は true）
    ///   - captureExclusionRules: 初期適用するキャプチャ除外ルール一覧（既定値は空配列）
    ///   - resolvedLanguage: パネル表示に使用する解決済み言語（既定値は日本語）
    ///   - closeLoadingTimeout: 1 項目あたりのローディングスピナー表示上限時間（既定値は 5 秒）
    ///   - closePollInterval: スピナー表示中のフォールバック生存確認間隔（既定値は 80ms）
    ///   - postTimeoutPollInterval: スピナー上限到達後の低頻度フォールバック確認間隔（既定値は 500ms）
    ///   - sourceCaptureWaitTimeout: 別スペース切り替え直前に切り替え元ウィンドウの最新キャプチャ完了を待機する上限時間（既定値は 250ms）
    ///   - focusCaptureDebounceDuration: フォーカス遷移契機キャプチャ実行前のデバウンス待機時間（既定値は 300ms）
    ///   - spaceChangeCaptureCooldownDuration: スペース切替後（視覚効果あり／視差効果を減らす ON 共通）にフォーカス遷移キャプチャを待機するクールダウン時間（既定値は 600ms）
    ///   - partialClipRetryDelay: パネル表示中・フォーカス遷移時の異常フレーム検知に対する 1 回限定リトライ待機時間（既定値は 380ms）
    ///   - stageManagerPreviewDebounceDuration: ステージマネージャ型のライブ前面表示発動前デバウンス時間（既定値は 180ms）
    ///   - normalPanelPresentationDelay: 通常スイッチャー起動後にパネルの実表示を開始するまでの遅延時間（既定値は 120ms）
    public init(
        windowService: any WindowServicing,
        hotKeyMonitor: any HotKeyMonitoring,
        permissionService: any AccessibilityPermissionServicing,
        iconProvider: any IconProviding,
        installedAppService: (any InstalledAppServicing)? = nil,
        screenRecordingPermissionService: (any ScreenRecordingPermissionServicing)? = nil,
        windowCaptureService: (any WindowCaptureServicing)? = nil,
        notificationBadgeProvider: (any AppNotificationBadgeProviding)? = nil,
        normalDisplayStyle: SwitcherDisplayStyle = .default,
        launcherDisplayStyle: LauncherDisplayStyle = .default,
        normalStageManagerPosition: StageManagerPosition = .default,
        launcherStageManagerPosition: StageManagerPosition = .default,
        isNormalSwitcherGroupedByApp: Bool = true,
        isLauncherGroupedByApp: Bool = true,
        isNormalSwitcherCurrentSpaceOnly: Bool = false,
        isLauncherCurrentSpaceOnly: Bool = false,
        windowTitleTruncationMode: WindowTitleTruncationMode = .default,
        isShowNotificationBadgesEnabled: Bool = true,
        captureExclusionRules: [CaptureExclusionRule] = [],
        resolvedLanguage: ResolvedAppLanguage = .japanese,
        closeLoadingTimeout: Duration = .seconds(5),
        closePollInterval: Duration = .milliseconds(80),
        postTimeoutPollInterval: Duration = .milliseconds(500),
        sourceCaptureWaitTimeout: Duration = .milliseconds(250),
        focusCaptureDebounceDuration: Duration = .milliseconds(300),
        spaceChangeCaptureCooldownDuration: Duration = WindowCaptureValidationPolicy.defaultSpaceChangeCooldownDuration,
        partialClipRetryDelay: Duration = WindowCaptureValidationPolicy.defaultPartialClipRetryDelay,
        stageManagerPreviewDebounceDuration: Duration = StageManagerPreviewPolicy.defaultPreviewDebounceDuration,
        normalPanelPresentationDelay: Duration = SwitcherViewModel.defaultNormalPanelPresentationDelay
    ) {
        self.windowService = windowService
        self.hotKeyMonitor = hotKeyMonitor
        self.permissionService = permissionService
        self.iconProvider = iconProvider
        self.installedAppService = installedAppService
        self.screenRecordingPermissionService = screenRecordingPermissionService
        self.windowCaptureService = windowCaptureService
        self.notificationBadgeProvider = notificationBadgeProvider
        self.normalDisplayStyle = normalDisplayStyle
        self.launcherDisplayStyle = launcherDisplayStyle
        self.configuredLauncherDisplayStyle = launcherDisplayStyle
        self.normalStageManagerPosition = normalStageManagerPosition
        self.launcherStageManagerPosition = launcherStageManagerPosition
        self.configuredLauncherStageManagerPosition = launcherStageManagerPosition
        self.isNormalSwitcherGroupedByApp = isNormalSwitcherGroupedByApp
        self.isLauncherGroupedByApp = isLauncherGroupedByApp
        self.isNormalSwitcherCurrentSpaceOnly = isNormalSwitcherCurrentSpaceOnly
        self.isLauncherCurrentSpaceOnly = isLauncherCurrentSpaceOnly
        self.windowTitleTruncationMode = windowTitleTruncationMode
        self.isShowNotificationBadgesEnabled = isShowNotificationBadgesEnabled
        self.captureExclusionRules = captureExclusionRules
        self.captureExclusionMatcher = CaptureExclusionMatcher(rules: captureExclusionRules)
        self.resolvedLanguage = resolvedLanguage
        self.closeLoadingTimeout = closeLoadingTimeout
        self.closePollInterval = closePollInterval
        self.postTimeoutPollInterval = postTimeoutPollInterval
        self.sourceCaptureWaitTimeout = sourceCaptureWaitTimeout
        self.focusCaptureDebounceDuration = focusCaptureDebounceDuration
        self.spaceChangeCaptureCooldownDuration = spaceChangeCaptureCooldownDuration
        self.partialClipRetryDelay = partialClipRetryDelay
        self.stageManagerPreviewDebounceDuration = stageManagerPreviewDebounceDuration
        self.normalPanelPresentationDelay = normalPanelPresentationDelay

        // 初期除外ルールが 1 件以上登録されている場合はキャプチャサービスへ即時同期する
        if !captureExclusionRules.isEmpty {
            self.windowCaptureService?.updateExclusionRules(captureExclusionRules)
        }

        // OS 通知で検知したウィンドウ破棄・アプリ終了・アクティブウィンドウ遷移を処理する
        self.windowService.onWindowLifecycleEvent = { [weak self] event in
            self?.handleWindowLifecycleEvent(event)
        }
    }

    /// パネルの実表示を短い遅延後に開始すべきかを判定する純粋関数
    /// - Parameters:
    ///   - mode: 起動先の表示モード
    ///   - isDragSession: ファイルドラッグ中の Tab 単独起動セッションかどうか
    ///   - requiresAppActivation: セキュア入力保護下などで一時アプリアクティブ化が必要かどうか
    ///   - delay: 設定されているパネル表示遅延時間
    /// - Returns: パネル表示を遅延させる場合は true、即時表示する場合は false
    public static func shouldDeferPanelPresentation(
        mode: SwitcherMode,
        isDragSession: Bool,
        requiresAppActivation: Bool,
        delay: Duration
    ) -> Bool {
        mode == .normal && !isDragSession && !requiresAppActivation && delay > .zero
    }

    /// パネル表示に使用する解決済み言語を即時更新する
    /// - Parameter language: 新しい解決済み言語
    public func updateLanguage(_ language: ResolvedAppLanguage) {
        guard resolvedLanguage != language else { return }
        resolvedLanguage = language
        if isPanelVisible {
            onSearchResultsUpdated?()
        }
    }

    /// ウィンドウタイトルの省略位置設定を即時更新する
    /// - Parameter mode: 新しい省略位置設定
    public func updateWindowTitleTruncationMode(_ mode: WindowTitleTruncationMode) {
        guard windowTitleTruncationMode != mode else { return }
        windowTitleTruncationMode = mode
    }

    /// 通知バッジ表示設定を即時更新する（OFF 時は進行中タスクをキャンセルし保持中バッジをクリア、表示中に ON へ戻した場合は再取得を開始する）
    /// - Parameter enabled: 通知バッジを表示する場合は true
    public func updateShowNotificationBadges(_ enabled: Bool) {
        guard isShowNotificationBadgesEnabled != enabled else { return }
        isShowNotificationBadgesEnabled = enabled
        if enabled {
            if isPanelVisible {
                scheduleNotificationBadgesRefresh()
            }
        } else {
            cancelNotificationBadgesRefreshTask()
            notificationBadges = .empty
        }
    }

    /// キャプチャ除外ルール一覧を即時更新し、進行中のキャプチャタスクをキャンセルしたうえでメモリ上のサムネイルキャッシュを破棄する
    /// - Note: 最小権限原則を維持するため、本メソッドでは画面収録権限の確認・要求や新規キャプチャ実行は一切行わない
    /// - Parameter rules: 新しく適用するキャプチャ除外ルール一覧
    public func updateCaptureExclusionRules(_ rules: [CaptureExclusionRule]) {
        guard captureExclusionRules != rules else { return }
        captureExclusionRules = rules
        captureExclusionMatcher = CaptureExclusionMatcher(rules: rules)
        windowCaptureService?.updateExclusionRules(rules)
        cancelPendingActivation()
        clearCaptureState(clearServiceCache: true)
    }

    /// 指定されたウィンドウ項目が現在のキャプチャ除外ルールに一致するかを返す
    /// - Parameter entry: 判定対象のウィンドウ項目
    /// - Returns: キャプチャ除外対象に一致する場合は true
    public func isCaptureExcluded(_ entry: WindowEntry) -> Bool {
        captureExclusionMatcher.isExcluded(entry)
    }

    /// 指定ウィンドウに対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameter entry: 対象のウィンドウ項目
    /// - Returns: 設定 ON かつ該当バッジが存在する場合はバッジ文字列、それ以外は nil
    public func badgeLabel(for entry: WindowEntry) -> String? {
        guard isShowNotificationBadgesEnabled else { return nil }
        return notificationBadges.badgeLabel(for: entry)
    }

    /// 指定アプリ起動候補に対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameter app: 対象の起動可能アプリケーション
    /// - Returns: 設定 ON かつ該当バッジが存在する場合はバッジ文字列、それ以外は nil
    public func badgeLabel(for app: LaunchableApp) -> String? {
        guard isShowNotificationBadgesEnabled else { return nil }
        return notificationBadges.badgeLabel(for: app)
    }

    /// アプリグループ見出しに対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameters:
    ///   - bundleIdentifier: グループ所属アプリのバンドル識別子
    ///   - applicationName: グループ見出しに表示するアプリケーション名
    /// - Returns: 設定 ON かつ該当バッジが存在する場合はバッジ文字列、それ以外は nil
    public func badgeLabel(bundleIdentifier: String?, applicationName: String) -> String? {
        guard isShowNotificationBadgesEnabled else { return nil }
        return notificationBadges.badgeLabel(
            bundleIdentifier: bundleIdentifier,
            bundleURL: nil,
            applicationName: applicationName
        )
    }

    /// 指定されたプロセス ID のアプリアイコンを取得する
    /// - Parameter pid: アプリケーションのプロセス ID
    /// - Returns: アプリアイコン画像（取得できない場合は nil）
    public func icon(for pid: Int32) -> NSImage? {
        iconProvider.icon(for: pid)
    }

    /// 指定されたアプリケーションバンドル URL のアプリアイコンを取得する
    /// - Parameter url: アプリケーションバンドルの URL
    /// - Returns: アプリアイコン画像（取得できない場合は nil）
    public func icon(forAppURL url: URL) -> NSImage? {
        iconProvider.icon(forAppURL: url)
    }

    /// ランチャー検索用にインストール済みアプリ一覧をバックグラウンドで事前取得する
    public func preloadInstalledApps() {
        scheduleInstalledAppsRefresh()
    }

    /// ステージマネージャ型のカードホバー状態を更新する
    /// - Parameters:
    ///   - windowID: ホバー状態が変化したウィンドウ ID
    ///   - isHovered: ホバー開始時は true、離脱時は false
    public func updateHoveredWindow(id windowID: String, isHovered: Bool) {
        if isHovered {
            hoveredWindowID = windowID
        } else if hoveredWindowID == windowID {
            hoveredWindowID = nil
        }
    }

    /// ステージマネージャ型検索ランチャーのスクロール上端 Y 座標（ビューポート基準）を更新する
    /// - Parameter originY: ビューポート上端を 0 としたコンテンツ上端の Y 座標（ポイント）
    public func updateStageManagerLauncherScrollOriginY(_ originY: CGFloat) {
        guard originY.isFinite, abs(stageManagerLauncherScrollOriginY - originY) >= 0.25 else {
            return
        }
        stageManagerLauncherScrollOriginY = originY
    }

    /// ステージマネージャ型検索ランチャーのスクロール領域実測ビューポート高さを更新する
    /// - Parameter height: 実測されたビューポート高さ（ポイント）
    public func updateStageManagerLauncherViewportHeight(_ height: CGFloat) {
        guard height.isFinite, height > 0, abs(stageManagerLauncherViewportHeight - height) >= 0.5 else {
            return
        }
        stageManagerLauncherViewportHeight = height
    }

    /// ステージマネージャ型検索ランチャーのパネル上端からスクロール領域上端までの実測 Y 座標を更新する
    /// - Parameter minY: パネル上端基準で実測されたスクロール領域の上端 Y 座標（ポイント）
    public func updateStageManagerLauncherScrollViewportMinY(_ minY: CGFloat) {
        guard minY.isFinite, minY >= 0, abs(stageManagerLauncherScrollViewportMinY - minY) >= 0.5 else {
            return
        }
        stageManagerLauncherScrollViewportMinY = minY
    }

    /// ステージマネージャ型検索ランチャーのパネル全体実測高さを更新する
    /// - Parameter height: 実測されたパネル全体の高さ（ポイント）
    public func updateStageManagerLauncherPanelHeight(_ height: CGFloat) {
        guard height.isFinite, height > 0, abs(stageManagerLauncherPanelHeight - height) >= 0.5 else {
            return
        }
        stageManagerLauncherPanelHeight = height
    }

    /// ステージマネージャ型検索ランチャー（上・下配置）の横スクロール左端 X 座標（ビューポート基準）を更新する
    /// - Parameter originX: ビューポート左端を 0 としたコンテンツ左端の X 座標（ポイント）
    public func updateStageManagerLauncherScrollOriginX(_ originX: CGFloat) {
        guard originX.isFinite, abs(stageManagerLauncherScrollOriginX - originX) >= 0.25 else {
            return
        }
        stageManagerLauncherScrollOriginX = originX
    }

    /// ステージマネージャ型検索ランチャー（上・下配置）の横スクロール領域実測ビューポート横幅を更新する
    /// - Parameter width: 実測されたビューポート横幅（ポイント）
    public func updateStageManagerLauncherViewportWidth(_ width: CGFloat) {
        guard width.isFinite, width > 0, abs(stageManagerLauncherViewportWidth - width) >= 0.5 else {
            return
        }
        stageManagerLauncherViewportWidth = width
    }

    /// ステージマネージャ型検索ランチャー（上・下配置）のパネル左端から横スクロール領域左端までの実測 X 座標を更新する
    /// - Parameter minX: パネル左端基準で実測された横スクロール領域の左端 X 座標（ポイント）
    public func updateStageManagerLauncherScrollViewportMinX(_ minX: CGFloat) {
        guard minX.isFinite, minX >= 0, abs(stageManagerLauncherScrollViewportMinX - minX) >= 0.5 else {
            return
        }
        stageManagerLauncherScrollViewportMinX = minX
    }

    /// ステージマネージャ型検索ランチャー（上・下配置）のパネル全体実測横幅を更新する
    /// - Parameter width: 実測されたパネル全体の横幅（ポイント）
    public func updateStageManagerLauncherPanelWidth(_ width: CGFloat) {
        guard width.isFinite, width > 0, abs(stageManagerLauncherPanelWidth - width) >= 0.5 else {
            return
        }
        stageManagerLauncherPanelWidth = width
    }

    /// 上・下配置の検索バー直結「アプリを起動」縦リストの現在スクロール位置を更新する
    /// - Parameter originY: ビューポート上端を 0 としたコンテンツ上端の Y 座標（ポイント）
    public func updateStageManagerHorizontalAppLaunchScrollOriginY(_ originY: CGFloat) {
        guard originY.isFinite, abs(stageManagerHorizontalAppLaunchScrollOriginY - originY) >= 0.25 else {
            return
        }
        stageManagerHorizontalAppLaunchScrollOriginY = originY
    }

    /// 上・下配置の検索バー直結「アプリを起動」縦リストへ AppKit 直接スクロール要求を発行する
    /// - Parameters:
    ///   - offsetFromStart: コンテンツ上端からの目標スクロール距離（ポイント）
    ///   - animated: 滑らかなアニメーションを適用する場合は true
    public func requestStageManagerHorizontalAppLaunchScroll(
        offsetFromStart: CGFloat,
        animated: Bool
    ) {
        guard offsetFromStart.isFinite else { return }
        let clamped = max(offsetFromStart, 0)
        stageManagerDirectScrollToken &+= 1
        stageManagerHorizontalAppLaunchScrollRequest = StageManagerScrollRequest(
            token: stageManagerDirectScrollToken,
            axis: .vertical,
            offsetFromStart: clamped,
            animated: animated
        )
    }

    /// 上・下配置の横ウィンドウ帯へ AppKit 直接スクロール要求を発行する
    /// - Parameters:
    ///   - offsetFromStart: コンテンツ左端からの目標スクロール距離（ポイント）
    ///   - animated: 滑らかなアニメーションを適用する場合は true
    public func requestStageManagerHorizontalWindowScroll(
        offsetFromStart: CGFloat,
        animated: Bool
    ) {
        guard offsetFromStart.isFinite else { return }
        let clamped = max(offsetFromStart, 0)
        stageManagerDirectScrollToken &+= 1
        stageManagerHorizontalWindowScrollRequest = StageManagerScrollRequest(
            token: stageManagerDirectScrollToken,
            axis: .horizontal,
            offsetFromStart: clamped,
            animated: animated
        )
    }

    /// ステージマネージャ型検索ランチャーのスクロール位置オフセットを先頭（0）へリセットする
    public func resetStageManagerLauncherScrollOriginY() {
        stageManagerLauncherScrollOriginY = 0
        stageManagerLauncherScrollOriginX = 0
        stageManagerHorizontalAppLaunchScrollOriginY = 0
    }

    /// ステージマネージャ型検索ランチャーのスクロール位置および各種実測レイアウトメトリクスを初期状態へリセットする
    public func resetStageManagerLauncherScrollMetrics() {
        stageManagerLauncherScrollOriginY = 0
        stageManagerLauncherViewportHeight = 0
        stageManagerLauncherScrollViewportMinY = 0
        stageManagerLauncherPanelHeight = 0
        stageManagerLauncherScrollOriginX = 0
        stageManagerLauncherViewportWidth = 0
        stageManagerLauncherScrollViewportMinX = 0
        stageManagerLauncherPanelWidth = 0
        stageManagerHorizontalAppLaunchScrollOriginY = 0
        stageManagerHorizontalAppLaunchScrollRequest = nil
        stageManagerHorizontalWindowScrollRequest = nil
    }

    /// 通常スイッチャーのステージマネージャ表示位置を即時更新する
    /// - Parameter position: 新しい配置位置
    public func updateNormalStageManagerPosition(_ position: StageManagerPosition) {
        guard normalStageManagerPosition != position else { return }
        normalStageManagerPosition = position
        if mode == .normal && normalDisplayStyle == .stageManager {
            resetDrumRollSlideOffset()
            if isPanelVisible {
                onSearchResultsUpdated?()
            }
        }
    }

    /// 検索ランチャーのステージマネージャ表示位置を更新する
    /// 検索ランチャー表示中（`mode == .launcher`）はパネルの配置アンカーやスクロール状態の不整合を防ぐため即時反映せず、
    /// 最新設定のみ保持してパネル閉鎖後および次回起動時から適用する
    /// - Parameter position: 新しい配置位置
    public func updateLauncherStageManagerPosition(_ position: StageManagerPosition) {
        guard configuredLauncherStageManagerPosition != position else { return }
        configuredLauncherStageManagerPosition = position
        // 検索ランチャー表示中は現在セッションの表示位置とスクロール状態を固定する
        guard mode != .launcher else { return }
        launcherStageManagerPosition = position
    }

    /// ドラムロールのスライドオフセットおよび退場・登場フェード状態を即座にリセットし、進行中の復帰アニメーションを無効化する
    public func resetDrumRollSlideOffset() {
        drumRollSlideToken &+= 1
        drumRollSlideStartOffsetY = 0
        drumRollSlideAnimationStartedAt = nil
        drumRollSlideOffsetY = 0
        drumRollTransition = nil
        drumRollTransitionProgress = 1.0
    }

    /// ドラムロールのスライド開始オフセットを設定し、対応する世代トークンを返す
    /// - Parameter offsetY: 開始時の垂直オフセット（ポイント）
    /// - Returns: このスライド要求を識別する世代トークン
    public func beginDrumRollSlideOffset(_ offsetY: CGFloat) -> Int {
        drumRollSlideToken &+= 1
        drumRollSlideStartOffsetY = offsetY
        drumRollSlideAnimationStartedAt = nil
        drumRollSlideOffsetY = offsetY
        drumRollTransitionProgress = 0.0
        return drumRollSlideToken
    }

    /// 指定トークンが最新のスライド要求と一致する場合に限り、スライドオフセットを 0・フェード進捗を 1.0 へ遷移させる
    /// - Parameter token: 発行済みのドラムロール世代トークン
    public func completeDrumRollSlideOffsetIfCurrent(token: Int) {
        guard drumRollSlideToken == token else { return }
        drumRollSlideAnimationStartedAt = ProcessInfo.processInfo.systemUptime
        drumRollSlideOffsetY = 0
        drumRollTransitionProgress = 1.0
    }

    /// 指定トークンが最新のスライド要求と一致する場合に限り、アニメーション完了後のスライド追跡状態および一時退場カード参照を破棄する
    /// - Parameter token: 発行済みのドラムロール世代トークン
    public func finishDrumRollTransitionIfCurrent(token: Int) {
        guard drumRollSlideToken == token else { return }
        drumRollSlideStartOffsetY = 0
        drumRollSlideAnimationStartedAt = nil
        drumRollTransition = nil
        drumRollTransitionProgress = 1.0
    }

    /// 通常スイッチャーのステージマネージャ型における選択移動と同時にドラムロールの開始オフセットおよび退場・登場遷移モデルを同期設定する
    /// `selectedIndex` 更新と同一フレームで状態を確定することで、1 フレームの逆戻りチラつきや連打時の移動途切れ・退場カード消失を防ぐ
    /// - Parameters:
    ///   - direction: 移動方向（次へ: +1、前へ: -1）
    ///   - previousSelectedIndex: 移動直前の選択インデックス
    private func prepareDrumRollSlideForSelectionStep(
        direction: Int,
        previousSelectedIndex: Int
    ) {
        guard mode == .normal,
              normalDisplayStyle == .stageManager,
              displayedResults.count >= 2,
              direction != 0 else {
            return
        }

        let position = normalStageManagerPosition
        let hasPermissionBanner = isCaptureActiveForCurrentMode && !isScreenRecordingGranted
        let maxViewportExtent: CGFloat = position.isHorizontal
            ? SwitcherPanelLayout.maxStageManagerHorizontalScrollWidth(
                availableScreenWidth: availableScreenSize.width
            )
            : SwitcherPanelLayout.maxStageManagerScrollHeight(
                availableScreenHeight: availableScreenSize.height,
                hasSearchHeader: false,
                hasPermissionBanner: hasPermissionBanner
            )
        let isGrouped = isGroupingActiveForCurrentMode && !displayedGroups.isEmpty
        let previousLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: displayedResults,
            selectedIndex: previousSelectedIndex,
            isGrouped: isGrouped,
            maxViewportHeight: maxViewportExtent,
            position: position
        )
        let nextLayout = SwitcherStageManagerLayout.buildDrumRollLayout(
            windowResults: displayedResults,
            selectedIndex: selectedIndex,
            isGrouped: isGrouped,
            maxViewportHeight: maxViewportExtent,
            position: position
        )
        // 次へ（+1）時は新しい並びを上方向へスライドさせるため +step から 0 へ戻す
        // 前へ（-1）時は新しい並びを下方向へスライドさせるため -step から 0 へ戻す
        let stepOffset: CGFloat = direction > 0
            ? nextLayout.forwardStepDistance
            : -nextLayout.backwardStepDistance
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = drumRollSlideAnimationStartedAt.map { now - $0 }
        let previousRemainingOffset = SwitcherStageManagerLayout.estimatedRemainingDrumRollOffset(
            previousStartOffset: drumRollSlideStartOffsetY,
            elapsedTime: elapsed
        )
        let resolvedOffset = SwitcherStageManagerLayout.resolvedDrumRollStartOffset(
            stepOffset: stepOffset,
            previousStartOffset: drumRollSlideStartOffsetY,
            elapsedTime: elapsed
        )
        let transition = SwitcherStageManagerLayout.buildDrumRollTransition(
            previousLayout: previousLayout,
            nextLayout: nextLayout,
            direction: direction,
            previousSlideOffset: previousRemainingOffset,
            resolvedSlideOffset: resolvedOffset
        )

        drumRollSlideToken &+= 1
        drumRollSlideStartOffsetY = resolvedOffset
        drumRollSlideAnimationStartedAt = nil
        drumRollSlideOffsetY = resolvedOffset
        drumRollTransition = transition
        // 超過時で transition == nil の場合も上下端通過カードの縮小ロールを同期補間するため、スライド発生時は進捗 0.0 から開始する
        drumRollTransitionProgress = (transition == nil && resolvedOffset == 0) ? 1.0 : 0.0
    }

    /// 権限剥奪・監視停止・アプリ終了時に進行中のキャプチャタスク・切り替え待機タスクを即座にキャンセルしキャッシュを全破棄する
    public func stopCaptureWork() {
        cancelStageManagerPreviewTask()
        windowService.endLivePreviewSuppression()
        cancelPendingActivation()
        cancelFocusCaptureTask()
        clearCaptureState(clearServiceCache: true)
    }

    /// 通常スイッチャーの表示形式を更新し、通常・ランチャーの双方が非キャプチャとなった場合は一時キャプチャキャッシュを即時破棄する
    /// ただし検索ランチャーが現在キャプチャ使用形式で表示中の場合は表示中セッションを維持し、閉鎖後にキャッシュを破棄する
    /// - Parameter style: 新しい表示形式
    public func updateNormalDisplayStyle(_ style: SwitcherDisplayStyle) {
        normalDisplayStyle = style
        if !usesCaptureDisplayStyle {
            if mode == .launcher && isCaptureActiveForCurrentMode {
                // キャプチャ使用中の検索ランチャー表示を崩さないよう、キャッシュ破棄はセッション終了後へ繰り延べる
                hasPendingCaptureCacheCleanup = true
                cancelFocusCaptureTask()
            } else {
                cancelPendingActivation()
                clearCaptureState(clearServiceCache: true)
            }
        } else {
            hasPendingCaptureCacheCleanup = false
            if !style.usesCapture {
                if mode == .normal {
                    clearCaptureState(clearServiceCache: false)
                }
                if pendingActivationMode == .normal {
                    cancelPendingActivation()
                    cancelCaptureRefreshTask()
                }
            }
        }
        if style.usesGridLayout && !displayedResults.isEmpty {
            recalculateGridColumnCount()
        }
        if mode == .normal {
            resetDrumRollSlideOffset()
            if isPanelVisible {
                scheduleStageManagerPreviewUpdate()
            }
        }
    }

    /// 検索ランチャーの表示形式を更新する
    /// 検索ランチャー表示中（`mode == .launcher`）はパネルの配置・外枠スタイルとの不整合を防ぐため即時反映せず、
    /// 最新設定のみ保持してパネル閉鎖後（別スペース切替直前の元ウィンドウキャプチャ待機がある場合は完了後）に反映・必要時キャッシュ破棄する
    /// 検索ランチャー非表示中（`mode != .launcher`）は即座に反映し、双方非キャプチャとなった場合は一時キャプチャキャッシュを即時破棄する
    /// - Parameter style: 新しい検索ランチャー表示形式
    public func updateLauncherDisplayStyle(_ style: LauncherDisplayStyle) {
        configuredLauncherDisplayStyle = style
        if mode == .launcher {
            // 表示中セッションがキャプチャ使用中で最新設定が双方非キャプチャになった場合のみ、終了後のキャッシュ破棄を予約する
            if !usesCaptureDisplayStyle && isCaptureActiveForCurrentMode {
                hasPendingCaptureCacheCleanup = true
                cancelFocusCaptureTask()
            } else if usesCaptureDisplayStyle {
                hasPendingCaptureCacheCleanup = false
            }
            return
        }

        launcherDisplayStyle = style
        if !usesCaptureDisplayStyle {
            cancelPendingActivation()
            clearCaptureState(clearServiceCache: true)
        } else {
            hasPendingCaptureCacheCleanup = false
            if !style.usesCapture, pendingActivationMode == .launcher {
                cancelPendingActivation()
                cancelCaptureRefreshTask()
            }
        }
    }

    /// 検索ランチャーの最新設定（表示形式・ステージマネージャ表示位置）を適用中プロパティへ同期する
    private func syncConfiguredLauncherAppearanceSettings() {
        if launcherDisplayStyle != configuredLauncherDisplayStyle {
            launcherDisplayStyle = configuredLauncherDisplayStyle
        }
        if launcherStageManagerPosition != configuredLauncherStageManagerPosition {
            launcherStageManagerPosition = configuredLauncherStageManagerPosition
        }
    }

    /// 通常スイッチャーのアプリグルーピング設定を更新し、通常モード表示中であれば表示順とグループ構造を即時再構築する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func updateNormalSwitcherGrouping(_ enabled: Bool) {
        guard isNormalSwitcherGroupedByApp != enabled else { return }
        isNormalSwitcherGroupedByApp = enabled
        guard mode == .normal else { return }

        let selectedWindowID = displayedResults.indices.contains(selectedIndex)
            ? displayedResults[selectedIndex].entry.id
            : nil
        rebuildNormalDisplayedResults()
        if let selectedWindowID,
           let nextIndex = displayedResults.firstIndex(where: { $0.entry.id == selectedWindowID }) {
            selectedIndex = nextIndex
        } else {
            selectedIndex = SwitcherSelection.indexAfterRemoval(
                current: selectedIndex,
                remainingCount: activeResultCount
            )
        }
        if normalDisplayStyle.usesGridLayout {
            recalculateGridColumnCount()
        }
        resetDrumRollSlideOffset()
        if isPanelVisible {
            onSearchResultsUpdated?()
            scheduleStageManagerPreviewUpdate()
        }
    }

    /// 検索ランチャーのアプリグルーピング設定を更新し、ランチャーモード表示中であれば表示順とグループ構造を即時再構築する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func updateLauncherGrouping(_ enabled: Bool) {
        guard isLauncherGroupedByApp != enabled else { return }
        isLauncherGroupedByApp = enabled
        guard mode == .launcher else { return }

        let selectedWindowID = displayedResults.indices.contains(selectedIndex)
            ? displayedResults[selectedIndex].entry.id
            : nil
        let selectedAppID: String?
        if selectedWindowID == nil {
            let appIndex = selectedIndex - displayedResults.count
            selectedAppID = displayedAppResults.indices.contains(appIndex) ? displayedAppResults[appIndex].id : nil
        } else {
            selectedAppID = nil
        }

        updateLauncherSearchResults(for: searchQuery)
        if let selectedWindowID,
           let nextIndex = displayedResults.firstIndex(where: { $0.entry.id == selectedWindowID }) {
            selectedIndex = nextIndex
        } else if let selectedAppID,
                  let appIndex = displayedAppResults.firstIndex(where: { $0.id == selectedAppID }) {
            selectedIndex = displayedResults.count + appIndex
        } else {
            selectedIndex = SwitcherSelection.indexAfterRemoval(
                current: selectedIndex,
                remainingCount: activeResultCount
            )
        }
        onSearchResultsUpdated?()
        scheduleStageManagerPreviewUpdate()
    }

    /// 通常スイッチャーの「現在の操作スペースのみ表示」設定を更新し、通常モード表示中であれば候補一覧を即時再構築する
    /// - Parameter enabled: 現在の操作スペースのウィンドウのみを表示する場合は true
    public func updateNormalSwitcherCurrentSpaceOnly(_ enabled: Bool) {
        guard isNormalSwitcherCurrentSpaceOnly != enabled else { return }
        isNormalSwitcherCurrentSpaceOnly = enabled
        guard mode == .normal else { return }

        let selectedWindowID = displayedResults.indices.contains(selectedIndex)
            ? displayedResults[selectedIndex].entry.id
            : nil
        allEntries = WindowFilter.filterBySpace(allValidEntries, currentSpaceOnly: enabled)
        if allEntries.isEmpty {
            dismiss(reason: .cancelled)
            windowService.endLivePreviewSuppression()
            return
        }

        rebuildNormalDisplayedResults()
        if let selectedWindowID,
           let nextIndex = displayedResults.firstIndex(where: { $0.entry.id == selectedWindowID }) {
            selectedIndex = nextIndex
        } else {
            selectedIndex = SwitcherSelection.indexAfterRemoval(
                current: selectedIndex,
                remainingCount: activeResultCount
            )
        }
        if normalDisplayStyle.usesGridLayout {
            recalculateGridColumnCount()
        }
        resetDrumRollSlideOffset()
        if isPanelVisible {
            if !enabled {
                refreshThumbnailsForRevealedEntriesIfNeeded()
            }
            onSearchResultsUpdated?()
            scheduleStageManagerPreviewUpdate()
        }
    }

    /// 検索ランチャーの「現在の操作スペースのみ表示」設定を更新し、ランチャーモード表示中であれば検索結果・起動候補を即時再構築する
    /// - Parameter enabled: 現在の操作スペースのウィンドウのみを表示する場合は true
    public func updateLauncherCurrentSpaceOnly(_ enabled: Bool) {
        guard isLauncherCurrentSpaceOnly != enabled else { return }
        isLauncherCurrentSpaceOnly = enabled
        guard mode == .launcher else { return }

        let selectedWindowID = displayedResults.indices.contains(selectedIndex)
            ? displayedResults[selectedIndex].entry.id
            : nil
        let selectedAppID: String?
        if selectedWindowID == nil {
            let appIndex = selectedIndex - displayedResults.count
            selectedAppID = displayedAppResults.indices.contains(appIndex) ? displayedAppResults[appIndex].id : nil
        } else {
            selectedAppID = nil
        }

        allEntries = WindowFilter.filterBySpace(allValidEntries, currentSpaceOnly: enabled)
        updateLauncherSearchResults(for: searchQuery)
        if let selectedWindowID,
           let nextIndex = displayedResults.firstIndex(where: { $0.entry.id == selectedWindowID }) {
            selectedIndex = nextIndex
        } else if let selectedAppID,
                  let appIndex = displayedAppResults.firstIndex(where: { $0.id == selectedAppID }) {
            selectedIndex = displayedResults.count + appIndex
        } else {
            selectedIndex = SwitcherSelection.indexAfterRemoval(
                current: selectedIndex,
                remainingCount: activeResultCount
            )
        }
        if !enabled {
            refreshThumbnailsForRevealedEntriesIfNeeded()
        }
        onSearchResultsUpdated?()
        scheduleStageManagerPreviewUpdate()
    }

    /// パネル表示中にスペース絞り込み解除で新たに表示対象へ加わったウィンドウのキャッシュ参照およびキャプチャ更新を行う
    private func refreshThumbnailsForRevealedEntriesIfNeeded() {
        guard isPanelVisible,
              isCaptureActiveForCurrentMode,
              isScreenRecordingGranted,
              let windowCaptureService else {
            return
        }
        for entry in allEntries.reversed() {
            guard !captureExclusionMatcher.isExcluded(entry),
                  let windowID = entry.cgWindowID,
                  capturedThumbnails[windowID] == nil,
                  let cached = windowCaptureService.cachedThumbnail(for: windowID) else {
                continue
            }
            capturedThumbnails[windowID] = cached
        }
        let prioritySourceWindowID = Self.sourceWindowIDForCapture(
            from: allEntries,
            excluding: captureExclusionMatcher
        )
        scheduleWindowCaptureRefresh(
            for: allEntries,
            prioritySourceWindowID: prioritySourceWindowID
        )
    }

    /// 進行中のキャプチャ取得タスクと画面保持サムネイルを破棄する
    /// - Parameter clearServiceCache: キャプチャサービス側の共有メモリキャッシュも全破棄する場合は true
    private func clearCaptureState(clearServiceCache: Bool) {
        cancelCaptureRefreshTask()
        capturedThumbnails.removeAll()
        isScreenRecordingGranted = true
        if clearServiceCache {
            hasPendingCaptureCacheCleanup = false
            cancelFocusCaptureTask()
            windowCaptureService?.clearCache()
        }
    }

    /// 進行中のフォーカス遷移契機キャプチャタスクおよびデバウンス待機キューを即座にキャンセルして初期化する
    private func cancelFocusCaptureTask() {
        focusCaptureGeneration += 1
        focusCaptureTask?.cancel()
        focusCaptureTask = nil
        focusCaptureAccumulator.reset()
    }

    /// 進行中のパネル由来キャプチャタスクおよび部分見切れリトライタスクを即座にキャンセルして状態を初期化する
    private func cancelCaptureRefreshTask() {
        captureRefreshGeneration += 1
        captureRefreshTask?.cancel()
        captureRefreshTask = nil
        cancelPartialClipRetryTask()
        sourceWindowIDForCurrentSession = nil
        isSourceWindowCaptureFinishedInSession = false
        resumeSourceCaptureWaiterIfNeeded()
    }

    /// 進行中の部分見切れ 1 回限定リトライタスクと予約済み状態を即座にキャンセルして初期化する
    private func cancelPartialClipRetryTask() {
        partialClipRetryGeneration += 1
        partialClipRetryTask?.cancel()
        partialClipRetryTask = nil
        pendingPartialClipRetryWindowIDs.removeAll()
        retriedPartialClipWindowIDsInSession.removeAll()
    }

    /// 別スペース切り替え直前の待機タスクをキャンセルし、古い切り替え要求の誤実行を防ぐ
    private func cancelPendingActivation() {
        pendingActivationGeneration += 1
        pendingActivationMode = nil
        pendingActivationTask?.cancel()
        pendingActivationTask = nil
        resumeSourceCaptureWaiterIfNeeded()
    }

    /// 切り替え元ウィンドウの最新化完了を待っている継続があれば一度だけ解放する
    private func resumeSourceCaptureWaiterIfNeeded() {
        guard let continuation = sourceCaptureWaitContinuation else { return }
        sourceCaptureWaitContinuation = nil
        continuation.resume()
    }

    /// 指定世代のキャプチャタスクに対して切り替え元ウィンドウの最新化試行完了を記録し、待機中の切り替えがあれば解放する
    /// - Parameter refreshGeneration: 対象とするパネル由来キャプチャタスクの世代番号
    private func markSourceWindowCaptureFinishedIfMatching(refreshGeneration: Int) {
        guard captureRefreshGeneration == refreshGeneration else { return }
        isSourceWindowCaptureFinishedInSession = true
        resumeSourceCaptureWaiterIfNeeded()
    }

    /// 画面収録権限の実行時拒否・失効を検知した際、進行中のキャプチャを即座に停止しキャッシュを全破棄する
    private func handleRuntimeScreenRecordingRevoked() {
        Self.captureLogger.info("画面収録権限の実行時失効を検知したためキャプチャを停止しキャッシュを破棄します")
        cancelCaptureRefreshTask()
        cancelFocusCaptureTask()
        windowCaptureService?.clearCache()
    }

    /// OS 側の生存 CGWindow ID 集合およびフィルタ前生候補との和集合で安全にキャッシュ整理を実行する
    /// - Parameters:
    ///   - rawCandidates: フィルタ前の生ウィンドウ候補一覧
    ///   - filteredEntries: フィルタ後の表示対象ウィンドウ一覧
    ///   - context: ログ診断用の呼び出し契機名
    private func pruneCaptureCacheSafely(
        rawCandidates: [RawWindowCandidate],
        filteredEntries: [WindowEntry],
        context: String
    ) {
        guard let windowCaptureService else { return }
        let survivingCGIDs = windowService.survivingCGWindowIDsForCachePruning()
        guard let retainedIDs = WindowCaptureCachePolicy.cacheRetentionWindowIDs(
            survivingCGWindowIDs: survivingCGIDs,
            rawCandidates: rawCandidates,
            filteredEntries: filteredEntries
        ) else {
            Self.captureLogger.debug("OS 生存ウィンドウ集合が空のためキャッシュ整理をスキップ: context=\(context, privacy: .public)")
            return
        }
        windowCaptureService.pruneCache(keeping: retainedIDs)
    }

    /// グリッド表示（アイコン型・キャプチャ表示型）で現在適用されている列数を更新する
    /// - Parameter columns: 1 以上の列数
    public func updateGridColumnCount(_ columns: Int) {
        gridColumnCount = max(columns, 1)
    }

    /// 表示対象ディスプレイの利用可能サイズを更新し、必要ならグリッド列数も再計算する
    /// - Parameter size: 利用可能なディスプレイ領域サイズ
    public func updateAvailableScreenSize(_ size: CGSize) {
        availableScreenSize = size
        if !displayedResults.isEmpty {
            recalculateGridColumnCount()
        }
    }

    /// 現在の表示形式・画面幅に応じてグリッド列数を再算出する
    private func recalculateGridColumnCount() {
        // 通常スイッチャーのアイコン型・キャプチャ表示型はグルーピング ON/OFF ともに複数列グリッドを維持する
        if !normalDisplayStyle.usesGridLayout {
            gridColumnCount = 1
        } else {
            gridColumnCount = SwitcherGridLayout.columnsCount(
                itemCount: displayedResults.count,
                availableScreenWidth: availableScreenSize.width,
                style: normalDisplayStyle
            )
        }
    }

    /// 通常スイッチャー用の表示候補一覧とアプリグループ一覧を現在の全有効ウィンドウから構築する
    private func rebuildNormalDisplayedResults() {
        let baseResults = allEntries.map { WindowSearchResult(entry: $0) }
        if isNormalSwitcherGroupedByApp {
            let groups = WindowAppGrouping.group(baseResults)
            displayedGroups = groups
            displayedResults = WindowAppGrouping.flatten(groups)
        } else {
            displayedGroups = []
            displayedResults = baseResults
        }
    }

    /// 指定ウィンドウに対応するサムネイル画像（未取得・除外対象時は nil）を返す
    /// - Parameter entry: 対象のウィンドウ項目
    /// - Returns: メモリ上に保持しているキャプチャサムネイル（未取得・除外対象時は nil）
    public func thumbnail(for entry: WindowEntry) -> NSImage? {
        guard !captureExclusionMatcher.isExcluded(entry) else { return nil }
        guard let cgWindowID = entry.cgWindowID else { return nil }
        return capturedThumbnails[cgWindowID]
    }

    /// 指定されたウィンドウ項目が現在クローズ／終了処理中かどうかを返す
    /// - Parameter entryID: 判定対象のウィンドウ項目 ID
    /// - Returns: 対象ウィンドウを閉じている最中であれば true
    public func isClosingWindow(id entryID: String) -> Bool {
        closingWindowIDs.contains(entryID)
    }

    /// サービス層から通知されたキーイベントを処理する
    /// - Parameter event: 受信したキーイベント
    public func handleHotKeyEvent(_ event: HotKeyEvent) {
        switch event {
        case let .triggerPressed(isShiftPressed):
            handleTriggerPressed(isShiftPressed: isShiftPressed)
        case let .dragTriggerPressed(isShiftPressed):
            handleDragTriggerPressed(isShiftPressed: isShiftPressed)
        case .confirmSelectionPressed:
            if mode == .normal && isDragSessionForCurrentPresentation {
                confirmSelection()
            }
        case .dragSessionEnded:
            if mode == .normal && isDragSessionForCurrentPresentation {
                cancel(reason: .cancelled)
            }
        case .launcherTriggerPressed:
            handleLauncherTriggerPressed()
        case .modifierReleased:
            // トグル式のランチャーモードおよび修飾キー非保持式のドラッグ起動セッション中は修飾キー解放で確定しない
            if mode == .normal && !isDragSessionForCurrentPresentation {
                confirmSelection()
            }
        case .escapePressed:
            cancel()
        case let .arrowPressed(direction):
            moveSelection(direction)
        case .closeSelectedWindowPressed:
            // ファイルドラッグ起動セッション中は誤操作防止のためウィンドウ終了を実行しない
            guard !isDragSessionForCurrentPresentation else { return }
            Task { @MainActor [weak self] in
                await self?.closeSelectedWindow()
            }
        }
    }

    /// 現在選択中の対象へ終了要求を送出し、完了待機中は項目ごとに非同期追跡する
    /// （同アプリに複数ウィンドウがあれば 1 枚のみ閉じ、最後の 1 枚ならアプリごと通常終了する）
    public func closeSelectedWindow() async {
        // 非表示中・選択候補なし（0 件やアプリ起動候補選択中）の場合は安全に無視する
        guard mode != .inactive,
              displayedResults.indices.contains(selectedIndex) else {
            return
        }

        let target = displayedResults[selectedIndex].entry
        // すでに終了処理中（スピナー表示中）の同一ウィンドウに対する重複 Q 押下は無視する
        guard !closingWindowIDs.contains(target.id) else {
            return
        }

        // パネル遅延待機中に終了操作が押された場合は、スピナー表示と操作視認のため即座にパネルを表示する
        if mode == .normal && !isPanelVisible {
            revealDeferredNormalPanelIfNeeded(scheduleLivePreview: true)
        }

        let targetMode = mode
        let capturedGeneration = presentationGeneration
        // UI へ処理中スピナーを即時反映し、前回タイムアウト後の監視タスクがあれば差し替える
        closingWindowIDs.insert(target.id)
        closeMonitorTasksByWindowID.removeValue(forKey: target.id)?.cancel()

        // ランチャー検索および現在の操作スペースのみ表示による絞り込みに左右されないよう、
        // スペース絞り込み前の全有効ウィンドウ一覧を基準に同アプリの残余ウィンドウ数を判定する
        let isSingleWindowForApp = allValidEntries.filter { $0.pid == target.pid }.count <= 1

        let requestResult: WindowCloseRequestResult
        if isSingleWindowForApp {
            requestResult = await windowService.requestTerminateApplication(pid: target.pid)
        } else {
            // 別スペース一時遷移を伴い得る単一ウィンドウ終了要求の送出中のみ .resignedActive 閉鎖を抑止する
            activeCloseRequestCount += 1
            defer {
                if presentationGeneration == capturedGeneration {
                    activeCloseRequestCount = max(activeCloseRequestCount - 1, 0)
                }
            }
            requestResult = await windowService.requestCloseWindow(target)
        }

        // 要求送出中に別セッションへ遷移・終了済みの場合は状態を変更せず抜ける
        guard mode == targetMode, presentationGeneration == capturedGeneration else { return }

        let shouldRestoreFocus = !isSingleWindowForApp
            && (requestResult.didSwitchSpace || didSuppressResignActiveDuringCloseRequest)
        if activeCloseRequestCount == 0 {
            didSuppressResignActiveDuringCloseRequest = false
        }

        switch requestResult {
        case .failed:
            closingWindowIDs.remove(target.id)
            if shouldRestoreFocus {
                onPanelFocusRestoreNeeded?(targetMode)
            }

        case .alreadyClosed:
            closingWindowIDs.remove(target.id)
            let hadEntryBeforeRemoval = allEntries.contains { entry in
                if isSingleWindowForApp {
                    return entry.pid == target.pid || entry.id == target.id
                }
                if entry.id == target.id {
                    return true
                }
                if let cgWindowID = target.cgWindowID, entry.cgWindowID == cgWindowID {
                    return true
                }
                return false
            }
            if isSingleWindowForApp {
                removeEntries(matchingPID: target.pid, fallbackWindowID: target.id)
            } else {
                removeEntry(matchingWindowID: target.id, cgWindowID: target.cgWindowID)
            }
            // OS 通知で先に除外済みだった場合でも、別スペース遷移後のパネルフォーカス回復を取りこぼさない
            if !hadEntryBeforeRemoval && shouldRestoreFocus && mode == targetMode {
                onPanelFocusRestoreNeeded?(targetMode)
            }

        case .requested:
            if shouldRestoreFocus {
                onPanelFocusRestoreNeeded?(targetMode)
            }
            // 要求送出中に OS 通知で既に一覧から除外済みであればスピナーのみ解除して終了する
            guard allEntries.contains(where: { $0.id == target.id }) else {
                closingWindowIDs.remove(target.id)
                return
            }
            startCloseMonitoring(
                for: target,
                isSingleWindowForApp: isSingleWindowForApp,
                targetMode: targetMode,
                generation: capturedGeneration
            )
        }
    }

    /// WindowService から通知されたリアルタイムのウィンドウ破棄／アプリ終了／アクティブウィンドウ遷移イベントを処理する
    /// - Parameter event: 受信したライフサイクルイベント
    public func handleWindowLifecycleEvent(_ event: WindowLifecycleEvent) {
        switch event {
        case let .windowClosed(windowID, cgWindowID, _):
            guard mode != .inactive else { return }
            removeEntry(matchingWindowID: windowID, cgWindowID: cgWindowID)
        case let .applicationTerminated(pid):
            guard mode != .inactive else { return }
            removeEntries(matchingPID: pid, fallbackWindowID: nil)
        case let .activeWindowChanged(previousCGWindowID, currentCGWindowID):
            handleActiveWindowChanged(
                previousCGWindowID: previousCGWindowID,
                currentCGWindowID: currentCGWindowID
            )
        case .activeSpaceDidChange:
            handleActiveSpaceDidChange()
        }
    }

    /// 操作スペース切り替え通知を記録し、パネル表示中であれば待機中のライブ前面表示を抑止して再評価するとともに、
    /// 進行中のフォーカス遷移キャプチャがあれば（視覚効果あり時のスライド／「視差効果を減らす」ON 時のクロスフェード共通で）
    /// クールダウン完了後へ再スケジュールまたは安全中断する
    private func handleActiveSpaceDidChange() {
        lastSpaceChangeAt = ContinuousClock.now

        if mode != .inactive {
            // 操作スペースが切り替わったため、旧スペースでの直近ライブ前面化記録を破棄し、
            // 待機中のライブ前面表示デバウンスタスクが誤発動しないよう安全側へ再評価する
            lastLivePreviewedWindowID = nil
            if isPanelVisible {
                scheduleStageManagerPreviewUpdate()
            }
        }

        guard focusCaptureTask != nil else {
            return
        }

        if mode == .inactive,
           pendingActivationTask == nil,
           usesCaptureDisplayStyle,
           !focusCaptureAccumulator.isEmpty,
           permissionService.currentStatus() == .granted,
           screenRecordingPermissionService?.currentStatus() == .granted {
            scheduleFocusCaptureTask()
        } else {
            cancelFocusCaptureTask()
        }
    }

    /// フォーカス遷移通知を受け、キャプチャ表示型かつ権限許可・パネル非表示時に限り
    /// デバウンス（スペース切替直後は視覚効果設定に関わらずクールダウン延長）後に
    /// 新しくアクティブになったウィンドウと同一スペース上で表示中の離脱元ウィンドウをピンポイント取得する
    /// - Parameters:
    ///   - previousCGWindowID: 離脱元ウィンドウの CoreGraphics ウィンドウ ID（初回検知時は nil）
    ///   - currentCGWindowID: 新しくアクティブになったウィンドウの CoreGraphics ウィンドウ ID
    private func handleActiveWindowChanged(
        previousCGWindowID: UInt32?,
        currentCGWindowID: UInt32
    ) {
        // パネル表示中または別スペース切り替え直前の元ウィンドウ最新化待機中はパネル由来の処理を優先する
        guard mode == .inactive, pendingActivationTask == nil else {
            cancelFocusCaptureTask()
            return
        }
        // オプトイン原則: 双方が非キャプチャの間は画面収録権限の確認・キャプチャ処理を一切実行しない
        guard usesCaptureDisplayStyle, windowCaptureService != nil else { return }
        guard permissionService.currentStatus() == .granted else { return }
        guard let screenRecordingPermissionService,
              screenRecordingPermissionService.currentStatus() == .granted else {
            return
        }

        focusCaptureAccumulator.recordTransition(
            previousCGWindowID: previousCGWindowID,
            currentCGWindowID: currentCGWindowID
        )
        scheduleFocusCaptureTask()
    }

    /// 集約済みのフォーカス遷移対象について、通常デバウンスおよびスペース切替クールダウンを考慮した非同期キャプチャを予約する
    private func scheduleFocusCaptureTask() {
        guard let windowCaptureService else { return }

        focusCaptureGeneration += 1
        focusCaptureTask?.cancel()
        let generation = focusCaptureGeneration
        let waitDuration = WindowCaptureValidationPolicy.effectiveFocusCaptureDelay(
            baseDebounce: focusCaptureDebounceDuration,
            now: ContinuousClock.now,
            lastSpaceChangeAt: lastSpaceChangeAt,
            spaceChangeCooldown: spaceChangeCaptureCooldownDuration,
            isReduceMotionEnabled: windowService.isReduceMotionEnabled()
        )
        let maxPixelSize = currentCaptureMaxPixelSize

        focusCaptureTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.focusCaptureGeneration == generation {
                    self.focusCaptureTask = nil
                }
            }

            if waitDuration > .zero {
                try? await Task.sleep(for: waitDuration)
            }

            guard let self,
                  !Task.isCancelled,
                  self.focusCaptureGeneration == generation,
                  self.mode == .inactive,
                  self.pendingActivationTask == nil,
                  self.usesCaptureDisplayStyle,
                  self.permissionService.currentStatus() == .granted,
                  self.screenRecordingPermissionService?.currentStatus() == .granted else {
                return
            }

            let isSystemStageManagerEnabled = self.windowService.isSystemStageManagerEnabled()
            // macOS ステージマネージャ ON 時は切り替え元ウィンドウが左側サムネイル列へ自動退避して
            // 既存キャッシュを汚染し得るため、新しく中央でアクティブになったウィンドウのみを対象とする
            let targetIDs = self.focusCaptureAccumulator.consumeTargetWindowIDs(
                includeOriginWindow: !isSystemStageManagerEnabled
            )
            guard !targetIDs.isEmpty else { return }

            Self.captureLogger.debug(
                "フォーカス遷移契機キャプチャ開始: targetCount=\(targetIDs.count) stageManager=\(isSystemStageManagerEnabled)"
            )
            var retryCandidateIDs: [UInt32] = []
            await windowCaptureService.captureThumbnails(
                for: targetIDs,
                maxPixelSize: maxPixelSize,
                onScreenOnly: true,
                onCaptured: { _, _ in },
                onAttemptFinished: nil,
                onPartialClipDetected: { windowID in
                    if !retryCandidateIDs.contains(windowID) {
                        retryCandidateIDs.append(windowID)
                    }
                }
            )

            // スペース切替（スライド／クロスフェード）やステージマネージャ移動アニメーション中の
            // 異常フレーム（見切れ・フェード途中半透明・全面透明・傾き）を検知した場合は、
            // 視覚効果設定に関わらず短い待機後に最大 1 回のみ再撮影を試行して正常画像をキャッシュする
            if !retryCandidateIDs.isEmpty,
               !Task.isCancelled,
               self.focusCaptureGeneration == generation,
               self.mode == .inactive,
               self.pendingActivationTask == nil,
               self.usesCaptureDisplayStyle,
               self.permissionService.currentStatus() == .granted,
               self.screenRecordingPermissionService?.currentStatus() == .granted {
                let retryDelay = self.partialClipRetryDelay
                if retryDelay > .zero {
                    try? await Task.sleep(for: retryDelay)
                }
                if !Task.isCancelled,
                   self.focusCaptureGeneration == generation,
                   self.mode == .inactive,
                   self.pendingActivationTask == nil,
                   self.usesCaptureDisplayStyle,
                   self.permissionService.currentStatus() == .granted,
                   self.screenRecordingPermissionService?.currentStatus() == .granted {
                    Self.captureLogger.debug(
                        "フォーカス遷移契機キャプチャの 1 回限定リトライ開始: targetCount=\(retryCandidateIDs.count)"
                    )
                    await windowCaptureService.captureThumbnails(
                        for: retryCandidateIDs,
                        maxPixelSize: maxPixelSize,
                        onScreenOnly: true,
                        onCaptured: { _, _ in },
                        onAttemptFinished: nil,
                        onPartialClipDetected: nil
                    )
                }
            }

            guard !Task.isCancelled,
                  self.focusCaptureGeneration == generation,
                  let permissionService = self.screenRecordingPermissionService,
                  permissionService.currentStatus() != .granted else {
                return
            }
            self.handleRuntimeScreenRecordingRevoked()
        }
    }

    /// 終了要求を送出した対象について、フォールバック生存確認およびスピナー表示上限タイムアウトを非同期で監視する
    /// - Parameters:
    ///   - target: 監視対象のウィンドウ項目
    ///   - isSingleWindowForApp: アプリ通常終了として PID 単位で監視する場合は true
    ///   - targetMode: 開始時の表示モード
    ///   - generation: 開始時の表示セッション世代
    private func startCloseMonitoring(
        for target: WindowEntry,
        isSingleWindowForApp: Bool,
        targetMode: SwitcherMode,
        generation: Int
    ) {
        closeMonitorTasksByWindowID[target.id]?.cancel()
        let loadingDeadline = ContinuousClock.now + closeLoadingTimeout
        let pollInterval = closePollInterval
        let postTimeoutInterval = postTimeoutPollInterval

        closeMonitorTasksByWindowID[target.id] = Task { @MainActor [weak self] in
            var didReachLoadingTimeout = false

            while !Task.isCancelled {
                let sleepDuration: Duration
                if didReachLoadingTimeout {
                    sleepDuration = postTimeoutInterval
                } else {
                    let now = ContinuousClock.now
                    if now >= loadingDeadline {
                        sleepDuration = .zero
                    } else {
                        let remaining = now.duration(to: loadingDeadline)
                        sleepDuration = remaining < pollInterval ? remaining : pollInterval
                    }
                }

                if sleepDuration > .zero {
                    try? await Task.sleep(for: sleepDuration)
                }

                guard let self,
                      !Task.isCancelled,
                      self.mode == targetMode,
                      self.presentationGeneration == generation else {
                    return
                }

                // OS 通知等により既に一覧から除外済みであれば監視を終了する
                guard self.allEntries.contains(where: { $0.id == target.id }) else {
                    self.closingWindowIDs.remove(target.id)
                    self.closeMonitorTasksByWindowID.removeValue(forKey: target.id)
                    return
                }

                let isAlive: Bool
                if isSingleWindowForApp {
                    isAlive = await self.windowService.isApplicationRunning(pid: target.pid)
                } else {
                    isAlive = await self.windowService.isWindowAlive(target)
                }

                guard !Task.isCancelled,
                      self.mode == targetMode,
                      self.presentationGeneration == generation else {
                    return
                }

                if !isAlive {
                    self.closeMonitorTasksByWindowID.removeValue(forKey: target.id)
                    self.closingWindowIDs.remove(target.id)
                    if isSingleWindowForApp {
                        self.removeEntries(matchingPID: target.pid, fallbackWindowID: target.id)
                    } else {
                        self.removeEntry(matchingWindowID: target.id, cgWindowID: target.cgWindowID)
                    }
                    return
                }

                // ローディング上限時間経過後はスピナーのみ解除し、パネルが開いている間は低頻度監視＋OS 通知を継続する
                if !didReachLoadingTimeout && ContinuousClock.now >= loadingDeadline {
                    didReachLoadingTimeout = true
                    self.closingWindowIDs.remove(target.id)
                }
            }
        }
    }

    /// 指定ウィンドウに一致する項目を一覧・キャッシュから除外して表示と選択カーソルを更新する
    /// - Parameters:
    ///   - windowID: 除外対象のウィンドウ項目 ID
    ///   - cgWindowID: 補助照合用の CoreGraphics ウィンドウ ID（不明時は nil）
    private func removeEntry(matchingWindowID windowID: String, cgWindowID: UInt32?) {
        applyEntriesRemoval { entry in
            if entry.id == windowID {
                return true
            }
            if let cgWindowID, entry.cgWindowID == cgWindowID {
                return true
            }
            return false
        }
    }

    /// 指定 PID（および必要ならフォールバック ID）に一致する全ウィンドウ項目を一覧・キャッシュから除外して表示を更新する
    /// - Parameters:
    ///   - pid: 終了したアプリケーションのプロセス ID
    ///   - fallbackWindowID: PID 一致に加えて確実に除外する対象ウィンドウ ID（任意）
    private func removeEntries(matchingPID pid: Int32, fallbackWindowID: String?) {
        applyEntriesRemoval { entry in
            entry.pid == pid || (fallbackWindowID != nil && entry.id == fallbackWindowID)
        }
    }

    /// 条件に一致するウィンドウ項目を一覧・キャッシュ・監視タスクから除外し、選択カーソル維持とリサイズ通知を行う
    /// - Parameter predicate: 除外対象とみなすウィンドウ項目の判定クロージャ
    private func applyEntriesRemoval(where predicate: (WindowEntry) -> Bool) {
        guard mode != .inactive else { return }
        let removedValidEntries = allValidEntries.filter(predicate)
        let removedEntries = allEntries.filter(predicate)
        guard !removedValidEntries.isEmpty || !removedEntries.isEmpty else { return }

        // 別スペースのウィンドウが閉じられた場合も、全有効ウィンドウ一覧とキャプチャキャッシュを整合更新する
        if !removedValidEntries.isEmpty {
            let removedValidIDs = Set(removedValidEntries.map(\.id))
            allValidEntries.removeAll { removedValidIDs.contains($0.id) }
            for entry in removedValidEntries {
                if let windowID = entry.cgWindowID {
                    windowCaptureService?.invalidateThumbnail(for: windowID)
                }
            }
        }

        guard !removedEntries.isEmpty else { return }

        let currentMode = mode
        let previousIndex = selectedIndex
        let previousTarget = currentSelectionTarget()

        for entry in removedEntries {
            closingWindowIDs.remove(entry.id)
            closeMonitorTasksByWindowID.removeValue(forKey: entry.id)?.cancel()
            if let windowID = entry.cgWindowID {
                if sourceWindowIDForCurrentSession == windowID {
                    sourceWindowIDForCurrentSession = nil
                    isSourceWindowCaptureFinishedInSession = true
                    resumeSourceCaptureWaiterIfNeeded()
                }
                capturedThumbnails.removeValue(forKey: windowID)
                pendingPartialClipRetryWindowIDs.removeAll { $0 == windowID }
                retriedPartialClipWindowIDsInSession.remove(windowID)
                windowCaptureService?.invalidateThumbnail(for: windowID)
            }
        }

        let removedIDs = Set(removedEntries.map(\.id))
        allEntries.removeAll { removedIDs.contains($0.id) }
        if let originalID = livePreviewOriginalWindow?.id, removedIDs.contains(originalID) {
            // 起動時の元ウィンドウ自身が閉じられた場合は、残存する現在スペース最上位ウィンドウへ復元先を補正する
            livePreviewOriginalWindow = StageManagerPreviewPolicy.resolveOriginalFrontmostWindow(from: allEntries)
        }
        if let lastPreviewedID = lastLivePreviewedWindowID, removedIDs.contains(lastPreviewedID) {
            lastLivePreviewedWindowID = nil
        }

        if allEntries.isEmpty && currentMode == .normal {
            // 通常スイッチャーでは開いている通常ウィンドウが 0 件になった時点でパネルを自動的に閉じる
            dismiss(reason: .cancelled)
            windowService.endLivePreviewSuppression()
            return
        }

        switch currentMode {
        case .normal:
            rebuildNormalDisplayedResults()
            displayedAppResults = []
            if normalDisplayStyle.usesGridLayout {
                recalculateGridColumnCount()
            }
        case .launcher:
            // 検索キーワードを維持したまま最新の残余ウィンドウおよびアプリ起動候補を再評価する
            updateLauncherSearchResults(for: searchQuery)
        case .inactive:
            return
        }

        selectedIndex = SwitcherSelection.indexAfterExternalRemoval(
            previousIndex: previousIndex,
            previousTarget: previousTarget,
            remainingWindowIDs: displayedResults.map(\.entry.id),
            remainingAppIDs: currentMode == .launcher ? displayedAppResults.map(\.id) : []
        )
        resetDrumRollSlideOffset()
        if isPanelVisible {
            onSearchResultsUpdated?()
            onPanelFocusRestoreNeeded?(currentMode)
            scheduleStageManagerPreviewUpdate()
        }
    }

    /// 現在選択中のウィンドウ項目またはアプリ起動候補の識別子を返す
    /// - Returns: 選択中の対象識別子（候補 0 件等で範囲外の場合は nil）
    private func currentSelectionTarget() -> SwitcherSelection.SelectionTarget? {
        if displayedResults.indices.contains(selectedIndex) {
            return .window(id: displayedResults[selectedIndex].entry.id)
        }
        if mode == .launcher {
            let appIndex = selectedIndex - displayedResults.count
            if displayedAppResults.indices.contains(appIndex) {
                return .app(id: displayedAppResults[appIndex].id)
            }
        }
        return nil
    }

    /// ランチャーモードの検索文字列を更新し、ファジー検索結果と選択位置を再計算する
    /// - Parameter query: 新しい検索文字列
    public func updateSearchQuery(_ query: String) {
        guard mode == .launcher, searchQuery != query else { return }
        searchQuery = query
        updateLauncherSearchResults(for: query)
        // 検索入力が変化したら先頭候補へ選択カーソルを戻す
        selectedIndex = 0
        onSearchResultsUpdated?()
        scheduleStageManagerPreviewUpdate()
    }

    /// 選択カーソルを指定方向へ移動する（リストが空の場合は何もしない）
    /// - Parameter direction: 移動方向
    public func moveSelection(_ direction: ArrowDirection) {
        let count = activeResultCount
        guard mode != .inactive, count > 0 else { return }

        // パネル遅延待機中に 2 回目の移動操作が押された場合は、タイマー満了を待たずに即座にパネルを表示する
        if mode == .normal && !isPanelVisible {
            revealDeferredNormalPanelIfNeeded(scheduleLivePreview: false)
        }

        if usesGridLayoutForCurrentMode {
            selectedIndex = SwitcherGridLayout.moveIndex(
                current: selectedIndex,
                direction: direction,
                count: count,
                columns: gridColumnCount
            )
            return
        }

        let previousSelectedIndex = selectedIndex
        switch direction {
        case .up, .left:
            selectedIndex = SwitcherSelection.previousIndex(current: selectedIndex, count: count)
            if count > 1 {
                lastSelectionStepDirection = -1
                selectionStepSequence &+= 1
                prepareDrumRollSlideForSelectionStep(
                    direction: -1,
                    previousSelectedIndex: previousSelectedIndex
                )
            }
        case .down, .right:
            selectedIndex = SwitcherSelection.nextIndex(current: selectedIndex, count: count)
            if count > 1 {
                lastSelectionStepDirection = 1
                selectionStepSequence &+= 1
                prepareDrumRollSlideForSelectionStep(
                    direction: 1,
                    previousSelectedIndex: previousSelectedIndex
                )
            }
        }
        scheduleStageManagerPreviewUpdate()
    }

    /// 指定インデックスの項目をクリック等で直接選択して即座にアクティブ化または起動する
    /// - Parameter index: 選択された項目のインデックス
    public func selectAndActivate(at index: Int) {
        guard mode != .inactive, (0..<activeResultCount).contains(index) else { return }
        selectedIndex = index
        confirmSelection()
    }

    /// 現在選択中のウィンドウまたはアプリ起動候補で確定し、パネルを閉じて実行する
    public func confirmSelection() {
        guard mode != .inactive else { return }

        if displayedResults.indices.contains(selectedIndex) {
            let target = displayedResults[selectedIndex].entry
            let currentMode = mode
            if shouldWaitForSourceWindowCaptureBeforeActivating(target) {
                let refreshGeneration = captureRefreshGeneration
                dismiss(reason: .confirmed, keepInFlightCaptureForPendingActivation: true)
                scheduleActivationAfterSourceWindowCapture(
                    for: target,
                    originMode: currentMode,
                    refreshGeneration: refreshGeneration
                )
                return
            }
            dismiss(reason: .confirmed)
            windowService.activateWindow(target)
            return
        }

        if mode == .launcher {
            let appIndex = selectedIndex - displayedResults.count
            guard displayedAppResults.indices.contains(appIndex) else { return }
            let targetApp = displayedAppResults[appIndex].app
            dismiss(reason: .confirmed)
            installedAppService?.launchApplication(targetApp)
        }
    }

    /// 切り替えを実行せずにパネルを閉じる（Esc や外部フォーカス喪失時）
    /// - Parameter reason: パネル終了の理由（デフォルトは明示的キャンセル）
    public func cancel(reason: SwitcherDismissReason = .cancelled) {
        guard mode != .inactive else { return }
        // 別スペース一時遷移を伴い得る単一ウィンドウ終了要求の送出中のみ非アクティブ化による閉鎖を抑止する
        // （終了待ちモニタリング中は確認ダイアログ操作を妨げないようブロックしない）
        if reason == .resignedActive && activeCloseRequestCount > 0 {
            didSuppressResignActiveDuringCloseRequest = true
            return
        }
        // ステージマネージャ型のライブ前面表示に伴う一時的な他アプリ activate 起因の resignKey を抑止する
        if reason == .resignedActive,
           let suppressUntil = livePreviewResignSuppressionUntil,
           ContinuousClock.now < suppressUntil {
            onPanelKeyRestoreWithoutActivationNeeded?()
            return
        }

        let shouldSkipRestoreForSpaceChange = isLivePreviewBlockedBySpaceChange()
        let restoreTarget = (didLivePreviewInCurrentSession && !shouldSkipRestoreForSpaceChange)
            ? livePreviewOriginalWindow
            : nil
        dismiss(reason: reason)
        if let restoreTarget {
            _ = windowService.restoreWindowAfterPreview(restoreTarget)
        } else {
            windowService.endLivePreviewSuppression()
        }
    }

    /// 通常スイッチャーのトリガーキー押下を処理する
    /// - Parameter isShiftPressed: Shift キーが併用されているか
    private func handleTriggerPressed(isShiftPressed: Bool) {
        switch mode {
        case .inactive:
            present(targetMode: .normal, isDragSession: false)
        case .normal, .launcher:
            // 通常モードおよびランチャーモード表示中は、現在の表示候補の MRU 順に沿って前後へ移動する
            moveSelection(isShiftPressed ? .left : .right)
        }
    }

    /// ファイルドラッグ中の Tab / Shift + Tab 押下（ドラッグ起動セッションの起動・候補移動）を処理する
    /// - Parameter isShiftPressed: Shift キーが併用されているか
    private func handleDragTriggerPressed(isShiftPressed: Bool) {
        switch mode {
        case .inactive:
            present(targetMode: .normal, isDragSession: true)
        case .normal:
            moveSelection(isShiftPressed ? .left : .right)
        case .launcher:
            return
        }
    }

    /// ランチャーモードのショートカット押下（起動またはトグル終了）を処理する
    private func handleLauncherTriggerPressed() {
        switch mode {
        case .normal:
            // 通常モード表示中はランチャーショートカットを無視する
            return
        case .launcher:
            // ランチャー再押下で切り替えを行わずトグル終了する
            cancel(reason: .cancelled)
        case .inactive:
            present(targetMode: .launcher, isDragSession: false)
        }
    }

    /// 権限確認とウィンドウ一覧取得を行い、指定されたモードでセッションを開始しパネルを表示（または遅延表示予約）する
    /// - Parameters:
    ///   - targetMode: 起動先モード（.normal または .launcher）
    ///   - isDragSession: ファイルドラッグ中の Tab キー単独起動セッションとして開く場合は true
    private func present(targetMode: SwitcherMode, isDragSession: Bool = false) {
        // パネル表示開始時はフォーカス遷移契機のバックグラウンドキャプチャおよび旧遅延表示タスクを即座にキャンセルする
        cancelFocusCaptureTask()
        cancelPanelPresentationDelayTask()
        // 前回セッションの別スペース切替待機タスクおよび一時維持していたキャプチャタスクを確実にキャンセルする
        if pendingActivationTask != nil {
            cancelPendingActivation()
            cancelCaptureRefreshTask()
        } else {
            cancelPendingActivation()
        }
        // 次回起動用の最新ランチャー表示設定を確実に同期し、待機中断等で未破棄のキャッシュがあれば整理する
        syncConfiguredLauncherAppearanceSettings()
        if hasPendingCaptureCacheCleanup {
            if !usesCaptureDisplayStyle {
                clearCaptureState(clearServiceCache: true)
            } else {
                hasPendingCaptureCacheCleanup = false
            }
        }

        guard permissionService.currentStatus() == .granted else {
            onPermissionDenied?()
            return
        }

        let rawCandidates = windowService.fetchRawWindowCandidates()
        let screenBounds = windowService.currentDisplayBounds()
        let filtered = WindowFilter.filterAndMap(rawCandidates, screenBounds: screenBounds)
        let mruSorted = WindowSorter.sortByMRU(filtered)
        // OS 上で現在実際に最前面にある通常ウィンドウを MRU 先頭と整合させ、更新遅延や取りこぼし時の初期選択ズレを防ぐ
        let sorted = WindowSorter.alignFrontmostWindow(
            in: mruSorted,
            frontmostApplicationPID: windowService.currentFrontmostRegularApplicationPID(),
            preferredFrontmostWindowID: windowService.preferredFrontmostWindowIDForAlignment()
        )

        let shouldFilterCurrentSpaceOnly = targetMode == .launcher
            ? isLauncherCurrentSpaceOnly
            : isNormalSwitcherCurrentSpaceOnly
        let scopedEntries = WindowFilter.filterBySpace(
            sorted,
            currentSpaceOnly: shouldFilterCurrentSpaceOnly
        )

        // 通常スイッチャーは表示対象ウィンドウが 0 件時は起動せず、検索ランチャーは 0 件でもアプリ起動用に開く
        if scopedEntries.isEmpty && targetMode != .launcher {
            return
        }

        allValidEntries = sorted
        allEntries = scopedEntries
        searchQuery = ""
        let baseResults = scopedEntries.map { WindowSearchResult(entry: $0) }
        let shouldGroup = targetMode == .launcher ? isLauncherGroupedByApp : isNormalSwitcherGroupedByApp
        if shouldGroup {
            let groups = WindowAppGrouping.group(baseResults)
            displayedGroups = groups
            displayedResults = WindowAppGrouping.flatten(groups)
        } else {
            displayedGroups = []
            displayedResults = baseResults
        }
        displayedAppResults = []
        if targetMode == .launcher {
            selectedIndex = 0
        } else {
            selectedIndex = WindowAppGrouping.resolveInitialIndexForNormalSwitcher(
                mruSortedEntries: scopedEntries,
                displayedResults: displayedResults,
                isGrouped: isNormalSwitcherGroupedByApp
            ) ?? 0
        }
        presentationGeneration += 1
        lastSelectionStepDirection = 0
        selectionStepSequence = 0
        resetDrumRollSlideOffset()
        resetStageManagerLauncherScrollMetrics()
        hoveredWindowID = nil
        cancelStageManagerPreviewTask()
        livePreviewOriginalWindow = StageManagerPreviewPolicy.resolveOriginalFrontmostWindow(from: scopedEntries)
        didLivePreviewInCurrentSession = false
        // スペース切替保護期間中の起動では初期スナップショットの isOnScreen を信用できないため、
        // 保護解除後の初回選択で必ずリアルタイム再検証を通過させる
        lastLivePreviewedWindowID = isLivePreviewBlockedBySpaceChange() ? nil : livePreviewOriginalWindow?.id
        livePreviewResignSuppressionUntil = nil
        let activeDragSession = isDragSession && targetMode == .normal
        isDragSessionForCurrentPresentation = activeDragSession
        shouldActivateAppForCurrentSession = targetMode == .launcher
            || (!activeDragSession && hotKeyMonitor.requiresAppActivationOnPresentation)
        isPanelVisible = false
        capturedThumbnails = [:]
        isScreenRecordingGranted = true
        notificationBadges = .empty
        mode = targetMode
        hotKeyMonitor.activeMode = targetMode == .launcher
            ? .launcher
            : (activeDragSession ? .dragNormal : .normal)
        if targetMode == .normal && normalDisplayStyle.usesGridLayout {
            recalculateGridColumnCount()
        }

        let shouldDefer = Self.shouldDeferPanelPresentation(
            mode: targetMode,
            isDragSession: activeDragSession,
            requiresAppActivation: shouldActivateAppForCurrentSession,
            delay: normalPanelPresentationDelay
        )
        if shouldDefer {
            // 短押し（クイックスイッチ）時はパネル表示と各種非同期更新を抑止し、遅延満了後のみ実表示する
            pendingDeferredPresentationRawCandidates = rawCandidates
            scheduleDeferredPanelPresentation(generation: presentationGeneration)
        } else {
            revealPresentation(rawCandidates: rawCandidates)
        }
    }

    /// 通常スイッチャーのパネル実表示を一定時間後に開始する非同期タスクを予約する
    /// - Parameter generation: 予約時点のセッション世代カウンタ
    private func scheduleDeferredPanelPresentation(generation: Int) {
        panelPresentationDelayTask?.cancel()
        let delay = normalPanelPresentationDelay
        panelPresentationDelayTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.presentationGeneration == generation {
                    self.panelPresentationDelayTask = nil
                }
            }
            try? await Task.sleep(for: delay)
            guard let self,
                  !Task.isCancelled,
                  self.presentationGeneration == generation,
                  self.mode == .normal,
                  !self.isPanelVisible else {
                return
            }
            self.revealDeferredNormalPanelIfNeeded(expectedGeneration: generation)
        }
    }

    /// 遅延待機中の通常スイッチャーパネルを即座に実表示状態へ昇格させる
    /// - Parameters:
    ///   - expectedGeneration: 世代一致を検証する場合の期待セッション世代（即時昇格時は nil）
    ///   - scheduleLivePreview: 実表示直後にステージマネージャ型のライブ前面表示をスケジュールする場合は true
    private func revealDeferredNormalPanelIfNeeded(
        expectedGeneration: Int? = nil,
        scheduleLivePreview: Bool = true
    ) {
        guard mode == .normal, !isPanelVisible else { return }
        if let expectedGeneration, presentationGeneration != expectedGeneration {
            return
        }
        let rawCandidates = pendingDeferredPresentationRawCandidates
        cancelPanelPresentationDelayTask()
        revealPresentation(
            rawCandidates: rawCandidates,
            scheduleLivePreview: scheduleLivePreview
        )
    }

    /// 進行中の通常スイッチャー遅延表示タスクと保持中の生候補スナップショットを破棄する
    private func cancelPanelPresentationDelayTask() {
        panelPresentationDelayTask?.cancel()
        panelPresentationDelayTask = nil
        pendingDeferredPresentationRawCandidates.removeAll()
    }

    /// パネルを実際に画面表示状態へ遷移させ、表示に伴う非同期更新（バッジ・キャプチャ・ライブ前面表示）を開始する
    /// - Parameters:
    ///   - rawCandidates: キャッシュ整理に用いるフィルタ前の生ウィンドウ候補一覧
    ///   - scheduleLivePreview: 実表示直後にステージマネージャ型のライブ前面表示をスケジュールする場合は true
    private func revealPresentation(
        rawCandidates: [RawWindowCandidate],
        scheduleLivePreview: Bool = true
    ) {
        guard mode != .inactive, !isPanelVisible else { return }
        let targetMode = mode
        isPanelVisible = true
        pendingDeferredPresentationRawCandidates.removeAll()

        let shouldUseCapture = (targetMode == .normal && normalDisplayStyle.usesCapture)
            || (targetMode == .launcher && launcherDisplayStyle.usesCapture)
        if targetMode == .normal && normalDisplayStyle.usesGridLayout {
            recalculateGridColumnCount()
        }
        if shouldUseCapture {
            let granted: Bool
            if let screenRecordingPermissionService {
                granted = screenRecordingPermissionService.currentStatus() == .granted
            } else {
                granted = false
            }
            isScreenRecordingGranted = granted

            // キャプチャ表示型では起動直後にキャッシュ済みサムネイルのみ即時反映し、表示遅延を起こさない
            var initialThumbnails: [UInt32: NSImage] = [:]
            if granted, let windowCaptureService {
                // OS 生存 ID・フィルタ前候補およびスペース絞り込み前の全有効ウィンドウを基準に閉じ済み分のみ安全に整理し、
                // MRU 最古→最新の順で参照して直近アクティブウィンドウが LRU 追い出し優先位置へ押し出されないようにする
                pruneCaptureCacheSafely(
                    rawCandidates: rawCandidates,
                    filteredEntries: allValidEntries,
                    context: "present"
                )
                for entry in allEntries.reversed() {
                    guard !captureExclusionMatcher.isExcluded(entry) else { continue }
                    if let windowID = entry.cgWindowID,
                       let cached = windowCaptureService.cachedThumbnail(for: windowID) {
                        initialThumbnails[windowID] = cached
                    }
                }
                Self.captureLogger.debug(
                    "パネル初期表示キャッシュ参照: entries=\(self.allEntries.count) cacheHits=\(initialThumbnails.count)"
                )
            }
            capturedThumbnails = initialThumbnails
        } else {
            capturedThumbnails = [:]
            isScreenRecordingGranted = true
        }

        if targetMode == .launcher {
            // 新規インストール済みアプリを反映するためバックグラウンドでキャッシュを最新化する
            scheduleInstalledAppsRefresh()
        }

        // 前回セッションの古いバッジが残らないよう初期化してからパネルを即時表示する
        notificationBadges = .empty

        onPresentationChanged?(true)
        onModePresentationChanged?(targetMode, nil)
        if scheduleLivePreview {
            scheduleStageManagerPreviewUpdate()
        }

        if isShowNotificationBadgesEnabled {
            scheduleNotificationBadgesRefresh()
        } else {
            cancelNotificationBadgesRefreshTask()
        }

        if shouldUseCapture && isScreenRecordingGranted {
            let prioritySourceWindowID = Self.sourceWindowIDForCapture(
                from: allEntries,
                excluding: captureExclusionMatcher
            )
            scheduleWindowCaptureRefresh(
                for: allEntries,
                prioritySourceWindowID: prioritySourceWindowID
            )
        } else {
            cancelCaptureRefreshTask()
        }
    }

    /// パネル表示状態をリセットして閉じる
    /// - Parameters:
    ///   - reason: パネル終了の理由
    ///   - keepInFlightCaptureForPendingActivation: 別スペース切り替え直前の元ウィンドウ最新化完了待ちのため進行中キャプチャを一時維持する場合は true
    private func dismiss(
        reason: SwitcherDismissReason,
        keepInFlightCaptureForPendingActivation: Bool = false
    ) {
        let shouldNotifyPresentationDismiss = isPanelVisible
        let hadCaptureActiveInSession = isCaptureActiveForCurrentMode
        presentationGeneration += 1
        cancelPanelPresentationDelayTask()
        isPanelVisible = false
        lastSelectionStepDirection = 0
        selectionStepSequence = 0
        resetDrumRollSlideOffset()
        resetStageManagerLauncherScrollMetrics()
        hoveredWindowID = nil
        cancelStageManagerPreviewTask()
        didLivePreviewInCurrentSession = false
        livePreviewOriginalWindow = nil
        lastLivePreviewedWindowID = nil
        livePreviewResignSuppressionUntil = nil
        closingWindowIDs.removeAll()
        activeCloseRequestCount = 0
        didSuppressResignActiveDuringCloseRequest = false
        for task in closeMonitorTasksByWindowID.values {
            task.cancel()
        }
        closeMonitorTasksByWindowID.removeAll()
        installedAppsRefreshTask?.cancel()
        installedAppsRefreshTask = nil
        cancelNotificationBadgesRefreshTask()
        notificationBadges = .empty
        // パネル閉鎖時は部分見切れリトライタスクを必ずキャンセルする
        cancelPartialClipRetryTask()
        // 原則パネル閉鎖時に進行中キャプチャを即座にキャンセルする（別スペース切替直前の元ウィンドウ完了待ち時のみ一時維持）
        if !keepInFlightCaptureForPendingActivation {
            cancelCaptureRefreshTask()
        }
        shouldActivateAppForCurrentSession = false
        isDragSessionForCurrentPresentation = false
        mode = .inactive
        hotKeyMonitor.activeMode = .inactive
        allValidEntries = []
        allEntries = []
        searchQuery = ""
        displayedResults = []
        displayedGroups = []
        displayedAppResults = []
        capturedThumbnails = [:]
        isScreenRecordingGranted = true
        selectedIndex = 0
        // ランチャー表示中に変更された表示形式・表示位置を最新設定へ同期する
        syncConfiguredLauncherAppearanceSettings()
        // 表示中に双方非キャプチャへ変更されていた場合は、別スペース切替直前の元ウィンドウ待機がなければ即座にキャッシュを破棄する
        if !usesCaptureDisplayStyle && (hadCaptureActiveInSession || hasPendingCaptureCacheCleanup) {
            if keepInFlightCaptureForPendingActivation {
                hasPendingCaptureCacheCleanup = true
                cancelFocusCaptureTask()
            } else {
                clearCaptureState(clearServiceCache: true)
            }
        } else if usesCaptureDisplayStyle {
            hasPendingCaptureCacheCleanup = false
        }
        if shouldNotifyPresentationDismiss {
            onPresentationChanged?(false)
            onModePresentationChanged?(.inactive, reason)
        }
    }

    /// パネル表示中に Dock からアプリケーション通知バッジを非同期取得し、同一セッションかつ表示中・設定 ON の場合のみ反映する
    private func scheduleNotificationBadgesRefresh() {
        cancelNotificationBadgesRefreshTask()
        guard isShowNotificationBadgesEnabled, let notificationBadgeProvider else {
            notificationBadges = .empty
            return
        }

        let capturedMode = mode
        let capturedGeneration = presentationGeneration
        let refreshGeneration = badgeRefreshGeneration

        badgeRefreshTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.badgeRefreshGeneration == refreshGeneration {
                    self.badgeRefreshTask = nil
                }
            }

            let snapshot = await notificationBadgeProvider.fetchBadgeSnapshot()
            guard let self,
                  !Task.isCancelled,
                  self.badgeRefreshGeneration == refreshGeneration,
                  self.presentationGeneration == capturedGeneration,
                  self.mode == capturedMode,
                  self.isShowNotificationBadgesEnabled else {
                return
            }
            self.notificationBadges = snapshot
        }
    }

    /// 進行中の通知バッジ非同期取得タスクをキャンセルし、世代を進めて旧結果の上書きを防止する
    private func cancelNotificationBadgesRefreshTask() {
        badgeRefreshGeneration += 1
        badgeRefreshTask?.cancel()
        badgeRefreshTask = nil
    }

    /// パネル表示中にウィンドウの最新サムネイルを非同期取得し、同一セッションかつ表示中項目にのみ順次反映する
    /// - Parameters:
    ///   - entries: キャプチャ対象のウィンドウ項目一覧
    ///   - prioritySourceWindowID: 既キャッシュであっても最優先で最新化する切り替え元ウィンドウの CGWindow ID
    private func scheduleWindowCaptureRefresh(
        for entries: [WindowEntry],
        prioritySourceWindowID: UInt32?
    ) {
        cancelCaptureRefreshTask()
        guard let windowCaptureService else { return }

        let excludedWindowIDs = Self.excludedCaptureWindowIDs(
            from: entries,
            matcher: captureExclusionMatcher
        )
        let targetIDs = Self.prioritizedCaptureWindowIDs(
            from: entries,
            cachedThumbnails: capturedThumbnails,
            prioritySourceWindowID: prioritySourceWindowID,
            excludedWindowIDs: excludedWindowIDs
        )
        guard !targetIDs.isEmpty else {
            isSourceWindowCaptureFinishedInSession = true
            return
        }

        if let prioritySourceWindowID, targetIDs.contains(prioritySourceWindowID) {
            sourceWindowIDForCurrentSession = prioritySourceWindowID
            isSourceWindowCaptureFinishedInSession = false
        } else {
            sourceWindowIDForCurrentSession = nil
            isSourceWindowCaptureFinishedInSession = true
        }

        let capturedMode = mode
        let capturedGeneration = presentationGeneration
        let refreshGeneration = captureRefreshGeneration
        let maxPixelSize = currentCaptureMaxPixelSize
        // macOS ステージマネージャ ON 時は左側サムネイル列へ退避中の未キャッシュ画面外ウィンドウを撮影しない
        let isSystemStageManagerEnabled = windowService.isSystemStageManagerEnabled()

        captureRefreshTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.captureRefreshGeneration == refreshGeneration {
                    self.captureRefreshTask = nil
                    self.markSourceWindowCaptureFinishedIfMatching(
                        refreshGeneration: refreshGeneration
                    )
                }
            }

            await windowCaptureService.captureThumbnails(
                for: targetIDs,
                maxPixelSize: maxPixelSize,
                onScreenOnly: isSystemStageManagerEnabled,
                onCaptured: { [weak self] windowID, image in
                    guard let self,
                          !Task.isCancelled,
                          self.captureRefreshGeneration == refreshGeneration else {
                        return
                    }
                    if windowID == self.sourceWindowIDForCurrentSession {
                        self.markSourceWindowCaptureFinishedIfMatching(
                            refreshGeneration: refreshGeneration
                        )
                    }
                    guard self.mode == capturedMode,
                          self.isCaptureActiveForCurrentMode,
                          self.presentationGeneration == capturedGeneration,
                          let matchedEntry = self.allEntries.first(where: { $0.cgWindowID == windowID }),
                          !self.captureExclusionMatcher.isExcluded(matchedEntry) else {
                        return
                    }
                    self.capturedThumbnails[windowID] = image
                },
                onAttemptFinished: { [weak self] windowID in
                    guard let self,
                          !Task.isCancelled,
                          self.captureRefreshGeneration == refreshGeneration,
                          windowID == self.sourceWindowIDForCurrentSession else {
                        return
                    }
                    self.markSourceWindowCaptureFinishedIfMatching(
                        refreshGeneration: refreshGeneration
                    )
                },
                onPartialClipDetected: { [weak self] windowID in
                    guard let self,
                          !Task.isCancelled,
                          self.captureRefreshGeneration == refreshGeneration else {
                        return
                    }
                    self.enqueuePartialClipRetryIfEligible(
                        windowID: windowID,
                        capturedMode: capturedMode,
                        capturedGeneration: capturedGeneration,
                        maxPixelSize: maxPixelSize
                    )
                }
            )

            // 非同期キャプチャ中に権限拒否・失効を検知した場合は、キャッシュを破棄し表示中のパネルを未許可バナーへ切り替える
            guard let self,
                  !Task.isCancelled,
                  self.captureRefreshGeneration == refreshGeneration,
                  let screenRecordingPermissionService = self.screenRecordingPermissionService,
                  screenRecordingPermissionService.currentStatus() != .granted else {
                return
            }
            self.handleRuntimeScreenRecordingRevoked()
            guard self.mode == capturedMode,
                  self.isCaptureActiveForCurrentMode,
                  self.presentationGeneration == capturedGeneration else {
                return
            }
            self.isScreenRecordingGranted = false
            self.capturedThumbnails.removeAll()
            if capturedMode == .launcher {
                self.onSearchResultsUpdated?()
            }
        }
    }

    /// パネル表示中に画面表示中ウィンドウで異常フレーム（部分見切れ・フェード途中半透明・全面透明・ステージマネージャ傾き等）を
    /// 検知した場合、同一セッション内未試行であれば視覚効果設定に関わらず 1 回限定リトライを予約する
    /// - Parameters:
    ///   - windowID: 異常フレームを検知したウィンドウの CoreGraphics ウィンドウ ID
    ///   - capturedMode: キャプチャ開始時の表示モード
    ///   - capturedGeneration: キャプチャ開始時の表示セッション世代番号
    ///   - maxPixelSize: 再撮影時に適用する上限ピクセルサイズ
    private func enqueuePartialClipRetryIfEligible(
        windowID: UInt32,
        capturedMode: SwitcherMode,
        capturedGeneration: Int,
        maxPixelSize: CGSize
    ) {
        guard mode == capturedMode,
              presentationGeneration == capturedGeneration,
              isCaptureActiveForCurrentMode,
              isScreenRecordingGranted,
              let matchedEntry = allEntries.first(where: { $0.cgWindowID == windowID }),
              !captureExclusionMatcher.isExcluded(matchedEntry) else {
            return
        }
        // 無限リトライを防ぐため、同一表示セッション内で 1 ウィンドウあたり最大 1 回のみ予約する
        guard retriedPartialClipWindowIDsInSession.insert(windowID).inserted else {
            return
        }
        pendingPartialClipRetryWindowIDs.append(windowID)
        schedulePartialClipRetryTaskIfNeeded(
            capturedMode: capturedMode,
            capturedGeneration: capturedGeneration,
            maxPixelSize: maxPixelSize
        )
    }

    /// 予約済みの部分見切れウィンドウ群に対し、短い待機後に 1 回限定の非同期再キャプチャを実行する
    /// - Parameters:
    ///   - capturedMode: キャプチャ開始時の表示モード
    ///   - capturedGeneration: キャプチャ開始時の表示セッション世代番号
    ///   - maxPixelSize: 再撮影時に適用する上限ピクセルサイズ
    private func schedulePartialClipRetryTaskIfNeeded(
        capturedMode: SwitcherMode,
        capturedGeneration: Int,
        maxPixelSize: CGSize
    ) {
        guard partialClipRetryTask == nil,
              !pendingPartialClipRetryWindowIDs.isEmpty,
              let windowCaptureService else {
            return
        }

        partialClipRetryGeneration += 1
        let retryGeneration = partialClipRetryGeneration
        let delay = partialClipRetryDelay

        partialClipRetryTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.partialClipRetryGeneration == retryGeneration {
                    self.partialClipRetryTask = nil
                }
            }

            if delay > .zero {
                try? await Task.sleep(for: delay)
            }

            guard let self,
                  !Task.isCancelled,
                  self.partialClipRetryGeneration == retryGeneration,
                  self.mode == capturedMode,
                  self.presentationGeneration == capturedGeneration,
                  self.isCaptureActiveForCurrentMode,
                  self.isScreenRecordingGranted,
                  let screenRecordingPermissionService = self.screenRecordingPermissionService,
                  screenRecordingPermissionService.currentStatus() == .granted else {
                return
            }

            let retryIDs = self.pendingPartialClipRetryWindowIDs.filter { windowID in
                guard let matchedEntry = self.allEntries.first(where: { $0.cgWindowID == windowID }) else {
                    return false
                }
                return !self.captureExclusionMatcher.isExcluded(matchedEntry)
            }
            self.pendingPartialClipRetryWindowIDs.removeAll()
            guard !retryIDs.isEmpty else { return }

            Self.captureLogger.debug(
                "部分見切れウィンドウの 1 回限定リトライ開始: targetCount=\(retryIDs.count)"
            )
            await windowCaptureService.captureThumbnails(
                for: retryIDs,
                maxPixelSize: maxPixelSize,
                onScreenOnly: true,
                onCaptured: { [weak self] windowID, image in
                    guard let self,
                          !Task.isCancelled,
                          self.partialClipRetryGeneration == retryGeneration,
                          self.mode == capturedMode,
                          self.isCaptureActiveForCurrentMode,
                          self.presentationGeneration == capturedGeneration,
                          let matchedEntry = self.allEntries.first(where: { $0.cgWindowID == windowID }),
                          !self.captureExclusionMatcher.isExcluded(matchedEntry) else {
                        return
                    }
                    self.capturedThumbnails[windowID] = image
                },
                onAttemptFinished: nil,
                onPartialClipDetected: nil
            )

            guard !Task.isCancelled,
                  self.partialClipRetryGeneration == retryGeneration else {
                return
            }
            if screenRecordingPermissionService.currentStatus() != .granted {
                self.handleRuntimeScreenRecordingRevoked()
                guard self.mode == capturedMode,
                      self.isCaptureActiveForCurrentMode,
                      self.presentationGeneration == capturedGeneration else {
                    return
                }
                self.isScreenRecordingGranted = false
                self.capturedThumbnails.removeAll()
                if capturedMode == .launcher {
                    self.onSearchResultsUpdated?()
                }
                return
            }

            // リトライ実行中に別ウィンドウの初回見切れが追加予約されていた場合のみ続けて消化する
            if !self.pendingPartialClipRetryWindowIDs.isEmpty {
                self.partialClipRetryTask = nil
                self.schedulePartialClipRetryTaskIfNeeded(
                    capturedMode: capturedMode,
                    capturedGeneration: capturedGeneration,
                    maxPixelSize: maxPixelSize
                )
            }
        }
    }

    /// 対象ウィンドウへ切り替える直前に、切り替え元ウィンドウの進行中キャプチャ完了を短時間待つべきか判定する
    /// パネル未表示のまま確定するクイックスイッチ時は体感遅延を防ぐため常に待機をスキップする
    /// - Parameter target: 切り替え先として選択されたウィンドウ項目
    /// - Returns: 別スペース切り替え直前の短時間待機が必要な場合は true
    private func shouldWaitForSourceWindowCaptureBeforeActivating(_ target: WindowEntry) -> Bool {
        guard isPanelVisible,
              isCaptureActiveForCurrentMode,
              isScreenRecordingGranted,
              target.isOnScreen == false,
              let sourceWindowID = sourceWindowIDForCurrentSession,
              target.cgWindowID != sourceWindowID,
              !isSourceWindowCaptureFinishedInSession,
              captureRefreshTask != nil,
              allEntries.contains(where: { $0.cgWindowID == sourceWindowID }) else {
            return false
        }
        return true
    }

    /// 切り替え元ウィンドウの進行中キャプチャ完了または上限タイムアウトまで短時間待機したのち、
    /// 残りのキャプチャタスクを確実にキャンセルして対象ウィンドウをアクティブ化する
    /// - Parameters:
    ///   - target: 切り替え先のウィンドウ項目
    ///   - originMode: 確定操作が発生した表示モード
    ///   - refreshGeneration: 待機対象とする進行中キャプチャタスクの世代番号
    private func scheduleActivationAfterSourceWindowCapture(
        for target: WindowEntry,
        originMode: SwitcherMode,
        refreshGeneration: Int
    ) {
        cancelFocusCaptureTask()
        cancelPendingActivation()
        let activationGeneration = pendingActivationGeneration
        pendingActivationMode = originMode
        let waitTimeout = sourceCaptureWaitTimeout

        pendingActivationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.pendingActivationGeneration == activationGeneration {
                    self.pendingActivationTask = nil
                    self.pendingActivationMode = nil
                }
            }

            if !self.isSourceWindowCaptureFinishedInSession,
               self.captureRefreshGeneration == refreshGeneration,
               self.captureRefreshTask != nil,
               waitTimeout > .zero {
                await self.waitForSourceWindowCaptureCompletion(timeout: waitTimeout)
            }

            guard !Task.isCancelled,
                  self.pendingActivationGeneration == activationGeneration else {
                return
            }

            // 切り替え直前に残りの進行中キャプチャタスク（他ウィンドウ分を含む）を確実に全キャンセルし、
            // スペース遷移アニメーション中の継続取得やキャッシュ破損レースを防止する
            if self.captureRefreshGeneration == refreshGeneration {
                self.cancelCaptureRefreshTask()
            }
            if self.hasPendingCaptureCacheCleanup {
                if !self.usesCaptureDisplayStyle && !self.isCaptureActiveForCurrentMode {
                    self.clearCaptureState(clearServiceCache: true)
                } else if self.usesCaptureDisplayStyle {
                    self.hasPendingCaptureCacheCleanup = false
                }
            } else if let screenRecordingPermissionService = self.screenRecordingPermissionService,
                      screenRecordingPermissionService.currentStatus() != .granted {
                self.windowCaptureService?.clearCache()
            }

            self.windowService.activateWindow(target)
        }
    }

    /// 切り替え元ウィンドウの最新化完了通知または指定タイムアウトまでメインアクター上で待機する
    /// - Parameter timeout: 最大待機時間
    private func waitForSourceWindowCaptureCompletion(timeout: Duration) async {
        guard !isSourceWindowCaptureFinishedInSession, !Task.isCancelled else { return }

        let timeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            self?.resumeSourceCaptureWaiterIfNeeded()
        }
        defer { timeoutTask.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if self.isSourceWindowCaptureFinishedInSession || Task.isCancelled {
                    continuation.resume()
                    return
                }
                self.sourceCaptureWaitContinuation = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resumeSourceCaptureWaiterIfNeeded()
            }
        }
    }

    /// MRU 順のウィンドウ一覧から、切り替え元として最優先キャプチャすべき現在画面表示中の最前面ウィンドウ ID を返す
    /// - Parameters:
    ///   - entries: MRU 順に並んだ表示対象ウィンドウ項目一覧
    ///   - matcher: キャプチャ除外判定に使用するマッチャー（既定値は空マッチャー）
    /// - Returns: 先頭ウィンドウが現在画面表示中かつ最小化されておらず除外対象外で CGWindow ID を持つ場合はその ID、それ以外は nil
    static func sourceWindowIDForCapture(
        from entries: [WindowEntry],
        excluding matcher: CaptureExclusionMatcher = .empty
    ) -> UInt32? {
        guard let frontmost = entries.first,
              !matcher.isExcluded(frontmost),
              let windowID = frontmost.cgWindowID,
              frontmost.isOnScreen != false,
              !frontmost.isMinimized else {
            return nil
        }
        return windowID
    }

    /// ウィンドウ一覧から除外ルールに一致するウィンドウの CGWindow ID 集合を抽出する
    /// - Parameters:
    ///   - entries: 判定対象のウィンドウ項目一覧
    ///   - matcher: キャプチャ除外判定に使用するマッチャー
    /// - Returns: 除外ルールに一致した CGWindow ID 集合
    static func excludedCaptureWindowIDs(
        from entries: [WindowEntry],
        matcher: CaptureExclusionMatcher
    ) -> Set<UInt32> {
        guard matcher.hasActiveRules else { return [] }
        var excluded: Set<UInt32> = []
        for entry in entries {
            if let windowID = entry.cgWindowID, matcher.isExcluded(entry) {
                excluded.insert(windowID)
            }
        }
        return excluded
    }

    /// 切り替え元ウィンドウおよび画面表示中かつ未キャッシュのウィンドウを最優先し、取得不要な別スペース/最小化キャッシュ済みおよび除外対象を省いたキャプチャ対象 ID 順を返す
    /// - Parameters:
    ///   - entries: 表示対象ウィンドウ項目一覧（MRU 順）
    ///   - cachedThumbnails: 既にメモリ上に保持しているサムネイルマップ
    ///   - prioritySourceWindowID: 既キャッシュであっても先頭（最優先）に配置する切り替え元ウィンドウの CGWindow ID（任意）
    ///   - excludedWindowIDs: キャプチャ除外ルールに一致した CGWindow ID 集合（既定値は空集合）
    /// - Returns: キャプチャ優先度順に並べた CGWindow ID 配列
    static func prioritizedCaptureWindowIDs(
        from entries: [WindowEntry],
        cachedThumbnails: [UInt32: NSImage],
        prioritySourceWindowID: UInt32? = nil,
        excludedWindowIDs: Set<UInt32> = []
    ) -> [UInt32] {
        var prioritySource: [UInt32] = []
        var uncachedOnScreen: [UInt32] = []
        var cachedOnScreen: [UInt32] = []
        var uncachedOffScreen: [UInt32] = []
        var uncachedMinimized: [UInt32] = []
        var seen: Set<UInt32> = []

        for entry in entries {
            guard let windowID = entry.cgWindowID else { continue }
            guard !excludedWindowIDs.contains(windowID) else { continue }
            guard seen.insert(windowID).inserted else { continue }
            let isCached = cachedThumbnails[windowID] != nil
            let isOnScreen = (entry.isOnScreen != false) && !entry.isMinimized

            if isOnScreen && windowID == prioritySourceWindowID {
                prioritySource.append(windowID)
                continue
            }

            if isOnScreen {
                if isCached {
                    cachedOnScreen.append(windowID)
                } else {
                    uncachedOnScreen.append(windowID)
                }
            } else if !isCached {
                // 別スペース・最小化済みでも既にキャッシュがある場合は最終フレームを維持し、未取得分のみ後方優先で試行する
                if entry.isMinimized {
                    uncachedMinimized.append(windowID)
                } else {
                    uncachedOffScreen.append(windowID)
                }
            }
        }

        return prioritySource + uncachedOnScreen + cachedOnScreen + uncachedOffScreen + uncachedMinimized
    }

    /// 検索クエリを用いてウィンドウ検索結果とアプリ起動候補（表示中ウィンドウと重複するアプリを除外）を更新する
    /// - Parameter query: 適用する検索クエリ文字列
    private func updateLauncherSearchResults(for query: String) {
        let rawResults = WindowSearchEngine.search(query: query, in: allEntries)
        if isLauncherGroupedByApp {
            let groups = WindowAppGrouping.group(rawResults)
            displayedGroups = groups
            displayedResults = WindowAppGrouping.flatten(groups)
        } else {
            displayedGroups = []
            displayedResults = rawResults
        }
        if let installedAppService {
            displayedAppResults = AppSearchEngine.search(
                query: query,
                in: installedAppService.cachedInstalledApps(),
                excludingWindowEntries: displayedResults.map(\.entry)
            )
        } else {
            displayedAppResults = []
        }
    }

    /// バックグラウンドでアプリ一覧を更新し、ランチャー表示中ならアプリ起動候補を即時再評価する
    private func scheduleInstalledAppsRefresh() {
        guard let installedAppService else { return }
        installedAppsRefreshTask?.cancel()
        let capturedGeneration = presentationGeneration
        let capturedMode = mode

        installedAppsRefreshTask = Task { @MainActor [weak self] in
            let latestApps = await installedAppService.refreshInstalledApps()
            guard let self,
                  !Task.isCancelled,
                  self.mode == .launcher,
                  capturedMode == .launcher,
                  self.presentationGeneration == capturedGeneration else {
                return
            }

            let nextAppResults = AppSearchEngine.search(
                query: self.searchQuery,
                in: latestApps,
                excludingWindowEntries: self.displayedResults.map(\.entry)
            )
            guard nextAppResults != self.displayedAppResults else { return }
            self.displayedAppResults = nextAppResults
            self.selectedIndex = SwitcherSelection.indexAfterRemoval(
                current: self.selectedIndex,
                remainingCount: self.activeResultCount
            )
            self.onSearchResultsUpdated?()
            self.scheduleStageManagerPreviewUpdate()
        }
    }

    /// 現在のスペース切替直後の不安定期間（再走査未完了またはアニメーション保護期間）によりライブ前面表示を抑止すべきか判定する
    /// - Parameter now: 判定基準時刻（既定値は現在時刻）
    /// - Returns: ライブ前面表示を抑止すべき場合は true
    private func isLivePreviewBlockedBySpaceChange(
        now: ContinuousClock.Instant = ContinuousClock.now
    ) -> Bool {
        StageManagerPreviewPolicy.isLivePreviewBlockedBySpaceChange(
            hasPendingSpaceChange: windowService.hasPendingSpaceChange,
            now: now,
            lastSpaceChangeAt: lastSpaceChangeAt,
            spaceChangeCooldown: spaceChangeCaptureCooldownDuration,
            isReduceMotionEnabled: windowService.isReduceMotionEnabled()
        )
    }

    /// ステージマネージャ型の現在の選択対象に応じてライブ前面表示をスケジュールする
    private func scheduleStageManagerPreviewUpdate() {
        guard mode != .inactive, isPanelVisible else {
            cancelStageManagerPreviewTask()
            return
        }

        let selectedResult = displayedResults.indices.contains(selectedIndex)
            ? displayedResults[selectedIndex]
            : nil
        let action = StageManagerPreviewPolicy.resolveAction(
            mode: mode,
            normalDisplayStyle: normalDisplayStyle,
            launcherDisplayStyle: launcherDisplayStyle,
            isDragSession: isDragSessionForCurrentPresentation,
            isLivePreviewBlockedBySpaceChange: isLivePreviewBlockedBySpaceChange(),
            selectedWindowResult: selectedResult
        )

        stageManagerPreviewGeneration += 1
        stageManagerPreviewTask?.cancel()
        stageManagerPreviewTask = nil

        switch action {
        case .none:
            return

        case let .liveBringToFront(entry):
            guard let selectedResult else {
                return
            }

            if stageManagerPreviewDebounceDuration <= .zero {
                performOrVerifyLivePreview(for: selectedResult)
                return
            }

            let previewGeneration = stageManagerPreviewGeneration
            let sessionGeneration = presentationGeneration
            let expectedMode = mode
            let targetWindowID = entry.id
            let debounceDuration = stageManagerPreviewDebounceDuration
            stageManagerPreviewTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: debounceDuration)
                guard let self,
                      !Task.isCancelled,
                      self.stageManagerPreviewGeneration == previewGeneration,
                      self.presentationGeneration == sessionGeneration,
                      self.mode == expectedMode else {
                    return
                }
                self.stageManagerPreviewTask = nil
                guard self.displayedResults.indices.contains(self.selectedIndex),
                      self.displayedResults[self.selectedIndex].entry.id == targetWindowID else {
                    return
                }
                let latestResult = self.displayedResults[self.selectedIndex]
                let latestAction = StageManagerPreviewPolicy.resolveAction(
                    mode: self.mode,
                    normalDisplayStyle: self.normalDisplayStyle,
                    launcherDisplayStyle: self.launcherDisplayStyle,
                    isDragSession: self.isDragSessionForCurrentPresentation,
                    isLivePreviewBlockedBySpaceChange: self.isLivePreviewBlockedBySpaceChange(),
                    selectedWindowResult: latestResult
                )
                if case .liveBringToFront = latestAction {
                    self.performOrVerifyLivePreview(for: latestResult)
                }
            }
        }
    }

    /// 直近の前面化済みウィンドウへ戻った場合はリアルタイム再検証のみを行い、
    /// それ以外の場合は公開 API によるライブ前面表示を実行する
    /// - Parameter result: 検証またはライブ前面表示の対象となるウィンドウ検索結果
    private func performOrVerifyLivePreview(for result: WindowSearchResult) {
        let entry = result.entry

        // 直近の前面化済みウィンドウへ戻った場合でも、別スペース退避や最小化をリアルタイム再検証してからスキップを確定する
        if lastLivePreviewedWindowID == entry.id {
            let verification = windowService.verifyWindowForLivePreview(entry)
            switch verification {
            case .eligible:
                return
            case let .blocked(updatedIsOnScreen, updatedIsMinimized):
                updateEntryVisibility(
                    for: result,
                    updatedIsOnScreen: updatedIsOnScreen,
                    updatedIsMinimized: updatedIsMinimized
                )
                lastLivePreviewedWindowID = nil
                return
            }
        }

        performLivePreview(for: result)
    }

    /// 公開 API のみを用いて対象ウィンドウが現在操作スペース上に実表示中かを実行直前に再検証し、
    /// 確証できた場合のみ MRU 非汚染で最前面へライブ表示する。確証できない場合は前面化を抑止しセッション内の表示状態のみ同期する
    /// - Parameter result: ライブ前面表示を試行するウィンドウ検索結果
    private func performLivePreview(for result: WindowSearchResult) {
        let entry = result.entry

        // スペース切替直後の不安定期間中は安全側に倒してライブ前面表示を抑止する
        if isLivePreviewBlockedBySpaceChange() {
            return
        }

        // activate() に起因する同期的な resignKey を取りこぼさないよう事前設定し、スキップ時は元状態へ復元する
        let previousResignSuppressionUntil = livePreviewResignSuppressionUntil
        livePreviewResignSuppressionUntil = ContinuousClock.now + Self.livePreviewResignSuppressionDuration

        let verification = windowService.previewWindow(entry)
        switch verification {
        case .eligible:
            didLivePreviewInCurrentSession = true
            lastLivePreviewedWindowID = entry.id
            onPanelKeyRestoreWithoutActivationNeeded?()

        case let .blocked(updatedIsOnScreen, updatedIsMinimized):
            livePreviewResignSuppressionUntil = previousResignSuppressionUntil
            updateEntryVisibility(
                for: result,
                updatedIsOnScreen: updatedIsOnScreen,
                updatedIsMinimized: updatedIsMinimized
            )
            if lastLivePreviewedWindowID == entry.id {
                lastLivePreviewedWindowID = nil
            }
        }
    }

    /// リアルタイム再検証で判明した最新の表示状態（`isOnScreen` / `isMinimized`）を、
    /// 一覧の候補構成・並び順・選択カーソル位置を変えずにセッション内の保持エントリへ同期する
    /// - Parameters:
    ///   - result: 同期対象のウィンドウ検索結果
    ///   - updatedIsOnScreen: 更新後の現在スペース画面表示状態（更新不要時は nil）
    ///   - updatedIsMinimized: 更新後の最小化状態（更新不要時は nil）
    private func updateEntryVisibility(
        for result: WindowSearchResult,
        updatedIsOnScreen: Bool?,
        updatedIsMinimized: Bool?
    ) {
        guard updatedIsOnScreen != nil || updatedIsMinimized != nil else {
            return
        }

        let targetID = result.entry.id
        let updatedEntry = result.entry.updatingVisibility(
            isOnScreen: updatedIsOnScreen,
            isMinimized: updatedIsMinimized
        )
        guard updatedEntry != result.entry else {
            return
        }

        if let index = allValidEntries.firstIndex(where: { $0.id == targetID }) {
            allValidEntries[index] = allValidEntries[index].updatingVisibility(
                isOnScreen: updatedIsOnScreen,
                isMinimized: updatedIsMinimized
            )
        }

        if let index = allEntries.firstIndex(where: { $0.id == targetID }) {
            allEntries[index] = allEntries[index].updatingVisibility(
                isOnScreen: updatedIsOnScreen,
                isMinimized: updatedIsMinimized
            )
        }

        if let index = displayedResults.firstIndex(where: { $0.entry.id == targetID }) {
            let current = displayedResults[index]
            let nextEntry = current.entry.updatingVisibility(
                isOnScreen: updatedIsOnScreen,
                isMinimized: updatedIsMinimized
            )
            displayedResults[index] = WindowSearchResult(
                entry: nextEntry,
                score: current.score,
                matchedAppNameRanges: current.matchedAppNameRanges,
                matchedTitleRanges: current.matchedTitleRanges
            )
        }

        if !displayedGroups.isEmpty {
            displayedGroups = displayedGroups.map { group in
                guard group.results.contains(where: { $0.entry.id == targetID }) else {
                    return group
                }
                let updatedGroupResults = group.results.map { item -> WindowSearchResult in
                    guard item.entry.id == targetID else { return item }
                    return WindowSearchResult(
                        entry: item.entry.updatingVisibility(
                            isOnScreen: updatedIsOnScreen,
                            isMinimized: updatedIsMinimized
                        ),
                        score: item.score,
                        matchedAppNameRanges: item.matchedAppNameRanges,
                        matchedTitleRanges: item.matchedTitleRanges
                    )
                }
                return WindowAppGroup(
                    id: group.id,
                    applicationName: group.applicationName,
                    representativePID: group.representativePID,
                    bundleIdentifier: group.bundleIdentifier,
                    matchedAppNameRanges: group.matchedAppNameRanges,
                    results: updatedGroupResults,
                    startIndex: group.startIndex
                )
            }
        }

        if let original = livePreviewOriginalWindow, original.id == targetID {
            livePreviewOriginalWindow = original.updatingVisibility(
                isOnScreen: updatedIsOnScreen,
                isMinimized: updatedIsMinimized
            )
        }
    }

    /// 進行中のステージマネージャ型ライブ前面表示デバウンスタスクをキャンセルする
    private func cancelStageManagerPreviewTask() {
        stageManagerPreviewGeneration += 1
        stageManagerPreviewTask?.cancel()
        stageManagerPreviewTask = nil
    }
}
