# zerodeck 1.0.17 App Store 제출 문서

- 상태: 심사 대기(WAITING_FOR_REVIEW). 2026-12-14 09:40(한국 시간) 제출, 빌드 26 연결 확인
- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557, 번들 ID com.zerolive.zerodeck)
- 빌드 후보: 1.0.17(26)
- 직전 출시 버전: 1.0.16(25), READY_FOR_SALE
- 재료 범위: `git log c17518f..HEAD` 중 아이패드 바이너리 변경 6fec819, a9e2227, dc615c3, cc2653b와 맥 에이전트 변경 d82e4b2, 4405cb4, b1737d5, cd19425
- 선행 조건: 맥 에이전트 1.0.17을 공증해 GitHub 릴리스(v1.0.17)와 Homebrew에 먼저 배포. 새 기능은 에이전트 1.0.17이 있어야 동작하고, 심사 메모의 내려받기 링크도 v1.0.17을 가리킴

## 1. 직전 출시 버전 대비 변경 사실

| 항목 | 내용 |
|---|---|
| 권한 | 아이패드 변경 없음(Info.plist 권한 문구, PrivacyInfo.xcprivacy 차이 없음) |
| 최소 버전 | iPadOS 18.0에서 17.0으로 낮춤(설명의 이용 조건도 고침) |
| 프레임워크 | 아이패드 변경 없음. 카메라 사용 감지(CoreMediaIO), 와이파이(CoreWLAN)는 App Store 밖 맥 에이전트에만 있음 |
| 데이터 수집 | 변경 없음. AI 세션 상태(프로젝트 이름, 상태)와 명령 결과는 사용자 맥과 페어링한 아이패드 사이에서만 오감. App Privacy "수집하지 않음" 유지 |
| 수익화 | 변경 없음 |
| 아이패드 승인 기능 | 개발 중 넣었다가 제거함(dc615c3). 이번 빌드에는 허용, 거부 버튼이 없음 |

## 2. 프로모션 텍스트(81/170)
직전과 같습니다.
```
버튼 하나로 맥에서 단축키, 앱 실행, 미디어, 창 배치, 단축어를 실행합니다. 맥에서 쓰는 앱이 바뀌면 그 앱에 맞는 버튼으로 화면이 바뀝니다.
```

## 3. 이번 버전에서 달라진 사항(790/4,000)
```
맥의 실시간 정보를 버튼에 표시
• 맥에서 실행한 명령이나 단축어의 결과를 버튼에 표시합니다. 갱신 간격은 버튼마다 정합니다.
• 버튼을 길게 누르면 전체 결과를 보고 바로 새로 고칠 수 있습니다.

AI 작업 상태 버튼
• 맥에서 실행 중인 Claude Code와 naby 작업이 확인 대기인지, 작업 중인지, 쉬는 중인지 버튼에 표시합니다.
• 터미널에서 확인을 기다리면 화면 위쪽에 알림이 뜨고, "터미널 열기"를 누르면 그 창을 맥 화면 앞으로 가져옵니다.
• 버튼을 누르면 작업 중인 터미널이나 naby 창을 앞으로 가져옵니다.

켜짐 상태 버튼
• 맥의 마이크 음소거, 카메라 사용, 와이파이 상태를 버튼 테두리로 보여 줍니다.
• 마이크와 와이파이 버튼은 누를 때마다 켜고 끕니다.

고정 버튼 크기 조절
• 설정에서 화면 아래 고정 버튼 크기를 자동, 작게, 보통, 크게, 아주 크게 중에서 고릅니다.

맥 다시 연결 개선
• 맥을 들고 다른 곳에 다녀와 맥의 주소가 바뀌어도, 아이패드가 같은 네트워크에서 그 맥을 다시 찾아 자동으로 연결합니다.
• QR 코드에 적힌 주소로 연결되지 않으면 같은 네트워크의 맥을 찾아 페어링을 이어 갑니다.

더 많은 아이패드 지원
• iPadOS 17부터 설치할 수 있습니다.

맥 동반 앱 zerodeck Agent 1.0.17
• 위 새 기능을 쓰려면 맥 동반 앱을 1.0.17로 업데이트해야 합니다.
• 손쉬운 사용 권한을 허용하면 몇 초 안에 아이패드의 권한 경고가 사라집니다.
• 아이패드가 설정을 저장할 때 맥 동반 앱이 종료되던 문제를 고쳤습니다.
```

## 4. 설명(1,309/4,000)
직전 설명에서 이용 조건 한 줄만 바꿉니다: "- iPadOS 18 이상" → "- iPadOS 17 이상". 나머지는 그대로입니다.

## 5. App Review Notes(3,965/4,000)
1.0.16 메모의 WHAT'S NEW 내용(현재 앱 탭 기본 묶음, 원인 앱 표시, 화면 설정 공유)은 지우지 않고 서 있는 문단 "CURRENT APP TAB AND MAC LOAD"와 ACCOUNT AND DATA로 옮겼습니다. 자리를 위해 서 있는 문단의 표현만 줄였고, 지운 문단은 없습니다.
```
ACCOUNT AND DATA
No account or login. No developer server. The iPad app talks only to the user's own Mac on the same local network over TLS 1.3 WebSocket (Apple Network framework). Settings (including display settings) are stored on the user's Mac; the iPad keeps a copy. We collect no data.

WHAT'S NEW IN 1.0.17
No new permissions, frameworks or data collection. Privacy answers are unchanged. Minimum iPadOS is now 17.0.
- Live buttons show the latest output of a user's shell command or Shortcut, run on the Mac at a set interval.
- AI status buttons: show whether Claude Code or naby sessions on the Mac are waiting for confirmation, working or idle. zerodeck Agent reads the status files those tools keep on the Mac and sends only project name and state to the iPad. Approval stays in the Mac terminal; the iPad only shows a banner and can bring the terminal to the front.
- Toggle buttons: show Mac microphone mute, camera in use and Wi-Fi state; microphone and Wi-Fi can be switched.
- Pinned button size setting.
- Reconnect: if the Mac's IP changes, the iPad finds the paired Mac again via Bonjour and reconnects.

COMPANION MAC APP (REQUIRED)
zerodeck is a remote button panel for a Mac. It needs the free companion app "zerodeck Agent" (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.17/zerodeck-agent-1.0.17.zip
Or: brew install --cask leonardo204/zerodeck/zerodeck-agent
Guide: https://deck.zerolive.co.kr
Demo video on a real iPad and Mac is attached (App Review Information > Attachment).

HOW TO TEST
The UI is Korean only. Labels are quoted in Korean with English in brackets.
1. On the Mac, unzip and open zerodeck Agent. It appears in the menu bar.
2. On the iPad, open zerodeck and tap "QR 코드로 페어링" (Pair with QR code).
3. On the Mac, click the menu bar icon, then "새 아이패드 연결" (Connect new iPad). A QR code appears for 3 minutes.
4. Scan it with the iPad. The top bar shows the Mac name.
5. Tap buttons on the "시스템" (System) or "미디어" (Media) page, for example volume.
6. Bring Finder to the front on the Mac. The "현재 앱" (Current App) tab shows Finder buttons.
Keyboard actions need Accessibility permission for zerodeck Agent on the Mac. Volume and opening apps work without it.
Without a paired Mac the app shows the connect screen.

CURRENT APP TAB AND MAC LOAD
The "현재 앱" tab has built-in button sets for 15 Mac apps, using only shortcuts from each app's menus. When Mac CPU, load or memory reaches the warning level, the app causing it appears first with a red border. zerodeck Agent reads process names on the Mac and sends them only to the paired iPad.

LOCAL NETWORK
Used to find the Mac with Bonjour (_zerodeck._tcp). Nothing leaves the local network.

CAMERA
Used only to scan the pairing QR code shown on the Mac (VisionKit). No image is saved.

PHOTOS
Used only when the user picks a photo as a button icon. It is sent only to the user's Mac.

SCRIPTS AND SHORTCUTS
Buttons can run Shortcuts, AppleScript or shell commands that the user writes, only on the user's own paired Mac inside zerodeck Agent. The iPad app executes no downloaded code. Script actions can be turned off in the Mac menu bar ("스크립트 동작 허용").

AI PAGE
The "AI" page opens ChatGPT, Claude, Gemini and similar websites in the Mac's default browser. The iPad app calls no AI service or API.

USAGE HISTORY
zerodeck Agent counts which Mac apps are used (bundle ID, time in front, button presses) to sort shortcuts. It never records window titles, typed text or URLs. It stays on the Mac.

UPDATE CHECK (MAC APP ONLY)
zerodeck Agent checks GitHub Releases for its own new version and updates after verifying the code signature. No user data is sent. The iPad app does not do this.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
App icons on buttons are icons of apps installed on the user's Mac, sent by the Mac.
Contact: zerolive7@gmail.com
```

## 6. 바꾸지 않는 것
이름, 부제, 키워드(87/100), 스크린샷 7장, 시연 영상 첨부, 연락처, App Privacy, 가격, 판매 국가, 출시 방식(승인 후 수동 출시)

## 7. 제출과 심사 기록
- 2026-12-14: 맥 에이전트 1.0.17 공증, GitHub 릴리스 v1.0.17(내려받기 링크 200)과 Homebrew 배포(@naby)
- 2026-12-14: 빌드 26 업로드(VALID, usesNonExemptEncryption false, minOsVersion 17.0). 버전 기록 ba12f963 생성, 빌드 26 연결, 문구와 첨부 입력(@naby)
- 2026-12-14 대조(App Store Connect API로 다시 읽어 원문과 글자 단위 비교, 모두 일치)
  - 버전 1.0.17, PREPARE_FOR_SUBMISSION, 승인 후 수동 출시, 저작권 "© 2026 zerolive. All rights reserved."
  - ko 현지화 1개: 프로모션 텍스트 81자, 달라진 사항 655자, 심사 메모 3,938자 원문과 일치
  - 설명 1,309자: 1.0.16 설명에서 "- iPadOS 18 이상"만 "- iPadOS 17 이상"으로 바꾼 값과 일치
  - 키워드 87자, 지원 URL: 1.0.16과 일치. 마케팅 URL 비어 있음(1.0.16과 같음)
  - 연락처(YongSub Lee, +82 10-4417-0915, zerolive7@gmail.com), 데모 계정 불필요: 1.0.16과 일치
  - 첨부 zerodeck-review-demo-540p.mp4(24,654,110바이트) COMPLETE
  - 스크린샷 13인치 아이패드 세트 7장, 01~07 순서, 처리 완료
  - 앱 정보(이름 zerodeck, 부제, 처리방침 URL), 연령 등급 설문: 출시 버전과 같은 값. 진행 중인 심사 제출 없음
- 2026-12-14 09:40(한국 시간): 사용자가 제출. reviewSubmission e3523696 WAITING_FOR_REVIEW, 버전 1.0.17, 빌드 26, 승인 후 수동 출시 유지(API 조회로 확인)
- 2026-12-14: 재연결 수정을 넣으려고 심사 제출 취소(DEVELOPER_REJECTED). 빌드 27(VALID, TestFlight 내부 테스트에서 사용자 확인)로 교체하고, 달라진 사항에 "맥 다시 연결 개선"과 심사 메모에 Reconnect 줄을 추가(@naby)
- 2026-12-14: 빌드 27로 다시 제출(사용자). 상태 WAITING_FOR_REVIEW, 수동 출시 유지 확인(@naby)

- 2026-12-15: 심사 통과 후 출시. App Store 상태 READY_FOR_SALE, 스토어 조회 버전 1.0.17(최소 iPadOS 17.0) 확인.
