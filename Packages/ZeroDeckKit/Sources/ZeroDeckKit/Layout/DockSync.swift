import Foundation

/// 맥 Dock에 있는 앱만 "앱" 페이지에 바로가기로 두는 동기화 상태(맥 에이전트가 UserDefaults에 보관)
public struct DockSyncState: Codable, Equatable, Sendable {
    /// 동기화가 만든 버튼 ID → 번들 식별자. 사용자가 직접 만든 버튼은 여기에 없으므로 건드리지 않습니다.
    public var managed: [String: String] = [:]
    /// 사용자가 아이패드에서 지운 Dock 앱. Dock에서 빠질 때까지 다시 추가하지 않습니다.
    public var dismissed: Set<String> = []
    public init() {}
}

extension DeckConfig {
    /// Dock 앱 목록에 맞춰 "앱" 페이지의 바로가기를 맞춥니다.
    /// - Dock에 새로 들어온 앱: "앱" 페이지 끝에 추가(이미 같은 앱을 여는 버튼이 어디든 있으면 추가하지 않음)
    /// - Dock에서 빠진 앱: 동기화가 만든 버튼만 삭제(어느 페이지로 옮겼어도 삭제)
    /// - 동기화가 만든 버튼을 사용자가 지웠으면 그 앱은 Dock에서 빠질 때까지 다시 만들지 않음
    /// - Returns: 설정이 바뀌었으면 true
    @discardableResult
    public mutating func syncDockApps(_ dock: [InstalledApp], state: inout DockSyncState) -> Bool {
        let dockIds = Set(dock.map(\.bundleId))
        var changed = false

        // 1) 사용자가 지운 동기화 버튼 확인
        var present = Set<String>()
        for p in profiles { for g in p.pages { Self.collectButtonIds(g.items, into: &present) } }
        for (id, bid) in state.managed where !present.contains(id) {
            state.managed.removeValue(forKey: id)
            if dockIds.contains(bid) { state.dismissed.insert(bid) }
        }
        state.dismissed.formIntersection(dockIds)

        // 2) Dock에서 빠진 앱의 동기화 버튼 삭제
        let removeIds = Set(state.managed.filter { !dockIds.contains($0.value) }.keys)
        if !removeIds.isEmpty {
            for p in profiles.indices {
                for g in profiles[p].pages.indices {
                    profiles[p].pages[g].items = Self.removing(removeIds, from: profiles[p].pages[g].items)
                }
            }
            for id in removeIds { state.managed.removeValue(forKey: id) }
            changed = true
        }

        // 3) Dock에 있는데 버튼이 없는 앱 추가
        var existing = Set<String>()
        for p in profiles { for g in p.pages { Self.collectAppOpen(g.items, into: &existing) } }
        var added: [DeckItem] = []
        for app in dock where !existing.contains(app.bundleId) && !state.dismissed.contains(app.bundleId) {
            let button = DeckButton(title: app.name, icon: .appIcon(bundleId: app.bundleId),
                                    style: ButtonStyle(colorIndex: 0), action: .appOpen(bundleId: app.bundleId))
            added.append(.button(button))
            state.managed[button.id.uuidString] = app.bundleId
            existing.insert(app.bundleId)
        }
        if !added.isEmpty, let d = profiles.firstIndex(where: { $0.id == defaultProfileId }) ?? profiles.indices.first {
            if let g = profiles[d].pages.firstIndex(where: { $0.name == Self.appsPageName }) {
                var items = profiles[d].pages[g].items
                while case .spacer? = items.last { items.removeLast() }
                profiles[d].pages[g].items = items + added
            } else {
                profiles[d].pages.append(Page(name: Self.appsPageName, symbol: "square.grid.2x2", items: added))
            }
            changed = true
        }
        return changed
    }

    /// 1.0.2~1.0.4가 맥 설치 앱 전체를 자동으로 넣은 버튼을 지웁니다(기본 프로필 "앱" 페이지,
    /// 번들 식별자가 목록에 있고 맥 앱 아이콘과 회색 배경을 그대로 쓰는 앱 열기 버튼만).
    /// - Returns: 지운 버튼 수
    @discardableResult
    public mutating func removeLegacyImportedApps(_ bundleIds: Set<String>) -> Int {
        guard let d = profiles.firstIndex(where: { $0.id == defaultProfileId }),
              let g = profiles[d].pages.firstIndex(where: { $0.name == Self.appsPageName }) else { return 0 }
        let before = profiles[d].pages[g].items.count
        profiles[d].pages[g].items.removeAll { item in
            guard case .button(let b) = item, case .appOpen(let bid) = b.action, bundleIds.contains(bid),
                  b.icon == .appIcon(bundleId: bid), b.style.colorIndex == 0 else { return false }
            return true
        }
        return before - profiles[d].pages[g].items.count
    }

    private static func collectButtonIds(_ items: [DeckItem], into set: inout Set<String>) {
        for item in items {
            switch item {
            case .button(let b): set.insert(b.id.uuidString)
            case .folder(let f): collectButtonIds(f.items, into: &set)
            case .spacer: break
            }
        }
    }

    private static func removing(_ ids: Set<String>, from items: [DeckItem]) -> [DeckItem] {
        items.compactMap { item in
            switch item {
            case .button(let b): return ids.contains(b.id.uuidString) ? nil : item
            case .folder(var f): f.items = removing(ids, from: f.items); return .folder(f)
            case .spacer: return item
            }
        }
    }
}
