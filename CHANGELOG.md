# Changelog

このプロジェクトに対するすべての重要な変更をこのファイルに記録します。

本ファイルの形式は [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) に準拠しており、バージョニングは [Semantic Versioning](https://semver.org/spec/v2.0.0.html) に従います。
各項目には対応する GitHub Pull Request および Issue へのリンクを記載しており、開発者および AI エージェントが過去の変更内容や設計意図を迅速に追跡できるようにしています。

## [Unreleased]

> **Status**: Unreleased（未タグ付け・未公開）

### Added

- **ステージマネージャ型の奥行きフェード表現**: ステージマネージャ型（通常スイッチャー・検索ランチャー共通、上下左右 4 辺配置対応）において、3D パースの画面端側（手前辺 `1.0`）から画面内側（奥辺：非選択 `0.60`・ホバー `0.72`・選択中 `0.85`、グループ背面枠は非選択 `0.60`・選択中 `0.85`）へ向かって 4 ストップでなだらかに薄くなる奥行きフェード表現を追加（`SwitcherStageManagerDepthFadeStyle` ドメインモデル、通常スイッチャーの `StageManagerDrumRollCALayerView` での `CAGradientLayer` マスク適用、および検索ランチャーの `StageManagerDepthFadeMaskView` 適用によりドロップシャドウ・前面 2D アイコン／タイトル・終了処理中スピナーには影響しない構成を実装） ([PR #192](https://github.com/sawarame/Wintch/pull/192), [Issue #191](https://github.com/sawarame/Wintch/issues/191))

## [v0.7.0] - 2026-12-30

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.7.0) | Tag: `v0.7.0`）

### Changed

- **リリースワークフローの 1 ジョブ統合・`macos-26` 移行および手動実行時ランナー選択対応**: `.github/workflows/release.yml` の `prepare`／`release` 2 ジョブを単一の `release` ジョブへ統合して macOS ランナー確保回数を半減し、既定ランナーを `macos-26` へ移行、`workflow_dispatch` の `runner` 入力から `macos-26` / `macos-26-intel` / `macos-15` / `macos-15-intel` を選択可能に対応（必須シークレット検証・`swift test --no-parallel` のタグ作成前実行、既存タグ再利用時のタグコミット切替、`actions/checkout@v7` 更新、`timeout-minutes: 60`・`concurrency` 設定、macOS 26 浮遊サイドバー外側マージンを考慮した `AppCoordinatorTests` 更新、および `.context/development.md` / `.context/spec.md` の同期を実施） ([PR #190](https://github.com/sawarame/Wintch/pull/190), [Issue #189](https://github.com/sawarame/Wintch/issues/189))
- **ステージマネージャ型ドラムロールの Core Animation（`CALayer`）ベース刷新（第 2 段階）**: 通常スイッチャーのステージマネージャ型ドラムロール（上下左右 4 辺配置・グルーピング ON/OFF・ファイルドラッグ中 `Tab` 起動対応）の描画・アニメーションエンジンを SwiftUI 再評価から AppKit + Core Animation（`StageManagerDrumRollCALayerView` / `StageManagerDrumRollHostView`）へ刷新し、`CALayer` ノード再利用・`presentation()` 起点の単一ターン GPU アニメーション投入・リング反対端折り返し制御（`StageManagerDrumRollCALayerGeometry`）・`allowsGroupOpacity` 単一合成ノードによる二重透け防止・`CAGradientLayer` 端ソフトフェード・`shadowPath` 事前指定・Retina オフスクリーン `CGImage` キャッシュ（`StageManagerDrumRollAssetCache`）を実装 ([PR #188](https://github.com/sawarame/Wintch/pull/188), [Issue #186](https://github.com/sawarame/Wintch/issues/186))
- **ステージマネージャ型ドラムロールの描画軽量化とライブ前面表示割り込み解消（第 1 段階）**: 通常スイッチャーのステージマネージャ型ドラムロールのカクつきを軽減するため、ライブ前面表示の既定デバウンス時間（`StageManagerPreviewPolicy.defaultPreviewDebounceDuration`）を `100ms` → `180ms` へ延長するとともに直近前面化済みウィンドウ復帰時の同期再検証を非同期デバウンス内へ移動し、サムネイルおよび背面グラデーションへの `.drawingGroup()` 適用（`.ultraThinMaterial`・終了スピナー除外）・画像補間の `.medium` 軽量化・非遷移カードの `Animatable` 補間停止・1 描画あたりの `drumRollLayout` 重複算出削減を実装 ([PR #187](https://github.com/sawarame/Wintch/pull/187), [Issue #185](https://github.com/sawarame/Wintch/issues/185))

### Fixed

- **macOS 標準ウィンドウタブ（`AXTabGroup`）に基づく非アクティブ裏タブの重複表示統合**: Finder・プレビュー・ターミナル・テキストエディット等の macOS 標準ウィンドウタブ機能（AppKit `NSWindowTabGroup`）を使用するアプリで、1 つのウィンドウに複数タブを開き別の独立ウィンドウも併用した際に非アクティブな裏タブが別ウィンドウとして重複表示される不具合を修正（バックグラウンド AX スキャンでの `AXTabGroup` タブタイトル一覧収集・別スペース退避中のキャッシュ維持、`WindowTabDeduplication` による移動／リサイズによる座標ズレや最大化／フルスクリーン時の統合、表示中 AX 独立ウィンドウ・最小化ウィンドウ・同名別ウィンドウ保護、および `WindowMenuCandidatePairing` でのメニュータイトル誤奪取・二重消費防止を実装） ([PR #184](https://github.com/sawarame/Wintch/pull/184), [Issue #183](https://github.com/sawarame/Wintch/issues/183))
- **ウィンドウフィルタ（画面共有）**: macOS 標準の「画面共有」アプリ（`com.apple.ScreenSharing`）で全ウィンドウを閉じたあとも、画面外に残存する未表示・無名の通常サイズ `CGWindow` が通常スイッチャーおよび検索ランチャーへ「`(タイトルなし)`」のゴースト候補として残る不具合を修正（`AppWindowProfileRegistry` へ `requireAXOrMenuTitle` プロファイルを追加し、AX 捕捉済み・画面表示中・メニュー確定済み実ウィンドウは保持） ([PR #182](https://github.com/sawarame/Wintch/pull/182), [Issue #181](https://github.com/sawarame/Wintch/issues/181))

## [v0.6.12] - 2026-12-29

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.12) | Tag: `v0.6.12`）

### Added

- **「現在の操作スペースのみ表示」設定の追加（通常スイッチャー／検索ランチャー独立）**: 通常スイッチャーと検索ランチャーそれぞれに対して、現在表示中の操作スペース上にある非最小化ウィンドウ（`isOnScreen == true && !isMinimized`、マルチディスプレイ含む）のみへ絞り込めるトグル設定を追加（Apple 公開 API のみ・追加権限不要、`WindowFilter.isInCurrentSpace` / `filterBySpace`、`dev.wintch.normalSwitcherCurrentSpaceOnly` / `dev.wintch.launcherCurrentSpaceOnly` 永続化、設定画面「スイッチャー」「ランチャー」タブおよびメニューバー各サブメニュー間の双方向即時同期・5 言語対応、全表示形式・グルーピング ON/OFF・短押しクイックスイッチ・ファイルドラッグ中 `Tab` 起動・ウィンドウ終了枚数判定との整合に対応） ([PR #180](https://github.com/sawarame/Wintch/pull/180), [Issue #174](https://github.com/sawarame/Wintch/issues/174))

### Fixed

- **ウィンドウフィルタ（Zoom）**: macOS 版 Zoom（`us.zoom.xos`）でウィンドウをすべて閉じたあとも画面外に残存する非表示・無名の通常サイズ `CGWindow` が「`(タイトルなし)`」のゴースト候補として残る不具合を修正（`AppWindowProfileRegistry` へ `requireAXOrMenuTitle` + オフスクリーンキャッシュ生存再検証プロファイルを追加） ([PR #179](https://github.com/sawarame/Wintch/pull/179), [Issue #177](https://github.com/sawarame/Wintch/issues/177))
- **別操作スペースの複数ウィンドウを持つアプリ切替後のクイック復帰修正**: 別操作スペース（フルスクリーン空間含む）の複数ウィンドウを持つアプリ（VS Code / Antigravity 等）へ切り替えた直後にクイック切り替えを行っても直前のウィンドウへ戻らない不具合を修正（`WindowMRUSuppressionGuard` を段階フォローアップ進行中および完了後猶予まで延長し、初回メニュー押下成否に関わらず同アプリ別窓の一時フォーカス割り込みを抑止するとともに、通知発生時刻ベースでの遅延通知抑止・到達時の確定先識別子同期・全体バックグラウンド再スキャン時の初回 MRU 書き込みガードを導入） ([PR #178](https://github.com/sawarame/Wintch/pull/178), [Issue #176](https://github.com/sawarame/Wintch/issues/176))
- **検索ランチャー起動中の表示形式・ステージマネージャ表示位置変更を次回起動時反映へ変更**: 検索ランチャー表示中に設定画面またはメニューバーから表示形式やステージマネージャ配置位置を変更した際のパネル配置・外枠スタイル不整合やスクロール状態破綻を防止するため、表示中セッションは起動時点の表示設定を固定維持しつつ設定 UI・永続化を即時同期し次回起動時から反映するよう修正（キャプチャ使用形式から双方非キャプチャ設定へ変更した場合はパネル閉鎖後［別スペース切替元キャプチャ待機時は完了後］に一時キャプチャキャッシュを確実に破棄） ([PR #175](https://github.com/sawarame/Wintch/pull/175), [Issue #173](https://github.com/sawarame/Wintch/issues/173))
- **ウィンドウフィルタ（LINE）**: macOS 版 LINE（`jp.naver.line.mac`、Qt 製）でウィンドウをすべて閉じたあとも画面外に残存する非表示・無名の通常サイズ `CGWindow` が「`(タイトルなし)`」のゴースト候補として表示される不具合を修正（`AppWindowProfileRegistry` へ `requireAXOrMenuTitle` + オフスクリーンキャッシュ生存再検証プロファイルを追加） ([PR #172](https://github.com/sawarame/Wintch/pull/172), [Issue #171](https://github.com/sawarame/Wintch/issues/171))

## [v0.6.11] - 2026-12-26

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.11) | Tag: `v0.6.11`）

### Fixed

- **ステージマネージャ型等の同一アプリ複数窓で直前ウィンドウへ戻らない不具合を修正**: 通常スイッチャーのステージマネージャ型（アプリグルーピング ON/OFF 双方）等で同一アプリの複数ウィンドウを切り替えた直後やライブ前面表示直後にクイック切り替えを行っても直前のウィンドウへ戻らない不具合を修正（`WindowMRUSuppressionGuard` によるウィンドウ単位の遅延 OS 通知抑止、キャッシュ照合時の `cgWindowID` 補助照合および `AXApplication` 通知時のフォーカス窓フォールバック解決、ならびにスイッチャー起動時の OS 最前面通常ウィンドウ先頭整合補正を導入） ([PR #170](https://github.com/sawarame/Wintch/pull/170), [Issue #169](https://github.com/sawarame/Wintch/issues/169))

## [v0.6.10] - 2026-12-21

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.10) | Tag: `v0.6.10`）

### Added

- **ステージマネージャ型の 4 辺配置（上下左右）対応**: 通常スイッチャーおよび検索ランチャーのステージマネージャ型表示位置を、従来の左端固定から左（既定値）・右・上・下の 4 辺からそれぞれ個別に設定・永続化できるよう拡張（`StageManagerPosition`・`dev.wintch.normalStageManagerPosition` / `dev.wintch.launcherStageManagerPosition`、設定画面「スイッチャー」「ランチャー」タブおよびメニューバー各サブメニューでステージマネージャ型選択時のみ表示・5 言語対応・双方向即時同期）。`SwitcherPanelLayout` / `SwitcherPanel` を 4 辺密着アンカーへ拡張し、右配置の水平ミラー（Y 軸 `-22°`／右端縦アクセントバー／右下アイコン＋左隣タイトル）、上・下配置の横 1 列レイアウト（X 軸 1 点透視 3D パース／上端・下端横アクセントバー／通常スイッチャー横向きドラムロール）、および上・下配置ランチャーの検索バー直結「アプリを起動」縦リスト分離・極細半透明オーバーレイスクロールインジケーター・`NSScrollView` 直接スクロール追従を実装 ([PR #168](https://github.com/sawarame/Wintch/pull/168), [Issue #167](https://github.com/sawarame/Wintch/issues/167))
- **通常スイッチャーの短押しクイックスイッチ（パネル非表示・即時切り替え）**: 通常スイッチャー（ホールド式、全 4 表示形式共通。検索ランチャー・ファイルドラッグ中 `Tab` 起動・セキュア入力保護下 Carbon 起動は対象外で即時表示）において、パネルの実表示および表示副作用（通知バッジ取得・画面収録権限確認・サムネイル非同期キャプチャ・ステージマネージャ型ライブ前面表示）を既定約 `120ms` 遅延させ、`120ms` 以内に修飾キーを離した場合はパネルを表示せず直前ウィンドウ（MRU 2 番目）へ即座に切り替える機能を追加（別操作スペース切り替え時の切り替え元キャプチャ待機スキップ、遅延待機中の 2 回目キー操作による即時パネル展開、`Esc`・キャンセル・候補 0 件化時の非表示終了に対応） ([PR #166](https://github.com/sawarame/Wintch/pull/166), [Issue #165](https://github.com/sawarame/Wintch/issues/165))

## [v0.6.9] - 2026-12-18

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.9) | Tag: `v0.6.9`）

### Added

- **キャプチャ除外ルール（「キャプチャ」設定メニュー）**: 設定画面の左サイドバーを 5 メニュー構成（一般・スイッチャー・ランチャー・キャプチャ・システム）へ拡張し、アプリ名・ウィンドウ名の正規表現（部分一致・大文字小文字非区別・単体／AND 条件・ルール単位の有効／無効トグル・再編集・削除・入力検証・`dev.wintch.captureExclusionRules` JSON 永続化・5 言語対応）によるキャプチャ除外ルール管理機能を追加。通常スイッチャーおよび検索ランチャーの「キャプチャ表示型」「ステージマネージャ型」の全キャプチャ経路において一致ウィンドウを `SCScreenshotManager.captureImage` 実行前に除外し、ルール変更時は進行中タスクをキャンセルしてキャッシュを即時破棄する（双方非キャプチャ時は最小権限原則を維持） ([PR #164](https://github.com/sawarame/Wintch/pull/164), [Issue #157](https://github.com/sawarame/Wintch/issues/157))

### Changed

- **macOS 27.3 以降向けアクセシビリティ権限誘導手順の自動分岐**: macOS 27.3 以降のシステム設定 UI（「システムとアプリの保護の上書き」）に合わせ、権限誘導画面（`PermissionGuideView`）の案内手順を実行環境の OS バージョン（`AccessibilityPermissionGuidePolicy`: `27.3` 未満は従来 3 ステップ、`27.3` 以上は「＋」からアプリ選択→「システム保護を上書き」確認の 4 ステップ）に応じて自動分岐するよう更新（配布版／開発版のアプリ名動的反映、5 言語対応、`fittingSize` ベース高さ自動再計算） ([PR #163](https://github.com/sawarame/Wintch/pull/163), [Issue #162](https://github.com/sawarame/Wintch/issues/162))
- **ステージマネージャ型の選択中キャプチャ拡大表示**: ステージマネージャ型（通常スイッチャー・検索ランチャー共通、ファイルドラッグ中 `Tab` 起動・アプリグルーピング ON/OFF 含む）において、レイアウト枠や 3D 傾き角度を変えずに選択中候補のキャプチャ本体のみを左辺基準で `1.10` 倍に視覚拡大表示するよう改善（背面キャプチャ層での選択中カード・所属セクションの Z 順優先制御、3D 下端突き出し補償、Reduce Motion ON 時はアニメーション抑止しつつサイズ差維持） ([PR #160](https://github.com/sawarame/Wintch/pull/160), [Issue #158](https://github.com/sawarame/Wintch/issues/158))

### Removed

- **ステージマネージャ型の右側大きめキャプチャプレビュー廃止**: ステージマネージャ型（通常スイッチャー・検索ランチャー共通）の右側大きめキャプチャプレビューパネル（`StageManagerPreviewPanel`）および付随する高解像度上限・状態バッジを廃止し、全表示形式でキャプチャ取得上限解像度を標準サイズ（`432 × 270px`）へ統一（現在操作スペース実表示中ウィンドウのライブ前面表示・キャンセル復元・スペース切替保護は維持） ([PR #161](https://github.com/sawarame/Wintch/pull/161), [Issue #159](https://github.com/sawarame/Wintch/issues/159))

## [v0.6.8] - 2026-12-13

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.8) | Tag: `v0.6.8`）

### Changed

- **ステージマネージャ型のドラムロール上下端フェード・ロール演出改善**: 通常スイッチャーのステージマネージャ型（ファイルドラッグ中の `Tab` 起動含む）において、カード列上下端基準の透明フェード滑走路と 5 次 smootherstep 多段 S 字マスクによる上下対称フェード、超過境界での二重フェード防止、移動同期の 3 次 smoothstep カーブ、端カードの左辺アンカー縮小（`1.0 ↔ 0.93`、Reduce Motion ON 時は無効）、および単一合成グループ描画による半透明時の二重透け解消を実装 ([PR #156](https://github.com/sawarame/Wintch/pull/156), [Issue #153](https://github.com/sawarame/Wintch/issues/153))

### Fixed

- **アクセシビリティ権限削除時の OS 入力ロック防止および起動後許可の自動復帰**: Wintch 起動中にシステム設定からアクセシビリティ権限を削除した際に Mac 全体のクリック・キーボード入力が受け付けなくなる不具合を修正（`CGEventTap` の監視対象をキーイベントのみへ最小化して左マウスボタン監視を非ブロッキングの `NSEvent` モニターへ分離、`com.apple.accessibility.api` 分散通知による即時退避・安全な破棄、キャッシュ汚染を防ぐ遅延再確認、および起動後に権限許可した際のバックオフ自動復帰・設定画面同期を実装） ([PR #155](https://github.com/sawarame/Wintch/pull/155), [Issue #154](https://github.com/sawarame/Wintch/issues/154))
- **ウィンドウフィルタ（iPhoneミラーリング）**: macOS 標準の「iPhoneミラーリング」（`com.apple.ScreenContinuity`）起動時に常駐する未表示の `640×662pt` 内部補助ウィンドウおよび無名画面外 `CGWindow` が「`(タイトルなし)`」のゴースト候補として表示される不具合を修正 ([PR #152](https://github.com/sawarame/Wintch/pull/152), [Issue #147](https://github.com/sawarame/Wintch/issues/147))

## [v0.6.7] - 2026-12-11

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.7) | Tag: `v0.6.7`）

### Fixed

- **スペース切替時のフェード途中半透明キャプチャ防止（「視差効果を減らす」ON 対応）**: macOS の「視差効果を減らす（Reduce Motion）」が有効な環境での操作スペース切替時に、クロスフェード途中の全体半透明ウィンドウフレームがキャッシュ保存される不具合を修正（最大アルファ値による `translucentFade` 検知、Reduce Motion ON/OFF 共通のスペース切替クールダウン `600ms` 適用、および画面表示中ウィンドウへの 1 回限定自動リトライを導入） ([PR #151](https://github.com/sawarame/Wintch/pull/151), [Issue #150](https://github.com/sawarame/Wintch/issues/150))
- **ステージマネージャ型偶数枚時の背景グラデーション上下余白の均等化**: 通常スイッチャーのステージマネージャ型（ドラムロール式）でウィンドウ数が偶数枚（上限未到達時）のとき、背面グラデーションが上側だけ約 1 枚分余分に伸びて見える不具合を修正し、実際のカード／セクション列の上下端＋均等余白（各 `14pt`）へ背景描画範囲をフィットさせるよう改善 ([PR #149](https://github.com/sawarame/Wintch/pull/149), [Issue #148](https://github.com/sawarame/Wintch/issues/148))
- **ウィンドウフィルタ（ミュージック）**: macOS 標準の「ミュージック」アプリ（`com.apple.Music`）で実ウィンドウが 1 枚のみまたは全閉状態でも、未表示の `586×523pt` 内部補助ウィンドウや無名画面外 `CGWindow` が「`(タイトルなし)`」のゴースト候補として表示される不具合を修正 ([PR #146](https://github.com/sawarame/Wintch/pull/146), [Issue #145](https://github.com/sawarame/Wintch/issues/145))

## [v0.6.6] - 2026-12-08

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.6) | Tag: `v0.6.6`）

### Added

- **ステージマネージャ型の選択候補スポットライトハイライト**: ステージマネージャ型（通常スイッチャー・検索ランチャー共通）において、選択中ウィンドウカードの視認性を高める左端アクセントインジケーターバー付きスポットライトハイライト（通常スイッチャーはビューポート縦中央固定、検索ランチャーはスクロール追従・上下ソフトフェード対応、ライト／ダーク両外観モード対応）を追加 ([PR #138](https://github.com/sawarame/Wintch/pull/138), [Issue #133](https://github.com/sawarame/Wintch/issues/133))

### Changed

- **通常スイッチャーのアイコン型を大型 Command+Tab 風デザイン・画面中央配置へ刷新**: 通常スイッチャーの「アイコン型」（グルーピング ON/OFF 共通、ファイルドラッグ中の `Tab` 起動含む）の表示位置を上寄せからディスプレイ中央へ変更し（ウィンドウ終了やグルーピング切替によるリサイズ時も縦中央・有効領域内クランプを維持、最大スクロール高さは有効高さ 72%・最小 `220pt`・上下余白 `24pt` 基準へ見直し）、アプリアイコンを `96 × 96pt` へ大型化するとともにパネル連続角丸 `30pt`（`SwitcherPanel` レイヤー角丸・OS シャドウ同期）、非選択カード背景廃止、選択中ニュートラル半透明グレーハイライト枠（`116 × 116pt`）、下部固定 2 行高さテキスト領域（選択中はアプリ名太字＋タイトル、非選択時はタイトルのみ控えめ 1 行）、大型アイコン向け通知バッジ・終了中スピナー・グルーピング背面枠（角丸 `24pt`）へ刷新 ([PR #144](https://github.com/sawarame/Wintch/pull/144), [Issue #141](https://github.com/sawarame/Wintch/issues/141))

### Fixed

- **ウィンドウフィルタ（画面外極端座標の内部退避ウィンドウ除外）**: DBeaver などのアプリで画面外の極端な座標に常駐する未表示・AX 未捕捉・無タイトル `CGWindow`（内部退避ウィンドウ）が「`(タイトルなし)`」のゴースト候補として通常スイッチャー・検索ランチャーへ表示される不具合を修正（全ディスプレイ外接矩形との非交差・`1000pt` 以上の離隔判定およびメニュー補完対象外化を導入） ([PR #143](https://github.com/sawarame/Wintch/pull/143), [Issue #137](https://github.com/sawarame/Wintch/issues/137))
- **設定画面右ペイン上部ヘッダの左端ズレ修正**: 設定画面において右ペイン上部の統合タイトルバー背景帯および水平セパレータの左端がサイドバー縦区切り線より約 `2pt` 左へはみ出していた段差を修正（`titlebarAppearsTransparent`・`titlebarSeparatorStyle = .none` の適用と右ペインコンテナ側での厳密描画へ統一） ([PR #142](https://github.com/sawarame/Wintch/pull/142), [Issue #135](https://github.com/sawarame/Wintch/issues/135))
- **ステージマネージャ型ドラムロール切替時の 3D 角度先行ジャンプ修正**: 通常スイッチャーのステージマネージャ型で候補切替時に選択中キャプチャの 3D パース角度がスライド移動より先に変化してしまう不具合を修正（`StageManagerSharedPerspectiveEffect` の `animatableData` を合成済みアンカー Y 座標へ統一し、選択・ホバー状態アニメーションの適用範囲を分離） ([PR #140](https://github.com/sawarame/Wintch/pull/140), [Issue #139](https://github.com/sawarame/Wintch/issues/139))
- **ステージマネージャ型検索ランチャーの 3D パース角度スクロール追従**: ステージマネージャ型検索ランチャーで一覧をスクロールしてもキャプチャおよびグループ背面枠の 3D パース角度が追従しない不具合を修正し、AppKit の `NSScrollView` スクロール通知監視とアクティブディスプレイ有効領域の縦中央（画面中央）を共通消失点とするリアルタイム 3D 追従を実装 ([PR #136](https://github.com/sawarame/Wintch/pull/136), [Issue #134](https://github.com/sawarame/Wintch/issues/134))

## [v0.6.5] - 2026-12-08

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.5) | Tag: `v0.6.5`）

### Changed

- **設定画面の分割ウィンドウと一体型タイトルバー刷新**: 設定画面（`SettingsView` / `SettingsSplitViewController` / `AppCoordinator`）の手動 `HStack` + `Divider` 構成を廃止し、Apple 公開 API のみを用いた OS 標準の `NSSplitViewController` と一体型タイトルバー（`.fullSizeContentView`・`toolbarStyle = .unified`・`NSTrackingSeparatorToolbarItem`）へ刷新（折りたたみ不可・固定幅 `170pt` サイドバー、右ペイン上部への選択中メニュー名表示と 5 言語即時追従、「一般」セクション見出し重複解消、初期 `680 × 500pt`・最小 `640 × 460pt` のリサイズ・最小化対応） ([PR #132](https://github.com/sawarame/Wintch/pull/132), [Issue #129](https://github.com/sawarame/Wintch/issues/129))
- **ステージマネージャ型の「視差効果を減らす」ON 時ドラムロール動作**: OS の「視差効果を減らす（Reduce Motion）」が有効な環境でも、通常スイッチャー（ファイルドラッグ中の `Tab` 起動含む）のステージマネージャ型ドラムロールにおいて、候補切替時の上下スライドおよび端カードの退場・登場フェードアニメーションを通常時と同様に滑らかに実行するよう改善（3D パース角度 `14°` 等の挙動は維持） ([PR #131](https://github.com/sawarame/Wintch/pull/131), [Issue #128](https://github.com/sawarame/Wintch/issues/128))
- **ステージマネージャ型の共通消失点 3D パースと全体サイズ縮小**: ステージマネージャ型（通常スイッチャー・検索ランチャー共通）の個別カード 3D 回転を左サイドパネルのビューポート縦中央を共通消失点とした 1 点透視 3D 射影変換（グループ透過背面枠含む・タイトルとアイコンは全面 2D レイヤーへ分離描画）へ刷新し、左サイドパネル幅（`296pt → 248pt`）・サムネイル最大高さ（`134pt → 104pt`）・アプリアイコン（`38pt → 32pt`）をひと回り縮小 ([PR #124](https://github.com/sawarame/Wintch/pull/124), [Issue #119](https://github.com/sawarame/Wintch/issues/119))

### Fixed

- **ステージマネージャ型のスペース切替直後ライブ前面表示による誤移動防止**: 操作スペース切替直後に候補移動した際、一時的に `isOnScreen == true` 扱いとなった別スペースのウィンドウへフォーカスが当たり macOS の自動スペース移動が発生する不具合を修正（スペース切替保護期間判定・公開 API による実行直前の軽量リアルタイム再検証・右側キャプチャプレビューへの自動フォールバック・キャンセル復元時の保護を導入） ([PR #130](https://github.com/sawarame/Wintch/pull/130), [Issue #127](https://github.com/sawarame/Wintch/issues/127))

## [v0.6.4] - 2026-12-07

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.4) | Tag: `v0.6.4`）

### Added

- **ステージマネージャ型のドラムロール移動フェード演出**: 通常スイッチャーのステージマネージャ型ドラムロール移動時に、端から押し出されるキャプチャが移動方向へスライドしながらフェードアウト（`1.0 → 0.0`）し、反対側へ新しく現れるキャプチャがスライドしながらフェードイン（`0.0 → 1.0`）する演出および上下端の多段ソフトフェードマスクを追加 ([PR #123](https://github.com/sawarame/Wintch/pull/123), [Issue #122](https://github.com/sawarame/Wintch/issues/122))
- **ステージマネージャ型の選択カード中央固定ドラムロール**: 通常スイッチャー（ファイルドラッグ中の `Tab` 起動含む）のステージマネージャ型において、選択中ウィンドウカードの中心を常にビューポート縦中央へ固定し、重複なしの環状リング展開で `Tab` / `Shift + Tab` / `↑` / `↓` により上下連続スライドする無限ループ（ドラムロール）挙動および縦中央維持リサイズを実装 ([PR #121](https://github.com/sawarame/Wintch/pull/121), [Issue #120](https://github.com/sawarame/Wintch/issues/120))

## [v0.6.3] - 2026-12-06

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.3) | Tag: `v0.6.3`）

### Added

- **設定画面「システム」の権限リクエスト導線**: 設定画面「システム」タブ内の「システム権限」セクションにおいて、アクセシビリティ権限および画面収録権限（オプトイン選択時のみ表示）が未許可の場合に、「権限をリクエスト」（`AXIsProcessTrustedWithOptions` / `CGRequestScreenCaptureAccess`）・「システム設定を開く」・「再確認」ボタン（画面収録権限には再起動補足付き）を展開表示する機能を追加 ([PR #118](https://github.com/sawarame/Wintch/pull/118), [Issue #110](https://github.com/sawarame/Wintch/issues/110))

## [v0.6.2] - 2026-12-06

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.2) | Tag: `v0.6.2`）

### Fixed

- **ステージマネージャ ON 時のキャプチャ保護**: macOS のステージマネージャ有効時に画面左側のサムネイル列へ退避したウィンドウが 3D 傾き・縮小サムネイルのままキャプチャ・キャッシュ上書きされる不具合を修正（`com.apple.WindowManager` の枠照合、離脱元ウィンドウ除外、影除外の台形検知および自動リトライ制御を追加） ([PR #117](https://github.com/sawarame/Wintch/pull/117), [Issue #116](https://github.com/sawarame/Wintch/issues/116))
- **スペース切替時の見切れキャプチャ防止**: 視覚効果あり（「視差効果を減らす」OFF）環境での高速な操作スペース切替時に、アニメーション途中の幅が狭い見切れキャプチャがキャッシュへ保存される不具合を修正（撮影前クリップ検知・トリミング後見切れ検知・スペース切替クールダウン延長・1 回限定自動リトライを導入） ([PR #115](https://github.com/sawarame/Wintch/pull/115), [Issue #114](https://github.com/sawarame/Wintch/issues/114))

## [v0.6.1] - 2026-12-05

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.1) | Tag: `v0.6.1`）

### Added

- **ステージマネージャ型のライブ前面表示・右側プレビュー**: ステージマネージャ型（通常スイッチャー・検索ランチャー）で選択中ウィンドウに応じた MRU 非汚染のライブ前面表示（デバウンス・キャンセル時復元付き）および右側大きめキャプチャプレビュー（`StageManagerPreviewPanel`、上限解像度 `1200 × 800px` 引き上げ）を追加 ([PR #112](https://github.com/sawarame/Wintch/pull/112), [Issue #111](https://github.com/sawarame/Wintch/issues/111))

### Changed

- **ステージマネージャ型のサムネイル描画と透明余白トリミング**: ステージマネージャ型の最大プレビュー幅・アスペクト比適合サイズ算出とフッターレイアウトを調整し、`WindowCaptureService` でキャプチャ画像外周の透明余白をトリミングするよう改善 ([PR #113](https://github.com/sawarame/Wintch/pull/113))
- **ステージマネージャ型のグループ代表アプリアイコン集約**: ステージマネージャ型でアプリグルーピング ON かつ同一アプリに 2 枚以上ウィンドウがある場合、各カード左下の個別アイコンを省略してグループ枠の左下角へ代表アプリアイコン（通知バッジ付き）を 1 つに集約表示するよう改善 ([PR #109](https://github.com/sawarame/Wintch/pull/109), [Issue #108](https://github.com/sawarame/Wintch/issues/108))

## [v0.6.0] - 2026-12-05

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.6.0) | Tag: `v0.6.0`）

### Added

- **ステージマネージャ型表示形式**: 通常スイッチャーおよび検索ランチャーの双方に、画面左端の透過グラデーション背景上へ 3D パース付きウィンドウキャプチャ・左下アプリアイコン重ね・タイトルカプセル（ランチャー時は独立フロート検索バーおよび起動候補カード）を縦 1 列で浮かせて表示するオプトインの「ステージマネージャ型」表示形式を追加（アプリグルーピング・ホバー反応・Reduce Motion・5 言語ローカライズ対応） ([PR #105](https://github.com/sawarame/Wintch/pull/105), [Issue #104](https://github.com/sawarame/Wintch/issues/104))
- **フォーカス遷移ピンポイントキャプチャ更新**: キャプチャ系表示形式が有効な状態で、アクティブ通常ウィンドウの遷移（アクティブ化・離脱）を検知し、デバウンス集約（`WindowFocusCaptureAccumulator`）と `onScreenOnly` 保護付きで最大 2 枚のサムネイルをピンポイント最新化する機能を追加 ([PR #103](https://github.com/sawarame/Wintch/pull/103), [Issue #102](https://github.com/sawarame/Wintch/issues/102))

### Changed

- **キャプチャ未取得プレースホルダーの刷新**: キャプチャを使用する全表示形式（通常スイッチャー「キャプチャ表示型」、ステージマネージャ型、検索ランチャー「キャプチャ表示型」）において、サムネイル未取得・画面収録権限未許可時のプレースホルダーを共通の静止型 macOS ウィンドウ風スケルトンスクリーン（`WindowCaptureSkeletonView`、`.standard` / `.compact` 2 密度・ライト／ダーク両対応）へ刷新 ([PR #107](https://github.com/sawarame/Wintch/pull/107), [Issue #106](https://github.com/sawarame/Wintch/issues/106))

## [v0.5.6] - 2026-12-04

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.6) | Tag: `v0.5.6`）

### Added

- **アプリ通知バッジ表示**: 既存のアクセシビリティ権限のみで macOS Dock（`com.apple.dock`）からアプリ単位の通知バッジ（`AXStatusLabel`）を非同期取得し、通常スイッチャー（リスト型・アイコン型・キャプチャ表示型）および検索ランチャーへ表示する機能（設定画面「一般」での ON/OFF 切替・5 言語ローカライズ対応）と、Dock 風のサイズ・余白調整およびクランプ表示を追加 ([PR #98](https://github.com/sawarame/Wintch/pull/98), [PR #99](https://github.com/sawarame/Wintch/pull/99), [Issue #96](https://github.com/sawarame/Wintch/issues/96))

### Fixed

- **ウィンドウフィルタ（メール）**: macOS 標準の「メール」アプリ（`com.apple.mail`）で全ウィンドウを閉じた後も、画面外に残留する未表示の `420×632pt` 内部補助ウィンドウ等が「`(タイトルなし)`」のゴースト候補として通常スイッチャー・検索ランチャーに残る不具合を修正 ([PR #101](https://github.com/sawarame/Wintch/pull/101), [Issue #100](https://github.com/sawarame/Wintch/issues/100))

## [v0.5.5] - 2026-12-04

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.5) | Tag: `v0.5.5`）

### Fixed

- **ウィンドウフィルタ／Electron アプリ対応**: Notion（`notion.id`）をはじめとする Electron 製アプリケーション全般で、ウィンドウ閉鎖後にオフスクリーン `CGWindow` が残留して通常スイッチャーおよび検索ランチャーから消えない問題を修正（`Electron Framework.framework` による自動識別・プロファイル統合、および同期 AX 再検証時の古いメニューキャッシュ利用抑止を導入） ([PR #95](https://github.com/sawarame/Wintch/pull/95), [Issue #84](https://github.com/sawarame/Wintch/issues/84))

## [v0.5.4] - 2026-12-03

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.4) | Tag: `v0.5.4`）

### Changed

- **キャプチャ表示型 UI**: 通常スイッチャーの「キャプチャ表示型」で、グルーピング ON/OFF 共通で小型アプリアイコンとアプリ名をカード上部の見出しへ統一し、グルーピング ON 時の複数ウィンドウグループでは行セグメントごとに背面枠上部へ 1 つに集約表示するよう改善 ([PR #94](https://github.com/sawarame/Wintch/pull/94), [Issue #93](https://github.com/sawarame/Wintch/issues/93))

## [v0.5.3] - 2026-12-02

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.3) | Tag: `v0.5.3`）

### Added

- **ファイルドラッグ中の Tab スイッチャー**: ファイルドラッグ中に修飾キーなしで `Tab`（および `Shift + Tab`）キーのみを使って通常スイッチャーを起動・候補選択し、`Space` / `Return` でドラッグセッションを維持したまま対象ウィンドウを最前面化してドロップできる機能を追加 ([PR #92](https://github.com/sawarame/Wintch/pull/92), [Issue #91](https://github.com/sawarame/Wintch/issues/91))

### Fixed

- **ウィンドウフィルタ（Xcode）**: Xcode（`com.apple.dt.Xcode`）でプロジェクトウィンドウが 1 枚のみの場合でも未表示の `800×800` 裏方ウィンドウが「`(タイトルなし)`」のゴースト候補として表示される不具合を修正 ([PR #90](https://github.com/sawarame/Wintch/pull/90), [Issue #89](https://github.com/sawarame/Wintch/issues/89))

## [v0.5.2] - 2026-12-02

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.2) | Tag: `v0.5.2`）

### Fixed

- **ウィンドウキャプチャ**: キャプチャ表示型（通常スイッチャー・検索ランチャー）で短時間のパネル表示から別操作スペースへ切り替えた際、直前まで操作していた切り替え元ウィンドウのサムネイルが最新化されない不具合を修正（切替直前に最新キャプチャ完了を待機） ([PR #88](https://github.com/sawarame/Wintch/pull/88), [Issue #87](https://github.com/sawarame/Wintch/issues/87))

## [v0.5.1] - 2026-12-02

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.1) | Tag: `v0.5.1`）

### Fixed

- **ウィンドウフィルタ（カレンダー）**: macOS 標準の「カレンダー」アプリ（`com.apple.iCal`）を開いた際に、未表示の裏方ウィンドウが「`(タイトルなし)`」のゴースト候補として表示される不具合を修正 ([PR #86](https://github.com/sawarame/Wintch/pull/86), [Issue #85](https://github.com/sawarame/Wintch/issues/85))

## [v0.5.0] - 2026-11-28

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.5.0) | Tag: `v0.5.0`）

### Added

- **タイトル省略位置の設定**: スイッチャーおよび検索ランチャーで長いウィンドウタイトルを表示する際の省略位置（「途中を省略（デフォルト）」／「末尾を省略」）を設定画面から選択・即時反映・永続化できる機能を追加 ([PR #83](https://github.com/sawarame/Wintch/pull/83), [Issue #40](https://github.com/sawarame/Wintch/issues/40))

### Changed

- **グルーピング表示レイアウト**: 通常スイッチャーの「キャプチャ表示型」「アイコン型」でグルーピング ON 時の表示を縦型リスト切替から固定グリッド維持へ変更し、複数ウィンドウを持つアプリのみを背面枠で視覚的にまとめるよう刷新 ([PR #80](https://github.com/sawarame/Wintch/pull/80), [Issue #79](https://github.com/sawarame/Wintch/issues/79))

### Removed

- **バックグラウンド自動キャプチャ**: キャプチャ表示型におけるパネル非表示時のバックグラウンド自動取得およびパネル閉鎖後の継続取得を廃止し、キャッシュ保護機構を維持したままパネル表示中のみの取得方式へ戻した ([PR #78](https://github.com/sawarame/Wintch/pull/78), [Issue #77](https://github.com/sawarame/Wintch/issues/77))

### Fixed

- **別スペースウィンドウの終了操作**: 同一アプリの別操作スペースにあるウィンドウを修飾キー + `Q` で閉じた際、一覧から消えるだけで実際には閉じられない不具合と生存判定を修正 ([PR #82](https://github.com/sawarame/Wintch/pull/82), [Issue #81](https://github.com/sawarame/Wintch/issues/81))

## [v0.4.9] - 2026-11-28

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.9) | Tag: `v0.4.9`）

### Fixed

- **ウィンドウキャプチャ**: フルスクリーン等の操作スペース切替後に全面透明な画像がキャッシュへ上書きされ、サムネイルが空枠になる不具合を修正 ([PR #76](https://github.com/sawarame/Wintch/pull/76), [Issue #75](https://github.com/sawarame/Wintch/issues/75))

## [v0.4.8] - 2026-11-27

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.8) | Tag: `v0.4.8`）

### Added

- **ウィンドウキャプチャ更新**: キャプチャ表示型（通常スイッチャー・検索ランチャー）で起動直後の全ウィンドウ一括取得と、イベント駆動および定期バックグラウンド更新を追加 ([PR #74](https://github.com/sawarame/Wintch/pull/74), [Issue #73](https://github.com/sawarame/Wintch/issues/73))

## [v0.4.7] - 2026-11-27

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.7) | Tag: `v0.4.7`）

### Fixed

- **パネルサイズ計算**: v0.4.6 での `NSHostingView.sizingOptions` 無効化に起因して、スイッチャーおよび検索ランチャーの初期表示時にパネル枠が見切れる不具合を修正 ([PR #72](https://github.com/sawarame/Wintch/pull/72), [Issue #71](https://github.com/sawarame/Wintch/issues/71))

## [v0.4.6] - 2026-11-26

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.6) | Tag: `v0.4.6`）

### Fixed

- **検索ランチャー／パネルリサイズ**: 検索ランチャーでの日本語 IME 変換中などに発生する SwiftUI レイアウト・リサイズの無限ループを防止 ([PR #70](https://github.com/sawarame/Wintch/pull/70), [Issue #69](https://github.com/sawarame/Wintch/issues/69))

## [v0.4.5] - 2026-11-26

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.5) | Tag: `v0.4.5`）

### Added

- **ウィンドウキャプチャ事前取得**: キャプチャ表示型で未フォーカス・別操作スペース向けサムネイルのイベント駆動による事前取得および継続取得を追加 ([PR #68](https://github.com/sawarame/Wintch/pull/68), [Issue #67](https://github.com/sawarame/Wintch/issues/67))
- **紹介ページ（GitHub Pages）**: 外部依存ゼロ・5 言語対応のアプリ紹介ランディングページを `docs/` 配下に追加 ([PR #64](https://github.com/sawarame/Wintch/pull/64), [Issue #61](https://github.com/sawarame/Wintch/issues/61))

### Fixed

- **ウィンドウ終了時のローディング制御**: 修飾キー + `Q` によるウィンドウ／アプリ終了に時間がかかる場合、終了完了までローディング表示を維持し、完了後にリアルタイムで一覧から除外するよう修正 ([PR #66](https://github.com/sawarame/Wintch/pull/66), [Issue #65](https://github.com/sawarame/Wintch/issues/65))

## [v0.4.3] - 2026-11-25

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.3) | Tag: `v0.4.3`）

### Changed

- **メニューバー表示設定**: メニューバーのドロップダウンメニューで、通常スイッチャーと検索ランチャーの表示設定・グルーピング設定の入り口（サブメニュー）を個別に分離 ([PR #63](https://github.com/sawarame/Wintch/pull/63), [Issue #59](https://github.com/sawarame/Wintch/issues/59))

## [v0.4.2] - 2026-11-25

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.2) | Tag: `v0.4.2`）

### Changed

- **一覧パネルの横幅拡大**: 検索ランチャーおよび通常スイッチャー一覧の横幅を拡大し、長いウィンドウタイトル・アプリ名・サムネイル付き行の視認性を向上 ([PR #62](https://github.com/sawarame/Wintch/pull/62), [Issue #60](https://github.com/sawarame/Wintch/issues/60))

## [v0.4.1] - 2026-11-24

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.1) | Tag: `v0.4.1`）

### Added

- **終了処理中スピナー**: 修飾キー + `Q` でウィンドウ／アプリを閉じる際、完了まで対象項目に円形スピナーアニメーションを表示する機能を追加 ([PR #58](https://github.com/sawarame/Wintch/pull/58), [Issue #55](https://github.com/sawarame/Wintch/issues/55))

### Changed

- **パネル配置と一覧表示範囲**: 通常スイッチャーおよび検索ランチャーの表示位置をディスプレイ上部寄りに調整し、ディスプレイサイズに応じて一覧の最大表示範囲を拡大 ([PR #57](https://github.com/sawarame/Wintch/pull/57), [Issue #56](https://github.com/sawarame/Wintch/issues/56))

## [v0.4.0] - 2026-11-23

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.4.0) | Tag: `v0.4.0`）

### Added

- **自動バージョンアップ**: 外部依存ゼロで動作するオプトインの起動時自動アップデート確認、設定画面からの手動確認、更新確認ダイアログ、およびコード署名・Team ID 検証付きの安全なアプリ内更新機能を追加 ([PR #54](https://github.com/sawarame/Wintch/pull/54), [Issue #52](https://github.com/sawarame/Wintch/issues/52))
- **多言語対応（5 言語）**: 日本語・英語・中国語（簡体字／繁体字）・韓国語の UI ローカライズ、設定画面「一般」からの再起動不要な即時言語切替、および中国語・韓国語 macOS 環境での「ウィンドウ」メニュー認識を追加 ([PR #53](https://github.com/sawarame/Wintch/pull/53), [Issue #50](https://github.com/sawarame/Wintch/issues/50))
- **アプリ別グルーピング**: 通常スイッチャーおよび検索ランチャーの双方に、ウィンドウをアプリケーション単位でまとめるグルーピング表示機能（それぞれ独立した ON/OFF 設定対応）を追加 ([PR #51](https://github.com/sawarame/Wintch/pull/51), [Issue #49](https://github.com/sawarame/Wintch/issues/49))

## [v0.3.0] - 2026-11-22

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.3.0) | Tag: `v0.3.0`）

### Added

- **検索ランチャーの表示形式選択**: 検索ランチャーでも「リスト型」と「キャプチャ表示型」を通常スイッチャーとは独立して選択・永続化できる機能を追加 ([PR #47](https://github.com/sawarame/Wintch/pull/47), [Issue #45](https://github.com/sawarame/Wintch/issues/45))
- **アイコン型スイッチャー**: 画面収録権限を使わずに大きなアプリアイコンとタイトルをタイル状に並べる通常スイッチャー第 3 の表示形式「アイコン型」を追加 ([PR #46](https://github.com/sawarame/Wintch/pull/46), [Issue #41](https://github.com/sawarame/Wintch/issues/41))
- **メニューバーからの表示形式切替**: メニューバーのドロップダウンメニューから通常スイッチャーの表示形式を直接切り替えられる機能を追加 ([PR #44](https://github.com/sawarame/Wintch/pull/44), [Issue #42](https://github.com/sawarame/Wintch/issues/42))

### Changed

- **設定画面の刷新**: 設定画面を左サイドバー付きの 4 メニュー構成（一般・スイッチャー・ランチャー・システム）へ刷新し、従来の「Wintchについて」独立画面を「システム」メニューへ統合 ([PR #48](https://github.com/sawarame/Wintch/pull/48), [Issue #43](https://github.com/sawarame/Wintch/issues/43))

## [v0.2.8] - 2026-11-21

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.8) | Tag: `v0.2.8`）

### Added

- **DMG リリース配布**: リリースワークフローで Developer ID 署名・Apple 公証・Staple 済みの `.dmg` インストーラー（`Wintch.app` と `/Applications` シンボリックリンク同梱）を生成して GitHub Release へ添付する機能を追加 ([PR #35](https://github.com/sawarame/Wintch/pull/35), [Issue #31](https://github.com/sawarame/Wintch/issues/31))

### Changed

- **ウィンドウ切替の高速化**: `WindowService` の同期 AX IPC 連発を排除し、バックグラウンド処理を並列化して長時間使用時のウィンドウ切替遅延を改善 ([PR #38](https://github.com/sawarame/Wintch/pull/38), [Issue #36](https://github.com/sawarame/Wintch/issues/36))

### Fixed

- **ウィンドウフィルタ（Gemini）**: Gemini アプリ（`com.google.GeminiMacOS`）のウィンドウをすべて閉じた後もスイッチャーおよび検索ランチャーから消えない不具合を修正 ([PR #39](https://github.com/sawarame/Wintch/pull/39), [Issue #37](https://github.com/sawarame/Wintch/issues/37))

## [v0.2.7] - 2026-11-18

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.7) | Tag: `v0.2.7`）

### Fixed

- **閉鎖済みキャッシュウィンドウ除外**: AX 不在かつ生存 `CGWindow` が存在しない閉鎖済みキャッシュウィンドウがスイッチャーへ残存する経路を修正 ([PR #34](https://github.com/sawarame/Wintch/pull/34), [Issue #33](https://github.com/sawarame/Wintch/issues/33))
- **ウィンドウフィルタ（Figma）**: Figma（`com.figma.Desktop`）の全ウィンドウ閉鎖後に未表示のフローティング補助 `CGWindow` が残留してスイッチャーから消えない問題を修正 ([PR #32](https://github.com/sawarame/Wintch/pull/32), [Issue #30](https://github.com/sawarame/Wintch/issues/30))
- **ウィンドウフィルタ（Chrome）**: Google Chrome で全タブを閉じてウィンドウを閉じた後に空の表示がスイッチャーおよび検索ランチャーに残る不具合を修正 ([PR #29](https://github.com/sawarame/Wintch/pull/29), [Issue #27](https://github.com/sawarame/Wintch/issues/27))

## [v0.2.6] - 2026-11-17

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.6) | Tag: `v0.2.6`）

### Removed

- **権限未許可バナー内の設定リンク**: ホールド式スイッチャーのキャプチャ表示型で画面収録権限が未許可のときに表示されていた操作不能な「設定を開く」リンクボタンを削除 ([PR #24](https://github.com/sawarame/Wintch/pull/24), [Issue #23](https://github.com/sawarame/Wintch/issues/23))

### Fixed

- **一覧スクロール追従**: 検索ランチャーおよびリスト型スイッチャーで候補選択を移動した際にリストが自動スクロール追従しない不具合を修正 ([PR #26](https://github.com/sawarame/Wintch/pull/26), [Issue #25](https://github.com/sawarame/Wintch/issues/25))
- **アクセシビリティ権限誘導ダイアログ**: 補足説明文が途中で省略記号（`...`）になって途切れるレイアウト不具合を修正 ([PR #22](https://github.com/sawarame/Wintch/pull/22), [Issue #19](https://github.com/sawarame/Wintch/issues/19))

## [v0.2.5] - 2026-11-17

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.5) | Tag: `v0.2.5`）

### Fixed

- **設定画面の最前面表示**: メニューバー起点で開いた設定画面等が他アプリウィンドウの背後に隠れてしまう不具合を修正 ([PR #21](https://github.com/sawarame/Wintch/pull/21), [Issue #18](https://github.com/sawarame/Wintch/issues/18))
- **キャプチャキャッシュ整合性**: キャプチャ表示型スイッチャーの長時間利用時に取得済みサムネイルが消失する不具合を修正し、キャッシュ整合性を改善 ([PR #20](https://github.com/sawarame/Wintch/pull/20), [Issue #16](https://github.com/sawarame/Wintch/issues/16))
- **セキュア入力対応**: ブラウザのパスワード入力欄などセキュア入力フォーカス中にショートカットが起動不能になる問題を、Carbon ホットキー（`RegisterEventHotKey`）併用と一時アクティブ化で修正 ([PR #17](https://github.com/sawarame/Wintch/pull/17), [Issue #15](https://github.com/sawarame/Wintch/issues/15))

## [v0.2.4] - 2026-11-16

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.4) | Tag: `v0.2.4`）

### Fixed

- **Chrome 複数ウィンドウ切替**: Google Chrome で複数ウィンドウを開いている際の補助 `CGWindow` 誤紐付けと別操作スペースへの遷移失敗を修正 ([PR #14](https://github.com/sawarame/Wintch/pull/14), [Issue #13](https://github.com/sawarame/Wintch/issues/13))

## [v0.2.3] - 2026-11-16

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.3) | Tag: `v0.2.3`）

### Fixed

- **検索ランチャー起動クラッシュと開発版分離**: 検索ランチャーから未起動アプリを起動した直後に発生する MainActor クラッシュを修正し、ローカル開発ビルドを `Wintch_dev`（`dev.wintch.Wintch.dev`）として配布版（`Wintch`）と識別・共存できるよう分離 ([PR #12](https://github.com/sawarame/Wintch/pull/12))

## [v0.2.2] - 2026-11-15

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.2) | Tag: `v0.2.2`）

### Added

- **ウィンドウ 0 件時の検索ランチャー起動**: 開いている通常ウィンドウが 0 件の状態でも検索ランチャーを起動してアプリ起動ランチャーとして利用できるよう対応し、最後のウィンドウを閉じた後もパネルを維持するよう改善 ([PR #11](https://github.com/sawarame/Wintch/pull/11))

## [v0.2.1] - 2026-11-15

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.1) | Tag: `v0.2.1`）

### Changed

- **検索ランチャー UX 改善**: 検索ランチャー起動時の初期フォーカスを 1 番目に変更し、検索入力欄プレースホルダーの視認性を改善 ([PR #9](https://github.com/sawarame/Wintch/pull/9))

### Fixed

- **アプリ別ウィンドウプロファイル導入**: アプリ別ウィンドウプロファイル機構を導入し、macOS 標準「メモ」アプリ等で発生する非表示補助ウィンドウの重複表示を除外 ([PR #10](https://github.com/sawarame/Wintch/pull/10))

## [v0.2.0] - 2026-11-15

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.2.0) | Tag: `v0.2.0`）

### Added

- **キャプチャ表示型スイッチャー**: 通常スイッチャーにオプトインの「キャプチャ表示型（`ScreenCaptureKit` によるメモリ内サムネイルプレビュー）」を追加し、別操作スペースを含む同一アプリの複数ウィンドウ対応を強化 ([PR #8](https://github.com/sawarame/Wintch/pull/8))
- **検索ランチャーのアプリ起動候補**: 検索ランチャーで検索語を入力した際、既存ウィンドウ候補の下部に未表示のインストール済みアプリを起動候補として併用表示する機能を追加 ([PR #7](https://github.com/sawarame/Wintch/pull/7))
- **ウィンドウ／アプリ終了操作**: 通常スイッチャーおよび検索ランチャーから選択中のウィンドウ（同アプリ最後の 1 枚ならアプリ本体）をスイッチャー修飾キー + `Q` で閉じられる機能を追加 ([PR #6](https://github.com/sawarame/Wintch/pull/6))

## [v0.1.1] - 2026-11-15

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.1.1) | Tag: `v0.1.1`）

### Added

- **検索ランチャー内の通常ショートカット移動**: 検索ランチャー起動中に通常スイッチャーのショートカット（順方向／逆方向）で候補を「次へ」「前へ」循環移動できるよう対応 ([PR #4](https://github.com/sawarame/Wintch/pull/4), [PR #5](https://github.com/sawarame/Wintch/pull/5))

## [v0.1.0] - 2026-11-14

> **Status**: Released（[GitHub Release](https://github.com/sawarame/Wintch/releases/tag/v0.1.0) | Tag: `v0.1.0`）

### Added

- **リリース基盤とバージョン確認**: セマンティックバージョニング（`VERSION`）の一元管理、GitHub Actions による自動テスト・タグリリース公開ワークフロー、およびメニューバーからの「Wintchについて」画面を追加 ([PR #3](https://github.com/sawarame/Wintch/pull/3))
- **検索ランチャーとショートカットレコーダー**: トグル式のウィンドウ検索ランチャーモード（デフォルト `Option + Space`、スペース区切り AND ファジー検索）およびキャプチャ式ショートカット設定（双方向競合防止付き）を追加 ([PR #2](https://github.com/sawarame/Wintch/pull/2))
- **Wintch MVP 初回実装**: macOS 14.0+ 向け軽量ウィンドウ単位スイッチャー（デフォルト `Option + Tab`、画面収録権限不要のリスト表示、複数スペース横断切り替え、MRU＋Z オーダーソート、メニューバー常駐、`scripts/build-app.sh`、ユニットテストおよびドキュメント）を実装 ([PR #1](https://github.com/sawarame/Wintch/pull/1))

[Unreleased]: https://github.com/sawarame/Wintch/compare/v0.7.0...HEAD
[v0.7.0]: https://github.com/sawarame/Wintch/compare/v0.6.12...v0.7.0
[v0.6.12]: https://github.com/sawarame/Wintch/compare/v0.6.11...v0.6.12
[v0.6.11]: https://github.com/sawarame/Wintch/compare/v0.6.10...v0.6.11
[v0.6.10]: https://github.com/sawarame/Wintch/compare/v0.6.9...v0.6.10
[v0.6.9]: https://github.com/sawarame/Wintch/compare/v0.6.8...v0.6.9
[v0.6.8]: https://github.com/sawarame/Wintch/compare/v0.6.7...v0.6.8
[v0.6.7]: https://github.com/sawarame/Wintch/compare/v0.6.6...v0.6.7
[v0.6.6]: https://github.com/sawarame/Wintch/compare/v0.6.5...v0.6.6
[v0.6.5]: https://github.com/sawarame/Wintch/compare/v0.6.4...v0.6.5
[v0.6.4]: https://github.com/sawarame/Wintch/compare/v0.6.3...v0.6.4
[v0.6.3]: https://github.com/sawarame/Wintch/compare/v0.6.2...v0.6.3
[v0.6.2]: https://github.com/sawarame/Wintch/compare/v0.6.1...v0.6.2
[v0.6.1]: https://github.com/sawarame/Wintch/compare/v0.6.0...v0.6.1
[v0.6.0]: https://github.com/sawarame/Wintch/compare/v0.5.6...v0.6.0
[v0.5.6]: https://github.com/sawarame/Wintch/compare/v0.5.5...v0.5.6
[v0.5.5]: https://github.com/sawarame/Wintch/compare/v0.5.4...v0.5.5
[v0.5.4]: https://github.com/sawarame/Wintch/compare/v0.5.3...v0.5.4
[v0.5.3]: https://github.com/sawarame/Wintch/compare/v0.5.2...v0.5.3
[v0.5.2]: https://github.com/sawarame/Wintch/compare/v0.5.1...v0.5.2
[v0.5.1]: https://github.com/sawarame/Wintch/compare/v0.5.0...v0.5.1
[v0.5.0]: https://github.com/sawarame/Wintch/compare/v0.4.9...v0.5.0
[v0.4.9]: https://github.com/sawarame/Wintch/compare/v0.4.8...v0.4.9
[v0.4.8]: https://github.com/sawarame/Wintch/compare/v0.4.7...v0.4.8
[v0.4.7]: https://github.com/sawarame/Wintch/compare/v0.4.6...v0.4.7
[v0.4.6]: https://github.com/sawarame/Wintch/compare/v0.4.5...v0.4.6
[v0.4.5]: https://github.com/sawarame/Wintch/compare/v0.4.3...v0.4.5
[v0.4.3]: https://github.com/sawarame/Wintch/compare/v0.4.2...v0.4.3
[v0.4.2]: https://github.com/sawarame/Wintch/compare/v0.4.1...v0.4.2
[v0.4.1]: https://github.com/sawarame/Wintch/compare/v0.4.0...v0.4.1
[v0.4.0]: https://github.com/sawarame/Wintch/compare/v0.3.0...v0.4.0
[v0.3.0]: https://github.com/sawarame/Wintch/compare/v0.2.8...v0.3.0
[v0.2.8]: https://github.com/sawarame/Wintch/compare/v0.2.7...v0.2.8
[v0.2.7]: https://github.com/sawarame/Wintch/compare/v0.2.6...v0.2.7
[v0.2.6]: https://github.com/sawarame/Wintch/compare/v0.2.5...v0.2.6
[v0.2.5]: https://github.com/sawarame/Wintch/compare/v0.2.4...v0.2.5
[v0.2.4]: https://github.com/sawarame/Wintch/compare/v0.2.3...v0.2.4
[v0.2.3]: https://github.com/sawarame/Wintch/compare/v0.2.2...v0.2.3
[v0.2.2]: https://github.com/sawarame/Wintch/compare/v0.2.1...v0.2.2
[v0.2.1]: https://github.com/sawarame/Wintch/compare/v0.2.0...v0.2.1
[v0.2.0]: https://github.com/sawarame/Wintch/compare/v0.1.1...v0.2.0
[v0.1.1]: https://github.com/sawarame/Wintch/compare/v0.1.0...v0.1.1
[v0.1.0]: https://github.com/sawarame/Wintch/releases/tag/v0.1.0
