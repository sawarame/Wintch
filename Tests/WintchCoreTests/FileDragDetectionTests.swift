import Foundation
import os
import Testing
@testable import WintchCore

/// ファイルドラッグ判定ドメインロジックおよび HotKeyMonitorService のドラッグ追跡ライフサイクルを検証するテストスイート
@Suite("ファイルドラッグ検知・Tab起動テスト")
struct FileDragDetectionTests {
    // MARK: - Domain 純粋ロジック

    /// ファイル関連ペーストボード型すべてがファイルドラッグとして判定されることを検証する
    @Test("FileDragDetection はファイル URL・レガシーファイル名・ファイルプロミス型をファイルドラッグと判定する")
    func detectsSupportedFilePasteboardTypes() {
        let supportedTypes = [
            "public.file-url",
            "NSFilenamesPboardType",
            "com.apple.NSFilePromiseItemMetaData",
            "com.apple.pasteboard.promised-file-url",
            "com.apple.pasteboard.promised-file-content-type",
            "NSFileContentsPboardType",
        ]

        for typeIdentifier in supportedTypes {
            let snapshot = FileDragPasteboardSnapshot(
                changeCount: 11,
                typeIdentifiers: [typeIdentifier]
            )
            let detected = FileDragDetection.isFileDragActive(
                isFeatureEnabled: true,
                isLeftMouseDown: true,
                dragStartChangeCount: 10,
                currentSnapshot: snapshot
            )
            #expect(detected == true, "型 \(typeIdentifier) がファイルドラッグとして判定されませんでした")
        }
    }

    /// テキスト・画像・Web URL 単体などの非ファイルドラッグを除外することを検証する
    @Test("FileDragDetection はテキスト・画像・通常 URL のドラッグを誤検知しない")
    func ignoresNonFileDragPasteboardTypes() {
        let nonFileTypeSets: [Set<String>] = [
            [],
            ["public.utf8-plain-text"],
            ["public.html", "public.rtf"],
            ["public.png", "public.tiff"],
            ["public.url", "public.utf8-plain-text"],
        ]

        for types in nonFileTypeSets {
            let snapshot = FileDragPasteboardSnapshot(changeCount: 21, typeIdentifiers: types)
            let detected = FileDragDetection.isFileDragActive(
                isFeatureEnabled: true,
                isLeftMouseDown: true,
                dragStartChangeCount: 20,
                currentSnapshot: snapshot
            )
            #expect(detected == false, "非ファイル型 \(types) が誤ってファイルドラッグと判定されました")
        }
    }

    /// 機能無効・左ボタン非押下・changeCount 未変化・開始基準未記録のいずれでも false になることを検証する
    @Test("FileDragDetection は前提条件や changeCount 変化を満たさない場合に false を返す")
    func requiresFeatureEnabledMouseDownAndChangeCountDiff() {
        let fileSnapshot = FileDragPasteboardSnapshot(
            changeCount: 5,
            typeIdentifiers: ["public.file-url"]
        )

        // 機能 OFF
        #expect(FileDragDetection.isFileDragActive(
            isFeatureEnabled: false,
            isLeftMouseDown: true,
            dragStartChangeCount: 4,
            currentSnapshot: fileSnapshot
        ) == false)

        // 左ボタン非押下
        #expect(FileDragDetection.isFileDragActive(
            isFeatureEnabled: true,
            isLeftMouseDown: false,
            dragStartChangeCount: 4,
            currentSnapshot: fileSnapshot
        ) == false)

        // 開始時 changeCount 未記録
        #expect(FileDragDetection.isFileDragActive(
            isFeatureEnabled: true,
            isLeftMouseDown: true,
            dragStartChangeCount: nil,
            currentSnapshot: fileSnapshot
        ) == false)

        // 過去ドラッグの残存（changeCount が leftMouseDown 時点と同一）
        #expect(FileDragDetection.isFileDragActive(
            isFeatureEnabled: true,
            isLeftMouseDown: true,
            dragStartChangeCount: 5,
            currentSnapshot: fileSnapshot
        ) == false)
    }

    // MARK: - HotKeyMonitorService ドラッグ追跡統合テスト

    /// ファイルドラッグ開始から Tab 起動・移動・確定・左ボタン解放キャンセルまでの一連の挙動を検証する
    @Test("HotKeyMonitorService はファイルドラッグ中の Tab のみ起動イベントを通知し非ドラッグ時はペーストボードを参照しない")
    @MainActor
    func monitorTracksFileDragLifecycleAndAvoidsIdlePasteboardLookup() {
        struct StubState: Sendable {
            var snapshot = FileDragPasteboardSnapshot(changeCount: 100, typeIdentifiers: ["public.file-url"])
            var lookupCount = 0
        }
        let stub = OSAllocatedUnfairLock(initialState: StubState())

        let service = HotKeyMonitorService(
            dragPasteboardSnapshotProvider: {
                stub.withLock { state in
                    state.lookupCount += 1
                    return state.snapshot
                }
            }
        )

        var receivedEvents: [HotKeyEvent] = []
        service.onEvent = { event in
            receivedEvents.append(event)
            if case .dragTriggerPressed = event, service.activeMode == .inactive {
                service.activeMode = .dragNormal
            } else if case .confirmSelectionPressed = event {
                service.activeMode = .inactive
            } else if case .dragSessionEnded = event {
                service.activeMode = .inactive
            }
        }

        // 1. 通常時（左ボタン非押下）の Tab 押下はペーストボード参照なしで即通過する
        let plainTabConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(plainTabConsumed == false)
        #expect(receivedEvents.isEmpty)
        #expect(stub.withLock { $0.lookupCount } == 0)

        // 2. 左ボタン押下後にペーストボードが未変化（過去のファイルドラッグ残存）なら起動しない
        service.processLeftMouseDown()
        service.processLeftMouseDragged(at: 10.0)
        let lookupCountAfterStaleDrag = stub.withLock { $0.lookupCount }
        let staleDragConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(staleDragConsumed == false)
        #expect(receivedEvents.isEmpty)
        // CGEventTap コールバック経路（processKeyDown）では NSPasteboard への同期参照を行わない
        #expect(stub.withLock { $0.lookupCount } == lookupCountAfterStaleDrag)

        // 3. ペーストボードがテキスト型で更新されてもファイルドラッグではないため起動しない
        stub.withLock { state in
            state.snapshot = FileDragPasteboardSnapshot(
                changeCount: 101,
                typeIdentifiers: ["public.utf8-plain-text"]
            )
        }
        service.processLeftMouseDragged(at: 10.1)
        let lookupCountAfterTextDrag = stub.withLock { $0.lookupCount }
        let textDragConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(textDragConsumed == false)
        #expect(receivedEvents.isEmpty)
        #expect(stub.withLock { $0.lookupCount } == lookupCountAfterTextDrag)

        // 4. ファイル URL 型で更新された状態でドラッグ検知されると Tab で起動し、Shift+Tab 移動・Space 確定ができる
        stub.withLock { state in
            state.snapshot = FileDragPasteboardSnapshot(
                changeCount: 102,
                typeIdentifiers: ["public.file-url"]
            )
        }
        service.processLeftMouseDragged(at: 10.2)
        let lookupCountAfterFileDragConfirmed = stub.withLock { $0.lookupCount }
        // 一度ファイルドラッグが確定した後は、追加のドラッグイベントでも不要なペーストボード参照を行わない
        service.processLeftMouseDragged(at: 10.3)
        #expect(stub.withLock { $0.lookupCount } == lookupCountAfterFileDragConfirmed)

        let fileDragTabConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(fileDragTabConsumed == true)
        #expect(service.activeMode == .dragNormal)
        #expect(stub.withLock { $0.lookupCount } == lookupCountAfterFileDragConfirmed)

        let shiftTabConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [.shift],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(shiftTabConsumed == true)

        let spaceConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.spaceKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(spaceConsumed == true)
        #expect(service.activeMode == .inactive)
        #expect(receivedEvents == [
            .dragTriggerPressed(isShiftPressed: false),
            .dragTriggerPressed(isShiftPressed: true),
            .confirmSelectionPressed,
        ])

        // 5. 同じドラッグ中に再度 Tab で起動したあと左ボタンを離すと .dragSessionEnded が送出され追跡状態もリセットされる
        receivedEvents.removeAll()
        let secondLaunchConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(secondLaunchConsumed == true)
        #expect(service.activeMode == .dragNormal)
        #expect(stub.withLock { $0.lookupCount } == lookupCountAfterFileDragConfirmed)

        service.processLeftMouseUp(dispatchSynchronouslyOnMain: true)
        #expect(service.activeMode == .inactive)
        #expect(receivedEvents == [
            .dragTriggerPressed(isShiftPressed: false),
            .dragSessionEnded,
        ])

        // 6. 機能 OFF 時は leftMouseDown / leftMouseDragged / Tab ともにペーストボード参照を行わず起動しない
        receivedEvents.removeAll()
        service.updateDragTabSwitcherEnabled(false)
        let lookupCountBeforeDisabled = stub.withLock { $0.lookupCount }
        service.processLeftMouseDown()
        stub.withLock { state in
            state.snapshot = FileDragPasteboardSnapshot(
                changeCount: 103,
                typeIdentifiers: ["public.file-url"]
            )
        }
        service.processLeftMouseDragged(at: 11.0)
        let disabledTabConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(disabledTabConsumed == false)
        #expect(receivedEvents.isEmpty)
        #expect(stub.withLock { $0.lookupCount } == lookupCountBeforeDisabled)
    }

    /// 連続した左マウスドラッグイベントでペーストボード参照がスロットリングされることを検証する
    @Test("HotKeyMonitorService は短時間の連続ドラッグでペーストボード参照をスロットリングする")
    @MainActor
    func throttlesRepeatedDragPasteboardChecksBeforeConfirmation() {
        struct StubState: Sendable {
            var snapshot = FileDragPasteboardSnapshot(changeCount: 200, typeIdentifiers: [])
            var lookupCount = 0
        }
        let stub = OSAllocatedUnfairLock(initialState: StubState())
        let service = HotKeyMonitorService(
            dragPasteboardSnapshotProvider: {
                stub.withLock { state in
                    state.lookupCount += 1
                    return state.snapshot
                }
            }
        )

        service.processLeftMouseDown()
        let countAfterMouseDown = stub.withLock { $0.lookupCount }
        #expect(countAfterMouseDown == 1)

        // 初回ドラッグは即座に確認される
        service.processLeftMouseDragged(at: 20.00)
        #expect(stub.withLock { $0.lookupCount } == 2)

        // スロットル間隔（40ms）未満の連続イベントはペーストボード参照をスキップする
        service.processLeftMouseDragged(at: 20.01)
        service.processLeftMouseDragged(at: 20.03)
        #expect(stub.withLock { $0.lookupCount } == 2)

        // スロットル間隔経過後は再び確認され、ファイルドラッグ成立を確定できる
        stub.withLock { state in
            state.snapshot = FileDragPasteboardSnapshot(changeCount: 201, typeIdentifiers: ["public.file-url"])
        }
        service.processLeftMouseDragged(at: 20.05)
        #expect(stub.withLock { $0.lookupCount } == 3)

        let tabConsumed = service.processKeyDown(
            keyCode: HotKeyMonitorService.tabKeyCode,
            modifiers: [],
            source: .cgEventTap,
            dispatchSynchronouslyOnMain: true
        )
        #expect(tabConsumed == true)
        #expect(stub.withLock { $0.lookupCount } == 3)
    }
}
