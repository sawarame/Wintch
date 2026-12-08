import Foundation

/// フィルタリングとソートを通過し、スイッチャー UI に表示される確定ウィンドウ項目
public struct WindowEntry: Identifiable, Equatable, Sendable {
    /// ウィンドウ項目の安定識別子
    public let id: String

    /// CoreGraphics が付与するウィンドウ ID（利用可能な場合）
    public let cgWindowID: UInt32?

    /// 所有アプリケーションのプロセス ID
    public let pid: Int32

    /// 所有アプリケーションのバンドル識別子（取得可能な場合）
    public let bundleIdentifier: String?

    /// リストに表示するアプリケーション名
    public let applicationName: String

    /// ウィンドウの元タイトル（未設定の場合は空文字）
    public let windowTitle: String

    /// 最小化状態かどうか
    public let isMinimized: Bool

    /// 現在の操作スペース上で画面表示中かどうか（取得可能な場合）
    public let isOnScreen: Bool?

    /// MRU 並び替えに使用する直近アクティブ日時
    public let lastActivatedAt: Date?

    /// システム上の重なり順（MRU 未記録時のフォールバック順序）
    public let zOrderIndex: Int

    /// ウィンドウ項目を初期化する
    /// - Parameters:
    ///   - id: 一意識別子
    ///   - cgWindowID: CoreGraphics ウィンドウ ID
    ///   - pid: 所有プロセス ID
    ///   - bundleIdentifier: 所有アプリケーションのバンドル識別子
    ///   - applicationName: アプリケーション名
    ///   - windowTitle: ウィンドウタイトル
    ///   - isMinimized: 最小化状態かどうか
    ///   - isOnScreen: 現在の操作スペース上で表示中かどうか
    ///   - lastActivatedAt: 直近アクティブ日時
    ///   - zOrderIndex: 重なり順
    public init(
        id: String,
        cgWindowID: UInt32? = nil,
        pid: Int32,
        bundleIdentifier: String? = nil,
        applicationName: String,
        windowTitle: String,
        isMinimized: Bool = false,
        isOnScreen: Bool? = nil,
        lastActivatedAt: Date? = nil,
        zOrderIndex: Int = 0
    ) {
        self.id = id
        self.cgWindowID = cgWindowID
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.windowTitle = windowTitle
        self.isMinimized = isMinimized
        self.isOnScreen = isOnScreen
        self.lastActivatedAt = lastActivatedAt
        self.zOrderIndex = zOrderIndex
    }

    /// UI 表示用のウィンドウタイトル（空文字の場合は補助テキストを返す・互換用：日本語既定）
    /// - Returns: リスト行に表示するタイトル文字列
    public var displayTitle: String {
        displayTitle(in: .japanese)
    }

    /// 指定言語での UI 表示用ウィンドウタイトルを返す（空文字の場合は補助テキストを返す）
    /// - Parameter language: 表示対象の解決済み言語
    /// - Returns: リスト行やカードに表示するタイトル文字列
    public func displayTitle(in language: ResolvedAppLanguage) -> String {
        let trimmed = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppStrings(language: language).untitledWindow : trimmed
    }

    /// 指定言語での UI 表示用アプリケーション名を返す（空文字の場合は不明アプリ表記を返す）
    /// - Parameter language: 表示対象の解決済み言語
    /// - Returns: リスト行やカードに表示するアプリケーション名
    public func displayApplicationName(in language: ResolvedAppLanguage) -> String {
        let trimmed = applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppStrings(language: language).unknownApplication : trimmed
    }

    /// 候補構成や並び順を変えずに、表示状態（画面表示中・最小化状態）のみを更新した新しい `WindowEntry` を返す
    /// - Parameters:
    ///   - updatedIsOnScreen: 更新後の現在スペース画面表示状態（変更しない場合は nil）
    ///   - updatedIsMinimized: 更新後の最小化状態（変更しない場合は nil）
    /// - Returns: 指定された表示状態を反映した `WindowEntry`
    public func updatingVisibility(
        isOnScreen updatedIsOnScreen: Bool? = nil,
        isMinimized updatedIsMinimized: Bool? = nil
    ) -> WindowEntry {
        let nextIsOnScreen = updatedIsOnScreen ?? isOnScreen
        let nextIsMinimized = updatedIsMinimized ?? isMinimized
        if nextIsOnScreen == isOnScreen && nextIsMinimized == isMinimized {
            return self
        }
        return WindowEntry(
            id: id,
            cgWindowID: cgWindowID,
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            applicationName: applicationName,
            windowTitle: windowTitle,
            isMinimized: nextIsMinimized,
            isOnScreen: nextIsOnScreen,
            lastActivatedAt: lastActivatedAt,
            zOrderIndex: zOrderIndex
        )
    }
}
