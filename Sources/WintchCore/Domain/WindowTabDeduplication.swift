import Foundation

/// macOS 標準ウィンドウタブ（AppKit NSWindowTabGroup / AXTabGroup）に属する非アクティブタブ候補を判定・統合する純粋ロジック
public enum WindowTabDeduplication {
    /// 「ウィンドウ」メニュー補完時に考慮すべきタブ所属の解析結果
    public struct MenuPairingTabContext: Equatable, Sendable {
        /// 同一 PID の AX 候補群において、他ウィンドウの非アクティブ裏タブと判定されたインデックス集合
        public let suppressedAXIndices: Set<Int>
        /// 同一 PID の CGWindow 補完候補群において、既知タブ付きウィンドウの裏タブと判定されたインデックス集合
        public let suppressedCGIndices: Set<Int>
        /// アクティブ側のタブ付き AX ウィンドウ群が持つ全非アクティブタブタイトルとアプリ名の組一覧
        public let inactiveTabTitles: [(title: String, applicationName: String)]
        /// `suppressedCGIndices` によりメニュー補完段階で既に除外された裏タブ分を差し引いた、AX オーナーごとの残り `windowTabTitles`
        public let remainingWindowTabTitlesByAXIndex: [Int: [String]]

        /// メニュー補完用タブコンテキストを初期化する
        /// - Parameters:
        ///   - suppressedAXIndices: 裏タブと判定された AX 候補インデックス集合
        ///   - suppressedCGIndices: 裏タブと判定された CGWindow 候補インデックス集合
        ///   - inactiveTabTitles: 非アクティブタブタイトルとアプリ名の組一覧
        ///   - remainingWindowTabTitlesByAXIndex: CG 裏タブ除外後の各 AX オーナーの残りタブタイトル一覧
        public init(
            suppressedAXIndices: Set<Int>,
            suppressedCGIndices: Set<Int>,
            inactiveTabTitles: [(title: String, applicationName: String)],
            remainingWindowTabTitlesByAXIndex: [Int: [String]] = [:]
        ) {
            self.suppressedAXIndices = suppressedAXIndices
            self.suppressedCGIndices = suppressedCGIndices
            self.inactiveTabTitles = inactiveTabTitles
            self.remainingWindowTabTitlesByAXIndex = remainingWindowTabTitlesByAXIndex
        }

        /// 等価比較を行う
        /// - Parameters:
        ///   - lhs: 比較元のコンテキスト
        ///   - rhs: 比較先のコンテキスト
        /// - Returns: 全フィールドが一致する場合は true
        public static func == (lhs: MenuPairingTabContext, rhs: MenuPairingTabContext) -> Bool {
            lhs.suppressedAXIndices == rhs.suppressedAXIndices
                && lhs.suppressedCGIndices == rhs.suppressedCGIndices
                && lhs.remainingWindowTabTitlesByAXIndex == rhs.remainingWindowTabTitlesByAXIndex
                && lhs.inactiveTabTitles.count == rhs.inactiveTabTitles.count
                && zip(lhs.inactiveTabTitles, rhs.inactiveTabTitles).allSatisfy {
                    $0.title == $1.title && $0.applicationName == $1.applicationName
                }
        }
    }

    /// 1 件の裏タブ消費記録（オーナー・消費先候補インデックス・対応する非アクティブタブ名）
    private struct ConsumedInactiveTabRecord {
        let ownerIndex: Int
        let targetIndex: Int
        let matchedTabTitle: String?
    }

    /// 複数候補が同一非アクティブタブ名に一致した際の「裏タブらしさ」比較用ランク（小さいほど裏タブとして優先消費）
    private struct InactiveTabMatchRank: Comparable {
        let sameTabGroupPriority: Int
        let exactTitlePriority: Int
        let nearlyEqualBoundsPriority: Int
        let boundsDistance: Double
        let offscreenPriority: Int
        let nonAXPriority: Int
        let olderMRUTime: TimeInterval
        let reverseZOrder: Int

        /// 優先順位を比較する（小さいほど裏タブとして優先的に消費対象とする）
        /// - Parameters:
        ///   - lhs: 比較元のランク
        ///   - rhs: 比較先のランク
        /// - Returns: lhs の方が裏タブらしい場合は true
        static func < (lhs: InactiveTabMatchRank, rhs: InactiveTabMatchRank) -> Bool {
            let lhsPrimary = (lhs.sameTabGroupPriority, lhs.exactTitlePriority, lhs.nearlyEqualBoundsPriority)
            let rhsPrimary = (rhs.sameTabGroupPriority, rhs.exactTitlePriority, rhs.nearlyEqualBoundsPriority)
            if lhsPrimary != rhsPrimary {
                return lhsPrimary < rhsPrimary
            }
            if lhs.boundsDistance != rhs.boundsDistance {
                return lhs.boundsDistance < rhs.boundsDistance
            }
            let lhsSecondary = (lhs.offscreenPriority, lhs.nonAXPriority)
            let rhsSecondary = (rhs.offscreenPriority, rhs.nonAXPriority)
            if lhsSecondary != rhsSecondary {
                return lhsSecondary < rhsSecondary
            }
            if lhs.olderMRUTime != rhs.olderMRUTime {
                return lhs.olderMRUTime < rhs.olderMRUTime
            }
            return lhs.reverseZOrder < rhs.reverseZOrder
        }
    }

    /// AX ツリーから取得した生タブタイトル配列が、親ウィンドウの標準ウィンドウタブバーとして妥当か検証して正規化配列を返す
    /// （コンテンツ領域の一般タブ UI 誤認識を防ぐため、2 件以上かつ親ウィンドウタイトルを含むことを必須とする）
    /// - Parameters:
    ///   - rawTabTitles: AXTabGroup から読み取った生のタブタイトル配列
    ///   - windowTitle: 親ウィンドウ自身のタイトル
    ///   - applicationName: 所有アプリケーションの表示名（サフィックス照合用。省略時は nil）
    /// - Returns: 妥当なウィンドウタブバーであればトリム済みタブタイトル配列、それ以外は空配列
    public static func validateWindowTabTitles(
        _ rawTabTitles: [String],
        windowTitle: String?,
        applicationName: String? = nil
    ) -> [String] {
        guard let trimmedWindowTitle = trimmedNonEmpty(windowTitle) else {
            return []
        }
        let cleaned = rawTabTitles.compactMap(trimmedNonEmpty)
        guard cleaned.count >= 2 else {
            return []
        }
        let containsOwnerTitle = cleaned.contains { tabTitle in
            tabTitle == trimmedWindowTitle
                || WindowMenuCandidatePairing.titlesMatch(
                    trimmedWindowTitle,
                    tabTitle,
                    applicationName: applicationName
                )
        }
        return containsOwnerTitle ? cleaned : []
    }

    /// 指定ウィンドウのタブタイトル一覧から、自身のアクティブタブ 1 件分を取り除いた非アクティブタブタイトル一覧を返す
    /// - Parameters:
    ///   - windowTitle: 対象ウィンドウの現在表示中タイトル
    ///   - windowTabTitles: ウィンドウタブバーの全タブタイトル一覧
    ///   - applicationName: 所有アプリケーションの表示名（サフィックス照合用。省略時は nil）
    /// - Returns: 非アクティブタブのタイトル一覧（単一タブまたは未検証時は空配列）
    public static func inactiveTabTitles(
        for windowTitle: String?,
        windowTabTitles: [String],
        applicationName: String? = nil
    ) -> [String] {
        let validated = validateWindowTabTitles(
            windowTabTitles,
            windowTitle: windowTitle,
            applicationName: applicationName
        )
        guard !validated.isEmpty, let trimmedWindowTitle = trimmedNonEmpty(windowTitle) else {
            return []
        }

        var remaining = validated
        // 自身のアクティブタイトル 1 件分だけを除去し、同名タブが複数ある場合は残りの非アクティブ分を保持する
        if let exactIndex = remaining.firstIndex(of: trimmedWindowTitle) {
            remaining.remove(at: exactIndex)
        } else if let fuzzyIndex = remaining.firstIndex(where: {
            WindowMenuCandidatePairing.titlesMatch(
                trimmedWindowTitle,
                $0,
                applicationName: applicationName
            )
        }) {
            remaining.remove(at: fuzzyIndex)
        } else {
            return []
        }
        return remaining
    }

    /// 生ウィンドウ候補配列の中から、同一 PID のタブ付きウィンドウに属する非アクティブ裏タブ候補のインデックス集合を返す
    /// 座標ズレ（移動・リサイズ・タブ結合後）やディスプレイ占有サイズ（最大化・フルスクリーン）に関わらず統合対象を特定しつつ、
    /// 現在表示中の AX 独立ウィンドウ・最小化ウィンドウ・同名別ウィンドウ（消費上限超過分）を保護する
    /// - Parameter candidates: 判定対象の生ウィンドウ候補配列
    /// - Returns: 非アクティブ裏タブとして除外すべき候補インデックス集合
    public static func suppressedInactiveTabIndices(in candidates: [RawWindowCandidate]) -> Set<Int> {
        analyzeInactiveTabMatches(in: candidates).suppressed
    }

    /// 生ウィンドウ候補配列を解析し、裏タブ除外対象インデックス集合と各消費記録を返す
    /// - Parameter candidates: 判定対象の生ウィンドウ候補配列
    /// - Returns: 除外対象インデックス集合とオーナーごとの消費記録一覧
    private static func analyzeInactiveTabMatches(
        in candidates: [RawWindowCandidate]
    ) -> (suppressed: Set<Int>, records: [ConsumedInactiveTabRecord]) {
        guard candidates.count >= 2 else { return ([], []) }

        let indicesByPID = Dictionary(grouping: candidates.indices, by: { candidates[$0].pid })
        var suppressed = Set<Int>()
        var records: [ConsumedInactiveTabRecord] = []

        for pidIndices in indicesByPID.values where pidIndices.count >= 2 {
            // タブ一覧を持つ候補を「代表（オーナー）としての優先度が高い順」に処理する
            let ownerIndices = pidIndices
                .filter { idx in
                    !inactiveTabTitles(
                        for: candidates[idx].title,
                        windowTabTitles: candidates[idx].windowTabTitles,
                        applicationName: candidates[idx].applicationName
                    ).isEmpty
                }
                .sorted { lhsIdx, rhsIdx in
                    isHigherPriorityTabOwner(candidates[lhsIdx], than: candidates[rhsIdx])
                }

            for ownerIdx in ownerIndices {
                guard !suppressed.contains(ownerIdx) else { continue }
                let owner = candidates[ownerIdx]
                let ownerInactiveTabs = inactiveTabTitles(
                    for: owner.title,
                    windowTabTitles: owner.windowTabTitles,
                    applicationName: owner.applicationName
                )
                guard !ownerInactiveTabs.isEmpty else { continue }

                let ownerGroupSignature = normalizedTabGroupSignature(owner.windowTabTitles)
                var unmatchedTabTitles: [String] = []

                // 1. まず非アクティブタブ名ごとにタイトル（title / cgWindowName）が一致する裏タブ候補を最大 1 件消費する
                for inactiveTabTitle in ownerInactiveTabs {
                    if let matchedIdx = selectBestNamedInactiveTabCandidate(
                        for: inactiveTabTitle,
                        ownerIndex: ownerIdx,
                        owner: owner,
                        ownerGroupSignature: ownerGroupSignature,
                        poolIndices: pidIndices,
                        candidates: candidates,
                        suppressed: suppressed
                    ) {
                        suppressed.insert(matchedIdx)
                        records.append(
                            ConsumedInactiveTabRecord(
                                ownerIndex: ownerIdx,
                                targetIndex: matchedIdx,
                                matchedTabTitle: inactiveTabTitle
                            )
                        )
                    } else {
                        unmatchedTabTitles.append(inactiveTabTitle)
                    }
                }

                // 2. タイトル一致で消費しきれなかった枠がある場合のみ、画面収録権限なし環境の無名裏タブ cg-*
                //    （同一矩形・画面外・非最小化）を残枠数まで消費する（最大化／フルスクリーン時の無名裏タブ保護）
                if !unmatchedTabTitles.isEmpty {
                    let unnamedCandidates = pidIndices
                        .filter { idx in
                            idx != ownerIdx
                                && !suppressed.contains(idx)
                                && isEligibleUnnamedOffscreenCGTab(candidates[idx], owner: owner)
                        }
                        .sorted { lhsIdx, rhsIdx in
                            let lhs = candidates[lhsIdx]
                            let rhs = candidates[rhsIdx]
                            let lhsDist = boundsManhattanDistance(owner.bounds, lhs.bounds)
                            let rhsDist = boundsManhattanDistance(owner.bounds, rhs.bounds)
                            if lhsDist != rhsDist {
                                return lhsDist < rhsDist
                            }
                            return lhs.zOrderIndex > rhs.zOrderIndex
                        }

                    for (unnamedIdx, consumedTitle) in zip(unnamedCandidates, unmatchedTabTitles) {
                        suppressed.insert(unnamedIdx)
                        records.append(
                            ConsumedInactiveTabRecord(
                                ownerIndex: ownerIdx,
                                targetIndex: unnamedIdx,
                                matchedTabTitle: consumedTitle
                            )
                        )
                    }
                }
            }
        }

        return (suppressed, records)
    }

    /// 同一 PID の AX 候補群と CGWindow 補完候補群から、メニュー補完時に除外すべき裏タブ候補と非アクティブタブ一覧を算出する
    /// - Parameters:
    ///   - axCandidates: 同一 PID の AX 情報付き候補配列
    ///   - cgCandidates: 同一 PID の AX 未捕捉 CGWindow 補完候補配列
    /// - Returns: 裏タブ AX/CG インデックス集合および非アクティブタブ名一覧を含むコンテキスト
    public static func menuPairingTabContext(
        axCandidates: [RawWindowCandidate],
        cgCandidates: [RawWindowCandidate]
    ) -> MenuPairingTabContext {
        guard !axCandidates.isEmpty else {
            return MenuPairingTabContext(
                suppressedAXIndices: [],
                suppressedCGIndices: [],
                inactiveTabTitles: []
            )
        }

        let combined = axCandidates + cgCandidates
        let analysis = analyzeInactiveTabMatches(in: combined)

        let axCount = axCandidates.count
        var suppressedAXIndices = Set<Int>()
        var suppressedCGIndices = Set<Int>()

        for idx in analysis.suppressed {
            if idx < axCount {
                suppressedAXIndices.insert(idx)
            } else {
                suppressedCGIndices.insert(idx - axCount)
            }
        }

        // メニュー補完段階で既に除外する CG 裏タブ分をオーナーの残り windowTabTitles から差し引き、
        // 後段の WindowFilter で別スペースの同名独立ウィンドウが二重消費されるのを防ぐ
        var consumedCGTabTitlesByAXOwner: [Int: [String]] = [:]
        for record in analysis.records where record.ownerIndex < axCount && record.targetIndex >= axCount {
            if let title = record.matchedTabTitle {
                consumedCGTabTitlesByAXOwner[record.ownerIndex, default: []].append(title)
            }
        }

        var remainingWindowTabTitlesByAXIndex: [Int: [String]] = [:]
        for (ownerIdx, consumedTitles) in consumedCGTabTitlesByAXOwner where !suppressedAXIndices.contains(ownerIdx) {
            let owner = axCandidates[ownerIdx]
            let validated = validateWindowTabTitles(
                owner.windowTabTitles,
                windowTitle: owner.title,
                applicationName: owner.applicationName
            )
            guard !validated.isEmpty else { continue }
            var remaining = validated
            // オーナー自身のアクティブタブ 1 件は残しつつ、除外済み CG 裏タブ分だけ 1 件ずつ取り除く
            let ownerTitle = trimmedNonEmpty(owner.title)
            var ownerTitleIndex = ownerTitle.flatMap { title in
                remaining.firstIndex(of: title) ?? remaining.firstIndex(where: {
                    WindowMenuCandidatePairing.titlesMatch(title, $0, applicationName: owner.applicationName)
                })
            }
            for consumed in consumedTitles {
                if let removeIdx = remaining.indices.first(where: { idx in
                    idx != ownerTitleIndex && remaining[idx] == consumed
                }) ?? remaining.indices.first(where: { idx in
                    idx != ownerTitleIndex
                        && WindowMenuCandidatePairing.titlesMatch(
                            remaining[idx],
                            consumed,
                            applicationName: owner.applicationName
                        )
                }) {
                    remaining.remove(at: removeIdx)
                    if let currentOwnerIdx = ownerTitleIndex, removeIdx < currentOwnerIdx {
                        ownerTitleIndex = currentOwnerIdx - 1
                    }
                }
            }
            remainingWindowTabTitlesByAXIndex[ownerIdx] = remaining.count >= 2 ? remaining : []
        }

        var inactiveTitles: [(title: String, applicationName: String)] = []
        for idx in axCandidates.indices where !suppressedAXIndices.contains(idx) {
            let owner = axCandidates[idx]
            let titles = inactiveTabTitles(
                for: owner.title,
                windowTabTitles: owner.windowTabTitles,
                applicationName: owner.applicationName
            )
            for tabTitle in titles {
                inactiveTitles.append((title: tabTitle, applicationName: owner.applicationName))
            }
        }

        return MenuPairingTabContext(
            suppressedAXIndices: suppressedAXIndices,
            suppressedCGIndices: suppressedCGIndices,
            inactiveTabTitles: inactiveTitles,
            remainingWindowTabTitlesByAXIndex: remainingWindowTabTitlesByAXIndex
        )
    }

    /// 指定の非アクティブタブ名に一致する候補群の中から、最も裏タブらしい 1 件を選出する
    /// - Parameters:
    ///   - inactiveTabTitle: 照合対象の非アクティブタブ名
    ///   - ownerIndex: タブ所有オーナー候補のインデックス
    ///   - owner: タブ所有オーナー候補
    ///   - ownerGroupSignature: オーナーの正規化済みタブグループ署名
    ///   - poolIndices: 同一 PID の全候補インデックス一覧
    ///   - candidates: 全生ウィンドウ候補配列
    ///   - suppressed: 既に裏タブとして消費済みのインデックス集合
    /// - Returns: 選出された候補インデックス（該当なし時は nil）
    private static func selectBestNamedInactiveTabCandidate(
        for inactiveTabTitle: String,
        ownerIndex: Int,
        owner: RawWindowCandidate,
        ownerGroupSignature: [String],
        poolIndices: [Int],
        candidates: [RawWindowCandidate],
        suppressed: Set<Int>
    ) -> Int? {
        var bestIndex: Int?
        var bestRank: InactiveTabMatchRank?

        for idx in poolIndices {
            guard idx != ownerIndex, !suppressed.contains(idx) else { continue }
            let candidate = candidates[idx]
            guard isEligibleInactiveTabCandidate(candidate) else { continue }

            guard let matchQuality = titleMatchQuality(
                candidate: candidate,
                inactiveTabTitle: inactiveTabTitle,
                applicationName: owner.applicationName
            ) else {
                continue
            }

            let candidateSignature = normalizedTabGroupSignature(candidate.windowTabTitles)
            let isSameTabGroup = !ownerGroupSignature.isEmpty && candidateSignature == ownerGroupSignature
            let isNearlyEqualBounds = WindowFilter.areBoundsNearlyEqual(owner.bounds, candidate.bounds)
            let distance = boundsManhattanDistance(owner.bounds, candidate.bounds)
            let offscreenPriority = (candidate.isOnScreen == false) ? 0 : 1
            let nonAXPriority = candidate.hasAXInfo ? 1 : 0
            let olderMRUTime = candidate.lastActivatedAt?.timeIntervalSinceReferenceDate ?? -Double.infinity
            let rank = InactiveTabMatchRank(
                sameTabGroupPriority: isSameTabGroup ? 0 : 1,
                exactTitlePriority: matchQuality,
                nearlyEqualBoundsPriority: isNearlyEqualBounds ? 0 : 1,
                boundsDistance: distance,
                offscreenPriority: offscreenPriority,
                nonAXPriority: nonAXPriority,
                olderMRUTime: olderMRUTime,
                reverseZOrder: -candidate.zOrderIndex
            )

            if let currentBest = bestRank {
                if rank < currentBest {
                    bestRank = rank
                    bestIndex = idx
                }
            } else {
                bestRank = rank
                bestIndex = idx
            }
        }

        return bestIndex
    }

    /// 候補が非アクティブ裏タブとして統合除外され得る安全条件を満たすか判定する
    /// - Parameter candidate: 判定対象の生ウィンドウ候補
    /// - Returns: 独立表示中ウィンドウおよび最小化ウィンドウでなければ true
    private static func isEligibleInactiveTabCandidate(_ candidate: RawWindowCandidate) -> Bool {
        // 最小化ウィンドウは独立したウィンドウであるため絶対に統合しない
        guard !candidate.isMinimized else { return false }
        // 現在操作スペース上に表示中の AX 実ウィンドウ同士は独立ウィンドウとして保護する
        if candidate.hasAXInfo && candidate.isOnScreen == true {
            return false
        }
        return true
    }

    /// 画面収録権限なし環境でタイトルを持たない画面外 `cg-*` 候補が、オーナーと同一座標の裏タブ候補か判定する
    /// - Parameters:
    ///   - candidate: 判定対象の生ウィンドウ候補
    ///   - owner: タブ所有オーナー候補
    /// - Returns: 無名の画面外裏タブ候補であれば true
    private static func isEligibleUnnamedOffscreenCGTab(
        _ candidate: RawWindowCandidate,
        owner: RawWindowCandidate
    ) -> Bool {
        guard !candidate.hasAXInfo,
              candidate.isOnScreen == false,
              !candidate.isMinimized,
              trimmedNonEmpty(candidate.title) == nil,
              trimmedNonEmpty(candidate.cgWindowName) == nil else {
            return false
        }
        return WindowFilter.areBoundsNearlyEqual(owner.bounds, candidate.bounds)
    }

    /// 候補のタイトル（`title` / `cgWindowName`）と非アクティブタブ名の一致度を返す（0: 完全一致、1: 省略・サフィックス一致、nil: 不一致）
    /// - Parameters:
    ///   - candidate: 判定対象の生ウィンドウ候補
    ///   - inactiveTabTitle: 非アクティブタブ名
    ///   - applicationName: 所有アプリケーションの表示名
    /// - Returns: 一致度（不一致時は nil）
    private static func titleMatchQuality(
        candidate: RawWindowCandidate,
        inactiveTabTitle: String,
        applicationName: String
    ) -> Int? {
        let candidateTexts = [trimmedNonEmpty(candidate.title), trimmedNonEmpty(candidate.cgWindowName)]
            .compactMap { $0 }
        guard !candidateTexts.isEmpty else { return nil }

        if candidateTexts.contains(inactiveTabTitle) {
            return 0
        }
        if candidateTexts.contains(where: {
            WindowMenuCandidatePairing.titlesMatch($0, inactiveTabTitle, applicationName: applicationName)
        }) {
            return 1
        }
        return nil
    }

    /// 2 つのタブ付き候補を比較し、どちらをタブグループの代表（オーナー）として優先すべきか判定する
    /// - Parameters:
    ///   - lhs: 比較元の候補
    ///   - rhs: 比較先の候補
    /// - Returns: lhs を代表として優先すべき場合は true
    private static func isHigherPriorityTabOwner(
        _ lhs: RawWindowCandidate,
        than rhs: RawWindowCandidate
    ) -> Bool {
        let lhsOnScreen = lhs.isOnScreen == true
        let rhsOnScreen = rhs.isOnScreen == true
        if lhsOnScreen != rhsOnScreen {
            return lhsOnScreen
        }
        if lhs.isMinimized != rhs.isMinimized {
            return !lhs.isMinimized
        }
        if lhs.hasAXInfo != rhs.hasAXInfo {
            return lhs.hasAXInfo
        }
        switch (lhs.lastActivatedAt, rhs.lastActivatedAt) {
        case let (.some(lDate), .some(rDate)) where lDate != rDate:
            return lDate > rDate
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        default:
            break
        }
        return lhs.zOrderIndex < rhs.zOrderIndex
    }

    /// タブタイトル配列から順序非依存の正規化グループ署名を構築する
    /// - Parameter tabTitles: タブタイトル一覧
    /// - Returns: トリム・ソート済みのタブタイトル配列（2 件未満時は空配列）
    private static func normalizedTabGroupSignature(_ tabTitles: [String]) -> [String] {
        let cleaned = tabTitles.compactMap(trimmedNonEmpty)
        guard cleaned.count >= 2 else { return [] }
        return cleaned.sorted()
    }

    /// 2 つのウィンドウ矩形間のマンハッタン距離を計算する
    /// - Parameters:
    ///   - lhs: 比較元の矩形
    ///   - rhs: 比較先の矩形
    /// - Returns: 各座標・辺の差分絶対値合計
    private static func boundsManhattanDistance(_ lhs: WindowBounds, _ rhs: WindowBounds) -> Double {
        abs(lhs.x - rhs.x)
            + abs(lhs.y - rhs.y)
            + abs(lhs.width - rhs.width)
            + abs(lhs.height - rhs.height)
    }

    /// 前後空白除去後に空でない文字列を返す
    /// - Parameter value: 対象のオプショナル文字列
    /// - Returns: 非空のトリム済み文字列（空または nil の場合は nil）
    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
