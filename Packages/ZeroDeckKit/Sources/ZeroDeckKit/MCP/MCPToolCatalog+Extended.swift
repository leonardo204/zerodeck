import Foundation

// MARK: 1.0.15에서 늘어난 도구 정의와 도구 안내(zerodeck_help)

extension MCPToolCatalog {
    static func object(_ description: String) -> JSONValue {
        .object(["type": .string("object"), "description": .string(description)])
    }

    static func objectArray(_ description: String) -> JSONValue {
        .object(["type": .string("array"), "description": .string(description), "items": .object(["type": .string("object")])])
    }

    static let extendedDefinitions: [JSONValue] = [
        tool(
            name: "zerodeck_action",
            description: "버튼 동작을 지금 맥에서 바로 실행(run)하거나, 저장하지 않고 검사만(check) 합니다. 저장된 버튼(buttonIdOrTitle)이나 동작 정의(action)를 받습니다. 아이패드 버튼과 같은 실행기를 씁니다. check는 없는 앱, 잘못된 키 이름, 없는 단축어, 없는 파일, 없는 페이지, 손쉬운 사용 권한, 스크립트 허용 여부를 알려 줍니다. 화면 잠금, 디스플레이 끄기, 앱 종료, 셸, AppleScript, 키 입력, 글자 입력은 사용자 확인 뒤 confirm: true가 있어야 실행합니다.",
            properties: [
                "operation": prop("string", "run(기본값, 실행) 또는 check(검사만)."),
                "action": object("동작 JSON(zerodeck_add_button의 action과 같은 형식). buttonIdOrTitle 대신 씁니다."),
                "buttonIdOrTitle": prop("string", "실행하거나 검사할 저장된 버튼의 UUID 또는 이름."),
                "profileNameOrId": prop("string", "버튼을 찾을 프로필(생략하면 기본 프로필)."),
                "pageNameOrId": prop("string", "버튼을 찾을 페이지."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 찾을 때 true."),
                "confirm": prop("boolean", "확인이 필요한 동작을 실행할 때 true. 사용자에게 먼저 물어본 뒤에만 넣으세요.")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_mac_info",
            description: "맥 정보를 조회합니다. apps(설치된 앱 이름, bundleId, 경로), dock(Dock 앱), running(실행 중인 앱), front(앞에 있는 앱과 현재 앱 탭에 쓰이는 묶음), shortcuts(macOS 단축어 목록), menu(앱의 메뉴 막대 메뉴 항목과 단축키, 손쉬운 사용 권한 필요), keys(hotkey에 쓰는 키 이름), stats(맥 상태 지금 값: CPU, 메모리, 디스크, 배터리, 켜진 시간, 부하, 네트워크와 경고 단계).",
            properties: [
                "operation": prop("string", "apps, dock, running, front, shortcuts, menu, keys, stats 중 하나(기본값 front)."),
                "query": prop("string", "apps, running, shortcuts 검색어(이름, bundleId, 경로)."),
                "limit": prop("integer", "최대 개수(기본값 200)."),
                "bundleId": prop("string", "menu 시 대상 앱 bundleId(실행 중이어야 함). 생략하면 앞에 있는 앱."),
                "maxDepth": prop("integer", "menu 시 하위 메뉴 깊이(1~6, 기본값 3)."),
                "includeDisabled": prop("boolean", "menu 시 흐리게 표시된 항목 포함(기본값 true).")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_manage_usage",
            description: "아이패드 \"현재 앱\" 탭의 자주 쓰는 앱 순서와 버튼 순서 개인화에 쓰는 이용 기록을 조회하고 다듬습니다. 앱 제외(exclude), 고정 가중치(pin), 반감 주기(set halfLifeDays), 앱별 점수 지우기(reset_app), 버튼 누른 횟수 지우기(reset_button), 전체 지우기(reset_all, confirm 필요). 바꾸면 연결된 아이패드에 바로 보냅니다(아이패드 업데이트 필요 없음).",
            properties: [
                "operation": prop("string", "get(기본값), settings, set, exclude, include, pin, unpin, reset_app, reset_button, reset_all."),
                "limit": prop("integer", "get 시 최대 개수(기본값 30)."),
                "bundleId": prop("string", "pin 시 앱 bundleId."),
                "bundleIds": stringArray("exclude, include, unpin, reset_app 시 앱 bundleId 목록."),
                "weight": prop("number", "pin 시 점수에 더할 값(1~1000, 기본값 50). 일반 앱 점수는 하루 몇 점에서 수십 점입니다."),
                "name": prop("string", "pin 시 표시 이름(생략하면 앱 이름)."),
                "halfLifeDays": prop("number", "set 시 점수가 절반으로 줄어드는 기간(일, 1~90, 기본값 7)."),
                "buttonIdOrTitle": prop("string", "reset_button 시 버튼 UUID 또는 이름."),
                "buttonIds": stringArray("reset_button 시 버튼 UUID 목록."),
                "profileNameOrId": prop("string", "reset_button에서 이름으로 찾을 때 프로필."),
                "pageNameOrId": prop("string", "reset_button에서 이름으로 찾을 때 페이지."),
                "confirm": prop("boolean", "reset_all 시 사용자 확인 뒤 true.")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_manage_config",
            description: "설정 전체를 관리합니다. backup(시각이 붙은 백업 파일), list_backups, restore(복원 전 자동 백업), delete_backup, validate(ID 중복, 빈 페이지, 없는 페이지로 가는 버튼, 없는 이미지, 잘못된 동작, 앱 중복 연결 검사), repair(고칠 수 있는 문제 자동 수리), history(저장할 때마다 남는 변경 이력과 바뀐 내용), diff(이력이나 백업과 지금 비교), undo(직전 상태로 되돌리기, 이어서 부르면 더 앞으로), restore_version(이력 번호 시점으로), set_history_limit(보관 개수).",
            properties: [
                "operation": prop("string", "backup, list_backups, restore, delete_backup, validate, repair, history, diff, undo, restore_version, set_history_limit."),
                "note": prop("string", "backup 시 메모."),
                "name": prop("string", "restore, delete_backup, diff 시 백업 이름(list_backups의 name)."),
                "includeAgentSettings": prop("boolean", "restore 시 맥 에이전트 전용 설정(이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음)도 되돌릴지(기본값 false)."),
                "removeEmptyPages": prop("boolean", "repair 시 빈 페이지도 지울지(기본값 false, 프로필의 마지막 페이지는 남김)."),
                "version": prop("integer", "diff, restore_version 시 이력 번호(history의 version)."),
                "limit": prop("integer", "history 시 최대 개수(기본값 20), set_history_limit 시 보관 개수(5~200).")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_bulk_edit",
            description: "여러 버튼을 한 번에 추가(add), 수정(update), 삭제(delete), 이동(move), 복사(copy)하고 한 번만 저장합니다. 하나라도 실패하면 아무것도 저장하지 않고 항목 번호를 알려 줍니다. 각 항목은 단일 도구(zerodeck_add_button, zerodeck_update_button, zerodeck_delete_button, zerodeck_move_button)와 같은 필드를 씁니다(add, update의 live, clearLive 포함). copy는 move와 같은 필드로 새 ID 사본을 만듭니다.",
            properties: [
                "operation": prop("string", "항목에 operation이 없을 때 쓸 기본 작업(add, update, delete, move, copy)."),
                "profileNameOrId": prop("string", "항목에 profileNameOrId가 없을 때 쓸 기본 프로필."),
                "items": objectArray("작업 목록(최대 200개). 예: [{operation:'update', buttonIdOrTitle:'Slack', color:'초록'}, {operation:'copy', buttonIdOrTitle:'메모', toPageNameOrId:'회의'}, {operation:'delete', buttonIdOrTitle:'옛 버튼'}]")
            ],
            required: ["items"]
        ),
        tool(
            name: "zerodeck_agent",
            description: "맥 에이전트 연결과 상태를 진단합니다. status(버전, 서버 상태, 손쉬운 사용 권한, 스크립트 허용, 연결 수, 이력과 백업 수), devices(페어링한 아이패드와 연결 여부), pair(새 페어링 번호와 QR 링크 발급, 아이패드에서 사용자가 직접 입력), cancel_pair, revoke(페어링 해제, confirm 필요), check_update(새 버전 확인), logs(최근 기록, 도구 호출 기록 포함).",
            properties: [
                "operation": prop("string", "status(기본값), devices, pair, cancel_pair, revoke, check_update, logs."),
                "deviceIdOrName": prop("string", "revoke 시 기기 ID 또는 이름."),
                "confirm": prop("boolean", "revoke 시 사용자 확인 뒤 true."),
                "lines": prop("integer", "logs 시 줄 수(기본값 50, 최대 500)."),
                "includeSystemLog": prop("boolean", "logs 시 macOS 시스템 기록(log show)도 함께 볼지."),
                "minutes": prop("integer", "includeSystemLog 시 최근 몇 분(기본값 10, 최대 120).")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_manage_user_presets",
            description: "사용자 앱 묶음(앱별 맞춤 버튼 묶음)을 만들고 고치고 지우고 내보냅니다. 맥 에이전트에 보관하며, apply로 그 앱이 연결된 프로필에 복사하면 아이패드 \"현재 앱\" 탭에 나타납니다. create(버튼 목록으로), save_from_profile(지금 프로필 버튼을 묶음으로 저장), copy_builtin(내장 기본 묶음을 고칠 수 있게 복사), export(JSON), import(JSON), delete, list, get, apply.",
            properties: [
                "operation": prop("string", "list(기본값), get, create, save_from_profile, copy_builtin, export, import, delete, apply."),
                "bundleId": prop("string", "대상 앱 bundleId."),
                "name": prop("string", "묶음 이름(create, save_from_profile, copy_builtin) 또는 apply로 새 프로필을 만들 때 이름."),
                "buttons": objectArray("create 시 버튼 목록. 각 항목은 zerodeck_add_button과 같은 필드(title, action, iconType, iconValue, color, stateBinding)."),
                "profileNameOrId": prop("string", "save_from_profile의 원본 프로필, apply의 대상 프로필."),
                "pageNameOrId": prop("string", "save_from_profile 시 한 페이지만 가져올 때."),
                "json": prop("string", "import 시 export로 만든 JSON 문자열."),
                "replace": prop("boolean", "apply 시 첫 페이지 기존 항목을 지우고 넣을지(기본값 false).")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_manage_ipad_settings",
            description: "아이패드 화면 설정(테마, 버튼 모양, 버튼 크기, 효과음, 고정 버튼 줄 표시, 자동 잠금 끄기, 재생 정보 표시줄, 맥 상태 경고 사용 여부와 기준, 자주 쓰는 순서 정렬, 옆 페이지 목록 펼침)을 조회하고 바꿉니다. 맥 설정 파일에 저장하고 연결된 아이패드 모두에 바로 적용합니다(아이패드 앱 1.0.16 이상). get(지금 값), set(항목 이름을 인자로 넣어 변경), reset(key 또는 keys 항목을 기본값으로, 비우면 전체), describe(항목별 허용 값, 범위, 기본값).",
            properties: [
                "operation": prop("string", "get(기본값), set, reset, describe."),
                "theme": prop("string", "set 시 테마: system, light, dark, lowPower, violet, teal, midnight(한국어 이름도 됨)."),
                "buttonLook": prop("string", "set 시 버튼 모양: iconFill(아이콘 가득), refined(세련된 기본), filled(색 채움)."),
                "buttonSide": prop("number", "set 시 목표 버튼 크기(pt, 90~160)."),
                "tapSound": prop("boolean", "set 시 버튼 누를 때 효과음."),
                "showPinnedBar": prop("boolean", "set 시 화면 아래 고정 버튼 줄 표시."),
                "keepAwake": prop("boolean", "set 시 앱을 켜 두는 동안 자동 잠금 끄기."),
                "nowPlayingVisibility": prop("string", "set 시 재생 정보 표시줄: always, whenPlaying, hidden."),
                "statAlerts": prop("boolean", "set 시 맥 상태가 기준을 넘으면 표시."),
                "statThresholds": object("set 시 경고 기준(넣은 항목만 바꿈): cpuPercent(50~95), memoryPercent(50~95), diskPercent(50~95), batteryPercent(5~50), loadPerCore(0.5~3), uptimeDays(1~60)."),
                "personalize": prop("boolean", "set 시 자주 쓰는 순서로 버튼 정렬."),
                "sidebarExpanded": prop("boolean", "set 시 옆 페이지 목록 펼침."),
                "pinnedButtonSide": stringOrNumber("set 시 화면 아래 고정 버튼 크기(아이패드 앱 1.0.17부터): 40~120 숫자(pt) 또는 \"auto\"(자동, 작은 화면 60, 큰 화면 72). small(48), medium(64), large(84), xlarge(104) 이름도 됩니다."),
                "settings": object("set 시 항목을 한 객체로 넣을 때(맨 위 인자 대신)."),
                "key": prop("string", "reset 대상 항목 하나."),
                "keys": stringArray("reset 대상 항목 목록. key와 keys를 모두 비우면 전체를 기본값으로 되돌립니다.")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_manage_pinned_bar",
            description: "화면 아래 고정 버튼 막대의 표시 여부와 버튼 크기를 보고 바꿉니다. 크기 설정은 아이패드 앱 1.0.17부터 적용됩니다. zerodeck_manage_ipad_settings와 같은 공유 설정에 저장해 연결된 아이패드 모두에 바로 적용합니다. status(기본값): 표시 여부, 크기(자동 또는 pt), 고정 버튼 개수와 이름(최대 8개), 연결된 아이패드와 크기 설정 지원 여부. set: size와 visible 중 하나 이상을 바꿉니다. 고정 버튼을 추가하거나 빼는 일은 zerodeck_move_button, zerodeck_add_button으로 합니다.",
            properties: [
                "operation": prop("string", "status(기본값), set."),
                "size": stringOrNumber("set 시 고정 버튼 크기: auto(자동), small(작게 48), medium(보통 64), large(크게 84), xlarge(아주 크게 104) 또는 40~120 숫자(pt). 범위 밖 숫자는 오류로 돌려줍니다."),
                "visible": prop("boolean", "set 시 화면 아래 고정 버튼 막대 표시 여부.")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_manage_ai_status",
            description: "Claude Code와 naby 작업 상태를 읽기만 합니다(맥 에이전트와 아이패드 앱 1.0.17부터). status: 세션별 출처, 작업 폴더, 이름, 상태(busy 작업 중, waiting 확인 대기, idle 쉬는 중), 대기 이유를 보여 줍니다. 확인 대기는 Claude Code가 터미널에 권한 확인이나 질문을 띄운 상태이며, 응답은 터미널에서만 합니다.",
            properties: [
                "operation": prop("string", "status(기본값).")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_help",
            description: "zerodeck MCP 도구 전체와 할 수 있는 일, 예시 요청 문장, 아이패드 기기에만 저장되어 MCP로 바꿀 수 없는 설정을 한국어로 요약합니다. topic에 도구 이름이나 주제(버튼, 실행, 맥 정보, 이용 기록, 백업, 진단, 원인 앱, 아이패드 설정 등)를 넣으면 그 부분만 보여 줍니다.",
            properties: [
                "topic": prop("string", "도구 이름 또는 주제(선택).")
            ],
            required: []
        )
    ]
}

/// 문자열 또는 숫자를 받는 인자(예: "auto" 또는 90)
private func stringOrNumber(_ description: String) -> JSONValue {
    .object(["type": .array([.string("string"), .string("number")]), "description": .string(description)])
}

/// zerodeck_help 내용
public enum MCPHelp {
    struct Entry {
        let tool: String
        let topic: String
        let summary: String
        let examples: [String]
    }

    static let entries: [Entry] = [
        Entry(tool: "zerodeck_help", topic: "안내", summary: "이 안내를 보여 줍니다.", examples: ["zerodeck으로 뭘 할 수 있는지 알려 줘"]),
        Entry(tool: "zerodeck_get_overview", topic: "버튼", summary: "프로필, 페이지, 고정 버튼, 맥 상태 표시줄 항목, 색상 팔레트를 한눈에 봅니다.", examples: ["zerodeck 설정 전체 구성을 보여 줘"]),
        Entry(tool: "zerodeck_list_buttons", topic: "버튼", summary: "페이지나 고정 줄의 버튼 목록을 봅니다.", examples: ["회의 페이지에 어떤 버튼이 있어?"]),
        Entry(tool: "zerodeck_add_button / zerodeck_add_buttons", topic: "버튼", summary: "버튼을 하나 또는 여러 개 추가합니다(앱 열기, 단축키, 글자 입력, URL, 단축어, 셸, 연속 동작 등).", examples: ["회의 페이지에 Zoom 열기 버튼 추가해 줘", "업무 시작 버튼: Slack, 메일, 캘린더를 차례로 여는 연속 동작으로 만들어 줘"]),
        Entry(tool: "zerodeck_update_button / zerodeck_delete_button / zerodeck_move_button", topic: "버튼", summary: "버튼 이름, 아이콘, 색, 동작을 고치거나 지우거나 옮깁니다.", examples: ["Slack 버튼 색을 초록으로 바꿔 줘", "메모 버튼을 고정 줄로 옮겨 줘"]),
        Entry(tool: "zerodeck_bulk_edit", topic: "버튼", summary: "여러 버튼을 한 번에 추가, 수정, 삭제, 이동, 복사합니다(한 번에 저장, 실패하면 아무것도 바꾸지 않음).", examples: ["앱 페이지 버튼 색을 모두 파랑으로 바꿔 줘", "시스템 페이지의 음량 버튼 3개를 회의 페이지에도 복사해 줘"]),
        Entry(tool: "zerodeck_manage_page", topic: "버튼", summary: "페이지 추가, 이름 변경, 삭제, 순서 변경, 복제(duplicate), 다른 페이지로 버튼 전체 복사(copy_items).", examples: ["회의 페이지를 복제해서 '회의 2'로 만들어 줘", "매크로 페이지 버튼을 개발 프로필 첫 페이지에 모두 복사해 줘"]),
        Entry(tool: "zerodeck_manage_folder", topic: "버튼", summary: "페이지 안 폴더를 만들고 고치고 지웁니다.", examples: ["앱 페이지에 '디자인' 폴더 만들어 줘"]),
        Entry(tool: "zerodeck_manage_profile", topic: "앱별", summary: "프로필(앱별 버튼 묶음)과 연결 앱, 자동 전환을 관리합니다. 앞에 있는 앱이 연결된 프로필 버튼이 현재 앱 탭에 나옵니다.", examples: ["Figma용 프로필 만들고 Figma에 연결해 줘"]),
        Entry(tool: "zerodeck_list_app_presets / zerodeck_import_app_preset", topic: "앱별", summary: "내장 앱별 기본 묶음과 사용자 묶음을 보고, 프로필에 복사합니다.", examples: ["VS Code 기본 버튼 묶음을 가져와 줘"]),
        Entry(tool: "zerodeck_manage_user_presets", topic: "앱별", summary: "앱별 맞춤 버튼 묶음을 만들고 고치고 지우고 JSON으로 내보내고 가져옵니다. apply로 프로필에 복사하면 아이패드에 나타납니다.", examples: ["지금 Xcode 프로필 버튼을 내 묶음으로 저장해 줘", "Chrome 기본 묶음을 복사해서 내 묶음으로 만들고 새 탭 버튼을 빼 줘"]),
        Entry(tool: "zerodeck_action", topic: "실행", summary: "버튼이나 동작을 맥에서 바로 실행(run)하거나 저장하지 않고 검사(check)합니다. 위험한 동작은 confirm: true가 필요합니다.", examples: ["업무 시작 버튼을 지금 실행해 줘", "이 단축키 동작이 맞는지 저장하지 말고 검사만 해 줘", "계산기 열어 줘"]),
        Entry(tool: "zerodeck_mac_info", topic: "맥 정보", summary: "설치된 앱, Dock 앱, 실행 중인 앱, 앞에 있는 앱, 단축어, 앱 메뉴의 단축키, 키 이름, 맥 상태 지금 값을 봅니다.", examples: ["지금 앞에 있는 앱 메뉴의 단축키를 모두 보여 줘", "Dock에 있는 앱 목록 보여 줘", "맥 디스크 남은 용량 알려 줘"]),
        Entry(tool: "zerodeck_manage_status_items", topic: "맥 상태", summary: "아이패드 위쪽 맥 상태 표시줄 항목을 켜고 끄고 순서와 크기를 바꿉니다.", examples: ["맥 상태 표시줄에서 네트워크 항목은 끄고 CPU를 맨 앞으로"]),
        Entry(tool: "zerodeck_manage_culprit_apps", topic: "원인 앱", summary: "맥이 주의 단계일 때 원인 앱을 찾아 보여 주는 기능의 기준을 바꾸고, 지금 원인과 상위 프로세스를 보고, 제외 목록(프로그램, 앱)을 관리합니다.", examples: ["지금 CPU 많이 쓰는 앱이 뭐야?", "mds_stores는 원인으로 보지 않게 해 줘"]),
        Entry(tool: "zerodeck_manage_ipad_settings", topic: "아이패드 설정", summary: "아이패드 화면 설정(테마, 버튼 모양과 크기, 효과음, 고정 버튼 줄, 자동 잠금 끄기, 재생 정보 표시줄, 맥 상태 경고와 기준, 자주 쓰는 순서 정렬, 옆 페이지 목록 펼침)을 보고 바꿉니다. 연결된 아이패드 모두에 바로 적용됩니다(아이패드 앱 1.0.16 이상).", examples: ["아이패드 테마를 청록으로 바꿔 줘", "아이패드 버튼을 조금 작게 해 줘", "CPU 경고 기준을 80%로 낮춰 줘", "아이패드 화면 설정을 처음 값으로 되돌려 줘"]),
        Entry(tool: "zerodeck_manage_pinned_bar", topic: "고정 버튼", summary: "화면 아래 고정 버튼 막대의 표시 여부와 버튼 크기(자동, 작게, 보통, 크게, 아주 크게 또는 40~120pt)를 보고 바꿉니다. 연결된 아이패드에 바로 적용됩니다(크기는 아이패드 앱 1.0.17부터).", examples: ["고정 버튼 크게 해 줘", "고정 버튼 크기 자동으로 돌려 줘", "고정 버튼 막대 상태 보여 줘", "고정 버튼 막대 숨겨 줘"]),
        Entry(tool: "zerodeck_manage_usage", topic: "이용 기록", summary: "자주 쓰는 앱 점수와 버튼 누른 횟수를 보고, 앱 제외, 고정 가중치, 반감 주기, 점수 지우기를 합니다.", examples: ["자주 쓰는 앱에서 게임 앱은 빼 줘", "Slack은 늘 자주 쓰는 앱에 나오게 해 줘", "이용 기록 반감 주기를 14일로 늘려 줘"]),
        Entry(tool: "zerodeck_manage_config / zerodeck_export_config", topic: "백업", summary: "설정 백업, 백업 목록, 복원(복원 전 자동 백업), 검사와 자동 수리, 변경 이력과 비교, 되돌리기를 합니다.", examples: ["지금 설정 백업해 줘", "방금 바꾼 거 되돌려 줘", "설정에 문제 있는지 검사하고 고쳐 줘", "어제 이후로 뭐가 바뀌었는지 보여 줘"]),
        Entry(tool: "zerodeck_agent", topic: "진단", summary: "에이전트 상태, 권한, 연결된 아이패드, 페어링 번호 발급, 업데이트 확인, 최근 기록을 봅니다.", examples: ["아이패드 연결이 안 되는데 상태 확인해 줘", "새 아이패드 페어링 번호 만들어 줘", "zerodeck 에이전트 업데이트 있는지 봐 줘"]),
        Entry(tool: "zerodeck_add_button / zerodeck_update_button (live)", topic: "실시간 표시", summary: "버튼에 실시간 값을 보여 줍니다(1.0.17부터): 셸 명령이나 단축어 결과, Claude Code와 naby 작업 상태, 마이크 음소거, 카메라 사용, 와이파이 켜짐. 예전 아이패드에서는 같은 버튼이 기본 동작만 실행합니다.", examples: ["5분마다 git 브랜치 이름을 보여 주는 버튼 만들어 줘", "zerodeck 프로젝트 Claude Code 작업 상태 버튼을 AI 페이지에 추가해 줘", "마이크 음소거 버튼을 고정 줄에 넣어 줘"]),
        Entry(tool: "zerodeck_manage_ai_status", topic: "AI 작업", summary: "Claude Code, naby 세션의 작업 중, 확인 대기, 쉬는 중 상태를 봅니다(1.0.17부터). 확인 대기 응답은 터미널에서 합니다.", examples: ["지금 Claude Code 세션 상태 보여 줘", "확인 기다리는 Claude Code 세션이 있는지 봐 줘"]),
        Entry(tool: "zerodeck_describe_actions", topic: "버튼", summary: "버튼 동작 종류와 필드, 예시, 상태 표시 조건, 아이콘 형식, 색상을 봅니다.", examples: ["버튼 동작 종류를 알려 줘"]),
    ]

    /// 아이패드 기기에만 저장되는 설정(MCP로 바꿀 수 없음)
    static let iPadOnly: [String] = [
        "맥 연결 정보(페어링, 인증서 지문)와 처음 안내 표시 여부처럼 기기마다 달라야 하는 값",
        "앞 앱별로 특정 페이지를 자동으로 보여 주는 규칙(지금은 앱별 프로필 전체가 현재 앱 탭에 나옴)",
    ]

    public static func render(topic: String?) -> JSONValue {
        let q = topic?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let selected = q.isEmpty ? entries : entries.filter {
            $0.tool.lowercased().contains(q) || $0.topic.lowercased().contains(q) || $0.summary.lowercased().contains(q)
        }
        var result: [String: JSONValue] = [
            "intro": .string("zerodeck은 아이패드를 맥 버튼 패널로 쓰는 앱입니다. 아래 도구로 Claude Code에서 버튼과 페이지를 꾸미고, 맥에서 동작을 바로 실행하고, 맥 상태와 이용 기록, 백업, 연결을 다룰 수 있습니다. 바꾼 설정은 연결된 아이패드에 바로 반영됩니다."),
            "tools": .array(selected.map { e in
                .object(["tool": .string(e.tool), "topic": .string(e.topic), "summary": .string(e.summary),
                         "examples": .array(e.examples.map(JSONValue.string))])
            })
        ]
        if q.isEmpty || "아이패드 설정 테마".contains(q) || q.contains("ipad") || q.contains("아이패드") {
            result["iPadOnlySettings"] = .array(iPadOnly.map(JSONValue.string))
            result["iPadOnlyNote"] = .string("테마, 버튼 모양과 크기 같은 아이패드 화면 설정은 1.0.16부터 zerodeck_manage_ipad_settings로 바꿀 수 있습니다(아이패드 앱 1.0.16 이상에서 적용). 위 항목만 아이패드 기기에 저장되어 MCP로 바꿀 수 없습니다.")
        }
        if selected.isEmpty {
            result["message"] = .string("'\(topic ?? "")'에 맞는 항목이 없습니다. topic 없이 부르면 전체를 보여 줍니다.")
        }
        result["safety"] = .string("화면 잠금, 디스플레이 끄기, 앱 종료, 셸, AppleScript, 키 입력, 이용 기록 전체 삭제, 페어링 해제는 confirm: true가 있어야 합니다. 설정을 바꾸는 도구는 저장할 때마다 변경 이력이 남아 zerodeck_manage_config(operation: undo)로 되돌릴 수 있습니다.")
        return .object(result)
    }
}
