import AppKit
import SwiftUI
import Testing
@testable import WintchCore

/// PermissionGuideViewModel の権限検知・設定誘導・自動更新を検証するテストスイート
@Suite("PermissionGuideViewModel テスト")
struct PermissionGuideViewModelTests {
    /// 「システム設定を開く」アクションが権限サービスのメソッドを呼び出すことを検証する
    @Test("システム設定を開く操作がサービスに委譲される")
    @MainActor
    func openSystemSettingsDelegatesToService() {
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied

        let viewModel = PermissionGuideViewModel(permissionService: permissionService)
        #expect(viewModel.status == .denied)

        viewModel.openSystemSettings()
        #expect(permissionService.openSettingsCallCount == 1)
    }

    /// 権限状態を手動更新またはサービス変更検知した際に状態とコールバックが反映されることを検証する
    @Test("権限付与への変化を検知して状態更新とコールバック通知を行う")
    @MainActor
    func permissionGrantedUpdatesStatusAndNotifies() {
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied

        var grantedCount = 0
        let viewModel = PermissionGuideViewModel(permissionService: permissionService)
        viewModel.onPermissionGranted = {
            grantedCount += 1
        }

        permissionService.stubbedStatus = .granted
        viewModel.refreshStatus()

        #expect(viewModel.status == .granted)
        #expect(grantedCount == 1)
    }

    /// 権限誘導ビューが配布版・開発版いずれの識別情報でも従来・macOS 27.3 以降の双方モードで複数行テキストを圧縮せず必要高さを確保することを検証する
    @Test("PermissionGuideView の必要サイズが固定 280pt を超えて複数行テキストを収容できる")
    @MainActor
    func permissionGuideViewFitsAllWrappedTextWithoutTruncation() {
        let permissionService = MockAccessibilityPermissionService()
        permissionService.stubbedStatus = .denied

        let legacyViewModel = PermissionGuideViewModel(
            permissionService: permissionService,
            osVersion: OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
        )
        let overrideViewModel = PermissionGuideViewModel(
            permissionService: permissionService,
            osVersion: OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        )

        let identities = [
            AppIdentity(
                infoDictionary: ["CFBundleDisplayName": "Wintch", "CFBundleIdentifier": "dev.wintch.Wintch"]
            ),
            AppIdentity(
                infoDictionary: ["CFBundleDisplayName": "Wintch_dev", "CFBundleIdentifier": "dev.wintch.Wintch.dev"]
            )
        ]

        for identity in identities {
            let legacyHosting = NSHostingView(
                rootView: PermissionGuideView(viewModel: legacyViewModel, appIdentity: identity)
            )
            legacyHosting.layoutSubtreeIfNeeded()
            let legacySize = legacyHosting.fittingSize

            let overrideHosting = NSHostingView(
                rootView: PermissionGuideView(viewModel: overrideViewModel, appIdentity: identity)
            )
            overrideHosting.layoutSubtreeIfNeeded()
            let overrideSize = overrideHosting.fittingSize

            #expect(legacySize.width == PermissionGuideView.preferredWidth)
            #expect(legacySize.height > PermissionGuideView.minimumHeight)
            #expect(overrideSize.width == PermissionGuideView.preferredWidth)
            #expect(overrideSize.height > legacySize.height)
            #expect(overrideSize.height < 600)
        }
    }

    /// macOS バージョンの境界値に対して「システムとアプリの保護の上書き」方式への分岐判定が正しく機能することを検証する
    @Test("OS バージョン判定ロジックが 27.2 以下と 27.3 以上を正しく分岐する")
    func operatingSystemVersionBoundarySelectsExpectedGuideStyle() {
        let legacyVersions = [
            OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 15, minorVersion: 4, patchVersion: 1),
            OperatingSystemVersion(majorVersion: 26, minorVersion: 9, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 9)
        ]

        for version in legacyVersions {
            #expect(AccessibilityPermissionGuidePolicy.usesSystemProtectionOverride(for: version) == false)
            #expect(AccessibilityPermissionGuidePolicy.style(for: version) == .legacySwitch)
        }

        let overrideVersions = [
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 1),
            OperatingSystemVersion(majorVersion: 27, minorVersion: 4, patchVersion: 0),
            OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)
        ]

        for version in overrideVersions {
            #expect(AccessibilityPermissionGuidePolicy.usesSystemProtectionOverride(for: version) == true)
            #expect(AccessibilityPermissionGuidePolicy.style(for: version) == .systemProtectionOverride)
        }
    }

    /// macOS 27.3 未満モードで従来の 3 ステップ案内がアプリ名込みで維持されることを検証する
    @Test("macOS 27.3 未満モードでは従来の 3 ステップ案内が維持される")
    @MainActor
    func legacyModeBuildsThreeStepsWithAppName() {
        let permissionService = MockAccessibilityPermissionService()
        let viewModel = PermissionGuideViewModel(
            permissionService: permissionService,
            resolvedLanguage: .japanese,
            osVersion: OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0)
        )
        let releaseIdentity = AppIdentity(
            infoDictionary: ["CFBundleDisplayName": "Wintch", "CFBundleIdentifier": "dev.wintch.Wintch"]
        )
        let devIdentity = AppIdentity(
            infoDictionary: ["CFBundleDisplayName": "Wintch_dev", "CFBundleIdentifier": "dev.wintch.Wintch.dev"]
        )

        #expect(viewModel.guideStyle == .legacySwitch)

        let releaseSteps = viewModel.steps(for: releaseIdentity)
        #expect(releaseSteps.count == 3)
        #expect(releaseSteps.map(\.systemImage) == ["1.circle.fill", "2.circle.fill", "3.circle.fill"])
        #expect(releaseSteps[0].text == "1. 下の「システム設定を開く」をクリックします")
        #expect(releaseSteps[1].text == "2. 一覧の「Wintch」のスイッチをオンにします")
        #expect(releaseSteps[2].text == "3. 許可を検知すると自動的に利用可能になります")

        let devSteps = viewModel.steps(for: devIdentity)
        #expect(devSteps.count == 3)
        #expect(devSteps[1].text == "2. 一覧の「Wintch_dev」のスイッチをオンにします")
    }

    /// macOS 27.3 以降モードで 4 ステップの「システムとアプリの保護の上書き」案内がアプリ名込みで構築されることを検証する
    @Test("macOS 27.3 以降モードでは 4 ステップのシステム保護上書き案内が構築される")
    @MainActor
    func systemProtectionOverrideModeBuildsFourStepsWithAppName() {
        let permissionService = MockAccessibilityPermissionService()
        let viewModel = PermissionGuideViewModel(
            permissionService: permissionService,
            resolvedLanguage: .japanese,
            osVersion: OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        )
        let releaseIdentity = AppIdentity(
            infoDictionary: ["CFBundleDisplayName": "Wintch", "CFBundleIdentifier": "dev.wintch.Wintch"]
        )
        let devIdentity = AppIdentity(
            infoDictionary: ["CFBundleDisplayName": "Wintch_dev", "CFBundleIdentifier": "dev.wintch.Wintch.dev"]
        )

        #expect(viewModel.guideStyle == .systemProtectionOverride)

        let releaseSteps = viewModel.steps(for: releaseIdentity)
        #expect(releaseSteps.count == 4)
        #expect(releaseSteps.map(\.systemImage) == ["1.circle.fill", "2.circle.fill", "3.circle.fill", "4.circle.fill"])
        #expect(releaseSteps[0].text == "1. 下の「システム設定を開く」をクリックします")
        #expect(releaseSteps[1].text == "2. 左下の「＋」ボタンをクリックし、「最近の要求」または「アプリを選択...」から「Wintch」を選択します")
        #expect(releaseSteps[2].text == "3. 「システム保護を上書き」をクリックし、確認画面で各項目の「OK」を押してから「システムとアプリの保護の上書きを許可」をクリックします")
        #expect(releaseSteps[3].text == "4. 許可を検知すると自動的に利用可能になります")

        let devSteps = viewModel.steps(for: devIdentity)
        #expect(devSteps.count == 4)
        #expect(devSteps[1].text == "2. 左下の「＋」ボタンをクリックし、「最近の要求」または「アプリを選択...」から「Wintch_dev」を選択します")
    }
}
