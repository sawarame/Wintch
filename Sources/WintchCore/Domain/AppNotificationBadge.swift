import Foundation

/// macOS の Dock 項目から抽出されたアプリケーション単位の通知バッジ生エントリ
public struct DockBadgeEntry: Equatable, Sendable {
    /// アプリケーションのバンドル識別子（取得可能な場合）
    public let bundleIdentifier: String?

    /// アプリケーションバンドルの正規化前または正規化済みファイルパス（取得可能な場合）
    public let bundleURLPath: String?

    /// Dock 上に表示されているアプリケーション名（取得可能な場合）
    public let applicationName: String?

    /// Dock 項目の `AXStatusLabel` から取得された通知バッジ文字列
    public let badgeLabel: String

    /// Dock 通知バッジ生エントリを初期化する
    /// - Parameters:
    ///   - bundleIdentifier: アプリケーションのバンドル識別子
    ///   - bundleURLPath: アプリケーションバンドルのファイルパス
    ///   - applicationName: Dock 上のアプリケーション名
    ///   - badgeLabel: 通知バッジ文字列
    public init(
        bundleIdentifier: String? = nil,
        bundleURLPath: String? = nil,
        applicationName: String? = nil,
        badgeLabel: String
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.bundleURLPath = bundleURLPath
        self.applicationName = applicationName
        self.badgeLabel = badgeLabel
    }
}

/// 任意の時点におけるアプリケーション単位の通知バッジスナップショットおよび照合ロジック
public struct AppNotificationBadgeSnapshot: Equatable, Sendable {
    /// 通知バッジが 1 件も存在しない空スナップショット
    public static let empty = AppNotificationBadgeSnapshot()

    /// 正規化済みバンドル識別子（小文字）をキーとしたバッジ文字列マップ
    private let badgesByBundleIdentifier: [String: String]

    /// 正規化済みバンドル URL パス（小文字）をキーとしたバッジ文字列マップ
    private let badgesByBundleURLPath: [String: String]

    /// 正規化済みアプリケーション名（小文字）をキーとしたバッジ文字列マップ
    private let badgesByApplicationName: [String: String]

    /// 空のスナップショットを初期化する
    public init() {
        self.badgesByBundleIdentifier = [:]
        self.badgesByBundleURLPath = [:]
        self.badgesByApplicationName = [:]
    }

    /// Dock から抽出した生エントリ一覧を正規化し、検索用スナップショットを構築する
    /// - Parameter dockEntries: Dock 項目から抽出した通知バッジ生エントリ一覧
    public init(dockEntries: [DockBadgeEntry]) {
        var byBundleID: [String: String] = [:]
        var byBundleURLPath: [String: String] = [:]
        var byAppName: [String: String] = [:]

        for entry in dockEntries {
            guard let normalizedBadge = Self.normalizeBadgeLabel(entry.badgeLabel) else {
                continue
            }

            if let bundleIDKey = Self.normalizeIdentifier(entry.bundleIdentifier),
               byBundleID[bundleIDKey] == nil {
                byBundleID[bundleIDKey] = normalizedBadge
            }

            if let pathKey = Self.normalizeBundleURLPath(entry.bundleURLPath),
               byBundleURLPath[pathKey] == nil {
                byBundleURLPath[pathKey] = normalizedBadge
            }

            if let nameKey = Self.normalizeApplicationName(entry.applicationName),
               byAppName[nameKey] == nil {
                byAppName[nameKey] = normalizedBadge
            }
        }

        self.badgesByBundleIdentifier = byBundleID
        self.badgesByBundleURLPath = byBundleURLPath
        self.badgesByApplicationName = byAppName
    }

    /// 有効な通知バッジが 1 件も保持されていないかどうか
    public var isEmpty: Bool {
        badgesByBundleIdentifier.isEmpty
            && badgesByBundleURLPath.isEmpty
            && badgesByApplicationName.isEmpty
    }

    /// Dock の `AXStatusLabel` 生文字列を表示用バッジ文字列へ正規化する
    /// - Parameter rawLabel: Dock から取得された生文字列
    /// - Returns: 前後空白を除去した非空文字列（空文字または空白のみの場合は nil）
    public static func normalizeBadgeLabel(_ rawLabel: String?) -> String? {
        guard let rawLabel else { return nil }
        let trimmed = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 優先順位（① バンドル ID → ② 正規化済みバンドル URL パス → ③ アプリ表示名）で通知バッジ文字列を解決する
    /// - Parameters:
    ///   - bundleIdentifier: アプリケーションのバンドル識別子
    ///   - bundleURL: アプリケーションバンドルの URL（省略可）
    ///   - applicationName: アプリケーションの表示名
    /// - Returns: 一致する通知バッジ文字列（該当なし時は nil）
    public func badgeLabel(
        bundleIdentifier: String? = nil,
        bundleURL: URL? = nil,
        applicationName: String? = nil
    ) -> String? {
        if let bundleIDKey = Self.normalizeIdentifier(bundleIdentifier),
           let badge = badgesByBundleIdentifier[bundleIDKey] {
            return badge
        }

        if let pathKey = Self.normalizeBundleURLPath(bundleURL?.standardizedFileURL.path),
           let badge = badgesByBundleURLPath[pathKey] {
            return badge
        }

        if let nameKey = Self.normalizeApplicationName(applicationName),
           let badge = badgesByApplicationName[nameKey] {
            return badge
        }

        return nil
    }

    /// ウィンドウ項目に対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameter entry: 対象のウィンドウ項目
    /// - Returns: 通知バッジ文字列（該当なし時は nil）
    public func badgeLabel(for entry: WindowEntry) -> String? {
        badgeLabel(
            bundleIdentifier: entry.bundleIdentifier,
            bundleURL: nil,
            applicationName: entry.applicationName
        )
    }

    /// アプリ起動候補に対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameter app: 対象の起動可能アプリケーション
    /// - Returns: 通知バッジ文字列（該当なし時は nil）
    public func badgeLabel(for app: LaunchableApp) -> String? {
        if let direct = badgeLabel(
            bundleIdentifier: app.bundleIdentifier,
            bundleURL: app.bundleURL,
            applicationName: app.displayName
        ) {
            return direct
        }

        // 表示名と異なる英語等の別名が Dock の AXTitle と一致する場合にも補完照合する
        if !app.alternateName.isEmpty,
           let alternateKey = Self.normalizeApplicationName(app.alternateName) {
            return badgesByApplicationName[alternateKey]
        }

        return nil
    }

    /// アプリグループ見出しに対応するアプリケーションの通知バッジ文字列を返す
    /// - Parameter group: 対象のアプリグループ
    /// - Returns: 通知バッジ文字列（該当なし時は nil）
    public func badgeLabel(for group: WindowAppGroup) -> String? {
        badgeLabel(
            bundleIdentifier: group.bundleIdentifier,
            bundleURL: nil,
            applicationName: group.applicationName
        )
    }

    /// バンドル識別子を照合用キー（前後空白除去・小文字）へ正規化する
    /// - Parameter bundleIdentifier: 正規化対象のバンドル識別子
    /// - Returns: 非空の照合キー（空または nil の場合は nil）
    private static func normalizeIdentifier(_ bundleIdentifier: String?) -> String? {
        guard let bundleIdentifier else { return nil }
        let normalized = bundleIdentifier
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.isEmpty ? nil : normalized
    }

    /// バンドルファイルパスを照合用キー（標準化・末尾スラッシュ除去・小文字）へ正規化する
    /// - Parameter path: 正規化対象のファイルパス
    /// - Returns: 非空の照合キー（空または nil の場合は nil）
    private static func normalizeBundleURLPath(_ path: String?) -> String? {
        guard let path else { return nil }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let standardized = URL(fileURLWithPath: trimmed).standardizedFileURL.path
        var normalized = standardized
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized.lowercased()
    }

    /// アプリケーション名を照合用キー（前後空白除去・小文字）へ正規化する
    /// - Parameter name: 正規化対象のアプリケーション名
    /// - Returns: 非空の照合キー（空または nil の場合は nil）
    private static func normalizeApplicationName(_ name: String?) -> String? {
        guard let name else { return nil }
        let normalized = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.isEmpty ? nil : normalized
    }
}
