import Foundation

/// アクセシビリティ権限の現在の許可状態
public enum AccessibilityPermissionStatus: Equatable, Sendable {
    /// 権限が許可されている状態（全機能利用可能）
    case granted
    /// 権限が未許可の状態（誘導画面を表示して安全に待機）
    case denied
}

/// アクセシビリティ権限変更通知に対する監視セッションの対処方針
public enum AccessibilityChangeHandlingDisposition: Equatable, Sendable {
    /// 監視セッションが非稼働のため何もしない
    case ignore
    /// 稼働中のイベントタップを即座に退避・破棄し、実権限とタップ再構築可否を再検証する
    case evacuateAndRevalidate
}

/// 権限変更通知後の再検証結果に基づく監視継続可否の判定結果
public enum AccessibilityRevalidationOutcome: Equatable, Sendable {
    /// 実権限およびタップ再構築が確認できたため監視を継続する
    case keepMonitoring
    /// 実権限喪失またはタップ再構築失敗のため全監視を停止し未許可状態へ遷移する
    case interruptMonitoring
}

/// アクセシビリティ権限の実効的な許可状態および権限変更時の対処方針を判定する純粋ロジック
public enum AccessibilityPermissionTrustEvaluator {
    /// macOS がアクセシビリティ権限の変更時に配信する分散通知名
    public static let accessibilityAPIChangedNotificationName = Notification.Name("com.apple.accessibility.api")

    /// AX API 信頼状態と CoreGraphics イベント送信権限の両面から実効的な許可状態を判定する
    /// - Parameters:
    ///   - isAXTrusted: `AXIsProcessTrusted()` の結果
    ///   - hasPostEventAccess: `CGPreflightPostEventAccess()` の結果
    /// - Returns: 両方が有効でイベントタップを安全に運用できる場合は true
    public static func isEffectiveTrusted(isAXTrusted: Bool, hasPostEventAccess: Bool) -> Bool {
        isAXTrusted && hasPostEventAccess
    }

    /// AX API 信頼状態と CoreGraphics イベント送信権限から権限状態列挙値を導出する
    /// - Parameters:
    ///   - isAXTrusted: `AXIsProcessTrusted()` の結果
    ///   - hasPostEventAccess: `CGPreflightPostEventAccess()` の結果
    /// - Returns: 有効な場合は `.granted`、いずれかが欠けている場合は `.denied`
    public static func status(isAXTrusted: Bool, hasPostEventAccess: Bool) -> AccessibilityPermissionStatus {
        isEffectiveTrusted(isAXTrusted: isAXTrusted, hasPostEventAccess: hasPostEventAccess) ? .granted : .denied
    }

    /// 権限変更通知を受信した際に監視セッションが取るべき対処方針を判定する
    /// - Parameter isSessionActive: グローバル監視セッションが稼働中であるか
    /// - Returns: 実行すべき `AccessibilityChangeHandlingDisposition`
    public static func dispositionForPermissionChangeNotification(
        isSessionActive: Bool
    ) -> AccessibilityChangeHandlingDisposition {
        isSessionActive ? .evacuateAndRevalidate : .ignore
    }

    /// 退避後の再検証結果から監視継続または中断を判定する
    /// - Parameters:
    ///   - isPermissionTrusted: 再検証時点の実効的なアクセシビリティ権限状態
    ///   - didRestartEventTap: 新規 `CGEventTap` の作成・健全性確認に成功したか
    /// - Returns: 実行すべき `AccessibilityRevalidationOutcome`
    public static func evaluateRevalidation(
        isPermissionTrusted: Bool,
        didRestartEventTap: Bool
    ) -> AccessibilityRevalidationOutcome {
        guard isPermissionTrusted, didRestartEventTap else {
            return .interruptMonitoring
        }
        return .keepMonitoring
    }
}
