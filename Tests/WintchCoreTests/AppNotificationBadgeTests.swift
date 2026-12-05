import AppKit
import Foundation
import SwiftUI
import Testing
@testable import WintchCore

/// 通知バッジの正規化・照合・永続化・ViewModel 非同期反映・設定連携を検証するテストスイート
@Suite("AppNotificationBadge テスト")
struct AppNotificationBadgeTests {
    // MARK: - Domain: 正規化・照合優先順位・スナップショット

    /// 空文字や空白のみの AXStatusLabel はバッジなし（nil）に正規化され、前後空白はトリミングされること
    @Test("AXStatusLabel の正規化で空文字・空白のみを除外する")
    func normalizeBadgeLabel() {
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel(nil) == nil)
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel("") == nil)
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel("   \n\t ") == nil)
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel(" 3 ") == "3")
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel("99+") == "99+")
        #expect(AppNotificationBadgeSnapshot.normalizeBadgeLabel("•") == "•")
    }

    /// 照合優先順位が ① bundleIdentifier → ② 正規化済み bundleURL パス → ③ アプリ表示名（すべて大文字小文字非区別）であること
    @Test("照合優先順位（bundleID → bundleURL → アプリ名）が正しく機能する")
    func matchingPriorityOrder() {
        let snapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(
                    bundleIdentifier: "com.tinyspeck.slackmacgap",
                    bundleURLPath: "/Applications/Slack.app",
                    applicationName: "Slack",
                    badgeLabel: "7"
                ),
                DockBadgeEntry(
                    bundleIdentifier: nil,
                    bundleURLPath: "/Applications/CustomMail.app/",
                    applicationName: "SharedName",
                    badgeLabel: "12"
                ),
                DockBadgeEntry(
                    bundleIdentifier: nil,
                    bundleURLPath: nil,
                    applicationName: "Messages",
                    badgeLabel: "•"
                ),
                // 無効ラベルは登録されない
                DockBadgeEntry(
                    bundleIdentifier: "com.apple.Safari",
                    bundleURLPath: "/Applications/Safari.app",
                    applicationName: "Safari",
                    badgeLabel: "   "
                )
            ]
        )

        // ① bundleIdentifier は大文字小文字非区別で最優先一致する（別パス・別アプリ名でも一致）
        #expect(
            snapshot.badgeLabel(
                bundleIdentifier: "COM.TINYSPECK.SLACKMACGAP",
                bundleURL: URL(fileURLWithPath: "/Applications/CustomMail.app"),
                applicationName: "Messages"
            ) == "7"
        )

        // ② bundleIdentifier 未一致時は正規化済み bundleURL パス（末尾スラッシュ有無・大小文字差を吸収）で一致する
        #expect(
            snapshot.badgeLabel(
                bundleIdentifier: "com.unknown.mail",
                bundleURL: URL(fileURLWithPath: "/Applications/custommail.app"),
                applicationName: "Messages"
            ) == "12"
        )

        // ③ bundleIdentifier / bundleURL 未一致時はアプリ表示名（大小文字非区別）で一致する
        #expect(
            snapshot.badgeLabel(
                bundleIdentifier: nil,
                bundleURL: nil,
                applicationName: "messages"
            ) == "•"
        )

        // 空白ラベルのアプリや未一致アプリは nil を返す
        #expect(snapshot.badgeLabel(bundleIdentifier: "com.apple.Safari", applicationName: "Safari") == nil)
        #expect(snapshot.badgeLabel(bundleIdentifier: "com.unknown.app", applicationName: "Unknown") == nil)
    }

    /// 同一キーで複数の Dock エントリが存在する場合でも先頭有効値が維持されること
    @Test("重複エントリ時に先頭の有効バッジが決定的に採用される")
    func duplicateDockEntriesKeepFirstValidBadge() {
        let snapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(bundleIdentifier: "com.apple.mail", applicationName: "Mail", badgeLabel: " "),
                DockBadgeEntry(bundleIdentifier: "com.apple.mail", applicationName: "Mail", badgeLabel: "4"),
                DockBadgeEntry(bundleIdentifier: "com.apple.mail", applicationName: "Mail", badgeLabel: "99")
            ]
        )

        #expect(snapshot.badgeLabel(bundleIdentifier: "com.apple.mail", applicationName: "Mail") == "4")
    }

    /// WindowEntry / LaunchableApp（別名含む）/ WindowAppGroup の各ドメインモデルからバッジを解決できること
    @Test("WindowEntry・LaunchableApp・WindowAppGroup からバッジを解決できる")
    func resolveBadgesForDomainModels() {
        let snapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(
                    bundleIdentifier: "com.tinyspeck.slackmacgap",
                    bundleURLPath: "/Applications/Slack.app",
                    applicationName: "Slack",
                    badgeLabel: "5"
                ),
                DockBadgeEntry(
                    bundleIdentifier: nil,
                    bundleURLPath: nil,
                    applicationName: "Mail",
                    badgeLabel: "23"
                )
            ]
        )

        let slackWindow = WindowEntry(
            id: "w-1",
            cgWindowID: 101,
            pid: 100,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            applicationName: "Slack",
            windowTitle: "#general"
        )
        #expect(snapshot.badgeLabel(for: slackWindow) == "5")

        let groups = WindowAppGrouping.group([WindowSearchResult(entry: slackWindow)])
        #expect(groups.count == 1)
        #expect(groups[0].bundleIdentifier == "com.tinyspeck.slackmacgap")
        #expect(snapshot.badgeLabel(for: groups[0]) == "5")

        // 日本語表示名「メール」・英語別名「Mail」の起動候補でも別名経由で Dock タイトルへフォールバック照合できる
        let mailApp = LaunchableApp(
            displayName: "メール",
            alternateName: "Mail",
            bundleIdentifier: "com.apple.mail",
            bundleURL: URL(fileURLWithPath: "/System/Applications/Mail.app")
        )
        #expect(snapshot.badgeLabel(for: mailApp) == "23")
    }

    // MARK: - PreferencesStore 永続化

    /// PreferencesStore の通知バッジ設定が未保存時デフォルト true であり、false/true の保存と再読み込みが永続化されること
    @Test("PreferencesStore で通知バッジ表示設定のデフォルト値と永続化が正しく動作する")
    func preferencesStorePersistence() {
        let suiteName = "dev.wintch.tests.notificationBadges.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName)
        #expect(store.loadShowNotificationBadges() == true)

        store.saveShowNotificationBadges(false)
        let reloadedStore = PreferencesStore(suiteName: suiteName)
        #expect(reloadedStore.loadShowNotificationBadges() == false)

        reloadedStore.saveShowNotificationBadges(true)
        #expect(PreferencesStore(suiteName: suiteName).loadShowNotificationBadges() == true)
    }

    // MARK: - SettingsViewModel / AppCoordinator 連携

    /// SettingsViewModel と AppCoordinator で通知バッジ表示設定がデフォルト ON・永続化・即時同期されること
    @Test("SettingsViewModel と AppCoordinator で通知バッジ設定が永続化・即時同期される")
    @MainActor
    func settingsAndCoordinatorSync() {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let preferencesStore = MockPreferencesStore()
        let launchAtLoginService = MockLaunchAtLoginService()
        let iconProvider = MockIconProvider()
        let badgeProvider = MockAppNotificationBadgeProvider()

        let coordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: preferencesStore,
            launchAtLoginService: launchAtLoginService,
            iconProvider: iconProvider,
            notificationBadgeProvider: badgeProvider
        )

        #expect(coordinator.isShowNotificationBadgesEnabled == true)
        #expect(coordinator.settingsViewModel.isShowNotificationBadgesEnabled == true)
        #expect(coordinator.switcherViewModel.isShowNotificationBadgesEnabled == true)

        coordinator.updateShowNotificationBadges(false)

        #expect(coordinator.isShowNotificationBadgesEnabled == false)
        #expect(coordinator.settingsViewModel.isShowNotificationBadgesEnabled == false)
        #expect(coordinator.switcherViewModel.isShowNotificationBadgesEnabled == false)
        #expect(preferencesStore.storedShowNotificationBadges == false)
        #expect(preferencesStore.saveShowNotificationBadgesCallCount == 1)

        // 再起動相当（false 保存済み）で start() した際も OFF が復元される
        let restartedCoordinator = AppCoordinator(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            preferencesStore: preferencesStore,
            launchAtLoginService: launchAtLoginService,
            iconProvider: iconProvider,
            notificationBadgeProvider: badgeProvider
        )
        restartedCoordinator.start()
        #expect(restartedCoordinator.isShowNotificationBadgesEnabled == false)
        #expect(restartedCoordinator.switcherViewModel.isShowNotificationBadgesEnabled == false)
    }

    // MARK: - SwitcherViewModel 非同期取得・設定 OFF 抑止・旧セッション破棄

    /// 設定 ON 時に通常スイッチャー・検索ランチャーで非同期取得されたバッジがウィンドウ・見出し・起動候補へ反映されること
    @Test("設定 ON 時に通常スイッチャーおよび検索ランチャーで通知バッジが非同期反映される")
    @MainActor
    func switcherViewModelFetchesAndResolvesBadgesWhenEnabled() async {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeCandidate(
                id: "w-slack",
                cgWindowID: 1,
                pid: 100,
                bundleID: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "#general"
            ),
            makeCandidate(
                id: "w-finder",
                cgWindowID: 2,
                pid: 200,
                bundleID: "com.apple.finder",
                appName: "Finder",
                title: "Documents"
            )
        ]
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let iconProvider = MockIconProvider()
        let installedAppService = MockInstalledAppService()
        let mailApp = LaunchableApp(
            displayName: "Mail",
            bundleIdentifier: "com.apple.mail",
            bundleURL: URL(fileURLWithPath: "/System/Applications/Mail.app")
        )
        installedAppService.stubbedApps = [mailApp]

        let badgeProvider = MockAppNotificationBadgeProvider()
        badgeProvider.stubbedSnapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(
                    bundleIdentifier: "com.tinyspeck.slackmacgap",
                    bundleURLPath: "/Applications/Slack.app",
                    applicationName: "Slack",
                    badgeLabel: "3"
                ),
                DockBadgeEntry(
                    bundleIdentifier: "com.apple.mail",
                    bundleURLPath: "/System/Applications/Mail.app",
                    applicationName: "Mail",
                    badgeLabel: "99+"
                )
            ]
        )

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: iconProvider,
            installedAppService: installedAppService,
            notificationBadgeProvider: badgeProvider,
            isShowNotificationBadgesEnabled: true
        )

        // 通常スイッチャー起動
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        await waitUntil { !viewModel.notificationBadges.isEmpty }

        #expect(badgeProvider.fetchCallCount == 1)
        let slackEntry = try! #require(viewModel.displayedResults.first(where: { $0.entry.pid == 100 })?.entry)
        let finderEntry = try! #require(viewModel.displayedResults.first(where: { $0.entry.pid == 200 })?.entry)
        #expect(viewModel.badgeLabel(for: slackEntry) == "3")
        #expect(viewModel.badgeLabel(for: finderEntry) == nil)
        #expect(
            viewModel.badgeLabel(bundleIdentifier: "com.tinyspeck.slackmacgap", applicationName: "Slack") == "3"
        )

        // パネル閉鎖でスナップショットがクリアされること
        viewModel.cancel()
        #expect(viewModel.notificationBadges.isEmpty)

        // 検索ランチャー起動でも非同期取得され、未起動のアプリ起動候補にも解決できること
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await waitUntil { !viewModel.notificationBadges.isEmpty }
        viewModel.updateSearchQuery("Mail")

        #expect(badgeProvider.fetchCallCount == 2)
        #expect(viewModel.displayedAppResults.count == 1)
        #expect(viewModel.badgeLabel(for: mailApp) == "99+")
    }

    /// 設定 OFF 時は Dock 問い合わせを一切実行せず、表示中に OFF へ切り替えると即時クリア・ON へ戻すと再取得されること
    @Test("設定 OFF 時はプロバイダを呼び出さず、表示中のトグル切替にも即時追従する")
    @MainActor
    func switcherViewModelSkipsFetchWhenDisabledAndTogglesLive() async {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeCandidate(
                id: "w-slack",
                cgWindowID: 1,
                pid: 100,
                bundleID: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "#dev"
            )
        ]
        let badgeProvider = MockAppNotificationBadgeProvider()
        badgeProvider.stubbedSnapshot = AppNotificationBadgeSnapshot(
            dockEntries: [
                DockBadgeEntry(
                    bundleIdentifier: "com.tinyspeck.slackmacgap",
                    applicationName: "Slack",
                    badgeLabel: "8"
                )
            ]
        )

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            notificationBadgeProvider: badgeProvider,
            isShowNotificationBadgesEnabled: false
        )

        // 設定 OFF のまま起動しても問い合わせが行われない
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(30))

        #expect(badgeProvider.fetchCallCount == 0)
        #expect(viewModel.notificationBadges.isEmpty)
        let slackEntry = try! #require(viewModel.displayedResults.first?.entry)
        #expect(viewModel.badgeLabel(for: slackEntry) == nil)

        // 表示中に設定を ON にすると即時非同期取得が始まる
        viewModel.updateShowNotificationBadges(true)
        await waitUntil { !viewModel.notificationBadges.isEmpty }
        #expect(badgeProvider.fetchCallCount == 1)
        #expect(viewModel.badgeLabel(for: slackEntry) == "8")

        // 表示中に設定を OFF にすると即時クリアされる
        viewModel.updateShowNotificationBadges(false)
        #expect(viewModel.notificationBadges.isEmpty)
        #expect(viewModel.badgeLabel(for: slackEntry) == nil)
    }

    /// パネル閉鎖後または再オープン後に旧セッションの遅延取得結果が到着しても状態を上書きしないこと
    @Test("パネル閉鎖・再オープン後に旧セッションの遅延取得結果が破棄される")
    @MainActor
    func staleAsyncFetchResultIsDiscardedAfterDismissAndReopen() async {
        let windowService = MockWindowService()
        windowService.stubbedCandidates = [
            makeCandidate(
                id: "w-slack",
                cgWindowID: 1,
                pid: 100,
                bundleID: "com.tinyspeck.slackmacgap",
                appName: "Slack",
                title: "#alerts"
            )
        ]

        let badgeProvider = MockAppNotificationBadgeProvider()
        var firstContinuation: CheckedContinuation<AppNotificationBadgeSnapshot, Never>?
        var callNumber = 0
        badgeProvider.fetchHandler = {
            callNumber += 1
            if callNumber == 1 {
                return await withCheckedContinuation { continuation in
                    firstContinuation = continuation
                }
            }
            return AppNotificationBadgeSnapshot(
                dockEntries: [
                    DockBadgeEntry(
                        bundleIdentifier: "com.tinyspeck.slackmacgap",
                        applicationName: "Slack",
                        badgeLabel: "2"
                    )
                ]
            )
        }

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            iconProvider: MockIconProvider(),
            notificationBadgeProvider: badgeProvider,
            isShowNotificationBadgesEnabled: true
        )

        // セッション 1 を開いて非同期取得を待機状態にする
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await waitUntil { firstContinuation != nil }

        // パネルを閉じてセッション 2 を開き直す（セッション 2 は "2" を返す）
        viewModel.cancel()
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        await waitUntil {
            viewModel.badgeLabel(bundleIdentifier: "com.tinyspeck.slackmacgap", applicationName: "Slack") == "2"
        }

        // セッション 1 の遅延レスポンス（"99"）が後から到着しても上書きされないこと
        firstContinuation?.resume(
            returning: AppNotificationBadgeSnapshot(
                dockEntries: [
                    DockBadgeEntry(
                        bundleIdentifier: "com.tinyspeck.slackmacgap",
                        applicationName: "Slack",
                        badgeLabel: "99"
                    )
                ]
            )
        )
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(30))

        #expect(
            viewModel.badgeLabel(bundleIdentifier: "com.tinyspeck.slackmacgap", applicationName: "Slack") == "2"
        )
    }

    // MARK: - ビュー寸法・ローカライズ

    /// 1 文字の通知バッジが横に引き伸ばされず正円形状を保ち、長文時のみ上限幅へクランプされること
    @Test("通知バッジは 1 文字で正円形状を保ち、長文時のみ最大幅へクランプされる")
    @MainActor
    func notificationBadgeMaintainsCircleForSingleDigitAndClampsLongLabels() {
        for style in [NotificationBadgeStyle.inline, .compactInline, .iconOverlay] {
            let singleDigitHost = NSHostingView(
                rootView: NotificationBadgeView(label: "1", style: style)
            )
            singleDigitHost.layoutSubtreeIfNeeded()
            let singleSize = singleDigitHost.fittingSize
            #expect(abs(singleSize.height - style.height) <= 0.5)
            #expect(abs(singleSize.width - style.height) <= 0.5)

            let longLabelHost = NSHostingView(
                rootView: NotificationBadgeView(label: "999999999", style: style)
            )
            longLabelHost.layoutSubtreeIfNeeded()
            let longSize = longLabelHost.fittingSize
            #expect(abs(longSize.height - style.height) <= 0.5)
            #expect(longSize.width <= style.maxWidth + 0.5)
        }
    }

    /// キャプチャ見出しへ通知バッジを添えても見出し高さ（20pt）内に収まり安全にレイアウトされること
    @Test("キャプチャ見出しに通知バッジを添えても見出し高さが維持される")
    @MainActor
    func captureAppHeaderKeepsHeightWithNotificationBadge() {
        let entry = WindowEntry(
            id: "w-1",
            cgWindowID: 1,
            pid: 100,
            bundleIdentifier: "com.tinyspeck.slackmacgap",
            applicationName: "Slack",
            windowTitle: "#general"
        )
        let headerView = SwitcherCaptureAppHeaderView(
            entry: entry,
            icon: NSImage(size: NSSize(width: 16, height: 16)),
            badgeLabel: "99+",
            language: .japanese
        )
        let hostingView = NSHostingView(rootView: headerView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 216, height: SwitcherCaptureGridView.headerHeight)
        hostingView.layoutSubtreeIfNeeded()

        #expect(hostingView.fittingSize.height <= SwitcherCaptureGridView.headerHeight)
    }

    /// 5 言語すべての通知バッジ設定文言が非空で翻訳されていること
    @Test("通知バッジ設定の 5 言語ローカライズ文言が非空である")
    func localizationCoversAllFiveLanguages() {
        for language in ResolvedAppLanguage.allCases {
            let strings = AppStrings(language: language)
            #expect(!strings.settingsShowNotificationBadges.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!strings.settingsShowNotificationBadgesCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - テストヘルパー

    /// テスト用の有効な生ウィンドウ候補を生成する
    /// - Parameters:
    ///   - id: ウィンドウ識別子
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: 所有プロセス ID
    ///   - bundleID: 所有アプリのバンドル識別子
    ///   - appName: アプリケーション名
    ///   - title: ウィンドウタイトル
    /// - Returns: フィルタ通過する生ウィンドウ候補
    private func makeCandidate(
        id: String,
        cgWindowID: UInt32,
        pid: Int32,
        bundleID: String?,
        appName: String,
        title: String
    ) -> RawWindowCandidate {
        RawWindowCandidate(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleID,
            applicationName: appName,
            title: title,
            layer: 0,
            bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600),
            alpha: 1.0,
            isMinimized: false,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            isOnScreen: true,
            lastActivatedAt: Date(),
            zOrderIndex: 0
        )
    }

    /// 非同期条件が成立するまで短時間ポーリング待機する
    /// - Parameters:
    ///   - timeout: 待機上限時間
    ///   - condition: 成立判定クロージャ
    @MainActor
    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        var attempts = 0
        // 並列実行時に MainActor が一時混雑しても最低限の切り替え機会を確保してからタイムアウト判定する
        while !condition() && (attempts < 20 || ContinuousClock.now < deadline) {
            attempts += 1
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
