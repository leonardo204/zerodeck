import Foundation

/// 편집 화면에서 다루는 항목 목록의 위치(페이지 또는 페이지 안 폴더)
public struct ItemContainer: Equatable, Hashable, Sendable {
    public var profileId: UUID
    public var pageId: UUID
    public var folderId: UUID?

    public init(profileId: UUID, pageId: UUID, folderId: UUID? = nil) {
        self.profileId = profileId
        self.pageId = pageId
        self.folderId = folderId
    }
}

/// 설정 편집 함수(설계서 4절, 8절). 아이패드 편집 화면이 쓰고 자동 테스트로 확인합니다.
extension DeckConfig {
    // MARK: 항목

    public func items(in c: ItemContainer) -> [DeckItem]? {
        guard let page = page(c.profileId, c.pageId) else { return nil }
        guard let folderId = c.folderId else { return page.items }
        for item in page.items {
            if case .folder(let f) = item, f.id == folderId { return f.items }
        }
        return nil
    }

    public mutating func setItems(_ items: [DeckItem], in c: ItemContainer) {
        let trimmed = DeckEditing.trimmingTrailingSpacers(items)
        updatePage(c.profileId, c.pageId) { page in
            guard let folderId = c.folderId else {
                page.items = trimmed
                return
            }
            page.items = page.items.map { item in
                if case .folder(var f) = item, f.id == folderId {
                    f.items = trimmed
                    return .folder(f)
                }
                return item
            }
        }
    }

    /// 칸 번호에 항목을 넣습니다(편집 빈칸 규칙). 폴더 안에는 폴더를 넣지 않습니다.
    @discardableResult
    public mutating func place(_ item: DeckItem, atSlot slot: Int, in c: ItemContainer) -> Bool {
        if c.folderId != nil, case .folder = item { return false }
        guard let items = items(in: c) else { return false }
        setItems(DeckEditing.place(item, atSlot: slot, in: items), in: c)
        return true
    }

    public mutating func moveItem(id: UUID, toSlot slot: Int, in c: ItemContainer) {
        guard let items = items(in: c), let from = items.firstIndex(where: { $0.id == id }) else { return }
        setItems(DeckEditing.move(from: from, to: slot, in: items), in: c)
    }

    /// 같은 id의 항목을 바꿉니다(버튼 설정 저장).
    public mutating func replaceItem(_ item: DeckItem, in c: ItemContainer) {
        guard var items = items(in: c), let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        if c.folderId != nil, case .folder = item { return }
        // 폴더 설정을 바꿀 때 안의 항목은 유지합니다.
        if case .folder(var new) = item, case .folder(let old) = items[i] { new.items = old.items; items[i] = .folder(new) }
        else { items[i] = item }
        setItems(items, in: c)
    }

    public mutating func removeItem(id: UUID, in c: ItemContainer) {
        guard let items = items(in: c), let i = items.firstIndex(where: { $0.id == id }) else { return }
        setItems(DeckEditing.remove(at: i, in: items), in: c)
    }

    // MARK: 페이지

    public func page(_ profileId: UUID, _ pageId: UUID) -> Page? {
        profiles.first { $0.id == profileId }?.pages.first { $0.id == pageId }
    }

    public mutating func updatePage(_ profileId: UUID, _ pageId: UUID, _ change: (inout Page) -> Void) {
        guard let pi = profiles.firstIndex(where: { $0.id == profileId }),
              let gi = profiles[pi].pages.firstIndex(where: { $0.id == pageId }) else { return }
        change(&profiles[pi].pages[gi])
    }

    @discardableResult
    public mutating func addPage(to profileId: UUID, name: String) -> UUID? {
        guard let pi = profiles.firstIndex(where: { $0.id == profileId }) else { return nil }
        let page = Page(name: name, items: [])
        profiles[pi].pages.append(page)
        return page.id
    }

    /// 마지막 페이지는 지우지 않습니다.
    public mutating func removePage(_ pageId: UUID, from profileId: UUID) {
        guard let pi = profiles.firstIndex(where: { $0.id == profileId }), profiles[pi].pages.count > 1 else { return }
        profiles[pi].pages.removeAll { $0.id == pageId }
        // 지운 페이지로 이동하던 버튼은 그대로 두면 동작하지 않으므로 검증에서 걸러지지 않게 그대로 둡니다.
    }

    public mutating func movePages(in profileId: UUID, from source: IndexSet, to destination: Int) {
        guard let pi = profiles.firstIndex(where: { $0.id == profileId }) else { return }
        let moving = source.sorted().map { profiles[pi].pages[$0] }
        var pages = profiles[pi].pages
        for i in source.sorted(by: >) { pages.remove(at: i) }
        let adjusted = destination - source.filter { $0 < destination }.count
        pages.insert(contentsOf: moving, at: max(0, min(adjusted, pages.count)))
        profiles[pi].pages = pages
    }

    // MARK: 프로필

    @discardableResult
    public mutating func addProfile(name: String) -> UUID {
        let profile = Profile(name: name, pages: [Page(name: "페이지 1", items: [])])
        profiles.append(profile)
        return profile.id
    }

    /// 기본 프로필은 지우지 않습니다.
    public mutating func removeProfile(_ id: UUID) {
        guard id != defaultProfileId else { return }
        profiles.removeAll { $0.id == id }
    }

    public mutating func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        change(&profiles[i])
        // 한 앱은 한 프로필에만 연결합니다. 다른 프로필에 같은 앱이 있으면 뺍니다.
        let ids = Set(profiles[i].bundleIds)
        for j in profiles.indices where j != i {
            profiles[j].bundleIds.removeAll { ids.contains($0) }
        }
    }
}
