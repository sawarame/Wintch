import Foundation
import Testing
@testable import WintchCore

/// WindowSorter の MRU および Zオーダーソートロジックを検証するテストスイート
@Suite("WindowSorter テスト")
struct WindowSorterTests {
    /// lastActivatedAt の新しい順に並び、未記録のものは後ろで zOrderIndex 昇順になることを検証する
    @Test("MRU日時降順とZオーダー昇順のハイブリッドソート")
    func sortByMRUAndZOrder() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let older = now.addingTimeInterval(-60)

        let entries = [
            WindowEntry(id: "untracked-back", pid: 1, applicationName: "A", windowTitle: "1", lastActivatedAt: nil, zOrderIndex: 5),
            WindowEntry(id: "older", pid: 2, applicationName: "B", windowTitle: "2", lastActivatedAt: older, zOrderIndex: 2),
            WindowEntry(id: "untracked-front", pid: 3, applicationName: "C", windowTitle: "3", lastActivatedAt: nil, zOrderIndex: 1),
            WindowEntry(id: "newest", pid: 4, applicationName: "D", windowTitle: "4", lastActivatedAt: now, zOrderIndex: 4)
        ]

        let sorted = WindowSorter.sortByMRU(entries)
        #expect(sorted.map(\.id) == ["newest", "older", "untracked-front", "untracked-back"])
    }

    /// すべての日時が未記録の場合、システム重なり順 (zOrderIndex) の昇順になることを検証する
    @Test("MRU未記録のみの場合はZオーダー昇順で並ぶ")
    func sortFallbackToZOrderOnly() {
        let entries = [
            WindowEntry(id: "w3", pid: 1, applicationName: "A", windowTitle: "3", zOrderIndex: 10),
            WindowEntry(id: "w1", pid: 2, applicationName: "B", windowTitle: "1", zOrderIndex: 0),
            WindowEntry(id: "w2", pid: 3, applicationName: "C", windowTitle: "2", zOrderIndex: 3)
        ]

        let sorted = WindowSorter.sortByMRU(entries)
        #expect(sorted.map(\.id) == ["w1", "w2", "w3"])
    }

    /// OS 最前面アプリの現在表示中ウィンドウが MRU 先頭でなかった場合、他ウィンドウの相対順序を保ったまま先頭へ整合されることを検証する
    @Test("alignFrontmostWindow は現在最前面ウィンドウを他要素の相対順序を保ったまま先頭へ整合する")
    func alignFrontmostWindowPromotesCurrentFrontmostPreservingRelativeOrder() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        // 本来は w2 が現在の最前面、w1 が直前のウィンドウ、w3 が 3 番目だが、
        // w2 の MRU 更新遅延で [w1, w3, w2] になっている状態を想定
        let sorted = [
            WindowEntry(id: "w1", pid: 100, applicationName: "Browser", windowTitle: "Prev", isOnScreen: true, lastActivatedAt: now.addingTimeInterval(-1), zOrderIndex: 1),
            WindowEntry(id: "w3", pid: 100, applicationName: "Browser", windowTitle: "Third", isOnScreen: true, lastActivatedAt: now.addingTimeInterval(-2), zOrderIndex: 2),
            WindowEntry(id: "w2", pid: 100, applicationName: "Browser", windowTitle: "Current", isOnScreen: true, lastActivatedAt: now.addingTimeInterval(-10), zOrderIndex: 0)
        ]

        let aligned = WindowSorter.alignFrontmostWindow(
            in: sorted,
            frontmostApplicationPID: 100
        )
        #expect(aligned.map(\.id) == ["w2", "w1", "w3"])
    }

    /// preferredFrontmostWindowID が指定されている場合は Z オーダーより優先して該当ウィンドウを先頭へ整合することを検証する
    @Test("alignFrontmostWindow は preferredFrontmostWindowID が一致する場合に優先的に先頭へ配置する")
    func alignFrontmostWindowRespectsPreferredFrontmostWindowID() {
        let sorted = [
            WindowEntry(id: "w1", pid: 100, applicationName: "Editor", windowTitle: "Win 1", isOnScreen: true, zOrderIndex: 0),
            WindowEntry(id: "w2", pid: 100, applicationName: "Editor", windowTitle: "Win 2", isOnScreen: true, zOrderIndex: 1),
            WindowEntry(id: "w3", pid: 200, applicationName: "Terminal", windowTitle: "Shell", isOnScreen: true, zOrderIndex: 2)
        ]

        let aligned = WindowSorter.alignFrontmostWindow(
            in: sorted,
            frontmostApplicationPID: 100,
            preferredFrontmostWindowID: "w2"
        )
        #expect(aligned.map(\.id) == ["w2", "w1", "w3"])
    }

    /// 最前面アプリが非通常アプリ（nil）または表示中の通常ウィンドウが存在しない場合は元の順序を変更しないことを検証する
    @Test("alignFrontmostWindow は非通常アプリや表示中ウィンドウ不在時に並び順を変更しない")
    func alignFrontmostWindowLeavesOrderUnchangedWhenFrontmostUnavailable() {
        let sorted = [
            WindowEntry(id: "w1", pid: 100, applicationName: "AppA", windowTitle: "A", isOnScreen: true, zOrderIndex: 1),
            WindowEntry(id: "w2", pid: 200, applicationName: "AppB", windowTitle: "B", isMinimized: true, isOnScreen: false, zOrderIndex: 0),
            WindowEntry(id: "w3", pid: 200, applicationName: "AppB", windowTitle: "B2", isMinimized: false, isOnScreen: false, zOrderIndex: 2)
        ]

        // 非通常アプリ最前面（nil）
        #expect(
            WindowSorter.alignFrontmostWindow(
                in: sorted,
                frontmostApplicationPID: nil
            ).map(\.id) == ["w1", "w2", "w3"]
        )
        // 最前面アプリ PID=200 のウィンドウは最小化・別スペースのみ
        #expect(
            WindowSorter.alignFrontmostWindow(
                in: sorted,
                frontmostApplicationPID: 200
            ).map(\.id) == ["w1", "w2", "w3"]
        )
        // すでに先頭にある場合は無変更
        #expect(
            WindowSorter.alignFrontmostWindow(
                in: sorted,
                frontmostApplicationPID: 100
            ).map(\.id) == ["w1", "w2", "w3"]
        )
    }
}
