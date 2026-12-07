import Foundation

/// 맥에 설치된 앱(이름, 번들 식별자)
public struct InstalledApp: Equatable, Sendable {
    public var name: String
    public var bundleId: String
    public init(name: String, bundleId: String) {
        self.name = name
        self.bundleId = bundleId
    }
}

extension DeckConfig {
    public static let appsPageName = "앱"

    /// 페어링할 때 맥에 설치된 앱을 기본 프로필의 "앱" 페이지에 버튼으로 추가합니다.
    /// - 이미 어느 페이지에든 같은 앱을 여는 버튼이 있으면 추가하지 않습니다.
    /// - `skip`(예전에 자동으로 추가한 앱)도 추가하지 않습니다. 사용자가 지운 버튼이 다시 생기지 않게 하기 위해서입니다.
    /// - "앱" 페이지가 없으면 기본 프로필 끝에 새로 만듭니다.
    /// - Returns: 새로 추가한 번들 식별자(추가할 것이 없으면 빈 배열이고 설정은 그대로)
    public mutating func importApps(_ apps: [InstalledApp], skip: Set<String>) -> [String] {
        guard let pIndex = profiles.firstIndex(where: { $0.id == defaultProfileId }) ?? profiles.indices.first else { return [] }
        var existing = Set<String>()
        for profile in profiles {
            for page in profile.pages { Self.collectAppOpen(page.items, into: &existing) }
        }
        var seen = Set<String>()
        let toAdd = apps.filter { app in
            guard !existing.contains(app.bundleId), !skip.contains(app.bundleId), !seen.contains(app.bundleId) else { return false }
            seen.insert(app.bundleId)
            return true
        }
        guard !toAdd.isEmpty else { return [] }
        let buttons = toAdd.map { app in
            DeckItem.button(DeckButton(title: app.name, icon: .appIcon(bundleId: app.bundleId),
                                       style: ButtonStyle(colorIndex: 0), action: .appOpen(bundleId: app.bundleId)))
        }
        if let pageIndex = profiles[pIndex].pages.firstIndex(where: { $0.name == Self.appsPageName }) {
            // 뒤쪽 빈칸은 저장하지 않는 규칙이므로, 끝에 남은 빈칸 항목을 정리한 뒤 붙입니다.
            var items = profiles[pIndex].pages[pageIndex].items
            while case .spacer? = items.last { items.removeLast() }
            profiles[pIndex].pages[pageIndex].items = items + buttons
        } else {
            profiles[pIndex].pages.append(Page(name: Self.appsPageName, symbol: "square.grid.2x2", items: buttons))
        }
        return toAdd.map(\.bundleId)
    }

    /// 미디어 페이지에는 미디어 버튼만 둡니다: "미디어" 페이지의 볼륨 버튼을 같은 프로필의 "시스템" 페이지 앞쪽으로 옮깁니다.
    /// - Returns: 옮긴 버튼 수(시스템 페이지가 없으면 옮기지 않음)
    @discardableResult
    public mutating func moveVolumeButtonsOutOfMediaPage() -> Int {
        var moved = 0
        for p in profiles.indices {
            guard let media = profiles[p].pages.firstIndex(where: { $0.name == "미디어" }),
                  let system = profiles[p].pages.firstIndex(where: { $0.name == "시스템" }) else { continue }
            var keep: [DeckItem] = []
            var volume: [DeckItem] = []
            for item in profiles[p].pages[media].items {
                if case .button(let b) = item, case .volume = b.action { volume.append(item) } else { keep.append(item) }
            }
            guard !volume.isEmpty else { continue }
            profiles[p].pages[media].items = keep
            profiles[p].pages[system].items = volume + profiles[p].pages[system].items
            moved += volume.count
        }
        return moved
    }

    /// 기본 프로필에서 "시스템" 페이지를 맨 앞(처음 보이는 페이지)으로 옮깁니다.
    /// - Returns: 옮겼으면 true
    @discardableResult
    public mutating func moveSystemPageFirst() -> Bool {
        guard let d = profiles.firstIndex(where: { $0.id == defaultProfileId }),
              let i = profiles[d].pages.firstIndex(where: { $0.name == "시스템" }), i > 0 else { return false }
        let page = profiles[d].pages.remove(at: i)
        profiles[d].pages.insert(page, at: 0)
        return true
    }

    static func collectAppOpen(_ items: [DeckItem], into set: inout Set<String>) {
        for item in items {
            switch item {
            case .button(let b): if case .appOpen(let id) = b.action { set.insert(id) }
            case .folder(let f): collectAppOpen(f.items, into: &set)
            case .spacer: break
            }
        }
    }
}

extension DeckConfig {
    /// 예전 기본 설정을 새 기본 구성에 맞춥니다(맥 에이전트가 한 번만 실행).
    /// - 없는 예시 프로필(브라우저, 개발, 오피스, 메신저)을 추가합니다. 다른 프로필이 이미 쓰는 앱은 빼고 연결합니다.
    /// - 브라우저 프로필에 새로 지원하는 브라우저를 추가합니다.
    /// - 기본 프로필에 "AI" 페이지가 없으면 "앱" 페이지 다음에 넣습니다.
    /// - Safari로 고정된 기본 "새 탭" 버튼을 기본 브라우저로 바꿉니다.
    /// - Returns: 바뀐 것이 있으면 true
    @discardableResult
    public mutating func upgradeDefaults() -> Bool {
        var changed = false
        func claimed(except index: Int?) -> Set<String> {
            var set = Set<String>()
            for (i, p) in profiles.enumerated() where i != index { set.formUnion(p.bundleIds) }
            return set
        }
        for example in DefaultConfig.exampleProfiles() {
            if let i = profiles.firstIndex(where: { $0.name == example.name }) {
                let taken = claimed(except: i)
                let missing = example.bundleIds.filter { !profiles[i].bundleIds.contains($0) && !taken.contains($0) }
                if !missing.isEmpty { profiles[i].bundleIds += missing; changed = true }
            } else {
                var p = example
                let taken = claimed(except: nil)
                p.bundleIds.removeAll { taken.contains($0) }
                profiles.append(p)
                changed = true
            }
        }
        if let d = profiles.firstIndex(where: { $0.id == defaultProfileId }),
           !profiles[d].pages.contains(where: { $0.name == "AI" }) {
            let at = profiles[d].pages.firstIndex { $0.name == DeckConfig.appsPageName }.map { $0 + 1 } ?? profiles[d].pages.count
            profiles[d].pages.insert(DefaultConfig.aiPage(), at: at)
            changed = true
        }
        for p in profiles.indices {
            for g in profiles[p].pages.indices {
                for k in profiles[p].pages[g].items.indices {
                    guard case .button(var b) = profiles[p].pages[g].items[k], b.title == "새 탭",
                          case .hotkey(var h) = b.action, h.target?.bundleId == "com.apple.Safari" else { continue }
                    h.target?.bundleId = ActionTarget.defaultBrowser
                    b.action = .hotkey(h)
                    profiles[p].pages[g].items[k] = .button(b)
                    changed = true
                }
            }
        }
        return changed
    }
}

extension DeckConfig {
    /// 기본 제공 버튼 세트 갱신(맥 에이전트가 한 번만 실행): 회의, 매크로 페이지, 마이크 버튼, 창 배치 버튼, 고정 버튼.
    /// 같은 이름의 페이지나 버튼이 이미 있으면 건드리지 않습니다.
    /// - Returns: 바뀐 것이 있으면 true
    @discardableResult
    public mutating func upgradeDefaultsV3() -> Bool {
        var changed = false
        guard let d = profiles.firstIndex(where: { $0.id == defaultProfileId }) else { return false }
        for page in [DefaultConfig.meetingPage(), DefaultConfig.macroPage()]
        where !profiles[d].pages.contains(where: { $0.name == page.name }) {
            profiles[d].pages.append(page)
            changed = true
        }
        if let g = profiles[d].pages.firstIndex(where: { $0.name == "시스템" }) {
            var items = profiles[d].pages[g].items
            let titles = Set(items.compactMap { if case .button(let b) = $0 { b.title } else { nil } })
            if !titles.contains(DefaultConfig.micToggleButton().title) {
                let at = items.firstIndex { if case .button(let b) = $0 { b.title == "화면 잠금" } else { false } } ?? items.count
                items.insert(.button(DefaultConfig.micToggleButton()), at: at)
                changed = true
            }
            for k in items.indices {
                guard case .folder(var f) = items[k], f.title == "창 관리" else { continue }
                let have = Set(f.items.compactMap { if case .button(let b) = $0 { b.title } else { nil } })
                let add = DefaultConfig.windowTileButtons().filter {
                    if case .button(let b) = $0 { !have.contains(b.title) } else { false }
                }
                if !add.isEmpty { f.items += add; items[k] = .folder(f); changed = true }
            }
            profiles[d].pages[g].items = items
        }
        if pinned.isEmpty {
            pinned = DefaultConfig.defaultPins()
            changed = true
        }
        return changed
    }

    /// 버튼을 고정 버튼에 추가합니다(같은 동작이 이미 고정되어 있거나 최대 개수면 추가하지 않음).
    /// 고정 버튼은 원래 버튼의 사본이라, 원래 버튼을 바꾸거나 지워도 고정 버튼은 그대로입니다.
    @discardableResult
    public mutating func pin(_ button: DeckButton) -> Bool {
        guard pinned.count < Self.maxPinned, !pinned.contains(where: { $0.action == button.action }) else { return false }
        var copy = button
        copy.id = UUID()
        pinned.append(copy)
        return true
    }

    public mutating func unpin(id: UUID) {
        pinned.removeAll { $0.id == id }
    }

    public func isPinned(_ button: DeckButton) -> Bool {
        pinned.contains { $0.action == button.action }
    }
}
