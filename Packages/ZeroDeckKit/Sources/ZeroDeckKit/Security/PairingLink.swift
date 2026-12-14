import Foundation

/// 맥 메뉴 막대 창의 페어링 QR 코드에 담는 연결 정보(설계서 3절 QR 페어링).
///
/// 형식: `zerodeck://pair?v=1&n=<맥 이름>&h=<IPv4,IPv4>&p=<포트>&c=<6자리 번호>&f=<인증서 지문>&i=<에이전트 ID>`
/// - `i`는 1.0.17부터 담습니다(필요할 때만). QR의 주소로 닿지 않으면 아이패드가 Bonjour에서 이 ID의 맥을 찾습니다.
///   예전 아이패드는 모르는 항목을 읽지 않으므로 그대로 페어링합니다.
/// - 인증서 지문은 SHA-256 32바이트를 base64url(패딩 없음)로 적어 QR 밀도를 낮춥니다.
/// - 아이패드는 TLS 연결 때 받은 인증서 지문이 `f`와 같을 때만 번호로 페어링합니다.
///   그래서 QR로 연결하면 인증서 확인 값 4자리를 눈으로 대조하는 단계가 필요 없습니다.
public struct PairingLink: Equatable, Sendable {
    public static let scheme = "zerodeck"
    public static let host = "pair"
    public static let version = 1
    /// QR이 지나치게 촘촘해지지 않도록 주소는 4개까지만 담습니다.
    public static let maxHosts = 4

    public var name: String
    public var hosts: [String]
    public var port: UInt16
    public var code: String
    public var fingerprint: Data
    /// 맥 에이전트 ID(예전 QR에는 없음)
    public var agentId: String?

    public init(name: String, hosts: [String], port: UInt16, code: String, fingerprint: Data, agentId: String? = nil) {
        self.name = name
        self.hosts = Array(hosts.prefix(Self.maxHosts))
        self.port = port
        self.code = code
        self.fingerprint = fingerprint
        self.agentId = agentId.flatMap { Self.isValidAgentId($0) ? $0 : nil }
    }

    public var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        c.host = Self.host
        c.queryItems = [
            URLQueryItem(name: "v", value: String(Self.version)),
            URLQueryItem(name: "n", value: name),
            URLQueryItem(name: "h", value: hosts.joined(separator: ",")),
            URLQueryItem(name: "p", value: String(port)),
            URLQueryItem(name: "c", value: code),
            URLQueryItem(name: "f", value: Self.base64url(fingerprint)),
        ]
        if let agentId { c.queryItems?.append(URLQueryItem(name: "i", value: agentId)) }
        return c.url!
    }

    public enum ParseError: Error, Equatable, Sendable {
        case notPairingLink
        case unsupportedVersion
        case invalid(String)
    }

    /// QR 문자열이나 열린 URL을 해석합니다. 형식이 맞지 않으면 오류를 돌려줍니다.
    public static func parse(_ string: String) throws(ParseError) -> PairingLink {
        guard let comps = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              comps.scheme?.lowercased() == scheme, comps.host?.lowercased() == host else {
            throw .notPairingLink
        }
        var q: [String: String] = [:]
        for item in comps.queryItems ?? [] { if let v = item.value { q[item.name] = v } }
        guard let v = q["v"].flatMap(Int.init), v == version else { throw .unsupportedVersion }
        guard let name = q["n"], !name.isEmpty, name.count <= 128 else { throw .invalid("맥 이름") }
        let hosts = (q["h"] ?? "").split(separator: ",").map(String.init).filter(isValidHost)
        guard !hosts.isEmpty else { throw .invalid("주소") }
        guard let port = q["p"].flatMap(UInt16.init), port > 0 else { throw .invalid("포트") }
        guard let code = q["c"], code.count == 6, code.allSatisfy(\.isASCII), code.allSatisfy(\.isNumber) else {
            throw .invalid("번호")
        }
        guard let f = q["f"], let fp = data(base64url: f), fp.count == 32 else { throw .invalid("인증서 지문") }
        // 에이전트 ID는 보조 정보라 형식이 틀리면 없는 것으로 봅니다.
        return PairingLink(name: name, hosts: hosts, port: port, code: code, fingerprint: fp, agentId: q["i"])
    }

    /// IPv4 점 표기나 영문·숫자·점·하이픈으로 된 호스트 이름만 받습니다.
    static func isValidHost(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 253 else { return false }
        return s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "." || $0 == "-" }
    }

    /// 영문, 숫자, 하이픈으로 된 64자 이하(UUID 형식 포함)
    static func isValidAgentId(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-") }
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func data(base64url s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }
}

/// 이 기기의 IPv4 주소(루프백, 링크 로컬 제외). 유선, 와이파이 순으로 정렬합니다.
public enum LocalAddresses {
    public static func ipv4() -> [String] {
        var result: [(name: String, addr: String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0,
                  let sa = ptr.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ptr.pointee.ifa_name)
            // 가상 인터페이스(VPN 터널, 브리지, 가상 머신)는 아이패드가 닿지 않으므로 제외합니다.
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let addr = String(cString: host)
            if addr.hasPrefix("169.254.") { continue }
            result.append((name, addr))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.addr)
    }
}
