import Foundation

public struct DeckToolError: Error, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Claude Code(MCP)에서 맥 에이전트의 버튼, 페이지, 고정 버튼, 상태 표시줄 항목을 조회/추가/편집/삭제하는 서비스
public final class DeckToolService: Sendable {
    let configStore: ConfigStore
    let appsProvider: @Sendable () -> [AppInfo]
    let shortcutsProvider: @Sendable () async -> [String]
    let onConfigSaved: @Sendable (Int) -> Void
    let culpritStatusProvider: @Sendable () -> CulpritStatus?
    /// 맥 에이전트 연결점(즉시 실행, 맥 정보, 연결 상태 등)
    let host: AgentHostHooks
    /// 이용 기록(맥 에이전트에서만 있음)
    let usageTracker: UsageTracker?
    /// 맥 에이전트 전용 설정(agent-settings.json). 없으면 설정 폴더의 파일을 씁니다.
    let agentSettings: AgentSettingsStore

    public init(configStore: ConfigStore,
                appsProvider: @escaping @Sendable () -> [AppInfo] = { [] },
                shortcutsProvider: @escaping @Sendable () async -> [String] = { [] },
                onConfigSaved: @escaping @Sendable (Int) -> Void = { _ in },
                culpritStatusProvider: @escaping @Sendable () -> CulpritStatus? = { nil },
                host: AgentHostHooks = AgentHostHooks(),
                usageTracker: UsageTracker? = nil,
                agentSettings: AgentSettingsStore? = nil) {
        self.configStore = configStore
        self.appsProvider = appsProvider
        self.shortcutsProvider = shortcutsProvider
        self.onConfigSaved = onConfigSaved
        self.culpritStatusProvider = culpritStatusProvider
        self.host = host
        self.usageTracker = usageTracker
        self.agentSettings = agentSettings ?? AgentSettingsStore.defaultStore(directory: configStore.directory)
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

    public func listButtons(pageNameOrId: String?, pinnedOnly: Bool = false, profileNameOrId: String? = nil) throws -> JSONValue {
        let config = try configStore.loadOrCreate()
        if pinnedOnly {
            return .object([
                "pinned": .array(config.pinned.enumerated().map { serializeButton($1, slot: $0) })
            ])
        }
        let profile = try findProfile(in: config, query: profileNameOrId)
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
        let button = try buildButton(from: args)
        var placed = PlacedButton(slot: 0, location: "고정 버튼")
        let version = try mutateConfig { config in
            placed = try placeButton(button, args: args, profileQuery: args["profileNameOrId"]?.stringValue, in: &config)
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "location": .string(placed.location),
            "slot": .int(placed.slot),
            "button": serializeButton(button, slot: placed.slot)
        ])
    }

    struct PlacedButton {
        var slot: Int
        var location: String
    }

    /// 추가 도구 인자에서 버튼을 만듭니다(저장하지 않음).
    func buildButton(from args: [String: JSONValue]) throws -> DeckButton {
        guard let title = args["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            throw DeckToolError("버튼 이름(title)이 필요합니다.")
        }
        let live = try parseLive(args["live"])
        let action: Action
        if let actionValue = args["action"] {
            action = try decodeAction(from: actionValue)
        } else if let fallback = live.flatMap({ liveFallbackAction(for: $0) }) {
            // AI 작업 상태와 켜짐 상태는 예전 아이패드용 기본 동작을 채웁니다.
            action = fallback
        } else {
            throw DeckToolError("동작(action) 객체가 필요합니다. 실시간 표시가 AI 작업 상태(ai)나 켜짐 상태(toggle)이면 생략할 수 있습니다.")
        }
        let colorIndex = try parseColor(args["color"]) ?? defaultColorIndex(for: action)
        var icon = try parseIcon(type: args["iconType"]?.stringValue,
                                 value: args["iconValue"]?.stringValue,
                                 fallbackAction: action)
        if args["iconType"] == nil, args["iconValue"] == nil, let live {
            icon = .symbol(liveSymbol(for: live))
        }
        let stateBinding = try parseStateBinding(args["stateBinding"])
        return DeckButton(title: title, icon: icon, style: ButtonStyle(colorIndex: colorIndex),
                          action: action, stateBinding: stateBinding, live: live)
    }

    /// 실시간 표시 JSON을 읽습니다. {kind: {type, ...}, intervalSec} 또는 평면 {type, shell, name, source, project, toggle, intervalSec}를 받습니다.
    func parseLive(_ value: JSONValue?) throws -> LiveSource? {
        guard let value, value != .null else { return nil }
        guard let obj = value.objectValue else {
            throw DeckToolError("실시간 표시(live)는 객체입니다. 예: {type:'command', shell:'date +%H:%M', intervalSec:60}")
        }
        let kindObj = obj["kind"]?.objectValue ?? obj
        guard let type = kindObj["type"]?.stringValue else {
            throw DeckToolError("실시간 표시(live)에 type(command, shortcut, ai, toggle)이 필요합니다.")
        }
        let kind: LiveKind
        switch type {
        case "command":
            let shell = (kindObj["shell"]?.stringValue ?? kindObj["command"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !shell.isEmpty else { throw DeckToolError("실시간 표시 command에는 비어 있지 않은 shell(셸 명령)이 필요합니다.") }
            kind = .command(shell: shell)
        case "shortcut":
            let name = (kindObj["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw DeckToolError("실시간 표시 shortcut에는 단축어 이름(name)이 필요합니다.") }
            kind = .shortcut(name: name)
        case "ai":
            let raw = kindObj["source"]?.stringValue ?? "any"
            guard let source = AISource(rawValue: raw) else {
                throw DeckToolError("실시간 표시 ai의 source는 claudeCode, naby, any 가운데 하나입니다: \(raw)")
            }
            let project = kindObj["project"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            kind = .aiSessions(source: source, project: (project?.isEmpty ?? true) ? nil : project)
        case "toggle":
            let raw = kindObj["toggle"]?.stringValue ?? kindObj["name"]?.stringValue ?? ""
            guard let toggle = ToggleKind(rawValue: raw) else {
                throw DeckToolError("실시간 표시 toggle은 micMute, camera, wifi 가운데 하나입니다: \(raw)")
            }
            kind = .toggle(toggle)
        default:
            throw DeckToolError("지원하지 않는 실시간 표시 종류입니다: \(type). command, shortcut, ai, toggle을 쓸 수 있습니다.")
        }
        let interval = obj["intervalSec"]?.intValue ?? kindObj["intervalSec"]?.intValue
        var live = LiveSource(kind: kind)
        if live.isPeriodic {
            live.intervalSec = min(max(interval ?? LiveSource.defaultIntervalSec, LiveSource.intervalRange.lowerBound),
                                   LiveSource.intervalRange.upperBound)
        }
        return live
    }

    /// 예전 아이패드에서 누를 때 쓸 기본 동작(AI 작업 상태, 켜짐 상태)
    func liveFallbackAction(for live: LiveSource) -> Action? {
        live.fallbackAction(nabyBundleId: host.nabyBundleId?())
    }

    func liveSymbol(for live: LiveSource) -> String {
        switch live.kind {
        case .command: "terminal"
        case .shortcut: "square.stack.3d.up"
        case .aiSessions: "sparkles"
        case .toggle(let t): t.symbol
        }
    }

    /// 인자(pinned, pageNameOrId, folderNameOrId, slot)에 따라 버튼을 설정에 배치합니다.
    func placeButton(_ button: DeckButton, args: [String: JSONValue], profileQuery: String?,
                             in config: inout DeckConfig) throws -> PlacedButton {
        let slot = args["slot"]?.intValue
        if args["pinned"]?.boolValue ?? false {
            guard config.pinned.count < DeckConfig.maxPinned else {
                throw DeckToolError("고정 버튼은 최대 \(DeckConfig.maxPinned)개까지 둘 수 있습니다.")
            }
            let index = slot.map { min(max($0, 0), config.pinned.count) } ?? config.pinned.count
            config.pinned.insert(button, at: index)
            return PlacedButton(slot: index, location: "고정 버튼")
        }
        let (profile, page) = try resolvePage(in: config, query: args["pageNameOrId"]?.stringValue, profileQuery: profileQuery)
        var targetPageName = page.name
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
        return PlacedButton(slot: targetSlot, location: targetPageName)
    }

    public func updateButton(args: [String: JSONValue]) throws -> JSONValue {
        var updatedButton: DeckButton?
        var locationDesc = ""
        let version = try mutateConfig { config in
            (updatedButton, locationDesc) = try applyUpdate(args, profileQuery: args["profileNameOrId"]?.stringValue, in: &config)
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "location": .string(locationDesc),
            "button": updatedButton.map { serializeButton($0, slot: nil) } ?? .null
        ])
    }

    /// 버튼 수정을 설정에 적용합니다(저장하지 않음). 일괄 작업에서도 씁니다.
    func applyUpdate(_ args: [String: JSONValue], profileQuery: String?, in config: inout DeckConfig) throws -> (DeckButton, String) {
        guard let query = args["buttonIdOrTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            throw DeckToolError("수정할 버튼의 ID 또는 이름(buttonIdOrTitle)이 필요합니다.")
        }
        let match = try locateButton(in: config, query: query, pageQuery: args["pageNameOrId"]?.stringValue,
                                     pinnedOnly: args["pinned"]?.boolValue, profileQuery: profileQuery)
        var button = match.button
        if let newTitle = args["newTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !newTitle.isEmpty {
            button.title = newTitle
        }
        if let actionValue = args["action"] {
            button.action = try decodeAction(from: actionValue)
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
        if args["clearLive"]?.boolValue == true {
            button.live = nil
        } else if args["live"] != nil {
            button.live = try parseLive(args["live"])
        }

        switch match.location {
        case .pinned(let idx):
            config.pinned[idx] = button
            if let newSlot = args["newSlot"]?.intValue {
                let clamped = min(max(newSlot, 0), max(0, config.pinned.count - 1))
                config.pinned.remove(at: idx)
                config.pinned.insert(button, at: clamped)
            }
            return (button, "고정 버튼")
        case .container(let container, let pageName):
            config.replaceItem(.button(button), in: container)
            if let newSlot = args["newSlot"]?.intValue {
                guard newSlot >= 0 else { throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.") }
                config.moveItem(id: button.id, toSlot: newSlot, in: container)
            }
            return (button, pageName)
        }
    }

    public func deleteButton(args: [String: JSONValue]) throws -> JSONValue {
        var deleted: DeckButton?
        var locationDesc = ""
        let version = try mutateConfig { config in
            (deleted, locationDesc) = try applyDelete(args, profileQuery: args["profileNameOrId"]?.stringValue, in: &config)
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "deletedId": .string(deleted?.id.uuidString ?? ""),
            "deletedTitle": .string(deleted?.title ?? ""),
            "location": .string(locationDesc)
        ])
    }

    /// 버튼 삭제를 설정에 적용합니다(저장하지 않음).
    func applyDelete(_ args: [String: JSONValue], profileQuery: String?, in config: inout DeckConfig) throws -> (DeckButton, String) {
        guard let query = args["buttonIdOrTitle"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !query.isEmpty else {
            throw DeckToolError("삭제할 버튼의 ID 또는 이름(buttonIdOrTitle)이 필요합니다.")
        }
        let match = try locateButton(in: config, query: query, pageQuery: args["pageNameOrId"]?.stringValue,
                                     pinnedOnly: args["pinned"]?.boolValue, profileQuery: profileQuery)
        switch match.location {
        case .pinned(let idx):
            config.pinned.remove(at: idx)
            return (match.button, "고정 버튼")
        case .container(let container, let pageName):
            config.removeItem(id: match.button.id, in: container)
            return (match.button, pageName)
        }
    }

    // MARK: - 페이지 관리

    public func managePage(args: [String: JSONValue]) throws -> JSONValue {
        guard let operation = args["operation"]?.stringValue else {
            throw DeckToolError("작업 종류(operation: add, rename, delete, move, duplicate, copy_items)가 필요합니다.")
        }
        if operation == "copy_items" {
            var outcome = (from: "", to: "", count: 0)
            let version = try mutateConfig { config in outcome = try copyPageItems(args: args, in: &config) }
            return .object([
                "ok": .bool(true), "configVersion": .int(version), "operation": .string(operation),
                "from": .string(outcome.from), "to": .string(outcome.to), "copiedCount": .int(outcome.count)
            ])
        }
        var affectedPage: Page?
        var pageIndex: Int?
        var profileName = ""

        let version = try mutateConfig { config in
            var profile = try findProfile(in: config, query: args["profileNameOrId"]?.stringValue)
            profileName = profile.name
            defer {
                pageIndex = affectedPage.flatMap { p in
                    config.profiles.first { $0.id == profile.id }?.pages.firstIndex { $0.id == p.id }
                }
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
            case "move":
                guard let pageQuery = args["pageNameOrId"]?.stringValue,
                      let page = findPage(in: profile, query: pageQuery),
                      let from = profile.pages.firstIndex(where: { $0.id == page.id }) else {
                    throw DeckToolError("옮길 페이지를 찾지 못했습니다.")
                }
                guard let position = args["position"]?.intValue else {
                    throw DeckToolError("옮길 위치(position, 0부터 시작)가 필요합니다.")
                }
                let target = min(max(position, 0), profile.pages.count - 1)
                // movePages는 옮기기 전 기준 위치를 받으므로, 뒤로 옮길 때는 1을 더합니다.
                config.movePages(in: profile.id, from: IndexSet(integer: from), to: target > from ? target + 1 : target)
                affectedPage = page
            case "duplicate":
                let (targetProfile, copy) = try duplicatePage(args: args, in: &config)
                profile = targetProfile
                profileName = targetProfile.name
                affectedPage = copy
            default:
                throw DeckToolError("지원하지 않는 페이지 작업입니다: \(operation). add, rename, delete, move, duplicate, copy_items 중 하나를 써 주세요.")
            }
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "operation": .string(operation),
            "profileName": .string(profileName),
            "pageIndex": pageIndex.map(JSONValue.int) ?? .null,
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

    // MARK: - 원인 앱 표시

    public func manageCulpritApps(args: [String: JSONValue]) throws -> JSONValue {
        let operation = (args["operation"]?.stringValue ?? "get").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch operation {
        case "get", "list":
            let config = try configStore.loadOrCreate()
            return serializeCulpritConfig(config.culpritApps ?? CulpritAppsConfig(), configVersion: config.version)
        case "current", "status":
            let config = try configStore.loadOrCreate()
            let settings = config.culpritApps ?? CulpritAppsConfig()
            var result = serializeCulpritConfig(settings, configVersion: config.version).objectValue ?? [:]
            guard let status = culpritStatusProvider() else {
                result["available"] = .bool(false)
                result["message"] = .string("맥 에이전트가 실행 중일 때만 지금 원인 앱을 확인할 수 있습니다.")
                result["culprits"] = .array([])
                return .object(result)
            }
            result["available"] = .bool(true)
            result["alerting"] = .array(status.alerting.map { .string($0.rawValue) })
            func opt(_ v: String?) -> JSONValue { v.map(JSONValue.string) ?? .null }
            result["culprits"] = .array(status.culprits.map { c in
                .object([
                    "type": .string(c.isProgram ? "program" : "app"),
                    "bundleId": opt(c.bundleId),
                    "name": .string(c.name),
                    "program": opt(c.program),
                    "kinds": .array(c.kinds.map { .string($0.rawValue) }),
                    "badge": .string(c.badgeText),
                    "explanation": .string(c.explanation)
                ])
            })
            result["candidates"] = .object(Dictionary(uniqueKeysWithValues: status.candidates.map { kind, src in
                (kind.rawValue, JSONValue.object(["bundleId": opt(src.bundleId), "name": .string(src.name), "program": opt(src.program)]))
            }))
            result["topApps"] = .array(status.topApps.map { u in
                .object([
                    "type": .string(u.isProgram ? "program" : "app"),
                    "bundleId": opt(u.bundleId),
                    "name": .string(u.name),
                    "cpuPercent": .double(u.cpuPercent),
                    "memoryMB": .int(Int(u.memoryBytes / 1_048_576)),
                    "processCount": .int(u.processCount),
                    "cpuProgram": opt(u.cpuProgram),
                    "memoryProgram": opt(u.memoryProgram)
                ])
            })
            result["topProcesses"] = .array(status.topProcesses.map { p in
                .object([
                    "name": .string(p.name),
                    "pid": .int(Int(p.pid)),
                    "ownerBundleId": opt(p.ownerBundleId),
                    "ownerName": opt(p.ownerName),
                    "insideApp": .bool(p.insideApp),
                    "cpuPercent": .double(p.cpuPercent),
                    "memoryMB": .int(Int(p.memoryBytes / 1_048_576))
                ])
            })
            if let ms = status.readCostMs { result["processReadMs"] = .double(ms) }
            if let s = status.stats {
                var stats: [String: JSONValue] = ["cpuPercent": .double((s.cpu * 10).rounded() / 10)]
                if s.memTotal > 0 { stats["memoryPercent"] = .double((Double(s.memUsed) / Double(s.memTotal) * 1000).rounded() / 10) }
                if let l = s.load1, let cores = s.cpuCores, cores > 0 {
                    stats["load1"] = .double((l * 100).rounded() / 100)
                    stats["loadPerCore"] = .double((l / Double(cores) * 100).rounded() / 100)
                }
                result["stats"] = .object(stats)
            }
            if status.culprits.isEmpty {
                result["message"] = .string(status.alerting.isEmpty
                    ? "지금은 주의 단계인 항목이 없어 표시 중인 원인 앱이 없습니다."
                    : "주의 단계인 항목이 있지만 진입 대기 시간이 지나지 않았거나, 1위 묶음이 전체 사용량의 최소 비율(minSharePercent)에 못 미쳐 원인을 정하지 않았습니다.")
            }
            return .object(result)
        case "set", "update":
            var updated = CulpritAppsConfig()
            let version = try mutateConfig { config in
                var c = config.culpritApps ?? CulpritAppsConfig()
                var changed = false
                if let v = args["enabled"] {
                    guard let b = v.boolValue else { throw DeckToolError("enabled는 true 또는 false여야 합니다.") }
                    c.enabled = b
                    changed = true
                }
                if let v = args["kinds"] {
                    let raws: [String]
                    if let array = v.arrayValue {
                        raws = array.compactMap(\.stringValue)
                    } else if let s = v.stringValue {
                        raws = s.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
                    } else {
                        throw DeckToolError("kinds는 항목 이름 배열이어야 합니다(cpu, load, memory).")
                    }
                    var kinds: [StatusItemKind] = []
                    for raw in raws {
                        guard let kind = StatusItemKind.parse(raw), CulpritAppsConfig.supportedKinds.contains(kind) else {
                            throw DeckToolError("원인 앱 대상 항목은 cpu, load, memory만 고를 수 있습니다: \(raw)")
                        }
                        kinds.append(kind)
                    }
                    c.kinds = CulpritAppsConfig.normalizedKinds(kinds)
                    changed = true
                }
                func number(_ key: String, _ range: ClosedRange<Double>, _ label: String) throws -> Double? {
                    guard let v = args[key] else { return nil }
                    guard let d = v.doubleValue ?? v.stringValue.flatMap(Double.init) else {
                        throw DeckToolError("\(label)(\(key))은 숫자여야 합니다.")
                    }
                    guard range.contains(d) else {
                        throw DeckToolError("\(label)(\(key))은 \(Self.format(range.lowerBound))~\(Self.format(range.upperBound)) 사이여야 합니다.")
                    }
                    changed = true
                    return d
                }
                if let d = try number("cpuPercent", 1...100, "CPU 주의 기준") { c.cpuPercent = d }
                if let d = try number("loadPerCore", 0.1...10, "부하 주의 기준") { c.loadPerCore = d }
                if let d = try number("memoryPercent", 1...100, "메모리 주의 기준") { c.memoryPercent = d }
                if let d = try number("enterDelaySec", 0...600, "진입 대기 시간") { c.enterDelaySec = d }
                if let d = try number("exitDelaySec", 0...600, "해제 대기 시간") { c.exitDelaySec = d }
                if let d = try number("minSharePercent", 1...100, "원인 최소 비율") { c.minSharePercent = d }
                guard changed else {
                    throw DeckToolError("바꿀 값이 없습니다. enabled, kinds, cpuPercent, loadPerCore, memoryPercent, enterDelaySec, exitDelaySec, minSharePercent 중 하나 이상을 넣어 주세요.")
                }
                config.culpritApps = c
                updated = c
            }
            return serializeCulpritConfig(updated, configVersion: version)
        case "reset":
            let version = try mutateConfig { $0.culpritApps = CulpritAppsConfig() }
            return serializeCulpritConfig(CulpritAppsConfig(), configVersion: version)
        case "list_exclusions", "add_exclusions", "remove_exclusions", "reset_exclusions":
            return try manageCulpritExclusions(operation: operation, args: args)
        default:
            throw DeckToolError("지원하지 않는 원인 앱 작업입니다: \(operation). get, set, reset, current, list_exclusions, add_exclusions, remove_exclusions, reset_exclusions 중 하나를 써 주세요.")
        }
    }

    func serializeExclusions(_ e: CulpritExclusions) -> JSONValue {
        .object([
            "ok": .bool(true),
            "programs": .array(e.effectivePrograms.sorted().map(JSONValue.string)),
            "programsCustomized": .bool(e.programs != nil),
            "defaultPrograms": .array(CulpritFinder.ignoredSystemPrograms.sorted().map(JSONValue.string)),
            "apps": .array(e.apps.map(JSONValue.string)),
            "builtinExcludedApps": .array(UsageTracker.excluded.sorted().map(JSONValue.string)),
            "note": .string("programs는 부모 앱이 없어도 원인으로 보지 않는 프로그램(실행 파일 이름), apps는 원인으로 보지 않는 앱(그 앱에서 띄운 프로그램 포함)입니다. 맥 에이전트 설정 파일(agent-settings.json)에 저장하고 바로 적용합니다.")
        ])
    }

    func manageCulpritExclusions(operation: String, args: [String: JSONValue]) throws -> JSONValue {
        if operation == "list_exclusions" { return serializeExclusions(agentSettings.load().culprit) }
        let programs = stringList(args["programs"])
        let apps = stringList(args["bundleIds"])
        if operation != "reset_exclusions", programs.isEmpty, apps.isEmpty {
            throw DeckToolError("제외 목록에 넣거나 뺄 프로그램 이름(programs) 또는 앱 bundleId(bundleIds)가 필요합니다.")
        }
        let settings = try agentSettings.update { s in
            switch operation {
            case "add_exclusions":
                var current = s.culprit.programs ?? CulpritFinder.ignoredSystemPrograms.sorted()
                current += programs.filter { !current.contains($0) }
                if !programs.isEmpty { s.culprit.programs = current }
                s.culprit.apps += apps.filter { !s.culprit.apps.contains($0) }
            case "remove_exclusions":
                if !programs.isEmpty {
                    s.culprit.programs = (s.culprit.programs ?? CulpritFinder.ignoredSystemPrograms.sorted()).filter { !programs.contains($0) }
                }
                let builtin = apps.filter { UsageTracker.excluded.contains($0) }
                guard builtin.isEmpty else {
                    throw DeckToolError("기본 제외 앱은 뺄 수 없습니다: \(builtin.joined(separator: ", "))")
                }
                s.culprit.apps.removeAll { apps.contains($0) }
            default:
                s.culprit = CulpritExclusions()
            }
        }
        host.onAgentSettingsChanged?(settings)
        var result = serializeExclusions(settings.culprit).objectValue ?? [:]
        result["operation"] = .string(operation)
        return .object(result)
    }

    static func format(_ d: Double) -> String {
        d == d.rounded() ? String(Int(d)) : String(d)
    }

    func serializeCulpritConfig(_ c: CulpritAppsConfig, configVersion: Int) -> JSONValue {
        .object([
            "ok": .bool(true),
            "configVersion": .int(configVersion),
            "enabled": .bool(c.enabled),
            "kinds": .array(c.kinds.map { .string($0.rawValue) }),
            "cpuPercent": .double(c.cpuPercent),
            "loadPerCore": .double(c.loadPerCore),
            "memoryPercent": .double(c.memoryPercent),
            "enterDelaySec": .double(c.enterDelaySec),
            "exitDelaySec": .double(c.exitDelaySec),
            "minSharePercent": .double(c.minSharePercent)
        ])
    }

    // MARK: - 내부 도우미

    func mutateConfig(source: String = "Claude Code", restoredFrom: Int? = nil,
                      _ edit: (inout DeckConfig) throws -> Void) throws -> Int {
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
            version = try configStore.save(config, baseVersion: base, source: source, restoredFrom: restoredFrom)
        } catch ConfigStoreError.conflict {
            // 다른 요청과 겹쳤으면 최신 설정에서 한 번 다시 시도합니다.
            var retried = try configStore.loadOrCreate()
            let retryBase = retried.version
            try edit(&retried)
            version = try configStore.save(retried, baseVersion: retryBase, source: source, restoredFrom: restoredFrom)
        } catch ConfigStoreError.invalid(let message) {
            throw DeckToolError(message)
        }
        onConfigSaved(version)
        return version
    }

    /// 프로필 찾기: UUID → 이름 일치(대소문자 무시) → 연결 앱 bundleId 일치 → 이름 일부 일치. 비우면 기본 프로필입니다.
    func findProfile(in config: DeckConfig, query: String?) throws -> Profile {
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if q.isEmpty {
            guard let profile = config.defaultProfile else {
                throw DeckToolError("기본 프로필을 찾지 못했습니다.")
            }
            return profile
        }
        if let uuid = UUID(uuidString: q), let byId = config.profiles.first(where: { $0.id == uuid }) {
            return byId
        }
        if let exact = config.profiles.first(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }) {
            return exact
        }
        if let byApp = config.profiles.first(where: { $0.bundleIds.contains(q) }) {
            return byApp
        }
        if let partial = config.profiles.first(where: { $0.name.localizedCaseInsensitiveContains(q) }) {
            return partial
        }
        throw DeckToolError("프로필을 찾지 못했습니다: \(q)")
    }

    func resolvePage(in config: DeckConfig, query: String?, profileQuery: String? = nil) throws -> (Profile, Page) {
        let profile = try findProfile(in: config, query: profileQuery)
        if let query, !query.isEmpty {
            guard let page = findPage(in: profile, query: query) else {
                throw DeckToolError("페이지를 찾지 못했습니다: \(query)")
            }
            return (profile, page)
        }
        guard let first = profile.pages.first else {
            throw DeckToolError("'\(profile.name)' 프로필에 페이지가 없습니다.")
        }
        return (profile, first)
    }

    func findPage(in profile: Profile, query: String) -> Page? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: q), let byId = profile.pages.first(where: { $0.id == uuid }) {
            return byId
        }
        if let exact = profile.pages.first(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }) {
            return exact
        }
        return profile.pages.first { $0.name.localizedCaseInsensitiveContains(q) }
    }

    func findFolder(in page: Page, query: String) -> Folder? {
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

    enum ButtonLocation {
        case pinned(index: Int)
        case container(ItemContainer, pageName: String)
    }

    struct LocatedButton {
        let button: DeckButton
        let location: ButtonLocation
    }

    func locateButton(in config: DeckConfig, query: String, pageQuery: String?, pinnedOnly: Bool?,
                              profileQuery: String? = nil) throws -> LocatedButton {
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

        let profile = try findProfile(in: config, query: profileQuery)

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

    func nextAvailableSlot(in items: [DeckItem]) -> Int {
        if let firstSpacer = items.firstIndex(where: { $0.isSpacer }) {
            return firstSpacer
        }
        return items.count
    }

    func decodeAction(from value: JSONValue) throws -> Action {
        let data = try value.encodeData()
        do {
            let action = try JSONDecoder().decode(Action.self, from: data)
            try action.validate()
            return action
        } catch {
            throw DeckToolError("동작(action) 형식이 올바르지 않습니다: \(error)")
        }
    }

    func parseColor(_ value: JSONValue?) throws -> Int? {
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

    func defaultColorIndex(for action: Action) -> Int {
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

    func parseIcon(type: String?, value: String?, fallbackAction: Action) throws -> Icon {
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

    func inferredIcon(for action: Action) -> Icon {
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

    func parseStateBinding(_ value: JSONValue?) throws -> StateBinding? {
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

    func parseStatusSize(_ raw: String) throws -> StatusDisplaySize {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "small", "작게", "작은 아이콘": return .small
        case "large", "big", "크게", "큰 아이콘": return .large
        default: throw DeckToolError("상태 크기는 small 또는 large여야 합니다.")
        }
    }

    func serializeStatusDisplay(_ display: StatusDisplayConfig, configVersion: Int) -> JSONValue {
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

    func serializeItem(_ item: DeckItem, slot: Int) -> JSONValue {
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

    func serializeButton(_ b: DeckButton, slot: Int?) -> JSONValue {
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
        if let live = b.live {
            obj["live"] = (try? JSONValue.fromEncodable(live)) ?? .null
        }
        return .object(obj)
    }

    func serializeIcon(_ icon: Icon) -> JSONValue {
        switch icon {
        case .none: .object(["type": .string("none")])
        case .symbol(let name): .object(["type": .string("symbol"), "value": .string(name)])
        case .appIcon(let id): .object(["type": .string("appIcon"), "value": .string(id)])
        case .image(let sha): .object(["type": .string("image"), "value": .string(sha)])
        }
    }
}

// MARK: - 프로필, 앱별 버튼 묶음, 버튼 이동, 폴더, 일괄 추가, 동작 설명, 설정 내보내기

extension DeckToolService {
    // MARK: 프로필 관리

    public func manageProfile(args: [String: JSONValue]) throws -> JSONValue {
        guard let operation = args["operation"]?.stringValue else {
            throw DeckToolError("작업 종류(operation: list, add, rename, delete, set_apps, add_apps, remove_apps, set_auto_switch)가 필요합니다.")
        }
        if operation == "list" {
            let config = try configStore.loadOrCreate()
            return .object([
                "configVersion": .int(config.version),
                "autoSwitch": .bool(config.autoSwitch),
                "profiles": .array(config.profiles.map { serializeProfile($0, in: config) })
            ])
        }

        var affectedId: UUID?
        var deletedName: String?
        let version = try mutateConfig { config in
            switch operation {
            case "add":
                guard let name = args["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else {
                    throw DeckToolError("추가할 프로필 이름(name)이 필요합니다.")
                }
                guard !config.profiles.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw DeckToolError("같은 이름의 프로필이 이미 있습니다: \(name)")
                }
                let bundleIds = normalizedBundleIds(args["bundleIds"])
                try checkBundleConflicts(bundleIds, excluding: nil, in: config)
                let pageName = nonEmpty(args["pageName"]?.stringValue) ?? "버튼"
                let symbol = nonEmpty(args["symbol"]?.stringValue) ?? "square.grid.2x2"
                let profile = Profile(name: name, bundleIds: bundleIds,
                                      pages: [Page(name: pageName, symbol: symbol, items: [])])
                config.profiles.append(profile)
                affectedId = profile.id
            case "rename":
                let profile = try findProfile(in: config, query: try requiredProfileQuery(args))
                guard let name = args["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else {
                    throw DeckToolError("새 프로필 이름(name)이 필요합니다.")
                }
                guard !config.profiles.contains(where: { $0.id != profile.id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw DeckToolError("같은 이름의 프로필이 이미 있습니다: \(name)")
                }
                config.updateProfile(profile.id) { $0.name = name }
                affectedId = profile.id
            case "delete":
                let profile = try findProfile(in: config, query: try requiredProfileQuery(args))
                guard profile.id != config.defaultProfileId else {
                    throw DeckToolError("기본 프로필은 삭제할 수 없습니다.")
                }
                config.removeProfile(profile.id)
                deletedName = profile.name
            case "set_apps", "add_apps", "remove_apps":
                let profile = try findProfile(in: config, query: try requiredProfileQuery(args))
                guard profile.id != config.defaultProfileId else {
                    throw DeckToolError("기본 프로필에는 앱을 연결할 수 없습니다. 앱별 프로필을 따로 만들어 주세요.")
                }
                guard args["bundleIds"]?.arrayValue != nil else {
                    throw DeckToolError("앱 bundleId 목록(bundleIds)이 필요합니다.")
                }
                let ids = normalizedBundleIds(args["bundleIds"])
                var newIds: [String]
                switch operation {
                case "set_apps": newIds = ids
                case "add_apps": newIds = profile.bundleIds + ids.filter { !profile.bundleIds.contains($0) }
                default: newIds = profile.bundleIds.filter { !ids.contains($0) }
                }
                if operation != "remove_apps" {
                    try checkBundleConflicts(newIds, excluding: profile.id, in: config)
                }
                config.updateProfile(profile.id) { $0.bundleIds = newIds }
                affectedId = profile.id
            case "set_auto_switch":
                guard let enabled = args["enabled"]?.boolValue else {
                    throw DeckToolError("자동 전환 여부(enabled: true/false)가 필요합니다.")
                }
                config.autoSwitch = enabled
            default:
                throw DeckToolError("지원하지 않는 프로필 작업입니다: \(operation)")
            }
        }

        let config = try configStore.loadOrCreate()
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "configVersion": .int(version),
            "operation": .string(operation),
            "autoSwitch": .bool(config.autoSwitch)
        ]
        if let affectedId, let profile = config.profiles.first(where: { $0.id == affectedId }) {
            result["profile"] = serializeProfile(profile, in: config)
        }
        if let deletedName { result["deletedName"] = .string(deletedName) }
        return .object(result)
    }

    func requiredProfileQuery(_ args: [String: JSONValue]) throws -> String {
        guard let q = nonEmpty(args["profileNameOrId"]?.stringValue) else {
            throw DeckToolError("대상 프로필 이름 또는 ID(profileNameOrId)가 필요합니다.")
        }
        return q
    }

    func nonEmpty(_ value: String?) -> String? {
        guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
        return v
    }

    func normalizedBundleIds(_ value: JSONValue?) -> [String] {
        var seen = Set<String>()
        return (value?.arrayValue ?? []).compactMap { nonEmpty($0.stringValue) }.filter { seen.insert($0).inserted }
    }

    /// 다른 앱별(기본이 아닌) 프로필에 이미 연결된 앱이면 거절합니다.
    func checkBundleConflicts(_ bundleIds: [String], excluding profileId: UUID?, in config: DeckConfig) throws {
        for id in bundleIds {
            if let other = config.profiles.first(where: {
                $0.id != profileId && $0.id != config.defaultProfileId && $0.bundleIds.contains(id)
            }) {
                throw DeckToolError("'\(id)' 앱은 이미 '\(other.name)' 프로필에 연결되어 있습니다. 먼저 그 프로필에서 제외해 주세요.")
            }
        }
    }

    func serializeProfile(_ profile: Profile, in config: DeckConfig) -> JSONValue {
        .object([
            "id": .string(profile.id.uuidString),
            "name": .string(profile.name),
            "isDefault": .bool(profile.id == config.defaultProfileId),
            "bundleIds": .array(profile.bundleIds.map(JSONValue.string)),
            "pages": .array(profile.pages.map { page in
                .object([
                    "id": .string(page.id.uuidString),
                    "name": .string(page.name),
                    "symbol": .string(page.symbol),
                    "itemCount": .int(page.items.filter { !$0.isSpacer }.count)
                ])
            })
        ])
    }

    // MARK: 앱별 기본 버튼 묶음

    public func listAppPresets(bundleId: String?) throws -> JSONValue {
        let userPresets = agentSettings.load().userPresets
        if let bundleId = nonEmpty(bundleId) {
            let user = userPresets.first { $0.bundleId == bundleId }
            guard let items = AppButtonCatalog.buttons(for: bundleId) ?? user?.items else {
                throw DeckToolError("이 앱의 기본 버튼 묶음이 없습니다: \(bundleId)")
            }
            var result: [String: JSONValue] = [
                "bundleId": .string(bundleId),
                "buttonCount": .int(items.count),
                "buttons": .array(items.enumerated().map { serializeItem($1, slot: $0) }),
                "source": .string(AppButtonCatalog.buttons(for: bundleId) != nil ? "builtin" : "user")
            ]
            if let user, AppButtonCatalog.buttons(for: bundleId) != nil {
                result["userPreset"] = serializePreset(user, full: true)
            }
            return .object(result)
        }
        let presets: [JSONValue] = AppButtonCatalog.bundleIds.sorted().map { id in
            let items = AppButtonCatalog.buttons(for: id) ?? []
            let titles: [JSONValue] = items.compactMap {
                if case .button(let b) = $0 { return .string(b.title) }
                if case .folder(let f) = $0 { return .string(f.title) }
                return nil
            }
            return .object(["bundleId": .string(id), "buttonCount": .int(titles.count), "titles": .array(titles)])
        }
        return .object([
            "presets": .array(presets),
            "userPresets": .array(userPresets.map { serializePreset($0, full: false) })
        ])
    }

    public func importAppPreset(args: [String: JSONValue]) throws -> JSONValue {
        guard let bundleId = nonEmpty(args["bundleId"]?.stringValue) else {
            throw DeckToolError("앱 bundleId가 필요합니다.")
        }
        let preset = try presetItems(bundleId: bundleId, source: nonEmpty(args["source"]?.stringValue))
        let replace = args["replace"]?.boolValue ?? false
        let profileQuery = nonEmpty(args["profileNameOrId"]?.stringValue)
        let explicitName = nonEmpty(args["name"]?.stringValue)
        let appName = appsProvider().first { $0.bundleId == bundleId }?.name

        var profileId = UUID()
        var created = false
        var addedTitles: [String] = []
        var pageName = ""

        let version = try mutateConfig { config in
            created = false
            addedTitles = []
            let items = preset.items.map(freshCopy)
            let profile: Profile
            if let profileQuery {
                profile = try findProfile(in: config, query: profileQuery)
            } else if let existing = config.profiles.first(where: {
                $0.id != config.defaultProfileId && $0.bundleIds.contains(bundleId)
            }) {
                profile = existing
            } else {
                let name = explicitName ?? appName ?? bundleId
                guard !config.profiles.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                    throw DeckToolError("같은 이름의 프로필이 이미 있습니다: \(name). name 또는 profileNameOrId를 지정해 주세요.")
                }
                let newProfile = Profile(name: name, bundleIds: [bundleId],
                                         pages: [Page(name: "버튼", symbol: "square.grid.2x2", items: [])])
                config.profiles.append(newProfile)
                profile = newProfile
                created = true
            }
            profileId = profile.id
            var pageId = profile.pages.first?.id
            if pageId == nil {
                pageId = config.addPage(to: profile.id, name: "버튼")
            }
            guard let pageId, let page = config.page(profile.id, pageId) else {
                throw DeckToolError("버튼을 넣을 페이지를 만들지 못했습니다.")
            }
            pageName = page.name
            let container = ItemContainer(profileId: profile.id, pageId: pageId)
            let base = replace ? [] : DeckEditing.trimmingTrailingSpacers(page.items)
            config.setItems(base + items, in: container)
            addedTitles = items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
        }

        let config = try configStore.loadOrCreate()
        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "createdProfile": .bool(created),
            "replaced": .bool(replace),
            "presetSource": .string(preset.source),
            "page": .string(pageName),
            "addedCount": .int(addedTitles.count),
            "addedTitles": .array(addedTitles.map(JSONValue.string)),
            "profile": config.profiles.first { $0.id == profileId }.map { serializeProfile($0, in: config) } ?? .null
        ])
    }

    /// 새 UUID로 항목을 복사합니다(폴더 안 항목 포함).
    func freshCopy(_ item: DeckItem) -> DeckItem {
        switch item {
        case .button(var b):
            b.id = UUID()
            return .button(b)
        case .folder(var f):
            f.id = UUID()
            f.items = f.items.map(freshCopy)
            return .folder(f)
        case .spacer:
            return .newSpacer()
        }
    }

    // MARK: 버튼 이동

    public func moveButton(args: [String: JSONValue]) throws -> JSONValue {
        var result = MoveResult()
        let version = try mutateConfig { config in
            result = try applyMove(args, profileQuery: args["profileNameOrId"]?.stringValue, copy: false, in: &config)
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "from": .string(result.from),
            "to": .string(result.to),
            "slot": .int(result.slot),
            "button": result.button.map { serializeButton($0, slot: result.slot) } ?? .null
        ])
    }

    struct MoveResult {
        var from = ""
        var to = ""
        var slot = 0
        var button: DeckButton?
    }

    /// 버튼 이동(copy가 true이면 새 ID로 복사)을 설정에 적용합니다(저장하지 않음).
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func applyMove(_ args: [String: JSONValue], profileQuery: String?, copy: Bool, in config: inout DeckConfig) throws -> MoveResult {
        guard let query = nonEmpty(args["buttonIdOrTitle"]?.stringValue) else {
            throw DeckToolError("\(copy ? "복사할" : "옮길") 버튼의 ID 또는 이름(buttonIdOrTitle)이 필요합니다.")
        }
        let toSlot = args["toSlot"]?.intValue
        if let toSlot, toSlot < 0 { throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.") }
        var out = MoveResult()
        let match = try locateButton(in: config, query: query,
                                     pageQuery: args["pageNameOrId"]?.stringValue,
                                     pinnedOnly: args["pinned"]?.boolValue,
                                     profileQuery: profileQuery)
        var moving = match.button
        if copy { moving.id = UUID() }
        out.button = moving

        enum Destination: Equatable { case pinned, container(ItemContainer) }
        let destination: Destination
        var destName = "고정 버튼"
        let hasContainerTarget = [args["toProfileNameOrId"], args["toPageNameOrId"], args["toFolderNameOrId"]]
            .contains { nonEmpty($0?.stringValue) != nil }
        if args["toPinned"]?.boolValue == true {
            destination = .pinned
        } else if hasContainerTarget {
            var sourceContainer: ItemContainer?
            if case .container(let c, _) = match.location { sourceContainer = c }
            let profile: Profile
            if let q = nonEmpty(args["toProfileNameOrId"]?.stringValue) {
                profile = try findProfile(in: config, query: q)
            } else if let sc = sourceContainer, let p = config.profiles.first(where: { $0.id == sc.profileId }) {
                profile = p
            } else {
                profile = try findProfile(in: config, query: nil)
            }
            let page: Page
            if let q = nonEmpty(args["toPageNameOrId"]?.stringValue) {
                guard let found = findPage(in: profile, query: q) else {
                    throw DeckToolError("대상 페이지를 찾지 못했습니다: \(q)")
                }
                page = found
            } else if let sc = sourceContainer, sc.profileId == profile.id, let p = config.page(profile.id, sc.pageId) {
                page = p
            } else {
                guard let first = profile.pages.first else {
                    throw DeckToolError("'\(profile.name)' 프로필에 페이지가 없습니다.")
                }
                page = first
            }
            var container = ItemContainer(profileId: profile.id, pageId: page.id)
            destName = page.name
            if let q = nonEmpty(args["toFolderNameOrId"]?.stringValue) {
                guard let folder = findFolder(in: page, query: q) else {
                    throw DeckToolError("대상 폴더를 찾지 못했습니다: \(q)")
                }
                container.folderId = folder.id
                destName = "\(page.name) > \(folder.title)"
            }
            destination = .container(container)
        } else {
            switch match.location {
            case .pinned: destination = .pinned
            case .container(let c, let name): destination = .container(c); destName = name
            }
        }

        switch match.location {
        case .pinned: out.from = "고정 버튼"
        case .container(_, let name): out.from = name
        }
        out.to = destName

        let source: Destination = {
            switch match.location {
            case .pinned: return .pinned
            case .container(let c, _): return .container(c)
            }
        }()

        if source == destination, !copy {
            guard let toSlot else {
                throw DeckToolError("같은 위치 안에서 순서를 바꾸려면 toSlot이 필요합니다.")
            }
            switch match.location {
            case .pinned(let idx):
                config.pinned.remove(at: idx)
                let clamped = min(toSlot, config.pinned.count)
                config.pinned.insert(match.button, at: clamped)
                out.slot = clamped
            case .container(let c, _):
                config.moveItem(id: match.button.id, toSlot: toSlot, in: c)
                out.slot = config.items(in: c)?.firstIndex { $0.id == match.button.id } ?? toSlot
            }
            return out
        }

        if case .pinned = destination, config.pinned.count >= DeckConfig.maxPinned {
            throw DeckToolError("고정 버튼은 최대 \(DeckConfig.maxPinned)개까지 둘 수 있습니다.")
        }
        if !copy {
            switch match.location {
            case .pinned(let idx): config.pinned.remove(at: idx)
            case .container(let c, _): config.removeItem(id: match.button.id, in: c)
            }
        }
        switch destination {
        case .pinned:
            let index = min(toSlot ?? config.pinned.count, config.pinned.count)
            config.pinned.insert(moving, at: index)
            out.slot = index
        case .container(let c):
            let items = config.items(in: c) ?? []
            let slot = toSlot ?? (copy ? DeckEditing.trimmingTrailingSpacers(items).count : items.count)
            guard config.place(.button(moving), atSlot: slot, in: c) else {
                throw DeckToolError("버튼을 \(copy ? "복사할" : "옮길") 수 없습니다.")
            }
            out.slot = config.items(in: c)?.firstIndex { $0.id == moving.id } ?? slot
        }
        return out
    }

    // MARK: 폴더 관리

    public func manageFolder(args: [String: JSONValue]) throws -> JSONValue {
        guard let operation = args["operation"]?.stringValue else {
            throw DeckToolError("작업 종류(operation: list, add, rename, delete)가 필요합니다.")
        }
        let profileQuery = args["profileNameOrId"]?.stringValue
        let pageQuery = nonEmpty(args["pageNameOrId"]?.stringValue)

        if operation == "list" {
            let config = try configStore.loadOrCreate()
            let profile = try findProfile(in: config, query: profileQuery)
            let pages: [Page]
            if let pageQuery {
                guard let page = findPage(in: profile, query: pageQuery) else {
                    throw DeckToolError("페이지를 찾지 못했습니다: \(pageQuery)")
                }
                pages = [page]
            } else {
                pages = profile.pages
            }
            var folders: [JSONValue] = []
            for page in pages {
                for (slot, item) in page.items.enumerated() {
                    guard case .folder(let f) = item else { continue }
                    folders.append(serializeFolder(f, slot: slot, pageName: page.name))
                }
            }
            return .object([
                "profileId": .string(profile.id.uuidString),
                "profileName": .string(profile.name),
                "folders": .array(folders)
            ])
        }

        var result: JSONValue = .null
        var location = ""
        let version = try mutateConfig { config in
            switch operation {
            case "add":
                guard let title = nonEmpty(args["title"]?.stringValue) else {
                    throw DeckToolError("폴더 이름(title)이 필요합니다.")
                }
                let (profile, page) = try resolvePage(in: config, query: pageQuery, profileQuery: profileQuery)
                let folder = Folder(title: title,
                                    icon: .symbol(nonEmpty(args["iconValue"]?.stringValue) ?? "folder.fill"),
                                    style: ButtonStyle(colorIndex: try parseColor(args["color"]) ?? 0),
                                    items: [])
                let container = ItemContainer(profileId: profile.id, pageId: page.id)
                let slot = args["slot"]?.intValue ?? nextAvailableSlot(in: page.items)
                guard slot >= 0 else { throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.") }
                guard config.place(.folder(folder), atSlot: slot, in: container) else {
                    throw DeckToolError("폴더를 배치할 수 없습니다.")
                }
                result = serializeFolder(folder, slot: slot, pageName: page.name)
                location = page.name
            case "rename":
                let (profile, page, folder) = try locateFolder(in: config, profileQuery: profileQuery,
                                                               pageQuery: pageQuery, args: args)
                var updated = folder
                if let title = nonEmpty(args["title"]?.stringValue) { updated.title = title }
                if let icon = nonEmpty(args["iconValue"]?.stringValue) { updated.icon = .symbol(icon) }
                if args["color"] != nil, let idx = try parseColor(args["color"]) { updated.style.colorIndex = idx }
                let container = ItemContainer(profileId: profile.id, pageId: page.id)
                config.replaceItem(.folder(updated), in: container)
                if let slot = args["slot"]?.intValue {
                    guard slot >= 0 else { throw DeckToolError("슬롯 번호는 0 이상이어야 합니다.") }
                    config.moveItem(id: folder.id, toSlot: slot, in: container)
                }
                let items = config.items(in: container) ?? []
                let finalSlot = items.firstIndex { $0.id == folder.id } ?? 0
                if case .folder(let saved)? = items.first(where: { $0.id == folder.id }) {
                    result = serializeFolder(saved, slot: finalSlot, pageName: page.name)
                }
                location = page.name
            case "delete":
                let (profile, page, folder) = try locateFolder(in: config, profileQuery: profileQuery,
                                                               pageQuery: pageQuery, args: args)
                let container = ItemContainer(profileId: profile.id, pageId: page.id)
                let keepItems = args["keepItems"]?.boolValue ?? true
                if keepItems {
                    var items = page.items
                    guard let index = items.firstIndex(where: { $0.id == folder.id }) else {
                        throw DeckToolError("폴더를 찾지 못했습니다.")
                    }
                    items.replaceSubrange(index...index, with: DeckEditing.trimmingTrailingSpacers(folder.items))
                    config.setItems(items, in: container)
                } else {
                    config.removeItem(id: folder.id, in: container)
                }
                result = .object([
                    "deletedId": .string(folder.id.uuidString),
                    "deletedTitle": .string(folder.title),
                    "keptItemCount": .int(keepItems ? folder.items.filter { !$0.isSpacer }.count : 0)
                ])
                location = page.name
            default:
                throw DeckToolError("지원하지 않는 폴더 작업입니다: \(operation)")
            }
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "operation": .string(operation),
            "page": .string(location),
            "folder": result
        ])
    }

    func locateFolder(in config: DeckConfig, profileQuery: String?, pageQuery: String?,
                              args: [String: JSONValue]) throws -> (Profile, Page, Folder) {
        guard let folderQuery = nonEmpty(args["folderNameOrId"]?.stringValue) else {
            throw DeckToolError("대상 폴더 이름 또는 ID(folderNameOrId)가 필요합니다.")
        }
        let profile = try findProfile(in: config, query: profileQuery)
        let pages: [Page]
        if let pageQuery {
            guard let page = findPage(in: profile, query: pageQuery) else {
                throw DeckToolError("페이지를 찾지 못했습니다: \(pageQuery)")
            }
            pages = [page]
        } else {
            pages = profile.pages
        }
        let found = pages.compactMap { page in findFolder(in: page, query: folderQuery).map { (page, $0) } }
        guard let first = found.first else {
            throw DeckToolError("폴더를 찾지 못했습니다: \(folderQuery)")
        }
        guard found.count == 1 else {
            throw DeckToolError("'\(folderQuery)' 폴더가 여러 페이지에 있습니다(\(found.map(\.0.name).joined(separator: ", "))). pageNameOrId를 지정해 주세요.")
        }
        return (profile, first.0, first.1)
    }

    func serializeFolder(_ f: Folder, slot: Int, pageName: String) -> JSONValue {
        .object([
            "kind": .string("folder"),
            "id": .string(f.id.uuidString),
            "title": .string(f.title),
            "page": .string(pageName),
            "slot": .int(slot),
            "icon": serializeIcon(f.icon),
            "colorIndex": .int(f.style.colorIndex),
            "items": .array(f.items.enumerated().map { serializeItem($1, slot: $0) })
        ])
    }

    // MARK: 버튼 일괄 추가

    public func addButtons(args: [String: JSONValue]) throws -> JSONValue {
        guard let array = args["buttons"]?.arrayValue, !array.isEmpty else {
            throw DeckToolError("추가할 버튼 목록(buttons)이 필요합니다.")
        }
        let topProfile = args["profileNameOrId"]?.stringValue
        var prepared: [(DeckButton, [String: JSONValue])] = []
        for (index, element) in array.enumerated() {
            guard let obj = element.objectValue else {
                throw DeckToolError("buttons[\(index)]: 버튼 항목은 객체여야 합니다.")
            }
            do {
                prepared.append((try buildButton(from: obj), obj))
            } catch {
                throw DeckToolError("buttons[\(index)]: \(error.localizedDescription)")
            }
        }

        var results: [JSONValue] = []
        let version = try mutateConfig { config in
            results = []
            for (index, (button, obj)) in prepared.enumerated() {
                do {
                    let placed = try placeButton(button, args: obj,
                                                 profileQuery: obj["profileNameOrId"]?.stringValue ?? topProfile,
                                                 in: &config)
                    results.append(.object([
                        "index": .int(index),
                        "location": .string(placed.location),
                        "button": serializeButton(button, slot: placed.slot)
                    ]))
                } catch {
                    throw DeckToolError("buttons[\(index)]: \(error.localizedDescription)")
                }
            }
        }

        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "addedCount": .int(results.count),
            "added": .array(results)
        ])
    }

    // MARK: 동작 설명

    public func describeActions() -> JSONValue {
        func field(_ name: String, _ type: String, _ required: Bool, _ description: String) -> JSONValue {
            .object(["name": .string(name), "type": .string(type), "required": .bool(required), "description": .string(description)])
        }
        func entry(_ type: String, _ description: String, _ fields: [JSONValue], _ example: JSONValue) -> JSONValue {
            .object(["type": .string(type), "description": .string(description), "fields": .array(fields), "example": example])
        }
        let target = field("target", "object", false, "{bundleId, returnToPrevious}. 대상 앱을 앞으로 가져온 뒤 입력합니다. bundleId에 '\(ActionTarget.defaultBrowser)'를 쓰면 맥의 기본 브라우저입니다.")
        let keys = KeyCodes.table.keys.sorted()
        let actions: [JSONValue] = [
            entry("hotkey", "단축키를 누릅니다.", [
                field("key", "string", true, "키 이름: \(keys.joined(separator: " "))"),
                field("modifiers", "string[]", false, "보조 키: \(KeyModifier.allCases.map(\.rawValue).joined(separator: ", "))"),
                target
            ], .object(["type": .string("hotkey"), "key": .string("t"), "modifiers": .array([.string("cmd")])])),
            entry("text", "글자를 입력합니다.", [
                field("text", "string", true, "입력할 글자(비울 수 없음)."),
                field("method", "string", false, "unicode(기본값) 또는 paste."),
                target
            ], .object(["type": .string("text"), "text": .string("안녕하세요"), "method": .string("unicode")])),
            entry("app.open", "앱을 실행하거나 앞으로 가져옵니다.", [field("bundleId", "string", true, "앱 bundleId.")],
                  .object(["type": .string("app.open"), "bundleId": .string("com.apple.Safari")])),
            entry("app.quit", "앱을 종료합니다.", [field("bundleId", "string", true, "앱 bundleId.")],
                  .object(["type": .string("app.quit"), "bundleId": .string("com.apple.Safari")])),
            entry("open.url", "URL을 엽니다.", [field("url", "string", true, "스킴(https:// 등)을 포함한 URL.")],
                  .object(["type": .string("open.url"), "url": .string("https://www.apple.com")])),
            entry("open.path", "파일이나 폴더를 엽니다.", [field("path", "string", true, "파일 또는 폴더 경로.")],
                  .object(["type": .string("open.path"), "path": .string("~/Downloads")])),
            entry("media", "미디어를 조작합니다.", [
                field("command", "string", true, MediaCommand.allCases.map(\.rawValue).joined(separator: ", "))
            ], .object(["type": .string("media"), "command": .string("playPause")])),
            entry("volume", "음량을 조절합니다.", [
                field("command", "string", true, "up, down, set, toggleMute"),
                field("step", "integer", false, "up, down의 변화량(1~100, 기본값 6)."),
                field("value", "integer", false, "set의 음량(0~100). set일 때 필수입니다.")
            ], .object(["type": .string("volume"), "command": .string("up"), "step": .int(6)])),
            entry("shortcut", "macOS 단축어를 실행합니다.", [
                field("name", "string", true, "단축어 이름."),
                field("input", "string", false, "단축어에 넘길 입력.")
            ], .object(["type": .string("shortcut"), "name": .string("집중 모드")])),
            entry("applescript", "AppleScript를 실행합니다.", [field("source", "string", true, "AppleScript 원문.")],
                  .object(["type": .string("applescript"), "source": .string("display notification \"완료\"")])),
            entry("shell", "셸 명령을 실행합니다.", [
                field("command", "string", true, "실행할 명령."),
                field("timeoutSec", "integer", false, "제한 시간(1~\(Action.maxShellTimeoutSec)초, 기본값 30).")
            ], .object(["type": .string("shell"), "command": .string("open -a Terminal")])),
            entry("system", "시스템 기능을 실행합니다.", [
                field("command", "string", true, SystemCommand.allCases.map(\.rawValue).joined(separator: ", "))
            ], .object(["type": .string("system"), "command": .string("screenshot")])),
            entry("sequence", "여러 동작을 순서대로 실행합니다.", [
                field("steps", "object[]", true, "[{action, delayMs}] 최대 \(Action.maxSequenceSteps)개. delayMs는 0~10000, sequence 안에 sequence는 넣을 수 없습니다.")
            ], .object(["type": .string("sequence"), "steps": .array([
                .object(["action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.Safari")]), "delayMs": .int(500)]),
                .object(["action": .object(["type": .string("hotkey"), "key": .string("t"), "modifiers": .array([.string("cmd")])]), "delayMs": .int(0)])
            ])])),
            entry("page", "아이패드에서 지정한 페이지로 이동합니다.", [field("pageId", "string", true, "이동할 페이지 UUID(zerodeck_get_overview로 확인).")],
                  .object(["type": .string("page"), "pageId": .string("00000000-0000-0000-0000-000000000000")]))
        ]
        return .object([
            "actions": .array(actions),
            "stateBindings": .array([
                .object(["value": .object(["type": .string("muted")]), "description": .string("음소거 상태일 때 켜짐으로 표시합니다.")]),
                .object(["value": .object(["type": .string("playing")]), "description": .string("미디어 재생 중일 때 켜짐으로 표시합니다.")]),
                .object(["value": .object(["type": .string("appRunning"), "bundleId": .string("com.apple.Safari")]), "description": .string("지정한 앱이 실행 중일 때 켜짐으로 표시합니다.")])
            ]),
            "liveSources": .array([
                .object(["value": .object(["type": .string("command"), "shell": .string("date +%H:%M"), "intervalSec": .int(60)]),
                         "description": .string("맥에서 /bin/zsh -lc로 명령을 실행해 결과 첫 줄(24자)을 버튼에 보여 줍니다. intervalSec는 갱신 간격(5~3600초, 기본값 30). 한 번 실행은 10초까지입니다. action은 사용자가 정합니다.")]),
                .object(["value": .object(["type": .string("shortcut"), "name": .string("단축어 이름"), "intervalSec": .int(300)]),
                         "description": .string("macOS 단축어를 실행해 결과 첫 줄을 보여 줍니다.")]),
                .object(["value": .object(["type": .string("ai"), "source": .string("claudeCode"), "project": .string("zerodeck")]),
                         "description": .string("Claude Code, naby 작업 상태(확인 대기 > 작업 중 > 쉬는 중)를 보여 줍니다. source는 claudeCode, naby, any. project는 작업 폴더 전체 경로나 폴더 이름(선택). action을 생략하면 예전 아이패드용으로 터미널이나 naby 열기를 넣습니다.")]),
                .object(["value": .object(["type": .string("toggle"), "toggle": .string("micMute")]),
                         "description": .string("맥의 켜짐 상태를 보여 주고 누르면 바꿉니다. micMute(마이크 음소거), camera(카메라 사용 중, 읽기만), wifi(와이파이). action을 생략하면 예전 아이패드용으로 해당 시스템 설정 화면 열기를 넣습니다.")])
            ]),
            "liveNote": .string("실시간 표시는 아이패드 앱과 맥 에이전트 1.0.17부터 보입니다. 예전 아이패드에서는 같은 버튼이 action만 실행합니다."),
            "iconTypes": .array([
                .object(["type": .string("symbol"), "description": .string("SF Symbols 이름(iconValue). 예: terminal")]),
                .object(["type": .string("appIcon"), "description": .string("맥 앱 아이콘(iconValue에 bundleId). app.open, app.quit 동작이면 생략 시 그 앱을 씁니다.")]),
                .object(["type": .string("none"), "description": .string("아이콘 없이 이름만 표시합니다.")])
            ]),
            "palette": .array(Palette.names.enumerated().map { idx, name in
                .object(["index": .int(idx), "name": .string(name), "hex": .string(String(format: "#%06X", Palette.colors[idx]))])
            })
        ])
    }

    // MARK: 설정 내보내기

    public func exportConfig() throws -> JSONValue {
        try JSONValue.fromEncodable(try configStore.loadOrCreate())
    }
}
