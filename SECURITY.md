# Security Policy

[English](#english) | [日本語](#日本語)

---

## English

### Supported Versions

Security fixes are provided for the latest stable release of **Wintch**. Please update to the latest version before reporting an issue.

| Version | Supported |
| --- | :---: |
| Latest release (`0.6.x`) | Yes |
| Older releases (`< 0.6.0`) | No |

### Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub Issues, Discussions, or Pull Requests.

Instead, please report them privately using GitHub's **[Private Vulnerability Reporting (Security Advisories)](https://github.com/sawarame/Wintch/security/advisories/new)** on this repository.

When submitting a report, please include as much of the following information as possible:

* **Wintch version** and installation method (Homebrew Cask, DMG/ZIP, or local build)
* **macOS version** and architecture (Apple Silicon / Intel)
* **Clear reproduction steps** or a minimal proof of concept
* **Potential impact** (e.g., permission handling, update verification, local privilege or data exposure)

#### Response Process

* Reports are reviewed on a best-effort basis by the maintainer, typically acknowledged within **5 business days**.
* Confirmed vulnerabilities will be patched and disclosed responsibly once a fix is released.

### Security & Privacy Design

Wintch is designed around a **Least Privilege & Opt-In** architecture:

* **No Screen Recording by Default:** List, Icon, and List Search Launcher modes require only macOS **Accessibility** permission and never request Screen Recording permission.
* **In-Memory Only Opt-In Captures:** When you explicitly enable **Capture View** or **Stage Manager** style, window thumbnails (`ScreenCaptureKit`) are held strictly in an in-memory temporary LRU cache—never written to disk, logged, or transmitted over the network.
* **Zero External Dependencies & No Private APIs:** Built exclusively with Apple's standard frameworks (Swift 6.0 / SwiftUI).
* **Signed & Apple-Notarized Distribution:** Official `.app` and `.dmg` releases are signed with a Developer ID certificate and notarized by Apple.
* **Verified In-App Updates (Opt-In) & Zero Telemetry:** Wintch sends no analytics or telemetry. Optional update checks query GitHub Releases only, and in-app updates verify code signatures, Team ID, and artifact integrity before applying updates.

---

## 日本語

### サポート対象バージョン

セキュリティ修正は **Wintch** の最新安定版リリースに対して提供されます。報告前に最新版へ更新されているかご確認ください。

| バージョン | サポート状況 |
| --- | :---: |
| 最新安定版（`0.6.x`） | サポート対象 |
| 旧バージョン（`0.6.0` 未満） | サポート対象外 |

### 脆弱性の報告方法

セキュリティ上の脆弱性については、公開の GitHub Issue・Discussion・Pull Request には投稿**しないでください**。

本リポジトリの GitHub **[Private Vulnerability Reporting（Security Advisories）](https://github.com/sawarame/Wintch/security/advisories/new)** から非公開でご報告ください。

報告の際は、可能な範囲で以下の情報を含めていただけると迅速に調査できます。

* **Wintch のバージョン**および導入方法（Homebrew Cask / DMG・ZIP / ローカルビルド）
* **macOS のバージョン**およびアーキテクチャ（Apple Silicon / Intel）
* **具体的な再現手順**または最小限の検証手順
* **想定される影響**（権限管理・アップデート検証・ローカルデータ露出など）

#### 対応方針

* 報告はメンテナがベストエフォートで確認し、通常 **5 営業日以内** を目安に受領確認を行います。
* 脆弱性が確認された場合は修正リリースを作成したうえで、責任ある開示（Coordinated Disclosure）を行います。

### セキュリティおよびプライバシー設計

Wintch は **最小権限およびオプトインの原則** に基づいて設計されています。

* **標準では画面収録権限を使用しない:** リスト型・アイコン型・リスト型検索ランチャーでは macOS「アクセシビリティ」権限のみで動作し、画面収録権限を一切要求しません。
* **オプトインキャプチャのメモリ限定保持:** 「キャプチャ表示型」または「ステージマネージャ型」を明示的に有効化した場合でも、`ScreenCaptureKit` で取得したサムネイルはメモリ内の一時 LRU キャッシュのみで保持し、ディスク保存・ログ出力・外部送信を行いません。
* **外部依存ゼロ・非公開 API ゼロ:** サードパーティライブラリおよび非公開 API を一切使用せず、Apple 標準フレームワーク（Swift 6.0 / SwiftUI）のみで構成しています。
* **Developer ID 署名＆Apple 公証済み配布:** 配布版の `.app` / `.dmg` は Developer ID 署名および Apple 公証を完了しています。
* **署名検証付きアップデート（任意）＆テレメトリゼロ:** アナリティクスや利用状況の送信は一切行いません。任意のアップデート確認は GitHub Releases のみを参照し、アプリ内更新前にコード署名・Team ID・整合性を検証します。
