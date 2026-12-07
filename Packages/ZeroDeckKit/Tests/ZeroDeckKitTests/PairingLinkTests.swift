import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("QR 페어링 링크")
struct PairingLinkTests {
    let fp = Data((0..<32).map { UInt8($0 * 7 & 0xFF) })

    @Test("만들고 다시 읽으면 같은 값")
    func roundTrip() throws {
        let link = PairingLink(name: "이용섭의 MacBook Pro", hosts: ["192.168.0.12", "10.0.0.5"],
                               port: 52520, code: "482913", fingerprint: fp)
        let s = link.url.absoluteString
        #expect(s.hasPrefix("zerodeck://pair?"))
        #expect(!s.contains("+") && !s.contains("/="))
        let parsed = try PairingLink.parse(s)
        #expect(parsed == link)
        #expect(parsed.hosts == ["192.168.0.12", "10.0.0.5"])
        #expect(parsed.name == "이용섭의 MacBook Pro")
    }

    @Test("주소는 4개까지만 담음")
    func hostLimit() {
        let link = PairingLink(name: "Mac", hosts: ["1.1.1.1", "2.2.2.2", "3.3.3.3", "4.4.4.4", "5.5.5.5"],
                               port: 1, code: "000000", fingerprint: fp)
        #expect(link.hosts.count == 4)
    }

    @Test("형식이 틀린 링크 거절")
    func rejects() {
        let good = PairingLink(name: "Mac", hosts: ["192.168.0.2"], port: 52520, code: "123456", fingerprint: fp).url.absoluteString
        #expect(throws: PairingLink.ParseError.notPairingLink) { try PairingLink.parse("https://example.com") }
        #expect(throws: PairingLink.ParseError.notPairingLink) { try PairingLink.parse("zerodeck://open?v=1") }
        #expect(throws: PairingLink.ParseError.unsupportedVersion) { try PairingLink.parse(good.replacingOccurrences(of: "v=1", with: "v=2")) }
        #expect(throws: PairingLink.ParseError.invalid("번호")) { try PairingLink.parse(good.replacingOccurrences(of: "c=123456", with: "c=12345")) }
        #expect(throws: PairingLink.ParseError.invalid("번호")) { try PairingLink.parse(good.replacingOccurrences(of: "c=123456", with: "c=12345a")) }
        #expect(throws: PairingLink.ParseError.invalid("포트")) { try PairingLink.parse(good.replacingOccurrences(of: "p=52520", with: "p=0")) }
        #expect(throws: PairingLink.ParseError.invalid("주소")) { try PairingLink.parse(good.replacingOccurrences(of: "h=192.168.0.2", with: "h=a%20b")) }
        #expect(throws: PairingLink.ParseError.invalid("인증서 지문")) { try PairingLink.parse(good.replacingOccurrences(of: "f=", with: "f=AA")) }
    }

    @Test("이 맥의 IPv4 주소는 루프백 제외")
    func localAddresses() {
        let addrs = LocalAddresses.ipv4()
        #expect(!addrs.contains("127.0.0.1"))
        #expect(addrs.allSatisfy { $0.split(separator: ".").count == 4 })
    }
}
