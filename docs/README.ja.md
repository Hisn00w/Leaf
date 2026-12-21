<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Leaf のアプリアイコン">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  葉をテーマにした、ネイティブな Mac メンテナンスアプリ。
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-Hant.md">繁體中文</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/Download-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Leaf DMG をダウンロード">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="最新リリース">
  </a>
</p>

---

Leaf は、キャッシュの整理、インストール済みソフトウェアの確認、メンテナンスの実行、ディスク使用状況の把握、システムのリアルタイム監視を行うネイティブな macOS アプリです。表示言語は初期設定で macOS に従い、設定から切り替えられます。

## ダウンロード

- **直接ダウンロード**：[Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg)（macOS 14+）
- **すべてのリリース**：[GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **現在のバージョン**：v0.1.5（build 1005.1）。

DMG を開き、Leaf.app を Applications フォルダにドラッグしてください。

既存の Leaf は **設定 → Leaf について → アップデートを確認** から更新できます。

### ターミナルからインストール

初回インストールでは次のコマンドを実行します。

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

Leaf がインストール済み、または起動中の場合、スクリプトは停止します。既存のインストールはアプリ内から更新できます。

## 機能

| 領域 | 内容 |
| --- | --- |
| **クリーンアップ** | アプリ、ブラウザ、開発ツール、ログのキャッシュをスキャンします。項目を確認し、使用中のファイルは飛ばし、パスを除外してから、承認した項目をゴミ箱に入れます。AI ケアはここにある専用スキャンで、Claude のファイルセッションと関連する残骸を扱います。 |
| **ソフトウェア** | インストール済みアプリを、バンドルとデータのサイズとともに一覧します。検索と並べ替え、確認後の一括ゴミ箱移動ができます。Homebrew の Formula/Cask 更新（バージョンの無視に対応）と Sparkle フィードを確認できます。App Store のアップデートへのリンクは、更新をインストールしません。 |
| **最適化** | 4 つのメンテナンスアダプタ：Quick Look のサービスとサムネール、無効な環境設定、壊れたユーザーコマンドのリンク。タスクは初期設定でオフです。順番に実行し、項目ごとの結果を出します。 |
| **ディスク** | 選択したフォルダ、または既知のルートをスキャンします。途中結果、大きいファイル、容量に応じた葉、掘り下げ、隣接するファイル一覧、パスの操作、確認後のゴミ箱を表示します。 |
| **状態** | CPU、メモリ、ディスク、ネットワーク、バッテリー、プロセスをリアルタイムで表示します。メニューバーには充電量、健康状態、サイクル数を出せます。バッテリーページは、電力の分かれ方をライブで描きます（アダプタ → バッテリー／システム → CPU／その他）。 |
| **履歴** | クリーンアップとメンテナンスのローカルなタイムラインです。 |
| **設定** | 言語、ログイン時に開く、メニューアイコンと指標、ツールの環境設定、権限、除外、ローカル診断の書き出し、情報。 |

メニューバーでは、時間指定または無期限のスリープ防止、入力を遮る画面クリーニング、リムーバブルボリュームの取り出しもできます。

## 必要環境

- macOS 14 以降
- Xcode Command Line Tools
- パッケージしたアプリを実行できる Apple シリコンまたは Intel の Mac

## ビルドとパッケージ

```sh
./scripts/package-app.sh
```

スクリプトは `Assets/AppIcon.icns` を生成し、Leaf をビルドし、ローカルのアドホック署名付き `dist/Leaf.app` と `dist/Leaf.app.zip` を書き出します。

デバッグビルド：

```sh
swift build
swift test
```

### 署名と配布

```sh
./scripts/package-dmg.sh              # ビルド + dist/Leaf-<version>.dmg
./scripts/package-dmg.sh --no-build   # 既存の dist/Leaf.app を再パッケージ
./scripts/install-local.sh --launch   # ビルドして /Applications にインストール
```

Apple Developer 証明書がない場合、ビルドはアドホック署名です。コンパイルした Mac では問題ありません。DMG がブラウザ、チャット、AirDrop を通ると `com.apple.quarantine` が付き、別の Mac では「Apple は、Leaf にマルウェアが含まれていないことを検証できませんでした」と表示され、通常のダブルクリックでは開けません。

イメージには `如何打开 HOW-TO-OPEN.txt` が入っています。どのコピーも、次の 1 手順で直せます。

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

この警告を完全に消すには、有料の Apple Developer Program、**Developer ID Application** 証明書、および公証が必要です。

```sh
# 一度だけ。認証情報をログインキーチェーンに保存します
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <アプリ用パスワード>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

識別子を指定すると、両方のスクリプトが Hardened Runtime と安全なタイムスタンプで署名します。公証プロファイルがあると、イメージは Apple に提出され、ステープルされ、検証されます。ローカルだけのビルドの動作は変わりません。

## 言語

Leaf には簡体字中国語、繁体字中国語、英語、ドイツ語、フランス語、日本語、韓国語が含まれます。初期設定では macOS の言語（`zh-Hans`、`zh-Hant`、`en`、`de`、`fr`、`ja`、`ko`）に従い、設定から切り替えられます。

ナビゲーション、アクティビティのラベル、共通の状態メッセージは `Sources/Leaf/Localization.swift` と `Sources/Leaf/Localization+LanguageTables.swift` にあります。まだこのカタログにない画面の文言は英語に戻ります。

## ライセンス

Leaf は [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0) です。非商用目的での使用、改変、共有ができます。個人または企業による商用利用は許可されません。全文は [LICENSE](../LICENSE) にあります。

## 現在の制限

パッケージのビルドが成功しても、すべてのメンテナンス手順が完成しているわけではありません。

- 充電の一時停止は、署名済みの特権ヘルパーができるまで表示のみです。
- 適応型のファンとバッテリーの方針、バックグラウンド項目と管理者制御の完全な操作、複数ソースからのアップデートインストールは未完成です。
- AI のデータベースと worktree のメンテナンスは読み取り専用のままです。ファイルセッションの経過日数による絞り込みは、確認が必要です。
- 設定できるショートカットと通知は未実装です。パッケージ用スクリプトに Developer ID 証明書と公証プロファイルを渡すまで、Gatekeeper の警告は残ります。
