# Claude Code(MCP) 도구 안내

맥 에이전트 1.0.17 기준입니다(도구 28개). 맥 메뉴 막대 창에서 "Claude Code 연동"을 연결하면 Claude Code에서 아래 도구를 씁니다. 바꾼 설정은 연결된 아이패드에 바로 반영되고, 아이패드 앱을 업데이트하지 않아도 됩니다.

처음이면 Claude Code에 "zerodeck으로 뭘 할 수 있는지 알려 줘"라고 말해 보세요(`zerodeck_help`). 이 도구는 맥 에이전트가 꺼져 있어도 답합니다.

## 안전 장치

- 다음 동작은 `confirm: true`가 있어야 실행합니다: 화면 잠금, 디스플레이 끄기, 앱 종료, 셸, AppleScript, 단축키 입력, 글자 입력(`zerodeck_action`), 이용 기록 전체 삭제(`zerodeck_manage_usage`), 페어링 해제(`zerodeck_agent`). Claude Code는 사용자에게 먼저 물어본 뒤에만 이 값을 넣습니다.
- 설정을 저장할 때마다 바뀌기 전 상태를 변경 이력에 남깁니다(기본 30개). `zerodeck_manage_config`의 `undo`로 되돌립니다.
- 백업을 복원할 때는 먼저 지금 설정을 자동 백업합니다.
- 맥 에이전트 전용 값(이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음, 이력 보관 개수)은 `agent-settings.json`에 따로 둡니다.
- 아이패드 화면 설정은 `config.json`의 선택 필드 `ipadSettings`에 둡니다. 예전 아이패드 앱(1.0.15 이하)은 이 필드를 읽지 않고 건너뛰며, 설정을 다시 저장해도 맥 에이전트가 이 값을 유지합니다.

## 도구 목록

| 도구 | 하는 일 | 주요 operation |
|---|---|---|
| `zerodeck_help` | 도구와 예시 요청, 아이패드 기기에만 저장되는 설정 안내 | `topic`(선택) |
| `zerodeck_get_overview` | 프로필, 페이지, 고정 버튼, 맥 상태 항목, 색상 한눈에 보기 | |
| `zerodeck_list_buttons` | 페이지나 고정 줄의 버튼 목록 | |
| `zerodeck_list_apps_and_shortcuts` | 맥에 설치된 앱과 단축어 목록(버튼 만들 때 이름 확인용) | |
| `zerodeck_add_button`, `zerodeck_add_buttons` | 버튼 하나 또는 여러 개 추가(1.0.17부터 실시간 표시 `live`) | |
| `zerodeck_update_button`, `zerodeck_delete_button`, `zerodeck_move_button` | 버튼 수정(1.0.17부터 `live`, `clearLive`), 삭제, 이동 | |
| `zerodeck_bulk_edit` | 여러 버튼을 한 번에 추가, 수정, 삭제, 이동, 복사(한 번 저장, 실패하면 아무것도 안 바꿈) | `add`, `update`, `delete`, `move`, `copy` |
| `zerodeck_manage_page` | 페이지 추가, 이름 변경, 삭제, 순서, 복제, 다른 페이지로 버튼 전체 복사 | `add`, `rename`, `delete`, `move`, `duplicate`, `copy_items` |
| `zerodeck_manage_folder` | 페이지 안 폴더 | `list`, `add`, `rename`, `delete` |
| `zerodeck_manage_profile` | 프로필(앱별 버튼 묶음)과 연결 앱, 자동 전환 | `list`, `add`, `rename`, `delete`, `set_apps`, `add_apps`, `remove_apps`, `set_auto_switch` |
| `zerodeck_list_app_presets` | 내장 앱별 기본 묶음과 사용자 묶음 보기 | |
| `zerodeck_import_app_preset` | 앱 묶음을 프로필 첫 페이지에 복사 | `source`: `auto`, `user`, `builtin` |
| `zerodeck_manage_user_presets` | 앱별 맞춤 묶음 만들기, 고치기, 지우기, 내보내기, 가져오기, 프로필에 적용 | `list`, `get`, `create`, `save_from_profile`, `copy_builtin`, `export`, `import`, `delete`, `apply` |
| `zerodeck_action` | 동작을 맥에서 바로 실행하거나 저장하지 않고 검사 | `run`, `check` |
| `zerodeck_mac_info` | 맥 정보 조회 | `apps`, `dock`, `running`, `front`, `shortcuts`, `menu`, `keys`, `stats` |
| `zerodeck_manage_status_items` | 아이패드 위쪽 맥 상태 표시줄 항목 | `list`, `set_enabled`, `reorder`, `set_size`, `set_items`, `reset` |
| `zerodeck_manage_culprit_apps` | 주의 단계 원인 앱 표시 기준, 지금 원인, 제외 목록 | `get`, `set`, `reset`, `current`, `list_exclusions`, `add_exclusions`, `remove_exclusions`, `reset_exclusions` |
| `zerodeck_manage_ipad_settings` | 아이패드 화면 설정(테마, 버튼 모양과 크기, 효과음, 고정 버튼 줄, 자동 잠금 끄기, 재생 정보 표시줄, 맥 상태 경고와 기준, 자주 쓰는 순서 정렬, 옆 페이지 목록, 1.0.17부터 고정 버튼 크기) | `get`, `set`, `reset`, `describe` |
| `zerodeck_manage_pinned_bar` | 화면 아래 고정 버튼 막대 표시 여부와 크기, 고정 버튼 목록(1.0.17부터) | `status`, `set` |
| `zerodeck_manage_usage` | 자주 쓰는 앱 점수와 버튼 누른 횟수, 개인화 | `get`, `settings`, `set`, `exclude`, `include`, `pin`, `unpin`, `reset_app`, `reset_button`, `reset_all` |
| `zerodeck_manage_config` | 백업, 복원, 검사와 수리, 변경 이력, 비교, 되돌리기 | `backup`, `list_backups`, `restore`, `delete_backup`, `validate`, `repair`, `history`, `diff`, `undo`, `restore_version`, `set_history_limit` |
| `zerodeck_export_config` | 설정 전체 JSON(조회 전용) | |
| `zerodeck_describe_actions` | 버튼 동작 종류, 필드, 예시, 상태 표시 조건, 아이콘, 색상 | |
| `zerodeck_agent` | 에이전트 상태, 권한, 연결된 아이패드, 페어링 번호, 업데이트, 최근 기록 | `status`, `devices`, `pair`, `cancel_pair`, `revoke`, `check_update`, `logs` |
| `zerodeck_manage_ai_status` | Claude Code, naby 작업 상태 읽기(1.0.17부터) | `status` |

## 1.0.15에서 늘어난 도구

### zerodeck_action: 바로 실행과 검사

| 인자 | 설명 |
|---|---|
| `operation` | `run`(기본값) 또는 `check` |
| `action` | 동작 JSON(`zerodeck_add_button`의 `action`과 같은 형식) |
| `buttonIdOrTitle`, `profileNameOrId`, `pageNameOrId`, `pinned` | 저장된 버튼을 실행하거나 검사할 때 |
| `confirm` | 확인이 필요한 동작을 실행할 때 `true` |

- `check`는 저장하지 않고 다음을 알려 줍니다: 맥에 없는 앱, 잘못된 키 이름(비슷한 키와 별칭 안내, 예 `enter` → `return`), 없는 단축어, 없는 파일, 없는 페이지로 가는 이동, 손쉬운 사용 권한, 스크립트 허용 여부, 확인이 필요한 이유.
- `run`은 아이패드 버튼과 같은 실행기를 씁니다. 검사에서 오류가 나면 실행하지 않습니다. 페이지 이동은 아이패드 안에서만 되므로 맥에서 실행하지 않습니다.

예시 요청
- "업무 시작 버튼을 지금 실행해 줘"
- "Chrome에 ⌘⇧T 보내는 동작이 맞는지 저장하지 말고 검사해 줘"
- "계산기 열어 줘"

### zerodeck_mac_info: 맥 정보

| operation | 돌려주는 것 |
|---|---|
| `apps` | 설치된 앱 이름, bundleId, 경로(`query`, `limit`) |
| `dock` | Dock에 고정한 앱 |
| `running` | 실행 중인 앱(pid, 앞에 있는지, 숨김) |
| `front` | 앞에 있는 앱과 현재 앱 탭이 쓰는 묶음(프로필, 앱별 기본 묶음, 기본 단축키) |
| `shortcuts` | macOS 단축어 이름 |
| `menu` | 앱 메뉴 막대의 메뉴 항목과 단축키, 바로 쓸 수 있는 `hotkey` 값(손쉬운 사용 권한 필요, `bundleId`, `maxDepth`, `includeDisabled`) |
| `keys` | `hotkey`에 쓰는 키 이름, 보조 키, 별칭 |
| `stats` | CPU, 메모리, 디스크, 배터리, 켜진 시간, 부하, 네트워크 지금 값과 경고 단계 |

예시 요청
- "지금 앞에 있는 앱 메뉴의 단축키를 모두 보여 주고, 자주 쓸 만한 것으로 버튼 만들어 줘"
- "Dock 앱 목록 보여 줘"
- "맥 디스크 남은 용량이랑 켜진 지 며칠 됐는지 알려 줘"

### zerodeck_manage_usage: 이용 기록과 개인화

아이패드 "현재 앱" 탭의 자주 쓰는 앱 바로가기와 버튼 순서 정렬에 쓰는 점수를 다룹니다. 바꾸면 아이패드에 바로 보냅니다.

| operation | 인자 | 하는 일 |
|---|---|---|
| `get` | `limit` | 앱 점수, 버튼 누른 횟수(버튼 이름과 위치), 아이패드로 보내는 순서 |
| `settings` | | 개인화 설정 보기 |
| `set` | `halfLifeDays`(1~90) | 점수가 절반으로 줄어드는 기간 |
| `exclude`, `include` | `bundleIds` | 자주 쓰는 앱에서 빼기(기록도 안 함), 다시 넣기 |
| `pin`, `unpin` | `bundleId`, `weight`(1~1000, 기본값 50) | 점수에 고정 가중치를 더해 늘 앞쪽에 보이게 |
| `reset_app` | `bundleIds` | 앱 점수 지우기 |
| `reset_button` | `buttonIdOrTitle` 또는 `buttonIds` | 버튼 누른 횟수 지우기 |
| `reset_all` | `confirm: true` | 전체 지우기(개인화 설정은 유지) |

예시 요청
- "자주 쓰는 앱에서 게임 앱은 빼 줘"
- "Slack은 늘 자주 쓰는 앱에 나오게 해 줘"
- "이용 기록 반감 주기를 14일로 늘려 줘"

### zerodeck_manage_config: 백업, 검사, 이력, 되돌리기

| operation | 인자 | 하는 일 |
|---|---|---|
| `backup` | `note` | `backups/config-시각.json`으로 저장(에이전트 전용 설정 포함) |
| `list_backups` | | 백업 목록과 버튼 개수 |
| `restore` | `name`, `includeAgentSettings` | 복원(먼저 자동 백업). `config.json` 그대로인 파일도 읽음 |
| `delete_backup` | `name` | 백업 지우기 |
| `validate` | | ID 중복, 페이지 없는 프로필, 빈 페이지, 끝의 빈칸, 없는 페이지로 가는 버튼, 없는 이미지, 잘못된 동작, 여러 프로필에 겹친 앱, 고정 버튼 초과, 폴더 안 폴더 검사 |
| `repair` | `removeEmptyPages` | 고칠 수 있는 문제 자동 수리(되돌리기 가능) |
| `history` | `limit` | 저장할 때마다 남은 이력(언제, 어디서, 무엇이 바뀌었는지) |
| `diff` | `version` 또는 `name` | 이력 시점이나 백업과 지금 설정 비교 |
| `undo` | | 직전 저장 전으로. 이어서 부르면 한 단계씩 더 앞으로 |
| `restore_version` | `version` | 이력 번호 시점으로 |
| `set_history_limit` | `limit`(5~200) | 이력 보관 개수 |

이력에는 아이패드에서 저장한 것, Claude Code에서 바꾼 것, Dock 동기화가 모두 남습니다.

예시 요청
- "지금 설정 백업해 줘"
- "방금 바꾼 거 되돌려 줘"
- "설정에 문제 있는지 검사하고 고칠 수 있는 건 고쳐 줘"
- "오늘 아이패드에서 뭐가 바뀌었는지 보여 줘"

### zerodeck_bulk_edit: 일괄 편집

`items`의 각 항목에 `operation`(`add`, `update`, `delete`, `move`, `copy`)과 단일 도구와 같은 필드를 넣습니다. 맨 위 `operation`, `profileNameOrId`는 항목에 값이 없을 때 쓰는 기본값입니다. 최대 200개, 하나라도 실패하면 아무것도 저장하지 않습니다.

```json
{"items": [
  {"operation": "update", "buttonIdOrTitle": "Slack", "color": "초록"},
  {"operation": "copy", "buttonIdOrTitle": "볼륨 높이기", "pageNameOrId": "시스템", "toPageNameOrId": "회의"},
  {"operation": "delete", "buttonIdOrTitle": "옛 버튼"}
]}
```

예시 요청
- "앱 페이지 버튼 색을 모두 파랑으로 바꿔 줘"
- "시스템 페이지 음량 버튼 3개를 회의 페이지에도 복사해 줘"

### zerodeck_manage_page의 duplicate, copy_items

- `duplicate`: `pageNameOrId`를 복제합니다. `name`(기본값 "원본 이름 사본"), `toProfileNameOrId`, `position`. 버튼은 새 ID를 받습니다.
- `copy_items`: `pageNameOrId`의 항목을 `toPageNameOrId`(`toProfileNameOrId`) 끝에 복사합니다. `replace: true`이면 대상의 기존 항목을 지웁니다.

예시 요청: "회의 페이지를 복제해서 '회의 2'로 만들어 줘"

### zerodeck_manage_culprit_apps의 제외 목록

| operation | 인자 | 하는 일 |
|---|---|---|
| `list_exclusions` | | 원인으로 보지 않는 프로그램과 앱 |
| `add_exclusions`, `remove_exclusions` | `programs`, `bundleIds` | 넣고 빼기. 기본 프로그램 목록(kernel_task, WindowServer 등)도 뺄 수 있음 |
| `reset_exclusions` | | 기본 목록으로 |

예시 요청: "mds_stores는 원인으로 보지 않게 해 줘"

### zerodeck_manage_user_presets: 사용자 앱 묶음

맥 에이전트에 보관하는 앱별 맞춤 버튼 묶음입니다. 아이패드 "현재 앱" 탭에 보이게 하려면 `apply`로 그 앱이 연결된 프로필에 복사합니다(프로필이 없으면 만듭니다).

| operation | 인자 | 하는 일 |
|---|---|---|
| `create` | `bundleId`, `buttons`, `name` | 버튼 목록으로 만들기 |
| `save_from_profile` | `profileNameOrId`, `pageNameOrId`, `bundleId` | 지금 프로필 버튼을 묶음으로 저장 |
| `copy_builtin` | `bundleId` | 내장 기본 묶음을 고칠 수 있게 복사 |
| `export`, `import` | `bundleId`, `json` | JSON으로 내보내기, 가져오기 |
| `apply` | `bundleId`, `profileNameOrId`, `replace` | 프로필에 복사 |
| `list`, `get`, `delete` | `bundleId` | 보기, 지우기 |

예시 요청
- "지금 Xcode 프로필 버튼을 내 묶음으로 저장해 줘"
- "Finder 기본 묶음을 복사해서 내 묶음으로 만들고 적용해 줘"

### zerodeck_agent: 연결과 진단

| operation | 하는 일 |
|---|---|
| `status` | 버전, 서버 상태와 포트, 손쉬운 사용 권한, 스크립트 허용, 연결 수, 이력과 백업 수, 해결 안내 |
| `devices` | 페어링한 아이패드와 연결 여부 |
| `pair` | 새 페어링 번호(3분), QR 링크, 인증서 지문. 번호는 아이패드에서 사용자가 직접 입력 |
| `cancel_pair` | 페어링 번호 취소 |
| `revoke` | 페어링 해제(`deviceIdOrName`, `confirm: true`) |
| `check_update` | GitHub 최신 릴리스와 비교 |
| `logs` | 최근 기록과 도구 호출 기록(`lines`), `includeSystemLog: true`이면 macOS 시스템 기록도 |

예시 요청
- "아이패드 연결이 안 되는데 상태 확인해 줘"
- "새 아이패드 페어링 번호 만들어 줘"
- "zerodeck 에이전트 업데이트 있는지 봐 줘"

## 1.0.16에서 늘어난 도구

### zerodeck_manage_ipad_settings: 아이패드 화면 설정

1.0.15까지 아이패드 기기에만 저장하던 화면 설정을 맥 설정 파일(`config.json`의 `ipadSettings`)로 옮겼습니다. 아이패드 설정 화면에서 바꾸면 맥에 저장되고, MCP로 바꾸면 연결된 아이패드 모두에 바로 적용됩니다. 아이패드 앱 1.0.16 이상에서 적용됩니다.

| operation | 하는 일 |
|---|---|
| `get` | 지금 값(`settings`)과 맥에 값이 없는 항목(`unsetKeys`) |
| `set` | 항목 이름을 인자로 바로 넣거나 `settings` 객체로 넣어 변경. 하나라도 틀리면 아무것도 저장하지 않음 |
| `reset` | `key` 또는 `keys` 항목을 기본값으로. 비우면 전체 |
| `describe` | 항목별 허용 값, 범위, 기본값 |

| 항목 | 허용 값 | 기본값 |
|---|---|---|
| `theme` | `system`(시스템 설정 따름), `light`(밝은 화면), `dark`(어두운 화면), `lowPower`(저전력), `violet`(보라), `teal`(청록), `midnight`(남색). 한국어 이름도 됨 | `dark` |
| `buttonLook` | `iconFill`(아이콘 가득), `refined`(세련된 기본), `filled`(색 채움) | `iconFill` |
| `buttonSide` | 목표 버튼 크기 90~160(pt) | 120 |
| `tapSound` | `true`, `false` | `false` |
| `showPinnedBar` | `true`, `false` | `true` |
| `keepAwake` | `true`, `false`(앱을 켜 두는 동안 자동 잠금 끄기) | `true` |
| `nowPlayingVisibility` | `always`(항상 표시), `whenPlaying`(곡 정보가 있을 때만), `hidden`(숨기기) | `whenPlaying` |
| `statAlerts` | `true`, `false`(맥 상태가 기준을 넘으면 표시) | `true` |
| `statThresholds` | 객체. 넣은 항목만 바꿈: `cpuPercent` 50~95, `memoryPercent` 50~95, `diskPercent` 50~95, `batteryPercent` 5~50, `loadPerCore` 0.5~3, `uptimeDays` 1~60 | 85, 88, 90, 20, 1.0, 14 |
| `personalize` | `true`, `false`(자주 쓰는 순서로 버튼 정렬) | `true` |
| `sidebarExpanded` | `true`, `false`(옆 페이지 목록 펼침) | `false` |
| `pinnedButtonSide` | 고정 버튼 크기 40~120(pt) 또는 `"auto"`(자동). `small`(48), `medium`(64), `large`(84), `xlarge`(104) 이름도 됨. 아이패드 앱 1.0.17부터 | `"auto"` |

동작 방식
- 맥에 값이 없는 항목은 아이패드마다 기기에 저장된 값을 씁니다. 아이패드 앱 1.0.16 이상이 처음 연결되면 비어 있는 항목을 그 아이패드 값으로 채웁니다(이미 값이 있으면 맥 값을 따름).
- 아이패드 기기에도 사본을 남겨 맥에 연결되지 않은 동안에도 같은 화면을 보여 줍니다.
- 맥 에이전트가 1.0.15 이하이면 아이패드는 지금처럼 기기 값만 씁니다.
- 1.0.15 이하 아이패드가 연결돼 있으면 결과의 `warnings`에 "이 아이패드 버전은 이 설정을 아직 받지 못합니다"를 넣습니다. `zerodeck_agent`의 `devices`에서 연결된 아이패드 앱 버전을 볼 수 있습니다.
- 맥 상태 표시줄 크기와 항목은 `zerodeck_manage_status_items`로 바꿉니다. 1.0.16부터는 아이패드에서 바꾼 값도 맥에 올라가 다른 아이패드와 같아집니다.

예시 요청
- "아이패드 테마를 청록으로 바꿔 줘"
- "아이패드 버튼을 조금 작게 해 줘"
- "CPU 경고 기준을 80%로 낮춰 줘"
- "아이패드 화면 설정을 처음 값으로 되돌려 줘"

## 1.0.17에서 늘어난 기능

기능 설명, 자료 출처, 호환 규칙은 [17-live-buttons.md](17-live-buttons.md)에 있습니다. 실시간 표시는 아이패드 앱과 맥 에이전트 1.0.17부터 보이고, 예전 아이패드에서는 같은 버튼이 `action`만 실행합니다.

### 버튼 실시간 표시(live)

`zerodeck_add_button`, `zerodeck_add_buttons`, `zerodeck_update_button`, `zerodeck_bulk_edit`(add, update 항목)에 `live` 객체를 넣습니다. `{kind: {type, ...}, intervalSec}` 모양과 아래 평면 모양을 모두 받습니다.

| type | 필드 | 설명 |
|---|---|---|
| `command` | `shell`(필수), `intervalSec` | <ul><li>맥에서 `/bin/zsh -lc`로 실행한 결과 첫 줄을 표시</li><li>`intervalSec`는 5~3600초(범위 밖은 맞춤, 기본값 30)</li><li>`action`은 사용자가 정함(필수)</li></ul> |
| `shortcut` | `name`(필수), `intervalSec` | <ul><li>단축어 실행 결과 첫 줄을 표시</li><li>`action` 필수</li></ul> |
| `ai` | `source`(`claudeCode`, `naby`, `any`), `project`(선택) | <ul><li>작업 상태(확인 대기, 작업 중, 쉬는 중) 표시</li><li>`project`는 작업 폴더 전체 위치나 폴더 이름</li><li>`action`을 생략하면 naby 열기나 터미널 열기를 넣음</li></ul> |
| `toggle` | `toggle`(`micMute`, `camera`, `wifi`) | <ul><li>켜짐 상태 표시, 마이크 음소거와 와이파이는 누르면 바꿈</li><li>`action`을 생략하면 해당 시스템 설정 열기를 넣음</li></ul> |

- 빈 명령, 모르는 `type`, 모르는 `toggle` 값은 오류로 돌려주고 저장하지 않습니다.
- `zerodeck_update_button`의 `clearLive: true`는 실시간 표시만 지우고 동작은 그대로 둡니다.
- `zerodeck_describe_actions`의 `liveSources`에 예시가 있습니다.

예시 요청
- "5분마다 git 브랜치 이름을 보여 주는 버튼 만들어 줘"
- "zerodeck 프로젝트 Claude Code 작업 상태 버튼을 AI 페이지에 추가해 줘"
- "마이크 음소거 버튼을 고정 줄에 넣어 줘"

### zerodeck_manage_pinned_bar: 고정 버튼 막대

화면 아래 고정 버튼 막대의 표시 여부와 버튼 크기를 보고 바꿉니다. `zerodeck_manage_ipad_settings`와 같은 공유 설정(`showPinnedBar`, `pinnedButtonSide`)에 저장해 연결된 아이패드 모두에 바로 적용합니다. 크기 설정은 아이패드 앱 1.0.17부터 적용됩니다.

| operation | 하는 일 |
|---|---|
| `status`(기본값) | <ul><li>표시 여부(`visible`), 크기(`size`: `"auto"` 또는 pt 숫자, `sizeLabel`: 예 "크게(84pt)")</li><li>고정 버튼 개수와 이름(`pinnedCount`, `pinned`), 최대 개수(`maxPinned`, 8개)</li><li>연결된 아이패드별 앱 버전과 크기 설정 지원 여부(`devices[].supportsSize`)</li></ul> |
| `set` | <ul><li>`size`와 `visible` 가운데 하나 이상을 바꿈</li><li>하나라도 틀리면 아무것도 저장하지 않음</li></ul> |

| 인자 | 허용 값 |
|---|---|
| `size` | <ul><li>`auto`(자동): 작은 화면 60, 큰 화면 72. 1.0.16까지와 같음</li><li>`small`(작게 48), `medium`(보통 64), `large`(크게 84), `xlarge`(아주 크게 104). 한국어 이름도 됨</li><li>40~120 숫자(pt). 범위 밖 숫자는 고쳐 넣지 않고 오류로 돌려줌</li></ul> |
| `visible` | `true`, `false` |

동작 방식
- 크기는 버튼 한 개의 최대 크기입니다. 고정 버튼이 많아 화면 폭이 모자라면 폭에 맞춰 줄어들고, 24pt보다 작아지지는 않습니다.
- 자동은 맥 설정 파일에 `0`으로 저장합니다. 값이 없으면(키 없음) 아이패드마다 기기에 저장된 값을 씁니다.
- 아이패드 앱 1.0.16은 이 항목을 모르고 건너뜁니다. 1.0.16 아이패드가 설정을 다시 저장해도 맥 에이전트가 이 값을 유지합니다. 1.0.16 아이패드가 연결돼 있으면 결과의 `warnings`에 "아이패드 앱 1.0.17부터 적용됩니다"를 넣습니다.
- 고정 버튼을 추가하거나 빼는 일은 `zerodeck_move_button`, `zerodeck_add_button`으로 합니다.

예시 요청
- "고정 버튼 크게 해 줘"
- "고정 버튼 크기 자동으로 돌려 줘"
- "고정 버튼 막대 상태 보여 줘"

### zerodeck_manage_ai_status: AI 작업 상태

| operation | 하는 일 |
|---|---|
| `status`(기본값) | <ul><li>세션별 출처, 작업 폴더, 이름, 상태(`busy` 작업 중, `waiting` 확인 대기, `idle` 쉬는 중)</li><li>상태 문구(`label`), 대기 이유 원래 값(`waitingFor`)과 한국어 문구(`waitingReason`)</li></ul> |

- 이 도구는 세션 파일을 읽기만 하고 Claude Code 설정은 바꾸지 않습니다.
- 확인 대기는 Claude Code가 터미널에 권한 확인이나 질문을 띄운 상태입니다. 응답은 터미널에서만 합니다.

예시 요청
- "지금 Claude Code 세션 상태 보여 줘"
- "확인 기다리는 Claude Code 세션이 있는지 봐 줘"

## 아이패드 기기에만 저장되는 설정

다음 값은 기기마다 달라야 해서 아이패드에만 저장하고 MCP로 바꿀 수 없습니다.

| 설정 | 이유 |
|---|---|
| 맥 연결 정보(기기 ID, 연결 대상, 토큰, 인증서 지문) | 기기마다 다른 페어링 정보 |
| 고정 버튼 처음 안내 표시 여부(`pinnedHintShown`) | 기기마다 한 번만 보이는 안내 |
| 앱 아이콘 해시 사본, 한 번만 하는 값 고침 기록 | 기기 안 캐시와 이전 기록 |
| 앞 앱별로 특정 페이지를 자동으로 보여 주는 규칙 | 기능 없음(지금은 앱별 프로필 전체가 현재 앱 탭에 나옴) |

## 파일 위치

`~/Library/Application Support/zerodeck/`

| 파일 | 내용 |
|---|---|
| `config.json` | 버튼 설정 원본과 아이패드 화면 설정(`ipadSettings`), 아이패드와 공유 |
| `agent-settings.json` | 맥 에이전트 전용 설정(이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음, 이력 보관 개수) |
| `history/` | 설정 변경 이력(저장할 때마다 바뀌기 전 상태) |
| `backups/` | 사용자가 만든 백업과 복원 전 자동 백업 |
| `usage.json` | 앱 이용 기록 |
