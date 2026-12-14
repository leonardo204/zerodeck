import Foundation
import Network
import Testing
@testable import ZeroDeckKit

@Suite("Bonjour 맥 다시 찾기")
struct AgentDiscoveryTests {
    let id = "3F2504E0-4F89-11D3-9A0C-0305E82C3301"

    @Test("TXT 레코드 값을 만들고 다시 읽음")
    func txtRoundTrip() {
        let txt = AgentTXT(agentId: id, name: "이용섭의 MacBook Pro")
        let d = txt.dictionary
        #expect(d["id"] == "3F2504E0")
        #expect(d["aid"] == id)
        #expect(d["name"] == "이용섭의 MacBook Pro")
        #expect(d["v"] == String(ZeroDeckProtocol.version))
        #expect(AgentTXT(dictionary: d) == txt)
        // NWTXTRecord를 거쳐도 같은 값
        #expect(AgentTXT(dictionary: NWTXTRecord(d).dictionary) == txt)
    }

    @Test("예전 맥 에이전트의 TXT(aid 없음)와 빈 값")
    func txtLegacy() {
        let legacy = AgentTXT(dictionary: ["v": "1", "id": "3F2504E0", "name": "Mac"])
        #expect(legacy.agentIdPrefix == "3F2504E0")
        #expect(legacy.agentId == nil)
        let empty = AgentTXT(dictionary: ["id": "", "aid": ""])
        #expect(empty.agentIdPrefix == nil && empty.agentId == nil)
        // aid만 있으면 앞 8자리를 채움
        #expect(AgentTXT(dictionary: ["aid": id]).agentIdPrefix == "3F2504E0")
    }

    @Test("에이전트 ID 전체, 앞 8자리, 이름 순으로 고름")
    func selectOrder() {
        typealias C = AgentMatcher.Candidate
        let other = C(name: "Mac", agentIdPrefix: "AAAAAAAA", agentId: "AAAAAAAA-0000")
        let full = C(name: "회의실 Mac", agentIdPrefix: "3F2504E0", agentId: id)
        let legacy = C(name: "Mac (2)", agentIdPrefix: "3F2504E0", agentId: nil)
        let noId = C(name: "Mac", agentIdPrefix: nil, agentId: nil)

        #expect(AgentMatcher.select([other, legacy, full], agentId: id, name: "Mac") == full)
        #expect(AgentMatcher.select([other, legacy], agentId: id, name: "Mac") == legacy)
        // ID가 다른 같은 이름의 맥은 고르지 않음
        #expect(AgentMatcher.select([other], agentId: id, name: "Mac") == nil)
        // ID를 알리지 않는 맥은 이름으로
        #expect(AgentMatcher.select([other, noId], agentId: id, name: "Mac") == noId)
        // ID를 모르면(예전 QR) 이름으로
        #expect(AgentMatcher.select([full, other], agentId: nil, name: "Mac") == other)
        #expect(AgentMatcher.select([full], agentId: nil, name: nil) == nil)
        #expect(AgentMatcher.select([], agentId: id, name: "Mac") == nil)
    }

    @Test("앞 8자리가 같은 맥이 여럿이면 이름이 같은 맥")
    func selectPrefixTie() {
        typealias C = AgentMatcher.Candidate
        let a = C(name: "A", agentIdPrefix: "3F2504E0", agentId: nil)
        let b = C(name: "B", agentIdPrefix: "3F2504E0", agentId: nil)
        #expect(AgentMatcher.select([a, b], agentId: id, name: "B") == b)
        #expect(AgentMatcher.select([a, b], agentId: id, name: "C") == a)
    }

    @Test("찾은 맥 목록에서 고름")
    func pickDiscovered() {
        func agent(_ name: String, _ prefix: String?, _ aid: String?) -> DiscoveredAgent {
            DiscoveredAgent(name: name, agentIdPrefix: prefix, agentId: aid,
                            endpoint: .service(name: name, type: ZeroDeckProtocol.bonjourType, domain: "local.", interface: nil))
        }
        let list = [agent("Mac", "AAAAAAAA", nil), agent("회의실 Mac", "3F2504E0", id)]
        #expect(DiscoveredAgent.pick(from: list, agentId: id, name: "Mac")?.name == "회의실 Mac")
        #expect(DiscoveredAgent.pick(from: list, agentId: nil, name: "Mac")?.name == "Mac")
    }
}
