import Foundation

/// ウィンドウ項目を直近アクティブ順（MRU）およびシステム重なり順に並び替える純粋ロジック
public enum WindowSorter {
    /// ウィンドウ項目を MRU 降順でソートし、未記録項目は Z オーダー昇順で並べる
    /// - Parameter entries: ソート対象のウィンドウ項目配列
    /// - Returns: 並び替え後のウィンドウ項目配列
    public static func sortByMRU(_ entries: [WindowEntry]) -> [WindowEntry] {
        entries.sorted { lhs, rhs in
            switch (lhs.lastActivatedAt, rhs.lastActivatedAt) {
            case let (lhsDate?, rhsDate?):
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
                return lhs.zOrderIndex < rhs.zOrderIndex
            case (.some, .none):
                // MRU 履歴が記録されている項目を未記録より優先する
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                // 未記録同士はシステムの画面重なり順（Z オーダー）に従う
                return lhs.zOrderIndex < rhs.zOrderIndex
            }
        }
    }

    /// MRU ソート済みのウィンドウ一覧に対し、OS 上で現在実際に最前面にある通常ウィンドウが
    /// 先頭（インデックス 0）へ位置するよう、他ウィンドウの相対順序を維持したまま整合補正する
    /// - Parameters:
    ///   - sortedEntries: MRU ＋ Z オーダーでソート済みのウィンドウ項目配列
    ///   - frontmostApplicationPID: OS 上で現在最前面にある通常アプリケーションの PID（非通常アプリ・自アプリ・不明時は nil）
    ///   - preferredFrontmostWindowID: サービス側で特定済みの最前面通常ウィンドウ ID（レイヤー 0 優先・直前確定先等。未特定時は nil）
    /// - Returns: 必要に応じて現在最前面ウィンドウのみを先頭へ昇格させた配列
    public static func alignFrontmostWindow(
        in sortedEntries: [WindowEntry],
        frontmostApplicationPID: Int32?,
        preferredFrontmostWindowID: String? = nil
    ) -> [WindowEntry] {
        guard sortedEntries.count > 1, let frontmostApplicationPID else {
            return sortedEntries
        }

        let targetIndex: Int?
        if let preferredFrontmostWindowID,
           let preferredIndex = sortedEntries.firstIndex(where: {
               $0.id == preferredFrontmostWindowID
                   && $0.pid == frontmostApplicationPID
                   && $0.isOnScreen == true
                   && !$0.isMinimized
           }) {
            targetIndex = preferredIndex
        } else {
            // 同一アプリに複数ウィンドウがある場合は、画面上で最も手前（zOrderIndex 最小）の表示中通常ウィンドウを採用する
            targetIndex = sortedEntries.indices
                .filter {
                    let entry = sortedEntries[$0]
                    return entry.pid == frontmostApplicationPID
                        && entry.isOnScreen == true
                        && !entry.isMinimized
                }
                .min { lhsIndex, rhsIndex in
                    let lhs = sortedEntries[lhsIndex]
                    let rhs = sortedEntries[rhsIndex]
                    if lhs.zOrderIndex != rhs.zOrderIndex {
                        return lhs.zOrderIndex < rhs.zOrderIndex
                    }
                    return lhsIndex < rhsIndex
                }
        }

        guard let targetIndex, targetIndex > 0 else {
            return sortedEntries
        }

        var aligned = sortedEntries
        let frontmost = aligned.remove(at: targetIndex)
        aligned.insert(frontmost, at: 0)
        return aligned
    }
}
