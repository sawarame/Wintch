<p align="center">
  <img src="docs/assets/app-icon.svg" alt="Wintch App Icon" width="96" height="96" />
</p>

<h1 align="center">Wintch</h1>

<p align="center">
  <strong>Switch individual macOS windows across Spaces — without forcing Screen Recording permission.</strong><br />
  A lightweight, native per-window switcher &amp; search launcher built with Swift 6.0 and SwiftUI.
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
  <strong>English</strong> | <a href="README.ja.md">日本語</a> | <a href="https://wintch.sawara.me/">Website &amp; Interactive Preview</a> | <a href="CHANGELOG.md">Changelog</a>
</p>

---

**Wintch** (*Window + Switch*) solves what macOS's built-in `Command + Tab` cannot: jumping straight to any individual window across Spaces (virtual desktops) and displays, even when an app has multiple windows open.

Unlike many macOS window switchers, **Wintch never requires Screen Recording permission by default**. List, Icon, and Search Launcher modes run strictly on the Accessibility API (`AXUIElement`) and window metadata—and visual thumbnail previews (Capture View & Stage Manager) are **strictly opt-in** with an in-memory temporary cache only.

```bash
brew install --cask sawarame/tap/wintch
```

> **Try it in your browser:** Explore all 4 Switcher styles, the Search Launcher, and Settings interactively at **[wintch.sawara.me](https://wintch.sawara.me/)**.

---

## Why Wintch?

| Highlight | What makes Wintch different |
| --- | --- |
| **Least Privilege & Opt-In Privacy** | Zero Screen Recording permission in default List, Icon, and Search Launcher modes. Opt-in thumbnails (`ScreenCaptureKit`) stay strictly in memory—never written to disk or sent anywhere. |
| **4 Switcher Styles & 3 Launcher Styles** | Choose **List**, **Icon**, **Capture View**, or **Stage Manager** (left-edge 3D-tilted strip) independently for the Switcher and Search Launcher. |
| **File Drag + `Tab` Key** | Holding a file with your mouse or trackpad? Just tap `Tab`—no modifier combo needed—to switch to the destination window and drop without letting go. |
| **Search Windows & Launch Apps Together** | Space-separated AND fuzzy matching across app names and titles with live match highlights, full CJK IME support, and installed app launch candidates below. |
| **Notification Badges & App Grouping** | Displays Dock notification badges (via Accessibility only) and optional per-app grouping frames so multi-window apps stay organized. |
| **Pure Native, Signed & Notarized** | Swift 6.0 + SwiftUI Universal Binary (Apple Silicon & Intel), **zero third-party dependencies**, **zero private APIs**, Developer ID-signed and Apple-notarized. |

---

## Display Styles

Switch styles and per-app grouping independently for the Window Switcher and Search Launcher from Settings (`⌘ + ,`) or the menu bar.

| Style | Window Switcher (`⌥ + Tab`) | Search Launcher (`⌥ + Space`) | Screen Recording Permission | Description |
| --- | :---: | :---: | :---: | --- |
| **List** *(default)* | Yes | Yes | Not required | Fast vertical list with app icons, window titles, notification badges, and optional app section headers. |
| **Icon** | Yes | — | Not required | Compact macOS `⌘ + Tab`-style icon grid with one tile per window and translucent multi-window group frames. |
| **Capture View** *(opt-in)* | Yes | Yes | Optional | Live window thumbnail previews (`Alt + Tab`-style card grid for Switcher; compact `80×50pt` thumbnails for Launcher). |
| **Stage Manager** *(opt-in)* | Yes | Yes | Optional | Left-edge translucent gradient strip with 3D-tilted window thumbnails, lower-left app icon overlays, floating title capsules, and (in Launcher mode) a floating glass search bar. |

*If Screen Recording permission is not granted (or revoked) while using Capture View or Stage Manager, Wintch gracefully renders static macOS-style window skeletons so switching and searching continue without interruption.*

---

## Key Features

* **Window Switcher (`Option + Tab`)**
  Lists every standard window across all Spaces and displays in Most Recently Used (MRU) order—pre-selecting your previous window so a quick tap jumps straight back. Supports app grouping (enabled by default), Dock notification badges, and arrow/click navigation.
* **File Drag + `Tab` Switching**
  While dragging files from Finder or other apps, simply tap `Tab` (or `Shift + Tab`) to open the switcher, choose a target window, and confirm with `Space` or `Return` without breaking the drag session. Never interferes with text selection drags or normal `Tab` input.
* **Search Launcher & App Launcher (`Option + Space`)**
  Toggle a fuzzy-search panel that matches app names, window titles, and localized/English app aliases (e.g., `メモ` / `Notes`) with space-separated AND tokens and live character highlights. Works even with zero open windows to launch installed apps directly.
* **Close Window / Quit App in Place (`Option + Q`)**
  Press your switcher modifier + `Q` directly inside the Switcher or Launcher to close the selected window (with an inline loading spinner)—or gracefully quit the app when closing its last window, always respecting unsaved-changes dialogs.
* **Menu Bar Resident, Secure Input & 5 Languages**
  Lives unobtrusively in the menu bar (`LSUIElement`, no Dock icon), stays responsive inside password fields (Secure Input via Carbon hotkey fallback), supports instant switching across **5 languages** (English, Japanese, Simplified Chinese, Traditional Chinese, Korean), and includes opt-in signature-verified in-app updates.

---

## Default Shortcuts

All activation shortcuts can be customized in Settings (`⌘ + ,`) with bidirectional conflict prevention.

| Shortcut | Scope | Action |
| --- | --- | --- |
| `⌥ + Tab` | Switcher | Hold to open switcher and cycle to the next window (release modifier to confirm) |
| `⌥ + ⇧ + Tab` | Switcher | Cycle backward to the previous window |
| `Tab` / `⇧ + Tab` | File Drag | Open switcher while dragging files; press `Space` / `Return` to bring target forward (`Esc` or drop to cancel) |
| `⌥ + Space` | Launcher | Toggle the Search Launcher open or closed |
| `↑` / `↓` / `←` / `→` · `Ctrl + N` / `P` | Common | Navigate lists, Stage Manager strips, or grids (`⌥ + Tab` also works inside the Launcher) |
| `⌥ + Q` | Common | Close the selected window (or gracefully quit the app on its last window) |
| `Enter` / `Esc` | Common | Confirm selection / cancel without switching |

---

## Installation

### Install via Homebrew (Recommended)

```bash
brew install --cask sawarame/tap/wintch
```

To update or uninstall:

```bash
# Update to the latest version
brew upgrade --cask wintch

# Uninstall (add --zap to also remove preferences and caches)
brew uninstall --cask wintch
```

### Manual Installation from GitHub Releases

1. Download the latest `Wintch-vX.Y.Z.dmg` (or `Wintch-vX.Y.Z.zip`) from the [GitHub Releases](https://github.com/sawarame/Wintch/releases/latest) page.
2. Open the DMG and drag `Wintch.app` into `Applications` (or extract the ZIP and move `Wintch.app` to `/Applications`), then launch it.

*(Distributed `.app` and `.dmg` builds are Developer ID-signed and Apple-notarized, so no Gatekeeper warnings appear on launch.)*

---

## Requirements & Permissions

* **OS**: macOS 14.0 (Sonoma) or later (Apple Silicon & Intel Universal Binary)
* **Required Permission**: macOS **Accessibility** permission
  * On first launch, Wintch guides you to enable access in **System Settings > Privacy & Security > Accessibility**.
* **Optional Permission**: macOS **Screen Recording** permission
  * Only used if you opt into **Capture View** or **Stage Manager** in the Window Switcher or Search Launcher. Never requested in List or Icon modes.
* **For Building from Source**: Swift 6.0 or later (Xcode or Apple Command Line Tools)

---

## Project Structure

```text
.
├── Package.swift                   # Swift Package definition (zero external dependencies)
├── VERSION                         # App version definition (Semantic Versioning)
├── CHANGELOG.md                    # Keep a Changelog history with PR/Issue links
├── AGENTS.md                       # Project guide for AI agents and developers
├── README.md / README.ja.md        # Project overview, installation & development (EN / JA)
├── .context/                       # Canonical specifications, constitution & dev guides
│   ├── constitution.md             # Project constitution (design principles & constraints)
│   ├── spec.md                     # Canonical specification for all features
│   ├── tech_stack.md               # Tech stack and directory structure
│   ├── development.md              # Development, build, and release workflow
│   └── swift.md                    # Swift 6.0 coding conventions
├── .github/workflows/release.yml   # Automated tests, signing, notarization, DMG/ZIP & Tap update
├── docs/                           # Static landing page & interactive showcase (wintch.sawara.me)
├── Resources/                      # Info.plist & SVG icon assets (AppIcon / MenuBarIcon)
├── Sources/
│   ├── Wintch/                     # App entry point & MenuBarExtra
│   └── WintchCore/
│       ├── App/                    # AppCoordinator (screen & service coordination)
│       ├── Domain/                 # Pure logic (filtering, sorting, fuzzy search, layouts, badges)
│       ├── Services/               # OS API isolation layer (AX / CGWindow / CGEventTap / SCK)
│       │   └── Protocols/          # Protocols for mock injection in tests
│       ├── ViewModels/             # @Observable ViewModels
│       └── Views/                  # SwiftUI views & SwitcherPanel (NSPanel)
├── Tests/WintchCoreTests/          # Swift Testing unit tests
└── scripts/
    ├── build-app.sh                # Build .app bundle, inject version, generate icons & sign
    └── build-dmg.sh                # Create and sign DMG with .app and /Applications symlink
```

See [constitution.md](.context/constitution.md) and [spec.md](.context/spec.md) for detailed design specifications and project principles.

---

## Local Development

### 1. Clone the Repository

```bash
git clone https://github.com/sawarame/Wintch.git
cd Wintch
```

### 2. Run Tests

Unit tests for domain logic, views, and ViewModels are written with Swift Testing.

```bash
swift test
```

> [!NOTE]
> If you encounter build errors related to `TestingMacros`, specify the Xcode Developer directory or clean the build cache before retrying:
>
> ```bash
> DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
> # or
> swift package clean && swift test
> ```

### 3. Build and Launch the `.app` Bundle

Local development (Debug) builds are output as `Wintch_dev.app` (`dev.wintch.Wintch.dev`) so they can coexist safely with the installed release version.

```bash
# Debug build (generates .build/Wintch_dev.app)
./scripts/build-app.sh

# Launch the local development build
open .build/Wintch_dev.app

# Release build (generates .build/Wintch.app)
./scripts/build-app.sh release

# Build as a Universal Binary (Apple Silicon + Intel)
./scripts/build-app.sh release --universal

# Create a DMG disk image from the built .app bundle
./scripts/build-dmg.sh
```

*(Because running `swift run` directly does not construct an `.app` bundle or `Info.plist`, launch `.build/Wintch_dev.app` via `./scripts/build-app.sh` for verification.)*

### 4. Versioning and Automated Releases (GitHub Actions)

The app version is centrally managed in [`VERSION`](VERSION) using Semantic Versioning (e.g., `0.6.0`, `0.7.0-beta.1`).

* Running `./scripts/build-app.sh` automatically injects `VERSION` and the Git commit count into `Info.plist` (`CFBundleShortVersionString` / `CFBundleVersion`).
* Updating `VERSION` and pushing to `main` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which runs tests, tags `v<VERSION>`, builds a Universal Binary `.app`, signs, notarizes, and staples both `Wintch-v<VERSION>.zip` and `Wintch-v<VERSION>.dmg`, publishes them to GitHub Releases, and—for stable releases—automatically updates `sawarame/homebrew-tap`.

### 5. Note on Accessibility Permissions When Rebuilding

`./scripts/build-app.sh` uses ad-hoc code signing (`codesign --force --deep --sign -`) for local development. Because macOS identifies permissions for ad-hoc signed apps by **each build's code signature hash (`cdhash`)**, rebuilding after code changes can silently invalidate the permission even though it still appears enabled in System Settings.

If the permission prompt appears after rebuilding, re-register the app as follows:

1. Quit the running `Wintch_dev` (or `Wintch`) instance
2. Open **System Settings > Privacy & Security > Accessibility**
3. Select **`Wintch_dev`** in the list and **remove it using the `−` button** (toggling it off and back on is not sufficient)
4. Click the **`＋` button** to re-add `.build/Wintch_dev.app`, then launch it again

---

## License

[MIT License](LICENSE)
