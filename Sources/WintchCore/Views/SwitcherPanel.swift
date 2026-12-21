import AppKit
import SwiftUI

/// 他アプリのフォーカスを奪わずに画面最前面へフローティング表示する NSPanel ラッパー
/// ランチャーモード時は IME 入力のために一時的なアプリアクティブ化および上端固定リサイズを制御する
@MainActor
public final class SwitcherPanel: NSPanel {
    /// パネルが外部クリック等でフォーカスを失った際に呼ばれるキャンセル通知
    public var onResignActive: (() -> Void)?

    /// レイアウト計算直前に表示先ディスプレイの利用可能サイズを伝える通知
    public var onPrepareScreenSize: ((CGSize) -> Void)?

    /// 現在の表示セッションで配置対象となっているディスプレイの有効表示領域（AppKit グローバル座標系）
    public private(set) var currentTargetVisibleFrame: CGRect?

    /// ランチャー表示中に上端位置を固定するための Y 座標アンカー（AppKit 座標系での frame.maxY）
    private var anchoredTopY: CGFloat?

    /// 下端配置（ステージマネージャ型・下）でリサイズ時も下端位置を固定するための Y 座標アンカー（AppKit 座標系での frame.minY）
    private var anchoredBottomY: CGFloat?

    /// 縦中央配置（通常スイッチャーのアイコン型・キャプチャ表示型・左右ステージマネージャ型）でリサイズ時も縦中央を維持するための Y 座標アンカー（AppKit 座標系での frame.midY）
    private var anchoredCenterY: CGFloat?

    /// 水平中央配置（`.centered` / `.upperAnchored` / `.topCentered` / `.bottomCentered`）でリサイズ時も水平中央を維持するための X 座標アンカー（AppKit 座標系での frame.midX）
    private var anchoredCenterX: CGFloat?

    /// ステージマネージャ型左配置表示中に左端位置を固定するための X 座標アンカー（AppKit 座標系での frame.minX）
    private var anchoredLeftX: CGFloat?

    /// ステージマネージャ型右配置表示中に右端位置を固定するための X 座標アンカー（AppKit 座標系での frame.maxX）
    private var anchoredRightX: CGFloat?

    /// 現在の表示セッションで適用しているパネル配置スタイル
    private var currentPlacement: SwitcherPanelVerticalPlacement = .upperAnchored

    /// ランチャーモード起動直前に最前面だったアプリケーション（キャンセル時のフォーカス復元用）
    private var previousFrontmostApp: NSRunningApplication?

    /// 現在のパネル表示モード
    private var currentMode: SwitcherMode = .inactive

    /// 現在の表示セッションで自アプリの一時アクティブ化を実施したかどうか
    private var didActivateAppForCurrentSession: Bool = false

    /// 現在の表示セッションでパネルをキーウィンドウにしたかどうか（ドラッグ起動時は false）
    private var didMakeKeyForCurrentSession: Bool = false

    /// 連続リサイズ要求の整数丸め・往復振動検出・上限ガードを管理する安定化器
    private var resizeStabilizer = SwitcherPanelResizeStabilizer()

    /// `setFrame` 実行中に発生する同期レイアウト由来の再入フィードバックを遮断するフラグ
    private var isApplyingFrameUpdate: Bool = false

    /// 非同期コアレッシング中の最新リサイズ要求サイズ
    private var pendingTargetSize: CGSize?

    /// メインランループ次ターンへの非同期リサイズ反映をスケジュール済みかどうか
    private var hasScheduledSizeUpdate: Bool = false

    /// 表示セッション切替時に旧セッションの遅延リサイズ要求を破棄するための世代トークン
    private var resizeSessionToken: Int = 0

    /// テスト検証用：現在の表示セッション中に実際に `setFrame` を適用した回数
    internal private(set) var appliedResizeCountForTesting: Int = 0

    /// テスト検証用：現在のホスティングビューレイヤーに適用されている角丸半径
    internal var hostingCornerRadiusForTesting: CGFloat {
        hostingView.layer?.cornerRadius ?? 0
    }

    /// パネル内にホストしている SwiftUI コンテンツのホスティングビュー
    private let hostingView: NSHostingView<SwitcherContentView>

    /// パネルを初期化する
    /// - Parameter contentView: パネル内にホストする SwiftUI コンテンツビュー
    public init(contentView: SwitcherContentView) {
        let hostingView = NSHostingView(rootView: contentView)
        self.hostingView = hostingView

        super.init(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: SwitcherPanelLayout.minListPanelWidth,
                height: 240
            ),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // フローティング・全スペース参加・フルスクリーン補助を設定する
        self.isFloatingPanel = true
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isReleasedWhenClosed = false
        self.isOpaque = false
        self.backgroundColor = .clear
        // ウィンドウ外側に自然な角丸シャドウを描画するため OS 側のシャドウを有効化する
        self.hasShadow = true
        self.hidesOnDeactivate = false

        // NSHostingView の自動ウィンドウサイズ制約が SwitcherPanel 側の上端固定 setFrame と
        // 競合・押し戻し（リサイズフィードバックループ）を起こさないよう、サイズ制御をパネル側へ一本化する
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        // ホスティングビューのレイヤー自体も角丸でクリップし、四隅の描画漏れを防ぐ
        hostingView.wantsLayer = true
        hostingView.layer?.cornerRadius = SwitcherPanelLayout.standardPanelCornerRadius
        hostingView.layer?.cornerCurve = .continuous
        hostingView.layer?.masksToBounds = true
        self.contentView = hostingView
    }

    /// `sizingOptions = []` の環境でも SwiftUI コンテンツの理想サイズを正確に計測して返す
    /// 通常時は自動ウィンドウサイズ制約との競合を防ぐため `sizingOptions = []` を維持し、
    /// 計測の瞬間のみ `.intrinsicContentSize` を一時有効化して最新状態の理想サイズを取得する
    /// - Returns: 計測された SwiftUI コンテンツのサイズ
    internal func measuredContentSize() -> CGSize {
        let previousOptions = hostingView.sizingOptions
        let wasApplyingFrameUpdate = isApplyingFrameUpdate
        isApplyingFrameUpdate = true
        hostingView.sizingOptions = [.intrinsicContentSize]
        defer {
            hostingView.sizingOptions = previousOptions
            isApplyingFrameUpdate = wasApplyingFrameUpdate
        }

        // 非表示（orderOut）中や @Observable 更新直後の同一 RunLoop ターン内でも
        // 直前の非表示状態のキャッシュ値が返らないよう、rootView 再適用と needsLayout 明示で同期再評価させる
        hostingView.rootView = hostingView.rootView
        hostingView.invalidateIntrinsicContentSize()
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        let intrinsic = hostingView.intrinsicContentSize
        if intrinsic.width > 0 && intrinsic.height > 0 {
            return intrinsic
        }
        return hostingView.fittingSize
    }

    /// 現在の SwiftUI コンテンツ実寸を計測し、指定ディスプレイおよび垂直配置スタイルに合わせてパネルの寸法と位置を同期適用する
    /// - Parameters:
    ///   - targetScreen: 配置先ディスプレイ（未取得時は中央配置へフォールバック）
    ///   - placement: 適用する垂直配置スタイル
    ///   - forceOriginUpdate: サイズ差分がない場合でも配置座標を必ず再適用する場合は true
    /// - Returns: パネルのサイズまたは座標を実際に更新した場合は true
    @discardableResult
    private func applyMeasuredLayout(
        in targetScreen: NSScreen?,
        placement: SwitcherPanelVerticalPlacement,
        forceOriginUpdate: Bool
    ) -> Bool {
        let measuredSize = measuredContentSize()
        guard measuredSize.width > 0 && measuredSize.height > 0 else {
            return false
        }

        let normalized = SwitcherPanelResizeStabilizer.normalizedSize(from: measuredSize)
        let targetOrigin: NSPoint?
        if let screenFrame = targetScreen?.visibleFrame {
            let origin = SwitcherPanelLayout.panelOrigin(
                panelSize: normalized,
                in: screenFrame,
                placement: placement
            )
            targetOrigin = NSPoint(x: origin.x.rounded(), y: origin.y.rounded())
        } else {
            targetOrigin = nil
        }

        let needsSizeUpdate = abs(frame.size.width - normalized.width) >= SwitcherPanelResizeStabilizer.minimumDeltaThreshold
            || abs(frame.size.height - normalized.height) >= SwitcherPanelResizeStabilizer.minimumDeltaThreshold
        let needsOriginUpdate: Bool
        if let targetOrigin {
            needsOriginUpdate = abs(frame.origin.x - targetOrigin.x) >= SwitcherPanelResizeStabilizer.minimumDeltaThreshold
                || abs(frame.origin.y - targetOrigin.y) >= SwitcherPanelResizeStabilizer.minimumDeltaThreshold
        } else {
            needsOriginUpdate = forceOriginUpdate
        }

        guard needsSizeUpdate || needsOriginUpdate || forceOriginUpdate else {
            anchoredTopY = frame.maxY.rounded()
            anchoredBottomY = frame.minY.rounded()
            anchoredCenterY = frame.midY.rounded()
            anchoredCenterX = frame.midX.rounded()
            anchoredLeftX = frame.minX.rounded()
            anchoredRightX = frame.maxX.rounded()
            return false
        }

        // 表示準備時のサイズ・座標適用中に発生する同期レイアウト再入を遮断する
        isApplyingFrameUpdate = true
        defer { isApplyingFrameUpdate = false }

        if let targetOrigin {
            setFrame(NSRect(origin: targetOrigin, size: normalized), display: isVisible)
        } else {
            setContentSize(normalized)
            center()
        }
        anchoredTopY = frame.maxY.rounded()
        anchoredBottomY = frame.minY.rounded()
        anchoredCenterY = frame.midY.rounded()
        anchoredCenterX = frame.midX.rounded()
        anchoredLeftX = frame.minX.rounded()
        anchoredRightX = frame.maxX.rounded()
        return true
    }

    /// コンテンツ構成（検索結果・グルーピング・言語等）の変化開始を通知し、リサイズ安定化サイクルをリセットする
    public func beginContentResizeCycle() {
        resizeStabilizer.resetCycle()
    }

    /// 表示中に上端位置を固定したまま指定高さへ下方向リサイズする（リスト型互換）
    /// - Parameter height: 新しいコンテンツ高さ
    public func updateAnchoredHeight(to height: CGFloat) {
        updateAnchoredSize(to: CGSize(width: frame.width, height: height))
    }

    /// 表示中に上端位置および水平中心を維持したまま指定サイズへリサイズをスケジュールする
    /// SwiftUI の RunLoop Observer 内からの同期 `setFrame` による無限レイアウト循環を防ぐため、
    /// 再入を遮断しつつ最新サイズのみを次ターンへ非同期コアレッシング実行する
    /// - Parameter size: 新しいコンテンツサイズ
    public func updateAnchoredSize(to size: CGSize) {
        guard isVisible, currentMode != .inactive, anchoredTopY != nil else {
            return
        }
        // `setFrame` 内部の同期レイアウトから戻ってきたサイズ通知はフィードバックループ原因のため無視する
        guard !isApplyingFrameUpdate else {
            return
        }

        pendingTargetSize = size
        guard !hasScheduledSizeUpdate else {
            return
        }
        hasScheduledSizeUpdate = true
        let expectedToken = resizeSessionToken
        // 現在の RunLoop Observer（SwiftUI UpdateGroup）を抜けた後の次ターンで 1 回だけ適用する
        // `.common` モードでスケジュールし、イベント追跡中や RunLoop 駆動テスト環境でも確実に反映する
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                self?.flushPendingAnchoredSizeUpdate(expectedToken: expectedToken)
            }
        }
    }

    /// コアレッシング済みの最新リサイズ要求を取り出してパネルフレームへ反映する
    /// - Parameter expectedToken: スケジュール時点の表示セッショントークン
    private func flushPendingAnchoredSizeUpdate(expectedToken: Int) {
        hasScheduledSizeUpdate = false
        guard expectedToken == resizeSessionToken,
              let requestedSize = pendingTargetSize else {
            return
        }
        pendingTargetSize = nil
        applyAnchoredSizeIfNeeded(requestedSize)
    }

    /// 安定化器で正規化・振動検出を通過したサイズのみを上端固定で `NSWindow.setFrame` へ適用する
    /// - Parameter size: 適用候補のコンテンツサイズ
    private func applyAnchoredSizeIfNeeded(_ size: CGSize) {
        guard isVisible, currentMode != .inactive, let anchoredTopY, !isApplyingFrameUpdate else {
            return
        }
        guard let targetSize = resizeStabilizer.resolveTargetSize(
            requestedSize: size,
            currentFrameSize: frame.size
        ) else {
            return
        }

        // 非 Retina 環境（backingScale = 1.0）でも端数ズレが起きないよう整数ポイント座標で適用する
        let newOriginY: CGFloat
        if currentPlacement.isVerticallyCenteredOnResize, let anchoredCenterY {
            // 縦中央配置スタイルではリサイズ時も画面縦中央を維持し、有効領域内へ安全にクランプする
            let idealOriginY = (anchoredCenterY - (targetSize.height / 2.0)).rounded()
            if let visibleFrame = currentTargetVisibleFrame {
                if targetSize.height >= visibleFrame.height {
                    newOriginY = (visibleFrame.maxY - targetSize.height).rounded()
                } else {
                    let maxOriginY = visibleFrame.maxY - targetSize.height
                    newOriginY = min(max(idealOriginY, visibleFrame.minY), maxOriginY).rounded()
                }
            } else {
                newOriginY = idealOriginY
            }
        } else if currentPlacement.isBottomAnchoredOnResize, let anchoredBottomY {
            // 画面下端配置スタイルではリサイズ時も下端アンカー位置を維持し、有効領域内へ安全にクランプする
            let idealOriginY = anchoredBottomY.rounded()
            if let visibleFrame = currentTargetVisibleFrame {
                if targetSize.height >= visibleFrame.height {
                    newOriginY = visibleFrame.minY.rounded()
                } else {
                    let maxOriginY = visibleFrame.maxY - targetSize.height
                    newOriginY = min(max(idealOriginY, visibleFrame.minY), maxOriginY).rounded()
                }
            } else {
                newOriginY = idealOriginY
            }
        } else {
            let idealOriginY = (anchoredTopY - targetSize.height).rounded()
            if let visibleFrame = currentTargetVisibleFrame {
                if targetSize.height >= visibleFrame.height {
                    newOriginY = (visibleFrame.maxY - targetSize.height).rounded()
                } else {
                    let maxOriginY = visibleFrame.maxY - targetSize.height
                    newOriginY = min(max(idealOriginY, visibleFrame.minY), maxOriginY).rounded()
                }
            } else {
                newOriginY = idealOriginY
            }
        }
        let newOriginX: CGFloat
        if currentPlacement.isLeftAnchored, let anchoredLeftX {
            // ステージマネージャ型左配置ではリサイズ時も左端アンカー位置を維持する
            newOriginX = anchoredLeftX.rounded()
        } else if currentPlacement.isRightAnchored, let anchoredRightX {
            // ステージマネージャ型右配置ではリサイズ時も右端アンカー位置を維持する
            let idealOriginX = (anchoredRightX - targetSize.width).rounded()
            if let visibleFrame = currentTargetVisibleFrame {
                if targetSize.width >= visibleFrame.width {
                    newOriginX = visibleFrame.minX.rounded()
                } else {
                    let maxOriginX = visibleFrame.maxX - targetSize.width
                    newOriginX = min(max(idealOriginX, visibleFrame.minX), maxOriginX).rounded()
                }
            } else {
                newOriginX = idealOriginX
            }
        } else {
            let centerX = anchoredCenterX ?? frame.midX
            let idealOriginX = (centerX - (targetSize.width / 2.0)).rounded()
            if let visibleFrame = currentTargetVisibleFrame {
                if targetSize.width >= visibleFrame.width {
                    newOriginX = visibleFrame.minX.rounded()
                } else {
                    let maxOriginX = visibleFrame.maxX - targetSize.width
                    newOriginX = min(max(idealOriginX, visibleFrame.minX), maxOriginX).rounded()
                }
            } else {
                newOriginX = idealOriginX
            }
        }
        isApplyingFrameUpdate = true
        defer { isApplyingFrameUpdate = false }
        setFrame(
            NSRect(x: newOriginX, y: newOriginY, width: targetSize.width, height: targetSize.height),
            display: true
        )
        appliedResizeCountForTesting += 1
        // リサイズ後の角丸形状に合わせて OS 側のウィンドウシャドウを再計算する
        if hasShadow {
            invalidateShadow()
        }
    }

    /// パネル内のクリックやテキスト入力のためにキーウィンドウになれることを許可する
    public override var canBecomeKey: Bool { true }

    /// メインウィンドウにはならないように制限する
    public override var canBecomeMain: Bool { false }

    /// パネルがキーウィンドウでなくなった際（外部クリック等）にキャンセル処理を実行する
    public override func resignKey() {
        super.resignKey()
        if isVisible {
            onResignActive?()
        }
    }

    /// 指定モードおよび垂直配置スタイルに応じて現在アクティブなディスプレイへパネルを配置して前面表示する
    /// - Parameters:
    ///   - mode: 表示するスイッチャーモード（.normal または .launcher）
    ///   - activateApp: 表示時に自アプリを一時アクティブ化するか（nil 時は .launcher のみ true）
    ///   - makeKeyWindow: 表示時にパネルをキーウィンドウにするか（ドラッグセッション維持のため非フォーカス表示にする場合は false）
    ///   - verticalPlacement: パネルの垂直配置スタイル（既定値はディスプレイ上部寄りの上端固定 `.upperAnchored`）
    ///   - cornerRadius: パネル外枠およびホスティングレイヤーへ適用する連続角丸半径（ポイント、既定値は標準 `14pt`）
    public func show(
        mode: SwitcherMode,
        activateApp: Bool? = nil,
        makeKeyWindow: Bool = true,
        verticalPlacement: SwitcherPanelVerticalPlacement = .upperAnchored,
        cornerRadius: CGFloat = SwitcherPanelLayout.standardPanelCornerRadius
    ) {
        currentMode = mode
        currentPlacement = verticalPlacement
        applyPanelChromeStyle(for: verticalPlacement, cornerRadius: cornerRadius)
        resizeSessionToken &+= 1
        pendingTargetSize = nil
        hasScheduledSizeUpdate = false
        resizeStabilizer.resetCycle()
        appliedResizeCountForTesting = 0
        let shouldActivate = activateApp ?? (mode == .launcher)
        didActivateAppForCurrentSession = shouldActivate
        didMakeKeyForCurrentSession = makeKeyWindow
        if shouldActivate {
            // キャンセル時に元アプリへフォーカスを戻せるよう直前アプリを記録する
            let frontmost = NSWorkspace.shared.frontmostApplication
            if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
                previousFrontmostApp = frontmost
            } else {
                previousFrontmostApp = nil
            }
        } else {
            previousFrontmostApp = nil
        }

        // マウスカーソルが存在するディスプレイ（見つからない場合はメインディスプレイ）を特定し、
        // コンテンツの列数・最大高さ計算に必要な利用可能サイズを先に反映する
        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let visibleFrame = targetScreen?.visibleFrame {
            currentTargetVisibleFrame = visibleFrame
            onPrepareScreenSize?(visibleFrame.size)
        } else {
            currentTargetVisibleFrame = nil
        }

        if !applyMeasuredLayout(in: targetScreen, placement: verticalPlacement, forceOriginUpdate: true) {
            if let screenFrame = targetScreen?.visibleFrame {
                let origin = SwitcherPanelLayout.panelOrigin(
                    panelSize: frame.size,
                    in: screenFrame,
                    placement: verticalPlacement
                )
                setFrameOrigin(NSPoint(x: origin.x.rounded(), y: origin.y.rounded()))
            } else {
                center()
            }
            // 表示中のウィンドウクローズ等で高さ・幅が変わった際に各アンカー位置を維持するためアンカー座標を記録する
            anchoredTopY = frame.maxY.rounded()
            anchoredBottomY = frame.minY.rounded()
            anchoredCenterY = frame.midY.rounded()
            anchoredCenterX = frame.midX.rounded()
            anchoredLeftX = frame.minX.rounded()
            anchoredRightX = frame.maxX.rounded()
        }

        if shouldActivate {
            // 日本語 IME 変換やセキュア入力解除のため一時的に自アプリをアクティブ化する
            NSApplication.shared.activate()
        }

        orderFrontRegardless()
        if makeKeyWindow {
            makeKey()
        }

        // macOS 15 等で非表示（orderOut）中の NSHostingView が表示復帰後に初めて ViewGraph を確定させる場合に備え、
        // 同一同期ターン内で実寸と配置を再検証し、差分があれば即座にフレーム補正と保留要求の破棄を行う
        if applyMeasuredLayout(in: targetScreen, placement: verticalPlacement, forceOriginUpdate: false) {
            resizeSessionToken &+= 1
            pendingTargetSize = nil
            hasScheduledSizeUpdate = false
            resizeStabilizer.resetCycle()
        }

        // 表示時のコンテンツサイズに合わせて OS 側のウィンドウシャドウを再計算する
        if hasShadow {
            invalidateShadow()
        }
    }

    /// 配置スタイルと角丸半径に応じてパネル外枠のシャドウおよび角丸クリッピングを切り替える
    /// ステージマネージャ型（背景透過）では外枠シャドウとクリップを外し、各カード独自の 3D 影・アイコン重ねを自然に描画する
    /// - Parameters:
    ///   - placement: 適用するパネル配置スタイル
    ///   - cornerRadius: 適用する外枠連続角丸半径（ポイント）
    private func applyPanelChromeStyle(
        for placement: SwitcherPanelVerticalPlacement,
        cornerRadius: CGFloat
    ) {
        if placement.isStageManagerEdgeAnchored || cornerRadius <= 0 {
            hasShadow = false
            hostingView.layer?.cornerRadius = 0
            hostingView.layer?.masksToBounds = false
        } else {
            hasShadow = true
            hostingView.layer?.cornerRadius = cornerRadius
            hostingView.layer?.cornerCurve = .continuous
            hostingView.layer?.masksToBounds = true
        }
    }

    /// 通常スイッチャー用の従来互換メソッド（画面中央表示）
    public func showCentered() {
        show(mode: .normal, verticalPlacement: .centered)
    }

    /// 表示中に上端位置を固定したままコンテンツ高さの変化に応じて下方向へリサイズする
    public func updateAnchoredHeightIfNeeded() {
        guard isVisible, currentMode != .inactive, anchoredTopY != nil, !isApplyingFrameUpdate else {
            return
        }

        let measuredSize = measuredContentSize()
        let targetWidth = measuredSize.width > 0 ? measuredSize.width : frame.width
        let targetHeight = measuredSize.height > 0 ? measuredSize.height : frame.height
        updateAnchoredSize(to: CGSize(width: targetWidth, height: targetHeight))
    }

    /// パネルを非表示にし、必要であれば直前アプリへフォーカスを戻す
    /// - Parameter restorePreviousApp: キャンセル時などに直前アプリを再アクティブ化する場合は true
    public func hidePanel(restorePreviousApp: Bool = false) {
        let appToRestore = restorePreviousApp ? previousFrontmostApp : nil
        resizeSessionToken &+= 1
        pendingTargetSize = nil
        hasScheduledSizeUpdate = false
        resizeStabilizer.resetCycle()
        anchoredTopY = nil
        anchoredBottomY = nil
        anchoredCenterY = nil
        anchoredCenterX = nil
        anchoredLeftX = nil
        anchoredRightX = nil
        currentTargetVisibleFrame = nil
        currentPlacement = .upperAnchored
        previousFrontmostApp = nil
        didActivateAppForCurrentSession = false
        didMakeKeyForCurrentSession = false
        currentMode = .inactive

        orderOut(nil)
        appToRestore?.activate()
    }

    /// ウィンドウクローズ時の自動 Space 移動等で一時的に失われたパネルの前面表示・フォーカスを復元する
    /// - Parameter mode: 復元対象の現在モード
    public func restoreFocusIfNeeded(mode: SwitcherMode) {
        guard isVisible, currentMode == mode, mode != .inactive else { return }
        if mode == .launcher || didActivateAppForCurrentSession {
            // アクティブ表示セッション中はキーボード入力を受け付けるためアプリ自体も最前面へ戻す
            NSApplication.shared.activate()
        }
        orderFrontRegardless()
        if didMakeKeyForCurrentSession {
            makeKey()
        }
    }

    /// ステージマネージャ型のライブ前面表示直後に、自アプリをアクティブ化せずパネルのみ前面・キー状態へ戻す
    /// 他アプリを最前面に保ったまま、パネル外クリック時の `resignKey()` キャンセル検知を継続させるために使用する
    public func restoreKeyStatusWithoutActivatingApp() {
        guard isVisible, currentMode != .inactive else { return }
        let expectedToken = resizeSessionToken
        let expectedMode = currentMode
        orderFrontRegardless()
        if didMakeKeyForCurrentSession {
            makeKey()
        }
        // 他アプリの非同期 activate() 完了直後にもキー状態を確実に回復するため次ターンで 1 回だけ再適用する
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.isVisible,
                  self.currentMode == expectedMode,
                  self.resizeSessionToken == expectedToken else {
                return
            }
            self.orderFrontRegardless()
            if self.didMakeKeyForCurrentSession {
                self.makeKey()
            }
        }
    }
}
