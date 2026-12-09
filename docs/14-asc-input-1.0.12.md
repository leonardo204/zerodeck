# zerodeck 1.0.12 App Store 제출 문서

- 상태: 초안. App Store Connect 입력 전입니다.
- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557, 번들 ID com.zerolive.zerodeck)
- 빌드 후보: 1.0.12(21). TestFlight 내부 테스트로 배포된 빌드입니다.
- 직전 버전: 1.0.11(18), App Store 출시 완료(커밋 91bc2df)
- 재료 범위: `git log 91bc2df..0bb72cf`(아이패드 바이너리 변경은 3786952, ddddd8b, 45ec6d4, d3aa4ce)

## 1. 직전 버전 대비 변경 사실

| 항목 | 내용 |
|---|---|
| 권한 | 변경 없음(Info.plist, entitlements, PrivacyInfo.xcprivacy 차이 없음) |
| 프레임워크 | 변경 없음 |
| 데이터 수집 | 변경 없음. App Privacy 선언 그대로 "수집하지 않음" |
| 수익화 | 변경 없음(무료, 인앱 결제와 광고 없음) |
| 아이패드 변경 | 앱별 기본 버튼 묶음 15개 앱, 공통 창 제어 버튼 7개, 기본 묶음 한 화면 표시 |
| 맥 동반 앱 | zerodeck Agent 1.0.12(App Store 밖 배포). GitHub 릴리스 업데이트 확인, Claude Code 연동 도구 확대 |
| 수출 규정 | ITSAppUsesNonExemptEncryption false 유지 |

## 2. 프로모션 텍스트(170자)
직전과 같습니다. 핵심 기능 소개가 그대로 맞으므로 바꾸지 않습니다.
```
버튼 하나로 맥에서 단축키, 앱 실행, 미디어, 창 배치, 단축어를 실행합니다. 맥에서 쓰는 앱이 바뀌면 그 앱에 맞는 버튼으로 화면이 바뀝니다.
```

## 3. 이번 버전에서 달라진 사항(4,000자)
```
맥 앱마다 맞춘 기본 버튼
• 맥에서 쓰는 앱에 맞춘 기본 버튼 묶음을 15개 앱에 추가했습니다. 따로 설정하지 않아도 "현재 앱" 탭에 그 앱의 단축키가 나옵니다.
• 대상 앱은 Finder, 캘린더, 메모, 미리보기, 음악, iTerm, Claude, Gemini, cmux, CotEditor, UltraEdit, MarkdownEditor, Rex, Aside, Naby입니다.
• 단축키는 각 앱의 메뉴에 있는 값만 넣었습니다.

모든 앱에 공통 창 제어 버튼
• 앱별 기본 묶음에 창 닫기, 최소화, 앱 전환, 왼쪽 절반, 오른쪽 절반, 화면 채우기, 가운데 버튼을 넣었습니다.
• 앱 버튼과 단축키가 같은 창 제어 버튼은 빼고 표시합니다.

한 화면에 모두 보이는 기본 묶음
• 기본 묶음은 버튼 크기를 맞춰 한 화면에 모두 표시합니다. 다음 화면으로 넘기지 않아도 됩니다.
• 분할 화면처럼 창이 좁으면 자주 쓰는 앱 바로가기 수를 줄여 한 화면을 유지합니다.
• 버튼을 직접 추가한 프로필은 설정한 버튼 크기 그대로 여러 화면에 나눠 표시합니다.

맥 동반 앱 zerodeck Agent 1.0.12
• 새 버전을 스스로 확인하고 메뉴 막대에서 바로 업데이트합니다.
• Claude Code 연동에서 앱별 프로필, 폴더, 버튼 이동, 여러 버튼 한 번에 추가를 지원합니다.
```

## 4. App Review Notes(4,000자)
시연 영상은 1.0.11 제출 때와 같은 파일을 심사 정보의 첨부 파일로 올립니다(파일: /Users/zerolive/work/zerodeck/build/review-video/zerodeck-review-demo-540p.mp4).
1.0.11 메모에서 바뀐 곳: 내려받기 주소 v1.0.12, WHAT'S NEW IN 1.0.12 문단 추가, UPDATE CHECK 문단 추가, HOW TO TEST 6번 추가. 나머지 문단은 글자 그대로 유지합니다.

```
ACCOUNT AND DATA
No account or login is required. There is no developer server. The iPad app talks only to the user's own Mac on the same local network, over TLS 1.3 WebSocket (Apple Network framework). Button settings are stored on the user's Mac; the iPad keeps a local copy. We collect no data.

WHAT'S NEW IN 1.0.12
No new permissions, frameworks or data collection. The privacy answers are unchanged.
The "현재 앱" (Current App) tab now has built-in button sets for 15 Mac apps such as Finder and iTerm. Each set uses only shortcuts listed in that app's own menus, and ends with common window controls (close, minimize, switch app, left half, right half, fill, center). A built-in set always fits on one screen; only custom profiles span several screens.

COMPANION MAC APP (REQUIRED)
zerodeck is a remote button panel for a Mac, like a hardware macro pad. It needs the free companion app "zerodeck Agent" on a Mac (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.12/zerodeck-agent-1.0.12.zip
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
6. New in 1.0.12: bring Finder to the front on the Mac. The "현재 앱" (Current App) tab shows Finder buttons and window controls on one screen.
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

UPDATE CHECK (MAC APP ONLY)
zerodeck Agent 1.0.12 checks GitHub Releases for its own new version and can update itself after verifying the code signature. This can be turned off in its menu. No user data is sent. The iPad app does not do this.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
Third-party app icons on buttons are the real icons of apps installed on the user's Mac, sent by the Mac. Screenshots use the default button set.
Contact: zerolive7@gmail.com
```

## 5. 그대로 두는 항목
- 이름, 부제, 키워드, 설명, 스크린샷, App Privacy, 연령 등급, 처리방침 URL은 1.0.11과 같습니다. 원문: /Users/zerolive/work/zerodeck/docs/13-appstore-submit.md
- 스크린샷은 빌드 18 기준이지만, 기본 페이지 화면(시스템, AI, 회의 등)은 이번 버전에서 바뀌지 않았습니다. 01번 "현재 앱"(Finder) 화면만 버튼 구성이 달라졌으며, 실제 앱 화면이므로 교체는 필수가 아닙니다.

## 6. 제출과 심사 기록
- 아직 제출하지 않았습니다.
