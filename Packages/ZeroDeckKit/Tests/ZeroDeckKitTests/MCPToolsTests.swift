#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("Claude Code MCP 도구와 로컬 API")
struct MCPToolsTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-mcp-\(UUID().uuidString)", isDirectory: true)
    }

    final class VersionRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var versions: [Int] = []
        func record(_ v: Int) { lock.withLock { versions.append(v) } }
        var all: [Int] { lock.withLock { versions } }
    }

    @Test("버튼 추가, 수정, 삭제, 고정 버튼 제한과 검증")
    func buttonCRUD() throws {
        let store = ConfigStore(directory: tempDir())
        let recorder = VersionRecorder()
        let service = DeckToolService(configStore: store, onConfigSaved: { recorder.record($0) })

        let added = try service.addButton(args: [
            "title": .string("Slack 열기"),
            "pageNameOrId": .string("앱"),
            "color": .string("파랑"),
            "action": .object(["type": .string("app.open"), "bundleId": .string("com.tinyspeck.slackmacgap")])
        ])
        #expect(added.objectValue?["ok"]?.boolValue == true)
        #expect(added.objectValue?["button"]?.objectValue?["icon"]?.objectValue?["type"]?.stringValue == "appIcon")

        let updated = try service.updateButton(args: [
            "buttonIdOrTitle": .string("Slack 열기"),
            "pageNameOrId": .string("앱"),
            "newTitle": .string("슬랙"),
            "color": .string("초록")
        ])
        #expect(updated.objectValue?["button"]?.objectValue?["title"]?.stringValue == "슬랙")
        #expect(updated.objectValue?["button"]?.objectValue?["colorName"]?.stringValue == "초록")

        let listed = try service.listButtons(pageNameOrId: "앱")
        let items = listed.objectValue?["pages"]?.arrayValue?.first?.objectValue?["items"]?.arrayValue ?? []
        #expect(items.contains { $0.objectValue?["title"]?.stringValue == "슬랙" })

        let deleted = try service.deleteButton(args: [
            "buttonIdOrTitle": .string("슬랙"),
            "pageNameOrId": .string("앱")
        ])
        #expect(deleted.objectValue?["deletedTitle"]?.stringValue == "슬랙")

        // 고정 버튼 최대 8개 제한
        let currentPinned = try store.loadOrCreate().pinned.count
        for i in currentPinned..<DeckConfig.maxPinned {
            _ = try service.addButton(args: [
                "title": .string("고정\(i)"),
                "pinned": .bool(true),
                "action": .object(["type": .string("media"), "command": .string("next")])
            ])
        }
        #expect(throws: DeckToolError.self) {
            _ = try service.addButton(args: [
                "title": .string("초과"),
                "pinned": .bool(true),
                "action": .object(["type": .string("media"), "command": .string("next")])
            ])
        }
        #expect(!recorder.all.isEmpty)
    }

    @Test("페이지 추가, 이름 변경, 삭제와 상태 항목 편집")
    func pageAndStatusItems() throws {
        let store = ConfigStore(directory: tempDir())
        let service = DeckToolService(configStore: store)

        let addedPage = try service.managePage(args: [
            "operation": .string("add"),
            "name": .string("작업실"),
            "symbol": .string("hammer.fill")
        ])
        #expect(addedPage.objectValue?["page"]?.objectValue?["name"]?.stringValue == "작업실")

        let renamed = try service.managePage(args: [
            "operation": .string("rename"),
            "pageNameOrId": .string("작업실"),
            "name": .string("빌드")
        ])
        #expect(renamed.objectValue?["page"]?.objectValue?["name"]?.stringValue == "빌드")

        _ = try service.managePage(args: ["operation": .string("delete"), "pageNameOrId": .string("빌드")])

        // 상태 항목 편집: 끄기, 순서 이동, 크기 변경, 초기화
        let off = try service.manageStatusItems(args: [
            "operation": .string("set_enabled"),
            "item": .string("부하"),
            "enabled": .bool(false)
        ])
        let itemsAfterOff = off.objectValue?["items"]?.arrayValue ?? []
        let loadEntry = itemsAfterOff.first { $0.objectValue?["item"]?.stringValue == "load" }
        #expect(loadEntry?.objectValue?["on"]?.boolValue == false)
        #expect(off.objectValue?["revision"]?.intValue == 2)

        let reordered = try service.manageStatusItems(args: [
            "operation": .string("reorder"),
            "item": .string("battery"),
            "position": .int(0)
        ])
        #expect(reordered.objectValue?["items"]?.arrayValue?.first?.objectValue?["item"]?.stringValue == "battery")

        let resized = try service.manageStatusItems(args: [
            "operation": .string("set_size"),
            "size": .string("큰 아이콘")
        ])
        #expect(resized.objectValue?["size"]?.stringValue == "large")

        let loaded = try store.loadOrCreate()
        #expect(loaded.statusDisplay?.size == .large)
        #expect(loaded.statusDisplay?.items.first?.item == .battery)
    }

    @Test("로컬 HTTP API 보안(인증 거절, 0600 파일)과 MCP stdio 브리지 종단 간 처리")
    func localAPIAndMCPBridge() async throws {
        let dir = tempDir()
        let store = ConfigStore(directory: dir)
        let infoURL = dir.appendingPathComponent("local-api.json")
        let recorder = VersionRecorder()
        let service = DeckToolService(
            configStore: store,
            appsProvider: { [AppInfo(name: "Safari", bundleId: "com.apple.Safari")] },
            shortcutsProvider: { ["집중"] },
            onConfigSaved: { recorder.record($0) }
        )
        let handler = MCPServerHandler(service: service)
        let server = LocalAPIServer(handler: handler, infoFileURL: infoURL)
        try server.start()
        defer { server.stop() }

        var port: UInt16?
        for _ in 0..<100 {
            if let p = server.port { port = p; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let actualPort = try #require(port)
        let attrs = try FileManager.default.attributesOfItem(atPath: infoURL.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)

        // 인증 없는 요청은 401 거절
        var unauth = URLRequest(url: URL(string: "http://127.0.0.1:\(actualPort)/health")!)
        unauth.httpMethod = "GET"
        let (_, unauthResp) = try await URLSession.shared.data(for: unauth)
        #expect((unauthResp as? HTTPURLResponse)?.statusCode == 401)

        // 잘못된 토큰도 401 거절
        var badAuth = unauth
        badAuth.setValue("Bearer wrong-token", forHTTPHeaderField: "Authorization")
        let (_, badResp) = try await URLSession.shared.data(for: badAuth)
        #expect((badResp as? HTTPURLResponse)?.statusCode == 401)

        // MCP 브리지로 initialize, tools/list, tools/call 실행
        let initReq = Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#.utf8)
        let initResp = try #require(await MCPStdioBridge.handleLine(initReq, infoFileURL: infoURL, fallbackHandler: handler))
        let initObj = try JSONDecoder().decode([String: JSONValue].self, from: initResp)
        #expect(initObj["result"]?.objectValue?["serverInfo"]?.objectValue?["name"]?.stringValue == "zerodeck")

        let listReq = Data(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#.utf8)
        let listResp = try #require(await MCPStdioBridge.handleLine(listReq, infoFileURL: infoURL, fallbackHandler: handler))
        let listObj = try JSONDecoder().decode([String: JSONValue].self, from: listResp)
        #expect((listObj["result"]?.objectValue?["tools"]?.arrayValue?.count ?? 0) == MCPToolCatalog.definitions.count)

        let callReq = Data(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"zerodeck_add_button","arguments":{"title":"터미널 실행","pageNameOrId":"시스템","action":{"type":"shell","command":"echo ok"}}}}"#.utf8)
        let callResp = try #require(await MCPStdioBridge.handleLine(callReq, infoFileURL: infoURL, fallbackHandler: handler))
        let callObj = try JSONDecoder().decode([String: JSONValue].self, from: callResp)
        #expect(callObj["result"]?.objectValue?["isError"]?.boolValue == false)
        #expect(!recorder.all.isEmpty)

        // 서버 종료 후 local-api.json 삭제 및 오류 안내 확인
        server.stop()
        #expect(!FileManager.default.fileExists(atPath: infoURL.path))
        let offlineResp = try #require(await MCPStdioBridge.handleLine(callReq, infoFileURL: infoURL, fallbackHandler: handler))
        let offlineObj = try JSONDecoder().decode([String: JSONValue].self, from: offlineResp)
        #expect(offlineObj["result"]?.objectValue?["isError"]?.boolValue == true)
    }

    @Test("Claude Code 설정 파일 연결 및 해제(기존 항목 보존)")
    func claudeCodeLinker() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("claude.json")
        let initial = """
        {
          "numStartups": 42,
          "mcpServers": {
            "other": { "type": "stdio", "command": "echo" }
          }
        }
        """
        try Data(initial.utf8).write(to: url)

        #expect(ClaudeCodeLinker.status(configURL: url) == .notLinked)
        try ClaudeCodeLinker.link(executablePath: "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent", configURL: url)
        #expect(ClaudeCodeLinker.status(configURL: url) == .linked(command: "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent"))

        let data = try Data(contentsOf: url)
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(obj["numStartups"] as? Int == 42)
        let servers = try #require(obj["mcpServers"] as? [String: Any])
        #expect(servers["other"] != nil)
        #expect(servers["zerodeck"] != nil)

        try ClaudeCodeLinker.unlink(configURL: url)
        #expect(ClaudeCodeLinker.status(configURL: url) == .notLinked)
        let afterData = try Data(contentsOf: url)
        let afterServers = try #require((try JSONSerialization.jsonObject(with: afterData) as? [String: Any])?["mcpServers"] as? [String: Any])
        #expect(afterServers["other"] != nil)
    }
}
#endif
