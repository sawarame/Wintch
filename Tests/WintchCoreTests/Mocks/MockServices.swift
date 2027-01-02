import AppKit
import Foundation
@testable import WintchCore

/// テスト用のウィンドウサービスモック
@MainActor
final class MockWindowService: WindowServicing {
    /// OS 通知を模擬したリアルタイムライフサイクルイベント通知ハンドラ
    var onWindowLifecycleEvent: ((WindowLifecycleEvent) -> Void)?
    /// startObserving の呼び出し回数
    var startObservingCallCount = 0
    /// stopObserving の呼び出し回数
    var stopObservingCallCount = 0
    /// 返却する生ウィンドウ候補一覧
    var stubbedCandidates: [RawWindowCandidate] = []
    /// キャッシュ整理用に返却する OS 生存 CGWindow ID 集合スタブ（nil 時は候補ベースフォールバック）
    var stubbedSurvivingCGWindowIDs: Set<UInt32>?
    /// アクティブ化が要求されたウィンドウ履歴
    var activatedWindows: [WindowEntry] = []
    /// ライブ前面表示が要求されたウィンドウ履歴
    var previewedWindows: [WindowEntry] = []
    /// ライブプレビューキャンセル後の復元が要求されたウィンドウ履歴
    var restoredAfterPreviewWindows: [WindowEntry] = []
    /// endLivePreviewSuppression の呼び出し回数
    var endLivePreviewSuppressionCallCount = 0
    /// クローズが要求されたウィンドウ履歴
    var closedWindows: [WindowEntry] = []
    /// ウィンドウ ID ごとの closeWindow スタブ結果（互換用：true は即時完了、false は送出失敗）
    var stubbedCloseWindowResults: [String: Bool] = [:]
    /// closeWindow のデフォルト戻り値（互換用）
    var closeWindowDefaultResult = true
    /// 非同期のクローズ挙動（互換用：true は即時完了、false は送出失敗）
    var closeWindowHandler: ((WindowEntry) async -> Bool)?
    /// ウィンドウ ID ごとの終了要求フェーズ結果スタブ（優先適用）
    var stubbedCloseWindowRequestResults: [String: WindowCloseRequestResult] = [:]
    /// 終了要求フェーズのデフォルト戻り値（指定時は互換プロパティより優先）
    var closeWindowDefaultRequestResult: WindowCloseRequestResult?
    /// 終了要求フェーズのカスタム非同期フック（優先適用）
    var requestCloseWindowHandler: ((WindowEntry) async -> WindowCloseRequestResult)?
    /// アプリケーション終了が要求された PID 履歴
    var terminatedPIDs: [Int32] = []
    /// PID ごとの terminateApplication スタブ結果（互換用：true は即時完了、false は送出失敗）
    var stubbedTerminateResults: [Int32: Bool] = [:]
    /// terminateApplication のデフォルト戻り値（互換用）
    var terminateDefaultResult = true
    /// 非同期のアプリ終了挙動（互換用：true は即時完了、false は送出失敗）
    var terminateHandler: ((Int32) async -> Bool)?
    /// PID ごとのアプリ終了要求フェーズ結果スタブ（優先適用）
    var stubbedTerminateRequestResults: [Int32: WindowCloseRequestResult] = [:]
    /// アプリ終了要求フェーズのデフォルト戻り値（指定時は互換プロパティより優先）
    var terminateDefaultRequestResult: WindowCloseRequestResult?
    /// アプリ終了要求フェーズのカスタム非同期フック（優先適用）
    var requestTerminateHandler: ((Int32) async -> WindowCloseRequestResult)?
    /// 生存中として扱うウィンドウ ID 集合（nil の場合は常に生存扱い）
    var aliveWindowIDs: Set<String>?
    /// フォールバック生存確認（isWindowAlive）のカスタム非同期フック
    var isWindowAliveHandler: ((WindowEntry) async -> Bool)?
    /// 稼働中として扱うアプリケーション PID 集合（nil の場合は常に稼働扱い）
    var runningApplicationPIDs: Set<Int32>?
    /// フォールバック生存確認（isApplicationRunning）のカスタム非同期フック
    var isApplicationRunningHandler: ((Int32) async -> Bool)?
    /// isWindowAlive が呼ばれた回数
    var isWindowAliveCallCount = 0
    /// isApplicationRunning が呼ばれた回数
    var isApplicationRunningCallCount = 0
    /// OS の「視差効果を減らす」アクセシビリティ設定スタブ（既定は false＝視覚効果あり）
    var stubbedReduceMotionEnabled = false
    /// macOS のステージマネージャ有効状態スタブ（既定は false＝OFF）
    var stubbedSystemStageManagerEnabled = false
    /// 操作スペース切り替え後のバックグラウンド全体再走査未完了状態スタブ（既定は false）
    var stubbedHasPendingSpaceChange = false
    /// ウィンドウ ID ごとのライブ前面表示・復元リアルタイム再検証スタブ（優先適用）
    var stubbedLivePreviewVerificationResults: [String: StageManagerLivePreviewVerificationResult] = [:]
    /// ライブ前面表示・復元リアルタイム再検証のカスタムフック（最優先適用）
    var livePreviewVerificationHandler: ((WindowEntry) -> StageManagerLivePreviewVerificationResult)?
    /// verifyWindowForLivePreview の呼び出し回数
    var verifyWindowForLivePreviewCallCount = 0
    /// リアルタイム再検証によりライブ前面表示がスキップされたウィンドウ履歴
    var skippedPreviewWindows: [WindowEntry] = []
    /// リアルタイム再検証によりキャンセル時復元がスキップされたウィンドウ履歴
    var skippedRestoreAfterPreviewWindows: [WindowEntry] = []
    /// OS 上で現在最前面にある通常アプリケーションの PID スタブ（既定は nil）
    var stubbedFrontmostRegularApplicationPID: Int32?
    /// 起動時整合補正で優先照合する最前面通常ウィンドウ識別子スタブ（既定は nil）
    var stubbedPreferredFrontmostWindowID: String?

    /// 操作スペース切り替え後のバックグラウンド全体再走査が未完了かどうかを返す
    var hasPendingSpaceChange: Bool {
        stubbedHasPendingSpaceChange
    }

    /// 監視開始を記録する
    func startObserving() {
        startObservingCallCount += 1
    }

    /// 監視停止を記録する
    func stopObserving() {
        stopObservingCallCount += 1
    }

    /// スタブ設定されたウィンドウ候補一覧を返す
    /// - Returns: 生ウィンドウ候補の配列
    func fetchRawWindowCandidates() -> [RawWindowCandidate] {
        stubbedCandidates
    }

    /// スタブ設定された OS 生存 CGWindow ID 集合を返す
    /// - Returns: 生存 CGWindow ID 集合（未設定時は nil）
    func survivingCGWindowIDsForCachePruning() -> Set<UInt32>? {
        stubbedSurvivingCGWindowIDs
    }

    /// 対象ウィンドウのアクティブ化要求を記録する
    /// - Parameter entry: アクティブ化対象ウィンドウ
    func activateWindow(_ entry: WindowEntry) {
        activatedWindows.append(entry)
    }

    /// 対象ウィンドウが現在操作スペース上に実表示中かをスタブ設定に従って検証する
    /// - Parameter entry: 検証対象のウィンドウ項目
    /// - Returns: スタブまたはハンドラが決定した再検証結果
    func verifyWindowForLivePreview(_ entry: WindowEntry) -> StageManagerLivePreviewVerificationResult {
        verifyWindowForLivePreviewCallCount += 1
        if let livePreviewVerificationHandler {
            return livePreviewVerificationHandler(entry)
        }
        if let stubbed = stubbedLivePreviewVerificationResults[entry.id] {
            return stubbed
        }
        if stubbedHasPendingSpaceChange {
            return .blocked(updatedIsOnScreen: nil, updatedIsMinimized: nil)
        }
        return StageManagerPreviewPolicy.isWindowVisibleInCurrentSpace(entry)
            ? .eligible
            : .blocked(
                updatedIsOnScreen: entry.isOnScreen == true ? false : nil,
                updatedIsMinimized: entry.isMinimized ? true : nil
            )
    }

    /// 対象ウィンドウのライブ前面表示要求をリアルタイム再検証付きで記録する
    /// - Parameter entry: ライブ前面表示対象ウィンドウ
    /// - Returns: 再検証結果（実行した場合は `.eligible`）
    @discardableResult
    func previewWindow(_ entry: WindowEntry) -> StageManagerLivePreviewVerificationResult {
        let verification = verifyWindowForLivePreview(entry)
        guard verification == .eligible else {
            skippedPreviewWindows.append(entry)
            return verification
        }
        previewedWindows.append(entry)
        return .eligible
    }

    /// ライブプレビュー後の復元要求をリアルタイム再検証付きで記録する
    /// - Parameter entry: 復元対象の元ウィンドウ
    /// - Returns: 復元を実行した場合は true、安全にスキップした場合は false
    @discardableResult
    func restoreWindowAfterPreview(_ entry: WindowEntry) -> Bool {
        let verification = verifyWindowForLivePreview(entry)
        guard verification == .eligible else {
            skippedRestoreAfterPreviewWindows.append(entry)
            endLivePreviewSuppressionCallCount += 1
            return false
        }
        restoredAfterPreviewWindows.append(entry)
        return true
    }

    /// ライブプレビュー用 MRU 抑止解除の呼び出しを記録する
    func endLivePreviewSuppression() {
        endLivePreviewSuppressionCallCount += 1
    }

    /// 対象ウィンドウのクローズ要求を記録し、スタブ設定に応じた要求フェーズ結果を返す
    /// - Parameter entry: クローズ対象ウィンドウ
    /// - Returns: スタブまたはハンドラが決定した要求フェーズ結果
    func requestCloseWindow(_ entry: WindowEntry) async -> WindowCloseRequestResult {
        closedWindows.append(entry)
        if let requestCloseWindowHandler {
            return await requestCloseWindowHandler(entry)
        }
        if let closeWindowHandler {
            let succeeded = await closeWindowHandler(entry)
            return succeeded ? .alreadyClosed() : .failed()
        }
        if let result = stubbedCloseWindowRequestResults[entry.id] {
            return result
        }
        if let boolResult = stubbedCloseWindowResults[entry.id] {
            return boolResult ? .alreadyClosed() : .failed()
        }
        if let closeWindowDefaultRequestResult {
            return closeWindowDefaultRequestResult
        }
        return closeWindowDefaultResult ? .alreadyClosed() : .failed()
    }

    /// 対象アプリケーションの終了要求を記録し、スタブ設定に応じた要求フェーズ結果を返す
    /// - Parameter pid: 終了対象プロセス ID
    /// - Returns: スタブまたはハンドラが決定した要求フェーズ結果
    func requestTerminateApplication(pid: Int32) async -> WindowCloseRequestResult {
        terminatedPIDs.append(pid)
        if let requestTerminateHandler {
            return await requestTerminateHandler(pid)
        }
        if let terminateHandler {
            let succeeded = await terminateHandler(pid)
            return succeeded ? .alreadyClosed() : .failed()
        }
        if let result = stubbedTerminateRequestResults[pid] {
            return result
        }
        if let boolResult = stubbedTerminateResults[pid] {
            return boolResult ? .alreadyClosed() : .failed()
        }
        if let terminateDefaultRequestResult {
            return terminateDefaultRequestResult
        }
        return terminateDefaultResult ? .alreadyClosed() : .failed()
    }

    /// 指定ウィンドウが現在も生存しているかをスタブ設定に従って返す
    /// - Parameter entry: 確認対象のウィンドウ項目
    /// - Returns: 生存している場合は true
    func isWindowAlive(_ entry: WindowEntry) async -> Bool {
        isWindowAliveCallCount += 1
        if let isWindowAliveHandler {
            return await isWindowAliveHandler(entry)
        }
        if let aliveWindowIDs {
            return aliveWindowIDs.contains(entry.id)
        }
        return true
    }

    /// 指定アプリケーションが現在も稼働中かをスタブ設定に従って返す
    /// - Parameter pid: 確認対象のプロセス ID
    /// - Returns: 稼働中の場合は true
    func isApplicationRunning(pid: Int32) async -> Bool {
        isApplicationRunningCallCount += 1
        if let isApplicationRunningHandler {
            return await isApplicationRunningHandler(pid)
        }
        if let runningApplicationPIDs {
            return runningApplicationPIDs.contains(pid)
        }
        return true
    }

    /// スタブ設定された「視差効果を減らす」設定状態を返す
    /// - Returns: 視差効果を減らす設定が ON の場合は true
    func isReduceMotionEnabled() -> Bool {
        stubbedReduceMotionEnabled
    }

    /// スタブ設定された macOS のステージマネージャ有効状態を返す
    /// - Returns: ステージマネージャが ON の場合は true
    func isSystemStageManagerEnabled() -> Bool {
        stubbedSystemStageManagerEnabled
    }

    /// スタブ設定された OS 最前面通常アプリケーション PID を返す
    /// - Returns: 最前面通常アプリケーション PID（未設定時は nil）
    func currentFrontmostRegularApplicationPID() -> Int32? {
        stubbedFrontmostRegularApplicationPID
    }

    /// スタブ設定された起動時整合補正用の優先最前面ウィンドウ識別子を返す
    /// - Returns: 優先照合するウィンドウ識別子（未設定時は nil）
    func preferredFrontmostWindowIDForAlignment() -> String? {
        stubbedPreferredFrontmostWindowID
    }

    /// テストから個別ウィンドウ破棄のリアルタイム通知を模擬発火する
    /// - Parameters:
    ///   - windowID: 破棄されたウィンドウ ID
    ///   - cgWindowID: 紐付いていた CoreGraphics ウィンドウ ID（任意）
    ///   - pid: 所有プロセスの PID
    func simulateWindowClosed(windowID: String, cgWindowID: UInt32? = nil, pid: Int32) {
        onWindowLifecycleEvent?(.windowClosed(windowID: windowID, cgWindowID: cgWindowID, pid: pid))
    }

    /// テストからアプリケーション終了のリアルタイム通知を模擬発火する
    /// - Parameter pid: 終了したプロセスの PID
    func simulateApplicationTerminated(pid: Int32) {
        onWindowLifecycleEvent?(.applicationTerminated(pid: pid))
    }

    /// テストから最前面アクティブ通常ウィンドウ遷移のリアルタイム通知を模擬発火する
    /// - Parameters:
    ///   - previousCGWindowID: 直前までアクティブだったウィンドウの CoreGraphics ウィンドウ ID（初回時は nil）
    ///   - currentCGWindowID: 新しくアクティブになったウィンドウの CoreGraphics ウィンドウ ID
    func simulateActiveWindowChanged(previousCGWindowID: UInt32? = nil, currentCGWindowID: UInt32) {
        onWindowLifecycleEvent?(
            .activeWindowChanged(
                previousCGWindowID: previousCGWindowID,
                currentCGWindowID: currentCGWindowID
            )
        )
    }

    /// テストから操作スペース切り替え通知を模擬発火する
    func simulateActiveSpaceDidChange() {
        onWindowLifecycleEvent?(.activeSpaceDidChange)
    }
}

/// テスト用のグローバルホットキー監視モック
@MainActor
final class MockHotKeyMonitor: HotKeyMonitoring {
    /// イベント通知クロージャ
    var onEvent: ((HotKeyEvent) -> Void)?
    /// システム無効化・権限剥奪等による監視中断通知クロージャ
    var onMonitoringInterrupted: (() -> Void)?
    /// 現在の監視モード
    var activeMode: HotKeyMonitorMode = .inactive {
        didSet {
            let nextIsActive = activeMode != .inactive
            if isSwitcherActive != nextIsActive {
                isSwitcherActive = nextIsActive
            }
        }
    }
    /// スイッチャー表示中フラグ
    var isSwitcherActive: Bool = false {
        didSet {
            let expectedMode: HotKeyMonitorMode = isSwitcherActive ? (activeMode == .inactive ? .normal : activeMode) : .inactive
            if activeMode != expectedMode {
                activeMode = expectedMode
            }
        }
    }
    /// ショートカット記録中のサスペンド状態
    var isSuspendedForRecording: Bool = false
    /// 通常スイッチャー表示時の一時アクティブ化要求フラグ
    var requiresAppActivationOnPresentation: Bool = false
    /// 更新された通常ショートカット設定履歴
    var updatedShortcuts: [ShortcutPreference] = []
    /// 更新されたランチャーショートカット設定履歴
    var updatedLauncherShortcuts: [LauncherShortcutPreference] = []
    /// 更新されたファイルドラッグ中 Tab 起動設定履歴
    var updatedDragTabSwitcherEnabledHistory: [Bool] = []
    /// 現在のファイルドラッグ中 Tab 起動設定
    var isDragTabSwitcherEnabled: Bool = true
    /// 監視開始の戻り値スタブ
    var startMonitoringResult = true
    /// 監視中フラグ
    var isMonitoring = false

    /// 通常ショートカット設定更新を記録する
    /// - Parameter preference: 更新された設定
    func updateShortcut(_ preference: ShortcutPreference) {
        updatedShortcuts.append(preference)
    }

    /// ランチャーショートカット設定更新を記録する
    /// - Parameter preference: 更新されたランチャー設定
    func updateLauncherShortcut(_ preference: LauncherShortcutPreference) {
        updatedLauncherShortcuts.append(preference)
    }

    /// ファイルドラッグ中の Tab キー単独起動設定更新を記録する
    /// - Parameter enabled: 更新された設定値
    func updateDragTabSwitcherEnabled(_ enabled: Bool) {
        isDragTabSwitcherEnabled = enabled
        updatedDragTabSwitcherEnabledHistory.append(enabled)
    }

    /// 監視開始を記録する
    /// - Returns: スタブ設定された結果
    @discardableResult
    func startMonitoring() -> Bool {
        isMonitoring = startMonitoringResult
        return startMonitoringResult
    }

    /// 監視停止を記録する
    func stopMonitoring() {
        isMonitoring = false
    }

    /// テストから擬似イベントを送信するヘルパー
    /// - Parameter event: 送信するイベント
    func simulateEvent(_ event: HotKeyEvent) {
        onEvent?(event)
    }

    /// テストから監視中断イベント（タップ無効化／権限剥奪）を擬似発火するヘルパー
    func simulateMonitoringInterrupted() {
        isMonitoring = false
        activeMode = .inactive
        onMonitoringInterrupted?()
    }
}

/// テスト用のアクセシビリティ権限サービスモック
@MainActor
final class MockAccessibilityPermissionService: AccessibilityPermissionServicing {
    /// 現在の権限状態スタブ
    var stubbedStatus: AccessibilityPermissionStatus = .granted
    /// requestPermission() の戻り値スタブ（nil の場合は stubbedStatus == .granted）
    var requestPermissionResult: Bool?
    /// requestPermission() 実行時に任意の副作用（許可状態への遷移など）を差し込むフック
    var onRequestPermission: (() -> Void)?
    /// 状態監視のコールバック
    var onChangeCallback: ((AccessibilityPermissionStatus) -> Void)?
    /// currentStatus が呼ばれた回数
    var currentStatusCallCount = 0
    /// requestPermission が呼ばれた回数
    var requestPermissionCallCount = 0
    /// 設定画面を開いた回数
    var openSettingsCallCount = 0
    /// 監視中フラグ
    var isMonitoring = false

    /// 現在の権限状態を返す
    /// - Returns: スタブ設定された権限状態
    func currentStatus() -> AccessibilityPermissionStatus {
        currentStatusCallCount += 1
        return stubbedStatus
    }

    /// アクセシビリティ権限リクエストを記録する
    /// - Returns: 設定されたスタブ結果
    @discardableResult
    func requestPermission() -> Bool {
        requestPermissionCallCount += 1
        onRequestPermission?()
        if let requestPermissionResult {
            return requestPermissionResult
        }
        return stubbedStatus == .granted
    }

    /// 権限監視の開始を記録する
    /// - Parameter onChange: 権限変化時コールバック
    func startMonitoring(onChange: @escaping (AccessibilityPermissionStatus) -> Void) {
        isMonitoring = true
        onChangeCallback = onChange
    }

    /// 権限監視を停止する
    func stopMonitoring() {
        isMonitoring = false
        onChangeCallback = nil
    }

    /// システム設定を開く操作を記録する
    func openAccessibilitySettings() {
        openSettingsCallCount += 1
    }

    /// テストから権限状態の変更を通知するヘルパー
    /// - Parameter newStatus: 新しい権限状態
    func simulateStatusChange(_ newStatus: AccessibilityPermissionStatus) {
        stubbedStatus = newStatus
        onChangeCallback?(newStatus)
    }
}

/// テスト用の設定永続化ストアモック
final class MockPreferencesStore: PreferencesStoring, @unchecked Sendable {
    /// メモリ上に保持している通常ショートカット設定
    var storedShortcut: ShortcutPreference = .default
    /// メモリ上に保持しているランチャーショートカット設定
    var storedLauncherShortcut: LauncherShortcutPreference = .default
    /// メモリ上に保持している通常スイッチャーの表示形式設定
    var storedNormalDisplayStyle: SwitcherDisplayStyle = .default
    /// メモリ上に保持している検索ランチャーの表示形式設定
    var storedLauncherDisplayStyle: LauncherDisplayStyle = .default
    /// メモリ上に保持している通常スイッチャーのステージマネージャ表示位置設定
    var storedNormalStageManagerPosition: StageManagerPosition = .default
    /// メモリ上に保持している検索ランチャーのステージマネージャ表示位置設定
    var storedLauncherStageManagerPosition: StageManagerPosition = .default
    /// メモリ上に保持している通常スイッチャーのアプリグルーピング設定
    var storedGroupNormalSwitcherByApp: Bool = true
    /// メモリ上に保持しているファイルドラッグ中 Tab 起動設定
    var storedDragTabSwitcherEnabled: Bool = true
    /// メモリ上に保持している検索ランチャーのアプリグルーピング設定
    var storedGroupLauncherByApp: Bool = true
    /// メモリ上に保持している通常スイッチャーの「現在の操作スペースのみ表示」設定
    var storedNormalSwitcherCurrentSpaceOnly: Bool = false
    /// メモリ上に保持している検索ランチャーの「現在の操作スペースのみ表示」設定
    var storedLauncherCurrentSpaceOnly: Bool = false
    /// メモリ上に保持しているアプリ表示言語設定
    var storedAppLanguage: AppLanguage = .default
    /// メモリ上に保持しているウィンドウタイトル省略位置設定
    var storedWindowTitleTruncationMode: WindowTitleTruncationMode = .default
    /// メモリ上に保持している通知バッジ表示設定
    var storedShowNotificationBadges: Bool = true
    /// メモリ上に保持しているバージョンアップ自動チェック設定
    var storedAutoCheckForUpdates: Bool = false
    /// メモリ上に保持しているスキップ対象バージョン
    var storedSkippedUpdateVersion: String? = nil
    /// メモリ上に保持しているキャプチャ除外ルール一覧
    var storedCaptureExclusionRules: [CaptureExclusionRule] = []
    /// saveShortcut が呼ばれた回数
    var saveCallCount = 0
    /// saveLauncherShortcut が呼ばれた回数
    var saveLauncherCallCount = 0
    /// saveNormalDisplayStyle が呼ばれた回数
    var saveNormalDisplayStyleCallCount = 0
    /// saveLauncherDisplayStyle が呼ばれた回数
    var saveLauncherDisplayStyleCallCount = 0
    /// saveNormalStageManagerPosition が呼ばれた回数
    var saveNormalStageManagerPositionCallCount = 0
    /// saveLauncherStageManagerPosition が呼ばれた回数
    var saveLauncherStageManagerPositionCallCount = 0
    /// saveGroupNormalSwitcherByApp が呼ばれた回数
    var saveGroupNormalSwitcherByAppCallCount = 0
    /// saveDragTabSwitcherEnabled が呼ばれた回数
    var saveDragTabSwitcherEnabledCallCount = 0
    /// saveGroupLauncherByApp が呼ばれた回数
    var saveGroupLauncherByAppCallCount = 0
    /// saveNormalSwitcherCurrentSpaceOnly が呼ばれた回数
    var saveNormalSwitcherCurrentSpaceOnlyCallCount = 0
    /// saveLauncherCurrentSpaceOnly が呼ばれた回数
    var saveLauncherCurrentSpaceOnlyCallCount = 0
    /// saveAppLanguage が呼ばれた回数
    var saveAppLanguageCallCount = 0
    /// saveWindowTitleTruncationMode が呼ばれた回数
    var saveWindowTitleTruncationModeCallCount = 0
    /// saveShowNotificationBadges が呼ばれた回数
    var saveShowNotificationBadgesCallCount = 0
    /// saveAutoCheckForUpdates が呼ばれた回数
    var saveAutoCheckForUpdatesCallCount = 0
    /// saveSkippedUpdateVersion が呼ばれた回数
    var saveSkippedUpdateVersionCallCount = 0
    /// saveCaptureExclusionRules が呼ばれた回数
    var saveCaptureExclusionRulesCallCount = 0

    /// メモリ上の通常ショートカット設定を読み込む
    /// - Returns: 保持している設定
    func loadShortcut() -> ShortcutPreference {
        storedShortcut
    }

    /// メモリ上の通常ショートカット設定を保存する
    /// - Parameter preference: 保存する設定
    func saveShortcut(_ preference: ShortcutPreference) {
        storedShortcut = preference
        saveCallCount += 1
    }

    /// メモリ上のランチャーショートカット設定を読み込む
    /// - Returns: 保持しているランチャー設定
    func loadLauncherShortcut() -> LauncherShortcutPreference {
        storedLauncherShortcut
    }

    /// メモリ上のランチャーショートカット設定を保存する
    /// - Parameter preference: 保存するランチャー設定
    func saveLauncherShortcut(_ preference: LauncherShortcutPreference) {
        storedLauncherShortcut = preference
        saveLauncherCallCount += 1
    }

    /// メモリ上の通常スイッチャー表示形式を読み込む
    /// - Returns: 保持している表示形式設定
    func loadNormalDisplayStyle() -> SwitcherDisplayStyle {
        storedNormalDisplayStyle
    }

    /// メモリ上の通常スイッチャー表示形式を保存する
    /// - Parameter style: 保存する表示形式設定
    func saveNormalDisplayStyle(_ style: SwitcherDisplayStyle) {
        storedNormalDisplayStyle = style
        saveNormalDisplayStyleCallCount += 1
    }

    /// メモリ上の検索ランチャー表示形式を読み込む
    /// - Returns: 保持している検索ランチャー表示形式設定
    func loadLauncherDisplayStyle() -> LauncherDisplayStyle {
        storedLauncherDisplayStyle
    }

    /// メモリ上の検索ランチャー表示形式を保存する
    /// - Parameter style: 保存する検索ランチャー表示形式設定
    func saveLauncherDisplayStyle(_ style: LauncherDisplayStyle) {
        storedLauncherDisplayStyle = style
        saveLauncherDisplayStyleCallCount += 1
    }

    /// メモリ上の通常スイッチャーのステージマネージャ表示位置を読み込む
    /// - Returns: 保持している配置位置設定
    func loadNormalStageManagerPosition() -> StageManagerPosition {
        storedNormalStageManagerPosition
    }

    /// メモリ上の通常スイッチャーのステージマネージャ表示位置を保存する
    /// - Parameter position: 保存する配置位置設定
    func saveNormalStageManagerPosition(_ position: StageManagerPosition) {
        storedNormalStageManagerPosition = position
        saveNormalStageManagerPositionCallCount += 1
    }

    /// メモリ上の検索ランチャーのステージマネージャ表示位置を読み込む
    /// - Returns: 保持している配置位置設定
    func loadLauncherStageManagerPosition() -> StageManagerPosition {
        storedLauncherStageManagerPosition
    }

    /// メモリ上の検索ランチャーのステージマネージャ表示位置を保存する
    /// - Parameter position: 保存する配置位置設定
    func saveLauncherStageManagerPosition(_ position: StageManagerPosition) {
        storedLauncherStageManagerPosition = position
        saveLauncherStageManagerPositionCallCount += 1
    }

    /// メモリ上の通常スイッチャーのアプリグルーピング設定を読み込む
    /// - Returns: 保持している設定値
    func loadGroupNormalSwitcherByApp() -> Bool {
        storedGroupNormalSwitcherByApp
    }

    /// メモリ上の通常スイッチャーのアプリグルーピング設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveGroupNormalSwitcherByApp(_ enabled: Bool) {
        storedGroupNormalSwitcherByApp = enabled
        saveGroupNormalSwitcherByAppCallCount += 1
    }

    /// メモリ上のファイルドラッグ中 Tab 起動設定を読み込む
    /// - Returns: 保持している設定値
    func loadDragTabSwitcherEnabled() -> Bool {
        storedDragTabSwitcherEnabled
    }

    /// メモリ上のファイルドラッグ中 Tab 起動設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveDragTabSwitcherEnabled(_ enabled: Bool) {
        storedDragTabSwitcherEnabled = enabled
        saveDragTabSwitcherEnabledCallCount += 1
    }

    /// メモリ上の検索ランチャーのアプリグルーピング設定を読み込む
    /// - Returns: 保持している設定値
    func loadGroupLauncherByApp() -> Bool {
        storedGroupLauncherByApp
    }

    /// メモリ上の検索ランチャーのアプリグルーピング設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveGroupLauncherByApp(_ enabled: Bool) {
        storedGroupLauncherByApp = enabled
        saveGroupLauncherByAppCallCount += 1
    }

    /// メモリ上の通常スイッチャーの「現在の操作スペースのみ表示」設定を読み込む
    /// - Returns: 保持している設定値
    func loadNormalSwitcherCurrentSpaceOnly() -> Bool {
        storedNormalSwitcherCurrentSpaceOnly
    }

    /// メモリ上の通常スイッチャーの「現在の操作スペースのみ表示」設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveNormalSwitcherCurrentSpaceOnly(_ enabled: Bool) {
        storedNormalSwitcherCurrentSpaceOnly = enabled
        saveNormalSwitcherCurrentSpaceOnlyCallCount += 1
    }

    /// メモリ上の検索ランチャーの「現在の操作スペースのみ表示」設定を読み込む
    /// - Returns: 保持している設定値
    func loadLauncherCurrentSpaceOnly() -> Bool {
        storedLauncherCurrentSpaceOnly
    }

    /// メモリ上の検索ランチャーの「現在の操作スペースのみ表示」設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveLauncherCurrentSpaceOnly(_ enabled: Bool) {
        storedLauncherCurrentSpaceOnly = enabled
        saveLauncherCurrentSpaceOnlyCallCount += 1
    }

    /// メモリ上のアプリ表示言語設定を読み込む
    /// - Returns: 保持している言語設定
    func loadAppLanguage() -> AppLanguage {
        storedAppLanguage
    }

    /// メモリ上のアプリ表示言語設定を保存する
    /// - Parameter language: 保存する言語設定
    func saveAppLanguage(_ language: AppLanguage) {
        storedAppLanguage = language
        saveAppLanguageCallCount += 1
    }

    /// メモリ上のウィンドウタイトル省略位置設定を読み込む
    /// - Returns: 保持している省略位置設定
    func loadWindowTitleTruncationMode() -> WindowTitleTruncationMode {
        storedWindowTitleTruncationMode
    }

    /// メモリ上のウィンドウタイトル省略位置設定を保存する
    /// - Parameter mode: 保存する省略位置設定
    func saveWindowTitleTruncationMode(_ mode: WindowTitleTruncationMode) {
        storedWindowTitleTruncationMode = mode
        saveWindowTitleTruncationModeCallCount += 1
    }

    /// メモリ上の通知バッジ表示設定を読み込む
    /// - Returns: 保持している設定値
    func loadShowNotificationBadges() -> Bool {
        storedShowNotificationBadges
    }

    /// メモリ上の通知バッジ表示設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveShowNotificationBadges(_ enabled: Bool) {
        storedShowNotificationBadges = enabled
        saveShowNotificationBadgesCallCount += 1
    }

    /// メモリ上のバージョンアップ自動チェック設定を読み込む
    /// - Returns: 保持している設定値
    func loadAutoCheckForUpdates() -> Bool {
        storedAutoCheckForUpdates
    }

    /// メモリ上のバージョンアップ自動チェック設定を保存する
    /// - Parameter enabled: 保存する設定値
    func saveAutoCheckForUpdates(_ enabled: Bool) {
        storedAutoCheckForUpdates = enabled
        saveAutoCheckForUpdatesCallCount += 1
    }

    /// メモリ上のスキップ対象バージョンを読み込む
    /// - Returns: 保持しているバージョン文字列
    func loadSkippedUpdateVersion() -> String? {
        storedSkippedUpdateVersion
    }

    /// メモリ上のスキップ対象バージョンを保存する
    /// - Parameter version: 保存するバージョン文字列
    func saveSkippedUpdateVersion(_ version: String?) {
        let trimmed = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        storedSkippedUpdateVersion = trimmed.isEmpty ? nil : trimmed
        saveSkippedUpdateVersionCallCount += 1
    }

    /// メモリ上のキャプチャ除外ルール一覧を読み込む
    /// - Returns: 保持しているキャプチャ除外ルール一覧
    func loadCaptureExclusionRules() -> [CaptureExclusionRule] {
        storedCaptureExclusionRules
    }

    /// メモリ上のキャプチャ除外ルール一覧を保存する
    /// - Parameter rules: 保存するキャプチャ除外ルール一覧
    func saveCaptureExclusionRules(_ rules: [CaptureExclusionRule]) {
        storedCaptureExclusionRules = rules
        saveCaptureExclusionRulesCallCount += 1
    }
}

/// テスト用のアプリ通知バッジ取得サービスモック
final class MockAppNotificationBadgeProvider: AppNotificationBadgeProviding, @unchecked Sendable {
    /// 返却する通知バッジスナップショットスタブ
    var stubbedSnapshot: AppNotificationBadgeSnapshot = .empty
    /// fetchBadgeSnapshot のカスタム非同期ハンドラ（設定時は stubbedSnapshot より優先）
    var fetchHandler: (() async -> AppNotificationBadgeSnapshot)?
    /// fetchBadgeSnapshot が呼ばれた回数
    private(set) var fetchCallCount = 0

    /// スタブ設定またはハンドラに従って通知バッジスナップショットを返す
    /// - Returns: 通知バッジスナップショット
    func fetchBadgeSnapshot() async -> AppNotificationBadgeSnapshot {
        fetchCallCount += 1
        if let fetchHandler {
            return await fetchHandler()
        }
        return stubbedSnapshot
    }
}

/// テスト用の画面収録権限サービスモック
@MainActor
final class MockScreenRecordingPermissionService: ScreenRecordingPermissionServicing {
    /// 返却する画面収録権限状態スタブ
    var stubbedStatus: ScreenRecordingPermissionStatus = .granted
    /// requestPermission() の戻り値スタブ（nil の場合は stubbedStatus == .granted）
    var requestPermissionResult: Bool?
    /// requestPermission() 実行時に任意の副作用を差し込むフック
    var onRequestPermission: (() -> Void)?
    /// recheckStatus() 実行時に任意の副作用を差し込むフック
    var onRecheckStatus: (() -> Void)?
    /// currentStatus が呼ばれた回数
    var currentStatusCallCount = 0
    /// recheckStatus が呼ばれた回数
    var recheckStatusCallCount = 0
    /// requestPermission が呼ばれた回数
    var requestPermissionCallCount = 0
    /// openSystemSettings が呼ばれた回数
    var openSystemSettingsCallCount = 0
    /// markAccessRevoked が呼ばれた回数
    var markAccessRevokedCallCount = 0

    /// 現在の画面収録権限状態を返す
    /// - Returns: スタブ設定された画面収録権限状態
    func currentStatus() -> ScreenRecordingPermissionStatus {
        currentStatusCallCount += 1
        return stubbedStatus
    }

    /// 明示的な再確認として画面収録権限状態を返す
    /// - Returns: スタブ設定された画面収録権限状態
    func recheckStatus() -> ScreenRecordingPermissionStatus {
        recheckStatusCallCount += 1
        onRecheckStatus?()
        return stubbedStatus
    }

    /// 画面収録権限リクエストを記録する
    /// - Returns: 設定されたスタブ結果
    @discardableResult
    func requestPermission() -> Bool {
        requestPermissionCallCount += 1
        onRequestPermission?()
        if let requestPermissionResult {
            return requestPermissionResult
        }
        return stubbedStatus == .granted
    }

    /// システム設定遷移要求を記録する
    func openSystemSettings() {
        openSystemSettingsCallCount += 1
    }

    /// セッション内の画面収録権限失効を記録し、以降のステータスを未許可へ切り替える
    func markAccessRevoked() {
        markAccessRevokedCallCount += 1
        stubbedStatus = .denied
    }
}

/// テスト用のウィンドウキャプチャサービスモック
@MainActor
final class MockWindowCaptureService: WindowCaptureServicing {
    /// メモリキャッシュとして返却するサムネイルマップ
    var cachedThumbnails: [UInt32: NSImage] = [:]
    /// 非同期取得時に返却・差し込みを行うスタブサムネイルマップ
    var stubbedAsyncThumbnails: [UInt32: NSImage] = [:]
    /// captureThumbnails の非同期挙動を差し込む任意フック
    var captureHandler: (([UInt32], @escaping @MainActor (UInt32, NSImage) -> Void) async -> Void)?
    /// captureThumbnails（試行完了通知付き）の非同期挙動を差し込む任意フック（優先適用）
    var captureWithAttemptHandler: (
        (
            [UInt32],
            @escaping @MainActor (UInt32, NSImage) -> Void,
            (@MainActor (UInt32) -> Void)?
        ) async -> Void
    )?
    /// captureThumbnails（部分見切れ検知通知を含む全コールバック付き）の非同期挙動を差し込む任意フック（最優先適用）
    var captureWithPartialClipHandler: (
        (
            [UInt32],
            Bool,
            @escaping @MainActor (UInt32, NSImage) -> Void,
            (@MainActor (UInt32) -> Void)?,
            (@MainActor (UInt32) -> Void)?
        ) async -> Void
    )?
    /// captureThumbnails が呼ばれた際の引数履歴
    var capturedRequestWindowIDs: [[UInt32]] = []
    /// captureThumbnails が呼ばれた際の `maxPixelSize` 履歴
    var capturedRequestMaxPixelSizes: [CGSize] = []
    /// captureThumbnails が呼ばれた際の `onScreenOnly` フラグ履歴
    var capturedRequestOnScreenOnlyFlags: [Bool] = []
    /// invalidateThumbnail が呼ばれたウィンドウ ID 履歴
    var invalidatedWindowIDs: [UInt32] = []
    /// pruneCache(keeping:) が呼ばれた際の保持対象ウィンドウ ID 集合履歴
    var prunedKeepingWindowIDsHistory: [Set<UInt32>] = []
    /// cachedThumbnail(for:) が呼ばれたウィンドウ ID の呼び出し順履歴
    var cachedThumbnailLookupOrder: [UInt32] = []
    /// clearCache が呼ばれた回数
    var clearCacheCallCount = 0
    /// resetPermissionDeniedState が呼ばれた回数
    var resetPermissionDeniedStateCallCount = 0
    /// updateExclusionRules が呼ばれた際のルール履歴
    var updatedExclusionRulesHistory: [[CaptureExclusionRule]] = []
    /// 現在設定されているキャプチャ除外ルール一覧
    var currentExclusionRules: [CaptureExclusionRule] = []

    /// キャッシュ済みサムネイルを返す
    /// - Parameter cgWindowID: CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュにあれば画像、なければ nil
    func cachedThumbnail(for cgWindowID: UInt32) -> NSImage? {
        cachedThumbnailLookupOrder.append(cgWindowID)
        return cachedThumbnails[cgWindowID]
    }

    /// 指定ウィンドウのサムネイルがキャッシュ済みかを副作用なしで確認する
    /// - Parameter cgWindowID: CoreGraphics ウィンドウ ID
    /// - Returns: キャッシュに保持されていれば true
    func hasCachedThumbnail(for cgWindowID: UInt32) -> Bool {
        cachedThumbnails[cgWindowID] != nil
    }

    /// 非同期キャプチャ取得を実行し、完了ごとにコールバックとキャッシュ更新を行う
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象のウィンドウ ID 配列
    ///   - maxPixelSize: 上限ピクセルサイズ
    ///   - onCaptured: 取得完了コールバック
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onCaptured: onCaptured,
            onAttemptFinished: nil
        )
    }

    /// 非同期キャプチャ取得を実行し、成功時と各ウィンドウの試行完了時にコールバック通知およびキャッシュ更新を行う
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象のウィンドウ ID 配列
    ///   - maxPixelSize: 上限ピクセルサイズ
    ///   - onCaptured: 取得成功コールバック
    ///   - onAttemptFinished: 各ウィンドウの試行完了コールバック
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onScreenOnly: false,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished
        )
    }

    /// 非同期キャプチャ取得を実行し、現在画面表示中限定フラグ履歴を記録したうえでコールバック通知・キャッシュ更新を行う
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象のウィンドウ ID 配列
    ///   - maxPixelSize: 上限ピクセルサイズ
    ///   - onScreenOnly: 画面表示中ウィンドウのみに限定する場合は true
    ///   - onCaptured: 取得成功コールバック
    ///   - onAttemptFinished: 各ウィンドウの試行完了コールバック
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?
    ) async {
        await captureThumbnails(
            for: cgWindowIDs,
            maxPixelSize: maxPixelSize,
            onScreenOnly: onScreenOnly,
            onCaptured: onCaptured,
            onAttemptFinished: onAttemptFinished,
            onPartialClipDetected: nil
        )
    }

    /// 非同期キャプチャ取得を実行し、全コールバック（部分見切れ検知含む）と履歴記録・キャッシュ更新を行う
    /// - Parameters:
    ///   - cgWindowIDs: 取得対象のウィンドウ ID 配列
    ///   - maxPixelSize: 上限ピクセルサイズ
    ///   - onScreenOnly: 画面表示中ウィンドウのみに限定する場合は true
    ///   - onCaptured: 取得成功コールバック
    ///   - onAttemptFinished: 各ウィンドウの試行完了コールバック
    ///   - onPartialClipDetected: 画面表示中ウィンドウで部分見切れを検知した際のコールバック
    func captureThumbnails(
        for cgWindowIDs: [UInt32],
        maxPixelSize: CGSize,
        onScreenOnly: Bool,
        onCaptured: @escaping @MainActor (UInt32, NSImage) -> Void,
        onAttemptFinished: (@MainActor (UInt32) -> Void)?,
        onPartialClipDetected: (@MainActor (UInt32) -> Void)?
    ) async {
        capturedRequestWindowIDs.append(cgWindowIDs)
        capturedRequestMaxPixelSizes.append(maxPixelSize)
        capturedRequestOnScreenOnlyFlags.append(onScreenOnly)
        if let captureWithPartialClipHandler {
            await captureWithPartialClipHandler(
                cgWindowIDs,
                onScreenOnly,
                { [weak self] windowID, image in
                    guard let self else { return }
                    self.cachedThumbnails[windowID] = image
                    onCaptured(windowID, image)
                },
                onAttemptFinished,
                onPartialClipDetected
            )
            return
        }
        if let captureWithAttemptHandler {
            await captureWithAttemptHandler(
                cgWindowIDs,
                { [weak self] windowID, image in
                    guard let self else { return }
                    self.cachedThumbnails[windowID] = image
                    onCaptured(windowID, image)
                },
                onAttemptFinished
            )
            return
        }
        if let captureHandler {
            var notifiedWindowIDs: Set<UInt32> = []
            await captureHandler(cgWindowIDs) { [weak self] windowID, image in
                guard let self else { return }
                self.cachedThumbnails[windowID] = image
                onCaptured(windowID, image)
                if notifiedWindowIDs.insert(windowID).inserted {
                    onAttemptFinished?(windowID)
                }
            }
            guard !Task.isCancelled else { return }
            for windowID in cgWindowIDs where notifiedWindowIDs.insert(windowID).inserted {
                onAttemptFinished?(windowID)
            }
            return
        }
        for windowID in cgWindowIDs {
            if Task.isCancelled { break }
            if let image = stubbedAsyncThumbnails[windowID] {
                cachedThumbnails[windowID] = image
                onCaptured(windowID, image)
            }
            onAttemptFinished?(windowID)
        }
    }

    /// 指定ウィンドウのキャッシュを削除する
    /// - Parameter cgWindowID: 削除対象のウィンドウ ID
    func invalidateThumbnail(for cgWindowID: UInt32) {
        invalidatedWindowIDs.append(cgWindowID)
        cachedThumbnails.removeValue(forKey: cgWindowID)
    }

    /// 現在生存しているウィンドウ ID 集合に含まれないキャッシュを破棄する
    /// - Parameter activeCGWindowIDs: 保持を継続するウィンドウ ID 集合
    func pruneCache(keeping activeCGWindowIDs: Set<UInt32>) {
        prunedKeepingWindowIDsHistory.append(activeCGWindowIDs)
        for key in Array(cachedThumbnails.keys) where !activeCGWindowIDs.contains(key) {
            cachedThumbnails.removeValue(forKey: key)
        }
    }

    /// 全キャッシュを破棄する
    func clearCache() {
        clearCacheCallCount += 1
        cachedThumbnails.removeAll()
    }

    /// キャプチャ除外ルール更新を記録する
    /// - Parameter rules: 適用するキャプチャ除外ルール一覧
    func updateExclusionRules(_ rules: [CaptureExclusionRule]) {
        currentExclusionRules = rules
        updatedExclusionRulesHistory.append(rules)
    }

    /// 画面収録権限の拒否状態リセットを記録する
    func resetPermissionDeniedState() {
        resetPermissionDeniedStateCallCount += 1
    }
}

/// テスト用のログイン時自動起動サービスモック
@MainActor
final class MockLaunchAtLoginService: LaunchAtLoginServicing {
    /// 自動起動状態スタブ
    var isEnabled: Bool = false
    /// setEnabled 時にスローするエラー（設定された場合）
    var errorToThrow: Error?

    /// 自動起動の有効・無効を切り替える
    /// - Parameter enabled: 有効にする場合は true
    func setEnabled(_ enabled: Bool) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        isEnabled = enabled
    }
}

/// テスト用のアイコンプロバイダモック
@MainActor
final class MockIconProvider: IconProviding {
    /// PID ごとに返却するアイコンマップ
    var stubbedIcons: [Int32: NSImage] = [:]
    /// アプリ URL ごとに返却するアイコンマップ
    var stubbedAppIcons: [URL: NSImage] = [:]

    /// PID に対応するスタブアイコンを返す
    /// - Parameter pid: プロセス ID
    /// - Returns: 設定されていれば画像、なければ nil
    func icon(for pid: Int32) -> NSImage? {
        stubbedIcons[pid]
    }

    /// アプリバンドル URL に対応するスタブアイコンを返す
    /// - Parameter url: アプリケーションバンドルの URL
    /// - Returns: 設定されていれば画像、なければ nil
    func icon(forAppURL url: URL) -> NSImage? {
        stubbedAppIcons[url.standardizedFileURL]
    }
}

/// テスト用のインストール済みアプリ取得・起動サービスモック
@MainActor
final class MockInstalledAppService: InstalledAppServicing {
    /// キャッシュ済みとして返却する起動可能アプリ配列
    var stubbedApps: [LaunchableApp] = []
    /// refreshInstalledApps 実行時に返すアプリ配列（nil の場合は stubbedApps を返す）
    var refreshedApps: [LaunchableApp]?
    /// 非同期リフレッシュの待機や差し込みを行う任意のフック
    var refreshHandler: (() async -> [LaunchableApp])?
    /// refreshInstalledApps が呼ばれた回数
    var refreshCallCount = 0
    /// launchApplication で起動が要求されたアプリ履歴
    var launchedApps: [LaunchableApp] = []

    /// スタブ設定されたキャッシュ済みアプリ一覧を返す
    /// - Returns: 起動可能アプリの配列
    func cachedInstalledApps() -> [LaunchableApp] {
        stubbedApps
    }

    /// 非同期リフレッシュを実行し、更新後のアプリ一覧をキャッシュおよび返却する
    /// - Returns: 更新後の起動可能アプリ配列
    @discardableResult
    func refreshInstalledApps() async -> [LaunchableApp] {
        refreshCallCount += 1
        let next: [LaunchableApp]
        if let refreshHandler {
            next = await refreshHandler()
        } else {
            next = refreshedApps ?? stubbedApps
        }
        stubbedApps = next
        return next
    }

    /// アプリケーション起動要求を記録する
    /// - Parameter app: 起動対象のアプリケーション情報
    func launchApplication(_ app: LaunchableApp) {
        launchedApps.append(app)
    }
}

/// テスト用の標準ウィンドウ最前面表示プレゼンターモック
@MainActor
final class MockWindowFrontPresenter: WindowFrontPresenting {
    /// presentFrontmost に渡されたウィンドウの履歴
    var presentedWindows: [NSWindow] = []

    /// 指定ウィンドウを最前面表示対象として記録する
    /// - Parameter window: 表示対象の NSWindow
    func presentFrontmost(_ window: NSWindow) {
        presentedWindows.append(window)
    }
}

/// テスト用のアプリアップデートサービスモック
final class MockAppUpdateService: AppUpdateServicing, @unchecked Sendable {
    /// fetchLatestStableRelease の返却結果スタブ
    var stubbedReleaseResult: Result<AppReleaseInfo, Error> = .failure(AppUpdateError.noStableRelease)
    /// fetchLatestStableRelease のカスタム非同期ハンドラ
    var fetchHandler: (() async throws -> AppReleaseInfo)?
    /// evaluateInstallEligibility の返却スタブ
    var stubbedEligibility: UpdateInstallEligibility = .eligible
    /// downloadVerifyAndScheduleInstall のカスタム非同期ハンドラ
    var installHandler: ((AppReleaseInfo, @escaping @Sendable (UpdateProgressPhase) -> Void) async throws -> Void)?
    /// fetchLatestStableRelease が呼ばれた回数
    var fetchCallCount = 0
    /// downloadVerifyAndScheduleInstall が呼ばれた回数
    var installCallCount = 0
    /// openReleasePage で開かれた URL 履歴
    var openedURLs: [URL] = []

    /// スタブまたはハンドラに従って最新安定版リリース情報を返す
    /// - Returns: スタブ設定されたリリース情報
    func fetchLatestStableRelease() async throws -> AppReleaseInfo {
        fetchCallCount += 1
        if let fetchHandler {
            return try await fetchHandler()
        }
        return try stubbedReleaseResult.get()
    }

    /// スタブ設定された差し替え可否を返す
    /// - Parameters:
    ///   - appIdentity: 実行中アプリ識別情報
    ///   - versionInfo: 実行中アプリバージョン情報
    /// - Returns: スタブ設定された差し替え可否
    func evaluateInstallEligibility(
        appIdentity: AppIdentity,
        versionInfo: AppVersionInfo
    ) -> UpdateInstallEligibility {
        stubbedEligibility
    }

    /// アップデート実行要求を記録し、ハンドラまたは進捗シミュレーションを実行する
    /// - Parameters:
    ///   - release: 適用対象リリース
    ///   - appIdentity: 実行中アプリ識別情報
    ///   - versionInfo: 実行中アプリバージョン情報
    ///   - onProgress: 進捗通知コールバック
    func downloadVerifyAndScheduleInstall(
        release: AppReleaseInfo,
        appIdentity: AppIdentity,
        versionInfo: AppVersionInfo,
        onProgress: @escaping @Sendable (UpdateProgressPhase) -> Void
    ) async throws {
        installCallCount += 1
        if let installHandler {
            try await installHandler(release, onProgress)
            return
        }
        onProgress(.downloading(fractionCompleted: 0.5))
        onProgress(.extracting)
        onProgress(.verifying)
        onProgress(.installing)
    }

    /// ブラウザ誘導先 URL を記録する
    /// - Parameter url: 開く対象 URL
    func openReleasePage(url: URL) {
        openedURLs.append(url)
    }
}

/// 非同期テストで並列実行時の MainActor 混雑を吸収しながら条件成立を待機するための共通ヘルパー
enum AsyncTestWaiter {
    /// 指定条件が成立するまで、最小確認回数と上限時間付きで短間隔ポーリング待機する
    /// - Parameters:
    ///   - timeout: 最大待機時間（既定値は 25 秒）
    ///   - minimumAttempts: タイムアウト判定前に必ず確保する最小確認回数（既定値は 30 回）
    ///   - interval: ポーリング間隔（既定値は 15 ミリ秒）
    ///   - condition: 成立を確認する判定クロージャ
    @MainActor
    static func waitUntil(
        timeout: Duration = .seconds(25),
        minimumAttempts: Int = 30,
        interval: Duration = .milliseconds(15),
        condition: @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        var attempts = 0
        // 並列実行時に MainActor が一時混雑しても、最低限の切り替え機会を確保してからタイムアウト判定する
        while !condition() && (attempts < minimumAttempts || ContinuousClock.now < deadline) {
            attempts += 1
            try? await Task.sleep(for: interval)
        }
    }
}
