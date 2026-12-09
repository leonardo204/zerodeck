import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("이용 패턴과 개인화")
struct UsageTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("앞에 있던 시간과 횟수로 점수, 7일마다 절반, 15분 넘는 시간은 자름")
    func scoring() {
        let tracker = UsageTracker(fileURL: nil)
        tracker.frontChanged(bundleId: "a", name: "A", at: t0)
        tracker.frontChanged(bundleId: "b", name: "B", at: t0.addingTimeInterval(600))      // A 10분
        tracker.frontChanged(bundleId: "a", name: "A", at: t0.addingTimeInterval(660))      // B 1분
        let p = tracker.payload(at: t0.addingTimeInterval(660))
        #expect(p.apps.first?.bundleId == "a")
        #expect(abs(p.appScore("a") - (1 + 5 + 1)) < 0.01)
        #expect(abs(p.appScore("b") - 1.5) < 0.01)
        let later = tracker.payload(at: t0.addingTimeInterval(660 + 7 * 86_400 + 3600))
        // 예전 점수 7은 7일이 지나 절반쯤(3.5)으로 줄고, 자리를 비운 시간은 15분(7.5점)까지만 더함
        #expect(later.appScore("a") > 10 && later.appScore("a") < 11.5)
        #expect(later.appScore("b") < 0.8)
    }

    @Test("에이전트 자신과 로그인 화면은 세지 않고, 버튼 누른 횟수를 셈")
    func excludedAndButtons() {
        let tracker = UsageTracker(fileURL: nil)
        tracker.frontChanged(bundleId: "com.apple.loginwindow", name: "로그인", at: t0)
        let id = UUID()
        tracker.buttonPressed(id, at: t0)
        tracker.buttonPressed(id, at: t0)
        let p = tracker.payload(at: t0)
        #expect(p.apps.isEmpty)
        #expect(p.buttons[id.uuidString] == 2)
    }

    @Test("파일에 보관하고 다시 읽음, 기록 지우기")
    func persistence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zd-usage-\(UUID().uuidString).json")
        let tracker = UsageTracker(fileURL: url)
        tracker.frontChanged(bundleId: "a", name: "A", at: t0)
        tracker.save()
        #expect(UsageTracker(fileURL: url).payload(at: t0).appScore("a") > 0)
        tracker.reset()
        #expect(UsageTracker(fileURL: url).payload(at: t0).apps.isEmpty)
    }

    func app(_ id: String) -> DeckItem { .button(DeckButton(title: id, action: .appOpen(bundleId: id))) }

    @Test("앱 버튼끼리만 자주 쓰는 순서로 바꾸고 다른 버튼과 빈칸은 제자리")
    func orderApps() {
        let other = DeckItem.button(DeckButton(title: "x", action: .media(.next)))
        let spacer = DeckItem.spacer(id: UUID())
        let items = [app("a"), other, app("b"), spacer, app("c")]
        let usage = UsagePayload(apps: [AppUsage(bundleId: "c", name: "C", score: 9, lastUsed: t0),
                                        AppUsage(bundleId: "a", name: "A", score: 3, lastUsed: t0)])
        let out = Personalizer.orderApps(items, usage: usage)
        #expect(out.map(\.id) == [items[4].id, other.id, items[0].id, spacer.id, items[2].id])
    }

    @Test("현재 앱 탭: 앱별 버튼 묶음, 없으면 기본 단축키, 끝에 자주 쓰는 앱(지금 앱 제외)")
    func currentItems() {
        let config = DefaultConfig.make()
        let usage = UsagePayload(apps: [AppUsage(bundleId: "com.google.Chrome", name: "Chrome", score: 9, lastUsed: t0),
                                        AppUsage(bundleId: "com.apple.Notes", name: "메모", score: 5, lastUsed: t0)])
        let chrome = Personalizer.currentItems(config: config, frontBundleId: "com.google.Chrome", usage: usage, personalize: true)
        #expect(chrome.contains { if case .button(let b) = $0 { b.title == "새 탭" } else { false } })
        #expect(!chrome.contains { Personalizer.appBundleId($0) == "com.google.Chrome" })
        let unknown = Personalizer.currentItems(config: config, frontBundleId: "com.example.x", usage: usage, personalize: true)
        #expect(unknown.prefix(Personalizer.genericAppButtons().count).map(\.id) == Personalizer.genericAppButtons().map(\.id))
        #expect(unknown.compactMap(Personalizer.appBundleId) == ["com.google.Chrome", "com.apple.Notes"])
        #expect(Personalizer.stableId("x") == Personalizer.stableId("x"))
    }
}

@Suite("빈칸 채우기")
struct FillTests {
    func app(_ id: String) -> DeckItem { .button(DeckButton(title: id, action: .appOpen(bundleId: id))) }

    @Test("빈칸과 남은 자리를 이용 점수 순으로 채우고, 부족하면 기본 앱으로 채움")
    func fill() {
        let usage = UsagePayload(apps: [AppUsage(bundleId: "x", name: "X", score: 5, lastUsed: Date()),
                                        AppUsage(bundleId: "a", name: "A", score: 3, lastUsed: Date())])
        let config = DefaultConfig.make()
        let candidates = Personalizer.fillCandidates(config: config, usage: usage)
        #expect(candidates.first?.bundleId == "x")
        let items = [app("a"), .spacer(id: UUID()), app("b")]
        let out = Personalizer.fill(items, to: 6, candidates: candidates)
        #expect(out.count == 6)
        #expect(!out.contains { $0.isSpacer })
        #expect(Personalizer.appBundleId(out[1]) == "x")         // 빈칸 자리에 점수 1위(이미 있는 a는 제외)
        #expect(Set(out.compactMap(Personalizer.appBundleId)).count == 6)   // 중복 없음
    }

    @Test("앱 바로가기가 절반 이상인 페이지만 채움")
    func appPage() {
        let other = DeckItem.button(DeckButton(title: "x", action: .media(.next)))
        #expect(Personalizer.isAppPage([app("a"), app("b"), other]))
        #expect(!Personalizer.isAppPage([app("a"), other, other]))
    }
}

@Suite("앱별 기본 버튼 묶음")
struct AppButtonCatalogTests {
    @Test("프로필이 없는 Naby는 기본 단축키 대신 Naby 묶음을 받음")
    func nabyUsesCatalog() {
        let config = DefaultConfig.make()
        let items = Personalizer.currentItems(config: config, frontBundleId: "dev.naby.app", usage: nil, personalize: false)
        let titles = items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
        #expect(titles.contains("새 탭"))
        #expect(titles.contains("1번 탭"))
        #expect(!titles.contains("새로 만들기"))
    }

    @Test("사용자 프로필 여부: 브라우저는 있음, Naby는 없음")
    func userProfileCheck() {
        let config = DefaultConfig.make()
        #expect(Personalizer.hasUserProfile(config: config, frontBundleId: "com.apple.Safari"))
        #expect(!Personalizer.hasUserProfile(config: config, frontBundleId: "dev.naby.app"))
        #expect(!Personalizer.hasUserProfile(config: config, frontBundleId: nil))
    }

    @Test("기본 묶음은 아이패드 최소 버튼 크기에서 작은 창 한 화면에 모두 들어감")
    func presetFitsOneScreen() {
        // 아이패드 mini 가로 화면에서 위쪽 막대와 고정 버튼 줄을 뺀 영역 정도
        var o = GridCalculator.Options(preferredSide: 120)
        o.preferredSide = o.minSide
        for id in AppButtonCatalog.bundleIds {
            let n = (AppButtonCatalog.buttons(for: id) ?? []).count + Personalizer.frequentAppCount
            let m = GridCalculator.compute(width: 1100, height: 460, layout: .auto, itemCount: n, options: o)
            #expect(m.screenCount(itemCount: n) == 1, "\(id) \(n)개")
        }
    }

    @Test("설정 프로필이 있으면 묶음보다 프로필이 먼저")
    func profileWins() {
        let config = DefaultConfig.make()
        let items = Personalizer.currentItems(config: config, frontBundleId: "com.apple.Safari", usage: nil, personalize: false)
        #expect(items.contains { if case .button(let b) = $0 { b.title == "주소창" } else { false } })
    }

    @Test("모든 묶음: 키 이름이 키코드 표에 있고, 제목과 ID가 겹치지 않으며 19개 이하, 창 제어 포함")
    func catalogIsValid() {
        for id in AppButtonCatalog.bundleIds {
            let items = AppButtonCatalog.buttons(for: id) ?? []
            #expect(!items.isEmpty && items.count <= 19, "\(id)")
            let titles = items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
            #expect(titles.contains("왼쪽 절반") && titles.contains("최소화"), "\(id)")
            #expect(Set(titles).count == titles.count, "\(id) 제목 중복")
            let sigs = items.compactMap(AppButtonCatalog.hotkeySignature)
            #expect(Set(sigs).count == sigs.count, "\(id) 단축키 중복")
            #expect(Set(items.map(\.id)).count == items.count, "\(id)")
            for item in items {
                guard case .button(let b) = item else { Issue.record("\(id): 버튼이 아님"); continue }
                if case .hotkey(let h) = b.action {
                    #expect(KeyCodes.code(for: h.key) != nil, "\(id) \(b.title): \(h.key)")
                }
            }
        }
        #expect(AppButtonCatalog.buttons(for: "com.example.x") == nil)
    }
}
