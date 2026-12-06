import CoreGraphics
import Foundation

/// 指定された横位置（列）における可視ピクセルの上下端スパンを表す純粋値型
public struct VerticalOpaqueSpan: Equatable, Sendable {
    /// 可視ピクセルが存在する最上端の Y 座標（0 起点・ピクセル）
    public let minY: Int
    /// 可視ピクセルが存在する最下端の Y 座標（0 起点・ピクセル）
    public let maxY: Int

    /// 垂直方向の可視ピクセル高さ
    public var height: Int {
        max(0, maxY - minY + 1)
    }

    /// 可視ピクセル上下端スパンを初期化する
    /// - Parameters:
    ///   - minY: 可視ピクセル最上端の Y 座標
    ///   - maxY: 可視ピクセル最下端の Y 座標
    public init(minY: Int, maxY: Int) {
        self.minY = minY
        self.maxY = maxY
    }
}

/// ウィンドウキャプチャの部分見切れ（画面外クリップ）判定、ステージマネージャ 3D 傾きサムネイル検知、
/// およびスペース切替アニメーション連動の待機時間算出を行う純粋ドメインポリシー
public enum WindowCaptureValidationPolicy {
    /// 撮影前チェックで許容する `SCContentFilter.contentRect` の最小幅・高さ残存率（`SCWindow.frame` 比）
    public static let minimumContentRectRetentionRatio: Double = 0.85

    /// 透明帯トリミング後チェックで許容する期待出力ピクセルサイズに対する最小幅・高さ残存率
    public static let minimumTrimmedRetentionRatio: Double = 0.80

    /// 期待ウィンドウサイズに対するアスペクト比乖離の許容上限（`max(a/b, b/a)`）
    public static let maximumAspectRatioDeviation: Double = 1.15

    /// ステージマネージャ傾き（台形）判定を実行するための最小トリミング幅・高さ（ピクセル）
    public static let stageManagerMinimumSampleDimension: Int = 20

    /// ステージマネージャ傾き（台形）判定でサンプリングする左・中央・右の横位置比率（四隅の角丸を避ける内側位置）
    public static let stageManagerSampleColumnFractions: (left: Double, center: Double, right: Double) = (0.15, 0.50, 0.85)

    /// ステージマネージャ傾き（台形）とみなす左右高さ比の上限（短い側 / 長い側 がこの値以下で顕著な台形収縮と判定）
    public static let stageManagerMaximumNarrowHeightRatio: Double = 0.94

    /// ステージマネージャ傾き（台形）とみなす左右高さ差の最小ピクセル数（低解像度での量子化誤差による誤検知防止）
    public static let stageManagerMinimumHeightDifferencePixels: Int = 4

    /// ステージマネージャ傾き（台形）で上下端それぞれに要求する最小内側ずれ比率（トリミング高さ比）
    public static let stageManagerMinimumEdgeInsetRatio: Double = 0.02

    /// ステージマネージャ傾き（台形）で上下端それぞれに要求する最小内側ずれピクセル数
    public static let stageManagerMinimumEdgeInsetPixels: Int = 2

    /// ステージマネージャ傾き（台形）判定で中央列高さの単調性チェックに許容する誤差（ピクセル）
    public static let stageManagerCenterMonotonicTolerancePixels: Int = 2

    /// 視覚効果あり環境で操作スペース切り替え後にフォーカス遷移契機キャプチャを待機する既定クールダウン時間
    public static let defaultSpaceChangeCooldownDuration: Duration = .milliseconds(600)

    /// パネル表示中・フォーカス遷移時に異常フレームを検知した画面表示中ウィンドウを 1 回だけ再撮影するまでの既定待機時間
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

    /// ステージマネージャ 3D 傾き（台形）判定に使用する左・中央・右の相対列オフセット（0 起点）を算出する
    /// - Parameter trimmedWidth: 外周透明帯トリミング後の可視幅（ピクセル）
    /// - Returns: 左・中央・右の相対列オフセット（最小サイズ未満の場合は nil）
    public static func stageManagerSampleColumnOffsets(
        forTrimmedWidth trimmedWidth: Int
    ) -> (left: Int, center: Int, right: Int)? {
        guard trimmedWidth >= stageManagerMinimumSampleDimension else {
            return nil
        }
        let maxOffset = Double(trimmedWidth - 1)
        let left = Int(round(maxOffset * stageManagerSampleColumnFractions.left))
        let center = Int(round(maxOffset * stageManagerSampleColumnFractions.center))
        let right = Int(round(maxOffset * stageManagerSampleColumnFractions.right))
        guard left < center, center < right else {
            return nil
        }
        return (left: left, center: center, right: right)
    }

    /// トリミング後画像の左右内側・中央の可視上下端スパンから、
    /// macOS ステージマネージャ左側サムネイル特有の 3D パース傾き（台形シルエット）かどうかを判定する
    ///
    /// 通常の角丸ウィンドウでは左右対称かつ上下辺が水平であるため誤検知せず、
    /// 片側へ向かって上下両辺が内側へすぼまり中央列も単調に変化する台形シルエットのみを検知する。
    /// - Parameters:
    ///   - trimmedWidth: 外周透明帯トリミング後の可視幅（ピクセル）
    ///   - trimmedHeight: 外周透明帯トリミング後の可視高さ（ピクセル）
    ///   - leftSpan: 左内側サンプル列（幅 15% 付近）の可視上下端スパン
    ///   - centerSpan: 中央サンプル列（幅 50% 付近）の可視上下端スパン
    ///   - rightSpan: 右内側サンプル列（幅 85% 付近）の可視上下端スパン
    /// - Returns: ステージマネージャの 3D 傾きサムネイルと判定した場合は true
    public static func isStageManagerPerspectiveThumbnail(
        trimmedWidth: Int,
        trimmedHeight: Int,
        leftSpan: VerticalOpaqueSpan?,
        centerSpan: VerticalOpaqueSpan?,
        rightSpan: VerticalOpaqueSpan?
    ) -> Bool {
        guard trimmedWidth >= stageManagerMinimumSampleDimension,
              trimmedHeight >= stageManagerMinimumSampleDimension,
              let leftSpan,
              let centerSpan,
              let rightSpan else {
            return false
        }

        let leftHeight = leftSpan.height
        let centerHeight = centerSpan.height
        let rightHeight = rightSpan.height
        guard leftHeight > 0, centerHeight > 0, rightHeight > 0 else {
            return false
        }

        let wideSpan: VerticalOpaqueSpan
        let narrowSpan: VerticalOpaqueSpan
        if leftHeight >= rightHeight {
            wideSpan = leftSpan
            narrowSpan = rightSpan
        } else {
            wideSpan = rightSpan
            narrowSpan = leftSpan
        }

        let wideHeight = wideSpan.height
        let narrowHeight = narrowSpan.height
        let heightDifference = wideHeight - narrowHeight
        let heightRatio = Double(narrowHeight) / Double(wideHeight)

        // 左右の高さ差および収縮率が閾値未満なら通常ウィンドウ（水平上下辺）とみなす
        guard heightDifference >= stageManagerMinimumHeightDifferencePixels,
              heightRatio <= stageManagerMaximumNarrowHeightRatio else {
            return false
        }

        // 上辺と下辺の両方が狭い側へ向かって内側へすぼまっていることを確認する（片側のみの凹凸・タブ形状を除外）
        let minEdgeInset = max(
            stageManagerMinimumEdgeInsetPixels,
            Int(floor(Double(trimmedHeight) * stageManagerMinimumEdgeInsetRatio))
        )
        let topInset = narrowSpan.minY - wideSpan.minY
        let bottomInset = wideSpan.maxY - narrowSpan.maxY
        guard topInset >= minEdgeInset, bottomInset >= minEdgeInset else {
            return false
        }

        // 中央列の高さおよび上下端が広い側と狭い側の中間に単調収まっていることを確認する
        let tolerance = stageManagerCenterMonotonicTolerancePixels
        guard centerHeight >= narrowHeight - tolerance,
              centerHeight <= wideHeight + tolerance,
              centerSpan.minY >= wideSpan.minY - tolerance,
              centerSpan.minY <= narrowSpan.minY + tolerance,
              centerSpan.maxY >= narrowSpan.maxY - tolerance,
              centerSpan.maxY <= wideSpan.maxY + tolerance else {
            return false
        }

        return true
    }
}
