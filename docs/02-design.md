# zerodeck 설계서

계획서(/Users/zerolive/work/zerodeck/docs/01-plan.md)와 agy의 계획 검수 보완사항을 바탕으로 작성한 상세 설계입니다. 구현 단계에서 실제로 확인한 뒤 바뀌는 내용은 이 문서에 반영합니다.

## 1. 아키텍처

```
+---------------------------- iPad ----------------------------+
| zerodeck (SwiftUI)                                           |
|  DeckView / EditorView / PairingView / SettingsView          |
|  DeckStore (설정 사본, 화면 상태)                              |
|  ConnectionManager (검색, 연결, 재연결, 인증서 대조)            |
|  AssetCache (이미지 해시별 보관)                               |
+------------------------------+-------------------------------+
                               | WebSocket over TLS (JSON + 이진 프레임)
                               | Bonjour `_zerodeck._tcp` 또는 IP 직접 입력
+------------------------------+-------------------------------+
| zerodeck Agent (AppKit 메뉴 막대 앱, 샌드박스 미적용)            |
|  AgentServer (NWListener, 세션 관리)                          |
|  PairingService / TrustStore (토큰, 인증서)                    |
|  ConfigStore (설정 원본 JSON, 이미지 파일)                      |
|  ActionExecutor (동작 큐, 제한 시간)                           |
|  FrontAppMonitor / NowPlayingMonitor / SystemStatsMonitor    |
|  PermissionMonitor (손쉬운 사용, 자동화 권한 상태)               |
+--------------------------------------------------------------+
        공용: ZeroDeckKit (데이터 모델, 메시지 규격, 격자 계산, 암호 유틸)
```

- 맥 에이전트가 서버, 아이패드가 클라이언트입니다.
- 설정 원본은 맥에 있고, 아이패드는 사본을 보관합니다.
- 맥 에이전트는 아이패드가 하나도 연결되지 않으면 상태 수집을 멈추고 연결 대기만 합니다.

## 2. 저장소와 모듈 구조

```
zerodeck/
  project.yml                    xcodegen 설정(아이패드 앱, 맥 에이전트, 테스트 대상)
  Config/
    Signing.xcconfig             DEVELOPMENT_TEAM 변수(무료/유료 계정 전환용)
  Packages/ZeroDeckKit/
    Package.swift
    Sources/ZeroDeckKit/
      Model/        Profile, Page, DeckItem, Button, Action, Icon, ButtonStyle
      Protocol/     Envelope, MessageType, 각 메시지 payload, ErrorCode
      Layout/       GridCalculator (창 크기 → 열, 행, 버튼 크기)
      Security/     PairingProof, Fingerprint, TokenHash
    Tests/ZeroDeckKitTests/
  Apps/iPad/
    App/            ZeroDeckApp, AppState
    Connection/     ConnectionManager, BonjourBrowser, PinnedTLS
    Deck/           DeckView, PageView, ButtonCell, FolderBar, NowPlayingBar
    Editor/         EditorView, ButtonEditorSheet, ActionPicker, IconPicker
    Pairing/        PairingView, ManualHostView
    Assets.xcassets 앱 아이콘(밝은, 어두운, 색조)
  Apps/MacAgent/
    App/            AgentApp, MenuBarController, StatusMenuView
    Server/         AgentServer, ClientSession, MessageRouter
    Security/       IdentityStore, TrustStore, PairingService
    Config/         ConfigStore, AssetStore
    Actions/        ActionExecutor, KeyboardActions, AppActions, MediaActions,
                    AudioActions, ScriptActions, SystemActions, TargetActivator
    Monitors/       FrontAppMonitor, NowPlayingMonitor, SystemStatsMonitor,
                    PermissionMonitor
    Resources/      AppIcon, MenuBarIcon(템플릿), DefaultProfile.json
  Tests/
    MacAgentTests/
    iPadAppTests/
  docs/
```

- 번들 식별자: `com.zerolive.zerodeck`(아이패드), `com.leonardo204.zerodeck.agent`(맥)
- 외부 패키지: 쓰지 않습니다. M1에서 인증서 생성 방식을 macOS 기본 `/usr/bin/openssl`로 바꾸면서 `swift-certificates`가 필요 없어졌습니다(3절 서버 인증서 참고). 공용 패키지는 애플 기본 CryptoKit, Network.framework만 씁니다.
- 통신 코드(서버, 클라이언트, Bonjour 검색, 신뢰 목록)는 공용 패키지의 `Net/`에 두어 `swift test`로 실제 TLS 연결까지 시험합니다.
- 맥 에이전트는 Dock에 표시하지 않습니다(`LSUIElement = YES`).

## 3. 통신, 페어링, 보안 프로토콜

### 연결 수립

1. 맥 에이전트가 `NWListener`로 TLS 1.3 WebSocket 서버를 엽니다. 기본 포트는 52520이고, 사용 중이면 운영체제가 정한 빈 포트를 씁니다.
2. Bonjour로 `_zerodeck._tcp` 서비스를 알립니다. TXT 레코드에는 다음 값을 넣습니다.
   - `v=1`(프로토콜 버전)
   - `id=<에이전트 ID 앞 8자리>`
   - `name=<맥 이름>`
3. 아이패드는 `NWBrowser`로 맥을 찾거나, 사용자가 입력한 IP 주소와 포트로 접속합니다.
4. TLS 연결 중 아이패드의 인증서 검증 처리기(`sec_protocol_options_set_verify_block`)가 서버 인증서의 SHA-256 지문을 계산합니다.
   - 저장된 지문이 있으면 일치할 때만 연결을 계속합니다.
   - 저장된 지문이 없으면 페어링 모드로만 연결을 허용합니다.

### 서버 인증서

M1 구현 중 방식을 바꿨습니다. 처음 설계(데이터 보호 키체인 저장, 실패 시 파일 저장)는 아래 이유로 파일 방식 하나로 정리했습니다.

- 생성: 맥 에이전트가 처음 실행할 때 `/usr/bin/openssl`(macOS 기본 LibreSSL 3.3.6)로 RSA 2048 키와 유효 기간 10년의 자체 서명 인증서를 만들고 PKCS#12 파일로 묶습니다. 묶은 직후 암호 없는 개인 키 파일(`key.pem`)은 지웁니다(M2 보완). 주체 이름은 `zerodeck-agent-<에이전트 ID 앞 8자리>`입니다.
- 불러오기: `SecPKCS12Import`에 `kSecImportToMemoryOnly`(macOS 15 이상) 옵션을 주어 키를 메모리에만 불러옵니다. 키체인을 전혀 쓰지 않으므로 비밀번호 확인 창, -34018 오류, 재빌드 후 권한 초기화 문제가 생기지 않습니다.
- 저장: `~/Library/Application Support/zerodeck/identity/`(폴더 0700)에 `key.pem`, `cert.pem`, `identity.p12`, `identity.pass`(파일 0600)를 둡니다. 보호 수준은 `~/.ssh` 개인 키와 같은 파일 권한 수준입니다.
- RSA를 쓰는 이유: P-256(EC) 키로 만든 PKCS#12는 메모리 전용 불러오기에서 `SecPKCS12Import`가 예외로 종료되는 것을 M1에서 확인했습니다. RSA 2048 키는 정상으로 불러와지고 TLS 1.3 서명도 동작합니다.
- 메뉴 막대 창의 "인증서 다시 만들기"를 누르면 새 인증서를 만들고 모든 기기의 페어링을 해제합니다. 아이패드는 저장된 지문과 달라 TLS 단계에서 연결을 거절하고(인증서 변경 안내), 사용자가 "이 맥과 다시 페어링"을 눌러 새로 페어링합니다. `auth.fail(identity_reset)`은 지문을 저장하지 않은 상태로 예전 토큰을 보낸 경우에만 나옵니다.

### 다른 맥과 새로 페어링(M2 보완)

- 아이패드는 저장된 맥과 같은 대상(Bonjour 이름 또는 IP 주소와 포트)에 연결할 때만 저장된 지문과 토큰을 씁니다.
- 다른 대상을 고르면 지문 대조 없이 페어링 모드로 연결합니다. 새 맥과 페어링에 성공하면 저장 정보를 새 맥으로 바꾸고, 중간에 실패하면 원래 저장된 맥으로 재연결합니다.

### WebSocket 연결 대상

- Network.framework의 WebSocket 클라이언트는 `wss://호스트:포트/` 형태의 주소 대상이어야 HTTP 업그레이드 요청을 만듭니다. 호스트와 포트 대상(`hostPort`)으로 열면 TLS 핸드셰이크 뒤 연결이 끊기는 것(POSIX 53)을 M1에서 확인했습니다.
- 그래서 Bonjour로 찾은 맥은 먼저 TCP로 잠깐 연결해 실제 IP 주소와 포트를 얻고(IPv4 우선), 그 주소로 `wss://` 대상을 만들어 연결합니다. IPv6 주소는 대괄호로 감싸고 인터페이스 구분 기호 `%`를 `%25`로 바꿉니다.

### 페어링

```
iPad                                         Mac Agent
 |--- TLS 연결(지문 미저장) --------------------->|
 |<-- hello {agentId, name, serverNonce} ---------|  메뉴 막대 창에 6자리 번호 표시(3분 유효)
 |  사용자가 번호 입력                             |
 |--- pair.request {deviceId, deviceName,         |
 |      clientNonce, proof} --------------------->|
 |     proof = HMAC-SHA256(key: 번호,             |
 |       data: 아이패드가 본 인증서 지문 || serverNonce || clientNonce)
 |                                                |  같은 방식으로 계산해 대조
 |<-- pair.accept {token(32바이트, Base64)} -------|  성공: 토큰의 SHA-256만 저장
 |  지문과 토큰을 아이패드 키체인에 저장            |  실패: pair.reject, 5회 실패 시 번호 재발급
```

- proof에 아이패드가 본 인증서 지문을 넣는 이유: 중간에서 다른 인증서를 보여 주는 공격자가 있으면 지문이 달라져 맥에서 대조가 실패합니다.
### QR 페어링(기본 흐름)

1. 아이패드 앱을 설치하고 "맥 연결" 화면에서 "QR 코드로 페어링"을 누릅니다.
2. 맥 메뉴 막대 창에서 "새 아이패드 연결"을 누르면 6자리 번호와 함께 QR 코드가 나옵니다(3분 유효).
3. 아이패드 카메라(VisionKit 스캐너)나 기본 카메라 앱으로 QR 코드를 읽으면 페어링을 마칩니다.

- QR 내용: `zerodeck://pair?v=1&n=<맥 이름>&h=<IPv4,IPv4>&p=<포트>&c=<6자리 번호>&f=<인증서 지문 base64url>`(`ZeroDeckKit/Security/PairingLink.swift`)
  - 주소는 맥의 `en*` 인터페이스 IPv4 주소를 4개까지 담습니다(루프백, 링크 로컬, VPN 등 가상 인터페이스 제외).
- 아이패드 처리(`ConnectionManager.pair(with:)`)
  - 담긴 주소를 차례로 시도하고, 주소 하나에 5초 안에 연결되지 않으면 다음 주소로 넘어갑니다.
  - TLS 단계에서 받은 인증서 지문이 QR의 `f`와 다르면 번호를 보내기 전에 연결을 끊습니다(`DeckClient`의 `expectedFingerprint`). 그래서 QR 흐름에서는 인증서 확인 값 4자리를 눈으로 대조할 필요가 없습니다.
  - 지문이 같으면 QR의 번호로 기존 `pair.request`를 바로 보냅니다. 메시지 규격은 바뀌지 않았습니다.
  - QR 페어링은 저장된 페어링 정보와 관계없이 항상 새로 페어링합니다. 실패하면 원래 저장된 맥으로 재연결합니다.
- 번호의 1회 사용, 3분 유효, 5회 실패 시 재발급 규칙은 그대로입니다.
- 아이패드 권한: 카메라(`NSCameraUsageDescription`). URL 스킴 `zerodeck`을 등록해 기본 카메라 앱으로 읽어도 앱이 열립니다.
- 번호로 연결(보조 흐름): 카메라를 쓸 수 없으면 "번호로 연결"에서 찾은 맥이나 IP 주소를 고르고 번호를 입력합니다. 이때는 인증서 확인 값 4자리를 대조합니다.

- 알려진 한계: 공격자가 proof를 가로채면 6자리 번호(100만 가지)를 오프라인으로 대입할 수 있습니다.
  - 번호 유효 시간을 3분으로 제한합니다.
  - 페어링할 때 양쪽 화면에 지문 앞 4자리를 함께 보여 주어 사용자가 눈으로 대조할 수 있게 합니다.
  - 가정용 와이파이를 대상으로 하는 앱이므로 이 수준으로 정하고, 더 강한 방식(SPAKE2 등)은 이후 버전에서 검토합니다.

### 인증과 세션

- 이후 연결마다 `auth {deviceId, token}`을 보냅니다. 맥은 토큰 해시를 대조하고, 결과로 `auth.ok {configVersion, frontApp, states}`를 보냅니다.
- 인증 전에는 `hello`, `pair.request`, `auth`만 처리하고 나머지 메시지는 `E_UNAUTHORIZED`로 거절합니다.
- 인증 거절: 토큰이 맞지 않으면 맥은 `auth.fail {reason}`을 보내고 연결을 끊습니다.
  - reason 값: `revoked`(페어링 해제), `unknown_device`(모르는 기기), `identity_reset`(인증서 재생성)
  - 아이패드는 `auth.fail`을 받으면 자동 재연결을 멈춥니다. 저장된 토큰과 인증서 지문을 지우고 페어링 화면으로 이동해 사유를 표시합니다.
  - 네트워크 오류로 끊긴 경우에만 자동 재연결을 합니다. 이렇게 해서 거절된 기기가 계속 재연결을 시도하지 않게 합니다.
- 맥 메뉴 막대 창에서 기기별로 페어링을 해제할 수 있습니다. 해제하면 해당 기기의 연결을 바로 끊습니다.

### 연결 유지와 재연결

- WebSocket 연결 확인 신호(ping)를 10초마다 보내고, 25초 동안 응답이 없으면 연결을 끊고 재연결합니다.
- 재연결 간격은 1, 2, 4, 8초로 늘리고 최대 15초에서 멈춥니다. 앱이 다시 화면에 나오면(`scenePhase == .active`) 즉시 재연결합니다.
- 재연결 후 `auth.ok`의 `configVersion`이 사본과 다르면 `config.get`으로 전체 설정을 다시 받습니다.
- 맥의 IP 주소가 바뀐 경우: 저장된 대상을 한 번 시도하고, 실패하면 Bonjour에서 에이전트 ID가 같은 맥을 찾아 연결합니다. 네트워크 변경은 `NWPathMonitor`로 감지합니다. 자세한 순서는 `docs/19-reconnect.md`에 적었습니다.

### 처리 분리

- 맥 에이전트의 작업 분리
  - 통신: `AgentServer` 전용 큐에서 처리합니다.
  - 동작 실행: `ActionExecutor` actor에서 처리합니다.
  - 상태 수집: 모니터별 큐에서 처리합니다.
- AppleScript나 셸 명령이 오래 걸려도 연결 확인 신호 응답은 막히지 않습니다.
- 동작은 기기별로 순서대로 실행합니다. 대기열이 20개를 넘으면 새 요청을 `E_BUSY`로 거절합니다.

## 4. 데이터 모델

설정 원본은 `~/Library/Application Support/zerodeck/config.json`에 저장하고, 이미지는 같은 폴더의 `assets/<sha256>.png`에 저장합니다.

```swift
struct DeckConfig: Codable {
  var schemaVersion: Int          // 1
  var version: Int                // 저장할 때마다 1 증가
  var profiles: [Profile]
  var defaultProfileId: UUID
  var autoSwitch: Bool            // 프로필 자동 전환 사용 여부
}

struct Profile: Codable, Identifiable {
  var id: UUID
  var name: String
  var bundleIds: [String]         // 이 앱이 앞에 오면 자동 전환
  var pages: [Page]
}

struct Page: Codable, Identifiable {
  var id: UUID
  var name: String
  var layout: GridLayout          // .auto 또는 .fixed(columns, rows)
  var items: [DeckItem]           // 순서 목록, 창 크기에 맞춰 순서대로 배치
}

enum DeckItem: Codable {
  case button(DeckButton)
  case folder(Folder)             // Folder { id, title, icon, style, items: [DeckItem] }
  case spacer(id: UUID)           // 빈칸
}

struct DeckButton: Codable, Identifiable {
  var id: UUID
  var title: String
  var icon: Icon                  // .symbol(name) / .appIcon(bundleId) / .image(sha256) / .none
  var style: ButtonStyle          // 배경색 팔레트 번호, 글자색 자동
  var action: Action
  var stateBinding: StateBinding? // .muted / .playing / .appRunning(bundleId)
}
```

- 폴더는 1단계까지만 허용합니다. 폴더 안에 폴더를 넣지 않아 화면 이동이 단순해집니다.
- 설정 저장 규칙
  - 아이패드는 `config.save {baseVersion, config}`을 보냅니다.
  - 맥은 `baseVersion`이 현재 `version`과 같을 때만 저장하고, 다르면 `E_CONFLICT`를 돌려줍니다.
  - 아이패드는 `E_CONFLICT`를 받으면 최신 설정을 다시 받고 사용자에게 알립니다.
- 처음 실행할 때 기본 프로필(미디어, 앱, 시스템 페이지)을 `DefaultProfile.json`에서 만듭니다.

## 5. 메시지 규격

모든 텍스트 메시지는 다음 형식의 JSON입니다.

```json
{ "v": 1, "id": "8f1c...", "type": "action.run", "payload": { } }
```

- `id`는 요청마다 새로 만들고, 응답은 같은 `id`를 `replyTo`에 넣습니다.

| 종류 | 방향 | 내용 |
|---|---|---|
| `hello` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>agentId, name, serverNonce, protocolVersion</li></ul> |
| `pair.request`, `pair.accept`, `pair.reject` | <ul><li>양방향</li></ul> | <ul><li>3절 페어링 참고</li></ul> |
| `auth`, `auth.ok`, `auth.fail` | <ul><li>양방향</li></ul> | <ul><li>deviceId, token</li><li>configVersion, frontApp, states</li><li>reason(3절 인증 거절 참고)</li></ul> |
| `config.get`, `config.full` | <ul><li>아이패드 → 맥, 맥 → 아이패드</li></ul> | <ul><li>전체 설정</li></ul> |
| `config.save`, `config.saved` | <ul><li>아이패드 → 맥, 맥 → 아이패드</li></ul> | <ul><li>baseVersion, config</li><li>새 version</li></ul> |
| `config.changed` | <ul><li>맥 → 모든 아이패드</li></ul> | <ul><li>새 version(받은 쪽이 다시 요청)</li></ul> |
| `asset.get`, `asset.put` | <ul><li>양방향</li></ul> | <ul><li>sha256 목록</li><li>이진 프레임: 해시 32바이트 + PNG 데이터</li></ul> |
| `appicon.get`, `appicon.info` | <ul><li>아이패드 → 맥, 맥 → 아이패드</li></ul> | <ul><li>bundleIds 목록</li><li>응답은 JSON `{items: [{bundleId, sha256}]}`. 아이패드는 보관하지 않은 해시만 `asset.get`으로 요청</li></ul> |
| `asset.stored`, `asset.missing` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>asset.put 저장 완료 해시</li><li>찾지 못한 해시 목록(JSON)</li></ul> |
| `apps.list` | <ul><li>아이패드 → 맥</li></ul> | <ul><li>설치된 앱 목록(이름, bundleId), 편집 화면용</li></ul> |
| `shortcuts.list` | <ul><li>아이패드 → 맥</li></ul> | <ul><li>단축어 이름 목록, 편집 화면용</li></ul> |
| `action.run`, `action.result` | <ul><li>아이패드 → 맥, 맥 → 아이패드</li></ul> | <ul><li>action(6절)</li><li>ok, errorCode, message, elapsedMs</li></ul> |
| `state.frontApp` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>bundleId, name</li></ul> |
| `state.nowPlaying` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>source, title, artist, album, isPlaying, artworkSha256</li></ul> |
| `state.system` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>cpu, memUsed, memTotal, netIn, netOut(2초 간격)</li></ul> |
| `state.toggles` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>muted, volume, 실행 중 앱 목록 변화</li></ul> |
| `state.permissions` | <ul><li>맥 → 아이패드</li></ul> | <ul><li>accessibility, automation(앱별)</li></ul> |
| `subscribe` | <ul><li>아이패드 → 맥</li></ul> | <ul><li>system(시스템 상태 화면 표시 여부), nowPlaying</li></ul> |

- 이미지 규칙: 최대 256×256 PNG, 1개당 최대 512KB. 아이패드에서 사진을 고르면 이 크기로 줄인 뒤 전송합니다.
- 이진 프레임은 항상 `해시 32바이트 + PNG 데이터` 형식이고, 해시로만 연결합니다. 앱 아이콘도 `appicon.info`로 해시를 먼저 받으므로 여러 개를 동시에 요청해도 어느 앱 아이콘인지 구분됩니다.
- 이진 프레임을 받으면 PNG의 SHA-256을 다시 계산해 앞 32바이트와 대조하고, 다르면 버립니다.
- 조회 실패: 맥에 없는 해시는 이진 프레임 대신 `asset.missing` JSON으로 알립니다. 아이패드는 해당 버튼을 기본 기호 아이콘으로 표시합니다.
- 저장 순서: 아이패드에서 새 사진 아이콘을 넣으면 `asset.put`을 보내고 `asset.stored`를 받은 뒤에 `config.save`를 보냅니다. 맥은 `config.save` 안의 이미지 해시가 저장소에 없으면 `E_INVALID`로 거절합니다.
- 아이패드는 해시별로 디스크에 보관하고, 없는 해시만 `asset.get`으로 요청합니다.
- 맥 앱 아이콘은 `NSWorkspace.icon(forFile:)`을 128px PNG로 만들어 맥과 아이패드 양쪽에 보관합니다.

### 오류 코드

| 코드 | 의미 |
|---|---|
| `E_UNAUTHORIZED` | 인증 전 요청 |
| `E_AUTH` | 토큰 불일치(`auth.fail`과 함께 사용) |
| `E_PAIR_CODE` | 페어링 번호 불일치 |
| `E_PAIR_LOCKED` | 5회 실패로 번호 재발급 |
| `E_CONFLICT` | 설정 버전 충돌 |
| `E_BUSY` | 동작 대기열 초과 |
| `E_PERMISSION_ACCESSIBILITY` | 손쉬운 사용 권한 없음 |
| `E_PERMISSION_AUTOMATION` | 자동화 권한 없음(대상 앱 이름 포함) |
| `E_APP_NOT_FOUND` | 대상 앱 없음 |
| `E_ACTIVATE_TIMEOUT` | 대상 앱 활성화 시간 초과(키를 보내지 않음) |
| `E_TIMEOUT` | 동작 제한 시간 초과 |
| `E_SCRIPT` | 스크립트 또는 명령 실행 오류(종료 코드, 오류 출력 앞 500자) |
| `E_INVALID` | 잘못된 동작 정의, 저장소에 없는 이미지 해시 |
| `E_PERMISSION` | 맥 메뉴 막대 창에서 "스크립트 동작 허용"이 꺼져 있음 |

## 6. 동작 스키마와 실행

### 동작 JSON 형식

```json
{ "type": "hotkey",
  "key": "s", "modifiers": ["cmd", "shift"],
  "target": { "bundleId": "com.apple.FinalCut", "returnToPrevious": false } }

{ "type": "text", "text": "안녕하세요", "method": "unicode",
  "target": null }

{ "type": "app.open",  "bundleId": "com.apple.Safari" }
{ "type": "app.quit",  "bundleId": "com.apple.Safari" }
{ "type": "open.url",  "url": "https://github.com" }
{ "type": "open.path", "path": "~/Downloads" }
{ "type": "media",     "command": "playPause" }        // playPause, next, previous
{ "type": "volume",    "command": "up", "step": 6 }     // up, down, set(value 0~100), toggleMute
{ "type": "shortcut",  "name": "집중 모드 켜기", "input": null }
{ "type": "applescript", "source": "tell application \"Finder\" to ..." }
{ "type": "shell",     "command": "open -a Terminal", "timeoutSec": 30 }
{ "type": "system",    "command": "lockScreen" }       // lockScreen, screenshot, missionControl,
                                                         // showDesktop, sleepDisplay
{ "type": "sequence",  "steps": [ {"action": {...}, "delayMs": 200}, ... ] }
{ "type": "page",      "pageId": "..." }               // 아이패드 안에서만 처리
```

- 키 이름은 소문자 문자, 숫자, `f1`~`f20`, `return`, `tab`, `space`, `escape`, `delete`, `left`, `right`, `up`, `down` 등으로 정하고, 공용 패키지의 키코드 표로 변환합니다. 키보드 배열과 상관없이 물리 키 기준(ANSI 배열 키코드)입니다.
- `sequence`는 최대 20단계이고, 안에 `sequence`를 다시 넣지 않습니다.
- 동작별 제한 시간: 기본 10초, `shell`은 지정값(최대 120초), `shortcut`은 60초입니다.

### 실행 분류

| 분류 | 해당 동작 | 처리 |
|---|---|---|
| 전역 시스템 제어 | <ul><li>media, volume, app.open, app.quit, open.url, open.path, shortcut, applescript, shell, system</li></ul> | <ul><li>앞에 있는 앱과 상관없이 바로 실행</li></ul> |
| 대상 앱 키 입력 | <ul><li>`target`이 지정된 hotkey, text</li></ul> | <ul><li>`TargetActivator`로 활성화를 확인한 뒤 전송</li></ul> |
| 현재 앱 키 입력 | <ul><li>`target`이 없는 hotkey, text</li></ul> | <ul><li>지금 앞에 있는 앱에 바로 전송</li></ul> |

### 대상 앱 활성화(TargetActivator)

```
activate(bundleId):
  1. 실행 중이 아니면 NSWorkspace.openApplication(activates: true), 실행 완료까지 최대 5초 대기
  2. frontmostApplication.bundleIdentifier == bundleId 이면 → 3~4 건너뛰고 성공
  3. NSRunningApplication.activate() 호출,
     didActivateApplicationNotification(대상 bundleId)을 최대 1.5초 대기
  4. 50ms 대기 후 frontmostApplication 재확인
     - 대상 앱이 앞이고, 대상 앱의 주 창이 활성 데스크톱에 있으면 → 성공
     - 아니면 50ms 간격으로 재확인, 최대 700ms 추가 대기(다른 데스크톱, 전체 화면 전환 애니메이션)
  5. 끝까지 확인되지 않으면 E_ACTIVATE_TIMEOUT, 키를 보내지 않음
```

- 창이 활성 데스크톱에 있는지는 `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` 결과에 대상 앱 창이 있는지로 판단합니다.
- `returnToPrevious = true`이면 키 입력 후 300ms 뒤에 이전 앱을 다시 활성화합니다.

### 키 입력

- 단축키: `CGEvent(keyboardEventSource:virtualKey:keyDown:)`에 수정 키 플래그를 넣어 `.cghidEventTap`으로 보냅니다. 누르기와 떼기 사이 간격은 10ms입니다.
- 글자 입력
  - `unicode`(기본)
    - `CGEventKeyboardSetUnicodeString`으로 16자(UTF-16 기준)씩 나눠 보내고, 묶음 사이 간격은 5ms입니다.
    - 입력기(한글 조합)를 거치지 않으므로 완성된 글자가 그대로 들어갑니다.
  - `paste`(선택)
    - 현재 클립보드 내용을 보관하고, 글자를 클립보드에 넣은 뒤 Command+V를 보냅니다.
    - 500ms 뒤 원래 내용으로 복원합니다.
    - 일부 앱(터미널 등)에서 유니코드 주입이 안 될 때 씁니다.
  - M2에서 두 방식 모두 TextEdit, Safari, 터미널, VS Code, 카카오톡에서 한글 입력을 확인합니다.

### 시스템 동작

| 명령 | 구현 | 비고 |
|---|---|---|
| lockScreen | <ul><li>Control+Command+Q 키 입력</li><li>1초 뒤 `CGSessionCopyCurrentDictionary`의 화면 잠금 상태 확인</li><li>잠기지 않았으면 `pmset displaysleepnow`</li></ul> | <ul><li>`pmset`은 화면만 끄므로, 시스템 설정에서 "즉시 암호 요구"가 켜져 있어야 잠김</li><li>M2에서 실제 잠금 확인</li></ul> |
| screenshot | <ul><li>Command+Shift+5 키 입력(스크린샷 도구 열기)</li></ul> | <ul><li>버튼 설정에서 Command+Shift+3, 4 중 선택</li></ul> |
| missionControl | <ul><li>`open -a "Mission Control"`</li></ul> | |
| showDesktop | <ul><li>F11 키 입력</li></ul> | <ul><li>사용자 키 설정에 따라 다를 수 있음</li></ul> |
| sleepDisplay | <ul><li>`pmset displaysleepnow`</li></ul> | |

### 미디어와 볼륨

- 미디어 키: `NSEvent.otherEvent(with: .systemDefined, subtype: 8)`로 `NX_KEYTYPE_PLAY`, `NX_KEYTYPE_NEXT`, `NX_KEYTYPE_PREVIOUS` 신호를 만들어 보냅니다. 마지막으로 재생한 앱이 신호를 받습니다.
- 볼륨: CoreAudio 기본 출력 장치의 `kAudioHardwareServiceDeviceProperty_VirtualMainVolume`과 `kAudioDevicePropertyMute`를 읽고 씁니다. 볼륨 조절을 지원하지 않는 장치(일부 HDMI 장치)면 `E_INVALID`와 안내 문구를 돌려줍니다.

### 스크립트와 셸

- AppleScript: M2에서 `NSAppleScript` 대신 `/usr/bin/osascript`에 표준 입력으로 스크립트를 넘겨 실행하도록 바꿨습니다. `NSAppleScript`는 실행 중 멈출 수 없어 제한 시간을 지킬 수 없기 때문입니다. 제한 시간(10초)을 넘기면 프로세스를 종료합니다. 오류 출력에 -1743, -1744(자동화 권한 거부)가 있으면 `E_PERMISSION_AUTOMATION`으로 바꿉니다.
- 셸: `/bin/zsh -lc <command>`를 `Process`로 실행하고, 표준 출력과 오류 출력은 앞 4KB만 보관합니다. 제한 시간을 넘기면 프로세스를 종료하고 `E_TIMEOUT`을 돌려줍니다.
- 단축어: `/usr/bin/shortcuts run "<이름>"`을 셸과 같은 방식으로 실행합니다. 목록은 `shortcuts list`로 가져옵니다.
- 보안: 셸, AppleScript 버튼은 페어링된 기기만 실행할 수 있습니다. 맥 메뉴 막대 창에서 "스크립트 동작 허용" 설정을 끄면 이 두 종류는 `E_PERMISSION`으로 거절합니다(기본: 켜짐).

## 7. 상태 수집

| 모니터 | 수집 방식 | 전송 시점 |
|---|---|---|
| FrontAppMonitor | <ul><li>`NSWorkspace.didActivateApplicationNotification`</li></ul> | <ul><li>앞에 있는 앱이 바뀔 때마다</li></ul> |
| NowPlayingMonitor | <ul><li>분산 알림 `com.apple.Music.playerInfo`, `com.spotify.client.PlaybackStateChanged` 수신</li><li>알림에 곡명, 아티스트, 재생 상태가 들어 있어 별도 조회 없음</li><li>연결 직후 1회만 AppleScript로 현재 상태 조회. 대상 앱이 실행 중일 때만 조회</li><li>앨범 표지는 해당 앱이 실행 중일 때 AppleScript로 1회 받아 해시로 보관</li></ul> | <ul><li>알림을 받을 때</li></ul> |
| SystemStatsMonitor | <ul><li>CPU: `host_processor_info` 차이 계산</li><li>메모리: `host_statistics64`</li><li>네트워크: `getifaddrs` 송수신 바이트 차이</li></ul> | <ul><li>아이패드가 상태 화면을 보고 있을 때만 2초 간격</li></ul> |
| 볼륨과 음소거 | <ul><li>CoreAudio 속성 변경 감지(`AudioObjectAddPropertyListenerBlock`)</li></ul> | <ul><li>바뀔 때마다</li></ul> |
| PermissionMonitor | <ul><li>`AXIsProcessTrusted()`</li></ul> | <ul><li>메뉴 막대 창을 열 때, 동작이 권한 오류로 실패할 때, 권한 안내 화면에서는 2초 간격</li></ul> |

- 아이패드가 하나도 연결되지 않으면 모든 모니터 등록을 해제합니다.
- AppleScript 객체는 미리 컴파일해 재사용하고, 주기 실행은 하지 않습니다. 메모리 목표(50MB 이하)를 지키기 위해서입니다.
- 아이패드는 `subscribe {system: true/false}` 메시지로 상태 화면 표시 여부를 알립니다.

## 8. 화면과 레이아웃

### 격자 계산(GridCalculator)

입력은 사용 가능한 영역 크기, 목표 버튼 크기(기본 120pt, 설정의 "버튼 크기"로 변경), 최소 버튼 크기(88pt), 간격(기본 12pt), 페이지 레이아웃입니다. 출력은 열 수, 행 수, 버튼 한 변 길이입니다.

- M0 구현 중 변경: 처음 식은 최소 크기(88pt)로 열 수를 계산해 iPad mini 세로에서도 7열이 나왔습니다. 계획서의 예상 격자와 맞추기 위해 열과 행 계산은 목표 크기(120pt)로 하고, 최소 크기는 고정 격자 대체 판단에만 씁니다.

```
auto:
  columns = floor((width  + gap) / (preferredSide + gap)), 최소 3, 최대 10
  rows    = floor((height + gap) / (preferredSide + gap)), 최소 2, 최대 8
  side    = min((width - gap*(columns-1)) / columns, (height - gap*(rows-1)) / rows), 최대 160pt
fixed(c, r):
  side = min(위 식에 c, r 대입)
  side < minSize * 0.75 이면 → auto 결과로 대체하고 화면 아래에 "버튼이 너무 작아 자동 배치로 표시합니다" 안내
```

- 버튼은 페이지의 `items` 순서대로 왼쪽 위부터 채웁니다. 한 화면 칸 수(열 × 행)를 넘으면 같은 페이지 안에서 옆으로 넘기는 하위 화면을 만듭니다. 화면 아래 점으로 표시합니다.
- 회전하거나 창 크기가 바뀌면 순서는 그대로 두고 다시 채웁니다. 위치를 좌표로 저장하지 않으므로 회전해도 버튼이 사라지지 않습니다.
- 빈칸은 `spacer` 항목으로 표현합니다.

### 영역 배치

| 창 너비 등급 | 배치 |
|---|---|
| 넓음(regular) | <ul><li>왼쪽: 페이지 목록 사이드바(너비 200pt, 접기 가능)</li><li>가운데: 버튼 격자</li><li>아래: 재생 곡 표시줄(높이 64pt)</li><li>맨 위: 상단 막대(44pt). 연결 상태, 앞에 있는 맥 앱, 프로필 이름, 편집 버튼</li></ul> |
| 좁음(compact) | <ul><li>사이드바 대신 아래 탭 막대에 페이지 표시(최대 5개, 나머지는 "더 보기")</li><li>재생 곡 표시줄은 높이 52pt 간단 모양</li></ul> |

- 폴더를 열면 상단 막대 왼쪽에 "뒤로" 버튼과 폴더 이름을 표시합니다. 뒤로 가기는 격자 칸을 차지하지 않습니다.
- 연결이 끊기면 상단 막대에 붉은 점과 "연결 끊김"을 표시하고, 버튼을 반투명 처리합니다. 누르면 "맥에 연결되지 않았습니다" 안내를 띄웁니다.

### 화면 목록

| 화면 | 내용 |
|---|---|
| 시작 화면 | <ul><li>찾은 맥 목록, "IP 주소로 연결"</li></ul> |
| 페어링 화면 | <ul><li>"QR 코드로 페어링"(카메라 스캔)</li><li>보조: 번호로 연결(6자리 번호 입력, 인증서 지문 앞 4자리 표시)</li></ul> |
| 버튼 패널 | <ul><li>위 영역 배치 참고</li></ul> |
| 편집 상태 | <ul><li>버튼을 길게 눌러 진입, 버튼이 흔들리는 효과</li><li>끌어다 놓아 순서 변경</li><li>빈칸 규칙: 항목 뒤쪽의 남은 칸은 편집 상태에서만 가상 "+" 칸으로 표시하고 저장하지 않음. 가상 칸에 버튼을 넣으면 그 칸 앞의 빈 칸만 `spacer`로 저장</li><li>마지막 항목 뒤에 붙은 `spacer`는 저장할 때 정리</li><li>완료하면 `config.save`</li></ul> |
| 버튼 설정 시트 | <ul><li>이름, 아이콘(기호, 맥 앱 아이콘, 사진), 배경색, 동작 종류 선택과 동작별 입력 항목, 상태 연결</li><li>"테스트 실행" 버튼</li></ul> |
| 프로필 관리 | <ul><li>프로필 추가, 이름 변경, 연결할 맥 앱 지정</li></ul> |
| 설정 | <ul><li>자동 잠금 끄기, 효과음, 버튼 배치 편집(편집 상태로 전환), 테마 7종, 버튼 최소 크기, 연결된 맥 정보, 페어링 해제</li><li>테마: 시스템 설정 따름, 밝은 화면, 어두운 화면, 저전력, 보라, 청록, 남색(앱 아이콘 시안 B 색 기준)</li><li>저전력: 검은 바탕, 그림자·빛 번짐·움직임 효과 끔, 맥 상태 측정 간격 10초(`subscribe.systemIntervalSec`)</li></ul> |

### 편집 구현(M3)

- 편집은 맥에 연결된 상태에서만 시작합니다. 시작할 때 설정 사본을 보관하고, "취소"를 누르면 사본으로 되돌립니다. "완료"를 누르면 `config.save`(baseVersion은 편집을 시작할 때의 버전)로 저장합니다.
- 편집 중에는 맥에서 오는 `config.changed`와 프로필 자동 전환을 무시해 화면이 바뀌지 않게 합니다. 저장이 `E_CONFLICT`로 거절되면 맥의 최신 설정을 다시 받습니다.
- 진입 방법: 상단 막대의 "편집" 또는 버튼을 0.6초 길게 누르기
- 편집 상태에서 버튼을 누르면 설정 시트, 폴더를 누르면 폴더 안으로 들어갑니다(폴더 설정은 길게 누르기 메뉴). "+" 칸을 누르면 새 버튼 또는 폴더를 만듭니다. 끌어다 놓아 순서를 바꿉니다.
- 버튼 설정 시트: 이름, 아이콘(기호 70여 개와 직접 입력, 맥 앱 아이콘, 없음), 배경색 12종, 동작 14종별 입력 항목, 켜진 상태 표시, 저장하지 않고 시험 실행. 이름을 직접 고치기 전에는 동작에 맞춰 이름을 제안합니다.
- 앱 선택은 맥의 `apps.list`(/Applications, /System/Applications 등), 단축어 선택은 `shortcuts.list`(`shortcuts list`) 결과를 씁니다.
- 페이지: 사이드바의 "페이지 추가", 페이지 길게 누르기 메뉴(이름과 아이콘, 배치, 앞으로/뒤로 이동, 삭제). 좁은 창의 아래 탭은 페이지가 5개를 넘으면 4개와 "더 보기"를 보여 줍니다.
- 프로필: 사이드바 머리의 프로필 메뉴에서 직접 고르거나 자동 선택으로 되돌립니다. 프로필 관리에서 추가, 이름, 기본 지정, 연결할 맥 앱(한 앱은 한 프로필에만), 삭제(기본 프로필 제외), 자동 전환 켜기/끄기를 설정합니다.
- 다음 단계(M4)로 미룬 항목: 사진 아이콘(`asset.put`), 맥 앱 아이콘 이미지 표시(`appicon.get`). M4에서 구현했습니다.
- M3 검수 보완(M4에서 반영): 끌어다 놓기는 편집 상태에서만 켭니다. 좁은 창의 아래 탭에 편집 중 "페이지 추가"를 두고, "더 보기" 안의 페이지에도 설정, 순서, 삭제 메뉴를 붙였습니다.

### 상태 표시와 이미지 구현(M4)

- 맥 에이전트의 상태 수집(`StatusHub`)은 아이패드가 1대 이상 연결되었을 때만 켜고, 모두 끊기면 알림 등록과 타이머를 해제합니다.
  - 재생 곡: Music, Spotify 분산 알림. 연결 직후 1회는 실행 중인 앱에만 AppleScript로 묻습니다. 앨범 표지는 Music은 AppleScript 원본 데이터, Spotify는 표지 주소를 받아 256px PNG로 저장합니다(처음 실행할 때 macOS가 자동화 권한을 묻습니다).
  - 볼륨, 음소거: CoreAudio 속성 변경 감지. 기본 출력 장치가 바뀌면 감지를 다시 붙입니다. 실행 중인 앱은 NSWorkspace 실행/종료 알림으로 갱신합니다(`state.toggles`).
  - 시스템 상태: `subscribe {system: true}`를 보낸 기기가 있을 때만 2초 간격으로 측정합니다. 연결이 끊긴 기기의 구독은 정리합니다.
  - 권한: 구독 직후 1회, 동작이 권한 오류로 실패해 상태가 바뀌었을 때 보냅니다.
- 아이패드: 상단 막대의 계기판 버튼으로 맥 상태(CPU, 메모리, 받기, 보내기)를 열고 닫습니다. 열려 있는 동안만 시스템 상태를 구독합니다. 손쉬운 사용 권한이 꺼져 있으면 상단에 안내를 띄웁니다. 재생 곡 표시줄에 앨범 표지, 출처, 볼륨과 음소거를 표시합니다.
- 켜진 상태: 음소거(`state.toggles.muted`), 재생 중(`state.nowPlaying.isPlaying`), 앱 실행 중(`state.toggles.runningApps`)
- 이미지: 아이패드는 연결할 때마다 설정에 쓰인 맥 앱 아이콘과 사진, 앨범 표지 중 보관하지 않은 것을 요청합니다(`appicon.get` → `asset.get`). 받은 이미지 프레임은 해시를 대조한 뒤 캐시 폴더에 저장합니다. 사진 아이콘은 가운데를 정사각형으로 잘라 256px PNG로 만든 뒤 이진 프레임과 `asset.put`으로 올리고, `asset.stored`를 받은 뒤 설정에 씁니다.

### 버튼 시각 규칙

- 모서리 반경: 버튼 한 변의 22%
- 배경색 팔레트 12종(어두운 배경 기준): 회색 `#2C2C34`, 남색 `#27306B`, 파랑 `#1E5BD8`, 청록 `#14B8A6`, 초록 `#22A35A`, 노랑 `#E0A82E`, 주황 `#F07A2B`, 빨강 `#E5484D`, 분홍 `#D6409F`, 보라 `#7C5CFF`, 갈색 `#8A5A3C`, 검정 `#111114`
- 글자색: 배경 밝기에 따라 흰색 또는 검정 자동 선택
- 눌림 효과: 0.92배로 줄었다가 돌아오는 애니메이션(120ms)
- 켜진 상태(`stateBinding` 참): 청록 `#2EE6C5` 테두리 2pt와 바깥 빛 효과
- 실행 결과: 실패하면 버튼에 붉은 테두리를 1초 표시하고 오류 문구 알림
- 앱 배경: `#0E0F14`, 다크 모드 고정(설정에서 밝은 모드 선택 가능)

## 9. 아이콘 디자인안

### 아이패드 앱 아이콘(기본안)

- 크기: 1024×1024 원본 1개(Xcode 단일 크기 아이콘 방식)
- 배경: 왼쪽 위 `#1B1F4B`에서 오른쪽 아래 `#5B3FD9`로 이어지는 대각선 그라데이션
- 가운데: 둥근 사각형 버튼 3×3 격자
  - 칸 크기 200, 간격 44, 모서리 반경 48
  - 기본 칸: 흰색 12% 불투명도와 위쪽 밝은 테두리(흰색 20%)
  - 오른쪽 아래 한 칸: 청록 `#2EE6C5`에서 `#14B8A6` 그라데이션, 바깥 빛 효과(반경 40, 청록 60%)
  - 켜진 칸 안에 "0" 모양 흰색 둥근 고리(굵기 22)
- 어두운 모드 버전: 배경을 `#0B0D1F`에서 `#2A1F6B`로 더 어둡게
- 색조 모드 버전: 회색조 원본(시스템이 색을 입힘)

### 시안 3종(구현 단계에서 제작해 사용자가 선택)

- 사용자 선택: 시안 B(기울어진 패널). 아이패드 앱 아이콘과 맥 에이전트 앱 아이콘에 적용합니다.

| 시안 | 특징 |
|---|---|
| A. 켜진 한 칸 | <ul><li>위 기본안</li></ul> |
| B. 기울어진 패널 | <ul><li>3×3 격자를 약간 기울여 실물 버튼 패널처럼 입체감 표현</li><li>버튼 옆면에 얇은 그림자</li></ul> |
| C. Z 모양 점등 | <ul><li>9칸 중 Z 모양으로 7칸(위 3칸, 가운데 1칸, 아래 3칸)이 켜지고, 나머지 2칸은 어두운 기본 칸</li><li>zerodeck의 Z를 표현</li></ul> |

### 맥 아이콘

- 맥 에이전트 앱 아이콘: 선택된 시안을 macOS 아이콘 규격(둥근 사각형 안 여백 10%, 아래쪽 그림자)에 맞춰 만듭니다.
- 메뉴 막대 아이콘
  - 18×18pt 단색 템플릿 이미지(`isTemplate = true`)
  - 3×3 격자 외곽선만 그립니다.
  - 아이패드가 1대 이상 연결되면 오른쪽 아래 칸을 채운 모양으로 바꿉니다.
  - 권한 문제가 있으면 느낌표 표시를 추가합니다.

### 제작 방식

- macOS 기본 `sips`는 그라데이션과 그림자가 들어간 SVG를 제대로 변환하지 못합니다. 그래서 SVG를 쓰지 않고, CoreGraphics로 직접 그리는 Swift 스크립트(`scripts/make-icons.swift`)로 PNG를 만듭니다. 외부 도구가 필요 없습니다.
- 스크립트는 시안별(A, B, C), 모드별(밝은, 어두운, 색조) 1024px 아이콘, 맥 아이콘 크기 모음, 메뉴 막대 템플릿 아이콘을 만듭니다.
- 결과 PNG는 저장소에 함께 올려, 스크립트를 실행하지 않아도 빌드되게 합니다.

## 10. 권한과 버전별 처리

| 항목 | 설정 |
|---|---|
| 아이패드 Info.plist | <ul><li>`NSLocalNetworkUsageDescription`: "같은 네트워크의 맥을 찾고 연결하기 위해 필요합니다."</li><li>`NSBonjourServices`: `_zerodeck._tcp`</li><li>`NSPhotoLibraryUsageDescription`(사진으로 버튼 이미지를 고를 때만 사용)</li></ul> |
| 맥 Info.plist | <ul><li>`NSLocalNetworkUsageDescription`</li><li>`NSBonjourServices`: `_zerodeck._tcp`</li><li>`NSAppleEventsUsageDescription`: "버튼으로 Music, Spotify, Finder 등 다른 앱을 제어하기 위해 필요합니다."</li><li>`LSUIElement`: YES</li></ul> |
| 맥 권한(Entitlements) | <ul><li>샌드박스 미적용</li><li>`com.apple.security.automation.apple-events`: true(Hardened Runtime 사용 시)</li></ul> |
| 손쉬운 사용 | <ul><li>`AXIsProcessTrustedWithOptions(prompt: true)`로 시스템 안내 창 표시</li><li>메뉴 막대 창에 "시스템 설정 열기" 버튼(`x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`)</li></ul> |
| 서명 | <ul><li>Debug와 Release 모두 같은 `DEVELOPMENT_TEAM`과 "Apple Development" 인증서로 서명</li><li>번들 식별자 고정</li><li>빌드 결과물을 `/Applications/zerodeck Agent.app`에 복사해 실행하는 스크립트 제공(위치가 바뀌어도 권한이 초기화될 수 있기 때문)</li></ul> |

### 버전별 분기 대상

- 최소 버전을 macOS 15, iPadOS 18로 정해 대부분의 분기를 없앴습니다. 남은 분기는 다음과 같습니다.
  - `NSRunningApplication.activate(options:)`: macOS 14부터 옵션 없는 `activate()`가 권장됩니다. 최소 버전이 15라 분기는 필요 없지만, 활성화 실패 시 `activate(options: .activateAllWindows)`로 한 번 더 시도합니다.
  - macOS 26 이상에서 바뀐 API가 있으면 구현 중 `#available(macOS 26, *)`로 분기하고 이 절에 추가합니다.

## 11. 테스트 설계

### 자동 테스트(Swift Testing)

| 대상 | 테스트 내용 |
|---|---|
| ZeroDeckKit 데이터 모델 | <ul><li>모든 동작 종류 JSON 인코딩과 디코딩 왕복</li><li>알 수 없는 동작 종류는 `E_INVALID`</li><li>schemaVersion 1 설정 파일 읽기</li></ul> |
| ZeroDeckKit 메시지 | <ul><li>Envelope 왕복, replyTo 연결</li><li>이진 프레임(해시 + PNG) 분리</li></ul> |
| ZeroDeckKit 보안 | <ul><li>proof 계산 결과를 고정 입력값으로 검증</li><li>지문이 다르면 proof 불일치</li><li>토큰 해시 대조</li></ul> |
| GridCalculator | <ul><li>iPad mini 744×1133, iPad 11인치 820×1180, iPad Pro 13인치 1032×1376(세로, 가로)</li><li>분할 화면 1/2, 1/3 크기</li><li>fixed 격자가 너무 작을 때 auto로 대체</li><li>항목 수가 칸 수를 넘을 때 하위 화면 개수</li></ul> |
| 맥 에이전트 동작 | <ul><li>키 이름 → 키코드, 수정 키 플래그 변환</li><li>글자 16자 분할 결과(한글, 이모지 같은 서로게이트 문자 경계 유지)</li><li>TargetActivator: 가짜 작업 공간 객체로 "이미 앞", "알림 도착", "시간 초과", "다른 데스크톱 지연" 4가지 경우</li><li>셸 제한 시간 초과 시 프로세스 종료와 `E_TIMEOUT`</li><li>동작 대기열 20개 초과 시 `E_BUSY`</li></ul> |
| 맥 에이전트 설정 | <ul><li>baseVersion 불일치 시 `E_CONFLICT`</li><li>저장 후 version 증가, 파일 원자적 저장(임시 파일 후 교체)</li></ul> |
| 통신 통합 | <ul><li>같은 프로세스 안에서 서버와 클라이언트를 띄워 페어링, 인증, 동작 실행, 재연결</li><li>잘못된 번호 5회 후 번호 재발급</li><li>인증서를 바꾸면 클라이언트가 연결 거절</li></ul> |

### 수동 확인(실제 맥과 시뮬레이터)

| 항목 | 방법 | 기준 |
|---|---|---|
| 화면 크기 | <ul><li>iPad mini, iPad 11인치, iPad Pro 13인치 시뮬레이터. 없으면 Xcode 미리보기 크기 지정</li><li>세로, 가로, 분할 화면, 스테이지 매니저 창 크기 변경</li></ul> | <ul><li>잘림, 겹침 없음</li><li>회전 후 순서 유지</li></ul> |
| 대상 앱 단축키 | <ul><li>대상 앱이 뒤에 있음, 이미 앞에 있음, 실행 안 됨, 다른 데스크톱의 전체 화면</li></ul> | <ul><li>모든 경우 대상 앱에만 입력</li><li>실패 시 키 미전송</li></ul> |
| 한글 입력 | <ul><li>TextEdit, Safari, 터미널, VS Code, 카카오톡</li><li>unicode, paste 두 방식</li></ul> | <ul><li>글자 깨짐 없음</li><li>paste 후 클립보드 복원</li></ul> |
| 화면 잠금 | <ul><li>lockScreen 버튼</li></ul> | <ul><li>잠금 화면 표시 확인</li></ul> |
| 권한 | <ul><li>손쉬운 사용 권한을 끈 상태로 단축키 버튼</li></ul> | <ul><li>아이패드에 원인 표시</li><li>권한을 준 뒤 재시작 없이 동작</li></ul> |
| 키체인 | <ul><li>에이전트 재실행 10회, 재빌드 후 실행</li></ul> | <ul><li>비밀번호 확인 창이 뜨지 않음</li><li>인증서 지문 유지</li></ul> |
| 응답 속도 | <ul><li>action.run 전송부터 action.result 수신까지 100회 측정</li></ul> | <ul><li>대상 앱 활성화 없는 동작의 중간값 100ms 이내</li></ul> |
| 자원 사용 | <ul><li>아이패드 연결 상태로 30분, 미연결 상태로 30분</li></ul> | <ul><li>메모리 50MB 이하</li><li>대기 중 CPU 1% 이하</li></ul> |

### 동작 실행 구현 위치(M2)

- 실행 로직은 공용 패키지의 `Actions/`에 두고 macOS에서만 컴파일합니다(`ActionExecutor`, `TargetActivator`, `MacActionPerformer`, `KeyboardSynth`, `MediaKeys`, `SystemAudio`, `ProcessRunner`).
- `TargetActivator`와 `ActionExecutor`는 작업 공간과 실행기를 프로토콜로 받아 가짜 구현으로 자동 테스트합니다.
- 실행 중인 에이전트에 접속하는 종단 간 테스트(`AgentE2ETests`)는 `ZD_E2E_PORT`, `ZD_E2E_CODE` 환경 변수가 있을 때만 실행합니다.

### 마무리 구현(M5)

- M4 검수 보완: 편집 시트에서 맥 앱을 고르면 저장 전이라도 그 앱 아이콘을 바로 요청하고, 편집 저장이 끝나면 이미지 확인을 다시 합니다. 앨범 표지는 가운데를 정사각형으로 잘라(비율 유지) 256px로 만듭니다(`ImageCrop`).
- 맥 설정 파일을 읽지 못하면 덮어쓰지 않고 `config.corrupt-날짜.json`으로 보관한 뒤 기본 설정으로 시작하고, 메뉴 막대 창에 안내합니다. 설정 저장소(`ConfigStore`)는 공용 패키지로 옮겨 자동 테스트합니다.
- 맥 에이전트 서버는 메뉴 막대 화면 구성과 상관없이 `applicationDidFinishLaunching`에서 시작합니다. M5 확인 중 `open`으로 실행했을 때 서버가 시작되지 않은 경우가 한 번 있어 바꿨습니다.
- 맥 메뉴 막대 창에 "로그인할 때 자동 실행"(SMAppService)을 추가했습니다. 설치 스크립트(`scripts/install-agent.sh`)는 Release로 빌드해 `/Applications`에 설치합니다.
- 아이패드 설정 화면: 자동 잠금 끄기, 효과음, 버튼 크기(90~160pt), 연결된 맥 정보, 앱 정보
- 기본 설정 예시 프로필: 브라우저(Safari, Chrome, Edge, Arc, Whale), 개발(VS Code, Xcode, Cursor, IntelliJ). 이미 설정 파일이 있는 맥에는 추가하지 않습니다.
- 버전 1.0.0

## 12. 구현 단계에서 확인할 항목

- 데이터 보호 키체인 저장이 무료 계정 서명에서 -34018 없이 동작하는지 M1 첫 작업으로 확인합니다. 실패하면 파일 저장 방식으로 바꾸고, 재빌드 후 확인 창이 뜨지 않는지 11절 키체인 항목으로 검증합니다.
- `NWListener`에서 자체 서명 인증서(`sec_identity_t`)로 TLS WebSocket 서버가 정상 동작하는지 확인합니다(M1).
- Music, Spotify 분산 알림의 현재 macOS 버전 동작을 확인합니다(M4).
- Control+Command+Q 키 입력과 `CGSessionCopyCurrentDictionary` 잠금 상태 확인이 macOS 26에서 동작하는지 확인합니다(M2).
- 설치된 시뮬레이터 런타임(iOS 26.1)으로 `xcrun simctl create`를 써서 iPad mini (A17 Pro), iPad (A16), iPad Pro 11-inch (M5) 기기를 추가합니다. 런타임을 새로 내려받지 않습니다(M0).
