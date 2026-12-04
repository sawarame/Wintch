import Foundation

/// macOS の Dock からアプリケーション単位の通知バッジスナップショットを取得するサービス契約
public protocol AppNotificationBadgeProviding: Sendable {
    /// 現在の Dock 項目からアプリケーション通知バッジのスナップショットを非同期で取得する
    /// - Returns: 取得した通知バッジスナップショット（取得不能・エラー・権限未許可時は空スナップショット）
    func fetchBadgeSnapshot() async -> AppNotificationBadgeSnapshot
}
