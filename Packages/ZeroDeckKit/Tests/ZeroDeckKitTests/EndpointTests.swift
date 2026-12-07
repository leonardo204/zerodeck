import Foundation
import Network
import Testing
@testable import ZeroDeckKit

@Suite("주소 변환")
struct EndpointTests {
    @Test("호스트와 포트를 wss 주소로")
    func urls() {
        #expect(EndpointResolver.websocketURL(for: .hostPort(host: "192.168.0.10", port: 52520))?.absoluteString
                == "wss://192.168.0.10:52520/")
        #expect(EndpointResolver.websocketURL(for: .hostPort(host: "mac.local", port: 1234))?.absoluteString
                == "wss://mac.local:1234/")
        let v6 = EndpointResolver.websocketURL(for: .hostPort(host: .ipv6(IPv6Address("fe80::1%lo0")!), port: 80))
        #expect(v6?.absoluteString.hasPrefix("wss://[fe80::1%25") == true)
        #expect(EndpointResolver.websocketURL(for: .service(name: "x", type: "_zerodeck._tcp", domain: "local", interface: nil)) == nil)
    }
}
