# zerodeck App Store 첫 제출 문서

- 상태: 초안. App Store Connect 입력 전입니다.
- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557, 번들 ID com.zerolive.zerodeck)
- 빌드 후보: 1.0.11(15). TestFlight 내부 테스트로 배포된 빌드입니다.
- 첫 버전이므로 "이번 버전에서 달라진 사항"은 입력하지 않습니다(App Store Connect가 첫 버전에는 이 칸을 받지 않습니다).

## 1. 프로젝트 사실(코드 기준)

| 항목 | 값 |
|---|---|
| 기기 | 아이패드 전용(TARGETED_DEVICE_FAMILY 2), iPadOS 18 이상, 네 방향 회전, 분할 화면 지원 |
| 화면 언어 | 한국어만(CFBundleDevelopmentRegion ko, 현지화 파일 없음) |
| 권한 | 로컬 네트워크(맥 검색과 연결), 카메라(페어링 QR만), 사진(버튼 이미지 고를 때만) |
| 프레임워크 | Network, VisionKit(QR), AVFoundation(카메라 권한), PhotosUI, CryptoKit, Security(키체인) |
| 수익화 | 없음(무료, 인앱 결제와 광고 없음) |
| 계정 | 없음. 6자리 번호 또는 QR로 사용자의 맥과 페어링 |
| 서버 | 개발자 서버 없음. 같은 네트워크의 사용자 맥과 TLS 1.3 WebSocket으로만 통신 |
| 암호화 | ITSAppUsesNonExemptEncryption false(Apple Network 프레임워크의 TLS만 사용) |
| 필수 동반 앱 | 맥 에이전트 zerodeck Agent(무료, Developer ID 서명과 공증, App Store 밖 배포) |
| 처리방침 | https://deck.zerolive.co.kr/privacy (응답 200 확인) |
| 지원 URL | https://deck.zerolive.co.kr (응답 200 확인) |
| 연락처 | zerolive7@gmail.com(랜딩 페이지 기준. ASC 실제 값과 한 글자씩 대조 필요) |

## 2. 메타데이터

### 이름(30자)
```
zerodeck
```

### 부제(30자)
```
책상 위 단축키 버튼 패널
```

### 키워드(100자, 쉼표 뒤 공백 없음)
```
매크로,리모컨,컨트롤러,런처,생산성,원격제어,미디어,볼륨,자동화,창배치,단축어,키패드,덱,macro,hotkey,launcher,remote,shortcut
```

### 프로모션 텍스트(170자)
```
버튼 하나로 맥에서 단축키, 앱 실행, 미디어, 창 배치, 단축어를 실행합니다. 맥에서 쓰는 앱이 바뀌면 그 앱에 맞는 버튼으로 화면이 바뀝니다.
```

### 설명(4,000자)
```
zerodeck은 아이패드를 맥 제어용 버튼 패널로 쓰는 앱입니다. 화면의 버튼을 누르면 맥에서 단축키, 앱 실행, 미디어 제어, 볼륨, 창 배치, 단축어, 스크립트가 실행됩니다.

사용하려면 맥에 무료 동반 앱 zerodeck Agent를 설치해야 합니다. 설치 방법은 https://deck.zerolive.co.kr 에서 안내합니다.

현재 앱 탭
앱을 열면 맨 위 "현재 앱" 탭에서 시작합니다. 맥에서 지금 쓰는 앱의 이름과 아이콘이 보이고, 그 앱에 맞춘 단축키와 자주 쓰는 앱 바로가기가 화면을 채웁니다. 맥에서 앱을 바꾸면 버튼도 바로 바뀝니다.

바로 쓰는 기본 버튼
시스템, 미디어, 앱, AI, 회의, 매크로 페이지를 기본으로 제공합니다. 처음부터 설정하지 않아도 화면 잠금, 스크린샷, 볼륨, 재생 제어, 창 배치, 회의 앱 마이크와 카메라 단축키를 바로 쓸 수 있습니다. 앱 페이지에는 맥 Dock에 고정한 앱이 바로가기로 들어옵니다.

대상 앱 단축키
단축키 버튼에 대상 앱을 정하면, 그 앱을 먼저 앞으로 불러온 뒤 키를 보냅니다. 어떤 창이 앞에 있든 원하는 앱에서 단축키가 동작합니다.

버튼 동작 14종
단축키, 글자 입력(한글 포함), 앱 열기와 종료, 웹 주소와 파일 열기, 미디어 제어, 볼륨, 단축어 실행, AppleScript, 셸 명령, 시스템 동작, 여러 동작을 순서대로 실행하는 연속 동작, 페이지 이동을 지원합니다.

아이패드에서 편집
버튼 추가, 삭제, 순서 변경, 아이콘과 색 지정을 아이패드에서 합니다. 자주 쓰는 버튼은 화면 아래에 고정할 수 있습니다.

맥 상태와 경고
CPU, 메모리, 디스크, 배터리, 켜진 시간, 부하, 네트워크 속도를 보여 줍니다. 기준을 넘은 항목은 주황색이나 빨간색으로 알려 줍니다. 표시할 항목과 순서, 경고 기준을 직접 정할 수 있습니다.

자주 쓰는 순서로 정렬
맥에서 자주 쓰는 앱을 앞쪽에 놓고, 빈칸은 자주 쓰는 앱으로 채웁니다. 이용 기록은 사용자의 맥에만 저장되며 언제든 지울 수 있습니다.

테마와 화면 유지
테마 7종(시스템 설정, 밝은 화면, 어두운 화면, 저전력, 색 테마 3종)을 제공합니다. 앱을 켜 두는 동안 화면이 꺼지지 않게 할 수 있습니다.

안전한 연결
같은 와이파이에서 QR 코드로 페어링하고 TLS 1.3으로 암호화해 통신합니다. 외부 서버를 거치지 않으며, 개발자는 어떤 데이터도 수집하지 않습니다.

이용 조건
- iPadOS 18 이상
- macOS 15 이상 맥과 무료 동반 앱 zerodeck Agent
- 아이패드와 맥이 같은 네트워크에 있어야 합니다
- 키 입력 동작은 맥의 손쉬운 사용 권한이 필요합니다
```

## 3. App Review Notes(4,000자)
시연 영상은 심사 정보의 첨부 파일로 올립니다(파일: /Users/zerolive/work/zerodeck/build/review-video/zerodeck-review-demo-540p.mp4, 저장소 밖 build 폴더).

```
ACCOUNT AND DATA
No account or login is required. There is no developer server. The iPad app talks only to the user's own Mac on the same local network, over TLS 1.3 WebSocket (Apple Network framework). Button settings are stored on the user's Mac; the iPad keeps a local copy. We collect no data.

COMPANION MAC APP (REQUIRED)
zerodeck is a remote button panel for a Mac, like a hardware macro pad. It needs the free companion app "zerodeck Agent" on a Mac (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.11/zerodeck-agent-1.0.11.zip
Or: brew install --cask leonardo204/zerodeck/zerodeck-agent
Guide: https://deck.zerolive.co.kr
Demo video on a real iPad and Mac is attached (App Review Information > Attachment).

HOW TO TEST
The UI is Korean only. Labels are quoted in Korean with English in brackets.
1. On the Mac, unzip and open zerodeck Agent. It appears in the menu bar.
2. On the iPad, open zerodeck and tap "QR 코드로 페어링" (Pair with QR code).
3. On the Mac, click the menu bar icon, then "새 아이패드 연결" (Connect new iPad). A QR code appears for 3 minutes.
4. Scan it with the iPad. The top bar shows a green dot and the Mac name.
5. Tap buttons on the "시스템" (System) or "미디어" (Media) page, for example volume or play/pause.
Keyboard actions (shortcuts, text input, screenshot) need Accessibility permission for zerodeck Agent on the Mac: System Settings > Privacy & Security > Accessibility. Volume, opening apps and web pages work without it.
Without a paired Mac the app shows the connect screen; this is expected.

LOCAL NETWORK
Used to find the Mac with Bonjour (_zerodeck._tcp) and connect to it. The prompt appears when the user opens the connect screen. Nothing is sent outside the local network.

CAMERA
Used only to scan the pairing QR code shown on the Mac (VisionKit). Asked when the user taps "QR 코드로 페어링". No image is saved or sent.

PHOTOS
Used only when the user picks a photo as a button icon in the button editor. The photo is cropped to 256x256 and sent only to the user's Mac.

SCRIPTS AND SHORTCUTS
Buttons can run Shortcuts, AppleScript or shell commands that the user writes. They run only on the user's own paired Mac, inside zerodeck Agent. The iPad app downloads and executes no code. Script actions can be turned off in the Mac menu bar ("스크립트 동작 허용").

AI PAGE
The "AI" page holds buttons that open ChatGPT, Claude, Gemini and similar websites in the Mac's default browser, optionally with the text selected on the Mac. The iPad app calls no AI service or API.

USAGE HISTORY
zerodeck Agent counts which Mac apps are used (bundle ID, time in front, button presses) to sort shortcuts. It never records window titles, typed text or URLs. The data stays on the Mac, can be cleared from the menu bar, and is never sent to us.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
Third-party app icons on buttons are the real icons of apps installed on the user's Mac, sent by the Mac. Screenshots use the default button set.
Contact: zerolive7@gmail.com
```

## 4. App Privacy 선언
- **데이터 수집: "수집하지 않음"**으로 답합니다.
  - 근거: 아이패드 앱은 개발자 서버로 아무것도 보내지 않습니다. 사진과 이용 기록은 사용자의 맥으로만 가고, 개발자가 받지 않습니다. Apple 기준에서 "수집"은 기기 밖으로 나가 개발자나 제3자가 접근하는 경우입니다.
- 추적(ATT): 없음.

## 5. 제출 전에 막힐 수 있는 항목
1. **개인정보 매니페스트(PrivacyInfo.xcprivacy) 없음:** 아이패드 앱이 UserDefaults를 씁니다(AppState, CredentialStore, Theme 등). Apple은 이 API 사용 이유(CA92.1) 선언을 요구합니다. 업로드는 통과했지만 심사 전에 넣어 두는 것이 안전합니다. 넣으면 새 빌드가 필요합니다.
2. **App Store Connect 버전 번호:** 버전 페이지가 "1.0"으로 만들어져 있습니다. 빌드는 1.0.11이므로 버전 페이지의 버전 번호를 1.0.11로 바꿔야 빌드를 고를 수 있습니다.
3. **연령 등급 설문:** 2025년 새 설문과 2026-09 필수 항목(socialMedia 등)까지 모두 답해야 제출 버튼이 열립니다.
4. **스크린샷:** 13인치 아이패드(2064x2752 또는 2752x2064)가 필수입니다. 실제 앱 화면만 씁니다. 랜딩 페이지 그림은 쓰지 않습니다.
5. **동반 앱 의존(가이드라인 2.1, 4.2.3):** 맥 없이는 기능을 볼 수 없어 "심사할 수 없음"으로 돌아올 위험이 가장 큽니다. 실제 아이패드와 맥으로 찍은 영상 링크를 심사 메모에 꼭 넣습니다.

## 7. 스크린샷(13인치 아이패드, 세로 2064x2752, 투명 영역 없음)
- 위치: /Users/zerolive/work/zerodeck/build/appstore-screenshots/ (git에 올리지 않음)
- 기준 빌드: 17(커밋 b709ec8, 고정 버튼 줄 정돈 반영). 2026-12-08 다시 촬영
- 순서: 01 현재 앱, 02 시스템, 03 AI, 04 회의, 05 매크로, 06 미디어, 07 앱
- 왼쪽 맨 위 현재 앱: 01, 02, 03, 07은 Finder. 04는 카카오톡, 05는 Naby, 06은 Aside(촬영 중 맥 사용과 겹침). 다시 찍을 대상
- 만든 방법: 빌드 17과 같은 코드의 디버그 빌드를 시뮬레이터(ZD iPad Pro 13-inch)에서 실행. 맥 이름은 "MacBook Pro"로 임시 패치(촬영 뒤 되돌림), 사용자 설정과 분리한 임시 폴더의 기본 설정에 연결, 고정 버튼 첫 안내는 끈 상태
- 확인: 고정 버튼 막대 가운데 정렬, 가로 스크롤 없이 6개 한 줄, 시스템과 미디어 페이지에서 고정 버튼과 겹치는 버튼 숨김. "고정" 라벨은 막대에서 떨어져 화면 왼쪽 끝에 표시됨(수정 필요)

## 6. 거절 기록
- 아직 없습니다.
