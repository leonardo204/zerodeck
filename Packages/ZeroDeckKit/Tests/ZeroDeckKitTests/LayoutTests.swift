import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("격자 계산")
struct LayoutTests {
    /// 기기별 전체 화면 크기(pt): 이름, 너비, 높이
    static let screens: [(String, Double, Double)] = [
        ("iPad mini 세로", 744, 1133), ("iPad mini 가로", 1133, 744),
        ("iPad 11인치 세로", 820, 1180), ("iPad 11인치 가로", 1180, 820),
        ("iPad Pro 13인치 세로", 1032, 1376), ("iPad Pro 13인치 가로", 1376, 1032),
        ("분할 화면 1/2", 683, 1024), ("분할 화면 1/3", 375, 1024)
    ]

    @Test("자동 배치: 격자가 영역 안에 들어가고 범위를 지킴", arguments: 0..<8)
    func autoFits(index: Int) {
        let (_, w, h) = Self.screens[index]
        let m = GridCalculator.compute(width: w, height: h, layout: .auto)
        #expect((3...10).contains(m.columns))
        #expect((2...8).contains(m.rows))
        #expect(m.contentWidth <= w + 0.5)
        #expect(m.contentHeight <= h + 0.5)
        #expect(m.side <= 160)
    }

    @Test("큰 화면일수록 열이 많거나 같음")
    func largerScreensHaveMoreColumns() {
        let mini = GridCalculator.compute(width: 744, height: 1133, layout: .auto)
        let pro = GridCalculator.compute(width: 1032, height: 1376, layout: .auto)
        #expect(pro.columns >= mini.columns)
        #expect(pro.rows >= mini.rows)
    }

    @Test("회전하면 열과 행이 바뀜")
    func rotation() {
        let portrait = GridCalculator.compute(width: 820, height: 1180, layout: .auto)
        let landscape = GridCalculator.compute(width: 1180, height: 820, layout: .auto)
        #expect(landscape.columns > portrait.columns)
        #expect(landscape.rows < portrait.rows)
    }

    @Test("고정 격자가 너무 작으면 자동 배치로 대체")
    func fixedFallback() {
        let ok = GridCalculator.compute(width: 1032, height: 1376, layout: .fixed(columns: 5, rows: 4))
        #expect(!ok.fellBackToAuto)
        #expect(ok.columns == 5 && ok.rows == 4)
        let tooSmall = GridCalculator.compute(width: 375, height: 600, layout: .fixed(columns: 8, rows: 8))
        #expect(tooSmall.fellBackToAuto)
    }

    @Test("항목 수가 칸 수를 넘으면 하위 화면이 늘어남")
    func screenCount() {
        let m = GridMetrics(columns: 4, rows: 3, side: 100, gap: 12, fellBackToAuto: false)
        #expect(m.screenCount(itemCount: 0) == 1)
        #expect(m.screenCount(itemCount: 12) == 1)
        #expect(m.screenCount(itemCount: 13) == 2)
    }
}

@Suite("편집 빈칸 규칙")
struct EditingTests {
    func button(_ t: String) -> DeckItem { .button(DeckButton(title: t, action: .media(.next))) }

    @Test("뒤쪽 가상 칸에 넣으면 앞 빈 칸만 spacer로 저장")
    func placeIntoVirtualSlot() {
        let items = [button("a"), button("b")]
        let slots = DeckEditing.slots(items: items, slotsPerScreen: 6)
        #expect(slots.count == 6)
        #expect(slots.compactMap { $0 }.count == 2)
        let result = DeckEditing.place(button("c"), atSlot: 4, in: items)
        #expect(result.count == 5)
        #expect(result[2].isSpacer && result[3].isSpacer)
        #expect(!result[4].isSpacer)
    }

    @Test("spacer 칸에 넣으면 교체")
    func placeIntoSpacer() {
        let items = [button("a"), .newSpacer(), button("b")]
        let result = DeckEditing.place(button("c"), atSlot: 1, in: items)
        #expect(result.count == 3)
        #expect(!result.contains { $0.isSpacer })
    }

    @Test("삭제하면 자리는 spacer로 남고 끝 spacer는 정리")
    func removeKeepsPositions() {
        let items = [button("a"), button("b"), button("c")]
        let removedMiddle = DeckEditing.remove(at: 1, in: items)
        #expect(removedMiddle.count == 3 && removedMiddle[1].isSpacer)
        let removedLast = DeckEditing.remove(at: 2, in: removedMiddle)
        #expect(removedLast.count == 1)
    }

    @Test("순서 변경")
    func move() {
        let a = button("a"), b = button("b"), c = button("c")
        let result = DeckEditing.move(from: 0, to: 2, in: [a, b, c])
        #expect(result.map(\.id) == [b.id, c.id, a.id])
    }
}

@Suite("기본 설정")
struct DefaultConfigTests {
    @Test("기본 설정이 검증을 통과하고 JSON 왕복")
    func defaultConfigValid() throws {
        let config = DefaultConfig.make()
        try config.validate()
        #expect(config.profiles.first?.pages.count == 4)
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: data)
        #expect(decoded == config)
    }

    @Test("폴더 안의 폴더는 거절")
    func nestedFolderRejected() {
        let inner = Folder(title: "안", items: [])
        let outer = Folder(title: "밖", items: [.folder(inner)])
        let profile = Profile(name: "p", pages: [Page(name: "x", items: [.folder(outer)])])
        let config = DeckConfig(profiles: [profile], defaultProfileId: profile.id)
        #expect(throws: ConfigValidationError.nestedFolder(inner.id)) { try config.validate() }
    }

    @Test("앞에 있는 앱에 맞는 프로필 선택")
    func profileForFrontApp() {
        var config = DefaultConfig.make()
        let fcp = Profile(name: "Final Cut", bundleIds: ["com.apple.FinalCut"], pages: [])
        config.profiles.append(fcp)
        #expect(config.profile(forFrontApp: "com.apple.FinalCut")?.id == fcp.id)
        #expect(config.profile(forFrontApp: "com.apple.TextEdit")?.id == config.defaultProfileId)
        config.autoSwitch = false
        #expect(config.profile(forFrontApp: "com.apple.FinalCut")?.id == config.defaultProfileId)
    }

    @Test("이미지 해시 수집")
    func referencedHashes() {
        let b = DeckButton(title: "img", icon: .image(sha256: "abc"), action: .media(.next))
        let profile = Profile(name: "p", pages: [Page(name: "x", items: [.button(b)])])
        let config = DeckConfig(profiles: [profile], defaultProfileId: profile.id)
        #expect(config.referencedImageHashes == ["abc"])
    }

    @Test("팔레트 글자색")
    func palette() {
        #expect(Palette.colors.count == 12)
        #expect(Palette.prefersDarkText(on: 0xE0A82E))
        #expect(!Palette.prefersDarkText(on: 0x27306B))
    }
}
