import AppKit
import Foundation
import Testing
@testable import WintchCore

/// キャプチャ除外ルール（検証・照合・永続化・SettingsViewModel・WindowCaptureService・SwitcherViewModel・AppCoordinator・5言語対応）のテストスイート
@Suite("キャプチャ除外ルール (CaptureExclusion) テスト")
struct CaptureExclusionTests {
    /// テスト用の小さなダミー NSImage を生成する
    /// - Returns: 8x8 の単色 NSImage
    @MainActor
    private static func makeDummyImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 8, height: 8))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 8, height: 8).fill()
        image.unlockFocus()
        return image
    }

    // MARK: - Domain: バリデーションと正規表現照合

    /// 双方空欄・構文不正・重複・編集時自身除外の各バリデーション条件を検証する
    @Test("CaptureExclusionRuleValidator が空欄・不正正規表現・重複・編集時自身除外を正確に検証する")
    func validatesRuleInputsAndDuplicates() {
        let existingRule = CaptureExclusionRule(
            appNamePattern: "1Password",
            windowTitlePattern: ""
        )
        let bothConditionRule = CaptureExclusionRule(
            appNamePattern: "Google Chrome",
            windowTitlePattern: "Private|シークレット"
        )
        let existing = [existingRule, bothConditionRule]

        // 両方空・空白のみは不可
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "",
                windowTitlePattern: "",
                existingRules: existing
            ) == .bothPatternsEmpty
        )
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "   ",
                windowTitlePattern: "\n\t",
                existingRules: existing
            ) == .bothPatternsEmpty
        )

        // 不正な正規表現は安全に拒否される
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "[unclosed",
                windowTitlePattern: "",
                existingRules: existing
            ) == .invalidAppNameRegex
        )
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "Safari",
                windowTitlePattern: "(unclosed",
                existingRules: existing
            ) == .invalidWindowTitleRegex
        )

        // 重複は拒否される（空白のみは空文字へ正規化されて比較される）
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "1Password",
                windowTitlePattern: "   ",
                existingRules: existing
            ) == .duplicateRule
        )

        // 編集時に自分自身の ID を除外した場合は同一パターンでも保存許可される
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "1Password",
                windowTitlePattern: "",
                existingRules: existing,
                excludingRuleID: existingRule.id
            ) == nil
        )

        // 別ルールとの重複は編集時でも拒否される
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "Google Chrome",
                windowTitlePattern: "Private|シークレット",
                existingRules: existing,
                excludingRuleID: existingRule.id
            ) == .duplicateRule
        )

        // 正常な新規パターンは通過する
        #expect(
            CaptureExclusionRuleValidator.validate(
                appNamePattern: "",
                windowTitlePattern: "Incognito|プライベート",
                existingRules: existing
            ) == nil
        )
    }

    /// 単体条件・AND 条件・部分一致・大文字小文字非区別・正規表現オプション・空タイトル生照合・無効フラグ・破損パターン耐性を検証する
    @Test("CaptureExclusionMatcher がすべての照合条件と安全フォールバックを仕様どおりに処理する")
    func matcherEvaluatesAllMatchingRulesSafely() {
        let rules: [CaptureExclusionRule] = [
            // アプリ名のみ（部分一致・大文字小文字非区別）
            CaptureExclusionRule(appNamePattern: "1password", windowTitlePattern: "", isEnabled: true),
            // ウィンドウ名のみ
            CaptureExclusionRule(appNamePattern: "", windowTitlePattern: "Private|シークレット", isEnabled: true),
            // 両方指定（AND 条件）
            CaptureExclusionRule(appNamePattern: "^Safari$", windowTitlePattern: "(?-i)SecretVault", isEnabled: true),
            // 無効化されているルール
            CaptureExclusionRule(appNamePattern: "Terminal", windowTitlePattern: "", isEnabled: false),
            // 永続データ破損を想定した不正正規表現（片方有効・片方不正でも暴発せず安全に無視されること）
            CaptureExclusionRule(appNamePattern: "Finder", windowTitlePattern: "[broken", isEnabled: true),
            // 双方空欄の破損ルール
            CaptureExclusionRule(appNamePattern: "  ", windowTitlePattern: "", isEnabled: true),
        ]

        let matcher = CaptureExclusionMatcher(rules: rules)
        #expect(matcher.hasActiveRules == true)

        // アプリ名のみ一致（大文字小文字非区別・部分一致）
        #expect(matcher.isExcluded(applicationName: "1Password 8", windowTitle: "All Items") == true)

        // ウィンドウ名のみ一致（日本語・英語双方の部分一致）
        #expect(matcher.isExcluded(applicationName: "Google Chrome", windowTitle: "銀行 - シークレットモード") == true)
        #expect(matcher.isExcluded(applicationName: "Firefox", windowTitle: "private browsing") == true)

        // AND 条件：両方一致時のみ除外、片方のみ・(?-i) の大文字小文字不一致は除外しない
        #expect(matcher.isExcluded(applicationName: "Safari", windowTitle: "My SecretVault") == true)
        #expect(matcher.isExcluded(applicationName: "Safari", windowTitle: "My secretvault") == false)
        #expect(matcher.isExcluded(applicationName: "Safari Technology Preview", windowTitle: "My SecretVault") == false)
        #expect(matcher.isExcluded(applicationName: "Safari", windowTitle: "Apple") == false)

        // 無効ルールはスキップ
        #expect(matcher.isExcluded(applicationName: "Terminal", windowTitle: "zsh") == false)

        // 破損パターン（Finder + [broken）はルール全体が無視され、Finder が誤って除外されない
        #expect(matcher.isExcluded(applicationName: "Finder", windowTitle: "Documents") == false)

        // 空タイトルウィンドウは表示補助テキスト「(タイトルなし)」ではなく生の空文字 "" に対して照合される
        let untitledMatcher = CaptureExclusionMatcher(rules: [
            CaptureExclusionRule(appNamePattern: "", windowTitlePattern: "タイトルなし|Untitled"),
        ])
        let emptyTitleEntry = WindowEntry(
            id: "empty-title",
            cgWindowID: 100,
            pid: 10,
            applicationName: "Preview",
            windowTitle: ""
        )
        #expect(untitledMatcher.isExcluded(emptyTitleEntry) == false)

        let rawEmptyMatcher = CaptureExclusionMatcher(rules: [
            CaptureExclusionRule(appNamePattern: "", windowTitlePattern: "^$"),
        ])
        #expect(rawEmptyMatcher.isExcluded(emptyTitleEntry) == true)
    }

    // MARK: - Services: PreferencesStore 永続化

    /// PreferencesStore での未保存空配列・JSON 永続化と復元・破損データ時の安全フォールバックを検証する
    @Test("PreferencesStore がキャプチャ除外ルールを UserDefaults に JSON 永続化・復元し破損時は空配列へフォールバックする")
    func preferencesStorePersistsCaptureExclusionRules() {
        let suiteName = "dev.wintch.tests.captureExclusion.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)
        defaults?.removePersistentDomain(forName: suiteName)
        defer { defaults?.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(suiteName: suiteName)
        // 初期状態は空（プリセットなし）
        #expect(store.loadCaptureExclusionRules().isEmpty)

        let rules = [
            CaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: "", isEnabled: true),
            CaptureExclusionRule(appNamePattern: "Chrome", windowTitlePattern: "Incognito", isEnabled: false),
        ]
        store.saveCaptureExclusionRules(rules)

        #expect(defaults?.data(forKey: "dev.wintch.captureExclusionRules") != nil)
        #expect(store.loadCaptureExclusionRules() == rules)

        // 破損データが入っている場合もクラッシュせず空配列を返す
        defaults?.set(Data("invalid-json".utf8), forKey: "dev.wintch.captureExclusionRules")
        #expect(store.loadCaptureExclusionRules().isEmpty)
    }

    // MARK: - Services: WindowCaptureService 二段構え除外・対象選定・キャッシュ破棄

    /// WindowCaptureService のメタデータ除外抽出・selectShareableCaptureTargets 最優先スキップ・ルール更新時キャッシュ破棄を検証する
    @Test("WindowCaptureService がメタデータ判定・最優先スキップ・ルール変更時キャッシュ破棄を正しく実行する")
    @MainActor
    func windowCaptureServiceExcludesMatchedWindowsAndClearsCacheOnRuleUpdate() {
        let rules = [
            CaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: ""),
            CaptureExclusionRule(appNamePattern: "", windowTitlePattern: "Private|シークレット"),
        ]
        let matcher = CaptureExclusionMatcher(rules: rules)

        // 1. SCWindow 相当のメタデータから除外対象 ID を正確に抽出できること
        let metadataByID: [UInt32: (applicationName: String, windowTitle: String)] = [
            10: (applicationName: "1Password", windowTitle: "Vault"),
            20: (applicationName: "Safari", windowTitle: "Apple"),
            30: (applicationName: "Google Chrome", windowTitle: "口座 - シークレット"),
            40: (applicationName: "Notes", windowTitle: ""),
        ]
        let excludedIDs = WindowCaptureService.excludedWindowIDs(from: metadataByID, matcher: matcher)
        #expect(excludedIDs == Set([10, 30]))

        // 2. selectShareableCaptureTargets で画面表示中であっても除外対象が最優先でスキップされること
        let selection = WindowCaptureService.selectShareableCaptureTargets(
            requestedWindowIDs: [10, 20, 30, 40],
            isOnScreenByID: [10: true, 20: true, 30: true, 40: false],
            isCached: { _ in false },
            onScreenOnly: false,
            stageManagerShelfWindowIDs: [],
            excludedWindowIDs: excludedIDs
        )
        #expect(selection.orderedWindowIDs == [20, 40])
        #expect(selection.onScreenCount == 1)
        #expect(selection.offScreenCount == 1)
        #expect(selection.skippedExcludedCount == 2)

        // 3. updateExclusionRules で既存メモリキャッシュが即時破棄されること
        let service = WindowCaptureService()
        let dummyImage = Self.makeDummyImage()
        service.storeInCache(dummyImage, for: 10)
        service.storeInCache(dummyImage, for: 20)
        #expect(service.hasCachedThumbnail(for: 10) == true)
        #expect(service.hasCachedThumbnail(for: 20) == true)

        // 同一ルール（初期の空配列）再適用では不要な破棄を行わない
        service.updateExclusionRules([])
        #expect(service.hasCachedThumbnail(for: 10) == true)

        // ルール変更時は全キャッシュが即時破棄される
        service.updateExclusionRules(rules)
        #expect(service.hasCachedThumbnail(for: 10) == false)
        #expect(service.hasCachedThumbnail(for: 20) == false)
    }

    // MARK: - ViewModel: SettingsViewModel CRUD・バリデーション・最小権限維持

    /// SettingsViewModel でルール追加・編集・有効/無効切替・削除・エラー言語切替・非キャプチャ時の最小権限維持を検証する
    @Test("SettingsViewModel で除外ルールの CRUD・検証エラー即時多言語反映・非キャプチャ時ゼロ権限アクセスが保たれる")
    @MainActor
    func settingsViewModelManagesRulesWithoutTouchingScreenRecordingInNonCaptureMode() {
        let store = MockPreferencesStore()
        let screenRecording = MockScreenRecordingPermissionService()
        let viewModel = SettingsViewModel(
            preferencesStore: store,
            hotKeyMonitor: MockHotKeyMonitor(),
            launchAtLoginService: MockLaunchAtLoginService(),
            permissionService: MockAccessibilityPermissionService(),
            screenRecordingPermissionService: screenRecording,
            preferredLanguagesProvider: { ["ja-JP"] }
        )

        var notifiedRulesHistory: [[CaptureExclusionRule]] = []
        viewModel.onCaptureExclusionRulesChanged = { rules in
            notifiedRulesHistory.append(rules)
        }

        // 双方非キャプチャ状態で「キャプチャ」タブを開き操作しても画面収録権限 API を一切呼ばない
        #expect(viewModel.usesCaptureDisplayStyle == false)
        viewModel.selectTab(.capture)
        #expect(viewModel.selectedTab == .capture)
        #expect(viewModel.captureExclusionRules.isEmpty)

        // 空欄送信はブロックされ、言語切替でエラー文言も即時追従する
        #expect(viewModel.submitCaptureExclusionRuleDraft() == false)
        #expect(viewModel.captureExclusionValidationError == AppStrings.japanese.settingsCaptureRuleErrorBothEmpty)
        viewModel.updateAppLanguage(.english)
        #expect(viewModel.captureExclusionValidationError == AppStrings.english.settingsCaptureRuleErrorBothEmpty)
        viewModel.updateAppLanguage(.japanese)

        // 不正正規表現はブロックされる
        viewModel.updateDraftCaptureExclusionAppNamePattern("[unclosed")
        #expect(viewModel.captureExclusionValidationError == nil)
        #expect(viewModel.submitCaptureExclusionRuleDraft() == false)
        #expect(viewModel.captureExclusionValidationError == AppStrings.japanese.settingsCaptureRuleErrorInvalidAppNameRegex)

        // 正常追加でドラフトがクリアされ、永続化・通知される
        viewModel.updateDraftCaptureExclusionAppNamePattern("1Password")
        viewModel.updateDraftCaptureExclusionWindowTitlePattern("   ")
        #expect(viewModel.submitCaptureExclusionRuleDraft() == true)
        #expect(viewModel.draftCaptureExclusionAppNamePattern.isEmpty)
        #expect(viewModel.draftCaptureExclusionWindowTitlePattern.isEmpty)
        #expect(viewModel.captureExclusionRules.count == 1)
        let firstID = viewModel.captureExclusionRules[0].id
        #expect(viewModel.captureExclusionRules[0].appNamePattern == "1Password")
        #expect(viewModel.captureExclusionRules[0].windowTitlePattern.isEmpty)
        #expect(viewModel.captureExclusionRules[0].isEnabled == true)
        #expect(store.storedCaptureExclusionRules == viewModel.captureExclusionRules)
        #expect(notifiedRulesHistory.count == 1)

        // 重複追加はブロックされる
        #expect(viewModel.addCaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: "") == false)
        #expect(viewModel.captureExclusionValidationError == AppStrings.japanese.settingsCaptureRuleErrorDuplicate)

        // 編集開始〜更新
        viewModel.beginEditingCaptureExclusionRule(id: firstID)
        #expect(viewModel.isEditingCaptureExclusionRule == true)
        #expect(viewModel.draftCaptureExclusionAppNamePattern == "1Password")
        viewModel.updateDraftCaptureExclusionWindowTitlePattern("Vault")
        #expect(viewModel.submitCaptureExclusionRuleDraft() == true)
        #expect(viewModel.isEditingCaptureExclusionRule == false)
        #expect(viewModel.captureExclusionRules[0].windowTitlePattern == "Vault")
        #expect(notifiedRulesHistory.count == 2)

        // 有効/無効切替
        viewModel.setCaptureExclusionRuleEnabled(id: firstID, isEnabled: false)
        #expect(viewModel.captureExclusionRules[0].isEnabled == false)
        #expect(notifiedRulesHistory.count == 3)

        // 編集中に対象を削除すると編集モードも安全に解除される
        viewModel.beginEditingCaptureExclusionRule(id: firstID)
        #expect(viewModel.isEditingCaptureExclusionRule == true)
        viewModel.deleteCaptureExclusionRule(id: firstID)
        #expect(viewModel.captureExclusionRules.isEmpty)
        #expect(viewModel.isEditingCaptureExclusionRule == false)
        #expect(notifiedRulesHistory.count == 4)

        // refreshStatus を呼んでも非キャプチャのままなので画面収録権限は一切確認・要求されない
        viewModel.refreshStatus()
        #expect(screenRecording.currentStatusCallCount == 0)
        #expect(screenRecording.requestPermissionCallCount == 0)
        #expect(screenRecording.openSystemSettingsCallCount == 0)
    }

    // MARK: - ViewModel / Coordinator: キャプチャ抑止・キャッシュ即時破棄・ステージマネージャライブ前面表示維持

    /// 除外一致ウィンドウはキャプチャ取得・キャッシュ参照されない一方、一覧表示と切り替えは維持され、ルール追加時に既存キャッシュが即時破棄されることを検証する
    @Test("SwitcherViewModel が除外一致ウィンドウのキャプチャ・キャッシュ参照を抑止しルール変更時にキャッシュを即時破棄する")
    @MainActor
    func switcherViewModelSkipsExcludedWindowsAndClearsCacheOnRuleChange() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let screenRecording = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        let excludedImage = Self.makeDummyImage()
        let allowedImage = Self.makeDummyImage()
        captureService.cachedThumbnails = [101: excludedImage, 102: allowedImage]
        captureService.stubbedAsyncThumbnails = [101: excludedImage, 102: allowedImage]

        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w-101",
                cgWindowID: 101,
                pid: 10,
                applicationName: "1Password",
                title: "Vault",
                bounds: WindowBounds(x: 0, y: 0, width: 800, height: 600),
                isOnScreen: true,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "w-102",
                cgWindowID: 102,
                pid: 20,
                applicationName: "Safari",
                title: "Apple",
                bounds: WindowBounds(x: 50, y: 50, width: 900, height: 700),
                isOnScreen: true,
                zOrderIndex: 1
            ),
        ]

        let initialRule = CaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: "")
        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: captureService,
            normalDisplayStyle: .capture,
            launcherDisplayStyle: .capture,
            isNormalSwitcherGroupedByApp: false,
            captureExclusionRules: [initialRule],
            normalPanelPresentationDelay: .zero
        )

        // 初期ルールがキャプチャサービスにも同期済みであること
        #expect(captureService.currentExclusionRules == [initialRule])

        // 通常スイッチャーを起動しても、除外対象ウィンドウは一覧に残るがキャッシュ参照もキャプチャ要求もされない
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(30))

        #expect(viewModel.entries.count == 2)
        let passwordEntry = viewModel.entries.first(where: { $0.cgWindowID == 101 })!
        let safariEntry = viewModel.entries.first(where: { $0.cgWindowID == 102 })!
        #expect(viewModel.thumbnail(for: passwordEntry) == nil)
        #expect(viewModel.thumbnail(for: safariEntry) != nil)
        #expect(!captureService.cachedThumbnailLookupOrder.contains(101))
        #expect(captureService.capturedRequestWindowIDs.last == [102])

        // 最前面が除外対象のため sourceWindowIDForCapture も nil を返す
        #expect(
            SwitcherViewModel.sourceWindowIDForCapture(
                from: viewModel.entries,
                excluding: CaptureExclusionMatcher(rules: [initialRule])
            ) == nil
        )

        // Safari も除外するルールを追加すると即座にメモリキャッシュと画面保持サムネイルが破棄される
        let clearCountBefore = captureService.clearCacheCallCount
        let updatedRules = [
            initialRule,
            CaptureExclusionRule(appNamePattern: "Safari", windowTitlePattern: ""),
        ]
        viewModel.updateCaptureExclusionRules(updatedRules)
        #expect(captureService.clearCacheCallCount == clearCountBefore + 1)
        #expect(captureService.cachedThumbnails.isEmpty)
        #expect(viewModel.thumbnail(for: safariEntry) == nil)
        #expect(captureService.currentExclusionRules == updatedRules)

        // 選択確定によるウィンドウアクティブ化自体は通常どおり機能する
        viewModel.selectAndActivate(at: 0)
        #expect(windowService.activatedWindows.last?.cgWindowID == 101)

        // 検索ランチャー（キャプチャ表示型）でも同様に除外対象は一覧に残るがキャプチャ・キャッシュされない
        captureService.capturedRequestWindowIDs.removeAll()
        captureService.cachedThumbnails = [101: excludedImage, 102: allowedImage]
        viewModel.updateCaptureExclusionRules([initialRule])
        captureService.cachedThumbnails = [101: excludedImage, 102: allowedImage]
        viewModel.handleHotKeyEvent(.launcherTriggerPressed)
        try? await Task.sleep(for: .milliseconds(30))

        #expect(viewModel.mode == .launcher)
        #expect(viewModel.entries.count == 2)
        let launcherPasswordEntry = viewModel.entries.first(where: { $0.cgWindowID == 101 })!
        let launcherSafariEntry = viewModel.entries.first(where: { $0.cgWindowID == 102 })!
        #expect(viewModel.thumbnail(for: launcherPasswordEntry) == nil)
        #expect(viewModel.thumbnail(for: launcherSafariEntry) != nil)
        #expect(captureService.capturedRequestWindowIDs.last == [102])
    }

    /// ステージマネージャ型の通常スイッチャーで現在スペース表示中の除外対象ウィンドウを選択した際、キャプチャは抑止しつつ既存のライブ前面表示が維持されることを検証する
    @Test("ステージマネージャ型の通常スイッチャーで除外対象ウィンドウのライブ前面表示挙動が維持される")
    @MainActor
    func stageManagerLivePreviewRemainsActiveForCaptureExcludedWindow() async {
        let windowService = MockWindowService()
        let hotKeyMonitor = MockHotKeyMonitor()
        let permissionService = MockAccessibilityPermissionService()
        let screenRecording = MockScreenRecordingPermissionService()
        let captureService = MockWindowCaptureService()

        windowService.stubbedCandidates = [
            RawWindowCandidate(
                id: "w-1",
                cgWindowID: 201,
                pid: 10,
                applicationName: "Safari",
                title: "Docs",
                bounds: WindowBounds(x: 0, y: 0, width: 900, height: 700),
                isOnScreen: true,
                zOrderIndex: 0
            ),
            RawWindowCandidate(
                id: "w-2",
                cgWindowID: 202,
                pid: 20,
                applicationName: "1Password",
                title: "Secret",
                bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600),
                isOnScreen: true,
                zOrderIndex: 1
            ),
        ]
        captureService.stubbedAsyncThumbnails = [
            201: Self.makeDummyImage(),
            202: Self.makeDummyImage(),
        ]

        let viewModel = SwitcherViewModel(
            windowService: windowService,
            hotKeyMonitor: hotKeyMonitor,
            permissionService: permissionService,
            iconProvider: MockIconProvider(),
            screenRecordingPermissionService: screenRecording,
            windowCaptureService: captureService,
            normalDisplayStyle: .stageManager,
            isNormalSwitcherGroupedByApp: false,
            captureExclusionRules: [CaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: "")],
            stageManagerPreviewDebounceDuration: .zero,
            normalPanelPresentationDelay: .zero
        )

        // Option + Tab 起動時、初期選択は 2 番目（除外対象の 1Password、現在スペース表示中）
        viewModel.handleHotKeyEvent(.triggerPressed(isShiftPressed: false))
        try? await Task.sleep(for: .milliseconds(30))

        #expect(viewModel.selectedIndex == 1)
        let excludedEntry = viewModel.entries[1]
        #expect(excludedEntry.applicationName == "1Password")
        // キャプチャは抑止されスケルトン（nil）となる
        #expect(viewModel.thumbnail(for: excludedEntry) == nil)
        #expect(captureService.capturedRequestWindowIDs.last == [201])
        // 一方でライブ前面表示（previewWindow）は現行挙動どおり実行される
        #expect(windowService.previewedWindows.map(\.id) == ["w-2"])
    }

    /// AppCoordinator で設定画面からのルール変更が SwitcherViewModel・WindowCaptureService へ即時伝搬し、起動時にも復元されることを検証する
    @Test("AppCoordinator がキャプチャ除外ルールの起動時復元と設定変更の即時伝搬・タイトル同期を行う")
    @MainActor
    func appCoordinatorWiresCaptureExclusionRulesAndCaptureTabTitle() {
        let store = MockPreferencesStore()
        let savedRule = CaptureExclusionRule(appNamePattern: "1Password", windowTitlePattern: "")
        store.storedCaptureExclusionRules = [savedRule]
        store.storedNormalDisplayStyle = .capture

        let captureService = MockWindowCaptureService()
        captureService.cachedThumbnails[301] = Self.makeDummyImage()
        let presenter = MockWindowFrontPresenter()

        let coordinator = AppCoordinator(
            windowService: MockWindowService(),
            hotKeyMonitor: MockHotKeyMonitor(),
            permissionService: MockAccessibilityPermissionService(),
            preferencesStore: store,
            launchAtLoginService: MockLaunchAtLoginService(),
            iconProvider: MockIconProvider(),
            installedAppService: MockInstalledAppService(),
            screenRecordingPermissionService: MockScreenRecordingPermissionService(),
            windowCaptureService: captureService,
            windowFrontPresenter: presenter,
            preferredLanguagesProvider: { ["ja-JP"] }
        )

        // 初期化時点で保存済みルールが設定・スイッチャー・キャプチャサービスへ復元される
        #expect(coordinator.captureExclusionRules == [savedRule])
        #expect(coordinator.switcherViewModel.captureExclusionRules == [savedRule])
        #expect(captureService.currentExclusionRules == [savedRule])

        // 設定ウィンドウのタブを「キャプチャ」へ切り替えるとタイトルが即時同期し、言語変更にも追従する
        coordinator.openSettings()
        let settingsWindow = presenter.presentedWindows.last!
        coordinator.settingsViewModel.selectTab(.capture)
        #expect(settingsWindow.title == SettingsTab.capture.title(in: .japanese))
        coordinator.updateAppLanguage(.english)
        #expect(settingsWindow.title == SettingsTab.capture.title(in: .english))

        // 設定画面からルールを追加すると SwitcherViewModel・WindowCaptureService へ即時伝搬しキャッシュがクリアされる
        let clearCountBefore = captureService.clearCacheCallCount
        #expect(
            coordinator.settingsViewModel.addCaptureExclusionRule(
                appNamePattern: "",
                windowTitlePattern: "Private"
            ) == true
        )
        #expect(coordinator.switcherViewModel.captureExclusionRules.count == 2)
        #expect(captureService.currentExclusionRules.count == 2)
        #expect(captureService.clearCacheCallCount == clearCountBefore + 1)
        #expect(captureService.cachedThumbnails.isEmpty)
    }

    /// 検証エラー種別を含む新規ローカライズ文言が 5 言語すべてで非空であることを検証する
    @Test("CaptureExclusionRuleValidationError の全エラー文言と SettingsTab.capture が 5 言語で非空である")
    func validationErrorsAndCaptureTabAreLocalizedInAllFiveLanguages() {
        let allErrors: [CaptureExclusionRuleValidationError] = [
            .bothPatternsEmpty,
            .invalidAppNameRegex,
            .invalidWindowTitleRegex,
            .duplicateRule,
        ]
        for language in ResolvedAppLanguage.allCases {
            #expect(!SettingsTab.capture.title(in: language).isEmpty)
            for error in allErrors {
                #expect(!error.message(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
