# zerodeck 1.0.16 App Store 제출 문서(1.0.12 심사 취소 후 교체)

- 상태: 심사 대기(WAITING_FOR_REVIEW). 2026-12-09 18:06(한국 시간) 제출, 빌드 25 연결 확인
- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557, 번들 ID com.zerolive.zerodeck)
- 빌드 후보: 1.0.16(25). TestFlight 내부 테스트 VALID, 사용자가 실기기에서 설치와 설정 공유를 확인함
- 직전 출시 버전: 1.0.11(18). 1.0.12는 출시되지 않으므로 달라진 사항은 1.0.11 이후 통합본입니다.
- 재료 범위: `git log 0bb72cf..HEAD` 중 아이패드 바이너리 변경 09ab604, 83e7c3b, f75af74와 1.0.12 문서(14-asc-input-1.0.12.md)의 변경 사항

## 1. 진행 방식
1. 1.0.12 버전 페이지에서 "심사에서 제거"를 눌러 제출을 취소합니다. 상태가 "개발자가 거부함"(DEVELOPER_REJECTED)이 됩니다.
2. 같은 버전 페이지의 버전 번호를 1.0.12에서 1.0.16으로 바꿉니다. 빌드의 버전(1.0.16)과 같아야 빌드를 고를 수 있습니다.
3. 빌드 21을 빼고 빌드 25를 고릅니다.
4. 아래 달라진 사항과 심사 메모로 바꿉니다. 프로모션 텍스트, 스크린샷, 시연 영상, App Privacy는 그대로 둡니다.
5. 심사에 다시 제출합니다. 심사 대기 순서는 처음부터 다시 시작합니다.

## 2. 직전 출시 버전 대비 변경 사실

| 항목 | 내용 |
|---|---|
| 권한 | 변경 없음(Info.plist, PrivacyInfo.xcprivacy 차이 없음, project.yml은 버전 값만 바뀜) |
| 프레임워크 | 변경 없음 |
| 데이터 수집 | 변경 없음. 원인 프로세스 이름과 화면 설정은 사용자 맥과 페어링한 아이패드 사이에서만 오감. App Privacy "수집하지 않음" 유지 |
| 수익화 | 변경 없음 |

## 3. 프로모션 텍스트(81/170)
직전과 같습니다.
```
버튼 하나로 맥에서 단축키, 앱 실행, 미디어, 창 배치, 단축어를 실행합니다. 맥에서 쓰는 앱이 바뀌면 그 앱에 맞는 버튼으로 화면이 바뀝니다.
```

## 4. 이번 버전에서 달라진 사항(1,231/4,000)
```
맥이 느려질 때 원인 앱 표시
• 맥 상태가 CPU, 부하, 메모리 "주의" 단계에 들어가면 원인 앱을 "현재 앱" 탭의 자주 쓰는 앱 맨 앞에 빨간 테두리로 보여 줍니다.
• 터미널에서 실행한 node, python 같은 프로그램은 그 프로그램을 실행한 앱에 묶고, 버튼에 "node · CPU"처럼 프로그램 이름을 함께 표시합니다.
• 실행한 앱이 없는 프로그램은 따로 버튼으로 보여 주고, 누르면 맥의 활동 상태 보기가 열립니다.
• 주의 단계가 4초 넘게 이어지면 표시하고, 풀리면 원래 순서로 돌아갑니다.
• 버튼을 길게 누르면 원인 설명이 나옵니다.

화면 설정을 맥에 함께 보관
• 테마, 버튼 모양과 크기, 효과음, 고정 버튼 줄, 화면 유지, 재생 정보 표시줄, 맥 상태 경고와 기준, 자주 쓰는 순서 정렬, 옆 목록 펼침 설정을 맥에도 저장합니다.
• 연결한 아이패드가 여러 대여도 같은 화면 설정을 씁니다.
• 업데이트 뒤 처음 연결할 때 지금 쓰시던 설정을 그대로 옮깁니다.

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

맥 동반 앱 zerodeck Agent 1.0.16
• 새 버전을 스스로 확인하고 메뉴 막대에서 바로 업데이트합니다.
• Claude Code 연동에서 앱별 프로필, 폴더, 버튼 이동, 여러 버튼 한 번에 추가를 지원합니다.
• Claude Code로 버튼 바로 실행, 설정 백업과 되돌리기, 아이패드 화면 설정 변경도 할 수 있습니다.
```

## 5. App Review Notes(3,996/4,000)
1.0.12 심사 메모에서 WHAT'S NEW를 1.0.16으로 바꾸고, 자리를 위해 서 있는 문단의 표현만 줄였습니다. 지운 문단은 없습니다.
```
ACCOUNT AND DATA
No account or login is required. There is no developer server. The iPad app talks only to the user's own Mac on the same local network, over TLS 1.3 WebSocket (Apple Network framework). Settings are stored on the user's Mac; the iPad keeps a local copy. We collect no data.

WHAT'S NEW IN 1.0.16
No new permissions, frameworks or data collection. The privacy answers are unchanged.
- The "현재 앱" (Current App) tab has built-in button sets for 15 Mac apps such as Finder, using only shortcuts from each app's menus, plus window controls, on one screen.
- When Mac CPU, load or memory reaches the warning level, the app causing it appears first among frequent apps with a red border (e.g. "node · CPU"). zerodeck Agent reads process names on the user's Mac and sends them only to the paired iPad.
- Display settings (theme, button size and similar) are also saved on the user's Mac, so paired iPads share them.

COMPANION MAC APP (REQUIRED)
zerodeck is a remote button panel for a Mac, like a hardware macro pad. It needs the free companion app "zerodeck Agent" on a Mac (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.16/zerodeck-agent-1.0.16.zip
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
6. Bring Finder to the front on the Mac. The "현재 앱" (Current App) tab shows Finder buttons and window controls on one screen.
Keyboard actions (shortcuts, text input, screenshot) need Accessibility permission for zerodeck Agent on the Mac (System Settings > Privacy & Security > Accessibility). Volume and opening apps work without it.
Without a paired Mac the app shows the connect screen; this is expected.

LOCAL NETWORK
Used to find the Mac with Bonjour (_zerodeck._tcp) and connect to it, asked on the connect screen. Nothing is sent outside the local network.

CAMERA
Used only to scan the pairing QR code shown on the Mac (VisionKit). Asked when the user taps "QR 코드로 페어링". No image is saved.

PHOTOS
Used only when the user picks a photo as a button icon in the button editor. It is cropped to 256x256 and sent only to the user's Mac.

SCRIPTS AND SHORTCUTS
Buttons can run Shortcuts, AppleScript or shell commands that the user writes. They run only on the user's own paired Mac, inside zerodeck Agent. The iPad app executes no downloaded code. Script actions can be turned off in the Mac menu bar ("스크립트 동작 허용").

AI PAGE
The "AI" page opens ChatGPT, Claude, Gemini and similar websites in the Mac's default browser, optionally with text selected on the Mac. The iPad app calls no AI service or API.

USAGE HISTORY
zerodeck Agent counts which Mac apps are used (bundle ID, time in front, button presses) to sort shortcuts. It never records window titles, typed text or URLs. The data stays on the Mac, can be cleared in its menu, and is never sent to us.

UPDATE CHECK (MAC APP ONLY)
zerodeck Agent checks GitHub Releases for its own new version and can update itself after verifying the code signature. It can be turned off in its menu. No user data is sent. The iPad app does not do this.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
Third-party app icons on buttons are icons of apps installed on the user's Mac, sent by the Mac. Screenshots use the default button set.
Contact: zerolive7@gmail.com
```

## 6. 제출과 심사 기록
- 2026-12-09 13:31(한국 시간): 1.0.12(21) 제출 취소(reviewSubmission afdd8068, CANCELING 후 COMPLETE). 심사 시작 전이었음
- 같은 버전 기록의 versionString을 1.0.16으로 바꾸고 빌드 25 연결, whatsNew와 notes 교체(입력 @naby, 원문과 글자 단위 일치 확인)
- 2026-12-09 18:06(한국 시간): 사용자가 제출. reviewSubmission 03ea279c WAITING_FOR_REVIEW, 버전 1.0.16, 빌드 25, 출시 방식 MANUAL(API 조회로 확인)
