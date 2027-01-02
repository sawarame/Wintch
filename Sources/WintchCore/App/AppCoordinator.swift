import AppKit
import Observation
import OSLog
import SwiftUI

/// アプリケーション全体の依存関係、権限監視、メニューバー、各種ウィンドウ表示を統括するコーディネーター
@MainActor
@Observable
public final class AppCoordinator {
    /// 診断ログ出力用ロガー
    private static let logger = Logger(subsystem: "dev.wintch.Wintch", category: "AppCoordinator")

    /// 現在のアクセシビリティ権限状態
    public private(set) var permissionStatus: AccessibilityPermissionStatus

    /// 権限未許可時の誘導画面を表示すべきかどうか
    public var isPermissionGuidePresented: Bool = false

    /// 更新確認ダイアログを表示中かどうか
    public private(set) var isUpdatePromptPresented: Bool = false

    /// 実行中アプリケーションの表示名・識別情報
    public let appIdentity: AppIdentity

    /// 実行中アプリケーションのバージョン情報
    public let versionInfo: AppVersionInfo

    /// スイッチャーパネルの状態管理 ViewModel
    public let switcherViewModel: SwitcherViewModel

    /// 設定画面の状態管理 ViewModel
    public let settingsViewModel: SettingsViewModel

    /// 権限誘導画面の状態管理 ViewModel
    public let permissionGuideViewModel: PermissionGuideViewModel

    /// 更新確認ダイアログの状態管理 ViewModel
    public let updateViewModel: UpdateViewModel

    /// 現在の通常スイッチャー表示形式
    public var normalDisplayStyle: SwitcherDisplayStyle {
        settingsViewModel.normalDisplayStyle
    }

    /// 現在の検索ランチャー表示形式
    public var launcherDisplayStyle: LauncherDisplayStyle {
        settingsViewModel.launcherDisplayStyle
    }

    /// 現在の通常スイッチャーのステージマネージャ表示位置設定
    public var normalStageManagerPosition: StageManagerPosition {
        settingsViewModel.normalStageManagerPosition
    }

    /// 現在の検索ランチャーのステージマネージャ表示位置設定
    public var launcherStageManagerPosition: StageManagerPosition {
        settingsViewModel.launcherStageManagerPosition
    }

    /// 現在の通常スイッチャーのアプリグルーピング設定
    public var isNormalSwitcherGroupedByApp: Bool {
        settingsViewModel.isNormalSwitcherGroupedByApp
    }

    /// 現在の検索ランチャーのアプリグルーピング設定
    public var isLauncherGroupedByApp: Bool {
        settingsViewModel.isLauncherGroupedByApp
    }

    /// 現在の通常スイッチャーの「現在の操作スペースのみ表示」設定
    public var isNormalSwitcherCurrentSpaceOnly: Bool {
        settingsViewModel.isNormalSwitcherCurrentSpaceOnly
    }

    /// 現在の検索ランチャーの「現在の操作スペースのみ表示」設定
    public var isLauncherCurrentSpaceOnly: Bool {
        settingsViewModel.isLauncherCurrentSpaceOnly
    }

    /// 現在のウィンドウタイトル省略位置設定
    public var windowTitleTruncationMode: WindowTitleTruncationMode {
        settingsViewModel.windowTitleTruncationMode
    }

    /// 現在の通知バッジ表示設定
    public var isShowNotificationBadgesEnabled: Bool {
        settingsViewModel.isShowNotificationBadgesEnabled
    }

    /// 現在のキャプチャ除外ルール一覧
    public var captureExclusionRules: [CaptureExclusionRule] {
        settingsViewModel.captureExclusionRules
    }

    /// 現在のアプリ表示言語設定
    public var appLanguage: AppLanguage {
        settingsViewModel.appLanguage
    }

    /// 現在の UI 描画に適用されている解決済み言語
    public var resolvedLanguage: ResolvedAppLanguage {
        settingsViewModel.resolvedLanguage
    }

    /// 現在の解決済み言語に対応するローカライズ文言テーブル
    public var strings: AppStrings {
        settingsViewModel.strings
    }

    /// ウィンドウ情報サービス
    private let windowService: any WindowServicing
    /// グローバルホットキー監視サービス
    private let hotKeyMonitor: any HotKeyMonitoring
    /// アクセシビリティ権限サービス
    private let permissionService: any AccessibilityPermissionServicing
    /// 設定ストア
    private let preferencesStore: any PreferencesStoring
    /// ログイン時自動起動サービス
    private let launchAtLoginService: any LaunchAtLoginServicing
    /// アプリアイコン取得サービス
    private let iconProvider: any IconProviding
    /// インストール済みアプリ取得・起動サービス
    private let installedAppService: any InstalledAppServicing
    /// 画面収録権限確認・遷移サービス
    private let screenRecordingPermissionService: any ScreenRecordingPermissionServicing
    /// ウィンドウサムネイルキャプチャサービス
    private let windowCaptureService: any WindowCaptureServicing
    /// アプリ通知バッジ取得サービス
    private let notificationBadgeProvider: any AppNotificationBadgeProviding
    /// 標準ウィンドウ最前面表示プレゼンター
    private let windowFrontPresenter: any WindowFrontPresenting
    /// アップデート確認・適用サービス
    private let updateService: any AppUpdateServicing

    /// フローティングスイッチャーパネル（遅延生成）
    private var switcherPanel: SwitcherPanel?
    /// 設定画面ウィンドウ（遅延生成）
    private var settingsWindow: NSWindow?
    /// 権限誘導画面ウィンドウ（遅延生成）
    private var permissionWindow: NSWindow?
    /// 更新確認ダイアログウィンドウ（遅延生成）
    private var updateWindow: NSWindow?
    /// 権限誘導画面の表示中に保留された自動チェック検出アップデート情報
    private var pendingAutomaticUpdate: (release: AppReleaseInfo, currentVersion: SemanticVersion)?
    /// 起動時自動アップデート確認タスク
    private var automaticUpdateCheckTask: Task<Void, Never>?
    /// 権限許可直後の WindowServer 反映遅延で CGEventTap 起動が一時失敗した際の有限バックオフ再試行タスク
    private var monitoringStartRetryTask: Task<Void, Never>?
    /// 監視開始失敗時のバックオフ再試行遅延リスト（テスト時に短縮差し替え可能）
    private let monitoringStartRetryDelays: [Duration]
    /// 起動時自動アップデート確認タスクが実行中かどうか（テストでの確定完了待機用）
    internal var isAutomaticUpdateCheckRunning: Bool {
        automaticUpdateCheckTask != nil
    }
    /// 開始済みフラグ
    private var isStarted = false

    /// 標準の本番サービス一式でコーディネーターを初期化する
    public convenience init() {
        let screenRecordingPermissionService = ScreenRecordingPermissionService()
        self.init(
            windowService: WindowService(),
            hotKeyMonitor: HotKeyMonitorService(),
            permissionService: AccessibilityPermissionService(),
            preferencesStore: PreferencesStore(),
            launchAtLoginService: LaunchAtLoginService(),
            iconProvider: IconProviderService(),
            installedAppService: InstalledAppService(),
            screenRecordingPermissionService: screenRecordingPermissionService,
            windowCaptureService: WindowCaptureService(
                screenRecordingPermissionService: screenRecordingPermissionService
            ),
            notificationBadgeProvider: AppNotificationBadgeService()
        )
    }

    /// テストやカスタマイズ用に依存サービスを注入してコーディネーターを初期化する
    /// - Parameters:
    ///   - windowService: ウィンドウ情報サービス
    ///   - hotKeyMonitor: ホットキー監視サービス
    ///   - permissionService: 権限監視サービス
    ///   - preferencesStore: 設定ストア
    ///   - launchAtLoginService: ログイン時自動起動サービス
    ///   - iconProvider: アイコン取得サービス
    ///   - installedAppService: インストール済みアプリ取得・起動サービス
    ///   - screenRecordingPermissionService: 画面収録権限サービス
    ///   - windowCaptureService: ウィンドウキャプチャサービス
    ///   - notificationBadgeProvider: アプリ通知バッジ取得サービス
    ///   - windowFrontPresenter: 標準ウィンドウ最前面表示プレゼンター
    ///   - updateService: アップデート確認・適用サービス
    ///   - appIdentity: アプリ識別情報（既定値はメインバンドルから取得）
    ///   - versionInfo: アプリバージョン情報（既定値はメインバンドルから取得）
    ///   - preferredLanguagesProvider: システム優先言語配列の提供クロージャ（既定値は `Locale.preferredLanguages`）
    ///   - monitoringStartRetryDelays: 監視開始失敗時のバックオフ再試行遅延リスト
    ///   - normalPanelPresentationDelay: 通常スイッチャー起動後にパネルの実表示を開始するまでの遅延時間（既定値は 120ms）
    public init(
        windowService: any WindowServicing,
        hotKeyMonitor: any HotKeyMonitoring,
        permissionService: any AccessibilityPermissionServicing,
        preferencesStore: any PreferencesStoring,
        launchAtLoginService: any LaunchAtLoginServicing,
        iconProvider: any IconProviding,
        installedAppService: any InstalledAppServicing = InstalledAppService(),
        screenRecordingPermissionService: any ScreenRecordingPermissionServicing = ScreenRecordingPermissionService(),
        windowCaptureService: any WindowCaptureServicing = WindowCaptureService(),
        notificationBadgeProvider: any AppNotificationBadgeProviding = AppNotificationBadgeService(),
        windowFrontPresenter: any WindowFrontPresenting = WindowFrontPresenter(),
        updateService: any AppUpdateServicing = AppUpdateService(),
        appIdentity: AppIdentity = .current,
        versionInfo: AppVersionInfo = .current,
        preferredLanguagesProvider: @escaping @Sendable () -> [String] = { Locale.preferredLanguages },
        monitoringStartRetryDelays: [Duration] = [
            .milliseconds(150),
            .milliseconds(300),
            .milliseconds(500),
            .milliseconds(1_000),
            .milliseconds(1_500),
        ],
        normalPanelPresentationDelay: Duration = SwitcherViewModel.defaultNormalPanelPresentationDelay
    ) {
        self.appIdentity = appIdentity
        self.versionInfo = versionInfo
        self.monitoringStartRetryDelays = monitoringStartRetryDelays
        self.windowService = windowService
        self.hotKeyMonitor = hotKeyMonitor
        self.permissionService = permissionService
        self.preferencesStore = preferencesStore
        self.launchAtLoginService = launchAtLoginService
        self.iconProvider = iconProvider
        self.installedAppService = installedAppService
        self.screenRecordingPermissionService = screenRecordingPermissionService
        self.windowCaptureService = windowCaptureService
        self.notificationBadgeProvider = notificationBadgeProvider
        self.windowFrontPresenter = windowFrontPresenter
        self.updateService = updateService
        self.permissionStatus = permissionService.currentStatus()

        let initialDisplayStyle = preferencesStore.loadNormalDisplayStyle()
        let initialLauncherDisplayStyle = preferencesStore.loadLauncherDisplayStyle()
        let initialNormalStageManagerPosition = preferencesStore.loadNormalStageManagerPosition()
        let initialLauncherStageManagerPosition = preferencesStore.loadLauncherStageManagerPosition()
        let initialNormalGrouping = preferencesStore.loadGroupNormalSwitcherByApp()
        let initialLauncherGrouping = preferencesStore.loadGroupLauncherByApp()
        let initialNormalCurrentSpaceOnly = preferencesStore.loadNormalSwitcherCurrentSpaceOnly()
        let initialLauncherCurrentSpaceOnly = preferencesStore.loadLauncherCurrentSpaceOnly()
        let initialWindowTitleTruncationMode = preferencesStore.loadWindowTitleTruncationMode()
        let initialShowNotificationBadges = preferencesStore.loadShowNotificationBadges()
        let initialCaptureExclusionRules = preferencesStore.loadCaptureExclusionRules()
        let settingsViewModel = SettingsViewModel(
            preferencesStore: preferencesStore,
            hotKeyMonitor: hotKeyMonitor,
            launchAtLoginService: launchAtLoginService,
            permissionService: permissionService,
            screenRecordingPermissionService: screenRecordingPermissionService,
            updateService: updateService,
            appIdentity: appIdentity,
            versionInfo: versionInfo,
            preferredLanguagesProvider: preferredLanguagesProvider
        )
        let initialResolvedLanguage = settingsViewModel.resolvedLanguage
        self.settingsViewModel = settingsViewModel
        self.switcherViewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            screenRecordingPermissionService: screenRecordingPermissionService,
            windowCaptureService: windowCaptureService,
            notificationBadgeProvider: notificationBadgeProvider,
            normalDisplayStyle: initialDisplayStyle,
            launcherDisplayStyle: initialLauncherDisplayStyle,
            normalStageManagerPosition: initialNormalStageManagerPosition,
            launcherStageManagerPosition: initialLauncherStageManagerPosition,
            isNormalSwitcherGroupedByApp: initialNormalGrouping,
            isLauncherGroupedByApp: initialLauncherGrouping,
            isNormalSwitcherCurrentSpaceOnly: initialNormalCurrentSpaceOnly,
            isLauncherCurrentSpaceOnly: initialLauncherCurrentSpaceOnly,
            windowTitleTruncationMode: initialWindowTitleTruncationMode,
            isShowNotificationBadgesEnabled: initialShowNotificationBadges,
            captureExclusionRules: initialCaptureExclusionRules,
            resolvedLanguage: initialResolvedLanguage,
            normalPanelPresentationDelay: normalPanelPresentationDelay
        )
        self.permissionGuideViewModel = PermissionGuideViewModel(
            permissionService: permissionService,
            resolvedLanguage: initialResolvedLanguage
        )
        self.updateViewModel = UpdateViewModel(
            updateService: updateService,
            preferencesStore: preferencesStore,
            appIdentity: appIdentity,
            versionInfo: versionInfo,
            resolvedLanguage: initialResolvedLanguage
        )

        setupBindings()
    }

    /// アプリ起動時の初期化処理と権限監視を開始する
    public func start() {
        guard !isStarted else { return }
        isStarted = true

        // 保存されている通常およびランチャーのショートカット設定ならびに表示形式・グルーピング・タイトル省略位置・言語設定をロードして反映する
        let savedShortcut = preferencesStore.loadShortcut()
        let savedLauncherShortcut = preferencesStore.loadLauncherShortcut()
        let savedDragTabSwitcherEnabled = preferencesStore.loadDragTabSwitcherEnabled()
        let savedDisplayStyle = preferencesStore.loadNormalDisplayStyle()
        let savedLauncherDisplayStyle = preferencesStore.loadLauncherDisplayStyle()
        let savedNormalStageManagerPosition = preferencesStore.loadNormalStageManagerPosition()
        let savedLauncherStageManagerPosition = preferencesStore.loadLauncherStageManagerPosition()
        let savedNormalGrouping = preferencesStore.loadGroupNormalSwitcherByApp()
        let savedLauncherGrouping = preferencesStore.loadGroupLauncherByApp()
        let savedNormalCurrentSpaceOnly = preferencesStore.loadNormalSwitcherCurrentSpaceOnly()
        let savedLauncherCurrentSpaceOnly = preferencesStore.loadLauncherCurrentSpaceOnly()
        let savedWindowTitleTruncationMode = preferencesStore.loadWindowTitleTruncationMode()
        let savedShowNotificationBadges = preferencesStore.loadShowNotificationBadges()
        let savedCaptureExclusionRules = preferencesStore.loadCaptureExclusionRules()
        let savedAppLanguage = preferencesStore.loadAppLanguage()
        hotKeyMonitor.updateShortcut(savedShortcut)
        hotKeyMonitor.updateLauncherShortcut(savedLauncherShortcut)
        hotKeyMonitor.updateDragTabSwitcherEnabled(savedDragTabSwitcherEnabled)
        switcherViewModel.updateNormalDisplayStyle(savedDisplayStyle)
        switcherViewModel.updateLauncherDisplayStyle(savedLauncherDisplayStyle)
        switcherViewModel.updateNormalStageManagerPosition(savedNormalStageManagerPosition)
        switcherViewModel.updateLauncherStageManagerPosition(savedLauncherStageManagerPosition)
        switcherViewModel.updateNormalSwitcherGrouping(savedNormalGrouping)
        switcherViewModel.updateLauncherGrouping(savedLauncherGrouping)
        switcherViewModel.updateNormalSwitcherCurrentSpaceOnly(savedNormalCurrentSpaceOnly)
        switcherViewModel.updateLauncherCurrentSpaceOnly(savedLauncherCurrentSpaceOnly)
        switcherViewModel.updateWindowTitleTruncationMode(savedWindowTitleTruncationMode)
        switcherViewModel.updateShowNotificationBadges(savedShowNotificationBadges)
        switcherViewModel.updateCaptureExclusionRules(savedCaptureExclusionRules)
        settingsViewModel.updateAppLanguage(savedAppLanguage)
        applyResolvedLanguage(settingsViewModel.resolvedLanguage)

        // 初期の権限状態を確認し、監視を開始する
        updatePermissionState(permissionService.currentStatus())
        permissionService.startMonitoring { [weak self] latestStatus in
            self?.updatePermissionState(latestStatus)
        }

        // 初回ランチャー検索から即時応答できるようインストール済みアプリ一覧をバックグラウンドで事前収集する
        switcherViewModel.preloadInstalledApps()

        // オプトイン設定が有効な配布版のみ、起動・ホットキー監視をブロックせず非同期で最新バージョンを確認する
        scheduleAutomaticUpdateCheckIfNeeded()
    }

    /// 起動時の自動アップデート確認を必要に応じて非同期バックグラウンド実行する
    private func scheduleAutomaticUpdateCheckIfNeeded() {
        let isAutoCheckEnabled = preferencesStore.loadAutoCheckForUpdates()
        guard UpdateCheckPolicy.shouldPerformAutomaticCheck(
            isAutoCheckEnabled: isAutoCheckEnabled,
            appIdentity: appIdentity,
            versionInfo: versionInfo
        ) else {
            return
        }

        automaticUpdateCheckTask?.cancel()
        let updateService = self.updateService
        let appIdentity = self.appIdentity
        let versionInfo = self.versionInfo
        let skippedVersion = preferencesStore.loadSkippedUpdateVersion()

        automaticUpdateCheckTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.automaticUpdateCheckTask = nil }
            do {
                let release = try await updateService.fetchLatestStableRelease()
                guard !Task.isCancelled else { return }

                let decision = UpdateCheckPolicy.evaluate(
                    release: release,
                    currentVersionInfo: versionInfo,
                    appIdentity: appIdentity,
                    skippedVersion: skippedVersion,
                    trigger: .automatic
                )
                guard case let .updateAvailable(currentVersion, availableRelease) = decision else {
                    return
                }

                // アクセシビリティ権限誘導画面の表示中は重複表示を避け、権限許可後に提示する
                if self.isPermissionGuidePresented {
                    self.pendingAutomaticUpdate = (availableRelease, currentVersion)
                } else {
                    self.presentUpdatePrompt(release: availableRelease, currentVersion: currentVersion)
                }
            } catch {
                // 起動時自動チェックの通信エラーやレート制限はログ出力のみでサイレント終了する
                Self.logger.info("起動時自動アップデート確認をスキップしました: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 更新確認ダイアログを最前面に表示する
    /// - Parameters:
    ///   - release: 提示対象の新リリース情報
    ///   - currentVersion: 現在のアプリバージョン
    public func presentUpdatePrompt(release: AppReleaseInfo, currentVersion: SemanticVersion) {
        pendingAutomaticUpdate = nil
        updateViewModel.present(release: release, currentVersion: currentVersion)
        isUpdatePromptPresented = true
        let window = ensureUpdateWindow()
        windowFrontPresenter.presentFrontmost(window)
    }

    /// 更新確認ダイアログを閉じる
    public func closeUpdatePromptWindow() {
        isUpdatePromptPresented = false
        updateWindow?.orderOut(nil)
    }

    /// 設定画面を最前面に表示する
    public func openSettings() {
        settingsViewModel.refreshStatus()
        let window = ensureSettingsWindow()
        windowFrontPresenter.presentFrontmost(window)
    }

    /// アクセシビリティ権限誘導画面を最前面に表示する
    public func openPermissionGuide() {
        permissionGuideViewModel.refreshStatus()
        // 再確認の結果すでに権限が回復していた場合は誘導画面を表示しない
        guard permissionStatus == .denied else { return }
        presentPermissionGuideWindow()
    }

    /// アプリケーションを安全に終了する
    public func quit() {
        cancelMonitoringStartRetry()
        automaticUpdateCheckTask?.cancel()
        switcherViewModel.stopCaptureWork()
        hotKeyMonitor.stopMonitoring()
        windowService.stopObserving()
        permissionService.stopMonitoring()
        NSApplication.shared.terminate(nil)
    }

    /// 通常スイッチャーの表示形式を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter style: 新しい表示形式
    public func updateNormalDisplayStyle(_ style: SwitcherDisplayStyle) {
        settingsViewModel.updateNormalDisplayStyle(style)
    }

    /// 検索ランチャーの表示形式を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter style: 新しい検索ランチャー表示形式
    public func updateLauncherDisplayStyle(_ style: LauncherDisplayStyle) {
        settingsViewModel.updateLauncherDisplayStyle(style)
    }

    /// 通常スイッチャーのステージマネージャ表示位置を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter position: 新しい配置位置
    public func updateNormalStageManagerPosition(_ position: StageManagerPosition) {
        settingsViewModel.updateNormalStageManagerPosition(position)
    }

    /// 検索ランチャーのステージマネージャ表示位置を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter position: 新しい配置位置
    public func updateLauncherStageManagerPosition(_ position: StageManagerPosition) {
        settingsViewModel.updateLauncherStageManagerPosition(position)
    }

    /// 通常スイッチャーのアプリグルーピング設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func updateNormalSwitcherGrouping(_ enabled: Bool) {
        settingsViewModel.updateNormalSwitcherGrouping(enabled)
    }

    /// 検索ランチャーのアプリグルーピング設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func updateLauncherGrouping(_ enabled: Bool) {
        settingsViewModel.updateLauncherGrouping(enabled)
    }

    /// 通常スイッチャーの「現在の操作スペースのみ表示」設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter enabled: 現在の操作スペースのウィンドウのみを表示する場合は true
    public func updateNormalSwitcherCurrentSpaceOnly(_ enabled: Bool) {
        settingsViewModel.updateNormalSwitcherCurrentSpaceOnly(enabled)
    }

    /// 検索ランチャーの「現在の操作スペースのみ表示」設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter enabled: 現在の操作スペースのウィンドウのみを表示する場合は true
    public func updateLauncherCurrentSpaceOnly(_ enabled: Bool) {
        settingsViewModel.updateLauncherCurrentSpaceOnly(enabled)
    }

    /// アプリの表示言語設定を更新し、永続化・全 ViewModel・ウィンドウタイトルへ即時同期する
    /// - Parameter language: 新しい言語設定
    public func updateAppLanguage(_ language: AppLanguage) {
        settingsViewModel.updateAppLanguage(language)
    }

    /// ウィンドウタイトルの省略位置設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter mode: 新しい省略位置設定
    public func updateWindowTitleTruncationMode(_ mode: WindowTitleTruncationMode) {
        settingsViewModel.updateWindowTitleTruncationMode(mode)
    }

    /// 通知バッジ表示設定を更新し、永続化・スイッチャー状態・設定画面を即時同期する
    /// - Parameter enabled: 通知バッジを表示する場合は true
    public func updateShowNotificationBadges(_ enabled: Bool) {
        settingsViewModel.updateShowNotificationBadges(enabled)
    }

    /// 権限状態の変化に応じて監視サービスの起動・停止および誘導画面の表示を切り替える
    /// - Parameter status: 最新の権限状態
    public func updatePermissionState(_ status: AccessibilityPermissionStatus) {
        switch status {
        case .granted:
            // 権限許可直後は WindowServer の TCC 反映が数ミリ秒〜数百ミリ秒遅れて CGEventTap 作成が一時失敗することがあるため、
            // 安全に未許可状態を維持したまま有限回数のバックオフ再試行を予約する
            guard hotKeyMonitor.startMonitoring() else {
                Self.logger.warning("アクセシビリティ権限は許可済みですが CGEventTap の開始に失敗したため未許可状態を維持し再試行を予約します")
                transitionToDeniedState(cancelRetry: false)
                scheduleMonitoringStartRetry()
                return
            }
            applyGrantedPermissionState()
        case .denied:
            transitionToDeniedState(cancelRetry: true)
        }
    }

    /// ホットキー監視の開始成功後にアプリ全体を許可済み状態へ同期する
    private func applyGrantedPermissionState() {
        cancelMonitoringStartRetry()
        permissionStatus = .granted
        settingsViewModel.refreshStatus(permissionStatus: .granted)
        permissionGuideViewModel.syncStatus(.granted)
        isPermissionGuidePresented = false
        permissionWindow?.orderOut(nil)
        windowService.startObserving()
        Self.logger.notice("アクセシビリティ権限の許可を反映し監視を開始しました")
        // 権限誘導画面の表示中に保留していた起動時自動チェックの更新通知があればここで提示する
        if let pending = pendingAutomaticUpdate {
            presentUpdatePrompt(release: pending.release, currentVersion: pending.currentVersion)
        }
    }

    /// 権限許可直後の WindowServer 反映遅延に備え、有限回数のバックオフで監視開始を再試行する
    private func scheduleMonitoringStartRetry() {
        cancelMonitoringStartRetry()
        let delays = monitoringStartRetryDelays
        guard !delays.isEmpty else { return }

        monitoringStartRetryTask = Task { @MainActor [weak self] in
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                // すでに許可済みへ復帰済み、または実権限自体が未許可へ戻った場合は再試行を打ち切る
                guard self.permissionStatus == .denied,
                      self.permissionService.currentStatus() == .granted else {
                    self.monitoringStartRetryTask = nil
                    return
                }
                if self.hotKeyMonitor.startMonitoring() {
                    self.applyGrantedPermissionState()
                    return
                }
            }
            self?.monitoringStartRetryTask = nil
        }
    }

    /// 進行中の監視開始バックオフ再試行タスクをキャンセルする
    private func cancelMonitoringStartRetry() {
        monitoringStartRetryTask?.cancel()
        monitoringStartRetryTask = nil
    }

    /// 監視中に OS 側のイベントタップ無効化／権限剥奪を検知した際の安全停止処理
    private func handleMonitoringInterrupted() {
        transitionToDeniedState(cancelRetry: true)
    }

    /// 権限未許可または監視中断時の安全停止と誘導状態への遷移を一元実行する
    /// - Parameter cancelRetry: 進行中の監視開始バックオフ再試行も停止する場合は true
    private func transitionToDeniedState(cancelRetry: Bool = true) {
        if cancelRetry {
            cancelMonitoringStartRetry()
        }
        let shouldPresentGuide = permissionStatus != .denied || !isPermissionGuidePresented
        permissionStatus = .denied
        settingsViewModel.refreshStatus(permissionStatus: .denied)
        permissionGuideViewModel.syncStatus(.denied)
        switcherViewModel.cancel()
        switcherViewModel.stopCaptureWork()
        hotKeyMonitor.stopMonitoring()
        windowService.stopObserving()
        isPermissionGuidePresented = true
        if shouldPresentGuide {
            presentPermissionGuideWindow()
        }
    }

    /// 再帰的な権限再チェックを発火させずに権限誘導ウィンドウを前面表示する
    private func presentPermissionGuideWindow() {
        let window = ensurePermissionWindow()
        windowFrontPresenter.presentFrontmost(window)
    }

    /// 各 ViewModel とサービスのイベントコールバックを接続する
    private func setupBindings() {
        hotKeyMonitor.onEvent = { [weak self] event in
            self?.switcherViewModel.handleHotKeyEvent(event)
        }

        hotKeyMonitor.onMonitoringInterrupted = { [weak self] in
            self?.handleMonitoringInterrupted()
        }

        switcherViewModel.onModePresentationChanged = { [weak self] mode, reason in
            guard let self else { return }
            switch mode {
            case .normal, .launcher:
                self.ensureSwitcherPanel().show(
                    mode: mode,
                    activateApp: self.switcherViewModel.shouldActivateAppForCurrentSession,
                    makeKeyWindow: self.switcherViewModel.shouldMakeKeyWindowForCurrentSession,
                    verticalPlacement: self.switcherViewModel.panelVerticalPlacement,
                    cornerRadius: self.switcherViewModel.panelCornerRadius
                )
            case .inactive:
                // ランチャーモードで Esc / トグル終了した場合のみ直前アプリへフォーカスを戻す
                let shouldRestore = reason == .cancelled
                self.switcherPanel?.hidePanel(restorePreviousApp: shouldRestore)
            }
        }

        switcherViewModel.onPanelKeyRestoreWithoutActivationNeeded = { [weak self] in
            self?.switcherPanel?.restoreKeyStatusWithoutActivatingApp()
        }

        switcherViewModel.onSearchResultsUpdated = { [weak self] in
            // 検索結果や表示構成の変化に伴い、サイズ通知（onContentSizeChanged）による
            // 単一リサイズ経路が新しい高さへ追従できるよう安定化サイクルをリセットする
            self?.switcherPanel?.beginContentResizeCycle()
        }

        switcherViewModel.onPermissionDenied = { [weak self] in
            self?.updatePermissionState(.denied)
        }

        switcherViewModel.onPanelFocusRestoreNeeded = { [weak self] mode in
            self?.switcherPanel?.restoreFocusIfNeeded(mode: mode)
        }

        permissionGuideViewModel.onPermissionGranted = { [weak self] in
            self?.updatePermissionState(.granted)
        }

        settingsViewModel.onAccessibilityPermissionGranted = { [weak self] in
            guard let self, self.permissionStatus == .denied else { return }
            self.updatePermissionState(.granted)
        }

        settingsViewModel.onScreenRecordingPermissionGranted = { [weak self] in
            self?.windowCaptureService.resetPermissionDeniedState()
        }

        settingsViewModel.onSelectedTabChanged = { [weak self] _ in
            self?.syncSettingsWindowTitle()
        }

        settingsViewModel.onNormalDisplayStyleChanged = { [weak self] newStyle in
            self?.switcherViewModel.updateNormalDisplayStyle(newStyle)
        }

        settingsViewModel.onLauncherDisplayStyleChanged = { [weak self] newStyle in
            self?.switcherViewModel.updateLauncherDisplayStyle(newStyle)
        }

        settingsViewModel.onNormalStageManagerPositionChanged = { [weak self] newPosition in
            self?.switcherViewModel.updateNormalStageManagerPosition(newPosition)
        }

        settingsViewModel.onLauncherStageManagerPositionChanged = { [weak self] newPosition in
            self?.switcherViewModel.updateLauncherStageManagerPosition(newPosition)
        }

        settingsViewModel.onNormalSwitcherGroupingChanged = { [weak self] isGrouped in
            self?.switcherViewModel.updateNormalSwitcherGrouping(isGrouped)
        }

        settingsViewModel.onLauncherGroupingChanged = { [weak self] isGrouped in
            self?.switcherViewModel.updateLauncherGrouping(isGrouped)
        }

        settingsViewModel.onNormalSwitcherCurrentSpaceOnlyChanged = { [weak self] isCurrentSpaceOnly in
            self?.switcherViewModel.updateNormalSwitcherCurrentSpaceOnly(isCurrentSpaceOnly)
        }

        settingsViewModel.onLauncherCurrentSpaceOnlyChanged = { [weak self] isCurrentSpaceOnly in
            self?.switcherViewModel.updateLauncherCurrentSpaceOnly(isCurrentSpaceOnly)
        }

        settingsViewModel.onWindowTitleTruncationModeChanged = { [weak self] newMode in
            self?.switcherViewModel.updateWindowTitleTruncationMode(newMode)
        }

        settingsViewModel.onShowNotificationBadgesChanged = { [weak self] isEnabled in
            self?.switcherViewModel.updateShowNotificationBadges(isEnabled)
        }

        settingsViewModel.onCaptureExclusionRulesChanged = { [weak self] rules in
            self?.switcherViewModel.updateCaptureExclusionRules(rules)
        }

        settingsViewModel.onAppLanguageChanged = { [weak self] _, newResolvedLanguage in
            self?.applyResolvedLanguage(newResolvedLanguage)
        }

        settingsViewModel.onUpdateAvailable = { [weak self] release, currentVersion in
            self?.presentUpdatePrompt(release: release, currentVersion: currentVersion)
        }

        updateViewModel.onCloseRequested = { [weak self] in
            self?.closeUpdatePromptWindow()
        }

        updateViewModel.onQuitForRestartRequested = { [weak self] in
            self?.quit()
        }
    }

    /// 解決済み言語の変更を全 ViewModel・ウィンドウタイトル・権限誘導ウィンドウサイズへ即時反映する
    /// - Parameter language: 新しい解決済み言語
    private func applyResolvedLanguage(_ language: ResolvedAppLanguage) {
        switcherViewModel.updateLanguage(language)
        permissionGuideViewModel.updateLanguage(language)
        updateViewModel.updateLanguage(language)
        syncSettingsWindowTitle()
        updateWindow?.title = appIdentity.updateWindowTitle(in: language)
        if let permissionWindow {
            permissionWindow.title = appIdentity.permissionGuideWindowTitle(in: language)
            resizePermissionWindowToFit(permissionWindow)
        }
    }

    /// 権限誘導ウィンドウのコンテンツ必要サイズを再計測し、言語ごとの行数変化によるテキスト見切れを防ぐ
    /// - Parameter window: 対象の権限誘導ウィンドウ
    private func resizePermissionWindowToFit(_ window: NSWindow) {
        guard let hostingView = window.contentView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let contentSize = NSSize(
            width: max(fittingSize.width, PermissionGuideView.preferredWidth),
            height: max(fittingSize.height, PermissionGuideView.minimumHeight)
        )
        window.setContentSize(contentSize)
    }

    /// フローティングスイッチャーパネルを必要に応じて生成して返す
    /// - Returns: 設定済みの SwitcherPanel
    private func ensureSwitcherPanel() -> SwitcherPanel {
        if let panel = switcherPanel {
            return panel
        }
        let contentView = SwitcherContentView(
            viewModel: switcherViewModel,
            onContentSizeChanged: { [weak self] newSize in
                self?.switcherPanel?.updateAnchoredSize(to: newSize)
            }
        )
        let panel = SwitcherPanel(contentView: contentView)
        panel.onPrepareScreenSize = { [weak self] size in
            self?.switcherViewModel.updateAvailableScreenSize(size)
        }
        panel.onResignActive = { [weak self] in
            self?.switcherViewModel.cancel(reason: .resignedActive)
        }
        switcherPanel = panel
        return panel
    }

    /// 設定ウィンドウのタイトルを現在選択中メニューのローカライズ名へ同期する
    private func syncSettingsWindowTitle() {
        settingsWindow?.title = settingsViewModel.selectedTab.title(in: resolvedLanguage)
    }

    /// 設定画面用の NSWindow を必要に応じて生成して返す
    /// - Returns: 設定済みの NSWindow
    private func ensureSettingsWindow() -> NSWindow {
        if let settingsWindow {
            return settingsWindow
        }
        let splitViewController = SettingsSplitViewController(
            viewModel: settingsViewModel,
            appIdentity: appIdentity,
            versionInfo: versionInfo
        )
        let initialSize = NSSize(
            width: SettingsView.preferredWidth,
            height: SettingsView.preferredHeight
        )
        let minimumSize = NSSize(
            width: SettingsView.minimumWidth,
            height: SettingsView.minimumHeight
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = splitViewController
        window.toolbar = splitViewController.makeToolbar()
        window.toolbarStyle = .unified
        // OS 互換モードの自動タイトルバー背景帯がサイドバー側へ約 2pt はみ出す段差を防ぐため、
        // タイトルバー標準背景・区切り線を透過無効化し、右ペインコンテナ側で縦区切り線に厳密一致させて描画する
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.title = settingsViewModel.selectedTab.title(in: resolvedLanguage)
        window.isReleasedWhenClosed = false
        window.contentMinSize = minimumSize
        window.setContentSize(initialSize)
        settingsWindow = window
        return window
    }

    /// 権限誘導画面用の NSWindow を必要に応じて生成して返す
    /// - Returns: 設定済みの NSWindow
    private func ensurePermissionWindow() -> NSWindow {
        if let permissionWindow {
            return permissionWindow
        }
        let hostingView = NSHostingView(
            rootView: PermissionGuideView(viewModel: permissionGuideViewModel, appIdentity: appIdentity)
        )
        // SwiftUI の複数行テキスト折り返しを含む必要サイズを計測し、固定高さによる途中切れを防ぐ
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let contentSize = NSSize(
            width: max(fittingSize.width, PermissionGuideView.preferredWidth),
            height: max(fittingSize.height, PermissionGuideView.minimumHeight)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = appIdentity.permissionGuideWindowTitle(in: resolvedLanguage)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setContentSize(contentSize)
        permissionWindow = window
        return window
    }

    /// 更新確認ダイアログ用の NSWindow を必要に応じて生成して返す
    /// - Returns: 設定済みの NSWindow
    private func ensureUpdateWindow() -> NSWindow {
        if let updateWindow {
            return updateWindow
        }
        let hostingView = NSHostingView(
            rootView: UpdatePromptView(
                viewModel: updateViewModel,
                appIdentity: appIdentity
            )
        )
        let contentSize = NSSize(
            width: UpdatePromptView.preferredWidth,
            height: UpdatePromptView.preferredHeight
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = appIdentity.updateWindowTitle(in: resolvedLanguage)
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.setContentSize(contentSize)
        updateWindow = window
        return window
    }
}
