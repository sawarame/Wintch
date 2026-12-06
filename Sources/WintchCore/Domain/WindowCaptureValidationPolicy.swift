import CoreGraphics
import Foundation

/// ウィンドウキャプチャの部分見切れ（画面外クリップ）判定および
/// スペース切替アニメーション連動の待機時間算出を行う純粋ドメインポリシー
public enum WindowCaptureValidationPolicy {
    /// 撮影前チェックで許容する `SCContentFilter.contentRect` の最小幅・高さ残存率（`SCWindow.frame` 比）
    public static let minimumContentRectRetentionRatio: Double = 0.85

    /// 透明帯トリミング後チェックで許容する期待出力ピクセルサイズに対する最小幅・高さ残存率
    public static let minimumTrimmedRetentionRatio: Double = 0.80

    /// 期待ウィンドウサイズに対するアスペクト比乖離の許容上限（`max(a/b, b/a)`）
    public static let maximumAspectRatioDeviation: Double = 1.15

    /// 視覚効果あり環境で操作スペース切り替え後にフォーカス遷移契機キャプチャを待機する既定クールダウン時間
    public static let defaultSpaceChangeCooldownDuration: Duration = .milliseconds(600)

    /// パネル表示中に部分見切れを検知した画面表示中ウィンドウを 1 回だけ再撮影するまでの既定待機時間
    public static let defaultPartialClipRetryDelay: Duration = .milliseconds(380)

    /// 2 つのサイズのアスペクト比乖離（常に 1.0 以上）を算出する
    /// - Parameters:
    ///   - lhs: 比較対象サイズ 1
    ///   - rhs: 比較対象サイズ 2
    /// - Returns: `max(lhsRatio / rhsRatio, rhsRatio / lhsRatio)`（いずれかが非正値・非有限値の場合は nil）
    public static func aspectRatioDeviation(_ lhs: CGSize, _ rhs: CGSize) -> Double? {
        guard lhs.width > 0, lhs.height > 0,
              rhs.width > 0, rhs.height > 0,
              lhs.width.isFinite, lhs.height.isFinite,
              rhs.width.isFinite, rhs.height.isFinite else {
            return nil
        }
        let lhsRatio = Double(lhs.width) / Double(lhs.height)
        let rhsRatio = Double(rhs.width) / Double(rhs.height)
        guard lhsRatio > 0, rhsRatio > 0, lhsRatio.isFinite, rhsRatio.isFinite else {
            return nil
        }
        return max(lhsRatio / rhsRatio, rhsRatio / lhsRatio)
    }

    /// 撮影前の `SCContentFilter.contentRect` が本来の `SCWindow.frame` に対して画面外クリップされているか判定する
    /// - Parameters:
    ///   - contentRectSize: `SCContentFilter.contentRect.size`（ポイント）
    ///   - windowFrameSize: `SCWindow.frame.size`（ポイント）
    /// - Returns: 幅または高さが著しく欠損している、またはアスペクト比が大きく乖離している場合は true
    public static func isContentRectClipped(
        contentRectSize: CGSize,
        windowFrameSize: CGSize
    ) -> Bool {
        // どちらかが極小・未確定サイズの場合は比較対象外とし、従来どおり撮影側へ委ねる
        guard contentRectSize.width > 1, contentRectSize.height > 1,
              windowFrameSize.width > 1, windowFrameSize.height > 1,
              contentRectSize.width.isFinite, contentRectSize.height.isFinite,
              windowFrameSize.width.isFinite, windowFrameSize.height.isFinite else {
            return false
        }

        let widthRatio = Double(contentRectSize.width) / Double(windowFrameSize.width)
        let heightRatio = Double(contentRectSize.height) / Double(windowFrameSize.height)
        if widthRatio < minimumContentRectRetentionRatio || heightRatio < minimumContentRectRetentionRatio {
            return true
        }

        if let deviation = aspectRatioDeviation(contentRectSize, windowFrameSize),
           deviation > maximumAspectRatioDeviation {
            return true
        }

        return false
    }

    /// 透明帯トリミング後の可視画像サイズが本来のウィンドウサイズに対して部分見切れを起こしているか判定する
    /// - Parameters:
    ///   - trimmedSize: 外周の透明帯を除去した後の最終画像ピクセルサイズ
    ///   - expectedWindowSize: 本来のウィンドウサイズ（`SCWindow.frame.size` 等）
    ///   - expectedPixelSize: 期待サイズから算出した目標出力ピクセルサイズ（任意）
    /// - Returns: アスペクト比乖離が許容上限超過、または目標サイズに対する残存率が下限未満の場合は true
    public static func isTrimmedImagePartiallyClipped(
        trimmedSize: CGSize,
        expectedWindowSize: CGSize,
        expectedPixelSize: CGSize? = nil
    ) -> Bool {
        guard trimmedSize.width > 0, trimmedSize.height > 0,
              expectedWindowSize.width > 0, expectedWindowSize.height > 0 else {
            return false
        }

        if let deviation = aspectRatioDeviation(trimmedSize, expectedWindowSize),
           deviation > maximumAspectRatioDeviation {
            return true
        }

        if let expectedPixelSize,
           expectedPixelSize.width > 0,
           expectedPixelSize.height > 0,
           expectedPixelSize.width.isFinite,
           expectedPixelSize.height.isFinite {
            let widthRatio = Double(trimmedSize.width) / Double(expectedPixelSize.width)
            let heightRatio = Double(trimmedSize.height) / Double(expectedPixelSize.height)
            if widthRatio < minimumTrimmedRetentionRatio || heightRatio < minimumTrimmedRetentionRatio {
                return true
            }
        }

        return false
    }

    /// フォーカス遷移契機キャプチャの実効待機時間（通常デバウンスとスペース切替クールダウンの長い方）を算出する
    /// - Parameters:
    ///   - baseDebounce: 通常のフォーカス遷移デバウンス時間
    ///   - now: 現在の単調増加時刻
    ///   - lastSpaceChangeAt: 直近の操作スペース切り替え検知時刻（未検知時は nil）
    ///   - spaceChangeCooldown: 視覚効果あり時にスペース切り替え後から待機するクールダウン時間
    ///   - isReduceMotionEnabled: OS の「視差効果を減らす」が有効かどうか
    /// - Returns: 実際に待機すべき時間（0 以上）
    public static func effectiveFocusCaptureDelay(
        baseDebounce: Duration,
        now: ContinuousClock.Instant,
        lastSpaceChangeAt: ContinuousClock.Instant?,
        spaceChangeCooldown: Duration,
        isReduceMotionEnabled: Bool
    ) -> Duration {
        let clampedBase = baseDebounce > .zero ? baseDebounce : .zero
        guard !isReduceMotionEnabled,
              let lastSpaceChangeAt,
              spaceChangeCooldown > .zero else {
            return clampedBase
        }

        let cooldownDeadline = lastSpaceChangeAt + spaceChangeCooldown
        let remainingCooldown: Duration = now < cooldownDeadline
            ? now.duration(to: cooldownDeadline)
            : .zero
        return remainingCooldown > clampedBase ? remainingCooldown : clampedBase
    }
}
