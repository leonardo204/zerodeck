import Foundation
import Network

/// Bonjour 서비스 → IP 주소와 포트, 주소 → wss:// URL
enum EndpointResolver {
    /// 서비스에 TCP로 잠깐 연결해 실제 상대 주소를 얻습니다. IPv4를 먼저 시도합니다.
    static func resolve(_ endpoint: NWEndpoint, queue: DispatchQueue, timeout: TimeInterval = 5,
                        completion: @escaping @Sendable (NWEndpoint?) -> Void) {
        attempt(endpoint, ipv4Only: true, queue: queue, timeout: timeout) { result in
            if let result { completion(result); return }
            attempt(endpoint, ipv4Only: false, queue: queue, timeout: timeout, completion: completion)
        }
    }

    private static func attempt(_ endpoint: NWEndpoint, ipv4Only: Bool, queue: DispatchQueue, timeout: TimeInterval,
                                completion: @escaping @Sendable (NWEndpoint?) -> Void) {
        let params = NWParameters.tcp
        params.includePeerToPeer = false
        if ipv4Only, let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let probe = NWConnection(to: endpoint, using: params)
        let done = OnceFlag()
        probe.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let remote = probe.currentPath?.remoteEndpoint
                probe.cancel()
                if done.set() { completion(remote) }
            case .failed, .waiting:
                probe.cancel()
                if done.set() { completion(nil) }
            default:
                break
            }
        }
        probe.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) {
            probe.cancel()
            if done.set() { completion(nil) }
        }
    }

    static func websocketURL(for endpoint: NWEndpoint) -> URL? {
        switch endpoint {
        case .url(let url):
            return url
        case .hostPort(let host, let port):
            let hostString: String
            switch host {
            case .name(let name, _):
                hostString = name
            case .ipv4(let address):
                hostString = "\(address)".components(separatedBy: "%").first ?? "\(address)"
            case .ipv6(let address):
                hostString = "[" + "\(address)".replacingOccurrences(of: "%", with: "%25") + "]"
            @unknown default:
                return nil
            }
            return URL(string: "wss://\(hostString):\(port.rawValue)/")
        default:
            return nil
        }
    }
}

final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    /// 처음 호출이면 true
    func set() -> Bool {
        lock.withLock {
            if fired { return false }
            fired = true
            return true
        }
    }
}
