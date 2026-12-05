import AppKit
import SwiftUI
import Testing
@testable import WintchCore

/// ウィンドウキャプチャ未取得時のスケルトンスクリーン表示および各キャプチャ系ビューへの統合を検証するテストスイート
@MainActor
@Suite("WindowCaptureSkeletonView テスト")
struct WindowCaptureSkeletonViewTests {
    /// SwiftUI の値ツリーを再帰走査し、含まれる型名一覧を収集するテストヘルパー
    /// - Parameters:
    ///   - value: 走査対象の任意の値
    ///   - visitedTypeNames: 発見した型名を追記する配列
    ///   - depth: 無限再帰を防ぐための現在深さ
    private func collectSwiftUITypeNames(
        _ value: Any,
        visitedTypeNames: inout [String],
        depth: Int = 0
    ) {
        guard depth < 32 else { return }

        let mirror = Mirror(reflecting: value)
        let typeName = String(describing: mirror.subjectType)
        visitedTypeNames.append(typeName)

        for child in mirror.children {
            collectSwiftUITypeNames(
                child.value,
                visitedTypeNames: &visitedTypeNames,
                depth: depth + 1
            )
        }
    }

    /// テスト用のダミーサムネイル画像を生成する
    /// - Returns: 64 × 40pt の塗りつぶし済み `NSImage`
    private func makeDummyThumbnail() -> NSImage {
        let image = NSImage(size: NSSize(width: 64, height: 40))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 64, height: 40)).fill()
        image.unlockFocus()
        return image
    }

    /// テスト用のダミー検索結果エントリを生成する
    /// - Returns: 表示テスト用の `WindowSearchResult`
    private func makeSampleSearchResult() -> WindowSearchResult {
        WindowSearchResult(
            entry: WindowEntry(
                id: "skeleton-test-window",
                cgWindowID: 9001,
                pid: 42,
                bundleIdentifier: "com.example.skeleton",
                applicationName: "SampleApp",
                windowTitle: "メインウィンドウ"
            ),
            score: 100
        )
    }

    /// 外観モード・サーフェス・選択状態に応じた配色パレットが適切な明暗トーンと選択時コントラストを返すことを検証する
    @Test("ライト／ダークおよびサーフェス・選択状態ごとに適切な配色パレットが解決される")
    func paletteResolvesDistinctLightAndDarkTones() {
        for surface in [WindowCaptureSkeletonSurface.card, .stageManager] {
            let darkUnselected = WindowCaptureSkeletonPalette.resolve(
                colorScheme: .dark,
                surface: surface,
                isOnSelectedBackground: false
            )
            let darkSelected = WindowCaptureSkeletonPalette.resolve(
                colorScheme: .dark,
                surface: surface,
                isOnSelectedBackground: true
            )
            let lightUnselected = WindowCaptureSkeletonPalette.resolve(
                colorScheme: .light,
                surface: surface,
                isOnSelectedBackground: false
            )
            let lightSelected = WindowCaptureSkeletonPalette.resolve(
                colorScheme: .light,
                surface: surface,
                isOnSelectedBackground: true
            )

            // ダークモードでは明色のバー、ライトモードでは暗色のバーで構成される
            #expect(darkUnselected.primaryBarWhite == 1.0)
            #expect(lightUnselected.primaryBarWhite == 0.0)
            #expect(darkUnselected.trafficLightWhite == 1.0)
            #expect(lightUnselected.trafficLightWhite == 0.0)

            // 選択背景上では非選択時より視認性（不透明度）が維持・強調される
            #expect(darkSelected.primaryBarOpacity > darkUnselected.primaryBarOpacity)
            #expect(lightSelected.primaryBarOpacity > lightUnselected.primaryBarOpacity)
            #expect(darkSelected.canvasOpacity > darkUnselected.canvasOpacity)
            #expect(lightSelected.canvasOpacity > lightUnselected.canvasOpacity)
        }
    }

    /// スケルトン単体がアイコン画像やアニメーションを含まず、各表示形式の枠サイズへ崩れず収まることを検証する
    @Test("標準・コンパクト両スタイルのスケルトンが画像非含有かつ指定枠サイズで描画される")
    func skeletonStylesContainShapesWithoutImagesAndFitTargetFrames() {
        let cases: [(WindowCaptureSkeletonStyle, WindowCaptureSkeletonSurface, CGSize)] = [
            (.standard, .card, CGSize(width: 200, height: SwitcherCaptureCardView.previewHeight)),
            (.standard, .stageManager, CGSize(width: 232, height: SwitcherStageManagerLayout.previewHeight)),
            (.compact, .card, CGSize(width: SwitcherListView.captureThumbnailWidth, height: SwitcherListView.captureThumbnailHeight))
        ]

        for (style, surface, targetSize) in cases {
            let skeleton = WindowCaptureSkeletonView(
                style: style,
                surface: surface,
                isOnSelectedBackground: false
            )

            var typeNames: [String] = []
            collectSwiftUITypeNames(skeleton.body, visitedTypeNames: &typeNames)
            #expect(!typeNames.contains("Image"))
            #expect(typeNames.contains { $0.contains("Circle") })
            #expect(typeNames.contains { $0.contains("Capsule") })

            let hostingView = NSHostingView(
                rootView: skeleton.frame(width: targetSize.width, height: targetSize.height)
            )
            hostingView.layoutSubtreeIfNeeded()
            #expect(hostingView.fittingSize.width == targetSize.width)
            #expect(hostingView.fittingSize.height == targetSize.height)
        }
    }

    /// 通常スイッチャー「キャプチャ表示型」で未取得時はスケルトン、取得済み時は実サムネイルが表示され寸法とクローズ表示が維持されることを検証する
    @Test("通常スイッチャーキャプチャカードが未取得時にスケルトン、取得済み時に実画像へ切り替わる")
    func captureGridCardSwitchesBetweenSkeletonAndThumbnail() {
        let entry = makeSampleSearchResult().entry
        let thumbnail = makeDummyThumbnail()

        for isClosing in [false, true] {
            let placeholderCard = SwitcherCaptureCardView(
                entry: entry,
                thumbnail: nil,
                isSelected: true,
                isClosing: isClosing,
                titleTruncationMode: .middle,
                language: .japanese
            )
            var placeholderTypes: [String] = []
            collectSwiftUITypeNames(placeholderCard.previewArea, visitedTypeNames: &placeholderTypes)
            #expect(placeholderTypes.contains("WindowCaptureSkeletonView"))
            #expect(!placeholderTypes.contains("Image"))

            let placeholderHosting = NSHostingView(rootView: placeholderCard)
            placeholderHosting.layoutSubtreeIfNeeded()
            #expect(placeholderHosting.fittingSize.width == SwitcherGridLayout.cardWidth)
            #expect(placeholderHosting.fittingSize.height == SwitcherCaptureCardView.cardBodyHeight)

            if isClosing {
                var bodyTypes: [String] = []
                collectSwiftUITypeNames(placeholderCard.body, visitedTypeNames: &bodyTypes)
                #expect(bodyTypes.contains("SwitcherClosingIndicatorView"))
            }
        }

        let capturedCard = SwitcherCaptureCardView(
            entry: entry,
            thumbnail: thumbnail,
            isSelected: false,
            isClosing: false,
            titleTruncationMode: .middle,
            language: .japanese
        )
        var capturedTypes: [String] = []
        collectSwiftUITypeNames(capturedCard.previewArea, visitedTypeNames: &capturedTypes)
        #expect(capturedTypes.contains("Image"))
        #expect(!capturedTypes.contains("WindowCaptureSkeletonView"))
    }

    /// ステージマネージャ型で未取得時は 3D プレビュー枠にスケルトンを表示し、取得済み時は実サムネイルへ切り替わることを検証する
    @Test("ステージマネージャカードが未取得時にスケルトン、取得済み時に実画像へ切り替わる")
    func stageManagerCardSwitchesBetweenSkeletonAndThumbnail() {
        let result = makeSampleSearchResult()
        let appIcon = NSImage(size: NSSize(width: 32, height: 32))
        let thumbnail = makeDummyThumbnail()

        let placeholderCard = StageManagerWindowCardView(
            result: result,
            thumbnail: nil,
            icon: appIcon,
            badgeLabel: nil,
            isSelected: false,
            isHovered: false,
            isClosing: true,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )

        var placeholderTypes: [String] = []
        collectSwiftUITypeNames(placeholderCard.previewContent, visitedTypeNames: &placeholderTypes)
        #expect(placeholderTypes.contains("WindowCaptureSkeletonView"))
        #expect(!placeholderTypes.contains("Image"))
        #expect(placeholderTypes.contains("SwitcherClosingIndicatorView"))

        let previewHosting = NSHostingView(
            rootView: placeholderCard.previewContent.frame(width: 232)
        )
        previewHosting.layoutSubtreeIfNeeded()
        #expect(previewHosting.fittingSize.height == SwitcherStageManagerLayout.previewHeight)

        let capturedCard = StageManagerWindowCardView(
            result: result,
            thumbnail: thumbnail,
            icon: appIcon,
            badgeLabel: nil,
            isSelected: true,
            isHovered: false,
            isClosing: false,
            showsAppNameHighlight: false,
            titleTruncationMode: .middle,
            language: .japanese,
            onHoverChanged: { _ in }
        )

        var capturedTypes: [String] = []
        collectSwiftUITypeNames(capturedCard.previewContent, visitedTypeNames: &capturedTypes)
        #expect(capturedTypes.contains("Image"))
        #expect(!capturedTypes.contains("WindowCaptureSkeletonView"))
    }

    /// 検索ランチャー「キャプチャ表示型」の小型サムネイル枠（80 × 50pt）で未取得時はコンパクトスケルトン、取得済み時は実サムネイルが表示されることを検証する
    @Test("検索ランチャーキャプチャ行が未取得時にコンパクトスケルトン、取得済み時に実画像へ切り替わる")
    func launcherCaptureRowSwitchesBetweenCompactSkeletonAndThumbnail() {
        let result = makeSampleSearchResult()
        let appIcon = NSImage(size: NSSize(width: 24, height: 24))
        let thumbnail = makeDummyThumbnail()

        let placeholderRow = SwitcherCaptureRowView(
            result: result,
            thumbnail: nil,
            icon: appIcon,
            badgeLabel: nil,
            isSelected: false,
            isClosing: false,
            showsAppHeader: true,
            titleTruncationMode: .middle,
            language: .japanese
        )

        var placeholderTypes: [String] = []
        collectSwiftUITypeNames(placeholderRow.thumbnailPreview, visitedTypeNames: &placeholderTypes)
        #expect(placeholderTypes.contains("WindowCaptureSkeletonView"))
        #expect(!placeholderTypes.contains("Image"))

        let previewHosting = NSHostingView(
            rootView: placeholderRow.thumbnailPreview
                .frame(
                    width: SwitcherListView.captureThumbnailWidth,
                    height: SwitcherListView.captureThumbnailHeight
                )
        )
        previewHosting.layoutSubtreeIfNeeded()
        #expect(previewHosting.fittingSize.width == SwitcherListView.captureThumbnailWidth)
        #expect(previewHosting.fittingSize.height == SwitcherListView.captureThumbnailHeight)

        let capturedRow = SwitcherCaptureRowView(
            result: result,
            thumbnail: thumbnail,
            icon: appIcon,
            badgeLabel: nil,
            isSelected: true,
            isClosing: false,
            showsAppHeader: false,
            titleTruncationMode: .middle,
            language: .japanese
        )

        var capturedTypes: [String] = []
        collectSwiftUITypeNames(capturedRow.thumbnailPreview, visitedTypeNames: &capturedTypes)
        #expect(capturedTypes.contains("Image"))
        #expect(!capturedTypes.contains("WindowCaptureSkeletonView"))
    }
}
