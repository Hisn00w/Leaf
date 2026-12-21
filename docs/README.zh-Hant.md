<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Leaf 應用程式圖示">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  葉片主題的原生 Mac 維護工具。
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.ja.md">日本語</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/下載-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="下載 Leaf DMG">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="最新版本">
  </a>
</p>

---

Leaf 是一款原生 macOS 維護工具，用來清理快取、查看已安裝軟體、執行維護工作、分析磁碟占用，並監視即時系統狀態。介面預設跟隨系統語言，也可在設定中切換。

## 下載安裝

- **直接下載安裝檔**：[Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg)（macOS 14+）
- **所有版本**：[GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **目前版本**：v0.1.5（build 1005.1）。已安裝使用者可在「設定 → 關於 Leaf → 檢查 Leaf 更新」中升級。

開啟 `Leaf.dmg`，將 `Leaf.app` 拖入「應用程式（`Applications`）」即可。由於目前發布版使用固定自簽憑證，未經 Apple 公證，首次開啟若遇系統安全提示，可在終端機執行：

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

### 命令列安裝

首次安裝可在終端機執行：

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

腳本若偵測到 Leaf 已安裝或正在執行會停止；已有安裝請使用應用程式內檢查更新。

## 功能

| 模組 | 作用 |
| --- | --- |
| **清理** | 掃描應用程式、瀏覽器、開發工具和紀錄快取。逐項複核、跳過占用中的檔案、排除路徑，確認後再移到垃圾桶。AI 清理放在清理頁內，用於 Claude 檔案工作階段和相關殘留。 |
| **軟體** | 列出已安裝的應用程式，區分套件與資料體積，支援搜尋排序，以及複核後的批次移到垃圾桶。可檢查 Homebrew Formula/Cask 更新（可忽略版本）和 Sparkle 訂閱。App Store 更新連結不會代為安裝。 |
| **最佳化** | 四類維護配接器：Quick Look 服務與縮圖、無效偏好設定、損壞的使用者命令連結。工作預設關閉，依序執行並給出單項結果。 |
| **磁碟** | 掃描所選檔案夾或已知根目錄。漸進顯示結果、最大檔案、按容量縮放的葉子、深入、相鄰檔案清單、路徑操作，以及複核後的垃圾桶操作。 |
| **狀態** | 即時 CPU、記憶體、磁碟、網路、電池和程序讀數。選單列可顯示電量、健康度和循環次數。電池頁有即時供電分流圖（轉接器 → 電池／系統 → CPU／其他）。 |
| **活動紀錄** | 本機清理與維護時間線。 |
| **設定** | 語言、登入時啟動、選單圖示與指標、工具偏好、權限、排除項、本機診斷匯出和關於頁。 |

選單列還支援定時或持續保持喚醒、鎖定輸入的螢幕清潔遮罩，以及退出可移除卷宗。

## 要求

- macOS 14 或更新版本
- Xcode Command Line Tools
- 可執行封裝應用程式的 Apple Silicon 或 Intel Mac

## 建置與封裝

```sh
./scripts/package-app.sh
```

腳本會產生 `Assets/AppIcon.icns`，編譯 Leaf，寫出帶本機臨時簽名的 `dist/Leaf.app`，並產生 `dist/Leaf.app.zip`。

偵錯建置：

```sh
swift build
swift test
```

### 簽名與散佈

```sh
./scripts/package-dmg.sh              # 編譯並產生 dist/Leaf-<版本>.dmg
./scripts/package-dmg.sh --no-build   # 沿用現有 dist/Leaf.app 重新封裝
./scripts/install-local.sh --launch   # 編譯並安裝到 /Applications
```

沒有 Apple 開發者憑證時，建置使用臨時簽名（ad-hoc），在編譯它的這台 Mac 上沒有問題。映像檔一旦經過瀏覽器、聊天軟體或 AirDrop，就會帶上 `com.apple.quarantine`，其他 Mac 會顯示「Apple 無法驗證 Leaf 是否含有惡意軟體」，並拒絕照常按兩下開啟。

映像檔附有 `如何打开 HOW-TO-OPEN.txt`。任何副本都可以這樣一步修好：

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

要完全消除提示，需要付費 Apple Developer Program 的 **Developer ID Application** 憑證，並完成公證：

```sh
# 只需執行一次，憑證會存入登入鑰匙圈
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <App 專用密碼>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

提供憑證時，兩個腳本都會啟用強化執行環境並加上安全時間戳記；提供公證設定時，映像檔還會提交給 Apple、附加票據並驗證。純本機建置的行為不變。

## 語言

Leaf 內建簡體中文、繁體中文、英文、德文、法文、日文和韓文，預設跟隨 macOS 語言（`zh-Hans`、`zh-Hant`、`en`、`de`、`fr`、`ja`、`ko`），也可在設定中切換。

導覽、活動紀錄和共用狀態文案在 `Sources/Leaf/Localization.swift` 與 `Sources/Leaf/Localization+LanguageTables.swift`。尚未收入語言表的介面語句會退回英文。

## 授權

Leaf 使用 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0)。可以出於非商業目的使用、修改和分享。個人和企業都不得將其用於營利。全文見 [LICENSE](../LICENSE)。

## 目前限制

封裝成功不代表所有維護配方都已完成。

- 暫停充電目前只供顯示，需要已簽名的特權輔助工具才能真正控制。
- 自適應風扇／電池策略、完整背景項目與管理員控制、多來源更新安裝尚未完成。
- AI 資料庫與 worktree 維護仍為唯讀；檔案工作階段依時間篩選，並需人工複核。
- 可設定的快捷鍵和提醒尚未實作。在為封裝腳本提供 Developer ID 憑證與公證設定之前，Gatekeeper 提示會一直出現。
