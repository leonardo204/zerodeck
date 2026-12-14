import Foundation
import Network

public struct DiscoveredAgent: Equatable, Hashable, Sendable, Identifiable {
    public var name: String
    public var agentIdPrefix: String?
    /// 에이전트 ID 전체(1.0.17 이후 맥 에이전트만 알림)
    public var agentId: String?
    public var endpoint: NWEndpoint
    public var id: String { name }

    public init(name: String, agentIdPrefix: String?, agentId: String? = nil, endpoint: NWEndpoint) {
        self.name = name
        self.agentIdPrefix = agentIdPrefix
        self.agentId = agentId
        self.endpoint = endpoint
    }

    /// 저장된 맥(에이전트 ID, 이름)과 같은 맥을 고릅니다(AgentMatcher 순서).
    public static func pick(from agents: [DiscoveredAgent], agentId: String?, name: String?) -> DiscoveredAgent? {
        let candidates = agents.map {
            AgentMatcher.Candidate(name: $0.name, agentIdPrefix: $0.agentIdPrefix, agentId: $0.agentId)
        }
        guard let chosen = AgentMatcher.select(candidates, agentId: agentId, name: name) else { return nil }
        return agents.first { $0.name == chosen.name }
    }
}

/// Bonjour로 같은 네트워크의 맥 에이전트를 찾습니다.
public final class DeckBrowser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "zerodeck.browser")
    private var browser: NWBrowser?
    public var onChange: (@Sendable ([DiscoveredAgent]) -> Void)?
    public var onError: (@Sendable (String) -> Void)?

    public init() {}

    public func start() {
        let params = NWParameters()
        params.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: ZeroDeckProtocol.bonjourType, domain: nil),
                                using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let agents = results.compactMap { result -> DiscoveredAgent? in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                var txt = AgentTXT()
                if case let .bonjour(record) = result.metadata { txt = AgentTXT(dictionary: record.dictionary) }
                return DiscoveredAgent(name: name, agentIdPrefix: txt.agentIdPrefix, agentId: txt.agentId,
                                       endpoint: result.endpoint)
            }
            self?.onChange?(agents.sorted { $0.name < $1.name })
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.onError?("\(error)") }
            if case .waiting(let error) = state { self?.onError?("\(error)") }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }
}
