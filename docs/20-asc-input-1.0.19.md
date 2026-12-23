# zerodeck 1.0.19 App Store 제출 문서

- 상태: 제출 준비 완료(사용자 제출 대기). 버전 기록 PREPARE_FOR_SUBMISSION, 빌드 30 연결 확인
- 대상: 아이패드 앱 zerodeck(Apple ID 6843932557, 번들 ID com.zerolive.zerodeck)
- 빌드 후보: 1.0.19(30). 빌드 29는 TestFlight 확인 후 화면 변경 요청으로 교체
- 직전 출시 버전: 1.0.17(27), READY_FOR_SALE. 1.0.18(28)은 맥 에이전트만 배포해 App Store 버전이 없음
- 재료 범위: `git log ea79e86..HEAD` 중 아이패드 바이너리 변경 1727ec6, 24eb8eb(알림 오른쪽 패널), 356a400(ZeroDeckKit 알림 프로토콜)과 맥 에이전트 변경 53ab4f6, c827b04
- 선행 조건: 맥 에이전트 1.0.19를 공증해 GitHub 릴리스(v1.0.19)와 Homebrew에 먼저 배포. 맥 알림 기능은 에이전트 1.0.19가 있어야 동작하고, 심사 메모의 내려받기 링크도 v1.0.19 릴리스 파일임

## 1. 직전 출시 버전 대비 변경 사실

| 항목 | 내용 |
|---|---|
| 권한 | 아이패드 변경 없음(Info.plist 권한 문구, PrivacyInfo.xcprivacy 차이 없음). 전체 디스크 접근 권한과 손쉬운 사용 권한은 App Store 밖 맥 에이전트에서 사용자가 허용 |
| 최소 버전 | 변경 없음(iPadOS 17.0) |
| 프레임워크 | 아이패드 변경 없음(Foundation, SwiftUI, ZeroDeckKit만 사용) |
| 데이터 수집 | 변경 없음. 맥 알림(앱 이름, 제목, 본문, 시각)은 사용자 맥과 페어링한 아이패드 사이에서만 오감. App Privacy "수집하지 않음" 유지 |
| 수익화 | 변경 없음 |
| 암호화 | usesNonExemptEncryption false(Info.plist 값으로 업로드 시 이미 설정됨) |

## 2. 프로모션 텍스트(81/170)
직전과 같습니다.
```
버튼 하나로 맥에서 단축키, 앱 실행, 미디어, 창 배치, 단축어를 실행합니다. 맥에서 쓰는 앱이 바뀌면 그 앱에 맞는 버튼으로 화면이 바뀝니다.
```

## 3. 이번 버전에서 달라진 사항(212/4,000)
```
맥 알림 보기
• 화면 위쪽 종 아이콘을 누르면 맥에 온 알림을 아이패드에서 봅니다.
• 아이패드에서 알림을 지우면 맥의 알림 센터에서도 지워집니다.

맥 동반 앱 zerodeck Agent 1.0.19
• 이 기능을 쓰려면 맥 동반 앱을 1.0.19로 업데이트하고, 맥의 시스템 설정에서 zerodeck Agent에 전체 디스크 접근 권한과 손쉬운 사용 권한을 허용해야 합니다.
```

## 4. 설명(1,375/4,000)
직전 설명의 기능 소개 사이("맥 상태와 경고"와 "자주 쓰는 순서로 정렬" 사이)에 아래 문단 하나만 추가합니다. 나머지는 그대로입니다.
```
맥 알림
화면 위쪽 종 아이콘을 누르면 맥에 온 알림을 아이패드에서 보고, 아이패드에서 지우면 맥에서도 지워집니다.
```

## 5. App Review Notes(3,944/4,000)
1.0.17 메모의 WHAT'S NEW 내용(실시간 버튼, AI 작업 상태 버튼, 켜짐 상태 버튼, 재연결)은 서 있는 문단 "LIVE, AI STATUS AND TOGGLE BUTTONS (1.0.17)"로 옮겼습니다. HOW TO TEST에 알림 확인 단계(7번)를 추가했고, 자리를 위해 서 있는 문단의 표현만 줄였습니다. 지운 문단은 없습니다. 고정 버튼 크기 설정 줄은 권한과 무관해 뺐습니다.
```
ACCOUNT AND DATA
No account or login. No developer server. The iPad app talks only to the user's own Mac on the same local network over TLS 1.3 WebSocket. Settings are stored on the user's Mac; the iPad keeps a copy. We collect no data.

WHAT'S NEW IN 1.0.19
No new iPad permissions, frameworks or data collection. Privacy answers are unchanged. Nothing leaves the user's devices.
- Mac notifications: a bell icon in the top bar lists notifications on the user's Mac. zerodeck Agent reads the macOS Notification Center database on the user's own Mac (needs Full Disk Access, granted by the user to the Agent) and sends app name, title, body and time only to the paired iPad on the local network.
- Deleting a notification on the iPad makes the Agent close it on the Mac via Accessibility.

COMPANION MAC APP (REQUIRED)
zerodeck needs the free companion app "zerodeck Agent" (macOS 15 or later), signed with Developer ID and notarized by Apple.
Download: https://github.com/leonardo204/zerodeck/releases/download/v1.0.19/zerodeck-agent-1.0.19.zip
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
Keyboard actions need Accessibility permission for zerodeck Agent on the Mac. Volume and opening apps work without it.

CURRENT APP TAB AND MAC LOAD
The "현재 앱" tab has built-in button sets for 15 Mac apps, using only shortcuts from each app's menus. When Mac CPU, load or memory hits the warning level, the app causing it appears first with a red border. zerodeck Agent reads process names on the Mac and sends them only to the paired iPad.

LIVE, AI STATUS AND TOGGLE BUTTONS (1.0.17)
Live buttons show the output of a user's shell command or Shortcut run on the Mac at a set interval. AI status buttons show if Claude Code or naby sessions on the Mac are waiting, working or idle (the Agent reads their status files, sends only project name and state). Approval stays in the Mac terminal. Toggle buttons show mic mute, camera in use and Wi-Fi. If the Mac's IP changes, the iPad finds it again via Bonjour.

LOCAL NETWORK
Used to find the Mac with Bonjour (_zerodeck._tcp). Nothing leaves the local network.

CAMERA
Used only to scan the pairing QR code shown on the Mac (VisionKit). No image is saved.

PHOTOS
Used only when the user picks a photo as a button icon. It is sent only to the user's Mac.

SCRIPTS AND SHORTCUTS
Buttons can run Shortcuts, AppleScript or shell commands that the user writes, only on the user's own paired Mac inside zerodeck Agent. The iPad app runs no downloaded code. Scripts can be turned off in the Mac menu bar ("스크립트 동작 허용").

AI PAGE
The "AI" page opens ChatGPT, Claude, Gemini and similar websites in the Mac's default browser. The iPad app calls no AI service or API.

USAGE HISTORY
zerodeck Agent counts which Mac apps are used (bundle ID, time in front, button presses) to sort shortcuts. It never records window titles, typed text or URLs. It stays on the Mac.

UPDATE CHECK (MAC APP ONLY)
zerodeck Agent checks GitHub Releases for its own updates and verifies the code signature. No user data is sent.

ADS AND IAP
No ads, no tracking, no in-app purchases. The app is free.

OTHER
Button app icons come from apps installed on the user's Mac.
Contact: zerolive7@gmail.com
```

## 6. 바꾸지 않는 것
이름, 부제, 키워드(87/100), 지원 URL, 스크린샷 7장, 시연 영상 첨부(같은 파일 재첨부), 연락처, App Privacy, 가격, 판매 국가, 출시 방식(승인 후 수동 출시), 저작권

## 7. 제출과 심사 기록
- 2026-12-23: 빌드 29 보관(Release, generic/platform=iOS)과 업로드(xcodebuild -exportArchive, destination upload). 처리 결과 VALID, minOsVersion 17.0, usesNonExemptEncryption false(@naby)
- 2026-12-23: TestFlight 내부 테스트 상태 IN_BETA_TESTING. "me" 그룹(전체 빌드 접근)에 자동 포함, "내부 테스트" 그룹에 빌드 29 추가(@naby)
- 2026-12-23: 버전 기록 318429d9-df5f-4026-b7ad-966da6ac5fee 생성, 빌드 29 연결, ko 현지화 문구와 심사 메모 입력. 버전을 새로 만들면 심사 첨부가 복사되지 않아 1.0.17과 같은 영상(체크섬 d2626397079e4dfe6a654ee17f0c5887)을 다시 첨부(@naby)
- 2026-12-23 대조(App Store Connect API로 다시 읽어 원문과 글자 단위 비교, 모두 일치)
  - 버전 1.0.19, PREPARE_FOR_SUBMISSION, 승인 후 수동 출시, 저작권 "© 2026 zerolive. All rights reserved."
  - 빌드 29(c12b2159-4a76-4f74-906e-58176707ed1e) 연결
  - ko 현지화 1개: 프로모션 텍스트 81자(1.0.17과 일치), 달라진 사항 212자, 설명 1,375자, 키워드와 지원 URL 1.0.17과 일치
  - 심사 메모 3,944자, 연락처(YongSub Lee, +82 10-4417-0915, zerolive7@gmail.com), 데모 계정 불필요
  - 첨부 zerodeck-review-demo-540p.mp4(24,654,110바이트) COMPLETE
  - 진행 중인 심사 제출 없음. "심사에 제출"은 사용자가 직접 누름
- 2026-12-23: 사용자가 TestFlight에서 빌드 29를 확인한 뒤 화면 변경을 요청. 맥 알림을 시트 대신 오른쪽 고정 패널(너비 340pt, 버튼 그리드 자리를 나눠 씀)로 바꾸고, 맥 상태 표시와 따로 켜고 끄도록 함. 종 버튼은 패널 토글, 켜 둔 상태는 기기에 저장, 가로 폭이 좁을 때만 시트(24eb8eb). 달라진 사항과 심사 메모 문구는 이 변경과 맞아 그대로 둠(@naby)
- 2026-12-23: 빌드 30 보관과 업로드. 처리 결과 VALID(a501a71c-be11-4c1e-85cb-10e18b5f9b4a), minOsVersion 17.0, usesNonExemptEncryption false. TestFlight 내부 테스트 IN_BETA_TESTING, "me" 그룹 자동 포함, "내부 테스트" 그룹에 추가(@naby)
- 2026-12-23: 버전 1.0.19에 연결한 빌드를 29에서 30으로 교체. 다시 읽어 PREPARE_FOR_SUBMISSION, 빌드 30 연결, 진행 중인 심사 제출 없음 확인(@naby)
