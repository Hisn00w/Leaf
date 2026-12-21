<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Leaf 应用图标">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  叶片主题的原生 Mac 维护工具。
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-Hant.md">繁體中文</a> ·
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
    <img src="https://img.shields.io/badge/下载-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="下载 Leaf DMG">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="最新版本">
  </a>
</p>

---

Leaf 是一款原生 macOS 维护工具，用来清理缓存、查看已安装软件、运行维护任务、分析磁盘占用，并监视实时系统状态。界面默认跟随系统语言，也可在设置中切换。

## 下载安装

- **直接下载安装包**：[Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg)（macOS 14+）
- **全部版本**：[GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **当前版本**：v0.1.5（build 1005.1）。已安装用户可在「设置 → 关于 Leaf → 检查 Leaf 更新」中升级。

打开 `Leaf.dmg`，将 `Leaf.app` 拖入「应用程序（`Applications`）」即可。由于当前发布包使用固定自签名证书，未经 Apple 公证，首次打开若遇系统安全提示，可在终端执行：

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

### 命令行安装

首次安装可在终端运行：

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

脚本在发现 Leaf 已安装或正在运行时会停止；已有安装请使用应用内检查更新。

## 功能

| 模块 | 作用 |
| --- | --- |
| **清理** | 扫描应用、浏览器、开发工具和日志缓存。逐项复核、跳过占用文件、排除路径，确认后再移入废纸篓。AI 清理放在清理页内，用于 Claude 文件会话和相关残留。 |
| **软件** | 列出已安装应用，区分程序包与数据体积，支持搜索排序，以及复核后的批量移入废纸篓。可检查 Homebrew Formula/Cask 更新（支持忽略版本）和 Sparkle 订阅。App Store 更新链接不会代为安装。 |
| **优化** | 四类维护适配器：Quick Look 服务/缩略图、无效偏好设置、损坏的用户命令链接。任务默认关闭，按顺序执行并给出单项结果。 |
| **磁盘** | 扫描所选文件夹或已知根目录。渐进显示结果、最大文件、按容量缩放的叶片、下钻、相邻文件列表、路径操作，以及复核后的废纸篓操作。 |
| **状态** | 实时 CPU、内存、磁盘、网络、电池和进程读数。菜单栏可显示电量、健康度和循环次数。电池页有实时供电分流图（适配器 → 电池/系统 → CPU/其他）。 |
| **活动记录** | 本地清理与维护时间线。 |
| **设置** | 语言、登录启动、菜单图标/指标、工具偏好、权限、排除项、本地诊断导出和关于页。 |

菜单栏还支持定时或持续保持唤醒、锁屏清洁遮罩（拦截输入），以及弹出可移动卷。

主窗口顶部五个功能页是：**清理**、**软件**、**优化**、**磁盘**、**状态**。活动记录和设置在右上角作为工具入口。

## 要求

- macOS 14 或更新版本
- Xcode Command Line Tools
- 可运行打包应用的 Apple Silicon 或 Intel Mac

## 构建与打包

```sh
./scripts/package-app.sh
```

脚本会生成 `Assets/AppIcon.icns`，编译 Leaf，写出带本地临时签名的 `dist/Leaf.app`，并生成 `dist/Leaf.app.zip`。

调试构建：

```sh
swift build
swift test
```

### 签名与分发

```sh
./scripts/package-dmg.sh              # 编译并生成 dist/Leaf-<版本>.dmg
./scripts/package-dmg.sh --no-build   # 复用现有 dist/Leaf.app 重新打包
./scripts/install-local.sh --launch   # 编译并安装到 /Applications
```

没有 Apple 开发者证书时构建走临时签名（ad-hoc），在编译它的这台 Mac 上完全正常。但产物一旦经过浏览器、微信或隔空投送，就会带上 `com.apple.quarantine` 标记，其他 Mac 双击时会提示「Apple 无法验证 Leaf 是否包含恶意软件」并拒绝照常启动。

镜像里附带一份 `如何打开 HOW-TO-OPEN.txt` 说明；任何副本都可以这样一步修好：

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

要彻底消除提示，需要付费 Apple Developer Program 的 **Developer ID Application** 证书，并完成公证：

```sh
# 只需执行一次，凭据存入登录钥匙串
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <App 专用密码>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

当前发布版本为 `0.1.5`（build 1005.1），最低系统版本为 macOS 14.0。

## 语言

应用内置简体中文、繁体中文、英文、德文、法文、日文和韩文，默认跟随 macOS 语言（`zh-Hans`、`zh-Hant`、`en`、`de`、`fr`、`ja`、`ko`），也可在设置中切换。

导航、活动记录和共用状态文案在 `Sources/Leaf/Localization.swift` 与 `Sources/Leaf/Localization+LanguageTables.swift`。尚未收入语言表的界面短语会回退到英文。

## 许可

Leaf 使用 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0)。可以出于非商业目的使用、修改和分享。个人和企业都不得将其用于盈利。全文见 [LICENSE](../LICENSE)。

## 当前限制

打包成功不代表所有维护配方都已完成。

- 暂停充电目前仅为展示，需签名特权助手后才能真正控制。
- 自适应风扇/电池策略、完整后台项目/管理员控制、多来源更新安装尚未完成。
- AI 数据库与 worktree 维护仍为只读；文件会话按年龄筛选并需人工复核。
- 可配置快捷键、提醒和正式发布签名尚未实现。
