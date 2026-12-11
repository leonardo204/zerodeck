import Foundation

/// MCP (Model Context Protocol) JSON-RPC 2.0 요청/응답 처리기
public final class MCPServerHandler: Sendable {
    public static let protocolVersion = "2024-11-05"
    /// 서버 버전. 앱 번들의 버전을 쓰고, 번들 정보가 없으면(테스트, 개발 실행) "dev"입니다.
    public static var serverVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
    private let service: DeckToolService

    public init(service: DeckToolService) {
        self.service = service
    }

    /// JSON-RPC 요청 한 건을 처리합니다. notification(id 없음)이면 nil을 돌려줍니다.
    public func handle(_ data: Data) async -> Data? {
        guard let request = try? JSONDecoder().decode(RPCRequest.self, from: data) else {
            return encodeError(id: .null, code: -32700, message: "JSON을 해석하지 못했습니다.")
        }
        guard let id = request.id else {
            // notifications/initialized 등 응답이 필요 없는 알림
            return nil
        }

        switch request.method {
        case "initialize":
            let clientVersion = request.params?["protocolVersion"]?.stringValue
            let negotiated = clientVersion ?? Self.protocolVersion
            let result: JSONValue = .object([
                "protocolVersion": .string(negotiated),
                "capabilities": .object(["tools": .object([:])]),
                "serverInfo": .object(["name": .string("zerodeck"), "version": .string(Self.serverVersion)]),
                "instructions": .string("zerodeck 맥 에이전트 설정(프로필, 앱별 버튼, 버튼, 아이콘, 폴더, 페이지, 고정 버튼, 맥 상태 표시줄 항목, 시스템 주의 단계의 원인 앱 표시, 아이패드 화면 설정)을 조회하고 추가·수정·삭제합니다. 맥에서 동작을 바로 실행하거나 검사하고, 맥 정보(앱, Dock, 실행 중인 앱, 단축어, 메뉴 단축키, 맥 상태)를 조회하며, 이용 기록 개인화, 설정 백업·복원·되돌리기, 일괄 편집, 연결 진단도 합니다. 처음이면 zerodeck_help로 할 수 있는 일을 확인하세요.")
            ])
            return encodeResult(id: id, result: result)

        case "ping":
            return encodeResult(id: id, result: .object([:]))

        case "tools/list":
            return encodeResult(id: id, result: .object(["tools": .array(MCPToolCatalog.definitions)]))

        case "tools/call":
            guard let name = request.params?["name"]?.stringValue else {
                return encodeError(id: id, code: -32602, message: "도구 이름(name)이 필요합니다.")
            }
            let args = request.params?["arguments"]?.objectValue ?? [:]
            let result = await callTool(name: name, arguments: args)
            return encodeResult(id: id, result: result)

        default:
            return encodeError(id: id, code: -32601, message: "지원하지 않는 메서드입니다: \(request.method)")
        }
    }

    public func callTool(name: String, arguments: [String: JSONValue]) async -> JSONValue {
        do {
            let output: JSONValue
            switch name {
            case "zerodeck_get_overview":
                output = try service.overview()
            case "zerodeck_list_buttons":
                output = try service.listButtons(pageNameOrId: arguments["pageNameOrId"]?.stringValue,
                                                   pinnedOnly: arguments["pinnedOnly"]?.boolValue ?? false,
                                                   profileNameOrId: arguments["profileNameOrId"]?.stringValue)
            case "zerodeck_add_button":
                output = try service.addButton(args: arguments)
            case "zerodeck_update_button":
                output = try service.updateButton(args: arguments)
            case "zerodeck_delete_button":
                output = try service.deleteButton(args: arguments)
            case "zerodeck_manage_page":
                output = try service.managePage(args: arguments)
            case "zerodeck_list_apps_and_shortcuts":
                output = await service.listAppsAndShortcuts(query: arguments["query"]?.stringValue)
            case "zerodeck_manage_status_items":
                output = try service.manageStatusItems(args: arguments)
            case "zerodeck_manage_profile":
                output = try service.manageProfile(args: arguments)
            case "zerodeck_manage_culprit_apps":
                output = try service.manageCulpritApps(args: arguments)
            case "zerodeck_manage_ipad_settings":
                output = try service.manageIPadSettings(args: arguments)
            case "zerodeck_manage_pinned_bar":
                output = try service.managePinnedBar(args: arguments)
            case "zerodeck_list_app_presets":
                output = try service.listAppPresets(bundleId: arguments["bundleId"]?.stringValue)
            case "zerodeck_import_app_preset":
                output = try service.importAppPreset(args: arguments)
            case "zerodeck_move_button":
                output = try service.moveButton(args: arguments)
            case "zerodeck_manage_folder":
                output = try service.manageFolder(args: arguments)
            case "zerodeck_add_buttons":
                output = try service.addButtons(args: arguments)
            case "zerodeck_describe_actions":
                output = service.describeActions()
            case "zerodeck_export_config":
                output = try service.exportConfig()
            case "zerodeck_action":
                output = try await service.action(args: arguments)
            case "zerodeck_mac_info":
                output = try await service.macInfo(args: arguments)
            case "zerodeck_manage_usage":
                output = try service.manageUsage(args: arguments)
            case "zerodeck_manage_config":
                output = try service.manageConfig(args: arguments)
            case "zerodeck_bulk_edit":
                output = try service.bulkEdit(args: arguments)
            case "zerodeck_agent":
                output = try await service.agent(args: arguments)
            case "zerodeck_manage_user_presets":
                output = try service.manageUserPresets(args: arguments)
            case "zerodeck_manage_ai_status":
                output = try service.manageAIStatus(args: arguments)
            case "zerodeck_help":
                output = MCPHelp.render(topic: arguments["topic"]?.stringValue)
            default:
                return toolResponse(text: "알 수 없는 도구입니다: \(name). zerodeck_help로 도구 목록을 확인해 주세요.", isError: true)
            }
            let json = String(decoding: try output.encodeData(), as: UTF8.self)
            Self.record(name, arguments, ok: true)
            return toolResponse(text: json, isError: false)
        } catch {
            Self.record(name, arguments, ok: false, error.localizedDescription)
            return toolResponse(text: error.localizedDescription, isError: true)
        }
    }

    /// 도구 호출 기록(진단용, 메모리에만 남김)
    private static func record(_ name: String, _ args: [String: JSONValue], ok: Bool, _ message: String? = nil) {
        let op = args["operation"]?.stringValue.map { "(\($0))" } ?? ""
        let tail = message.map { ": " + String($0.prefix(160)) } ?? ""
        AgentLog.shared.log("MCP \(name)\(op) \(ok ? "성공" : "실패")\(tail)", alsoNSLog: false)
    }

    public func toolResponse(text: String, isError: Bool) -> JSONValue {
        .object([
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
            "isError": .bool(isError)
        ])
    }

    private func encodeResult(id: JSONValue, result: JSONValue) -> Data? {
        try? JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result
        ]).encodeData()
    }

    private func encodeError(id: JSONValue, code: Int, message: String) -> Data? {
        try? JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(["code": .int(code), "message": .string(message)])
        ]).encodeData()
    }
}

private struct RPCRequest: Decodable {
    var jsonrpc: String?
    var id: JSONValue?
    var method: String
    var params: [String: JSONValue]?
}

public enum MCPToolCatalog {
    public static let definitions: [JSONValue] = [
        tool(
            name: "zerodeck_get_overview",
            description: "zerodeck의 전체 프로필, 페이지 목록, 하단 고정 버튼, 맥 상태 표시줄 항목 및 사용 가능한 색상 팔레트를 조회합니다.",
            properties: [:],
            required: []
        ),
        tool(
            name: "zerodeck_list_buttons",
            description: "지정한 페이지(또는 전체 페이지)와 고정 버튼 줄에 배치된 버튼·아이콘 목록을 조회합니다.",
            properties: [
                "pageNameOrId": prop("string", "페이지 이름(예: 시스템, 미디어, 앱, AI, 회의, 매크로) 또는 UUID. 비우면 전체 페이지를 반환합니다."),
                "pinnedOnly": prop("boolean", "true이면 하단 고정 버튼 목록만 반환합니다."),
                "profileNameOrId": prop("string", "대상 프로필 이름, UUID 또는 연결된 앱 bundleId. 생략하면 기본 프로필입니다.")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_list_apps_and_shortcuts",
            description: "맥에 설치된 앱(이름, bundleId)과 macOS 단축어 목록을 검색합니다. 앱 실행 버튼이나 앱 아이콘을 추가하기 전에 정확한 bundleId를 찾을 때 사용합니다.",
            properties: [
                "query": prop("string", "앱 이름, bundleId 또는 단축어 이름 검색어(선택).")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_add_button",
            description: "zerodeck 페이지, 폴더 또는 하단 고정 줄에 새 버튼(아이콘)을 추가합니다. 저장 후 연결된 아이패드에 즉시 반영됩니다.",
            properties: [
                "title": prop("string", "버튼에 표시할 이름."),
                "profileNameOrId": prop("string", "대상 프로필 이름, UUID 또는 연결된 앱 bundleId. 생략하면 기본 프로필입니다."),
                "pageNameOrId": prop("string", "추가할 페이지 이름 또는 UUID. 생략하면 첫 페이지에 추가합니다."),
                "folderNameOrId": prop("string", "페이지 안 폴더에 추가할 때 폴더 이름 또는 UUID."),
                "pinned": prop("boolean", "true이면 하단 고정 버튼 줄에 추가합니다(최대 8개)."),
                "slot": prop("integer", "0부터 시작하는 칸 위치. 생략하면 빈칸 또는 끝에 추가합니다."),
                "iconType": prop("string", "아이콘 형식: symbol(SF Symbols 이름), appIcon(맥 앱 bundleId), none."),
                "iconValue": prop("string", "SF Symbols 이름(예: terminal, globe) 또는 앱 bundleId(예: com.apple.Safari)."),
                "color": prop("string", "색상 번호(0~11) 또는 이름(회색, 남색, 파랑, 청록, 초록, 노랑, 주황, 빨강, 분홍, 보라, 갈색, 흑연)."),
                "action": .object([
                    "type": .string("object"),
                    "description": .string("버튼 동작 JSON(실시간 표시가 ai나 toggle이 아니면 필수). 예: {type:'app.open', bundleId:'com.apple.Safari'}, {type:'open.url', url:'https://...'}, {type:'hotkey', key:'t', modifiers:['cmd'], target:{bundleId:'com.apple.Safari', returnToPrevious:false}}, {type:'text', text:'안녕', method:'unicode'}, {type:'media', command:'playPause'}, {type:'volume', command:'up', step:6}, {type:'shortcut', name:'단축어이름'}, {type:'shell', command:'...'}, {type:'applescript', source:'...'}, {type:'system', command:'screenshot'}, {type:'sequence', steps:[{action:{...}, delayMs:200}]}")
                ]),
                "stateBinding": .object([
                    "type": .string("object"),
                    "description": .string("켜진 상태 표시 조건(선택): {type:'muted'}, {type:'playing'}, {type:'appRunning', bundleId:'...'}")
                ]),
                "live": liveProperty
            ],
            required: ["title"]
        ),
        tool(
            name: "zerodeck_update_button",
            description: "기존 버튼(아이콘)의 이름, 아이콘, 색상, 동작, 상태 표시 조건 또는 위치를 수정합니다.",
            properties: [
                "buttonIdOrTitle": prop("string", "수정할 버튼의 UUID 또는 이름."),
                "profileNameOrId": prop("string", "대상 프로필 이름, UUID 또는 연결된 앱 bundleId. 생략하면 기본 프로필입니다."),
                "pageNameOrId": prop("string", "동일한 이름의 버튼이 여러 페이지에 있을 때 구분용 페이지 이름 또는 UUID."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 찾을 때 true."),
                "newTitle": prop("string", "새 버튼 이름."),
                "iconType": prop("string", "새 아이콘 형식(symbol, appIcon, none)."),
                "iconValue": prop("string", "새 SF Symbols 이름 또는 앱 bundleId."),
                "color": prop("string", "새 색상 번호(0~11) 또는 이름."),
                "action": .object(["type": .string("object"), "description": .string("새 동작 JSON.")]),
                "stateBinding": .object(["type": .string("object"), "description": .string("새 상태 표시 조건.")]),
                "clearStateBinding": prop("boolean", "true이면 상태 표시 조건을 제거합니다."),
                "live": liveProperty,
                "clearLive": prop("boolean", "true이면 실시간 표시를 제거합니다(동작은 그대로)."),
                "newSlot": prop("integer", "이동할 새 칸 번호(0부터 시작).")
            ],
            required: ["buttonIdOrTitle"]
        ),
        tool(
            name: "zerodeck_delete_button",
            description: "지정한 버튼(아이콘)을 페이지, 폴더 또는 고정 버튼 줄에서 삭제합니다.",
            properties: [
                "buttonIdOrTitle": prop("string", "삭제할 버튼의 UUID 또는 이름."),
                "profileNameOrId": prop("string", "대상 프로필 이름, UUID 또는 연결된 앱 bundleId. 생략하면 기본 프로필입니다."),
                "pageNameOrId": prop("string", "동일한 이름의 버튼이 여러 페이지에 있을 때 구분용 페이지 이름 또는 UUID."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 삭제할 때 true.")
            ],
            required: ["buttonIdOrTitle"]
        ),
        tool(
            name: "zerodeck_manage_page",
            description: "페이지를 추가하거나 이름을 바꾸거나 삭제하거나 순서를 바꿉니다. 페이지를 통째로 복제(duplicate)하거나 한 페이지의 버튼을 다른 페이지로 모두 복사(copy_items)할 수도 있습니다.",
            properties: [
                "operation": prop("string", "수행할 작업: add, rename, delete, move, duplicate(페이지 복제, 버튼은 새 ID), copy_items(pageNameOrId의 항목을 toPageNameOrId 끝에 복사)."),
                "toProfileNameOrId": prop("string", "duplicate, copy_items 대상 프로필(생략하면 같은 프로필)."),
                "toPageNameOrId": prop("string", "copy_items 대상 페이지."),
                "replace": prop("boolean", "copy_items 시 대상 페이지의 기존 항목을 지우고 넣을지(기본값 false, 끝에 추가)."),
                "profileNameOrId": prop("string", "대상 프로필 이름, UUID 또는 연결된 앱 bundleId. 생략하면 기본 프로필입니다."),
                "pageNameOrId": prop("string", "rename, delete, move 대상 페이지 이름 또는 UUID."),
                "position": prop("integer", "move 시 옮길 위치, duplicate 시 넣을 위치(0부터 시작, 생략하면 원본 바로 뒤)."),
                "name": prop("string", "새 페이지 이름(add, rename 시 필수, duplicate 시 생략하면 '원본 이름 사본')."),
                "symbol": prop("string", "페이지 SF Symbols 아이콘 이름(선택).")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_manage_status_items",
            description: "위쪽 맥 상태 표시줄의 상태 아이콘·항목(cpu, memory, disk, battery, uptime, load, netIn, netOut)을 조회하거나 켜고 끄고 순서를 바꾸고 크기(small/large)를 변경합니다.",
            properties: [
                "operation": prop("string", "수행할 작업: list, set_enabled, reorder, set_size, set_items, reset."),
                "item": prop("string", "대상 상태 항목(cpu, memory, disk, battery, uptime, load, netIn, netOut 또는 한국어 이름)."),
                "enabled": prop("boolean", "set_enabled 시 켜기(true) 또는 끄기(false)."),
                "position": prop("integer", "reorder 시 이동할 위치(0부터 시작)."),
                "size": prop("string", "set_size 시 크기(small 또는 large)."),
                "items": .object([
                    "type": .string("array"),
                    "description": .string("set_items 시 전체 항목 순서 및 표시 여부 배열. 예: [{item:'cpu', on:true}, ...]")
                ])
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_manage_culprit_apps",
            description: "맥이 주의 단계(CPU, 부하, 메모리)일 때 원인을 찾아 아이패드 \"현재 앱\" 탭의 자주 쓰는 앱 맨 앞에 빨간 테두리로 보여 주는 기능을 설정하거나 지금 원인을 조회합니다. 사용량은 프로세스 단위로 본 뒤 소속 앱으로 묶습니다. 앱 밖 프로그램(node, python 등)은 부모 프로세스를 따라 그 프로그램을 띄운 앱(터미널, 편집기 등)에 넣고 프로그램 이름을 함께 보여 주며, 부모 앱이 없으면 프로그램 자체를 원인으로 보여 줍니다(누르면 활동 상태 보기). CPU와 부하는 CPU를 가장 많이 쓰는 묶음, 메모리는 메모리를 가장 많이 쓰는 묶음을 원인으로 보고, 1위가 전체 사용량의 최소 비율에 못 미치면 원인 없음으로 봅니다. 설정은 맥 에이전트 설정 파일에 저장되고 바로 적용됩니다.",
            properties: [
                "operation": prop("string", "수행할 작업: get(설정 조회), set(설정 변경), reset(기본값으로), current(지금 원인, 항목별 후보, 묶음 단위 상위, 프로세스 단위 상위(이름, pid, 소속 앱, CPU%, 메모리) 조회), list_exclusions(제외 목록 조회), add_exclusions, remove_exclusions(제외할 프로그램 이름이나 앱 넣고 빼기), reset_exclusions(기본 제외 목록으로)."),
                "programs": stringArray("add_exclusions, remove_exclusions 시 프로그램(실행 파일) 이름 목록. 예: [\"node\", \"mds_stores\"]. 기본 목록(kernel_task, WindowServer 등)도 뺄 수 있습니다."),
                "bundleIds": stringArray("add_exclusions, remove_exclusions 시 원인으로 보지 않을 앱 bundleId 목록."),
                "enabled": prop("boolean", "set 시 기능 켜기(true) 또는 끄기(false)."),
                "kinds": stringArray("set 시 대상 항목 목록(cpu, load, memory 또는 한국어 이름). 예: [\"cpu\", \"memory\"]"),
                "cpuPercent": prop("number", "set 시 CPU 주의 기준(사용률 %, 1~100). 기본값 85."),
                "loadPerCore": prop("number", "set 시 부하 주의 기준(1분 평균 부하 ÷ 코어 수, 0.1~10). 기본값 1.0."),
                "memoryPercent": prop("number", "set 시 메모리 주의 기준(사용률 %, 1~100). 기본값 88."),
                "enterDelaySec": prop("number", "set 시 주의 단계가 몇 초 이어지면 원인을 표시할지(0~600, 최근 2회 이상 연속 주의일 때만). 기본값 4."),
                "exitDelaySec": prop("number", "set 시 주의 단계가 풀린 뒤 몇 초 지나면 원래 순서로 되돌릴지(0~600). 기본값 30."),
                "minSharePercent": prop("number", "set 시 1위 묶음이 전체 사용량에서 차지해야 하는 최소 비율(%, 1~100). 이보다 작으면 원인 없음으로 봅니다. 기본값 25.")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_manage_profile",
            description: "프로필(앱별 버튼 묶음)을 조회, 추가, 이름 변경, 삭제하고 연결 앱(bundleId)과 자동 전환 여부를 설정합니다. 아이패드 \"현재 앱\" 탭은 앞에 있는 앱이 연결된 프로필의 버튼을 앱 기본 묶음보다 먼저 보여 줍니다.",
            properties: [
                "operation": prop("string", "수행할 작업: list, add, rename, delete, set_apps, add_apps, remove_apps, set_auto_switch."),
                "profileNameOrId": prop("string", "rename, delete, set_apps, add_apps, remove_apps 대상 프로필 이름, UUID 또는 연결 앱 bundleId."),
                "name": prop("string", "add 시 프로필 이름, rename 시 새 이름."),
                "bundleIds": stringArray("연결할 앱 bundleId 목록(add, set_apps, add_apps, remove_apps). 기본 프로필에는 연결할 수 없고, 다른 앱별 프로필에 이미 연결된 앱은 거절합니다."),
                "pageName": prop("string", "add 시 만들 첫 페이지 이름(기본값: 버튼)."),
                "symbol": prop("string", "add 시 첫 페이지 SF Symbols 아이콘(기본값: square.grid.2x2)."),
                "enabled": prop("boolean", "set_auto_switch 시 앞에 있는 앱에 따라 프로필 자동 전환 여부.")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_list_app_presets",
            description: "앱에 내장된 앱별 기본 버튼 묶음과 사용자가 만든 앱 묶음(userPresets)을 조회합니다. bundleId를 생략하면 묶음이 있는 앱 목록과 버튼 이름을, 지정하면 그 묶음의 버튼(이름, 아이콘, 동작)을 반환합니다.",
            properties: [
                "bundleId": prop("string", "조회할 앱 bundleId(선택).")
            ],
            required: []
        ),
        tool(
            name: "zerodeck_import_app_preset",
            description: "앱별 기본 버튼 묶음을 프로필 첫 페이지에 복사합니다. 프로필을 지정하지 않으면 그 앱이 연결된 프로필을 쓰고, 없으면 그 앱을 연결한 새 프로필을 만듭니다. 복사 후에는 버튼을 자유롭게 고칠 수 있습니다.",
            properties: [
                "bundleId": prop("string", "기본 묶음을 가져올 앱 bundleId."),
                "profileNameOrId": prop("string", "복사할 대상 프로필 이름, UUID 또는 연결 앱 bundleId(선택)."),
                "name": prop("string", "새 프로필을 만들 때 쓸 이름(선택). 생략하면 앱 이름을 씁니다."),
                "replace": prop("boolean", "true이면 첫 페이지의 기존 항목을 지우고 넣습니다. 기본값은 끝에 추가입니다."),
                "source": prop("string", "가져올 묶음: user(사용자 묶음), builtin(내장 기본 묶음), auto(기본값, 사용자 묶음이 있으면 그것).")
            ],
            required: ["bundleId"]
        ),
        tool(
            name: "zerodeck_move_button",
            description: "버튼을 같은 위치 안에서 순서를 바꾸거나 다른 페이지, 폴더, 프로필 또는 고정 버튼 줄로 옮깁니다.",
            properties: [
                "buttonIdOrTitle": prop("string", "옮길 버튼의 UUID 또는 이름."),
                "profileNameOrId": prop("string", "버튼을 찾을 프로필(생략하면 기본 프로필)."),
                "pageNameOrId": prop("string", "버튼을 찾을 페이지 이름 또는 UUID."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 찾을 때 true."),
                "toProfileNameOrId": prop("string", "옮길 대상 프로필(생략하면 버튼이 있던 프로필)."),
                "toPageNameOrId": prop("string", "옮길 대상 페이지(생략하면 같은 페이지, 다른 프로필이면 첫 페이지)."),
                "toFolderNameOrId": prop("string", "옮길 대상 폴더 이름 또는 UUID."),
                "toPinned": prop("boolean", "true이면 고정 버튼 줄로 옮깁니다(최대 8개)."),
                "toSlot": prop("integer", "옮길 칸 번호(0부터 시작). 같은 위치 안에서 순서를 바꿀 때는 필수이고, 다른 위치로 옮길 때 생략하면 끝에 추가합니다.")
            ],
            required: ["buttonIdOrTitle"]
        ),
        tool(
            name: "zerodeck_manage_folder",
            description: "페이지 안 폴더를 조회, 추가, 이름 변경, 삭제합니다. 폴더 안에 폴더는 둘 수 없습니다.",
            properties: [
                "operation": prop("string", "수행할 작업: list, add, rename, delete."),
                "profileNameOrId": prop("string", "대상 프로필(생략하면 기본 프로필)."),
                "pageNameOrId": prop("string", "대상 페이지 이름 또는 UUID. add에서 생략하면 첫 페이지, list에서 생략하면 전체 페이지입니다."),
                "folderNameOrId": prop("string", "rename, delete 대상 폴더 이름 또는 UUID."),
                "title": prop("string", "add 시 폴더 이름, rename 시 새 이름."),
                "iconValue": prop("string", "폴더 SF Symbols 아이콘 이름(기본값: folder.fill)."),
                "color": prop("string", "색상 번호(0~11) 또는 이름(회색, 남색, 파랑, 청록, 초록, 노랑, 주황, 빨강, 분홍, 보라, 갈색, 흑연)."),
                "slot": prop("integer", "add, rename 시 놓을 칸 번호(0부터 시작)."),
                "keepItems": prop("boolean", "delete 시 폴더 안 버튼을 폴더 자리에 꺼내 둘지 여부(기본값 true). false이면 함께 삭제합니다.")
            ],
            required: ["operation"]
        ),
        tool(
            name: "zerodeck_add_buttons",
            description: "여러 버튼을 한 번에 추가하고 한 번만 저장합니다. 항목 하나라도 잘못되면 아무것도 저장하지 않고 오류에 항목 번호를 알려 줍니다.",
            properties: [
                "profileNameOrId": prop("string", "기본 대상 프로필(항목별 profileNameOrId가 우선합니다). 생략하면 기본 프로필입니다."),
                "buttons": .object([
                    "type": .string("array"),
                    "description": .string("추가할 버튼 목록. 각 항목은 zerodeck_add_button과 같은 필드(title, action, pageNameOrId, folderNameOrId, pinned, slot, iconType, iconValue, color, stateBinding, live)를 씁니다."),
                    "items": .object(["type": .string("object")])
                ])
            ],
            required: ["buttons"]
        ),
        tool(
            name: "zerodeck_describe_actions",
            description: "버튼 추가·수정 도구가 받는 모든 동작 종류(필수 필드와 예시), 상태 표시 조건, 아이콘 형식, 색상 팔레트를 JSON으로 반환합니다.",
            properties: [:],
            required: []
        ),
        tool(
            name: "zerodeck_export_config",
            description: "현재 zerodeck 설정 전체(DeckConfig JSON)를 반환합니다. 조회 전용입니다.",
            properties: [:],
            required: []
        )
    ] + extendedDefinitions

    /// 버튼 실시간 표시(live) 인자 설명
    static let liveProperty: JSONValue = .object([
        "type": .string("object"),
        "description": .string("실시간 표시(선택, 아이패드 앱과 맥 에이전트 1.0.17부터). type으로 종류를 고릅니다. "
            + "command: {type:'command', shell:'셸 명령', intervalSec:30} 맥에서 /bin/zsh -lc로 실행한 결과 첫 줄을 버튼에 표시(intervalSec 5~3600, 기본값 30, 한 번 실행은 10초까지). "
            + "shortcut: {type:'shortcut', name:'단축어 이름', intervalSec:300} 단축어 실행 결과 표시. "
            + "ai: {type:'ai', source:'claudeCode'|'naby'|'any', project:'작업 폴더 경로나 이름(선택)'} Claude Code, naby 작업 상태(확인 대기, 작업 중, 쉬는 중) 표시. "
            + "toggle: {type:'toggle', toggle:'micMute'|'camera'|'wifi'} 마이크 음소거, 카메라 사용 중(읽기만), 와이파이 켜짐 표시와 누르면 바꾸기. "
            + "ai와 toggle은 action을 생략하면 예전 아이패드용 기본 동작(터미널이나 naby 열기, 시스템 설정 열기)을 넣습니다.")
    ])

    static func prop(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    static func stringArray(_ description: String) -> JSONValue {
        .object(["type": .string("array"), "description": .string(description), "items": .object(["type": .string("string")])])
    }

    static func tool(name: String, description: String,
                             properties: [String: JSONValue], required: [String]) -> JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map(JSONValue.string))
            ])
        ])
    }
}
