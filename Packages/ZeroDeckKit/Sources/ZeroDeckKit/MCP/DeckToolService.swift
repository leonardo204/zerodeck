import Foundation

public struct DeckToolError: Error, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Claude Code(MCP)에서 맥 에이전트의 버튼, 페이지, 고정 버튼, 상태 표시줄 항목을 조회/추가/편집/삭제하는 서비스
public final class DeckToolService: Sendable {
    private let configStore: ConfigStore
    private let appsProvider: @Sendable () -> [AppInfo]
    private let shortcutsProvider: @Sendable () async -> [String]
    private let onConfigSaved: @Sendable (Int) -> Void

    public init(configStore: ConfigStore,
                appsProvider: @escaping @Sendable () -> [AppInfo] = { [] },
                shortcutsProvider: @escaping @Sendable () async -> [String] = { [] },
                onConfigSaved: @escaping @Sendable (Int) -> Void = { _ in }) {
        self.configStore = configStore
        self.appsProvider = appsProvider
        self.shortcutsProvider = shortcutsProvider
        self.onConfigSaved = onConfigSaved
    }

    // MARK: - 조회

    public func overview() throws -> JSONValue {
        let config = try configStore.loadOrCreate()
        let profileSummaries: [JSONValue] = config.profiles.map { profile in
            let pages: [JSONValue] = profile.pages.map { page in
                .object([
                    "id": .string(page.id.uuidString),
                    "name": .string(page.name),
                    "symbol": .string(page.symbol),
                    "itemCount": .int(page.items.filter { !$0.isSpacer }.count)
                ])
            }
            return .object([
                "id": .string(profile.id.uuidString),
                "name": .string(profile.name),
                "isDefault": .bool(profile.id == config.defaultProfileId),
                "bundleIds": .array(profile.bundleIds.map(JSONValue.string)),
                "pages": .array(pages)
            ])
        }
        let pinned = config.pinned.enumerated().map { idx, btn in serializeButton(btn, slot: idx) }
        let display = config.statusDisplay ?? StatusDisplayConfig()
        let statusItems: [JSONValue] = display.items.enumerated().map { idx, entry in
            .object([
                "index": .int(idx),
                "item": .string(entry.item.rawValue),
                "title": .string(entry.item.title),
                "on": .bool(entry.on)
            ])
        }
        let palette = Palette.names.enumerated().map { idx, name in
            JSONValue.object(["index": .int(idx), "name": .string(name)])
        }
        return .object([
            "configVersion": .int(config.version),
            "profiles": .array(profileSummaries),
            "pinned": .array(pinned),
            "maxPinned": .int(DeckConfig.maxPinned),
            "statusDisplay": .object([
                "revision": .int(display.revision),
                "size": .string(display.size.rawValue),
                "sizeTitle": .string(display.size.title),
                "items": .array(statusItems)
            ]),
            "palette": .array(palette)
        ])
    }

    public func listButtons(pageNameOrId: String?, pinnedOnly: Bool = false) throws -> JSONValue {
        let config = try configStore.loadOrCreate()
        if pinnedOnly {
            return .object([
                "pinned": .array(config.pinned.enumerated().map { serializeButton($1, slot: $0) })
            ])
        }
        guard let profile = config.defaultProfile else {
            throw DeckToolError("기본 프로필을 찾지 못했습니다.")
        }
        let pages: [Page]
        if let pageNameOrId, !pageNameOrId.isEmpty {
            guard let found = findPage(in: profile, query: pageNameOrId) else {
                throw DeckToolError("페이지를 찾지 못했습니다: \(pageNameOrId)")
            }
            pages = [found]
        } else {
            pages = profile.pages
        }
        let encodedPages: [JSONValue] = pages.map { page in
            .object([
                "id": .string(page.id.uuidString),
                "name": .string(page.name),
                "symbol": .string(page.symbol),
                "items": .array(page.items.enumerated().map { serializeItem($1, slot: $0) })
            ])
        }
        return .object([
            "profileId": .string(profile.id.uuidString),
            "profileName": .string(profile.name),
            "pages": .array(encodedPages),
            "pinned": .array(config.pinned.enumerated().map { serializeButton($1, slot: $0) })
        ])
    }

    public func listAppsAndShortcuts(query: String?) async -> JSONValue {
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let apps = appsProvider().filter {
            q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || $0.bundleId.localizedCaseInsensitiveContains(q)
        }
        let shortcuts = (await shortcutsProvider()).filter {
            q.isEmpty || $0.localizedCaseInsensitiveContains(q)
        }
        return .object([
            "apps": .array(apps.prefix(120).map { .object(["name": .string($0.name), "bundleId": .string($0.bundleId)]) }),
            "totalApps": .int(apps.count),
            "shortcuts": .array(shortcuts.prefix(120).map(JSONValue.string)),
            "totalShortcuts": .int(shortcuts.count)
        ])
    }

    // MARK: - 버튼 추가 / 편집 / 삭제

    public func addButton(args: [String: JSONValue]) throws -> JSONValue {
        guard let title = args["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            throw DeckToolError("버튼 이름(title)이 필요합니다.")
        }
        guard let actionValue = args["action"] else {
            throw DeckToolError("동작(action) 객체가 필요합니다.")
        }
        let action = try decodeAction(from: actionValue)
        let colorIndex = try parseColor(args["color"]) ?? defaultColorIndex(for: action)
        let icon = try parseIcon(type: args["iconType"]?.stringValue,
                                 value: args["iconValue"]?.stringValue,
                                 fallbackAction: action)
        let stateBinding = try parseStateBinding(args["stateBinding"])
        let button = DeckButton(title: title, icon: icon, style: ButtonStyle(colorIndex: colorIndex),
                                action: action, stateBinding: stateBinding)

        let pinned = args["pinned"]?.boolValue ?? false
        let slot = args["slot"]?.intValue

        var resultSlot = 0
        var targetPageName = "고정 버튼"

        let version = try mutateConfig { config in
            if pinned {
                guard config.pinned.count < DeckConfig.maxPinned else {
                    throw DeckToolError("고정 버튼은 최대 \(DeckConfig.maxPinned)개까지 둘 수 있습니다.")
                }
                let index = slot.map { min(max($0, 0), config.pinned.count) } ?? config.pinned.count
                config.pinned.insert(button, at: index)
                resultSlot = index
                return
            }
            let (profile, page) = try resolvePage(in: config, query: args["pageNameOrId"]?.stringValue)
            targetPageName = page.name
            var container = ItemContainer(profileId: profile.id, pageId: page.id)
            if let folderQuery = args["folderNameOrId"]?.stringValue, !folderQuery.isEmpty {
                guard let folder = findFolder(in: page, query: folderQuery) else {
                    throw DeckToolError("폴더를 찾지 못했습니다: \(folderQuery)")
                }
                container.folderId = folder.id
                targetPageName = "\(page.name) > \(folder.title)"
            }
            let currentItems = config.items(in: container) ?? []
            let targetSlot = slot ?? nextAvailableSlot(in: currentItems)
            guard targetSlot >= 0 else {
                throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.")
            }
            guard config.place(.button(button), atSlot: targetSlot, in: container) else {
                throw DeckToolError("버튼을 배치할 수 없습니다.")
            }
            resultSlot = targetSlot
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "location": .string(targetPageName),
            "slot": .int(resultSlot),
            "button": serializeButton(button, slot: resultSlot)
        ])
    }

    public func updateButton(args: [String: JSONValue]) throws -> JSONValue {
        guard let query = args["buttonIdOrTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            throw DeckToolError("수정할 버튼의 ID 또는 이름(buttonIdOrTitle)이 필요합니다.")
        }
        let pageQuery = args["pageNameOrId"]?.stringValue
        let pinnedFlag = args["pinned"]?.boolValue

        var updatedButton: DeckButton?
        var locationDesc = ""

        let version = try mutateConfig { config in
            let match = try locateButton(in: config, query: query, pageQuery: pageQuery, pinnedOnly: pinnedFlag)
            var button = match.button
            if let newTitle = args["newTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !newTitle.isEmpty {
                button.title = newTitle
            }
            if args["action"] != nil {
                button.action = try decodeAction(from: args["action"]!)
            }
            if args["color"] != nil {
                guard let idx = try parseColor(args["color"]) else {
                    throw DeckToolError("올바르지 않은 색상 값입니다.")
                }
                button.style.colorIndex = idx
            }
            if args["iconType"] != nil || args["iconValue"] != nil {
                button.icon = try parseIcon(type: args["iconType"]?.stringValue,
                                            value: args["iconValue"]?.stringValue,
                                            fallbackAction: button.action)
            }
            if args["clearStateBinding"]?.boolValue == true {
                button.stateBinding = nil
            } else if args["stateBinding"] != nil {
                button.stateBinding = try parseStateBinding(args["stateBinding"])
            }

            switch match.location {
            case .pinned(let idx):
                config.pinned[idx] = button
                if let newSlot = args["newSlot"]?.intValue {
                    let clamped = min(max(newSlot, 0), max(0, config.pinned.count - 1))
                    config.pinned.remove(at: idx)
                    config.pinned.insert(button, at: clamped)
                }
                locationDesc = "고정 버튼"
            case .container(let container, let pageName):
                config.replaceItem(.button(button), in: container)
                if let newSlot = args["newSlot"]?.intValue {
                    guard newSlot >= 0 else { throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.") }
                    config.moveItem(id: button.id, toSlot: newSlot, in: container)
                }
                locationDesc = pageName
            }
            updatedButton = button
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "location": .string(locationDesc),
            "button": updatedButton.map { serializeButton($0, slot: nil) } ?? .null
        ])
    }

    public func deleteButton(args: [String: JSONValue]) throws -> JSONValue {
        guard let query = args["buttonIdOrTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            throw DeckToolError("삭제할 버튼의 ID 또는 이름(buttonIdOrTitle)이 필요합니다.")
        }
        let pageQuery = args["pageNameOrId"]?.stringValue
        let pinnedFlag = args["pinned"]?.boolValue

        var deletedTitle = ""
        var deletedId = ""
        var locationDesc = ""

        let version = try mutateConfig { config in
            let match = try locateButton(in: config, query: query, pageQuery: pageQuery, pinnedOnly: pinnedFlag)
            deletedTitle = match.button.title
            deletedId = match.button.id.uuidString
            switch match.location {
            case .pinned(let idx):
                config.pinned.remove(at: idx)
                locationDesc = "고정 버튼"
            case .container(let container, let pageName):
                config.removeItem(id: match.button.id, in: container)
                locationDesc = pageName
            }
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "deletedId": .string(deletedId),
            "deletedTitle": .string(deletedTitle),
            "location": .string(locationDesc)
        ])
    }

    // MARK: - 페이지 관리

    public func managePage(args: [String: JSONValue]) throws -> JSONValue {
        guard let operation = args["operation"]?.stringValue else {
            throw DeckToolError("작업 종류(operation: add, rename, delete)가 필요합니다.")
        }
        var affectedPage: Page?

        let version = try mutateConfig { config in
            guard let profile = config.defaultProfile else {
                throw DeckToolError("기본 프로필을 찾지 못했습니다.")
            }
            switch operation {
            case "add":
                guard let name = args["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else {
                    throw DeckToolError("추가할 페이지 이름(name)이 필요합니다.")
                }
                guard let pageId = config.addPage(to: profile.id, name: name) else {
                    throw DeckToolError("페이지를 추가하지 못했습니다.")
                }
                if let symbol = args["symbol"]?.stringValue, !symbol.isEmpty {
                    config.updatePage(profile.id, pageId) { $0.symbol = symbol }
                }
                affectedPage = config.page(profile.id, pageId)
            case "rename":
                guard let pageQuery = args["pageNameOrId"]?.stringValue,
                      let page = findPage(in: profile, query: pageQuery) else {
                    throw DeckToolError("이름을 바꿀 페이지를 찾지 못했습니다.")
                }
                guard let name = args["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else {
                    throw DeckToolError("새 페이지 이름(name)이 필요합니다.")
                }
                config.updatePage(profile.id, page.id) {
                    $0.name = name
                    if let symbol = args["symbol"]?.stringValue, !symbol.isEmpty { $0.symbol = symbol }
                }
                affectedPage = config.page(profile.id, page.id)
            case "delete":
                guard profile.pages.count > 1 else {
                    throw DeckToolError("마지막 페이지는 삭제할 수 없습니다.")
                }
                guard let pageQuery = args["pageNameOrId"]?.stringValue,
                      let page = findPage(in: profile, query: pageQuery) else {
                    throw DeckToolError("삭제할 페이지를 찾지 못했습니다.")
                }
                affectedPage = page
                config.removePage(page.id, from: profile.id)
            default:
                throw DeckToolError("지원하지 않는 페이지 작업입니다: \(operation)")
            }
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "operation": .string(operation),
            "page": affectedPage.map {
                .object(["id": .string($0.id.uuidString), "name": .string($0.name), "symbol": .string($0.symbol)])
            } ?? .null
        ])
    }

    // MARK: - 상태 표시줄 항목 관리

    public func manageStatusItems(args: [String: JSONValue]) throws -> JSONValue {
        let operation = args["operation"]?.stringValue ?? "list"
        if operation == "list" {
            let config = try configStore.loadOrCreate()
            return serializeStatusDisplay(config.statusDisplay ?? StatusDisplayConfig(), configVersion: config.version)
        }

        var updatedDisplay = StatusDisplayConfig()
        let version = try mutateConfig { config in
            var display = config.statusDisplay ?? StatusDisplayConfig()
            display.items = StatusItemEntry.normalized(display.items)
            switch operation {
            case "set_enabled":
                guard let rawItem = args["item"]?.stringValue, let kind = StatusItemKind.parse(rawItem) else {
                    throw DeckToolError("상태 항목 이름(item: cpu, memory, disk, battery, uptime, load, netIn, netOut)이 올바르지 않습니다.")
                }
                guard let enabled = args["enabled"]?.boolValue else {
                    throw DeckToolError("켜기/끄기 여부(enabled: true/false)가 필요합니다.")
                }
                if let idx = display.items.firstIndex(where: { $0.item == kind }) {
                    display.items[idx].on = enabled
                }
            case "reorder":
                guard let rawItem = args["item"]?.stringValue, let kind = StatusItemKind.parse(rawItem) else {
                    throw DeckToolError("이동할 상태 항목 이름(item)이 올바르지 않습니다.")
                }
                guard let position = args["position"]?.intValue else {
                    throw DeckToolError("목표 순서(position, 0부터 시작)가 필요합니다.")
                }
                guard let from = display.items.firstIndex(where: { $0.item == kind }) else {
                    throw DeckToolError("상태 항목을 찾지 못했습니다: \(rawItem)")
                }
                let entry = display.items.remove(at: from)
                let clamped = min(max(position, 0), display.items.count)
                display.items.insert(entry, at: clamped)
            case "set_size":
                guard let rawSize = args["size"]?.stringValue else {
                    throw DeckToolError("크기(size: small 또는 large)가 필요합니다.")
                }
                display.size = try parseStatusSize(rawSize)
            case "set_items":
                guard let array = args["items"]?.arrayValue, !array.isEmpty else {
                    throw DeckToolError("상태 항목 목록(items)이 필요합니다.")
                }
                var entries: [StatusItemEntry] = []
                for element in array {
                    if let s = element.stringValue, let kind = StatusItemKind.parse(s) {
                        entries.append(.init(item: kind, on: true))
                    } else if let obj = element.objectValue,
                              let rawItem = obj["item"]?.stringValue,
                              let kind = StatusItemKind.parse(rawItem) {
                        entries.append(.init(item: kind, on: obj["on"]?.boolValue ?? true))
                    } else {
                        throw DeckToolError("상태 항목 형식이 올바르지 않습니다.")
                    }
                }
                display.items = StatusItemEntry.normalized(entries)
            case "reset":
                display.size = .small
                display.items = StatusItemKind.defaultEntries
            default:
                throw DeckToolError("지원하지 않는 상태 항목 작업입니다: \(operation)")
            }
            display.revision += 1
            config.statusDisplay = display
            updatedDisplay = display
        }

        return serializeStatusDisplay(updatedDisplay, configVersion: version)
    }

    // MARK: - 내부 도우미

    private func mutateConfig(_ edit: (inout DeckConfig) throws -> Void) throws -> Int {
        var config = try configStore.loadOrCreate()
        let base = config.version
        try edit(&config)
        do {
            try config.validate()
        } catch {
            throw DeckToolError("설정이 올바르지 않습니다: \(error)")
        }
        let version: Int
        do {
            version = try configStore.save(config, baseVersion: base)
        } catch ConfigStoreError.conflict {
            // 다른 요청과 겹쳤으면 최신 설정에서 한 번 다시 시도합니다.
            var retried = try configStore.loadOrCreate()
            let retryBase = retried.version
            try edit(&retried)
            version = try configStore.save(retried, baseVersion: retryBase)
        } catch ConfigStoreError.invalid(let message) {
            throw DeckToolError(message)
        }
        onConfigSaved(version)
        return version
    }

    private func resolvePage(in config: DeckConfig, query: String?) throws -> (Profile, Page) {
        guard let profile = config.defaultProfile else {
            throw DeckToolError("기본 프로필을 찾지 못했습니다.")
        }
        if let query, !query.isEmpty {
            guard let page = findPage(in: profile, query: query) else {
                throw DeckToolError("페이지를 찾지 못했습니다: \(query)")
            }
            return (profile, page)
        }
        guard let first = profile.pages.first else {
            throw DeckToolError("기본 프로필에 페이지가 없습니다.")
        }
        return (profile, first)
    }

    private func findPage(in profile: Profile, query: String) -> Page? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: q), let byId = profile.pages.first(where: { $0.id == uuid }) {
            return byId
        }
        if let exact = profile.pages.first(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }) {
            return exact
        }
        return profile.pages.first { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private func findFolder(in page: Page, query: String) -> Folder? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let folders = page.items.compactMap { item -> Folder? in
            if case .folder(let f) = item { return f } else { return nil }
        }
        if let uuid = UUID(uuidString: q), let byId = folders.first(where: { $0.id == uuid }) {
            return byId
        }
        return folders.first { $0.title.caseInsensitiveCompare(q) == .orderedSame }
            ?? folders.first { $0.title.localizedCaseInsensitiveContains(q) }
    }

    private enum ButtonLocation {
        case pinned(index: Int)
        case container(ItemContainer, pageName: String)
    }

    private struct LocatedButton {
        let button: DeckButton
        let location: ButtonLocation
    }

    private func locateButton(in config: DeckConfig, query: String, pageQuery: String?, pinnedOnly: Bool?) throws -> LocatedButton {
        let uuid = UUID(uuidString: query)
        func matches(_ b: DeckButton) -> Bool {
            if let uuid, b.id == uuid { return true }
            return b.title.caseInsensitiveCompare(query) == .orderedSame
        }
        func partialMatches(_ b: DeckButton) -> Bool {
            b.title.localizedCaseInsensitiveContains(query)
        }

        if pinnedOnly == true {
            if let idx = config.pinned.firstIndex(where: matches) ?? config.pinned.firstIndex(where: partialMatches) {
                return LocatedButton(button: config.pinned[idx], location: .pinned(index: idx))
            }
            throw DeckToolError("고정 버튼에서 '\(query)' 버튼을 찾지 못했습니다.")
        }

        guard let profile = config.defaultProfile else {
            throw DeckToolError("기본 프로필을 찾지 못했습니다.")
        }

        let searchPages: [Page]
        if let pageQuery, !pageQuery.isEmpty {
            guard let page = findPage(in: profile, query: pageQuery) else {
                throw DeckToolError("페이지를 찾지 못했습니다: \(pageQuery)")
            }
            searchPages = [page]
        } else {
            searchPages = profile.pages
        }

        var candidates: [LocatedButton] = []
        for page in searchPages {
            for item in page.items {
                switch item {
                case .button(let b) where matches(b):
                    candidates.append(LocatedButton(button: b, location: .container(ItemContainer(profileId: profile.id, pageId: page.id), pageName: page.name)))
                case .folder(let f):
                    for child in f.items {
                        if case .button(let b) = child, matches(b) {
                            candidates.append(LocatedButton(button: b, location: .container(ItemContainer(profileId: profile.id, pageId: page.id, folderId: f.id), pageName: "\(page.name) > \(f.title)")))
                        }
                    }
                default:
                    break
                }
            }
        }
        if pageQuery == nil, pinnedOnly != false {
            for (idx, b) in config.pinned.enumerated() where matches(b) {
                candidates.append(LocatedButton(button: b, location: .pinned(index: idx)))
            }
        }
        if candidates.count == 1 { return candidates[0] }
        if candidates.count > 1 {
            let places = candidates.map {
                switch $0.location {
                case .pinned: "고정 버튼"
                case .container(_, let pageName): pageName
                }
            }.joined(separator: ", ")
            throw DeckToolError("'\(query)' 버튼이 여러 곳에 있습니다(\(places)). pageNameOrId 또는 버튼 ID를 지정해 주세요.")
        }

        // 정확히 일치하는 항목이 없으면 부분 일치로 한 번 더 찾습니다.
        for page in searchPages {
            for item in page.items {
                if case .button(let b) = item, partialMatches(b) {
                    candidates.append(LocatedButton(button: b, location: .container(ItemContainer(profileId: profile.id, pageId: page.id), pageName: page.name)))
                }
            }
        }
        if candidates.count == 1 { return candidates[0] }
        if candidates.count > 1 {
            throw DeckToolError("'\(query)'와 비슷한 버튼이 여러 개 있습니다. 정확한 이름이나 ID를 지정해 주세요.")
        }
        throw DeckToolError("'\(query)' 버튼을 찾지 못했습니다.")
    }

    private func nextAvailableSlot(in items: [DeckItem]) -> Int {
        if let firstSpacer = items.firstIndex(where: { $0.isSpacer }) {
            return firstSpacer
        }
        return items.count
    }

    private func decodeAction(from value: JSONValue) throws -> Action {
        let data = try value.encodeData()
        do {
            let action = try JSONDecoder().decode(Action.self, from: data)
            try action.validate()
            return action
        } catch {
            throw DeckToolError("동작(action) 형식이 올바르지 않습니다: \(error)")
        }
    }

    private func parseColor(_ value: JSONValue?) throws -> Int? {
        guard let value, value != .null else { return nil }
        if let idx = value.intValue {
            guard (0..<Palette.colors.count).contains(idx) else {
                throw DeckToolError("색상 번호는 0부터 \(Palette.colors.count - 1)까지입니다.")
            }
            return idx
        }
        if let str = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let idx = Int(str), (0..<Palette.colors.count).contains(idx) { return idx }
            if let idx = Palette.names.firstIndex(of: str) { return idx }
            let aliases = ["gray": 0, "grey": 0, "indigo": 1, "blue": 2, "cyan": 3, "teal": 3,
                           "green": 4, "yellow": 5, "orange": 6, "red": 7, "pink": 8,
                           "purple": 9, "brown": 10, "graphite": 11, "black": 11]
            if let idx = aliases[str.lowercased()] { return idx }
        }
        throw DeckToolError("알 수 없는 색상입니다. 0~11 또는 색상 이름(\(Palette.names.joined(separator: ", ")))을 쓰세요.")
    }

    private func defaultColorIndex(for action: Action) -> Int {
        switch action {
        case .appOpen, .appQuit: 2
        case .openURL, .openPath: 3
        case .media: 8
        case .volume: 7
        case .shortcut, .appleScript, .shell, .sequence: 9
        case .hotkey, .text: 1
        case .system: 10
        case .page: 0
        }
    }

    private func parseIcon(type: String?, value: String?, fallbackAction: Action) throws -> Icon {
        let kind = type?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch kind {
        case nil, "":
            if let value, !value.isEmpty {
                if case .appOpen = fallbackAction, value.contains(".") { return .appIcon(bundleId: value) }
                if case .appQuit = fallbackAction, value.contains(".") { return .appIcon(bundleId: value) }
                return .symbol(value)
            }
            return inferredIcon(for: fallbackAction)
        case "symbol":
            let name = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .symbol(name.isEmpty ? "star.fill" : name)
        case "appicon", "app":
            let fallbackId: String? = switch fallbackAction {
            case .appOpen(let id), .appQuit(let id): id
            default: nil
            }
            guard let bundleId = (value?.isEmpty == false ? value : fallbackId), !bundleId.isEmpty else {
                throw DeckToolError("앱 아이콘(appIcon)에는 bundleId(iconValue)가 필요합니다.")
            }
            return .appIcon(bundleId: bundleId)
        case "none":
            return .none
        default:
            throw DeckToolError("지원하지 않는 아이콘 형식입니다(\(kind ?? "")). symbol, appIcon, none 중 하나를 쓰세요.")
        }
    }

    private func inferredIcon(for action: Action) -> Icon {
        switch action {
        case .appOpen(let id), .appQuit(let id): .appIcon(bundleId: id)
        case .hotkey: .symbol("command")
        case .text: .symbol("text.cursor")
        case .openURL: .symbol("globe")
        case .openPath: .symbol("folder.fill")
        case .media(.playPause): .symbol("playpause.fill")
        case .media(.next): .symbol("forward.fill")
        case .media(.previous): .symbol("backward.fill")
        case .volume(.toggleMute): .symbol("speaker.slash.fill")
        case .volume(.up): .symbol("speaker.wave.3.fill")
        case .volume(.down): .symbol("speaker.wave.1.fill")
        case .volume(.set): .symbol("speaker.wave.2.fill")
        case .shortcut: .symbol("bolt.fill")
        case .appleScript: .symbol("applescript")
        case .shell: .symbol("terminal")
        case .system(.lockScreen): .symbol("lock.fill")
        case .system(.screenshot): .symbol("camera.viewfinder")
        case .system(.missionControl): .symbol("rectangle.3.group")
        case .system(.showDesktop): .symbol("menubar.dock.rectangle")
        case .system(.sleepDisplay): .symbol("moon.fill")
        case .sequence: .symbol("square.stack.3d.up.fill")
        case .page: .symbol("arrow.right.square")
        }
    }

    private func parseStateBinding(_ value: JSONValue?) throws -> StateBinding? {
        guard let value, value != .null else { return nil }
        if let str = value.stringValue {
            switch str.lowercased() {
            case "muted": return .muted
            case "playing": return .playing
            default: throw DeckToolError("상태 연결(stateBinding)이 올바르지 않습니다.")
            }
        }
        guard let obj = value.objectValue, let type = obj["type"]?.stringValue else {
            throw DeckToolError("상태 연결(stateBinding)은 {type: 'muted'|'playing'|'appRunning', bundleId?: '...'} 형식입니다.")
        }
        switch type {
        case "muted": return .muted
        case "playing": return .playing
        case "appRunning":
            guard let id = obj["bundleId"]?.stringValue, !id.isEmpty else {
                throw DeckToolError("appRunning 상태 연결에는 bundleId가 필요합니다.")
            }
            return .appRunning(bundleId: id)
        default:
            throw DeckToolError("지원하지 않는 상태 연결입니다: \(type)")
        }
    }

    private func parseStatusSize(_ raw: String) throws -> StatusDisplaySize {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "small", "작게", "작은 아이콘": return .small
        case "large", "big", "크게", "큰 아이콘": return .large
        default: throw DeckToolError("상태 크기는 small 또는 large여야 합니다.")
        }
    }

    private func serializeStatusDisplay(_ display: StatusDisplayConfig, configVersion: Int) -> JSONValue {
        .object([
            "ok": .bool(true),
            "configVersion": .int(configVersion),
            "revision": .int(display.revision),
            "size": .string(display.size.rawValue),
            "sizeTitle": .string(display.size.title),
            "items": .array(display.items.enumerated().map { idx, e in
                .object([
                    "index": .int(idx),
                    "item": .string(e.item.rawValue),
                    "title": .string(e.item.title),
                    "on": .bool(e.on)
                ])
            })
        ])
    }

    private func serializeItem(_ item: DeckItem, slot: Int) -> JSONValue {
        switch item {
        case .button(let b):
            return serializeButton(b, slot: slot)
        case .folder(let f):
            return .object([
                "kind": .string("folder"),
                "slot": .int(slot),
                "id": .string(f.id.uuidString),
                "title": .string(f.title),
                "items": .array(f.items.enumerated().map { serializeItem($1, slot: $0) })
            ])
        case .spacer(let id):
            return .object(["kind": .string("spacer"), "slot": .int(slot), "id": .string(id.uuidString)])
        }
    }

    private func serializeButton(_ b: DeckButton, slot: Int?) -> JSONValue {
        var obj: [String: JSONValue] = [
            "kind": .string("button"),
            "id": .string(b.id.uuidString),
            "title": .string(b.title),
            "colorIndex": .int(b.style.colorIndex),
            "colorName": .string(Palette.names[((b.style.colorIndex % Palette.names.count) + Palette.names.count) % Palette.names.count]),
            "icon": serializeIcon(b.icon),
            "action": (try? JSONValue.fromEncodable(b.action)) ?? .null
        ]
        if let slot { obj["slot"] = .int(slot) }
        if let binding = b.stateBinding {
            obj["stateBinding"] = (try? JSONValue.fromEncodable(binding)) ?? .null
        }
        return .object(obj)
    }

    private func serializeIcon(_ icon: Icon) -> JSONValue {
        switch icon {
        case .none: .object(["type": .string("none")])
        case .symbol(let name): .object(["type": .string("symbol"), "value": .string(name)])
        case .appIcon(let id): .object(["type": .string("appIcon"), "value": .string(id)])
        case .image(let sha): .object(["type": .string("image"), "value": .string(sha)])
        }
    }
}
