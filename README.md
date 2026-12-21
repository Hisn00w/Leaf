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
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/Download-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Download Leaf DMG">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="Latest Release">
  </a>
</p>

---

Leaf is a native macOS utility for cleaning caches, reviewing installed software, running maintenance tasks, mapping disk usage, and watching live system status. The interface follows the system language by default and can be switched in Settings.

## Download

- **Direct download**: [Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg) (macOS 14+)
- **All releases**: [GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **Current release**: v0.1.5 (build 1005.1).

Open the DMG and drag **Leaf.app** into **Applications**. This build is self-signed and has not been notarized by Apple. Users of v0.1.1 or later can update in **Settings → About Leaf → Check for Leaf updates**.

### Install from Terminal

Run this command for a first-time install:

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

The installer stops if Leaf is already installed or running. Existing installations can update in the app.

## Features

These screenshots use the Forest Dawn theme. The Display controls and Screen tools were captured in Leaf v0.1.2; the other screenshots were captured in Leaf v0.1.1. Select any screenshot to view it at full size.

### Cleanup and storage

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/clean.jpg"><img src="docs/screenshots/clean.jpg" width="100%" alt="Leaf — Cache cleanup"></a>
      <br><strong>Cache cleanup</strong><br>
      Scan app, browser and developer caches alongside logs. Exclude paths you want to keep, then confirm before moving selected files to the Trash.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/disk.jpg"><img src="docs/screenshots/disk.jpg" width="100%" alt="Leaf — Disk space"></a>
      <br><strong>Disk space</strong><br>
      Scan a folder or the whole disk. Larger leaves represent larger items. Open a folder to find the files taking up the most space.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/ai.jpg"><img src="docs/screenshots/ai.jpg" width="100%" alt="Leaf — AI Care"></a>
      <br><strong>AI Care</strong><br>
      Measure local AI tool storage without opening conversation content. Keep all conversations or review older file-based sessions by age.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/wechat.jpg"><img src="docs/screenshots/wechat.jpg" width="100%" alt="Leaf — WeChat cleanup"></a>
      <br><strong>WeChat cleanup</strong><br>
      Review downloaded attachments by file metadata. Nothing starts selected. Leaf skips busy or changed files and leaves chat databases alone.
    </td>
  </tr>
</table>

### Apps and maintenance

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/apps.jpg"><img src="docs/screenshots/apps.jpg" width="100%" alt="Leaf — Uninstall"></a>
      <br><strong>Uninstall</strong><br>
      Search and sort installed apps. Compare each app’s size with its related data and choose what to move to the Trash.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/updates.jpg"><img src="docs/screenshots/updates.jpg" width="100%" alt="Leaf — App updates"></a>
      <br><strong>App updates</strong><br>
      Check compatible Sparkle feeds, open App Store updates or review Homebrew formulae and casks. Skip individual package versions.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/startup.jpg"><img src="docs/screenshots/startup.jpg" width="100%" alt="Leaf — Startup items"></a>
      <br><strong>Startup items</strong><br>
      Inspect launch agents, daemons and embedded helpers. See whether items are registered, running or disabled, then open Login Items to manage them.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/optimize.jpg"><img src="docs/screenshots/optimize.jpg" width="100%" alt="Leaf — Optimize"></a>
      <br><strong>Optimize</strong><br>
      Refresh Quick Look services or rebuild thumbnail caches when previews fail. Run read-only checks for invalid preferences and broken command links.
    </td>
  </tr>
</table>

### Displays and system health

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/display.jpg"><img src="docs/screenshots/display.jpg" width="100%" alt="Leaf — Display controls"></a>
      <br><strong>Display controls</strong><br>
      Compare effective resolution and physical pixels. Adjust scaling, refresh rate, brightness and color on supported built-in and external displays.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/screen.jpg"><img src="docs/screenshots/screen.jpg" width="100%" alt="Leaf — Screen tools"></a>
      <br><strong>Screen tools</strong><br>
      Keep the display awake, inspect solid colors or cycle colors to check stuck pixels. On macOS 27.3+, hiding a protection indicator leaves the underlying app permissions unchanged.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/status.jpg"><img src="docs/screenshots/status.jpg" width="100%" alt="Leaf — Live status"></a>
      <br><strong>Live status</strong><br>
      Track CPU, GPU, memory, storage and network use. Follow power from the charger to the battery and system. Check temperatures, fan speeds, peripheral batteries and running processes.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/activity.jpg"><img src="docs/screenshots/activity.jpg" width="100%" alt="Leaf — Activity log"></a>
      <br><strong>Activity log</strong><br>
      Find cleanup and maintenance runs on the calendar. Compare daily, weekly and cumulative activity, then review the actions and space reclaimed on this Mac.
    </td>
  </tr>
</table>

### Settings and updates

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/general.jpg"><img src="docs/screenshots/general.jpg" width="100%" alt="Leaf — General"></a>
      <br><strong>General</strong><br>
      Choose a language and theme, launch Leaf at login or run it from the menu bar. Choose whether AI Care appears under Clean.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/menu.jpg"><img src="docs/screenshots/menu.jpg" width="100%" alt="Leaf — Menu bar"></a>
      <br><strong>Menu bar</strong><br>
      Pick which processor, memory, disk and network cards appear in the panel. Customize battery information beside the menu bar icon.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/tools.jpg"><img src="docs/screenshots/tools.jpg" width="100%" alt="Leaf — Tool preferences"></a>
      <br><strong>Tool preferences</strong><br>
      Set a timer for screen cleaning, choose what stays awake and decide when fan control returns to macOS. Quick actions also let you eject removable drives.
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/privacy.jpg"><img src="docs/screenshots/privacy.jpg" width="100%" alt="Leaf — Permissions and data"></a>
      <br><strong>Permissions and data</strong><br>
      Review Accessibility and Full Disk Access, open macOS permission settings and exclude specific paths from cleanup.
    </td>
  </tr>
</table>

### Leaf updates and diagnostics

Check for new releases under **Settings → About Leaf** or enable daily checks. Sparkle asks before installing. You can also export a local report containing the system version, metrics and feature status.

[![About Leaf with update and diagnostic controls](docs/screenshots/about.jpg)](docs/screenshots/about.jpg)

## Requirements

- macOS 14 or later
- Xcode Command Line Tools for building from source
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

By default, local builds are ad-hoc signed, which is fine on the Mac that compiled it. As soon as the DMG travels through a browser, a chat app, or AirDrop it carries `com.apple.quarantine`, and other Macs show "Apple could not verify Leaf is free of malware" and refuse a normal double-click.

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

## Publishing Leaf updates

Sparkle reads the [latest appcast](https://github.com/Hisn00w/Leaf/releases/latest/download/appcast.xml). Each stable release must include the universal ZIP and its matching appcast.

Starting with v0.1.5, releases use a fixed self-signed identity. The first update may require renewed privacy consent. The release job requires the encrypted PKCS#12 identity (base64 in `LEAF_SELF_SIGNED_P12`) and `LEAF_SELF_SIGNED_PASSWORD` as Actions secrets. Local release builds require the same identity in Keychain. Sparkle uses a separate key.

The [release workflow](.github/workflows/release.yml) runs when maintainers push a new stable tag such as `v0.1.5`. The first Sparkle release, `v0.1.1`, was signed locally. Build numbers follow `major × 1000000 + minor × 1000 + patch`, with up to three digits each for minor and patch. The corrected v0.1.5 build adds a .1 revision.

Keep the private key backed up securely. To configure a new release environment, run `swift build` on the signing Mac. Check that `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account com.leaf.mac -p` matches `SUPublicEDKey` in the packaging script. Export with the same tool using `--account com.leaf.mac -x <secure-path-outside-repository>` and store the contents in the Actions secret `SPARKLE_PRIVATE_KEY`. Never commit the private key. Existing clients rely on the matching public key.

To verify locally without uploading, run these commands.

```sh
LEAF_CODESIGN_IDENTITY=self-signed LEAF_UNIVERSAL=1 LEAF_VERSION=0.1.5 LEAF_BUILD=1005.1 ./scripts/package-app.sh
./scripts/sparkle-release.sh
```

The script writes the ZIP and appcast to `dist/updates` and verifies the archive against the embedded public key. Developer ID signing and Apple notarization are separate steps described above.
