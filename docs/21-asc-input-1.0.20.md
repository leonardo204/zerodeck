# zerodeck 1.0.20 App Store 제출 문서

- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557), 빌드 36, 커밋 baf43c2
- 버전 기록: 318429d9-df5f-4026-b7ad-966da6ac5fee. 제출하지 않은 1.0.19 기록의 버전 이름을 1.0.20으로 바꾸고 빌드를 30에서 36으로 교체
- 선행 조건: 맥 에이전트 1.0.20 배포 완료(GitHub 릴리스 v1.0.20, Homebrew)
- 바꾸지 않은 것: 이름, 부제, 프로모션 텍스트, 키워드, 지원 URL, 스크린샷 7장, 시연 영상, 연락처, App Privacy, 가격, 판매 국가, 승인 후 수동 출시

## 1. 이번 버전에서 달라진 사항(384/4,000)
```
맥 알림 보기
• 화면 위쪽 종 아이콘을 누르면 맥에 온 알림을 앱별로 묶어 보여 줍니다.
• 새 알림이 오면 알림 화면이 자동으로 열립니다. 설정에서 끌 수 있습니다.
• 아이패드에서 지운 알림은 아이패드 목록에서만 사라지고, 맥의 알림은 그대로 있습니다.

AI 작업 확인 대기 알림
• 작업을 띄운 맥 앱의 이름과 작업 이름을 보여 주고, 열기 버튼을 누르면 맥에서 그 앱을 앞으로 가져옵니다.
• 오른쪽 닫기 버튼으로 알림을 닫을 수 있습니다.

맥 동반 앱 zerodeck Agent 1.0.20
• 새 기능을 쓰려면 맥 동반 앱을 1.0.20으로 업데이트해 주세요. 맥 알림을 보려면 맥의 시스템 설정에서 zerodeck Agent에 전체 디스크 접근 권한도 허용해야 합니다.
```

## 2. 설명(1438/4,000)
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

맥 알림
맥에 온 알림을 아이패드 화면 오른쪽에서 앱별로 묶어 보여 줍니다. 새 알림이 오면 알림 화면이 자동으로 열리며, 설정에서 끌 수 있습니다. 아이패드에서 지운 알림은 아이패드 목록에서만 사라지고 맥에는 그대로 있습니다.

자주 쓰는 순서로 정렬
맥에서 자주 쓰는 앱을 앞쪽에 놓고, 빈칸은 자주 쓰는 앱으로 채웁니다. 이용 기록은 사용자의 맥에만 저장되며 언제든 지울 수 있습니다.

테마와 화면 유지
테마 7종(시스템 설정, 밝은 화면, 어두운 화면, 저전력, 색 테마 3종)을 제공합니다. 앱을 켜 두는 동안 화면이 꺼지지 않게 할 수 있습니다.

안전한 연결
같은 와이파이에서 QR 코드로 페어링하고 TLS 1.3으로 암호화해 통신합니다. 외부 서버를 거치지 않으며, 개발자는 어떤 데이터도 수집하지 않습니다.

이용 조건
- iPadOS 17 이상
- macOS 15 이상 맥과 무료 동반 앱 zerodeck Agent
- 아이패드와 맥이 같은 네트워크에 있어야 합니다
- 키 입력 동작은 맥의 손쉬운 사용 권한이 필요합니다
```

## 3. App Review Notes(3998/4,000)
```
ACCOUNT AND DATA
No account or login. No developer server. The iPad app talks only to the user's own Mac on the same local network over TLS 1.3 WebSocket. Settings are stored on the user's Mac; the iPad keeps a copy. We collect no data.

WHAT'S NEW IN 1.0.20
No new iPad permissions, frameworks or data collection. Privacy answers are unchanged. Nothing leaves the user's devices.
- Mac notifications: a bell icon in the top bar lists notifications on the user's Mac. zerodeck Agent reads the macOS Notification Center database on the user's own Mac (needs Full Disk Access, granted by the user to the Agent) and sends app name, title, body and time only to the paired iPad on the local network.
- Clearing a notification only hides it on the iPad. Mac notifications are never changed. The panel opens on new notifications; a setting turns this off.
- The banner for a waiting AI session shows the host app and task name and can be closed.

COMPANION MAC APP (REQUIRED)
zerodeck needs the free companion app "zerodeck Agent" (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.20/zerodeck-agent-1.0.20.zip
Or: brew install --cask leonardo204/zerodeck/zerodeck-agent
Guide: https://deck.zerolive.co.kr
Demo video on a real iPad and Mac is attached.

HOW TO TEST
The UI is Korean only; English in brackets.
1. On the Mac, unzip and open zerodeck Agent. It appears in the menu bar.
2. On the iPad, open zerodeck and tap "QR 코드로 페어링" (Pair with QR code).
3. On the Mac, click the menu bar icon, then "새 아이패드 연결" (Connect new iPad). A QR code appears for 3 minutes.
4. Scan it with the iPad. The top bar shows the Mac name.
5. Tap buttons on the "시스템" (System) or "미디어" (Media) page, for example volume.
6. Bring Finder to the front on the Mac. The "현재 앱" (Current App) tab shows Finder buttons.
7. For notifications, allow Full Disk Access for zerodeck Agent on the Mac, then tap the bell icon.
Keyboard actions need Accessibility permission for zerodeck Agent on the Mac. Volume works without it.

CURRENT APP TAB AND MAC LOAD
The "현재 앱" tab has built-in button sets for 15 Mac apps, using only shortcuts from each app's menus. When Mac CPU, load or memory hits the warning level, the app causing it appears first with a red border. zerodeck Agent reads process names on the Mac and sends them only to the paired iPad.

LIVE, AI STATUS AND TOGGLE BUTTONS (1.0.17)
Live buttons show the output of a user's shell command or Shortcut run on the Mac at a set interval. AI status buttons show if Claude Code or naby sessions on the Mac are waiting, working or idle (the Agent reads their status files, sends only project, task and app name and state). Approval stays in the Mac terminal. Toggle buttons show mic mute, camera in use and Wi-Fi.

LOCAL NETWORK
Used to find the Mac with Bonjour (_zerodeck._tcp). Nothing leaves the local network.

CAMERA
Used only to scan the pairing QR code shown on the Mac (VisionKit). No image is saved.

PHOTOS
Used only when the user picks a photo as a button icon, sent only to the user's Mac.

SCRIPTS AND SHORTCUTS
Buttons can run Shortcuts, AppleScript or shell commands that the user writes, only on the user's own paired Mac inside zerodeck Agent. The iPad app runs no downloaded code. Scripts can be turned off in the Mac menu bar ("스크립트 동작 허용").

AI PAGE
The "AI" page opens ChatGPT, Claude, Gemini and similar websites in the Mac's default browser. The iPad app calls no AI service or API.

USAGE HISTORY
zerodeck Agent counts which Mac apps are used (bundle ID, time in front, button presses) to sort shortcuts. No window titles, typed text or URLs. It stays on the Mac.

UPDATE CHECK (MAC APP ONLY)
zerodeck Agent checks GitHub Releases for updates and verifies the signature. No user data is sent.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
Button app icons come from apps installed on the user's Mac.
Contact: zerolive7@gmail.com
```

## 4. 제출 기록
- 2026-12-29: 사용자가 TestFlight 빌드 36에서 "Indigo 열기" 동작을 확인하고 제출을 요청
- 2026-12-29: 버전, 빌드, 문구를 입력하고 다시 읽어 일치 확인 후 App Store Connect API로 심사 제출(나비)
- 2026-12-30: 승인 후 사용자가 출시. App Store 공개 버전 1.0.20 확인(나비)
