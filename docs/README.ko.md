<p align="center">
  <img src="../Assets/AppIcon.png" width="128" alt="Leaf 앱 아이콘">
</p>

<h1 align="center">Leaf</h1>

<p align="center">
  잎을 테마로 한 네이티브 Mac 유지 관리 앱.
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-Hant.md">繁體中文</a> ·
  <a href="README.de.md">Deutsch</a> ·
  <a href="README.fr.md">Français</a> ·
  <a href="README.ja.md">日本語</a>
</p>

<p align="center">
  macOS 14+ · SwiftUI
</p>

<p align="center">
  <a href="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg">
    <img src="https://img.shields.io/badge/Download-Leaf%20v0.1.5%20(.dmg)-2e6f40?style=for-the-badge&logo=apple&logoColor=white" alt="Leaf DMG 다운로드">
  </a>
  <a href="https://github.com/Hisn00w/Leaf/releases/latest">
    <img src="https://img.shields.io/github/v/release/Hisn00w/Leaf?style=for-the-badge&color=5a7d5c" alt="최신 릴리스">
  </a>
</p>

---

Leaf는 캐시를 정리하고, 설치된 소프트웨어를 살펴보고, 유지 관리를 실행하고, 디스크 사용량을 보여 주고, 시스템 상태를 실시간으로 보는 네이티브 macOS 앱입니다. 인터페이스는 기본적으로 시스템 언어를 따르며 설정에서 바꿀 수 있습니다.

## 다운로드

- **직접 다운로드**: [Leaf.dmg](https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg) (macOS 14+)
- **전체 릴리스**: [GitHub Releases](https://github.com/Hisn00w/Leaf/releases/latest)
- **현재 버전**: v0.1.5 (빌드 1005.1).

DMG를 열고 Leaf.app을 Applications 폴더로 드래그하세요.

기존 설치는 **설정 → Leaf 정보 → 업데이트 확인**에서 업데이트할 수 있습니다.

### 터미널에서 설치

처음 설치할 때 다음 명령을 실행하세요.

```sh
curl -fsSL https://github.com/Hisn00w/Leaf/releases/latest/download/install-leaf.sh | bash
```

Leaf가 이미 설치되어 있거나 실행 중이면 설치 스크립트가 중단됩니다. 기존 설치는 앱에서 업데이트할 수 있습니다.

## 기능

| 영역 | 하는 일 |
| --- | --- |
| **정리** | 앱, 브라우저, 개발 도구, 로그 캐시를 스캔합니다. 항목을 검토하고, 사용 중인 파일은 건너뛰고, 경로를 제외한 뒤 승인한 항목을 휴지통으로 옮깁니다. AI 관리는 여기에서 Claude 파일 세션과 관련 잔여 파일을 따로 스캔합니다. |
| **소프트웨어** | 설치된 앱을 번들과 데이터 크기와 함께 나열하고, 검색과 정렬, 검토 후 일괄 휴지통 이동을 합니다. Homebrew Formula/Cask 업데이트(버전 무시 포함)와 Sparkle 피드를 확인합니다. App Store 업데이트 링크는 업데이트를 설치하지 않습니다. |
| **최적화** | 네 가지 유지 관리 어댑터: Quick Look 서비스와 축소판, 잘못된 환경설정, 깨진 사용자 명령 링크. 작업은 기본적으로 꺼져 있으며, 순서대로 실행되고 항목별 결과를 보고합니다. |
| **디스크** | 선택한 폴더나 알려진 루트를 스캔합니다. 진행 결과, 가장 큰 파일, 용량에 맞춘 잎, 하위 탐색, 인접 파일 목록, 경로 동작, 검토 후 휴지통을 보여 줍니다. |
| **상태** | CPU, 메모리, 디스크, 네트워크, 배터리, 프로세스를 실시간으로 봅니다. 메뉴 막대에는 충전량, 배터리 상태, 사이클 수를 표시할 수 있습니다. 배터리 페이지는 전력 분배를 실시간으로 그립니다(어댑터 → 배터리/시스템 → CPU/기타). |
| **기록** | 정리와 유지 관리의 로컬 타임라인입니다. |
| **설정** | 언어, 로그인 시 열기, 메뉴 아이콘과 지표, 도구 환경설정, 권한, 제외 항목, 로컬 진단 내보내기, 정보. |

메뉴 막대에서는 시간 제한 또는 계속되는 잠자기 방지, 입력을 막는 화면 청소, 이동식 볼륨 추출도 할 수 있습니다.

## 요구 사항

- macOS 14 이상
- Xcode Command Line Tools
- 패키지된 앱을 실행할 수 있는 Apple Silicon 또는 Intel Mac

## 빌드와 패키지

```sh
./scripts/package-app.sh
```

스크립트는 `Assets/AppIcon.icns`를 만들고, Leaf를 빌드하고, 로컬 임시 서명이 있는 `dist/Leaf.app`과 `dist/Leaf.app.zip`을 씁니다.

디버그 빌드:

```sh
swift build
swift test
```

### 서명과 배포

```sh
./scripts/package-dmg.sh              # 빌드 + dist/Leaf-<버전>.dmg
./scripts/package-dmg.sh --no-build   # 기존 dist/Leaf.app 다시 패키지
./scripts/install-local.sh --launch   # 빌드 후 /Applications에 설치
```

Apple Developer 인증서가 없으면 빌드는 임시 서명(ad-hoc)입니다. 컴파일한 Mac에서는 문제없습니다. DMG가 브라우저, 채팅, AirDrop을 거치면 `com.apple.quarantine`이 붙고, 다른 Mac에서는 “Apple이 Leaf에 악성 소프트웨어가 없음을 확인할 수 없습니다”가 나타나며 보통의 이중 클릭으로는 열리지 않습니다.

이미지에는 `如何打开 HOW-TO-OPEN.txt`가 들어 있습니다. 어떤 복사본이든 한 단계로 고칠 수 있습니다.

```sh
xattr -dr com.apple.quarantine /Applications/Leaf.app
```

이 경고를 완전히 없애려면 유료 Apple Developer Program, **Developer ID Application** 인증서, 공증이 필요합니다.

```sh
# 한 번만 실행합니다. 자격 증명을 로그인 키체인에 저장합니다
xcrun notarytool store-credentials leaf-notary \
  --apple-id you@example.com --team-id TEAMID --password <앱 전용 암호>

LEAF_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
LEAF_NOTARY_PROFILE=leaf-notary \
./scripts/package-dmg.sh
```

신원을 지정하면 두 스크립트 모두 Hardened Runtime과 보안 타임스탬프로 서명합니다. 공증 프로필이 있으면 이미지를 Apple에 제출하고, 스테이플하고, 검증합니다. 로컬 빌드만 할 때의 동작은 그대로입니다.

## 언어

Leaf에는 간체 중국어, 번체 중국어, 영어, 독일어, 프랑스어, 일본어, 한국어가 있습니다. 기본적으로 macOS 언어(`zh-Hans`, `zh-Hant`, `en`, `de`, `fr`, `ja`, `ko`)를 따르며 설정에서 바꿀 수 있습니다.

탐색, 활동 레이블, 공통 상태 문구는 `Sources/Leaf/Localization.swift`와 `Sources/Leaf/Localization+LanguageTables.swift`에 있습니다. 아직 이 목록에 없는 인터페이스 문구는 영어로 돌아갑니다.

## 라이선스

Leaf는 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0)을 따릅니다. 비상업적 목적으로 사용, 수정, 공유할 수 있습니다. 개인이나 기업의 영리 목적 사용은 허용되지 않습니다. 전문은 [LICENSE](../LICENSE)에 있습니다.

## 현재 제한

패키지 빌드가 성공해도 모든 유지 관리 절차가 끝난 것은 아닙니다.

- 충전 일시 중지는 서명된 권한 헬퍼가 생기기 전까지 표시만 합니다.
- 적응형 팬과 배터리 정책, 백그라운드 항목과 관리자 제어, 여러 출처의 업데이트 설치는 아직 완료되지 않았습니다.
- AI 데이터베이스와 worktree 유지 관리는 읽기 전용입니다. 파일 세션을 기간으로 거르려면 검토가 필요합니다.
- 구성 가능한 단축키와 알림은 구현되지 않았습니다. 패키지 스크립트에 Developer ID 인증서와 공증 프로필을 주기 전까지 Gatekeeper 경고는 남습니다.
