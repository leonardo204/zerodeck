# Claude Code(MCP) 도구 안내

맥 에이전트 1.0.15 기준입니다. 맥 메뉴 막대 창에서 "Claude Code 연동"을 연결하면 Claude Code에서 아래 도구를 씁니다. 바꾼 설정은 연결된 아이패드에 바로 반영되고, 아이패드 앱을 업데이트하지 않아도 됩니다.

처음이면 Claude Code에 "zerodeck으로 뭘 할 수 있는지 알려 줘"라고 말해 보세요(`zerodeck_help`). 이 도구는 맥 에이전트가 꺼져 있어도 답합니다.

## 안전 장치

- 다음 동작은 `confirm: true`가 있어야 실행합니다: 화면 잠금, 디스플레이 끄기, 앱 종료, 셸, AppleScript, 단축키 입력, 글자 입력(`zerodeck_action`), 이용 기록 전체 삭제(`zerodeck_manage_usage`), 페어링 해제(`zerodeck_agent`). Claude Code는 사용자에게 먼저 물어본 뒤에만 이 값을 넣습니다.
- 설정을 저장할 때마다 바뀌기 전 상태를 변경 이력에 남깁니다(기본 30개). `zerodeck_manage_config`의 `undo`로 되돌립니다.
- 백업을 복원할 때는 먼저 지금 설정을 자동 백업합니다.
- 맥 에이전트 전용 값(이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음, 이력 보관 개수)은 `agent-settings.json`에 따로 둡니다. 아이패드가 읽는 `config.json`에는 새 필드를 넣지 않아 예전 아이패드 앱도 그대로 동작합니다.

## 도구 목록

| 도구 | 하는 일 | 주요 operation |
|---|---|---|
| `zerodeck_help` | 도구와 예시 요청, 아이패드에서만 바꿀 수 있는 설정 안내 | `topic`(선택) |
| `zerodeck_get_overview` | 프로필, 페이지, 고정 버튼, 맥 상태 항목, 색상 한눈에 보기 | |
| `zerodeck_list_buttons` | 페이지나 고정 줄의 버튼 목록 | |
| `zerodeck_add_button`, `zerodeck_add_buttons` | 버튼 하나 또는 여러 개 추가 | |
| `zerodeck_update_button`, `zerodeck_delete_button`, `zerodeck_move_button` | 버튼 수정, 삭제, 이동 | |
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
| `zerodeck_manage_usage` | 자주 쓰는 앱 점수와 버튼 누른 횟수, 개인화 | `get`, `settings`, `set`, `exclude`, `include`, `pin`, `unpin`, `reset_app`, `reset_button`, `reset_all` |
| `zerodeck_manage_config` | 백업, 복원, 검사와 수리, 변경 이력, 비교, 되돌리기 | `backup`, `list_backups`, `restore`, `delete_backup`, `validate`, `repair`, `history`, `diff`, `undo`, `restore_version`, `set_history_limit` |
| `zerodeck_export_config` | 설정 전체 JSON(조회 전용) | |
| `zerodeck_describe_actions` | 버튼 동작 종류, 필드, 예시, 상태 표시 조건, 아이콘, 색상 | |
| `zerodeck_agent` | 에이전트 상태, 권한, 연결된 아이패드, 페어링 번호, 업데이트, 최근 기록 | `status`, `devices`, `pair`, `cancel_pair`, `revoke`, `check_update`, `logs` |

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
- "Chrome 기본 묶음을 복사해서 내 묶음으로 만들고 적용해 줘"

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

## 아이패드 앱 업데이트가 있어야 바꿀 수 있는 설정

다음 값은 아이패드 기기(UserDefaults)에 저장되어 지금은 MCP로 바꿀 수 없습니다. 다음 아이패드 버전에서 이 값을 공유 설정(`config.json`)으로 옮기면 MCP 도구로 다룰 수 있습니다.

| 설정 | 아이패드 저장 키 |
|---|---|
| 테마 | `theme` |
| 버튼 모양, 목표 버튼 크기, 효과음 | `buttonLook`, `buttonSide`, `tapSound` |
| 화면 아래 고정 버튼 줄 표시 | `showPinnedBar` |
| 자동 잠금 끄기(화면 유지) | `keepAwake` |
| 재생 정보 표시줄 표시 시점 | `nowPlayingVisibility` |
| 맥 상태 경고 사용 여부와 경고 기준 | `statAlerts`, `statThresholds` |
| 자주 쓰는 순서로 버튼 정렬(개인화) 켜기와 끄기 | `personalize` |
| 옆 막대 펼침 | `sidebarExpanded` |
| 앞 앱별로 특정 페이지를 자동으로 보여 주는 규칙 | 기능 없음(지금은 앱별 프로필 전체가 현재 앱 탭에 나옴) |

맥 상태 표시줄 항목과 크기는 이미 `config.json`의 `statusDisplay`로 내려가므로 `zerodeck_manage_status_items`로 바꿀 수 있습니다.

## 파일 위치

`~/Library/Application Support/zerodeck/`

| 파일 | 내용 |
|---|---|
| `config.json` | 버튼 설정 원본(아이패드와 공유) |
| `agent-settings.json` | 맥 에이전트 전용 설정(이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음, 이력 보관 개수) |
| `history/` | 설정 변경 이력(저장할 때마다 바뀌기 전 상태) |
| `backups/` | 사용자가 만든 백업과 복원 전 자동 백업 |
| `usage.json` | 앱 이용 기록 |
