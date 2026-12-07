import Foundation
import Network

public struct DiscoveredAgent: Equatable, Hashable, Sendable, Identifiable {
    public var name: String
    public var agentIdPrefix: String?
    public var endpoint: NWEndpoint
    public var id: String { name }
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
                var prefix: String?
                if case let .bonjour(txt) = result.metadata { prefix = txt["id"] }
                return DiscoveredAgent(name: name, agentIdPrefix: prefix, endpoint: result.endpoint)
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
