import Foundation

/// MCP (Model Context Protocol) JSON-RPC 2.0 요청/응답 처리기
public final class MCPServerHandler: Sendable {
    public static let protocolVersion = "2024-11-05"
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
                "serverInfo": .object(["name": .string("zerodeck"), "version": .string("1.0.9")]),
                "instructions": .string("zerodeck 맥 에이전트 설정(버튼, 아이콘, 페이지, 고정 버튼, 맥 상태 표시줄 항목)을 조회하고 추가·수정·삭제합니다.")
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
                                                   pinnedOnly: arguments["pinnedOnly"]?.boolValue ?? false)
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
            default:
                return toolResponse(text: "알 수 없는 도구입니다: \(name)", isError: true)
            }
            let json = String(decoding: try output.encodeData(), as: UTF8.self)
            return toolResponse(text: json, isError: false)
        } catch {
            return toolResponse(text: error.localizedDescription, isError: true)
        }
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
                "pinnedOnly": prop("boolean", "true이면 하단 고정 버튼 목록만 반환합니다.")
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
                "pageNameOrId": prop("string", "추가할 페이지 이름 또는 UUID. 생략하면 첫 페이지에 추가합니다."),
                "folderNameOrId": prop("string", "페이지 안 폴더에 추가할 때 폴더 이름 또는 UUID."),
                "pinned": prop("boolean", "true이면 하단 고정 버튼 줄에 추가합니다(최대 8개)."),
                "slot": prop("integer", "0부터 시작하는 칸 위치. 생략하면 빈칸 또는 끝에 추가합니다."),
                "iconType": prop("string", "아이콘 형식: symbol(SF Symbols 이름), appIcon(맥 앱 bundleId), none."),
                "iconValue": prop("string", "SF Symbols 이름(예: terminal, globe) 또는 앱 bundleId(예: com.apple.Safari)."),
                "color": prop("string", "색상 번호(0~11) 또는 이름(회색, 남색, 파랑, 청록, 초록, 노랑, 주황, 빨강, 분홍, 보라, 갈색, 흑연)."),
                "action": .object([
                    "type": .string("object"),
                    "description": .string("버튼 동작 JSON. 예: {type:'app.open', bundleId:'com.apple.Safari'}, {type:'open.url', url:'https://...'}, {type:'hotkey', key:'t', modifiers:['cmd'], target:{bundleId:'com.apple.Safari', returnToPrevious:false}}, {type:'text', text:'안녕', method:'unicode'}, {type:'media', command:'playPause'}, {type:'volume', command:'up', step:6}, {type:'shortcut', name:'단축어이름'}, {type:'shell', command:'...'}, {type:'applescript', source:'...'}, {type:'system', command:'screenshot'}, {type:'sequence', steps:[{action:{...}, delayMs:200}]}")
                ]),
                "stateBinding": .object([
                    "type": .string("object"),
                    "description": .string("켜진 상태 표시 조건(선택): {type:'muted'}, {type:'playing'}, {type:'appRunning', bundleId:'...'}")
                ])
            ],
            required: ["title", "action"]
        ),
        tool(
            name: "zerodeck_update_button",
            description: "기존 버튼(아이콘)의 이름, 아이콘, 색상, 동작, 상태 표시 조건 또는 위치를 수정합니다.",
            properties: [
                "buttonIdOrTitle": prop("string", "수정할 버튼의 UUID 또는 이름."),
                "pageNameOrId": prop("string", "동일한 이름의 버튼이 여러 페이지에 있을 때 구분용 페이지 이름 또는 UUID."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 찾을 때 true."),
                "newTitle": prop("string", "새 버튼 이름."),
                "iconType": prop("string", "새 아이콘 형식(symbol, appIcon, none)."),
                "iconValue": prop("string", "새 SF Symbols 이름 또는 앱 bundleId."),
                "color": prop("string", "새 색상 번호(0~11) 또는 이름."),
                "action": .object(["type": .string("object"), "description": .string("새 동작 JSON.")]),
                "stateBinding": .object(["type": .string("object"), "description": .string("새 상태 표시 조건.")]),
                "clearStateBinding": prop("boolean", "true이면 상태 표시 조건을 제거합니다."),
                "newSlot": prop("integer", "이동할 새 칸 번호(0부터 시작).")
            ],
            required: ["buttonIdOrTitle"]
        ),
        tool(
            name: "zerodeck_delete_button",
            description: "지정한 버튼(아이콘)을 페이지, 폴더 또는 고정 버튼 줄에서 삭제합니다.",
            properties: [
                "buttonIdOrTitle": prop("string", "삭제할 버튼의 UUID 또는 이름."),
                "pageNameOrId": prop("string", "동일한 이름의 버튼이 여러 페이지에 있을 때 구분용 페이지 이름 또는 UUID."),
                "pinned": prop("boolean", "고정 버튼 줄에서만 삭제할 때 true.")
            ],
            required: ["buttonIdOrTitle"]
        ),
        tool(
            name: "zerodeck_manage_page",
            description: "페이지를 추가하거나 이름을 바꾸거나 삭제합니다.",
            properties: [
                "operation": prop("string", "수행할 작업: add, rename, delete."),
                "pageNameOrId": prop("string", "rename 또는 delete 대상 페이지 이름 또는 UUID."),
                "name": prop("string", "새 페이지 이름(add, rename 시 필수)."),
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
        )
    ]

    private static func prop(_ type: String, _ description: String) -> JSONValue {
        .object(["type": .string(type), "description": .string(description)])
    }

    private static func tool(name: String, description: String,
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
