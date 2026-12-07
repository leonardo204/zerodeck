# zerodeck

아이패드(iPad, iPad Pro, iPad mini)를 맥 제어용 버튼 패널로 쓰는 앱입니다. 실물 스트림덱처럼 버튼을 눌러 단축키, 앱 실행, 미디어 제어, 단축어, 스크립트를 맥에서 실행합니다.

![아이콘 시안](design/icons/preview.png)

## 구성

| 구성 요소 | 설명 |
|---|---|
| zerodeck (아이패드 앱) | SwiftUI, iPadOS 18 이상. 버튼 패널 표시, 편집, 맥 연결 |
| zerodeck Agent (맥 에이전트) | 메뉴 막대 앱, macOS 15 이상. 동작 실행, 상태 수집, 설정 원본 저장 |
| ZeroDeckKit (공용 패키지) | 데이터 모델, 메시지 규격, 격자 계산, 페어링 처리 |

## 문서

- 계획서: [docs/01-plan.md](docs/01-plan.md)
- 설계서: [docs/02-design.md](docs/02-design.md)

## 빌드

필요한 도구: Xcode 27 이상, [XcodeGen](https://github.com/yonaskolb/XcodeGen)

```sh
xcodegen generate                      # ZeroDeck.xcodeproj 생성
open ZeroDeck.xcodeproj

# 명령줄 빌드
xcodebuild -project ZeroDeck.xcodeproj -scheme ZeroDeck -destination 'generic/platform=iOS Simulator' build
xcodebuild -project ZeroDeck.xcodeproj -scheme ZeroDeckAgent -destination 'platform=macOS' build

# 공용 패키지 테스트
cd Packages/ZeroDeckKit && swift test
```

- 서명 팀은 `Config/Signing.xcconfig`의 `DEVELOPMENT_TEAM`에서 바꿉니다.
- 아이콘은 `swift scripts/make-icons.swift`로 다시 만듭니다. 결과 PNG는 저장소에 포함되어 있습니다.

## 연결 방법

1. 맥에서 zerodeck Agent를 실행합니다. 메뉴 막대에 3×3 격자 아이콘이 나옵니다.
2. 메뉴 막대 아이콘에서 "새 아이패드 연결"을 누르면 6자리 번호가 3분 동안 표시됩니다.
3. 아이패드 앱의 "맥 연결" 화면에서 찾은 맥을 누르거나 IP 주소와 포트(기본 52520)를 입력합니다.
4. 번호를 입력하고, 양쪽 화면의 인증서 확인 값(4자리)이 같은지 확인합니다.

### 자동 확인용 환경 변수(디버그 빌드에서만)

| 변수 | 대상 | 설명 |
|---|---|---|
| `ZD_TEST_PAIRING_CODE` | 맥 에이전트, 아이패드 앱 | 맥은 이 번호를 발급하고, 아이패드는 이 번호로 자동 페어링 |
| `ZD_TEST_AUTOCONNECT` | 아이패드 앱 | `호스트:포트` 또는 `bonjour`(처음 찾은 맥) |
| `ZD_TEST_RESET` | 아이패드 앱 | 저장된 페어링 정보 삭제 후 시작 |
| `ZD_TEST_DEMO` | 아이패드 앱 | 연결 후 시연: `edit`(편집 상태), `editor`(새 버튼 시트), `profiles`(프로필 관리), `save`(페이지와 버튼 추가 후 맥에 저장), `stats`(맥 상태 표시), `apps`(앱 페이지와 맥 상태), `photo`(시험 이미지를 올려 첫 버튼 아이콘으로 저장) |

시뮬레이터에서는 `SIMCTL_CHILD_` 접두어를 붙여 `xcrun simctl launch`로 넘깁니다.

### 에이전트 종단 간 테스트

```sh
open --env ZD_TEST_PAIRING_CODE=424242 "build/dd/Build/Products/Debug/zerodeck Agent.app"
cd Packages/ZeroDeckKit && ZD_E2E_PORT=52520 ZD_E2E_CODE=424242 swift test --filter AgentE2ETests
```

셸, AppleScript, 계산기 열기와 종료, 볼륨 변경(시험 후 원래 값으로 복원), 키 입력 권한 결과를 확인합니다.

## 권한

단축키, 글자 입력, 미디어 키, 화면 잠금, 스크린샷, 데스크톱 보기 버튼은 맥의 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent를 허용해야 동작합니다. 허용하지 않으면 아이패드에 "맥에서 손쉬운 사용 권한이 필요합니다"가 표시됩니다.

## 진행 상황

| 단계 | 상태 |
|---|---|
| M0 프로젝트 준비 | 완료(골격, 공용 패키지, 아이콘) |
| M1 연결 | 완료(TLS WebSocket 서버와 클라이언트, Bonjour, 페어링, 인증, 재연결) |
| M2 동작 실행 | 완료(단축키, 글자 입력, 앱, 열기, 미디어, 볼륨, 단축어, AppleScript, 셸, 시스템, 연속 동작) |
| M3 버튼 패널과 편집 | 완료(편집 상태, 버튼 설정, 동작 편집, 페이지와 프로필 관리, 맥 저장) |
| M4 상태 표시와 디자인 | 완료(재생 곡, 맥 상태, 볼륨과 음소거, 켜진 상태, 앱 아이콘, 사진 아이콘, 권한 안내) |
| M5 마무리 | 예정 |
