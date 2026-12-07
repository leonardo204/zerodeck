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

## 진행 상황

| 단계 | 상태 |
|---|---|
| M0 프로젝트 준비 | 완료(골격, 공용 패키지, 아이콘) |
| M1 연결 | 예정 |
| M2 동작 실행 | 예정 |
| M3 버튼 패널과 편집 | 예정 |
| M4 상태 표시와 디자인 | 예정 |
| M5 마무리 | 예정 |
