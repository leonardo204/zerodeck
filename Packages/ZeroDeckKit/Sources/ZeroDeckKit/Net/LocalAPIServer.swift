#if os(macOS)
import Foundation
import Network

public struct LocalAPIInfo: Codable, Equatable, Sendable {
    public var port: UInt16
    public var token: String
    public var pid: Int32

    public init(port: UInt16, token: String, pid: Int32 = ProcessInfo.processInfo.processIdentifier) {
        self.port = port
        self.token = token
        self.pid = pid
    }
}

/// Claude Code(--mcp 브리지)가 실행 중인 맥 에이전트와 통신하는 루프백(127.0.0.1) 전용 HTTP API 서버
public final class LocalAPIServer: @unchecked Sendable {
    public static var defaultInfoURL: URL {
        ConfigStore.defaultDirectory.appendingPathComponent("local-api.json")
    }

    private static let maxBodyBytes = 1024 * 1024
    private static let maxHeaderBytes = 16 * 1024

    public let infoFileURL: URL?
    public let token: String
    private let handler: MCPServerHandler
    private let queue = DispatchQueue(label: "zerodeck.localapi")
    private var listener: NWListener?
    private var boundPort: UInt16 = 0
    /// Claude Code 권한 요청 훅(POST /hook/permission-request). start() 전에 설정합니다. 없으면 늘 "결정 없음"을 돌려줍니다.
    /// 두 번째 인자는 연결 구분 값으로, 훅 프로세스가 먼저 끊기면 hookDisconnected에 같은 값이 옵니다.
    public var hookHandler: (@Sendable (Data, String) async -> HookDecision)?
    public var hookDisconnected: (@Sendable (String) -> Void)?

    public init(handler: MCPServerHandler,
                infoFileURL: URL? = LocalAPIServer.defaultInfoURL,
                token: String = Pairing.randomBase64()) {
        self.handler = handler
        self.infoFileURL = infoFileURL
        self.token = token
    }

    public var port: UInt16? {
        queue.sync { boundPort == 0 ? nil : boundPort }
    }

    public func start(port: UInt16 = 0) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.includePeerToPeer = false
        let nwPort: NWEndpoint.Port = port == 0 ? .any : (NWEndpoint.Port(rawValue: port) ?? .any)
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        let listener = try NWListener(using: params)
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .ready = state, let actualPort = listener.port?.rawValue, actualPort != 0 {
                self.boundPort = actualPort
                self.writeInfoFile(port: actualPort)
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            boundPort = 0
        }
        if let infoFileURL {
            try? FileManager.default.removeItem(at: infoFileURL)
        }
    }

    private func writeInfoFile(port: UInt16) {
        guard let infoFileURL else { return }
        do {
            let dir = infoFileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(LocalAPIInfo(port: port, token: token))
            try data.write(to: infoFileURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: infoFileURL.path)
        } catch {
            NSLog("zerodeck: 로컬 API 정보 저장 실패: \(error)")
        }
    }

    private func accept(_ connection: NWConnection) {
        guard Self.isLoopbackEndpoint(connection.endpoint) else {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let addr):
            return addr == .loopback
        case .ipv6(let addr):
            if addr == .loopback { return true }
            let raw = "\(addr)".split(separator: "%").first.map(String.init) ?? ""
            return raw == "::1" || raw == "::ffff:127.0.0.1"
        case .name(let name, _):
            return name == "127.0.0.1" || name == "localhost" || name == "::1"
        @unknown default:
            return false
        }
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            if error != nil { connection.cancel(); return }
            var acc = buffer
            if let data { acc.append(data) }

            switch Self.parseHTTPRequest(acc) {
            case .incomplete:
                if isComplete || acc.count > Self.maxHeaderBytes + Self.maxBodyBytes {
                    self.sendHTTP(on: connection, status: 400, body: Data("Bad Request".utf8))
                } else {
                    self.receiveRequest(on: connection, buffer: acc)
                }
            case .tooLarge:
                self.sendHTTP(on: connection, status: 413, body: Data("Payload Too Large".utf8))
            case .invalid:
                self.sendHTTP(on: connection, status: 400, body: Data("Bad Request".utf8))
            case .complete(let request):
                self.handleHTTP(request, on: connection)
            }
        }
    }

    private func handleHTTP(_ request: HTTPRequest, on connection: NWConnection) {
        guard let auth = request.header("authorization"),
              auth.lowercased().hasPrefix("bearer ") else {
            sendHTTP(on: connection, status: 401, body: Data("Unauthorized".utf8))
            return
        }
        let provided = String(auth.dropFirst("bearer ".count)).trimmingCharacters(in: .whitespaces)
        guard Self.constantTimeEquals(provided, token) else {
            sendHTTP(on: connection, status: 401, body: Data("Unauthorized".utf8))
            return
        }

        switch (request.method, request.path) {
        case ("GET", "/health"):
            let body = Data("{\"ok\":true}".utf8)
            sendHTTP(on: connection, status: 200, contentType: "application/json", body: body)
        case ("POST", "/mcp"):
            let handler = handler
            Task {
                if let responseData = await handler.handle(request.body) {
                    self.queue.async {
                        self.sendHTTP(on: connection, status: 200, contentType: "application/json", body: responseData)
                    }
                } else {
                    self.queue.async {
                        self.sendHTTP(on: connection, status: 204, body: Data())
                    }
                }
            }
        case ("POST", PermissionHookClient.path):
            let connectionId = UUID().uuidString
            let handler = hookHandler
            let disconnected = hookDisconnected
            // 훅 프로세스가 결정 전에 끝나면(사용자가 터미널에서 취소 등) 연결이 닫힙니다.
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, isComplete, error in
                if isComplete || error != nil { disconnected?(connectionId) }
            }
            Task {
                let decision = await handler?(request.body, connectionId) ?? .none
                let body = (try? JSONEncoder().encode(HookDecisionResponse(decision: decision))) ?? Data()
                self.queue.async {
                    self.sendHTTP(on: connection, status: 200, contentType: "application/json", body: body)
                }
            }
        default:
            sendHTTP(on: connection, status: 404, body: Data("Not Found".utf8))
        }
    }

    private func sendHTTP(on connection: NWConnection, status: Int, contentType: String = "text/plain; charset=utf-8", body: Data) {
        let reason: String = switch status {
        case 200: "OK"
        case 204: "No Content"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 404: "Not Found"
        case 413: "Payload Too Large"
        default: "Error"
        }
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for (x, y) in zip(ab, bb) { diff |= x ^ y }
        return diff == 0
    }

    // MARK: - HTTP/1.1 파서

    struct HTTPRequest {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data

        func header(_ name: String) -> String? {
            headers[name.lowercased()]
        }
    }

    enum ParseOutcome {
        case incomplete
        case invalid
        case tooLarge
        case complete(HTTPRequest)
    }

    static func parseHTTPRequest(_ data: Data) -> ParseOutcome {
        let separator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        guard let range = data.range(of: separator) else {
            return data.count > maxHeaderBytes ? .tooLarge : .incomplete
        }
        guard range.lowerBound <= maxHeaderBytes else { return .tooLarge }
        let headerString = String(decoding: data[..<range.lowerBound], as: UTF8.self)
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .invalid }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return .invalid }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1]).split(separator: "?").first.map(String.init) ?? String(parts[1])
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = val
        }
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        guard contentLength >= 0, contentLength <= maxBodyBytes else { return .tooLarge }
        let bodyStart = range.upperBound
        guard data.count >= bodyStart + contentLength else { return .incomplete }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        return .complete(HTTPRequest(method: method, path: path, headers: headers, body: body))
    }
}

/// Claude Code가 stdio로 실행하는 MCP 브리지(--mcp 모드).
/// 초기화·목록 조회는 바로 응답하고, 도구 실행(tools/call)은 실행 중인 맥 에이전트의 루프백 HTTP API로 전달합니다.
public enum MCPStdioBridge {
    public static func run(infoFileURL: URL = LocalAPIServer.defaultInfoURL) async {
        let localCatalogHandler = MCPServerHandler(service: DeckToolService(configStore: ConfigStore(directory: FileManager.default.temporaryDirectory)))
        let stdout = FileHandle.standardOutput

        while let lineString = readLine(strippingNewline: true) {
            let line = Data(lineString.utf8)
            if line.isEmpty { continue }
            guard let responseData = await handleLine(line, infoFileURL: infoFileURL, fallbackHandler: localCatalogHandler) else {
                continue
            }
            var out = responseData
            out.append(0x0A)
            stdout.write(out)
            fflush(Foundation.stdout)
        }
    }

    static func handleLine(_ line: Data, infoFileURL: URL, fallbackHandler: MCPServerHandler) async -> Data? {
        guard let obj = try? JSONDecoder().decode([String: JSONValue].self, from: line),
              let method = obj["method"]?.stringValue else {
            return await fallbackHandler.handle(line)
        }
        // initialize, ping, tools/list, notifications/* 는 에이전트 실행 여부와 무관하게 바로 응답합니다.
        if method != "tools/call" {
            return await fallbackHandler.handle(line)
        }
        // 도구 안내는 에이전트 없이도 답합니다.
        if obj["params"]?.objectValue?["name"]?.stringValue == "zerodeck_help" {
            return await fallbackHandler.handle(line)
        }
        guard let id = obj["id"] else { return nil }
        guard let infoData = try? Data(contentsOf: infoFileURL),
              let info = try? JSONDecoder().decode(LocalAPIInfo.self, from: infoData),
              let url = URL(string: "http://127.0.0.1:\(info.port)/mcp") else {
            return errorToolResponse(id: id, message: "zerodeck Agent가 실행 중이지 않거나 로컬 API 연동이 꺼져 있습니다. 메뉴 막대에서 zerodeck Agent를 실행하고 'Claude Code 연동 허용'을 켜 주세요.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(info.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = line
        // 셸 동작(최대 120초)이나 단축어 실행을 기다릴 수 있게 넉넉히 둡니다.
        request.timeoutInterval = 150

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return errorToolResponse(id: id, message: "zerodeck Agent 응답을 읽지 못했습니다.")
            }
            if http.statusCode == 401 {
                return errorToolResponse(id: id, message: "zerodeck Agent 로컬 API 인증에 실패했습니다. 에이전트를 다시 시작해 주세요.")
            }
            guard (200..<300).contains(http.statusCode), !data.isEmpty else {
                return errorToolResponse(id: id, message: "zerodeck Agent 요청 실패(HTTP \(http.statusCode)).")
            }
            return data
        } catch {
            return errorToolResponse(id: id, message: "zerodeck Agent에 연결하지 못했습니다(\(error.localizedDescription)). 메뉴 막대에서 zerodeck Agent가 실행 중인지 확인해 주세요.")
        }
    }

    private static func errorToolResponse(id: JSONValue, message: String) -> Data? {
        try? JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": .object([
                "content": .array([.object(["type": .string("text"), "text": .string(message)])]),
                "isError": .bool(true)
            ])
        ]).encodeData()
    }
}
#endif
