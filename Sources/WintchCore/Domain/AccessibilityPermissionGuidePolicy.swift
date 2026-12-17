import Foundation

/// アクセシビリティ権限誘導画面で使用する案内手順の方式
public enum AccessibilityPermissionGuideStyle: Equatable, Sendable, CaseIterable {
    /// macOS 14.0 〜 27.2 向けの従来トグルスイッチ方式（3 ステップ）
    case legacySwitch
    /// macOS 27.3 以降向けの「システムとアプリの保護の上書き」方式（4 ステップ）
    case systemProtectionOverride
}

/// 権限誘導画面に表示する 1 ステップ分の表示データ
public struct AccessibilityPermissionGuideStep: Equatable, Sendable {
    /// 1 始まりのステップ番号
    public let number: Int

    /// ステップ見出しに使用する SF Symbols 名（例: `"1.circle.fill"`）
    public let systemImage: String

    /// ローカライズ済みの案内文言
    public let text: String

    /// 権限誘導ステップを生成する
    /// - Parameters:
    ///   - number: 1 始まりのステップ番号
    ///   - systemImage: SF Symbols 名（省略時は `"\(number).circle.fill"`）
    ///   - text: 表示する案内文言
    public init(
        number: Int,
        systemImage: String? = nil,
        text: String
    ) {
        self.number = number
        self.systemImage = systemImage ?? "\(number).circle.fill"
        self.text = text
    }
}

/// macOS バージョンに応じてアクセシビリティ権限誘導画面の案内方式と手順リストを解決する純粋ポリシー
public enum AccessibilityPermissionGuidePolicy {
    /// 「システムとアプリの保護の上書き」方式へ切り替える macOS メジャーバージョン下限
    public static let systemProtectionOverrideMajorVersion = 27

    /// 「システムとアプリの保護の上書き」方式へ切り替える macOS マイナーバージョン下限
    public static let systemProtectionOverrideMinorVersion = 3

    /// 指定された macOS バージョンで「システムとアプリの保護の上書き」方式の案内を使用すべきか判定する
    /// - Parameter osVersion: 判定対象の macOS バージョン
    /// - Returns: macOS 27.3 以降であれば true、それ未満であれば false
    public static func usesSystemProtectionOverride(for osVersion: OperatingSystemVersion) -> Bool {
        // メジャーバージョンが 27 を超えるか、27.3 以上であれば新方式を採用する
        osVersion.majorVersion > systemProtectionOverrideMajorVersion
            || (osVersion.majorVersion == systemProtectionOverrideMajorVersion
                && osVersion.minorVersion >= systemProtectionOverrideMinorVersion)
    }

    /// 指定された macOS バージョンに対応する案内手順の方式を返す
    /// - Parameter osVersion: 判定対象の macOS バージョン
    /// - Returns: 適用すべき案内方式
    public static func style(for osVersion: OperatingSystemVersion) -> AccessibilityPermissionGuideStyle {
        usesSystemProtectionOverride(for: osVersion) ? .systemProtectionOverride : .legacySwitch
    }

    /// 案内方式・アプリ表示名・解決済み言語から表示用の手順ステップ一覧を構築する
    /// - Parameters:
    ///   - style: 適用する案内方式
    ///   - appName: 手順文言に埋め込むアプリケーション表示名（例: `"Wintch"` / `"Wintch_dev"`）
    ///   - language: 表示に使用する解決済み言語
    /// - Returns: 順番通りに並べられた手順ステップ配列（従来方式は 3 件、27.3 以降方式は 4 件）
    public static func steps(
        style: AccessibilityPermissionGuideStyle,
        appName: String,
        language: ResolvedAppLanguage
    ) -> [AccessibilityPermissionGuideStep] {
        let strings = AppStrings(language: language)
        switch style {
        case .legacySwitch:
            return [
                AccessibilityPermissionGuideStep(number: 1, text: strings.permissionGuideStep1),
                AccessibilityPermissionGuideStep(number: 2, text: strings.permissionGuideStep2(appName: appName)),
                AccessibilityPermissionGuideStep(number: 3, text: strings.permissionGuideStep3)
            ]
        case .systemProtectionOverride:
            return [
                AccessibilityPermissionGuideStep(number: 1, text: strings.permissionGuideStep1),
                AccessibilityPermissionGuideStep(
                    number: 2,
                    text: strings.permissionGuideSystemProtectionStep2(appName: appName)
                ),
                AccessibilityPermissionGuideStep(number: 3, text: strings.permissionGuideSystemProtectionStep3),
                AccessibilityPermissionGuideStep(number: 4, text: strings.permissionGuideSystemProtectionStep4)
            ]
        }
    }
}
