<p align="center">
  <img src="Assets/AppIcon.png" width="128" alt="Leaf app icon">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  A leaf-themed native Mac maintenance app.
</p>

<p align="center">
  <a href="docs/README.zh-CN.md">简体中文</a> ·
  <a href="docs/README.zh-Hant.md">繁體中文</a> ·
  <a href="docs/README.de.md">Deutsch</a> ·
  <a href="docs/README.fr.md">Français</a> ·
  <a href="docs/README.ja.md">日本語</a> ·
  <a href="docs/README.ko.md">한국어</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/download/v0.1.0/Leaf-0.1.0.dmg">
    <img src="https://img.shields.io/badge/Download-Leaf%20v0.1.0%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Download Leaf DMG">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="Latest Release">
  </a>
</p>

---

Leaf is a native macOS utility for cleaning caches, reviewing installed software, running maintenance tasks, mapping disk usage, and watching live system status. The interface follows the system language by default and can be switched in Settings.

## Download

- **Direct download**: [Leaf-0.1.0.dmg](https://github.com/Hisn00w/Leaf/releases/download/v0.1.0/Leaf-0.1.0.dmg) (macOS 14+)
- **All releases**: [GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)

Open the `.dmg` and drag `Leaf.app` into **Applications**. Because current releases are ad-hoc signed, if macOS blocks the first launch, run:

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

## Features

| Area | What it does |
| --- | --- |
| **Clean** | Scan app, browser, developer, and log caches. Review items, skip occupied files, exclude paths, then move approved items to Trash. AI care lives here as a dedicated scan for Claude file sessions and related leftovers. |
| **Software** | List installed apps with bundle and data sizes, search and sort, and run reviewed batch Trash operations. Check Homebrew Formula/Cask updates (with version ignores) and Sparkle feeds. An App Store Updates link does not install updates. |
| **Optimize** | Four maintenance adapters: Quick Look services/thumbnails, invalid preferences, and broken user-command links. Tasks are off by default, run in sequence, and report per-item results. |
| **Disk** | Scan a selected folder or known root. Show progressive results, largest files, capacity-sized leaves, drill-down, adjacent file lists, path actions, and reviewed Trash. |
| **Status** | Live CPU, memory, disk, network, battery, and process readings. The menu bar can show charge, health, and cycle count. A battery page draws a live power-split diagram (adapter → battery/system → CPU/other). |
| **History** | Local activity timeline for cleanup and maintenance runs. |
| **Settings** | Language, launch at login, menu icon/metrics, tool preferences, permissions, exclusions, local diagnostic export, and About. |

Menu-bar extras include timed or indefinite keep-awake, a screen-cleaning overlay that blocks input, and removable-volume ejection.

## Requirements

- macOS 14 or later
- Xcode Command Line Tools
- Apple Silicon or Intel Mac that can run the packaged app

## Build and package

```sh
./scripts/package-app.sh
```

The script generates `Assets/AppIcon.icns`, builds Leaf, writes `dist/Leaf.app` with an ad-hoc local signature, and creates `dist/Leaf.app.zip`.

Debug build:

```sh
swift build
swift test
```

### Signing and distribution

```sh
./scripts/package-dmg.sh              # build + dist/Leaf-<version>.dmg
./scripts/package-dmg.sh --no-build   # repackage the existing dist/Leaf.app
./scripts/install-local.sh --launch   # build and install into /Applications
```

Without an Apple Developer certificate the build is ad-hoc signed, which is fine on the Mac that compiled it. As soon as the DMG travels through a browser, a chat app, or AirDrop it carries `com.apple.quarantine`, and other Macs show "Apple could not verify Leaf is free of malware" and refuse a normal double-click.

The image ships a `如何打开 HOW-TO-OPEN.txt` note, and any copy can be repaired in one step:

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

To remove the prompt entirely you need a paid Apple Developer Program membership, a **Developer ID Application** certificate, and notarization:

```sh
# once, stores credentials in the login keychain
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <app-specific-password>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

With an identity set, both scripts sign with the hardened runtime and a secure timestamp; with a notary profile the image is submitted to Apple, stapled, and validated. Nothing changes for a plain local build.

## Language

Leaf includes Simplified Chinese, Traditional Chinese, English, German, French, Japanese, and Korean. It follows the macOS language by default (`zh-Hans`, `zh-Hant`, `en`, `de`, `fr`, `ja`, `ko`) and can be switched in Settings.

Navigation, activity labels, and shared status messages live in `Sources/Leaf/Localization.swift` and `Sources/Leaf/Localization+LanguageTables.swift`. Interface phrases that are not in that catalog yet fall back to English.

## Issues and pull requests

Bug reports and feature requests use the forms in `.github/ISSUE_TEMPLATE/`.

- [Bug report](.github/ISSUE_TEMPLATE/bug_report.yml): what happened, the steps that reproduce it, the area (Clean, Software, Optimize, Disk, Status, Menu bar, Settings, or Other), the Leaf version, the macOS version, and whether the Mac is Apple silicon or Intel. Leave out chat contents, secrets, usernames inside file paths, and private diagnostics.
- [Feature request](.github/ISSUE_TEMPLATE/feature_request.yml): the problem, the proposed change, and the area. Cleanup, uninstall, and disk tidy should keep moving files to the Trash and should ask for confirmation first.

Pull requests fill in [the pull request template](.github/pull_request_template.md). Include a short summary and link the issue when there is one (`Fixes #12`). Name the area, whether the change is user-visible, and how you verified it (`swift test`, `swift build`, and `./scripts/package-app.sh` when signing, the menu bar, or login items are involved). New interface strings stay keyed from Simplified Chinese, with English and Traditional Chinese translations; keep `%@`, `%d`, and `%.0f` in the same kinds and order.

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/): `type(scope): description`, for example `fix(clean): move the selected cache to the Trash`. Do not commit `.build/`, `dist/`, or secrets.

## License

Leaf is licensed under the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0). You may use, modify, and share it for noncommercial purposes. Commercial use by individuals or companies is not permitted. The full text is in [LICENSE](LICENSE).

## Current limits

A successful package build does not mean every maintenance recipe is finished.

- Charging pause is display-only until a signed privileged helper exists.
- Adaptive fan and battery policies, full background-item/admin control, and multi-source update installation are incomplete.
- AI database and worktree maintenance stays read-only; file-session age filtering is review-based.
- Configurable shortcuts and alerts are not implemented. Gatekeeper prompts stay until a Developer ID certificate and notarization profile are supplied to the packaging scripts.
