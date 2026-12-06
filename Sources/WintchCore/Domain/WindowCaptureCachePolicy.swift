import Foundation

/// サムネイルキャッシュ整理時の保持対象ウィンドウ ID を安全に算出する純粋ドメインポリシー
public enum WindowCaptureCachePolicy {
    /// キャッシュ整理（`pruneCache`）時に保持すべき生存 CGWindow ID 集合を安全に算出する
    ///
    /// 別スペースやフルスクリーン空間のウィンドウが一時的なフィルタ除外（タイトル未補完等）で
    /// 表示候補から一瞬漏れただけでキャッシュが誤消去されるのを防ぐため、
    /// OS 側の全生存 CGWindow ID 集合（取得可能な場合）およびフィルタ前生候補との和集合を保持対象とする。
    /// OS 側の一時的な取得失敗で空集合が返った場合は、全キャッシュ誤消去を防ぐため `nil` を返して整理を抑止する。
    ///
    /// - Parameters:
    ///   - survivingCGWindowIDs: OS（`CGWindowListCopyWindowInfo`）から取得した全生存 CGWindow ID 集合（未対応実装時は nil）
    ///   - rawCandidates: フィルタ前の生ウィンドウ候補一覧
    ///   - filteredEntries: フィルタ後の表示対象ウィンドウ一覧
    /// - Returns: 保持すべき CGWindow ID 集合（整理を見送るべき場合は nil）
    public static func cacheRetentionWindowIDs(
        survivingCGWindowIDs: Set<UInt32>?,
        rawCandidates: [RawWindowCandidate],
        filteredEntries: [WindowEntry]
    ) -> Set<UInt32>? {
        var retained = Set(rawCandidates.compactMap(\.cgWindowID))
        retained.formUnion(filteredEntries.compactMap(\.cgWindowID))

        if let survivingCGWindowIDs {
            // OS 側の生存一覧が空かつ候補も空の場合は、一時的な WindowServer 応答異常での全破棄を避ける
            if survivingCGWindowIDs.isEmpty && retained.isEmpty {
                return nil
            }
            retained.formUnion(survivingCGWindowIDs)
        }
        return retained
    }
}

/// フォーカス遷移契機キャプチャのデバウンス待機中に対象ウィンドウ ID を集約する純粋値型
///
/// 短時間の連続切り替え（例: A → B → C）で途中のウィンドウへの不要なキャプチャを間引きつつ、
/// 最初に離れた元ウィンドウ（A）と最終的にアクティブになったウィンドウ（C）の最大 2 枚へ集約する。
public struct WindowFocusCaptureAccumulator: Equatable, Sendable {
    /// デバウンス待機サイクル内で最初に離れた元ウィンドウの CoreGraphics ウィンドウ ID
    public private(set) var originWindowID: UInt32?
    /// デバウンス待機サイクル内で最も新しくアクティブになったウィンドウの CoreGraphics ウィンドウ ID
    public private(set) var latestActiveWindowID: UInt32?

    /// 空の集約状態を初期化する
    public init() {}

    /// 待機中のフォーカス遷移対象が存在しないかどうか
    public var isEmpty: Bool {
        latestActiveWindowID == nil
    }

    /// フォーカス遷移イベントを待機キューへ記録する
    /// - Parameters:
    ///   - previousCGWindowID: 離脱元ウィンドウの CoreGraphics ウィンドウ ID（初回検知時は nil）
    ///   - currentCGWindowID: 新しくアクティブになったウィンドウの CoreGraphics ウィンドウ ID
    public mutating func recordTransition(
        previousCGWindowID: UInt32?,
        currentCGWindowID: UInt32
    ) {
        // 最初に離れた元ウィンドウ ID を優先保持し、未保持の場合のみ後続遷移の離脱元を採用する
        if originWindowID == nil, let previousCGWindowID {
            originWindowID = previousCGWindowID
        }
        latestActiveWindowID = currentCGWindowID
    }

    /// 集約済みのキャプチャ対象ウィンドウ ID 配列（最新アクティブ優先 → 離脱元）を返し、内部状態をリセットする
    /// - Parameter includeOriginWindow: 離脱元ウィンドウ（`originWindowID`）を含める場合は true（macOS ステージマネージャ ON 時など離脱元が左側サムネイル列へ退避する環境では false を指定）
    /// - Returns: 重複排除済みの対象 CoreGraphics ウィンドウ ID 配列（最大 2 件、`includeOriginWindow == false` 時は最大 1 件）
    public mutating func consumeTargetWindowIDs(includeOriginWindow: Bool = true) -> [UInt32] {
        var targets: [UInt32] = []
        if let latestActiveWindowID {
            targets.append(latestActiveWindowID)
        }
        if includeOriginWindow, let originWindowID, originWindowID != latestActiveWindowID {
            targets.append(originWindowID)
        }
        reset()
        return targets
    }

    /// 集約中の待機対象をすべてクリアする
    public mutating func reset() {
        originWindowID = nil
        latestActiveWindowID = nil
    }
}
