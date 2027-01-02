import AppKit
import CoreGraphics

/// CoreGraphics 公開 API と NSWorkspace を用いて画面収録権限の確認・要求・設定遷移を行うサービス実装
@MainActor
public final class ScreenRecordingPermissionService: ScreenRecordingPermissionServicing {
    /// システム設定の「画面収録とシステムオーディオ録音」ペインを開く URL 文字列
    private static let settingsURLString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"

    /// ScreenCaptureKit 呼び出し時の拒否エラー等で検知したプロセス内失効フラグ
    private var isAccessRevokedInSession = false

    /// 画面収録権限の事前確認クロージャ（テスト時に差し替え可能、既定値は `CGPreflightScreenCaptureAccess`）
    private let preflightAccessProvider: () -> Bool

    /// 画面収録権限の許可リクエストクロージャ（テスト時に差し替え可能、既定値は `CGRequestScreenCaptureAccess`）
    private let requestAccessProvider: () -> Bool

    /// サービスを初期化する
    /// - Parameters:
    ///   - preflightAccessProvider: 画面収録権限の事前確認クロージャ（既定値は `CGPreflightScreenCaptureAccess`）
    ///   - requestAccessProvider: 画面収録権限の許可リクエストクロージャ（既定値は `CGRequestScreenCaptureAccess`）
    public init(
        preflightAccessProvider: @escaping () -> Bool = { CGPreflightScreenCaptureAccess() },
        requestAccessProvider: @escaping () -> Bool = { CGRequestScreenCaptureAccess() }
    ) {
        self.preflightAccessProvider = preflightAccessProvider
        self.requestAccessProvider = requestAccessProvider
    }

    /// 現在の画面収録権限状態を OS プロンプトを表示せずに確認する
    /// - Returns: 許可済みなら `.granted`、未許可なら `.denied`
    public func currentStatus() -> ScreenRecordingPermissionStatus {
        // CGPreflightScreenCaptureAccess() はプロセス起動時の判定をキャッシュするため、
        // 起動後の権限失効を検知済みの場合は未復旧のまま不要な ScreenCaptureKit 呼び出しが繰り返されないよう未許可として扱う
        guard !isAccessRevokedInSession else { return .denied }
        return preflightAccessProvider() ? .granted : .denied
    }

    /// 明示的な再確認として OS の画面収録権限を再評価し、許可済みであればセッション内失効フラグを解除する
    /// - Returns: 再評価結果が許可済みなら `.granted`、未許可なら `.denied`
    public func recheckStatus() -> ScreenRecordingPermissionStatus {
        guard preflightAccessProvider() else {
            return .denied
        }
        isAccessRevokedInSession = false
        return .granted
    }

    /// OS 標準の画面収録権限許可プロンプトを要求する
    /// - Returns: 呼び出し時点で権限が許可されていれば true
    @discardableResult
    public func requestPermission() -> Bool {
        // セッション内失効検知後であっても OS 要求 API をスキップせず実行し、許可が確認できた場合は失効フラグを解除する
        let isGranted = requestAccessProvider()
        if isGranted {
            isAccessRevokedInSession = false
        }
        return isGranted
    }

    /// システム設定の「プライバシーとセキュリティ ＞ 画面収録」画面を開く
    public func openSystemSettings() {
        guard let url = URL(string: Self.settingsURLString) else { return }
        NSWorkspace.shared.open(url)
    }

    /// 実行中プロセス内で画面収録アクセスが拒否・失効したことを記録する
    public func markAccessRevoked() {
        isAccessRevokedInSession = true
    }
}
