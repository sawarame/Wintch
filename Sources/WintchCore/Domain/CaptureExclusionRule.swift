import Foundation

/// キャプチャ除外対象ウィンドウを正規表現で定義するルールモデル
public struct CaptureExclusionRule: Identifiable, Codable, Equatable, Sendable {
    /// ルールを一意に識別する ID
    public let id: UUID

    /// アプリケーション名に対する正規表現パターン（空文字の場合は条件なし）
    public var appNamePattern: String

    /// ウィンドウタイトルに対する正規表現パターン（空文字の場合は条件なし）
    public var windowTitlePattern: String

    /// このルールを有効にするかどうか（既定値は true）
    public var isEnabled: Bool

    /// キャプチャ除外ルールを初期化する
    /// - Parameters:
    ///   - id: 一意識別子（既定値は新規 UUID）
    ///   - appNamePattern: アプリ名に対する正規表現パターン（既定値は空文字）
    ///   - windowTitlePattern: ウィンドウ名に対する正規表現パターン（既定値は空文字）
    ///   - isEnabled: ルールを有効にする場合は true（既定値は true）
    public init(
        id: UUID = UUID(),
        appNamePattern: String = "",
        windowTitlePattern: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.appNamePattern = appNamePattern
        self.windowTitlePattern = windowTitlePattern
        self.isEnabled = isEnabled
    }

    /// 空白文字のみの場合は空文字へ正規化したアプリ名パターンを返す
    public var normalizedAppNamePattern: String {
        Self.normalizePattern(appNamePattern)
    }

    /// 空白文字のみの場合は空文字へ正規化したウィンドウ名パターンを返す
    public var normalizedWindowTitlePattern: String {
        Self.normalizePattern(windowTitlePattern)
    }

    /// 空白文字のみのパターンを空文字へ正規化したルールを返す
    /// - Returns: 正規化済みのルール
    public func normalized() -> CaptureExclusionRule {
        CaptureExclusionRule(
            id: id,
            appNamePattern: normalizedAppNamePattern,
            windowTitlePattern: normalizedWindowTitlePattern,
            isEnabled: isEnabled
        )
    }

    /// 正規化後のアプリ名・ウィンドウ名パターンが別ルールと同一かどうかを判定する
    /// - Parameter other: 比較対象のルール
    /// - Returns: 両パターンが一致する場合は true
    public func hasSamePatterns(as other: CaptureExclusionRule) -> Bool {
        normalizedAppNamePattern == other.normalizedAppNamePattern
            && normalizedWindowTitlePattern == other.normalizedWindowTitlePattern
    }

    /// 単一パターン文字列を正規化する（空白・改行のみの場合は空文字、それ以外は正規表現の意図を保つため原文を維持）
    /// - Parameter rawPattern: 入力されたパターン文字列
    /// - Returns: 正規化済みパターン文字列
    public static func normalizePattern(_ rawPattern: String) -> String {
        rawPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : rawPattern
    }
}

/// キャプチャ除外ルールの入力検証エラー種別
public enum CaptureExclusionRuleValidationError: Equatable, Sendable {
    /// アプリ名・ウィンドウ名の双方とも空（空白のみ含む）
    case bothPatternsEmpty
    /// アプリ名の正規表現構文が不正
    case invalidAppNameRegex
    /// ウィンドウ名の正規表現構文が不正
    case invalidWindowTitleRegex
    /// 同一条件のルールがすでに登録済み
    case duplicateRule

    /// 指定言語でのユーザー向け検証エラーメッセージを返す
    /// - Parameter language: 表示対象の解決済み言語
    /// - Returns: ローカライズ済みエラーメッセージ
    public func message(in language: ResolvedAppLanguage) -> String {
        let strings = AppStrings(language: language)
        switch self {
        case .bothPatternsEmpty:
            return strings.settingsCaptureRuleErrorBothEmpty
        case .invalidAppNameRegex:
            return strings.settingsCaptureRuleErrorInvalidAppNameRegex
        case .invalidWindowTitleRegex:
            return strings.settingsCaptureRuleErrorInvalidWindowTitleRegex
        case .duplicateRule:
            return strings.settingsCaptureRuleErrorDuplicate
        }
    }
}

/// キャプチャ除外ルールの入力妥当性および重複を検証する純粋バリデータ
public enum CaptureExclusionRuleValidator {
    /// 入力されたアプリ名・ウィンドウ名パターンの妥当性と既存ルールとの重複を検証する
    /// - Parameters:
    ///   - appNamePattern: 入力されたアプリ名正規表現パターン
    ///   - windowTitlePattern: 入力されたウィンドウ名正規表現パターン
    ///   - existingRules: 既存の登録済みルール一覧
    ///   - excludingRuleID: 編集時に重複判定から除外する自分自身のルール ID（新規追加時は nil）
    /// - Returns: 問題がある場合はエラー種別、登録・保存可能な場合は nil
    public static func validate(
        appNamePattern: String,
        windowTitlePattern: String,
        existingRules: [CaptureExclusionRule],
        excludingRuleID: UUID? = nil
    ) -> CaptureExclusionRuleValidationError? {
        let normalizedApp = CaptureExclusionRule.normalizePattern(appNamePattern)
        let normalizedTitle = CaptureExclusionRule.normalizePattern(windowTitlePattern)

        // アプリ名・ウィンドウ名の双方が空（空白のみ含む）の場合は登録不可
        if normalizedApp.isEmpty && normalizedTitle.isEmpty {
            return .bothPatternsEmpty
        }

        if !normalizedApp.isEmpty && !isValidRegexPattern(normalizedApp) {
            return .invalidAppNameRegex
        }

        if !normalizedTitle.isEmpty && !isValidRegexPattern(normalizedTitle) {
            return .invalidWindowTitleRegex
        }

        let isDuplicate = existingRules.contains { existing in
            if let excludingRuleID, existing.id == excludingRuleID {
                return false
            }
            return existing.normalizedAppNamePattern == normalizedApp
                && existing.normalizedWindowTitlePattern == normalizedTitle
        }
        if isDuplicate {
            return .duplicateRule
        }

        return nil
    }

    /// 指定された文字列が `NSRegularExpression` として有効な正規表現かを判定する
    /// - Parameter pattern: 検証対象の正規表現パターン
    /// - Returns: コンパイル可能であれば true
    public static func isValidRegexPattern(_ pattern: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) != nil
    }
}

/// コンパイル済み正規表現を用いてウィンドウがキャプチャ除外対象かを高速判定するマッチャー
public struct CaptureExclusionMatcher: Sendable {
    /// コンパイル済みの単一除外ルール条件
    private struct CompiledRule: Sendable {
        /// アプリ名照合用正規表現（条件なしの場合は nil）
        let appNameRegex: NSRegularExpression?
        /// ウィンドウ名照合用正規表現（条件なしの場合は nil）
        let windowTitleRegex: NSRegularExpression?
    }

    /// ルール 0 件の空マッチャー
    public static let empty = CaptureExclusionMatcher(rules: [])

    /// 有効かつコンパイルに成功したルール一覧
    private let compiledRules: [CompiledRule]

    /// 判定対象となる有効ルールが 1 件以上存在するかどうか
    public var hasActiveRules: Bool {
        !compiledRules.isEmpty
    }

    /// 除外ルール一覧からコンパイル済みマッチャーを構築する
    /// - Note: 無効（`isEnabled == false`）・双方空欄・構文不正なパターンを含むルールはクラッシュさせず安全に無視する
    /// - Parameter rules: 評価対象のキャプチャ除外ルール一覧
    public init(rules: [CaptureExclusionRule]) {
        var compiled: [CompiledRule] = []
        compiled.reserveCapacity(rules.count)

        for rule in rules {
            guard rule.isEnabled else { continue }

            let appPattern = rule.normalizedAppNamePattern
            let titlePattern = rule.normalizedWindowTitlePattern
            guard !appPattern.isEmpty || !titlePattern.isEmpty else { continue }

            let appRegex: NSRegularExpression?
            if appPattern.isEmpty {
                appRegex = nil
            } else if let regex = try? NSRegularExpression(pattern: appPattern, options: [.caseInsensitive]) {
                appRegex = regex
            } else {
                // 不正な正規表現を含むルールは部分適用せず安全にスキップする
                continue
            }

            let titleRegex: NSRegularExpression?
            if titlePattern.isEmpty {
                titleRegex = nil
            } else if let regex = try? NSRegularExpression(pattern: titlePattern, options: [.caseInsensitive]) {
                titleRegex = regex
            } else {
                // 不正な正規表現を含むルールは部分適用せず安全にスキップする
                continue
            }

            compiled.append(CompiledRule(appNameRegex: appRegex, windowTitleRegex: titleRegex))
        }

        self.compiledRules = compiled
    }

    /// 指定されたアプリ名・ウィンドウタイトルが有効な除外ルールのいずれかに一致するかを判定する
    /// - Parameters:
    ///   - applicationName: 判定対象のアプリケーション名
    ///   - windowTitle: 判定対象の生のウィンドウタイトル（未設定時は空文字 `""`）
    /// - Returns: キャプチャ除外対象に一致する場合は true
    public func isExcluded(applicationName: String, windowTitle: String) -> Bool {
        guard !compiledRules.isEmpty else { return false }

        for rule in compiledRules {
            if let appRegex = rule.appNameRegex,
               !Self.matches(appRegex, in: applicationName) {
                continue
            }
            if let titleRegex = rule.windowTitleRegex,
               !Self.matches(titleRegex, in: windowTitle) {
                continue
            }
            return true
        }
        return false
    }

    /// 指定されたウィンドウ項目が有効な除外ルールのいずれかに一致するかを判定する
    /// - Parameter entry: 判定対象のウィンドウ項目（生の `windowTitle` を使用）
    /// - Returns: キャプチャ除外対象に一致する場合は true
    public func isExcluded(_ entry: WindowEntry) -> Bool {
        isExcluded(applicationName: entry.applicationName, windowTitle: entry.windowTitle)
    }

    /// 正規表現が対象文字列に部分一致するかを UTF-16 安全な範囲で判定する
    /// - Parameters:
    ///   - regex: コンパイル済み正規表現
    ///   - text: 照合対象文字列
    /// - Returns: 1 箇所以上一致した場合は true
    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
