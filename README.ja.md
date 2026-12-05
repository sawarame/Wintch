<p align="center">
  <img src="docs/assets/app-icon.svg" alt="Wintch アプリアイコン" width="96" height="96" />
</p>

<h1 align="center">Wintch</h1>

<p align="center">
  <strong>画面収録権限なしで、macOS のウィンドウをスペース横断で瞬時に切り替え。</strong><br />
  Swift 6.0 / SwiftUI で構築された、軽量・最小権限のウィンドウ単位スイッチャー＆検索ランチャー。
</p>

<p align="center">
  <a href="https://github.com/sawarame/Wintch/releases/latest">
    <img src="https://img.shields.io/github/v/release/sawarame/Wintch?display_name=tag&amp;style=flat-square" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-blue?style=flat-square" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%2F%20Intel-black?style=flat-square" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&amp;logo=swift&amp;logoColor=white" alt="Swift 6.0" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-green?style=flat-square" alt="MIT License" />
  </a>
</p>

<p align="center">
  <a href="README.md">English</a> | <strong>日本語</strong> | <a href="https://wintch.sawara.me/?lang=ja">公式サイト＆インタラクティブデモ</a> | <a href="CHANGELOG.md">変更履歴</a>
</p>

---

**Wintch**（Window + Switch）は、macOS 標準の `Command + Tab` では届かない「同じアプリの複数ウィンドウ」を含め、操作スペース（仮想デスクトップ）やマルチディスプレイを横断して目的のウィンドウへ瞬時に切り替えられる、シンプルで軽量な**ウィンドウ単位スイッチャー＆検索ランチャー**です。

多くの macOS 向けウィンドウスイッチャーと異なり、**Wintch は標準状態で画面収録権限を一切要求しません**。リスト型・アイコン型・リスト型検索ランチャーはアクセシビリティ API（`AXUIElement`）とウィンドウメタデータのみで動作し、サムネイルプレビュー（キャプチャ表示型・ステージマネージャ型）は**明示的なオプトイン方式**かつメモリ限定キャッシュで安全に利用できます。

```bash
brew install --cask sawarame/tap/wintch
```

> **ブラウザで操作感を試せます:** 通常スイッチャー 4 形式・検索ランチャー 3 形式・設定画面のインタラクティブデモを **[wintch.sawara.me](https://wintch.sawara.me/?lang=ja)** で公開しています。

---

## Wintch の強み

| 特徴 | Wintch ならではの違い |
| --- | --- |
| **最小権限＆オプトイン原則** | 標準のリスト型・アイコン型・リスト型検索ランチャーでは画面収録権限が不要。オプトインのサムネイル（`ScreenCaptureKit`）もメモリ内キャッシュのみで、ディスク保存や外部送信は一切行いません。 |
| **スイッチャー 4 形式 × ランチャー 3 形式** | **リスト型**・**アイコン型**・**キャプチャ表示型**・**ステージマネージャ型**（左端 3D パース表示）を、スイッチャーと検索ランチャーそれぞれで独立して選択できます。 |
| **ファイルドラッグ中の `Tab` 単独起動** | マウスやトラックパッドでファイルを掴んだまま、修飾キーなしで `Tab` を押すだけでスイッチャーを起動。ドラッグを離さず目的ウィンドウを前面へ出してそのままドロップできます。 |
| **ウィンドウ検索＆アプリ起動を 1 パネルで** | スペース区切り AND ファジー検索・一致ハイライト・日本語 IME 変換保護に対応。未起動アプリも下部の「アプリを起動」欄からそのまま立ち上げられます。 |
| **通知バッジ＆アプリ別グルーピング** | アクセシビリティ権限のみで Dock の通知バッジを表示。アプリごとのグルーピング枠（ON/OFF 独立切替）で複数ウィンドウもすっきり整理できます。 |
| **純ネイティブ・署名＆公証済み** | Swift 6.0 / SwiftUI の Universal Binary（Apple Silicon / Intel）、**外部依存ゼロ**・**非公開 API ゼロ**、Developer ID 署名・Apple 公証済みです。 |

---

## 表示形式一覧

通常スイッチャーと検索ランチャーそれぞれで、設定画面（`⌘ + ,`）またはメニューバーから独立して表示形式・アプリグルーピングを切り替えられます。

| 表示形式 | 通常スイッチャー（`⌥ + Tab`） | 検索ランチャー（`⌥ + Space`） | 画面収録権限 | 概要 |
| --- | :---: | :---: | :---: | --- |
| **リスト型** *(デフォルト)* | 対応 | 対応 | 不要 | アプリアイコン・タイトル・通知バッジを縦並び表示。グルーピング ON 時はアプリ見出し付きセクション表示。 |
| **アイコン型** | 対応 | — | 不要 | macOS 標準 `⌘ + Tab` 風のコンパクトな固定タイルグリッド。複数ウィンドウのアプリは透過背面枠で整理。 |
| **キャプチャ表示型** *(任意)* | 対応 | 対応 | 任意 | 実際のウィンドウサムネイルを表示（スイッチャーは `Alt + Tab` 風カードグリッド、ランチャーは `80×50pt` 小型サムネイル付きリスト）。 |
| **ステージマネージャ型** *(任意)* | 対応 | 対応 | 任意 | 画面左端の透過グラデーション背景上に 3D パース付きサムネイル・左下アプリアイコン重ね・タイトルカプセルを縦 1 列で浮かせて表示（ランチャー時は独立フロートのガラス調検索バー付き）。 |

*キャプチャ表示型・ステージマネージャ型で画面収録権限が未許可（または失効）の場合でも、macOS ウィンドウ風の静止スケルトンスクリーンを表示して切り替え・検索操作をそのまま継続できます。*

---

## 主な機能

* **通常ウィンドウスイッチャー（デフォルト `Option + Tab`）**
  全操作スペース・全ディスプレイの通常ウィンドウを直近アクティブ順（MRU）で一覧表示し、直前まで使っていたウィンドウを初期選択。アプリごとのグルーピング（デフォルト ON）、Dock 通知バッジ、矢印キー・クリック選択に対応しています。
* **ファイルドラッグ中の `Tab` キー単独起動**
  Finder 等からファイルをドラッグ中に修飾キーなしで `Tab`（逆順は `Shift + Tab`）を押すとスイッチャーが開き、`Space` / `Return` でドラッグ状態を維持したまま対象ウィンドウを前面化できます。テキスト選択ドラッグや通常の `Tab` 入力には干渉しません。
* **検索ランチャー＆アプリ起動（デフォルト `Option + Space`）**
  トグル式の検索欄からアプリ名・ウィンドウタイトル・日英別名（例: `メモ` / `Notes`）をスペース区切り AND のファジー検索で絞り込み、一致箇所をリアルタイムにハイライト。ウィンドウが 0 件の状態でもアプリ起動ランチャーとして使えます。
* **選択中ウィンドウ／アプリのその場終了（デフォルト `Option + Q`）**
  スイッチャー・ランチャー表示中にスイッチャー修飾キー + `Q` を押すと選択中ウィンドウを閉じ（処理中はスピナーを表示）、同アプリ最後の 1 枚ならアプリ本体を通常終了します。未保存確認ダイアログは常に尊重します。
* **メニューバー常駐・セキュア入力対応・5 言語＆安全な自動更新**
  Dock に表示しない常駐アプリ（`LSUIElement`）として動作し、パスワード入力欄等のセキュア入力保護下でも Carbon 代替ホットキー併用により安定起動。再起動不要の **5 言語切替**（日本語・英語・簡体字／繁体字中国語・韓国語）と、オプトインの署名・SHA-256 検証付きアプリ内アップデートに対応しています。

---

## 基本ショートカット一覧

起動ショートカットは設定画面（`⌘ + ,`）から双方向競合防止付きで自由にカスタマイズできます。

| ショートカット | 対象 | 操作 |
| --- | --- | --- |
| `⌥ + Tab` | 通常スイッチャー | ホールド式でスイッチャーを開き次のウィンドウへ移動（修飾キー解放で確定） |
| `⌥ + ⇧ + Tab` | 通常スイッチャー | 逆方向（前のウィンドウ）へ選択を移動 |
| `Tab` / `⇧ + Tab` | ファイルドラッグ中 | ドラッグ中にスイッチャーを起動・選択し、`Space` / `Return` で前面化（`Esc` またはドロップでキャンセル） |
| `⌥ + Space` | 検索ランチャー | トグル式で検索ランチャーを開く／閉じる |
| `↑` / `↓` / `←` / `→` ・ `Ctrl + N` / `P` | 共通 | リスト・ステージマネージャ型の上下、アイコン／キャプチャグリッドの上下左右を移動（ランチャー中は `⌥ + Tab` も可） |
| `⌥ + Q` | 共通 | 選択中のウィンドウを閉じる（同アプリ最後の 1 枚の場合はアプリを通常終了） |
| `Enter` / `Esc` | 共通 | 切り替え・アプリ起動を確定／切り替えずにキャンセル |

---

## インストール方法

### Homebrew でインストール（推奨）

```bash
brew install --cask sawarame/tap/wintch
```

アップデート・アンインストールする場合は以下のコマンドを実行します。

```bash
# 最新版へアップデート
brew upgrade --cask wintch

# アンインストール（設定ファイル・キャッシュも削除する場合は --zap を付与）
brew uninstall --cask wintch
```

### GitHub Releases から手動でインストール

1. [GitHub Releases](https://github.com/sawarame/Wintch/releases/latest) から最新の `Wintch-vX.Y.Z.dmg`（または `Wintch-vX.Y.Z.zip`）をダウンロードします。
2. DMG を開いて `Wintch.app` を `Applications` フォルダへドラッグ＆ドロップし、起動します（ZIP の場合は展開後 `/Applications` へ移動します）。

*（配布版の `.app`・`.dmg` は Developer ID 署名および Apple 公証済みのため、通常の起動で Gatekeeper 警告は表示されません。）*

---

## 動作環境・権限

* **OS**: macOS 14.0 (Sonoma) 以降（Apple Silicon / Intel Universal Binary）
* **必須権限**: macOS「アクセシビリティ」権限
  * 初回起動時の案内に従い、「システム設定 ＞ プライバシーとセキュリティ ＞ アクセシビリティ」から許可します。
* **任意権限**: macOS「画面収録」権限
  * 通常スイッチャーまたは検索ランチャーで「キャプチャ表示型」または「ステージマネージャ型」を選択した場合のみ使用します。リスト型・アイコン型では一切要求・使用しません。
* **ソースビルド要件**: Swift 6.0 以降（Xcode または Apple Command Line Tools）

---

## プロジェクト構成

```text
.
├── Package.swift                   # Swift Package 定義（外部依存ゼロ）
├── VERSION                         # アプリバージョン定義（セマンティックバージョニング）
├── CHANGELOG.md                    # Keep a Changelog 形式の更新履歴（PR/Issue リンク付き）
├── AGENTS.md                       # AI エージェント・開発者向けプロジェクトガイド
├── README.md / README.ja.md        # プロジェクト概要・インストール・開発手順（英語／日本語）
├── .context/                       # 基礎ドキュメント・仕様書正本・憲章
│   ├── constitution.md             # プロジェクト憲章（設計原則・制約）
│   ├── spec.md                     # 全機能の仕様書正本
│   ├── tech_stack.md               # 技術スタック・ディレクトリ構成
│   ├── development.md              # 開発・ビルド・リリースワークフロー
│   └── swift.md                    # Swift 6.0 コーディング規約
├── .github/workflows/release.yml   # テスト・署名・公証・ZIP/DMG リリース・Tap 自動更新
├── docs/                           # 静的紹介ページ＆インタラクティブデモ（wintch.sawara.me）
├── Resources/                      # Info.plist・アプリアイコン／メニューバーアイコン SVG
├── Sources/
│   ├── Wintch/                     # アプリエントリポイント・MenuBarExtra
│   └── WintchCore/
│       ├── App/                    # AppCoordinator（画面・サービス統括）
│       ├── Domain/                 # 純粋ロジック（フィルタ・ソート・検索・レイアウト・通知バッジ等）
│       ├── Services/               # OS API 隔離層（AX / CGWindow / CGEventTap / SCK 等）
│       │   └── Protocols/          # テスト用モック差し替えプロトコル群
│       ├── ViewModels/             # @Observable ViewModel 群
│       └── Views/                  # SwiftUI ビュー & SwitcherPanel (NSPanel)
├── Tests/WintchCoreTests/          # Swift Testing ユニットテスト
└── scripts/
    ├── build-app.sh                # .app バンドル組み立て・バージョン反映・アイコン生成・署名
    └── build-dmg.sh                # .app と /Applications リンク同梱の DMG 生成・署名
```

詳細な設計仕様・原則は [constitution.md](.context/constitution.md) および [spec.md](.context/spec.md) を参照してください。

---

## ローカルでの開発方法

### 1. リポジトリの取得

```bash
git clone https://github.com/sawarame/Wintch.git
cd Wintch
```

### 2. テストの実行

ドメインロジック・ビュー・ViewModel のユニットテストは Swift Testing で記述されています。

```bash
swift test
```

> [!NOTE]
> `TestingMacros` 関連のビルドエラーが出た場合は、Xcode の Developer ディレクトリ指定またはキャッシュクリーンを行ってから再実行してください。
>
> ```bash
> DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
> # または
> swift package clean && swift test
> ```

### 3. `.app` バンドルのビルドと起動

ローカル開発用（Debug）ビルドは配布版と競合しないよう `Wintch_dev.app`（`dev.wintch.Wintch.dev`）として生成されます。

```bash
# Debug ビルド (.build/Wintch_dev.app を生成)
./scripts/build-app.sh

# ローカル開発版を起動
open .build/Wintch_dev.app

# Release ビルド (.build/Wintch.app を生成)
./scripts/build-app.sh release

# Apple Silicon + Intel 対応の Universal Binary でビルドする場合
./scripts/build-app.sh release --universal

# ビルド済み .app バンドルから DMG ディスクイメージを生成する場合
./scripts/build-dmg.sh
```

*（`swift run` 単体では `.app` バンドルや `Info.plist` が構成されないため、動作確認は `./scripts/build-app.sh` 経由で `.build/Wintch_dev.app` を起動してください。）*

### 4. バージョニングと自動リリース（GitHub Actions）

アプリバージョンはリポジトリルートの [`VERSION`](VERSION) ファイルでセマンティックバージョニング（例: `0.6.0`、`0.7.0-beta.1`）により一元管理しています。

* `./scripts/build-app.sh` 実行時に `VERSION` と Git コミット数がバンドル内の `Info.plist`（`CFBundleShortVersionString` / `CFBundleVersion`）へ自動反映されます。
* `main` ブランチで `VERSION` を更新してプッシュすると、[`.github/workflows/release.yml`](.github/workflows/release.yml) が自動テスト・`v<VERSION>` タグ作成・Universal Binary ビルド・Developer ID 署名・Apple 公証・Staple・GitHub Release 公開（`.zip` / `.dmg`）・安定版時の `sawarame/homebrew-tap` 自動更新まで一貫して実行します。

### 5. 再ビルド時のアクセシビリティ権限に関する注意

`./scripts/build-app.sh` ではローカル開発用にアドホック署名（`codesign --force --deep --sign -`）を使用しています。macOS の仕様上、アドホック署名アプリは**ビルドごとの署名ハッシュ（`cdhash`）で権限が識別**されるため、コードを変更して再ビルドすると「システム設定」一覧上は ON に見えても内部的に権限が外れることがあります。

再ビルド後に権限確認画面が表示された場合は、以下の手順で再登録してください。

1. 起動中の `Wintch_dev`（または `Wintch`）を終了する
2. **「システム設定」＞「プライバシーとセキュリティ」＞「アクセシビリティ」** を開く
3. 一覧から **「Wintch_dev」を選択し、「`−`」ボタンで一度削除**する（単なる OFF/ON ではなく削除が必要）
4. 「`＋`」ボタンから `.build/Wintch_dev.app` を追加し直して起動する

---

## ライセンス

[MIT License](LICENSE)
