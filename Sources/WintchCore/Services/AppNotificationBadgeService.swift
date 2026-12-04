import AppKit
import ApplicationServices
import Foundation
import OSLog

/// 既存のアクセシビリティ権限（`AXUIElement`）のみを用いて macOS の Dock からアプリ単位の通知バッジを取得するサービス
public final class AppNotificationBadgeService: AppNotificationBadgeProviding, Sendable {
    /// 診断ログ出力用ロガー
    private static let logger = Logger(subsystem: "dev.wintch.Wintch", category: "AppNotificationBadge")

    /// Dock プロセスのバンドル識別子
    private static let dockBundleIdentifier = "com.apple.dock"

    /// Dock 上のアプリケーション項目を示す AX サブロール
    private static let applicationDockItemSubrole = "AXApplicationDockItem"

    /// Dock 項目の通知バッジ文字列を保持する AX 属性名
    private static let statusLabelAttribute = "AXStatusLabel"

    /// Dock への AX IPC 通信におけるタイムアウト秒数（UI ハング防止用）
    private static let axMessagingTimeoutSeconds: Float = 0.25

    /// 通知バッジ取得サービスを初期化する
    public init() {}

    /// 現在の Dock 項目からアプリケーション通知バッジのスナップショットを非同期で取得する
    /// - Returns: 取得した通知バッジスナップショット（取得不能・エラー・権限未許可時は空スナップショット）
    public func fetchBadgeSnapshot() async -> AppNotificationBadgeSnapshot {
        // パネルの即時描画を妨げないようバックグラウンドタスクで Dock への AX 走査を実行する
        await Task.detached(priority: .userInitiated) {
            Self.readDockBadgeSnapshot()
        }.value
    }

    /// `com.apple.dock` の AX ツリーから通知バッジ付きアプリ一覧を読み取る
    /// - Returns: 読み取った通知バッジスナップショット
    private static func readDockBadgeSnapshot() -> AppNotificationBadgeSnapshot {
        guard !Task.isCancelled else { return .empty }
        guard AXIsProcessTrusted() else { return .empty }

        guard let dockApp = NSRunningApplication.runningApplications(
            withBundleIdentifier: dockBundleIdentifier
        ).first else {
            return .empty
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, axMessagingTimeoutSeconds)

        guard let dockChildren = copyElementArrayAttribute(dockElement, attribute: kAXChildrenAttribute) else {
            return .empty
        }

        // Dock 直下の AXList 要素を特定し、配下の AXApplicationDockItem のみ走査する
        guard let dockList = dockChildren.first(where: {
            copyStringAttribute($0, attribute: kAXRoleAttribute) == (kAXListRole as String)
        }) else {
            return .empty
        }

        guard let dockItems = copyElementArrayAttribute(dockList, attribute: kAXChildrenAttribute) else {
            return .empty
        }

        var entries: [DockBadgeEntry] = []
        entries.reserveCapacity(8)

        for item in dockItems {
            if Task.isCancelled {
                return .empty
            }

            guard copyStringAttribute(item, attribute: kAXSubroleAttribute) == applicationDockItemSubrole else {
                continue
            }

            // 大多数のバッジ無し項目では AXURL や Bundle 参照を省略し、通知バッジが付いている項目のみ識別情報を取得する
            guard let rawStatusLabel = copyStringAttribute(item, attribute: statusLabelAttribute),
                  let normalizedBadge = AppNotificationBadgeSnapshot.normalizeBadgeLabel(rawStatusLabel) else {
                continue
            }

            let bundleURL = copyURLAttribute(item, attribute: kAXURLAttribute)
            let bundleIdentifier = bundleURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
            let applicationName = copyStringAttribute(item, attribute: kAXTitleAttribute)

            entries.append(
                DockBadgeEntry(
                    bundleIdentifier: bundleIdentifier,
                    bundleURLPath: bundleURL?.standardizedFileURL.path,
                    applicationName: applicationName,
                    badgeLabel: normalizedBadge
                )
            )
        }

        if !entries.isEmpty {
            logger.debug("Dock 通知バッジを取得しました: count=\(entries.count)")
        }

        return AppNotificationBadgeSnapshot(dockEntries: entries)
    }

    /// 指定された AX 要素から子要素配列属性を安全に読み取る
    /// - Parameters:
    ///   - element: 参照対象の `AXUIElement`
    ///   - attribute: 読み取る AX 属性名
    /// - Returns: `AXUIElement` 配列（取得失敗・型不一致時は nil）
    private static func copyElementArrayAttribute(
        _ element: AXUIElement,
        attribute: String
    ) -> [AXUIElement]? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let array = value as? [AXUIElement] else {
            return nil
        }
        return array
    }

    /// 指定された AX 要素から文字列属性を安全に読み取る
    /// - Parameters:
    ///   - element: 参照対象の `AXUIElement`
    ///   - attribute: 読み取る AX 属性名
    /// - Returns: 文字列値（取得失敗・型不一致時は nil）
    private static func copyStringAttribute(
        _ element: AXUIElement,
        attribute: String
    ) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else { return nil }
        return value as? String
    }

    /// 指定された AX 要素から URL 属性（`URL` または `String` 形式）を安全に読み取る
    /// - Parameters:
    ///   - element: 参照対象の `AXUIElement`
    ///   - attribute: 読み取る AX 属性名
    /// - Returns: 解決された `URL`（取得失敗・不正形式時は nil）
    private static func copyURLAttribute(
        _ element: AXUIElement,
        attribute: String
    ) -> URL? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let value else { return nil }

        if let url = value as? URL {
            return url
        }
        if let stringValue = value as? String {
            if let parsed = URL(string: stringValue), parsed.isFileURL {
                return parsed
            }
            if stringValue.hasPrefix("/") {
                return URL(fileURLWithPath: stringValue)
            }
        }
        return nil
    }
}
