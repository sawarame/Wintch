import Foundation

/// 矢印キーの移動方向
public enum ArrowDirection: Equatable, Sendable {
    /// 上方向（前の項目または上の行へ移動）
    case up
    /// 下方向（次の項目または下の行へ移動）
    case down
    /// 左方向（前の項目へ移動）
    case left
    /// 右方向（次の項目へ移動）
    case right
}

/// ホットキー監視サービスが認識する現在のアクティブモード
public enum HotKeyMonitorMode: Equatable, Sendable {
    /// スイッチャー非表示（起動ショートカットおよびファイルドラッグ中 Tab 起動を待機）
    case inactive
    /// 通常スイッチャー表示中（修飾キー保持式・Esc/上下左右矢印/選択ウィンドウ終了をグローバル横取り）
    case normal
    /// ファイルドラッグ中の Tab 起動スイッチャー表示中（修飾キー非保持式・Tab/矢印/Space/Return/Esc・左ボタン解放を監視）
    case dragNormal
    /// ランチャーモード表示中（トグル式・検索入力および IME を優先し、ランチャー再押下トグル・通常スイッチャー候補移動・選択ウィンドウ終了を監視）
    case launcher
}

/// スイッチャー制御のためにサービス層から通知されるグローバルキーイベント
public enum HotKeyEvent: Equatable, Sendable {
    /// 設定された修飾キー＋トリガーキーが押された（通常モード起動/移動およびランチャーモード候補移動）
    case triggerPressed(isShiftPressed: Bool)
    /// ファイルドラッグ中に Tab / Shift + Tab が押された（ドラッグ起動セッションの起動・候補移動）
    case dragTriggerPressed(isShiftPressed: Bool)
    /// ドラッグ起動セッション中に確定キー（Space / Return / テンキー Enter）が押された
    case confirmSelectionPressed
    /// ドラッグ起動セッション中に左マウスボタンが解放された（ドラッグ終了による自動キャンセル）
    case dragSessionEnded
    /// ランチャー起動／トグル終了のショートカットが押された
    case launcherTriggerPressed
    /// 設定中の修飾キーが離された（通常モードの確定トリガー）
    case modifierReleased
    /// Esc キーが押された（通常モード・ドラッグ起動セッションのキャンセル）
    case escapePressed
    /// 上下左右矢印キーが押された（通常モード・ドラッグ起動セッション表示中の補助移動）
    case arrowPressed(direction: ArrowDirection)
    /// 通常スイッチャー必須修飾キー＋Q が押された（現在選択中ウィンドウ1枚の終了要求）
    case closeSelectedWindowPressed
}

/// グローバルキーボードショートカットの監視とイベント消費を行うサービス契約
@MainActor
public protocol HotKeyMonitoring: AnyObject {
    /// イベント発生時のコールバックハンドラ
    var onEvent: ((HotKeyEvent) -> Void)? { get set }

    /// 権限剥奪やシステム無効化等によりグローバル監視が意図せず中断・停止された際のコールバックハンドラ
    var onMonitoringInterrupted: (() -> Void)? { get set }

    /// 現在のスイッチャー監視モード
    var activeMode: HotKeyMonitorMode { get set }

    /// スイッチャーが現在表示中かどうかをサービスに伝える（activeMode != .inactive と連動）
    var isSwitcherActive: Bool { get set }

    /// 設定画面でショートカットレコーダーが入力待機中の間 true にし、グローバル横取りを一時停止する
    var isSuspendedForRecording: Bool { get set }

    /// 直近の起動トリガーにより通常スイッチャー表示時の一時アプリアクティブ化が必要かどうか
    var requiresAppActivationOnPresentation: Bool { get }

    /// 通常スイッチャーの監視対象ショートカット設定を更新する
    /// - Parameter preference: 新しいショートカット設定
    func updateShortcut(_ preference: ShortcutPreference)

    /// ランチャーモードの監視対象ショートカット設定を更新する
    /// - Parameter preference: 新しいランチャーショートカット設定
    func updateLauncherShortcut(_ preference: LauncherShortcutPreference)

    /// ファイルドラッグ中の Tab キー単独起動機能の有効・無効を更新する
    /// - Parameter enabled: 有効にする場合は true
    func updateDragTabSwitcherEnabled(_ enabled: Bool)

    /// グローバル監視を開始する（アクセシビリティ権限が必要）
    /// - Returns: 監視の開始に成功した場合は true
    @discardableResult
    func startMonitoring() -> Bool

    /// グローバル監視を停止する
    func stopMonitoring()
}
