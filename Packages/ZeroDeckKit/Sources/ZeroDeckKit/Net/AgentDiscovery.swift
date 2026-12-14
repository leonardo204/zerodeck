import Foundation

/// 맥 에이전트가 Bonjour TXT 레코드에 담는 값(설계서 3절, 재연결은 docs/19-reconnect.md).
///
/// - `v`: 프로토콜 버전
/// - `id`: 에이전트 ID 앞 8자리(1.0.0부터)
/// - `aid`: 에이전트 ID 전체(1.0.17부터). 예전 아이패드는 모르는 키를 읽지 않으므로 그대로 동작합니다.
/// - `name`: 맥 이름
public struct AgentTXT: Equatable, Sendable {
    public static let prefixLength = 8

    public var version: Int?
    public var agentIdPrefix: String?
    public var agentId: String?
    public var name: String?

    public init(version: Int? = nil, agentIdPrefix: String? = nil, agentId: String? = nil, name: String? = nil) {
        self.version = version
        self.agentIdPrefix = agentIdPrefix
        self.agentId = agentId
        self.name = name
    }

    /// 맥 에이전트가 알릴 값
    public init(agentId: String, name: String, version: Int = ZeroDeckProtocol.version) {
        self.init(version: version, agentIdPrefix: Self.prefix(of: agentId), agentId: agentId, name: name)
    }

    public static func prefix(of agentId: String) -> String {
        String(agentId.prefix(prefixLength))
    }

    /// NWTXTRecord에 넣을 사전
    public var dictionary: [String: String] {
        var d: [String: String] = [:]
        if let version { d["v"] = String(version) }
        if let agentIdPrefix { d["id"] = agentIdPrefix }
        if let agentId { d["aid"] = agentId }
        if let name { d["name"] = name }
        return d
    }

    /// NWTXTRecord.dictionary에서 읽습니다. 빈 값은 없는 것으로 봅니다.
    public init(dictionary d: [String: String]) {
        func value(_ key: String) -> String? { d[key].flatMap { $0.isEmpty ? nil : $0 } }
        self.init(version: value("v").flatMap(Int.init), agentIdPrefix: value("id"), agentId: value("aid"),
                  name: value("name"))
        if agentIdPrefix == nil, let agentId { agentIdPrefix = Self.prefix(of: agentId) }
    }
}

/// Bonjour로 찾은 맥 가운데 저장된(또는 QR에 담긴) 맥을 고릅니다.
public enum AgentMatcher {
    public struct Candidate: Equatable, Sendable {
        public var name: String
        public var agentIdPrefix: String?
        public var agentId: String?

        public init(name: String, agentIdPrefix: String?, agentId: String?) {
            self.name = name
            self.agentIdPrefix = agentIdPrefix
            self.agentId = agentId
        }
    }

    /// 고르는 순서
    /// 1. 에이전트 ID 전체가 같은 맥
    /// 2. 에이전트 ID 앞 8자리가 같은 맥(같은 앞자리가 여럿이면 이름도 같은 맥)
    /// 3. ID를 알리지 않는 맥 가운데 이름이 같은 맥(ID를 알리면서 ID가 다른 맥은 고르지 않음)
    ///
    /// 고른 맥이 진짜인지는 연결할 때 인증서 지문으로 다시 확인합니다.
    public static func select(_ candidates: [Candidate], agentId: String?, name: String?) -> Candidate? {
        let agentId = agentId.flatMap { $0.isEmpty ? nil : $0 }
        let name = name.flatMap { $0.isEmpty ? nil : $0 }
        if let agentId {
            if let exact = candidates.first(where: { $0.agentId == agentId }) { return exact }
            let prefix = AgentTXT.prefix(of: agentId)
            let byPrefix = candidates.filter { $0.agentId == nil && $0.agentIdPrefix == prefix }
            if let named = byPrefix.first(where: { $0.name == name }) { return named }
            if let first = byPrefix.first { return first }
        }
        guard let name else { return nil }
        return candidates.first { c in
            guard c.name == name else { return false }
            // 저장된 ID와 다른 ID를 알리는 맥은 이름이 같아도 다른 맥입니다.
            if agentId != nil, c.agentId != nil || c.agentIdPrefix != nil { return false }
            return true
        }
    }
}
