import Foundation

/// ドラッグペーストボード（`NSPasteboard(name: .drag)`）から取得した状態スナップショット
public struct FileDragPasteboardSnapshot: Equatable, Sendable {
    /// ペーストボードの変更カウンタ
    public let changeCount: Int

    /// ペーストボードに格納されている型識別子（UTI / レガシー型名）の集合
    public let typeIdentifiers: Set<String>

    /// ドラッグペーストボードのスナップショットを初期化する
    /// - Parameters:
    ///   - changeCount: ペーストボードの変更カウンタ
    ///   - typeIdentifiers: 格納されている型識別子の集合
    public init(changeCount: Int, typeIdentifiers: Set<String>) {
        self.changeCount = changeCount
        self.typeIdentifiers = typeIdentifiers
    }
}

/// ファイルドラッグ中かどうかを OS API に依存せず純粋判定するドメインロジック
public enum FileDragDetection {
    /// ファイルまたはファイルプロミスのドラッグを示すペーストボード型識別子集合
    public static let filePasteboardTypeIdentifiers: Set<String> = [
        // 標準ファイル URL（NSPasteboard.PasteboardType.fileURL）
        "public.file-url",
        // レガシー互換ファイル名配列
        "NSFilenamesPboardType",
        // ファイルプロミス関連（ブラウザ・メール・写真アプリ等からの遅延ファイル提供）
        "com.apple.NSFilePromiseItemMetaData",
        "com.apple.pasteboard.promised-file-url",
        "com.apple.pasteboard.promised-file-content-type",
        // ファイル内容ペーストボード型（NSPasteboard.PasteboardType.fileContents）
        "NSFileContentsPboardType",
    ]

    /// 指定されたペーストボード型識別子集合にファイル関連型が含まれるか判定する
    /// - Parameter typeIdentifiers: ペーストボードに格納されている型識別子集合
    /// - Returns: ファイル関連型が 1 つ以上含まれる場合は true
    public static func containsFileType(in typeIdentifiers: Set<String>) -> Bool {
        !typeIdentifiers.isDisjoint(with: filePasteboardTypeIdentifiers)
    }

    /// 現在のマウス押下状態とドラッグペーストボード変化からファイルドラッグ中か判定する
    /// - Parameters:
    ///   - isFeatureEnabled: ファイルドラッグ中 Tab 起動機能が設定で有効か
    ///   - isLeftMouseDown: 左マウスボタンが現在押下中か
    ///   - dragStartChangeCount: 左マウスボタン押下開始時点のドラッグペーストボード変更カウンタ
    ///   - currentSnapshot: 判定時点のドラッグペーストボード状態スナップショット
    /// - Returns: ファイルドラッグ中と判定できる場合は true
    public static func isFileDragActive(
        isFeatureEnabled: Bool,
        isLeftMouseDown: Bool,
        dragStartChangeCount: Int?,
        currentSnapshot: FileDragPasteboardSnapshot
    ) -> Bool {
        guard isFeatureEnabled,
              isLeftMouseDown,
              let dragStartChangeCount else {
            return false
        }

        // 左マウス押下開始時点からドラッグペーストボードが更新されていない場合は
        // 過去のドラッグ履歴残存や通常のテキスト選択・ウィンドウ移動とみなして除外する
        guard currentSnapshot.changeCount != dragStartChangeCount else {
            return false
        }

        return containsFileType(in: currentSnapshot.typeIdentifiers)
    }
}
