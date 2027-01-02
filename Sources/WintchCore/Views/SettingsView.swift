import AppKit
import SwiftUI

/// 左サイドバー付きの 5 メニュー構成（一般・スイッチャー・ランチャー・キャプチャ・システム）を提供する設定画面
public struct SettingsView: View {
    /// 設定ウィンドウの初期横幅（AppCoordinator と共通参照）
    public static let preferredWidth: CGFloat = 680

    /// 設定ウィンドウの初期高さ（AppCoordinator と共通参照）
    public static let preferredHeight: CGFloat = 500

    /// 設定ウィンドウの最小横幅（レイアウト崩れ・見切れ防止の下限）
    public static let minimumWidth: CGFloat = 640

    /// 設定ウィンドウの最小高さ（レイアウト崩れ・見切れ防止の下限）
    public static let minimumHeight: CGFloat = 460

    /// 左サイドバーの折りたたみ不可な固定横幅
    public static let sidebarWidth: CGFloat = 170

    /// 設定画面の状態管理 ViewModel
    private let viewModel: SettingsViewModel

    /// 表示対象のアプリ識別情報（開発版・配布版名称の切り替え用）
    private let appIdentity: AppIdentity

    /// 表示対象のアプリバージョン情報
    private let versionInfo: AppVersionInfo

    /// 設定ビューを初期化する
    /// - Parameters:
    ///   - viewModel: 設定 ViewModel
    ///   - appIdentity: 表示するアプリ識別情報（既定値はメインバンドルから取得）
    ///   - versionInfo: 表示するバージョン情報（既定値はメインバンドルから取得）
    public init(
        viewModel: SettingsViewModel,
        appIdentity: AppIdentity = .current,
        versionInfo: AppVersionInfo = .current
    ) {
        self.viewModel = viewModel
        self.appIdentity = appIdentity
        self.versionInfo = versionInfo
    }

    /// 右ペイン上部の統合タイトルバーに表示する現在選択中メニューのローカライズ名
    public var currentTabTitle: String {
        viewModel.selectedTab.title(in: viewModel.resolvedLanguage)
    }

    /// ビューの本体構築（OS 標準の分割ビュー構成・常時表示固定幅サイドバー）
    public var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            SettingsSidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(Self.sidebarWidth)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            SettingsDetailView(
                viewModel: viewModel,
                appIdentity: appIdentity,
                versionInfo: versionInfo
            )
            .navigationTitle(currentTabTitle)
        }
        .frame(
            minWidth: Self.minimumWidth,
            idealWidth: Self.preferredWidth,
            minHeight: Self.minimumHeight,
            idealHeight: Self.preferredHeight
        )
    }
}

/// 設定画面の左ペインに配置する OS 標準サイドバーメニュービュー
public struct SettingsSidebarView: View {
    /// 設定画面の状態管理 ViewModel
    private let viewModel: SettingsViewModel

    /// サイドバービューを初期化する
    /// - Parameter viewModel: 設定 ViewModel
    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
    }

    /// サイドバーの選択メニュー用の双方向バインディング
    private var selectedTabBinding: Binding<SettingsTab> {
        Binding(
            get: { viewModel.selectedTab },
            set: { viewModel.selectTab($0) }
        )
    }

    /// 左ペインの 5 メニューリストを構築する
    public var body: some View {
        List(SettingsTab.allCases, selection: selectedTabBinding) { tab in
            Label(tab.title(in: viewModel.resolvedLanguage), systemImage: tab.systemImage)
                .tag(tab)
        }
        .listStyle(.sidebar)
        .scrollDisabled(true)
    }
}

/// 設定画面の右ペインに選択中カテゴリの設定フォームを表示するビュー
public struct SettingsDetailView: View {
    /// 設定画面の状態管理 ViewModel
    private let viewModel: SettingsViewModel

    /// 表示対象のアプリ識別情報（開発版・配布版名称の切り替え用）
    private let appIdentity: AppIdentity

    /// 表示対象のアプリバージョン情報
    private let versionInfo: AppVersionInfo

    /// 右ペイン設定フォームビューを初期化する
    /// - Parameters:
    ///   - viewModel: 設定 ViewModel
    ///   - appIdentity: 表示するアプリ識別情報（既定値はメインバンドルから取得）
    ///   - versionInfo: 表示するバージョン情報（既定値はメインバンドルから取得）
    public init(
        viewModel: SettingsViewModel,
        appIdentity: AppIdentity = .current,
        versionInfo: AppVersionInfo = .current
    ) {
        self.viewModel = viewModel
        self.appIdentity = appIdentity
        self.versionInfo = versionInfo
    }

    /// ログイン時自動起動用の双方向バインディング
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isLaunchAtLoginEnabled },
            set: { viewModel.setLaunchAtLogin($0) }
        )
    }

    /// バージョンアップ自動チェック用の双方向バインディング
    private var autoCheckForUpdatesBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isAutoCheckForUpdatesEnabled },
            set: { viewModel.setAutoCheckForUpdates($0) }
        )
    }

    /// 通常スイッチャー表示形式用の双方向バインディング
    private var normalDisplayStyleBinding: Binding<SwitcherDisplayStyle> {
        Binding(
            get: { viewModel.normalDisplayStyle },
            set: { viewModel.updateNormalDisplayStyle($0) }
        )
    }

    /// 検索ランチャー表示形式用の双方向バインディング
    private var launcherDisplayStyleBinding: Binding<LauncherDisplayStyle> {
        Binding(
            get: { viewModel.launcherDisplayStyle },
            set: { viewModel.updateLauncherDisplayStyle($0) }
        )
    }

    /// 通常スイッチャーのステージマネージャ表示位置用の双方向バインディング
    private var normalStageManagerPositionBinding: Binding<StageManagerPosition> {
        Binding(
            get: { viewModel.normalStageManagerPosition },
            set: { viewModel.updateNormalStageManagerPosition($0) }
        )
    }

    /// 検索ランチャーのステージマネージャ表示位置用の双方向バインディング
    private var launcherStageManagerPositionBinding: Binding<StageManagerPosition> {
        Binding(
            get: { viewModel.launcherStageManagerPosition },
            set: { viewModel.updateLauncherStageManagerPosition($0) }
        )
    }

    /// 通常スイッチャーのアプリグルーピング用の双方向バインディング
    private var normalGroupingBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isNormalSwitcherGroupedByApp },
            set: { viewModel.updateNormalSwitcherGrouping($0) }
        )
    }

    /// ファイルドラッグ中の Tab キー単独起動用の双方向バインディング
    private var dragTabSwitcherEnabledBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isDragTabSwitcherEnabled },
            set: { viewModel.updateDragTabSwitcherEnabled($0) }
        )
    }

    /// 検索ランチャーのアプリグルーピング用の双方向バインディング
    private var launcherGroupingBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isLauncherGroupedByApp },
            set: { viewModel.updateLauncherGrouping($0) }
        )
    }

    /// 通常スイッチャーの「現在の操作スペースのみ表示」用の双方向バインディング
    private var normalCurrentSpaceOnlyBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isNormalSwitcherCurrentSpaceOnly },
            set: { viewModel.updateNormalSwitcherCurrentSpaceOnly($0) }
        )
    }

    /// 検索ランチャーの「現在の操作スペースのみ表示」用の双方向バインディング
    private var launcherCurrentSpaceOnlyBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isLauncherCurrentSpaceOnly },
            set: { viewModel.updateLauncherCurrentSpaceOnly($0) }
        )
    }

    /// アプリ表示言語設定用の双方向バインディング
    private var appLanguageBinding: Binding<AppLanguage> {
        Binding(
            get: { viewModel.appLanguage },
            set: { viewModel.updateAppLanguage($0) }
        )
    }

    /// ウィンドウタイトル省略位置設定用の双方向バインディング
    private var windowTitleTruncationModeBinding: Binding<WindowTitleTruncationMode> {
        Binding(
            get: { viewModel.windowTitleTruncationMode },
            set: { viewModel.updateWindowTitleTruncationMode($0) }
        )
    }

    /// 通知バッジ表示設定用の双方向バインディング
    private var showNotificationBadgesBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isShowNotificationBadgesEnabled },
            set: { viewModel.updateShowNotificationBadges($0) }
        )
    }

    /// キャプチャ除外ルール入力欄のアプリ名パターン用双方向バインディング
    private var draftCaptureExclusionAppNameBinding: Binding<String> {
        Binding(
            get: { viewModel.draftCaptureExclusionAppNamePattern },
            set: { viewModel.updateDraftCaptureExclusionAppNamePattern($0) }
        )
    }

    /// キャプチャ除外ルール入力欄のウィンドウ名パターン用双方向バインディング
    private var draftCaptureExclusionWindowTitleBinding: Binding<String> {
        Binding(
            get: { viewModel.draftCaptureExclusionWindowTitlePattern },
            set: { viewModel.updateDraftCaptureExclusionWindowTitlePattern($0) }
        )
    }

    /// 現在の解決済み言語に対応するローカライズ文言テーブル
    private var strings: AppStrings {
        viewModel.strings
    }

    /// 右ペインに表示する選択中カテゴリの設定フォーム
    public var body: some View {
        Form {
            switch viewModel.selectedTab {
            case .general:
                generalSection
            case .switcher:
                switcherSection
            case .launcher:
                launcherSection
            case .capture:
                captureSection
            case .system:
                systemPermissionsSection
                appInfoSection
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            viewModel.refreshStatus()
        }
        .onDisappear {
            viewModel.cancelAllRecordings()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            viewModel.cancelAllRecordings()
        }
    }

    /// 「一般」メニューの設定セクション（右ペイン上部タイトル「一般」との重複を避けるため見出しは省略）
    private var generalSection: some View {
        Section {
            Toggle(strings.settingsLaunchAtLogin, isOn: launchAtLoginBinding)

            if let errorMessage = viewModel.launchAtLoginError {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.settingsAutoCheckForUpdates, isOn: autoCheckForUpdatesBinding)

                Text(strings.settingsAutoCheckForUpdatesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(strings.settingsLanguageLabel, selection: appLanguageBinding) {
                ForEach(AppLanguage.allCases) { languageOption in
                    Text(languageOption.pickerDisplayName(in: viewModel.resolvedLanguage))
                        .tag(languageOption)
                }
            }

            Picker(strings.settingsWindowTitleTruncationModeLabel, selection: windowTitleTruncationModeBinding) {
                ForEach(WindowTitleTruncationMode.allCases) { mode in
                    Text(mode.displayName(in: viewModel.resolvedLanguage))
                        .tag(mode)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.settingsShowNotificationBadges, isOn: showNotificationBadgesBinding)

                Text(strings.settingsShowNotificationBadgesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 「スイッチャー」メニューの設定セクション
    private var switcherSection: some View {
        Section(strings.settingsNormalSwitcherSectionTitle) {
            LabeledContent(strings.settingsShortcutLabel) {
                ShortcutRecorderView(
                    displayString: viewModel.shortcut.displayString,
                    isRecording: viewModel.isRecordingNormalShortcut,
                    recordingPrompt: strings.shortcutRecorderPrompt,
                    onBeginRecording: {
                        viewModel.beginRecordingNormalShortcut()
                    },
                    onCapture: { captured in
                        viewModel.recordNormalShortcut(captured.toNormalShortcut())
                    },
                    onCancel: {
                        viewModel.cancelRecordingNormalShortcut()
                    }
                )
            }

            LabeledContent(strings.settingsControlsLabel) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(strings.controlsNext(viewModel.shortcut.displayString))
                    Text(strings.controlsPrevious(viewModel.shortcut.reverseDisplayString))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if viewModel.shortcut.conflictsWithSystemSwitcher {
                Label(
                    strings.settingsCommandTabWarning,
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            if viewModel.shortcutValidationTarget == .normal,
               let validationError = viewModel.shortcutValidationError {
                Label(validationError, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(strings.settingsNormalShortcutHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(strings.settingsDisplayStyleLabel, selection: normalDisplayStyleBinding) {
                ForEach(SwitcherDisplayStyle.allCases, id: \.self) { style in
                    Text(style.displayName(in: viewModel.resolvedLanguage)).tag(style)
                }
            }

            if viewModel.normalDisplayStyle == .stageManager {
                Picker(strings.stageManagerPositionLabel, selection: normalStageManagerPositionBinding) {
                    ForEach(StageManagerPosition.allCases, id: \.self) { position in
                        Text(position.displayName(in: viewModel.resolvedLanguage)).tag(position)
                    }
                }
            }

            Toggle(strings.groupByAppToggle, isOn: normalGroupingBinding)

            Toggle(strings.currentSpaceOnlyToggle, isOn: normalCurrentSpaceOnlyBinding)

            VStack(alignment: .leading, spacing: 4) {
                Toggle(strings.settingsDragTabSwitcherToggle, isOn: dragTabSwitcherEnabledBinding)

                Text(strings.settingsDragTabSwitcherCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if viewModel.normalDisplayStyle.usesCapture {
                if viewModel.screenRecordingStatus == .denied {
                    screenRecordingDeniedGuideView
                } else {
                    Text(
                        viewModel.normalDisplayStyle == .stageManager
                            ? strings.settingsNormalStageManagerDescription
                            : strings.settingsNormalCaptureDescription
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 「ランチャー」メニューの設定セクション
    private var launcherSection: some View {
        Section(strings.settingsLauncherSectionTitle) {
            LabeledContent(strings.settingsShortcutLabel) {
                ShortcutRecorderView(
                    displayString: viewModel.launcherShortcut.displayString,
                    isRecording: viewModel.isRecordingLauncherShortcut,
                    recordingPrompt: strings.shortcutRecorderPrompt,
                    onBeginRecording: {
                        viewModel.beginRecordingLauncherShortcut()
                    },
                    onCapture: { captured in
                        viewModel.recordLauncherShortcut(captured.toLauncherShortcut())
                    },
                    onCancel: {
                        viewModel.cancelRecordingLauncherShortcut()
                    }
                )
            }

            if viewModel.shortcutValidationTarget == .launcher,
               let validationError = viewModel.shortcutValidationError {
                Label(validationError, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(strings.settingsLauncherShortcutHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(strings.settingsDisplayStyleLabel, selection: launcherDisplayStyleBinding) {
                ForEach(LauncherDisplayStyle.allCases, id: \.self) { style in
                    Text(style.displayName(in: viewModel.resolvedLanguage)).tag(style)
                }
            }

            if viewModel.launcherDisplayStyle == .stageManager {
                Picker(strings.stageManagerPositionLabel, selection: launcherStageManagerPositionBinding) {
                    ForEach(StageManagerPosition.allCases, id: \.self) { position in
                        Text(position.displayName(in: viewModel.resolvedLanguage)).tag(position)
                    }
                }
            }

            Toggle(strings.groupByAppToggle, isOn: launcherGroupingBinding)

            Toggle(strings.currentSpaceOnlyToggle, isOn: launcherCurrentSpaceOnlyBinding)

            if viewModel.launcherDisplayStyle.usesCapture {
                if viewModel.screenRecordingStatus == .denied {
                    screenRecordingDeniedGuideView
                } else {
                    Text(
                        viewModel.launcherDisplayStyle == .stageManager
                            ? strings.settingsLauncherStageManagerDescription
                            : strings.settingsLauncherCaptureDescription
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 「キャプチャ」メニューの設定セクション（キャプチャ除外ルールの追加・編集・有効/無効切替・削除）
    @ViewBuilder
    private var captureSection: some View {
        Section(strings.settingsCaptureExclusionSectionTitle) {
            Text(strings.settingsCaptureExclusionDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !viewModel.usesCaptureDisplayStyle {
                Label(
                    strings.settingsCaptureNonCaptureModeNotice,
                    systemImage: "info.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(
                    viewModel.isEditingCaptureExclusionRule
                        ? strings.settingsCaptureEditRuleSectionTitle
                        : strings.settingsCaptureAddRuleSectionTitle
                )
                .font(.subheadline.weight(.medium))

                TextField(
                    strings.settingsCaptureAppNamePatternLabel,
                    text: draftCaptureExclusionAppNameBinding,
                    prompt: Text(strings.settingsCaptureAppNamePatternPlaceholder)
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    viewModel.submitCaptureExclusionRuleDraft()
                }

                TextField(
                    strings.settingsCaptureWindowTitlePatternLabel,
                    text: draftCaptureExclusionWindowTitleBinding,
                    prompt: Text(strings.settingsCaptureWindowTitlePatternPlaceholder)
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    viewModel.submitCaptureExclusionRuleDraft()
                }

                if let validationError = viewModel.captureExclusionValidationError {
                    Label(validationError, systemImage: "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(strings.settingsCapturePatternHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Spacer()

                    if viewModel.isEditingCaptureExclusionRule {
                        Button(strings.settingsCaptureCancelEditButton) {
                            viewModel.cancelEditingCaptureExclusionRule()
                        }
                        .controlSize(.small)
                    }

                    Button(
                        viewModel.isEditingCaptureExclusionRule
                            ? strings.settingsCaptureSaveRuleButton
                            : strings.settingsCaptureAddRuleButton
                    ) {
                        viewModel.submitCaptureExclusionRuleDraft()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 2)
        }

        Section {
            if viewModel.captureExclusionRules.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(strings.settingsCaptureRulesEmptyMessage)
                        .foregroundStyle(.secondary)
                    Text(strings.settingsCaptureRulesEmptyExamples)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            } else {
                ForEach(viewModel.captureExclusionRules) { rule in
                    captureExclusionRuleRow(rule)
                }
            }
        }
    }

    /// 登録済みキャプチャ除外ルール 1 件分の表示・有効切替・編集・削除行を構築する
    /// - Parameter rule: 表示対象のキャプチャ除外ルール
    /// - Returns: ルール行ビュー
    private func captureExclusionRuleRow(_ rule: CaptureExclusionRule) -> some View {
        let isBeingEdited = viewModel.editingCaptureExclusionRuleID == rule.id
        let enabledBinding = Binding(
            get: { rule.isEnabled },
            set: { viewModel.setCaptureExclusionRuleEnabled(id: rule.id, isEnabled: $0) }
        )

        return HStack(alignment: .center, spacing: 10) {
            Toggle("", isOn: enabledBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 3) {
                if !rule.normalizedAppNamePattern.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(strings.settingsCaptureRuleAppBadgeLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(rule.normalizedAppNamePattern)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }

                if !rule.normalizedWindowTitlePattern.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(strings.settingsCaptureRuleTitleBadgeLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(rule.normalizedWindowTitlePattern)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
            }
            .foregroundStyle(rule.isEnabled ? .primary : .secondary)
            .opacity(rule.isEnabled ? 1.0 : 0.7)

            Spacer(minLength: 8)

            Button(strings.settingsCaptureEditRuleButton) {
                viewModel.beginEditingCaptureExclusionRule(id: rule.id)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .disabled(isBeingEdited)

            Button(role: .destructive) {
                viewModel.deleteCaptureExclusionRule(id: rule.id)
            } label: {
                Image(systemName: "trash")
                    .accessibilityLabel(strings.settingsCaptureDeleteRuleButton)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(strings.settingsCaptureDeleteRuleButton)
        }
        .padding(.vertical, 2)
    }

    /// 「システム」メニュー内のシステム権限セクション
    private var systemPermissionsSection: some View {
        Section(strings.settingsSystemPermissionsSectionTitle) {
            systemPermissionRow(
                title: strings.settingsAccessibilityPermissionLabel,
                isGranted: viewModel.permissionStatus == .granted,
                restartNote: nil,
                onRequestPermission: {
                    viewModel.requestAccessibilityPermission()
                },
                onOpenSettings: {
                    viewModel.openAccessibilitySettings()
                },
                onRecheck: {
                    viewModel.refreshStatus()
                }
            )

            // オプトイン原則に従い、通常スイッチャーまたは検索ランチャーでキャプチャ表示型が選択されている場合のみ画面収録権限欄を表示する
            if viewModel.usesCaptureDisplayStyle {
                systemPermissionRow(
                    title: strings.settingsScreenRecordingPermissionLabel,
                    isGranted: viewModel.screenRecordingStatus == .granted,
                    requestFeedback: viewModel.hasRequestedScreenRecordingWithoutGrant
                        ? strings.settingsScreenRecordingRequestFeedback
                        : nil,
                    restartNote: strings.settingsScreenRecordingRestartNote,
                    onRequestPermission: {
                        viewModel.requestScreenRecordingPermission()
                    },
                    onOpenSettings: {
                        viewModel.openScreenRecordingSettings()
                    },
                    onRecheck: {
                        viewModel.recheckScreenRecordingPermission()
                    }
                )
            }
        }
    }

    /// 「システム」メニュー内の各システム権限行を構築する（未許可時は操作ボタン群および任意の案内・補足文言を直下に展開）
    /// - Parameters:
    ///   - title: 権限名の見出しラベル
    ///   - isGranted: 権限が許可済みの場合は true
    ///   - requestFeedback: 権限リクエスト後に未許可のまま返った際に表示するフィードバック案内（不要な場合は nil）
    ///   - restartNote: 未許可時にボタン群の下へ表示する補足テキスト（不要な場合は nil）
    ///   - onRequestPermission: 「権限をリクエスト」ボタン押下時のアクション
    ///   - onOpenSettings: 「システム設定を開く」ボタン押下時のアクション
    ///   - onRecheck: 「再確認」ボタン押下時のアクション
    /// - Returns: 権限状態に応じた設定行ビュー
    @ViewBuilder
    private func systemPermissionRow(
        title: String,
        isGranted: Bool,
        requestFeedback: String? = nil,
        restartNote: String?,
        onRequestPermission: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onRecheck: @escaping () -> Void
    ) -> some View {
        if isGranted {
            LabeledContent(title) {
                Label(strings.settingsPermissionGranted, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(title) {
                    Label(strings.settingsPermissionDenied, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 12) {
                    Button(strings.settingsRequestPermissionButton, action: onRequestPermission)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                    Button(strings.openSystemSettingsButton, action: onOpenSettings)
                        .buttonStyle(.link)
                        .font(.caption)

                    Button(strings.recheckButton, action: onRecheck)
                        .buttonStyle(.link)
                        .font(.caption)
                }

                if let requestFeedback {
                    Label(requestFeedback, systemImage: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let restartNote {
                    Text(restartNote)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// 「システム」メニュー内のアプリ情報セクション（旧「Wintchについて」から統合）
    private var appInfoSection: some View {
        Section(strings.settingsAppInfoSectionTitle) {
            LabeledContent(strings.settingsAppNameLabel) {
                Text(appIdentity.displayName)
            }

            LabeledContent(strings.settingsVersionLabel) {
                Text(versionInfo.displayVersionText(in: viewModel.resolvedLanguage))
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Button(strings.settingsCheckForUpdatesButton) {
                        viewModel.checkForUpdatesManually()
                    }
                    .disabled(viewModel.isCheckingForUpdates)

                    if viewModel.isCheckingForUpdates {
                        ProgressView()
                            .controlSize(.small)
                        Text(strings.settingsCheckingForUpdates)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let statusMessage = viewModel.manualUpdateStatusMessage {
                    manualUpdateFeedbackView(message: statusMessage)
                }
            }
        }
    }

    /// 手動アップデート確認の結果メッセージと必要に応じた GitHub Releases 導線を表示する
    /// - Parameter message: ローカライズ済み状態メッセージ
    /// - Returns: 状態に応じたフィードバックビュー
    @ViewBuilder
    private func manualUpdateFeedbackView(message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch viewModel.manualUpdateCheckState {
            case .upToDate:
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            case .updateAvailable:
                Label(message, systemImage: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .fixedSize(horizontal: false, vertical: true)
            case .developmentBuild:
                Label(message, systemImage: "info.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .failed:
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            case .idle, .checking:
                EmptyView()
            }

            if viewModel.shouldShowOpenReleasesLink {
                Button(strings.settingsOpenGitHubReleasesButton) {
                    viewModel.openUpdateReleasePage()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    /// 画面収録権限が未許可のときに表示する共通の権限案内・リクエスト導線ビュー
    private var screenRecordingDeniedGuideView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                strings.settingsScreenRecordingRequiredMessage,
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button(strings.settingsRequestPermissionButton) {
                    viewModel.requestScreenRecordingPermission()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button(strings.openSystemSettingsButton) {
                    viewModel.openScreenRecordingSettings()
                }
                .buttonStyle(.link)
                .font(.caption)

                Button(strings.recheckButton) {
                    viewModel.recheckScreenRecordingPermission()
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            if viewModel.hasRequestedScreenRecordingWithoutGrant {
                Label(
                    strings.settingsScreenRecordingRequestFeedback,
                    systemImage: "info.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }

            Text(strings.settingsScreenRecordingRestartNote)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
