import SwiftUI

/// メニューバーの「表示形式」セクション配下に並べる機能別サブメニュー入り口の種別
public enum MenuBarDisplaySubmenuKind: Equatable, Sendable, CaseIterable {
    /// 通常スイッチャー用の表示設定サブメニュー入り口
    case normalSwitcher
    /// 検索ランチャー用の表示設定サブメニュー入り口
    case searchLauncher
}

/// メニューバーの「表示形式」セクション内に配置する各サブメニュー入り口の構成情報
public struct MenuBarDisplaySubmenuDescriptor: Equatable, Sendable {
    /// サブメニューが担当する機能の種別
    public let kind: MenuBarDisplaySubmenuKind

    /// サブメニューのタイトル文言
    public let title: String

    /// サブメニュー内に並べる表示形式選択肢のタイトル一覧
    public let displayStyleTitles: [String]

    /// サブメニュー内に配置するアプリグルーピングトグルの文言
    public let groupByAppTitle: String

    /// サブメニュー内に配置する「現在の操作スペースのみ表示」トグルの文言
    public let currentSpaceOnlyTitle: String

    /// サブメニュー内に表示するステージマネージャ配置位置メニューのタイトル文言
    public let stageManagerPositionTitle: String

    /// サブメニュー内に並べるステージマネージャ配置位置の選択肢タイトル一覧
    public let stageManagerPositionTitles: [String]

    /// サブメニュー構成情報を初期化する
    /// - Parameters:
    ///   - kind: サブメニューが担当する機能の種別
    ///   - title: サブメニューのタイトル文言
    ///   - displayStyleTitles: 表示形式選択肢のタイトル一覧
    ///   - groupByAppTitle: アプリグルーピングトグルの文言
    ///   - currentSpaceOnlyTitle: 「現在の操作スペースのみ表示」トグルの文言
    ///   - stageManagerPositionTitle: ステージマネージャ配置位置メニューのタイトル文言
    ///   - stageManagerPositionTitles: ステージマネージャ配置位置の選択肢タイトル一覧
    public init(
        kind: MenuBarDisplaySubmenuKind,
        title: String,
        displayStyleTitles: [String],
        groupByAppTitle: String,
        currentSpaceOnlyTitle: String = "",
        stageManagerPositionTitle: String = "",
        stageManagerPositionTitles: [String] = []
    ) {
        self.kind = kind
        self.title = title
        self.displayStyleTitles = displayStyleTitles
        self.groupByAppTitle = groupByAppTitle
        self.currentSpaceOnlyTitle = currentSpaceOnlyTitle
        self.stageManagerPositionTitle = stageManagerPositionTitle
        self.stageManagerPositionTitles = stageManagerPositionTitles
    }
}

/// メニューバー常駐アイコンから開くメニュー本体を構築するビュー
public struct MenuBarContentView: View {
    /// アプリ全体の状態・設定操作を統括するコーディネーター
    private let coordinator: AppCoordinator

    /// メニューバーコンテンツビューを初期化する
    /// - Parameter coordinator: アプリ全体の状態・設定操作を統括するコーディネーター
    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    /// 指定言語における「表示形式」セクション配下のサブメニュー入り口構成一覧を返す
    /// - Parameter language: 解決済みの表示言語
    /// - Returns: 通常スイッチャー・検索ランチャーの順に並んだ独立サブメニュー構成一覧
    nonisolated public static func displaySubmenuDescriptors(
        in language: ResolvedAppLanguage
    ) -> [MenuBarDisplaySubmenuDescriptor] {
        let strings = AppStrings(language: language)
        let positionTitles = StageManagerPosition.allCases.map { $0.displayName(in: language) }
        return [
            MenuBarDisplaySubmenuDescriptor(
                kind: .normalSwitcher,
                title: strings.menuBarNormalSwitcher,
                displayStyleTitles: SwitcherDisplayStyle.allCases.map { $0.displayName(in: language) },
                groupByAppTitle: strings.groupByAppToggle,
                currentSpaceOnlyTitle: strings.currentSpaceOnlyToggle,
                stageManagerPositionTitle: strings.stageManagerPositionLabel,
                stageManagerPositionTitles: positionTitles
            ),
            MenuBarDisplaySubmenuDescriptor(
                kind: .searchLauncher,
                title: strings.menuBarSearchLauncher,
                displayStyleTitles: LauncherDisplayStyle.allCases.map { $0.displayName(in: language) },
                groupByAppTitle: strings.groupByAppToggle,
                currentSpaceOnlyTitle: strings.currentSpaceOnlyToggle,
                stageManagerPositionTitle: strings.stageManagerPositionLabel,
                stageManagerPositionTitles: positionTitles
            )
        ]
    }

    /// メニューバーと設定画面で共有される通常スイッチャー表示形式の双方向バインディング
    internal var normalDisplayStyleBinding: Binding<SwitcherDisplayStyle> {
        Binding(
            get: { coordinator.normalDisplayStyle },
            set: { coordinator.updateNormalDisplayStyle($0) }
        )
    }

    /// メニューバーと設定画面で共有される検索ランチャー表示形式の双方向バインディング
    internal var launcherDisplayStyleBinding: Binding<LauncherDisplayStyle> {
        Binding(
            get: { coordinator.launcherDisplayStyle },
            set: { coordinator.updateLauncherDisplayStyle($0) }
        )
    }

    /// メニューバーと設定画面で共有される通常スイッチャーのアプリグルーピング設定の双方向バインディング
    internal var normalGroupingBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isNormalSwitcherGroupedByApp },
            set: { coordinator.updateNormalSwitcherGrouping($0) }
        )
    }

    /// メニューバーと設定画面で共有される検索ランチャーのアプリグルーピング設定の双方向バインディング
    internal var launcherGroupingBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isLauncherGroupedByApp },
            set: { coordinator.updateLauncherGrouping($0) }
        )
    }

    /// メニューバーと設定画面で共有される通常スイッチャーの「現在の操作スペースのみ表示」設定の双方向バインディング
    internal var normalCurrentSpaceOnlyBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isNormalSwitcherCurrentSpaceOnly },
            set: { coordinator.updateNormalSwitcherCurrentSpaceOnly($0) }
        )
    }

    /// メニューバーと設定画面で共有される検索ランチャーの「現在の操作スペースのみ表示」設定の双方向バインディング
    internal var launcherCurrentSpaceOnlyBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isLauncherCurrentSpaceOnly },
            set: { coordinator.updateLauncherCurrentSpaceOnly($0) }
        )
    }

    /// メニューバーと設定画面で共有される通常スイッチャーのステージマネージャ表示位置の双方向バインディング
    internal var normalStageManagerPositionBinding: Binding<StageManagerPosition> {
        Binding(
            get: { coordinator.normalStageManagerPosition },
            set: { coordinator.updateNormalStageManagerPosition($0) }
        )
    }

    /// メニューバーと設定画面で共有される検索ランチャーのステージマネージャ表示位置の双方向バインディング
    internal var launcherStageManagerPositionBinding: Binding<StageManagerPosition> {
        Binding(
            get: { coordinator.launcherStageManagerPosition },
            set: { coordinator.updateLauncherStageManagerPosition($0) }
        )
    }

    /// 通常スイッチャーサブメニュー内でステージマネージャ表示位置メニューを表示すべきかどうか
    internal var showsNormalStageManagerPositionMenu: Bool {
        coordinator.normalDisplayStyle == .stageManager
    }

    /// 検索ランチャーサブメニュー内でステージマネージャ表示位置メニューを表示すべきかどうか
    internal var showsLauncherStageManagerPositionMenu: Bool {
        coordinator.launcherDisplayStyle == .stageManager
    }

    /// メニューバーのトップレベル項目および各機能別サブメニューを構築する
    public var body: some View {
        let language = coordinator.resolvedLanguage
        let strings = coordinator.strings

        if coordinator.permissionStatus == .denied {
            Button(strings.menuBarAccessibilityRequired) {
                coordinator.openPermissionGuide()
            }

            Divider()
        }

        // 通常スイッチャーと検索ランチャーの区切りを明確にするため、機能ごとに独立したサブメニュー入り口を設ける
        Section(strings.menuBarDisplayStyle) {
            normalSwitcherMenu(language: language, strings: strings)
            searchLauncherMenu(language: language, strings: strings)
        }

        Divider()

        Button(strings.menuBarOpenSettings) {
            coordinator.openSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button(coordinator.appIdentity.quitMenuTitle(in: language)) {
            coordinator.quit()
        }
        .keyboardShortcut("q")
    }

    /// 通常スイッチャーの表示形式およびグルーピング設定サブメニューを構築する
    /// - Parameters:
    ///   - language: 現在の解決済み表示言語
    ///   - strings: 現在言語のローカライズ文言テーブル
    /// - Returns: 通常スイッチャー用サブメニュービュー
    @ViewBuilder
    private func normalSwitcherMenu(
        language: ResolvedAppLanguage,
        strings: AppStrings
    ) -> some View {
        Menu(strings.menuBarNormalSwitcher) {
            Picker(strings.menuBarDisplayStyle, selection: normalDisplayStyleBinding) {
                ForEach(SwitcherDisplayStyle.allCases, id: \.self) { style in
                    Text(style.displayName(in: language)).tag(style)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            if showsNormalStageManagerPositionMenu {
                Divider()

                Menu(strings.stageManagerPositionLabel) {
                    Picker(strings.stageManagerPositionLabel, selection: normalStageManagerPositionBinding) {
                        ForEach(StageManagerPosition.allCases, id: \.self) { position in
                            Text(position.displayName(in: language)).tag(position)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }

            Divider()

            Toggle(strings.groupByAppToggle, isOn: normalGroupingBinding)
            Toggle(strings.currentSpaceOnlyToggle, isOn: normalCurrentSpaceOnlyBinding)
        }
    }

    /// 検索ランチャーの表示形式およびグルーピング設定サブメニューを構築する
    /// - Parameters:
    ///   - language: 現在の解決済み表示言語
    ///   - strings: 現在言語のローカライズ文言テーブル
    /// - Returns: 検索ランチャー用サブメニュービュー
    @ViewBuilder
    private func searchLauncherMenu(
        language: ResolvedAppLanguage,
        strings: AppStrings
    ) -> some View {
        Menu(strings.menuBarSearchLauncher) {
            Picker(strings.menuBarDisplayStyle, selection: launcherDisplayStyleBinding) {
                ForEach(LauncherDisplayStyle.allCases, id: \.self) { style in
                    Text(style.displayName(in: language)).tag(style)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            if showsLauncherStageManagerPositionMenu {
                Divider()

                Menu(strings.stageManagerPositionLabel) {
                    Picker(strings.stageManagerPositionLabel, selection: launcherStageManagerPositionBinding) {
                        ForEach(StageManagerPosition.allCases, id: \.self) { position in
                            Text(position.displayName(in: language)).tag(position)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }

            Divider()

            Toggle(strings.groupByAppToggle, isOn: launcherGroupingBinding)
            Toggle(strings.currentSpaceOnlyToggle, isOn: launcherCurrentSpaceOnlyBinding)
        }
    }
}
