import Foundation

/// UserDefaults を利用してショートカット設定を永続化するストア実装
public final class PreferencesStore: PreferencesStoring {
    /// 通常スイッチャー設定の永続化に使用する UserDefaults キー
    private static let shortcutKey = "dev.wintch.shortcutPreference"

    /// ランチャー設定の永続化に使用する UserDefaults キー
    private static let launcherShortcutKey = "dev.wintch.launcherShortcutPreference"

    /// 通常スイッチャー表示形式の永続化に使用する UserDefaults キー
    private static let normalDisplayStyleKey = "dev.wintch.normalDisplayStyle"

    /// 検索ランチャー表示形式の永続化に使用する UserDefaults キー
    private static let launcherDisplayStyleKey = "dev.wintch.launcherDisplayStyle"

    /// 通常スイッチャーのステージマネージャ表示位置の永続化に使用する UserDefaults キー
    private static let normalStageManagerPositionKey = "dev.wintch.normalStageManagerPosition"

    /// 検索ランチャーのステージマネージャ表示位置の永続化に使用する UserDefaults キー
    private static let launcherStageManagerPositionKey = "dev.wintch.launcherStageManagerPosition"

    /// 通常スイッチャーのアプリグルーピング設定の永続化に使用する UserDefaults キー
    private static let groupNormalSwitcherByAppKey = "dev.wintch.groupNormalSwitcherByApp"

    /// ファイルドラッグ中の Tab キー単独起動設定の永続化に使用する UserDefaults キー
    private static let dragTabSwitcherEnabledKey = "dev.wintch.dragTabSwitcherEnabled"

    /// 検索ランチャーのアプリグルーピング設定の永続化に使用する UserDefaults キー
    private static let groupLauncherByAppKey = "dev.wintch.groupLauncherByApp"

    /// 通常スイッチャーの「現在の操作スペースのみ表示」設定の永続化に使用する UserDefaults キー
    private static let normalSwitcherCurrentSpaceOnlyKey = "dev.wintch.normalSwitcherCurrentSpaceOnly"

    /// 検索ランチャーの「現在の操作スペースのみ表示」設定の永続化に使用する UserDefaults キー
    private static let launcherCurrentSpaceOnlyKey = "dev.wintch.launcherCurrentSpaceOnly"

    /// アプリの表示言語設定の永続化に使用する UserDefaults キー
    private static let appLanguageKey = "dev.wintch.appLanguage"

    /// ウィンドウタイトルの省略位置設定の永続化に使用する UserDefaults キー
    private static let windowTitleTruncationModeKey = "dev.wintch.windowTitleTruncationMode"

    /// 通知バッジ表示設定の永続化に使用する UserDefaults キー
    private static let showNotificationBadgesKey = "dev.wintch.showNotificationBadges"

    /// 起動時のバージョンアップ自動チェック設定の永続化に使用する UserDefaults キー
    private static let autoCheckForUpdatesKey = "dev.wintch.autoCheckForUpdates"

    /// スキップ済みアップデートバージョンの永続化に使用する UserDefaults キー
    private static let skippedUpdateVersionKey = "dev.wintch.skippedUpdateVersion"

    /// キャプチャ除外ルール一覧の永続化に使用する UserDefaults キー
    private static let captureExclusionRulesKey = "dev.wintch.captureExclusionRules"

    /// 使用する UserDefaults スイート名（nil の場合は standard）
    private let suiteName: String?

    /// PreferencesStore を初期化する
    /// - Parameter suiteName: テストや分離用の UserDefaults スイート名（通常は nil）
    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    /// 保存されている通常スイッチャーのショートカット設定を読み込む
    /// - Returns: 保存された設定（未保存または不正データの場合はデフォルトの Option + Tab）
    public func loadShortcut() -> ShortcutPreference {
        let defaults = resolveDefaults()
        guard let data = defaults.data(forKey: Self.shortcutKey),
              let decoded = try? JSONDecoder().decode(ShortcutPreference.self, from: data) else {
            return .default
        }
        return decoded
    }

    /// 通常スイッチャーのショートカット設定を保存する
    /// - Parameter preference: 保存するショートカット設定
    public func saveShortcut(_ preference: ShortcutPreference) {
        guard let data = try? JSONEncoder().encode(preference) else { return }
        resolveDefaults().set(data, forKey: Self.shortcutKey)
    }

    /// 保存されているランチャーのショートカット設定を読み込む
    /// - Returns: 保存されたランチャー設定（未保存または不正データの場合はデフォルトの Option + Space）
    public func loadLauncherShortcut() -> LauncherShortcutPreference {
        let defaults = resolveDefaults()
        guard let data = defaults.data(forKey: Self.launcherShortcutKey),
              let decoded = try? JSONDecoder().decode(LauncherShortcutPreference.self, from: data) else {
            return .default
        }
        return decoded
    }

    /// ランチャーのショートカット設定を保存する
    /// - Parameter preference: 保存するランチャーショートカット設定
    public func saveLauncherShortcut(_ preference: LauncherShortcutPreference) {
        guard let data = try? JSONEncoder().encode(preference) else { return }
        resolveDefaults().set(data, forKey: Self.launcherShortcutKey)
    }

    /// 保存されている通常スイッチャーの表示形式設定を読み込む
    /// - Returns: 保存された表示形式設定（未保存または不正値の場合はデフォルトの .list）
    public func loadNormalDisplayStyle() -> SwitcherDisplayStyle {
        guard let rawValue = resolveDefaults().string(forKey: Self.normalDisplayStyleKey),
              let style = SwitcherDisplayStyle(rawValue: rawValue) else {
            return .default
        }
        return style
    }

    /// 通常スイッチャーの表示形式設定を保存する
    /// - Parameter style: 保存する表示形式設定
    public func saveNormalDisplayStyle(_ style: SwitcherDisplayStyle) {
        resolveDefaults().set(style.rawValue, forKey: Self.normalDisplayStyleKey)
    }

    /// 保存されている検索ランチャーの表示形式設定を読み込む
    /// - Returns: 保存された検索ランチャー表示形式設定（未保存または不正値の場合はデフォルトの .list）
    public func loadLauncherDisplayStyle() -> LauncherDisplayStyle {
        guard let rawValue = resolveDefaults().string(forKey: Self.launcherDisplayStyleKey),
              let style = LauncherDisplayStyle(rawValue: rawValue) else {
            return .default
        }
        return style
    }

    /// 検索ランチャーの表示形式設定を保存する
    /// - Parameter style: 保存する検索ランチャー表示形式設定
    public func saveLauncherDisplayStyle(_ style: LauncherDisplayStyle) {
        resolveDefaults().set(style.rawValue, forKey: Self.launcherDisplayStyleKey)
    }

    /// 保存されている通常スイッチャーのステージマネージャ表示位置設定を読み込む
    /// - Returns: 保存された配置位置設定（未保存または不正値の場合はデフォルトの .left）
    public func loadNormalStageManagerPosition() -> StageManagerPosition {
        guard let rawValue = resolveDefaults().string(forKey: Self.normalStageManagerPositionKey),
              let position = StageManagerPosition(rawValue: rawValue) else {
            return .default
        }
        return position
    }

    /// 通常スイッチャーのステージマネージャ表示位置設定を保存する
    /// - Parameter position: 保存する配置位置設定
    public func saveNormalStageManagerPosition(_ position: StageManagerPosition) {
        resolveDefaults().set(position.rawValue, forKey: Self.normalStageManagerPositionKey)
    }

    /// 保存されている検索ランチャーのステージマネージャ表示位置設定を読み込む
    /// - Returns: 保存された配置位置設定（未保存または不正値の場合はデフォルトの .left）
    public func loadLauncherStageManagerPosition() -> StageManagerPosition {
        guard let rawValue = resolveDefaults().string(forKey: Self.launcherStageManagerPositionKey),
              let position = StageManagerPosition(rawValue: rawValue) else {
            return .default
        }
        return position
    }

    /// 検索ランチャーのステージマネージャ表示位置設定を保存する
    /// - Parameter position: 保存する配置位置設定
    public func saveLauncherStageManagerPosition(_ position: StageManagerPosition) {
        resolveDefaults().set(position.rawValue, forKey: Self.launcherStageManagerPositionKey)
    }

    /// 保存されている通常スイッチャーのアプリグルーピング設定を読み込む
    /// - Returns: 保存された設定値（キー未保存時はデフォルトの true）
    public func loadGroupNormalSwitcherByApp() -> Bool {
        let defaults = resolveDefaults()
        // UserDefaults.bool(forKey:) は未保存時に false を返すため、キー存在確認でデフォルト true を保証する
        guard defaults.object(forKey: Self.groupNormalSwitcherByAppKey) != nil else {
            return true
        }
        return defaults.bool(forKey: Self.groupNormalSwitcherByAppKey)
    }

    /// 通常スイッチャーのアプリグルーピング設定を保存する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func saveGroupNormalSwitcherByApp(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.groupNormalSwitcherByAppKey)
    }

    /// 保存されているファイルドラッグ中の Tab 起動設定を読み込む
    /// - Returns: 保存された設定値（キー未保存時はデフォルトの true）
    public func loadDragTabSwitcherEnabled() -> Bool {
        let defaults = resolveDefaults()
        // UserDefaults.bool(forKey:) は未保存時に false を返すため、キー存在確認でデフォルト true を保証する
        guard defaults.object(forKey: Self.dragTabSwitcherEnabledKey) != nil else {
            return true
        }
        return defaults.bool(forKey: Self.dragTabSwitcherEnabledKey)
    }

    /// ファイルドラッグ中の Tab 起動設定を保存する
    /// - Parameter enabled: 有効にする場合は true
    public func saveDragTabSwitcherEnabled(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.dragTabSwitcherEnabledKey)
    }

    /// 保存されている検索ランチャーのアプリグルーピング設定を読み込む
    /// - Returns: 保存された設定値（キー未保存時はデフォルトの true）
    public func loadGroupLauncherByApp() -> Bool {
        let defaults = resolveDefaults()
        // UserDefaults.bool(forKey:) は未保存時に false を返すため、キー存在確認でデフォルト true を保証する
        guard defaults.object(forKey: Self.groupLauncherByAppKey) != nil else {
            return true
        }
        return defaults.bool(forKey: Self.groupLauncherByAppKey)
    }

    /// 検索ランチャーのアプリグルーピング設定を保存する
    /// - Parameter enabled: アプリごとにグルーピングする場合は true
    public func saveGroupLauncherByApp(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.groupLauncherByAppKey)
    }

    /// 保存されている通常スイッチャーの「現在の操作スペースのみ表示」設定を読み込む
    /// - Returns: 現在の操作スペースのみ表示する場合は true（未保存時はデフォルトの false）
    public func loadNormalSwitcherCurrentSpaceOnly() -> Bool {
        resolveDefaults().bool(forKey: Self.normalSwitcherCurrentSpaceOnlyKey)
    }

    /// 通常スイッチャーの「現在の操作スペースのみ表示」設定を保存する
    /// - Parameter enabled: 現在の操作スペースのみ表示する場合は true
    public func saveNormalSwitcherCurrentSpaceOnly(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.normalSwitcherCurrentSpaceOnlyKey)
    }

    /// 保存されている検索ランチャーの「現在の操作スペースのみ表示」設定を読み込む
    /// - Returns: 現在の操作スペースのみ表示する場合は true（未保存時はデフォルトの false）
    public func loadLauncherCurrentSpaceOnly() -> Bool {
        resolveDefaults().bool(forKey: Self.launcherCurrentSpaceOnlyKey)
    }

    /// 検索ランチャーの「現在の操作スペースのみ表示」設定を保存する
    /// - Parameter enabled: 現在の操作スペースのみ表示する場合は true
    public func saveLauncherCurrentSpaceOnly(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.launcherCurrentSpaceOnlyKey)
    }

    /// 保存されているアプリの表示言語設定を読み込む
    /// - Returns: 保存された言語設定（未保存または不正値時はデフォルトの .system）
    public func loadAppLanguage() -> AppLanguage {
        guard let rawValue = resolveDefaults().string(forKey: Self.appLanguageKey),
              let language = AppLanguage(rawValue: rawValue) else {
            return .default
        }
        return language
    }

    /// アプリの表示言語設定を保存する
    /// - Parameter language: 保存する言語設定
    public func saveAppLanguage(_ language: AppLanguage) {
        resolveDefaults().set(language.rawValue, forKey: Self.appLanguageKey)
    }

    /// 保存されているウィンドウタイトルの省略位置設定を読み込む
    /// - Returns: 保存された省略位置設定（未保存または不正値時はデフォルトの .middle）
    public func loadWindowTitleTruncationMode() -> WindowTitleTruncationMode {
        guard let rawValue = resolveDefaults().string(forKey: Self.windowTitleTruncationModeKey),
              let mode = WindowTitleTruncationMode(rawValue: rawValue) else {
            return .default
        }
        return mode
    }

    /// ウィンドウタイトルの省略位置設定を保存する
    /// - Parameter mode: 保存する省略位置設定
    public func saveWindowTitleTruncationMode(_ mode: WindowTitleTruncationMode) {
        resolveDefaults().set(mode.rawValue, forKey: Self.windowTitleTruncationModeKey)
    }

    /// 保存されている通知バッジ表示設定を読み込む
    /// - Returns: 通知バッジを表示する場合は true（キー未保存時はデフォルトの true）
    public func loadShowNotificationBadges() -> Bool {
        let defaults = resolveDefaults()
        // UserDefaults.bool(forKey:) は未保存時に false を返すため、キー存在確認でデフォルト true を保証する
        guard defaults.object(forKey: Self.showNotificationBadgesKey) != nil else {
            return true
        }
        return defaults.bool(forKey: Self.showNotificationBadgesKey)
    }

    /// 通知バッジ表示設定を保存する
    /// - Parameter enabled: 通知バッジを表示する場合は true
    public func saveShowNotificationBadges(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.showNotificationBadgesKey)
    }

    /// 保存されている起動時のバージョンアップ自動チェック設定を読み込む
    /// - Returns: 自動チェックを有効にする場合は true（未保存時はオプトイン原則に従いデフォルト false）
    public func loadAutoCheckForUpdates() -> Bool {
        resolveDefaults().bool(forKey: Self.autoCheckForUpdatesKey)
    }

    /// 起動時のバージョンアップ自動チェック設定を保存する
    /// - Parameter enabled: 自動チェックを有効にする場合は true
    public func saveAutoCheckForUpdates(_ enabled: Bool) {
        resolveDefaults().set(enabled, forKey: Self.autoCheckForUpdatesKey)
    }

    /// 保存されているスキップ対象バージョン文字列を読み込む
    /// - Returns: スキップ設定されているバージョン文字列（未保存・空文字時は nil）
    public func loadSkippedUpdateVersion() -> String? {
        guard let value = resolveDefaults().string(forKey: Self.skippedUpdateVersionKey) else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// スキップ対象バージョン文字列を保存する（nil または空文字の場合はキーを削除）
    /// - Parameter version: スキップするバージョン文字列
    public func saveSkippedUpdateVersion(_ version: String?) {
        let defaults = resolveDefaults()
        let trimmed = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Self.skippedUpdateVersionKey)
        } else {
            defaults.set(trimmed, forKey: Self.skippedUpdateVersionKey)
        }
    }

    /// 保存されているキャプチャ除外ルール一覧を読み込む
    /// - Returns: 保存されたキャプチャ除外ルール一覧（未保存または破損データ時は空配列）
    public func loadCaptureExclusionRules() -> [CaptureExclusionRule] {
        let defaults = resolveDefaults()
        guard let data = defaults.data(forKey: Self.captureExclusionRulesKey),
              let decoded = try? JSONDecoder().decode([CaptureExclusionRule].self, from: data) else {
            return []
        }
        return decoded
    }

    /// キャプチャ除外ルール一覧を保存する
    /// - Parameter rules: 保存するキャプチャ除外ルール一覧
    public func saveCaptureExclusionRules(_ rules: [CaptureExclusionRule]) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        resolveDefaults().set(data, forKey: Self.captureExclusionRulesKey)
    }

    /// 設定用の UserDefaults インスタンスを解決する
    /// - Returns: 対象の UserDefaults
    private func resolveDefaults() -> UserDefaults {
        if let suiteName {
            return UserDefaults(suiteName: suiteName) ?? .standard
        }
        return .standard
    }
}
