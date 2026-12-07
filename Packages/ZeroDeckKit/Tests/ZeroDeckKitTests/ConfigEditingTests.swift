import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("설정 편집")
struct ConfigEditingTests {
    func setup() -> (DeckConfig, ItemContainer, Folder) {
        var config = DefaultConfig.make()
        let profile = config.profiles[0]
        let system = profile.pages.first { $0.name == "시스템" }!
        var folder: Folder!
        for item in system.items { if case .folder(let f) = item { folder = f } }
        _ = config
        return (config, ItemContainer(profileId: profile.id, pageId: system.id), folder)
    }

    func button(_ t: String) -> DeckItem { .button(DeckButton(title: t, action: .media(.next))) }

    @Test("페이지와 폴더 안 항목 읽기, 쓰기")
    func readWrite() throws {
        var (config, page, folder) = setup()
        let inFolder = ItemContainer(profileId: page.profileId, pageId: page.pageId, folderId: folder.id)
        #expect(config.items(in: inFolder)?.count == 7)
        config.place(button("새 버튼"), atSlot: 9, in: inFolder)
        let after = try #require(config.items(in: inFolder))
        #expect(after.count == 10)
        #expect(after[7].isSpacer && after[8].isSpacer)
        try config.validate()
    }

    @Test("폴더 안에 폴더는 넣지 않음")
    func noNestedFolder() {
        var (config, page, folder) = setup()
        let inFolder = ItemContainer(profileId: page.profileId, pageId: page.pageId, folderId: folder.id)
        let placed = config.place(.folder(Folder(title: "x", items: [])), atSlot: 0, in: inFolder)
        #expect(!placed)
        #expect(config.items(in: inFolder)?.count == 7)
    }

    @Test("이동, 교체, 삭제")
    func moveReplaceRemove() throws {
        var (config, page, _) = setup()
        let items = try #require(config.items(in: page))
        let first = items[0].id
        config.moveItem(id: first, toSlot: 2, in: page)
        #expect(config.items(in: page)?[2].id == first)

        guard case .button(var b) = config.items(in: page)![2] else { Issue.record("버튼 아님"); return }
        b.title = "바뀐 이름"
        config.replaceItem(.button(b), in: page)
        if case .button(let changed) = config.items(in: page)![2] { #expect(changed.title == "바뀐 이름") }

        config.removeItem(id: first, in: page)
        #expect(config.items(in: page)?[2].isSpacer == true)
    }

    @Test("폴더 설정을 바꿔도 안의 항목 유지")
    func replaceFolderKeepsChildren() throws {
        var (config, page, folder) = setup()
        var renamed = folder
        renamed.title = "창"
        renamed.items = []
        config.replaceItem(.folder(renamed), in: page)
        let found = config.items(in: page)!.compactMap { item -> Folder? in
            if case .folder(let f) = item { return f } else { return nil }
        }.first
        #expect(found?.title == "창")
        #expect(found?.items.count == 7)
    }

    @Test("페이지 추가, 순서 변경, 삭제(마지막 페이지는 유지)")
    func pages() {
        var config = DefaultConfig.make()
        let pid = config.profiles[0].id
        let newId = config.addPage(to: pid, name: "편집")
        #expect(config.profiles[0].pages.count == 7)
        config.movePages(in: pid, from: IndexSet(integer: 6), to: 0)
        #expect(config.profiles[0].pages.first?.id == newId)
        for page in config.profiles[0].pages { config.removePage(page.id, from: pid) }
        #expect(config.profiles[0].pages.count == 1)
    }

    @Test("프로필 추가, 앱 연결은 한 프로필에만, 기본 프로필은 삭제 안 됨")
    func profiles() {
        var config = DefaultConfig.make()
        let a = config.addProfile(name: "편집 앱")
        let b = config.addProfile(name: "영상")
        config.updateProfile(a) { $0.bundleIds = ["com.apple.FinalCut"] }
        config.updateProfile(b) { $0.bundleIds = ["com.apple.FinalCut", "com.apple.iMovieApp"] }
        #expect(config.profiles.first { $0.id == a }?.bundleIds.isEmpty == true)
        #expect(config.profile(forFrontApp: "com.apple.FinalCut")?.id == b)
        let before = config.profiles.count
        config.removeProfile(config.defaultProfileId)
        #expect(config.profiles.count == before)
        config.removeProfile(a)
        #expect(config.profiles.count == before - 1)
    }
}

@Suite("실행 큐 경합")
struct ExecutorRaceTests {
    @Test("같은 기기 요청이 동시에 들어와도 겹쳐 실행되지 않음")
    func noOverlap() async {
        let probe = OverlapProbe()
        let executor = ActionExecutor(performer: probe)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask { _ = await executor.run(.media(.next), deviceId: "same") }
            }
        }
        #expect(probe.maxConcurrent == 1)
        #expect(probe.count == 20)
    }
}

final class OverlapProbe: ActionPerforming, @unchecked Sendable {
    private let lock = NSLock()
    private var current = 0
    private(set) var maxConcurrent = 0
    private(set) var count = 0
    func perform(_ action: Action) async throws(ActionFailure) {
        lock.withLock { current += 1; maxConcurrent = max(maxConcurrent, current); count += 1 }
        try? await Task.sleep(for: .milliseconds(5))
        lock.withLock { current -= 1 }
    }
}

@Suite("맥 앱 가져오기와 미디어 페이지 정리")
struct AppImportTests {
    @Test("페어링 때 설치된 앱을 앱 페이지에 추가, 중복과 예전에 추가한 앱 제외")
    func importApps() throws {
        var config = DefaultConfig.make()
        let apps = [InstalledApp(name: "Safari", bundleId: "com.apple.Safari"),
                    InstalledApp(name: "카카오톡", bundleId: "com.kakao.KakaoTalkMac"),
                    InstalledApp(name: "Excel", bundleId: "com.microsoft.Excel"),
                    InstalledApp(name: "Excel", bundleId: "com.microsoft.Excel"),
                    InstalledApp(name: "Slack", bundleId: "com.tinyspeck.slackmacgap")]
        let added = config.importApps(apps, skip: ["com.tinyspeck.slackmacgap"])
        #expect(added == ["com.kakao.KakaoTalkMac", "com.microsoft.Excel"])
        let page = try #require(config.profiles[0].pages.first { $0.name == "앱" })
        let titles = page.items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
        #expect(titles.suffix(2) == ["카카오톡", "Excel"])
        #expect(titles.filter { $0 == "Safari" }.count == 1)
        try config.validate()
        // 이미 버튼이 있는 앱은 다시 추가하지 않음
        #expect(config.importApps(apps.filter { $0.bundleId != "com.tinyspeck.slackmacgap" }, skip: []).isEmpty)
    }

    @Test("앱 페이지가 없으면 새로 만듦")
    func createsPage() throws {
        var config = DefaultConfig.make()
        config.profiles[0].pages.removeAll { $0.name == "앱" }
        let added = config.importApps([InstalledApp(name: "Xcode", bundleId: "com.apple.dt.Xcode")], skip: [])
        #expect(added == ["com.apple.dt.Xcode"])
        #expect(config.profiles[0].pages.last?.name == "앱")
    }

    @Test("미디어 페이지의 볼륨 버튼을 시스템 페이지로 이동")
    func moveVolume() throws {
        var config = DefaultConfig.make()
        // 예전 기본 설정 흉내: 볼륨 버튼을 미디어 페이지로 되돌림
        let sys = config.profiles[0].pages.firstIndex { $0.name == "시스템" }!
        let media = config.profiles[0].pages.firstIndex { $0.name == "미디어" }!
        let vol = Array(config.profiles[0].pages[sys].items.prefix(3))
        config.profiles[0].pages[sys].items.removeFirst(3)
        config.profiles[0].pages[media].items.append(contentsOf: vol)
        let movedCount = config.moveVolumeButtonsOutOfMediaPage()
        #expect(movedCount == 3)
        let mediaItems = config.profiles[0].pages[media].items
        #expect(!mediaItems.contains { if case .button(let b) = $0, case .volume = b.action { true } else { false } })
        #expect(config.profiles[0].pages[sys].items.prefix(3) == vol[...])
        let movedAgain = config.moveVolumeButtonsOutOfMediaPage()
        #expect(movedAgain == 0)
    }
}

@Suite("기본 구성 갱신(AI 페이지, 예시 프로필, 기본 브라우저)")
struct UpgradeDefaultsTests {
    func oldConfig() -> DeckConfig {
        var c = DefaultConfig.make()
        c.profiles = [c.profiles[0]]
        c.profiles[0].pages.removeAll { $0.name == "AI" }
        // 예전 "새 탭": Safari 고정
        let apps = c.profiles[0].pages.firstIndex { $0.name == "앱" }!
        c.profiles[0].pages[apps].items = c.profiles[0].pages[apps].items.map { item in
            guard case .button(var b) = item, b.title == "새 탭" else { return item }
            b.action = .hotkey(Hotkey(key: "t", modifiers: [.cmd], target: ActionTarget(bundleId: "com.apple.Safari")))
            return .button(b)
        }
        return c
    }

    @Test("예전 설정에 AI 페이지, 예시 프로필, 기본 브라우저 대상을 추가하고 두 번째는 바꾸지 않음")
    func upgrade() throws {
        var c = oldConfig()
        let first = c.upgradeDefaults()
        #expect(first)
        #expect(Set(c.profiles.map(\.name)) == ["기본", "브라우저", "개발", "오피스", "메신저"])
        let names = c.profiles[0].pages.map(\.name)
        #expect(names == ["시스템", "미디어", "앱", "AI", "회의", "매크로"])
        #expect(c.profile(forFrontApp: "com.google.Chrome")?.name == "브라우저")
        #expect(c.profile(forFrontApp: "com.kakao.KakaoTalkMac")?.name == "메신저")
        #expect(c.profile(forFrontApp: "com.microsoft.Excel")?.name == "오피스")
        #expect(c.profile(forFrontApp: "com.example.none")?.name == "기본")
        let newTab = c.profiles[0].pages.first { $0.name == "앱" }!.items.compactMap { if case .button(let b) = $0, b.title == "새 탭" { b } else { nil } }.first
        if case .hotkey(let h)? = newTab?.action { #expect(h.target?.bundleId == ActionTarget.defaultBrowser) } else { Issue.record("새 탭 없음") }
        try c.validate()
        let second = c.upgradeDefaults()
        #expect(!second)
    }

    @Test("다른 프로필이 이미 쓰는 앱은 예시 프로필에 넣지 않음")
    func respectsClaims() {
        var c = oldConfig()
        c.profiles.append(Profile(name: "내 크롬", bundleIds: ["com.google.Chrome"], pages: [Page(name: "p", items: [])]))
        c.upgradeDefaults()
        let browser = c.profiles.first { $0.name == "브라우저" }!
        #expect(!browser.bundleIds.contains("com.google.Chrome"))
        #expect(c.profile(forFrontApp: "com.google.Chrome")?.name == "내 크롬")
    }
}

@Suite("처음 보이는 페이지")
struct SystemPageFirstTests {
    @Test("기본 설정은 시스템 페이지가 맨 앞, 예전 설정은 한 번 옮김")
    func systemFirst() {
        var c = DefaultConfig.make()
        #expect(c.profiles[0].pages.first?.name == "시스템")
        let first = c.moveSystemPageFirst()
        #expect(!first)
        let sys = c.profiles[0].pages.removeFirst()
        c.profiles[0].pages.append(sys)
        let moved = c.moveSystemPageFirst()
        #expect(moved)
        #expect(c.profiles[0].pages.map(\.name) == ["시스템", "미디어", "앱", "AI", "회의", "매크로"])
    }
}

@Suite("Dock 앱 바로가기 동기화")
struct DockSyncTests {
    let chrome = InstalledApp(name: "Google Chrome", bundleId: "com.google.Chrome")
    let kakao = InstalledApp(name: "카카오톡", bundleId: "com.kakao.KakaoTalkMac")
    let safari = InstalledApp(name: "Safari", bundleId: "com.apple.Safari")

    func appTitles(_ c: DeckConfig) -> [String] {
        c.profiles[0].pages.first { $0.name == "앱" }!.items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
    }

    @Test("Dock 앱 추가, 이미 있는 앱(Safari)은 중복하지 않음, Dock에서 빠지면 동기화 버튼만 삭제")
    func addRemove() throws {
        var c = DefaultConfig.make()
        var st = DockSyncState()
        let added = c.syncDockApps([safari, chrome, kakao], state: &st)
        #expect(added)
        #expect(appTitles(c).suffix(2) == ["Google Chrome", "카카오톡"])
        #expect(appTitles(c).filter { $0 == "Safari" }.count == 1)
        #expect(st.managed.count == 2)
        let same = c.syncDockApps([safari, chrome, kakao], state: &st)
        #expect(!same)
        let removed = c.syncDockApps([safari, chrome], state: &st)
        #expect(removed)
        #expect(!appTitles(c).contains("카카오톡"))
        #expect(appTitles(c).contains("Safari"))   // 기본 버튼은 Dock과 관계없이 유지
        let safariGone = c.syncDockApps([chrome], state: &st)
        #expect(!safariGone)
        #expect(appTitles(c).contains("Safari"))
        try c.validate()
    }

    @Test("사용자가 지운 동기화 버튼은 Dock에서 빠질 때까지 다시 만들지 않음")
    func dismissed() {
        var c = DefaultConfig.make()
        var st = DockSyncState()
        c.syncDockApps([chrome], state: &st)
        let g = c.profiles[0].pages.firstIndex { $0.name == "앱" }!
        c.profiles[0].pages[g].items.removeAll { if case .button(let b) = $0 { b.title == "Google Chrome" } else { false } }
        let again = c.syncDockApps([chrome], state: &st)
        #expect(!again)
        #expect(st.dismissed == ["com.google.Chrome"])
        c.syncDockApps([], state: &st)
        #expect(st.dismissed.isEmpty)
        c.syncDockApps([chrome], state: &st)
        #expect(appTitles(c).contains("Google Chrome"))
    }

    @Test("예전에 전체 자동 추가한 버튼만 정리, 사용자가 바꾼 버튼과 기본 버튼은 보존")
    func legacyCleanup() {
        var c = DefaultConfig.make()
        let imported = [InstalledApp(name: "계산기", bundleId: "com.apple.calculator"),
                        InstalledApp(name: "Xcode", bundleId: "com.apple.dt.Xcode")]
        _ = c.importApps(imported, skip: [])
        // 사용자가 Xcode 버튼 색을 바꿈
        let g = c.profiles[0].pages.firstIndex { $0.name == "앱" }!
        c.profiles[0].pages[g].items = c.profiles[0].pages[g].items.map { item in
            guard case .button(var b) = item, b.title == "Xcode" else { return item }
            b.style.colorIndex = 4
            return .button(b)
        }
        let n = c.removeLegacyImportedApps(["com.apple.calculator", "com.apple.dt.Xcode", "com.apple.Safari"])
        #expect(n == 1)
        #expect(!appTitles(c).contains("계산기"))
        #expect(appTitles(c).contains("Xcode"))
        #expect(appTitles(c).contains("Safari"))
    }
}

@Suite("기본 버튼 세트 v3와 고정 버튼")
struct DefaultsV3Tests {
    @Test("기본 설정: 회의, 매크로 페이지, 고정 버튼 6개, 창 배치 버튼, 검증 통과, JSON 왕복")
    func defaults() throws {
        let c = DefaultConfig.make()
        #expect(c.profiles[0].pages.map(\.name) == ["시스템", "미디어", "앱", "AI", "회의", "매크로"])
        #expect(c.pinned.count == 6)
        try c.validate()
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(DeckConfig.self, from: data) == c)
    }

    @Test("고정 버튼이 없던 예전 JSON도 읽음")
    func oldJSON() throws {
        var c = DefaultConfig.make()
        c.pinned = []
        var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        obj.removeValue(forKey: "pinned")
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(decoded.pinned.isEmpty)
    }

    @Test("예전 설정 갱신은 빠진 것만 추가하고 두 번째는 바꾸지 않음")
    func upgrade() throws {
        var c = DefaultConfig.make()
        c.pinned = []
        c.profiles[0].pages.removeAll { $0.name == "회의" || $0.name == "매크로" }
        let sys = c.profiles[0].pages.firstIndex { $0.name == "시스템" }!
        c.profiles[0].pages[sys].items.removeAll { if case .button(let b) = $0 { b.title == "마이크 끄기/켜기" } else { false } }
        let first = c.upgradeDefaultsV3()
        #expect(first)
        #expect(c.profiles[0].pages.contains { $0.name == "회의" })
        #expect(c.pinned.count == 6)
        let second = c.upgradeDefaultsV3()
        #expect(!second)
        try c.validate()
    }

    @Test("고정: 같은 동작은 한 번만, 최대 8개, 해제")
    func pin() {
        var c = DefaultConfig.make()
        c.pinned = []
        let b = DeckButton(title: "Safari", action: .appOpen(bundleId: "com.apple.Safari"))
        let p1 = c.pin(b)
        #expect(p1)
        let p2 = c.pin(b)
        #expect(!p2)
        #expect(c.isPinned(b))
        for i in 0..<10 { c.pin(DeckButton(title: "\(i)", action: .openURL("https://e.com/\(i)"))) }
        #expect(c.pinned.count == DeckConfig.maxPinned)
        c.unpin(id: c.pinned[0].id)
        #expect(!c.isPinned(b))
    }
}

@Suite("버튼 수에 맞춘 크기")
struct FitGridTests {
    @Test("버튼이 적으면 크게, 많아지면 작아지다가 설정 크기 아래로는 여러 화면")
    func fit() {
        let o = GridCalculator.Options(preferredSide: 120)
        let few = GridCalculator.compute(width: 1000, height: 700, layout: .auto, itemCount: 4, options: o)
        let mid = GridCalculator.compute(width: 1000, height: 700, layout: .auto, itemCount: 12, options: o)
        let many = GridCalculator.compute(width: 1000, height: 700, layout: .auto, itemCount: 200, options: o)
        #expect(few.side == 240)
        #expect(few.slotsPerScreen >= 4)
        #expect(mid.side < few.side && mid.side >= 120)
        #expect(mid.slotsPerScreen >= 12)
        #expect(many.side >= 120 && many.side <= 160)
        #expect(many.screenCount(itemCount: 200) > 1)
    }
}
