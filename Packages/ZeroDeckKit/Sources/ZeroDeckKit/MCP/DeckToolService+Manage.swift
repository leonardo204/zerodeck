import Foundation

// MARK: 설정 백업·복원·검사·이력, 이용 기록, 일괄 편집, 에이전트 진단, 사용자 앱 묶음

extension DeckToolService {
    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = .current
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    func imageExists(_ sha: String) -> Bool {
        FileManager.default.fileExists(atPath: configStore.assetsURL.appendingPathComponent("\(sha).png").path)
    }

    func applyAgentSettings(_ settings: AgentSettings) {
        usageTracker?.personalization = settings.usage
        configStore.historyLimit = configStore.historyLimit > 0 ? settings.historyLimit : 0
        host.onAgentSettingsChanged?(settings)
    }

    // MARK: 설정 관리(zerodeck_manage_config)

    func backupFileURL(_ name: String) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains(".."), trimmed.hasSuffix(".json") || !trimmed.contains(".") else {
            throw DeckToolError("백업 이름이 올바르지 않습니다: \(name). list_backups로 이름을 확인해 주세요.")
        }
        let file = trimmed.hasSuffix(".json") ? trimmed : trimmed + ".json"
        let url = configStore.backupsURL.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw DeckToolError("백업을 찾지 못했습니다: \(name). list_backups로 이름을 확인해 주세요.")
        }
        return url
    }

    /// 지금 설정을 백업 파일로 남깁니다.
    func makeBackup(note: String?) throws -> (name: String, url: URL, config: DeckConfig) {
        let config = try configStore.loadOrCreate()
        let now = Date()
        let backup = ConfigBackup(createdAt: now, agentVersion: host.agentVersion, note: note, config: config,
                                  agentSettings: agentSettings.load())
        try FileManager.default.createDirectory(at: configStore.backupsURL, withIntermediateDirectories: true)
        var name = "config-\(ConfigBackup.stamp(now)).json"
        var n = 2
        while FileManager.default.fileExists(atPath: configStore.backupsURL.appendingPathComponent(name).path) {
            name = "config-\(ConfigBackup.stamp(now))-\(n).json"
            n += 1
        }
        let url = configStore.backupsURL.appendingPathComponent(name)
        try backup.encoded().write(to: url, options: .atomic)
        return (name, url, config)
    }

    func listBackups() -> [(name: String, backup: ConfigBackup?, size: Int)] {
        let dir = configStore.backupsURL
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") }.sorted(by: >)
        return names.map { name in
            let url = dir.appendingPathComponent(name)
            let data = try? Data(contentsOf: url)
            return (name, data.flatMap { try? ConfigBackup.decode($0) }, data?.count ?? 0)
        }
    }

    func counts(_ c: DeckConfig) -> JSONValue {
        var buttons = 0, folders = 0
        func visit(_ items: [DeckItem]) {
            for item in items {
                switch item {
                case .button: buttons += 1
                case .folder(let f): folders += 1; visit(f.items)
                case .spacer: break
                }
            }
        }
        for p in c.profiles { for page in p.pages { visit(page.items) } }
        return .object([
            "profiles": .int(c.profiles.count),
            "pages": .int(c.profiles.reduce(0) { $0 + $1.pages.count }),
            "buttons": .int(buttons),
            "folders": .int(folders),
            "pinned": .int(c.pinned.count)
        ])
    }

    func serializeDiff(_ d: ConfigDiff.Summary) -> JSONValue {
        .object([
            "added": .int(d.addedButtons),
            "removed": .int(d.removedButtons),
            "changed": .int(d.changedButtons),
            "lines": .array(d.lines.map(JSONValue.string))
        ])
    }

    /// 되돌리기 대상: 가장 최근 저장이 되돌리기였으면 그 되돌리기가 되살린 항목보다 앞의 일반 저장, 아니면 가장 최근 항목
    func undoTarget(_ history: [ConfigHistoryEntry]) -> ConfigHistoryEntry? {
        guard let newest = history.first else { return nil }
        if newest.source == Self.undoSource, let restored = newest.restoredFrom {
            return history.first { $0.key < restored && $0.source != Self.undoSource }
        }
        return newest
    }

    static let undoSource = "되돌리기"

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public func manageConfig(args: [String: JSONValue]) throws -> JSONValue {
        guard let operation = nonEmpty(args["operation"]?.stringValue)?.lowercased() else {
            throw DeckToolError("작업 종류(operation)가 필요합니다: backup, list_backups, restore, delete_backup, validate, repair, history, diff, undo, restore_version, set_history_limit")
        }
        switch operation {
        case "backup":
            let made = try makeBackup(note: nonEmpty(args["note"]?.stringValue))
            return .object([
                "ok": .bool(true), "operation": .string(operation),
                "name": .string(made.name), "path": .string(made.url.path),
                "configVersion": .int(made.config.version), "counts": counts(made.config)
            ])

        case "list_backups":
            let items = listBackups()
            return .object([
                "operation": .string(operation),
                "directory": .string(configStore.backupsURL.path),
                "backups": .array(items.map { item in
                    var obj: [String: JSONValue] = ["name": .string(item.name), "bytes": .int(item.size)]
                    if let b = item.backup {
                        if b.createdAt.timeIntervalSince1970 > 0 { obj["createdAt"] = .string(Self.iso(b.createdAt)) }
                        obj["agentVersion"] = .string(b.agentVersion)
                        obj["note"] = b.note.map(JSONValue.string) ?? .null
                        obj["configVersion"] = .int(b.config.version)
                        obj["counts"] = counts(b.config)
                        obj["hasAgentSettings"] = .bool(b.agentSettings != nil)
                    } else {
                        obj["readable"] = .bool(false)
                    }
                    return .object(obj)
                })
            ])

        case "restore":
            guard let name = nonEmpty(args["name"]?.stringValue) else {
                throw DeckToolError("복원할 백업 이름(name)이 필요합니다. list_backups로 확인해 주세요.")
            }
            let url = try backupFileURL(name)
            let backup: ConfigBackup
            do { backup = try ConfigBackup.decode(try Data(contentsOf: url)) } catch {
                throw DeckToolError("백업 파일을 읽지 못했습니다: \(error.localizedDescription)")
            }
            let before = try configStore.loadOrCreate()
            let safety = try makeBackup(note: "복원 전 자동 백업(\(url.lastPathComponent))")
            let version = try mutateConfig(source: "백업 복원") { $0 = backup.config }
            var restoredSettings = false
            if args["includeAgentSettings"]?.boolValue == true, let settings = backup.agentSettings {
                try agentSettings.save(settings)
                applyAgentSettings(settings)
                restoredSettings = true
            }
            return .object([
                "ok": .bool(true), "operation": .string(operation),
                "restored": .string(url.lastPathComponent),
                "configVersion": .int(version),
                "autoBackup": .string(safety.name),
                "agentSettingsRestored": .bool(restoredSettings),
                "changes": serializeDiff(ConfigDiff.summarize(from: before, to: backup.config))
            ])

        case "delete_backup":
            guard let name = nonEmpty(args["name"]?.stringValue) else {
                throw DeckToolError("지울 백업 이름(name)이 필요합니다.")
            }
            let url = try backupFileURL(name)
            try FileManager.default.removeItem(at: url)
            return .object(["ok": .bool(true), "operation": .string(operation), "deleted": .string(url.lastPathComponent)])

        case "validate", "check":
            let config = try configStore.loadOrCreate()
            let issues = ConfigDoctor.check(config, imageExists: imageExists)
            return .object([
                "operation": .string("validate"),
                "configVersion": .int(config.version),
                "ok": .bool(!issues.contains { $0.severity == .error }),
                "issueCount": .int(issues.count),
                "fixableCount": .int(issues.filter(\.fixable).count),
                "issues": .array(issues.map { i in
                    .object(["code": .string(i.code), "severity": .string(i.severity.rawValue),
                             "message": .string(i.message), "fixable": .bool(i.fixable)])
                }),
                "counts": counts(config)
            ])

        case "repair":
            let options = ConfigDoctor.Options(removeEmptyPages: args["removeEmptyPages"]?.boolValue ?? false)
            let config = try configStore.loadOrCreate()
            let result = ConfigDoctor.repair(config, imageExists: imageExists, options: options)
            guard !result.fixed.isEmpty else {
                return .object([
                    "ok": .bool(true), "operation": .string(operation), "changed": .bool(false),
                    "message": .string("고칠 문제가 없습니다."),
                    "remaining": .array(result.remaining.map { .string($0.message) })
                ])
            }
            let version = try mutateConfig(source: "설정 자동 수리") { current in
                current = ConfigDoctor.repair(current, imageExists: imageExists, options: options).config
            }
            return .object([
                "ok": .bool(true), "operation": .string(operation), "changed": .bool(true),
                "configVersion": .int(version),
                "fixed": .array(result.fixed.map(JSONValue.string)),
                "remaining": .array(result.remaining.map { .string($0.message) }),
                "undo": .string("되돌리려면 zerodeck_manage_config(operation: undo)를 쓰세요.")
            ])

        case "history":
            let limit = min(max(args["limit"]?.intValue ?? 20, 1), 200)
            let history = configStore.history()
            let current = try configStore.loadOrCreate()
            let byKey = Dictionary(history.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let entries: [JSONValue] = history.prefix(limit).map { e in
                let after: DeckConfig? = byKey[e.newVersion]?.config ?? (current.version == e.newVersion ? current : nil)
                var obj: [String: JSONValue] = [
                    "version": .int(e.key), "newVersion": .int(e.newVersion),
                    "savedAt": .string(Self.iso(e.savedAt)), "source": .string(e.source)
                ]
                if let r = e.restoredFrom { obj["restoredFrom"] = .int(r) }
                if let after { obj["changes"] = serializeDiff(ConfigDiff.summarize(from: e.config, to: after, maxLines: 12)) }
                return .object(obj)
            }
            return .object([
                "operation": .string(operation),
                "currentVersion": .int(current.version),
                "historyLimit": .int(configStore.historyLimit),
                "total": .int(history.count),
                "entries": .array(entries),
                "nextUndo": undoTarget(history).map { .int($0.key) } ?? .null,
                "note": .string("version은 그 저장으로 바뀌기 전 설정 버전입니다. restore_version에 이 번호를 넣으면 그때 상태로 돌아갑니다.")
            ])

        case "diff":
            let current = try configStore.loadOrCreate()
            let other: DeckConfig
            let label: String
            if let name = nonEmpty(args["name"]?.stringValue) {
                other = try ConfigBackup.decode(try Data(contentsOf: try backupFileURL(name))).config
                label = "백업 \(name)"
            } else if let v = args["version"]?.intValue {
                guard let entry = configStore.history().first(where: { $0.key == v }) else {
                    throw DeckToolError("변경 이력에 \(v)번이 없습니다. history로 번호를 확인해 주세요.")
                }
                other = entry.config
                label = "이력 \(v)번"
            } else {
                throw DeckToolError("비교할 이력 번호(version) 또는 백업 이름(name)이 필요합니다.")
            }
            return .object([
                "operation": .string(operation),
                "from": .string(label), "to": .string("지금 설정(버전 \(current.version))"),
                "changes": serializeDiff(ConfigDiff.summarize(from: other, to: current, maxLines: 80))
            ])

        case "undo", "restore_version":
            let history = configStore.history()
            let target: ConfigHistoryEntry
            if operation == "undo" {
                guard let t = undoTarget(history) else {
                    throw DeckToolError(history.isEmpty
                        ? "되돌릴 변경 이력이 없습니다. 이력은 맥 에이전트 1.0.15부터 설정을 저장할 때마다 남습니다."
                        : "더 되돌릴 이력이 없습니다. history로 이력을 보고 restore_version으로 원하는 시점을 고를 수 있습니다.")
                }
                target = t
            } else {
                guard let v = args["version"]?.intValue else {
                    throw DeckToolError("되돌아갈 이력 번호(version)가 필요합니다. history로 확인해 주세요.")
                }
                guard let t = history.first(where: { $0.key == v }) else {
                    throw DeckToolError("변경 이력에 \(v)번이 없습니다. history로 번호를 확인해 주세요.")
                }
                target = t
            }
            let before = try configStore.loadOrCreate()
            let version = try mutateConfig(source: operation == "undo" ? Self.undoSource : "이력 복원",
                                           restoredFrom: operation == "undo" ? target.key : nil) { $0 = target.config }
            return .object([
                "ok": .bool(true), "operation": .string(operation),
                "restoredVersion": .int(target.key),
                "restoredSource": .string(target.source),
                "configVersion": .int(version),
                "changes": serializeDiff(ConfigDiff.summarize(from: before, to: target.config))
            ])

        case "set_history_limit":
            guard let limit = args["limit"]?.intValue, AgentSettings.historyLimitRange.contains(limit) else {
                throw DeckToolError("보관 개수(limit)는 \(AgentSettings.historyLimitRange.lowerBound)~\(AgentSettings.historyLimitRange.upperBound) 사이 정수여야 합니다.")
            }
            let settings = try agentSettings.update { $0.historyLimit = limit }
            configStore.historyLimit = limit
            host.onAgentSettingsChanged?(settings)
            return .object(["ok": .bool(true), "operation": .string(operation), "historyLimit": .int(limit)])

        default:
            throw DeckToolError("지원하지 않는 설정 관리 작업입니다: \(operation). backup, list_backups, restore, delete_backup, validate, repair, history, diff, undo, restore_version, set_history_limit 중 하나를 써 주세요.")
        }
    }

    // MARK: 이용 기록과 개인화(zerodeck_manage_usage)

    /// 설정 안 모든 버튼(ID → 이름과 위치)
    func buttonIndex(_ config: DeckConfig) -> [String: (title: String, place: String)] {
        var result: [String: (String, String)] = [:]
        func visit(_ items: [DeckItem], _ place: String) {
            for item in items {
                switch item {
                case .button(let b): result[b.id.uuidString] = (b.title, place)
                case .folder(let f): visit(f.items, "\(place) > \(f.title)")
                case .spacer: break
                }
            }
        }
        for p in config.profiles { for page in p.pages { visit(page.items, "\(p.name) / \(page.name)") } }
        visit(config.pinned.map { .button($0) }, "고정 버튼")
        for item in Personalizer.genericAppButtons() {
            if case .button(let b) = item { result[b.id.uuidString] = (b.title, "현재 앱 탭 기본 단축키") }
        }
        for id in AppButtonCatalog.bundleIds {
            for case .button(let b) in AppButtonCatalog.buttons(for: id) ?? [] where result[b.id.uuidString] == nil {
                result[b.id.uuidString] = (b.title, "현재 앱 탭 앱별 기본 묶음(\(appName(id) ?? id))")
            }
        }
        if let store = usageTracker?.snapshot() {
            for (id, e) in store.apps {
                result[Personalizer.frequentAppButtonId(id).uuidString] = (e.name ?? id, "현재 앱 탭 자주 쓰는 앱")
            }
        }
        return result
    }

    func stringList(_ value: JSONValue?) -> [String] {
        if let s = value?.stringValue { return s.split(separator: ",").compactMap { nonEmpty(String($0)) } }
        var seen = Set<String>()
        return (value?.arrayValue ?? []).compactMap { nonEmpty($0.stringValue) }.filter { seen.insert($0).inserted }
    }

    func serializePersonalization(_ p: UsagePersonalization) -> JSONValue {
        .object([
            "halfLifeDays": .double(p.halfLifeDays),
            "excludedApps": .array(p.excludedApps.map(JSONValue.string)),
            "pinnedApps": .array(p.pinnedApps.map { .object(["bundleId": .string($0.bundleId), "name": .string($0.name), "weight": .double($0.weight)]) }),
            "builtinExcludedApps": .array(UsageTracker.excluded.sorted().map(JSONValue.string))
        ])
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public func manageUsage(args: [String: JSONValue]) throws -> JSONValue {
        let operation = (nonEmpty(args["operation"]?.stringValue) ?? "get").lowercased()
        guard let tracker = usageTracker else {
            throw DeckToolError("이용 기록은 맥 에이전트가 실행 중일 때만 다룰 수 있습니다.")
        }
        let now = Date()
        func changedSettings(_ edit: (inout AgentSettings) throws -> Void) throws -> AgentSettings {
            let settings = try agentSettings.update(edit)
            tracker.personalization = settings.usage
            host.onAgentSettingsChanged?(settings)
            host.onUsageChanged?()
            return settings
        }
        switch operation {
        case "get", "list":
            let limit = min(max(args["limit"]?.intValue ?? 30, 1), 200)
            let p = tracker.personalization
            let store = tracker.snapshot(at: now)
            let excluded = Set(p.excludedApps)
            let pins = Dictionary(p.pinnedApps.map { ($0.bundleId, $0.weight) }, uniquingKeysWith: { a, _ in a })
            let apps = store.apps.map { id, e in (id, e, store.score(of: e, at: now, halfLife: p.halfLife)) }
                .sorted { $0.2 > $1.2 }
            let config = try? configStore.loadOrCreate()
            let index = config.map(buttonIndex) ?? [:]
            let buttons = store.buttons.map { id, e in (id, e, store.score(of: e, at: now, halfLife: p.halfLife)) }
                .sorted { $0.2 > $1.2 }
            let payload = tracker.payload(at: now)
            return .object([
                "operation": .string("get"),
                "personalization": serializePersonalization(p),
                "totalApps": .int(store.apps.count),
                "apps": .array(apps.prefix(limit).map { id, e, score in
                    var obj: [String: JSONValue] = [
                        "bundleId": .string(id), "name": .string(e.name ?? id),
                        "score": .double((score * 100).rounded() / 100),
                        "lastUsed": .string(Self.iso(e.lastUsed ?? e.updated))
                    ]
                    if excluded.contains(id) { obj["excluded"] = .bool(true) }
                    if let w = pins[id] { obj["pinnedWeight"] = .double(w) }
                    return .object(obj)
                }),
                "totalButtons": .int(store.buttons.count),
                "buttons": .array(buttons.prefix(limit).map { id, e, score in
                    let info = index[id]
                    return .object([
                        "id": .string(id), "title": info.map { .string($0.title) } ?? .null,
                        "place": info.map { .string($0.place) } ?? .string("설정에 없는 버튼(지워졌거나 현재 앱 탭 바로가기)"),
                        "score": .double((score * 100).rounded() / 100),
                        "lastUsed": .string(Self.iso(e.lastUsed ?? e.updated))
                    ])
                }),
                "sentToIPad": .array(payload.apps.prefix(8).map { .object(["bundleId": .string($0.bundleId), "name": .string($0.name), "score": .double((($0.score) * 100).rounded() / 100)]) }),
                "note": .string("sentToIPad는 아이패드로 보내는 자주 쓰는 앱 순서(앞 8개)입니다. 아이패드 현재 앱 탭은 이 가운데 지금 앱과 이미 버튼이 있는 앱을 빼고 최대 4개를 보여 줍니다. 점수: 앞으로 올 때 1점, 앞에 있던 1분마다 0.5점, 반감 주기마다 절반.")
            ])
        case "settings":
            return .object(["operation": .string(operation), "personalization": serializePersonalization(tracker.personalization)])
        case "set":
            guard let raw = args["halfLifeDays"] else { throw DeckToolError("바꿀 값(halfLifeDays)이 필요합니다.") }
            guard let days = raw.doubleValue ?? raw.stringValue.flatMap(Double.init),
                  UsagePersonalization.halfLifeRange.contains(days) else {
                throw DeckToolError("반감 주기(halfLifeDays)는 1~90 사이 숫자여야 합니다.")
            }
            let s = try changedSettings { $0.usage.halfLifeDays = days }
            return .object(["ok": .bool(true), "operation": .string(operation), "personalization": serializePersonalization(s.usage)])
        case "exclude", "include":
            let ids = stringList(args["bundleIds"] ?? args["bundleId"])
            guard !ids.isEmpty else { throw DeckToolError("앱 bundleId 목록(bundleIds)이 필요합니다.") }
            let s = try changedSettings { settings in
                if operation == "exclude" {
                    settings.usage.excludedApps += ids.filter { !settings.usage.excludedApps.contains($0) }
                } else {
                    settings.usage.excludedApps.removeAll { ids.contains($0) }
                }
            }
            return .object(["ok": .bool(true), "operation": .string(operation), "personalization": serializePersonalization(s.usage)])
        case "pin":
            guard let id = nonEmpty(args["bundleId"]?.stringValue) else { throw DeckToolError("고정할 앱 bundleId가 필요합니다.") }
            let weight = args["weight"]?.doubleValue ?? 50
            guard UsagePersonalization.weightRange.contains(weight) else {
                throw DeckToolError("가중치(weight)는 1~1000 사이여야 합니다.")
            }
            let name = nonEmpty(args["name"]?.stringValue) ?? appName(id)
                ?? tracker.snapshot(at: now).apps[id]?.name ?? id
            if appInstalled(id) == false {
                throw DeckToolError("이 맥에서 앱을 찾지 못했습니다: \(id). zerodeck_mac_info(operation: apps)로 bundleId를 확인해 주세요.")
            }
            let s = try changedSettings { settings in
                settings.usage.pinnedApps.removeAll { $0.bundleId == id }
                settings.usage.pinnedApps.append(.init(bundleId: id, name: name, weight: weight))
                settings.usage.excludedApps.removeAll { $0 == id }
            }
            return .object(["ok": .bool(true), "operation": .string(operation), "personalization": serializePersonalization(s.usage)])
        case "unpin":
            let ids = stringList(args["bundleIds"] ?? args["bundleId"])
            guard !ids.isEmpty else { throw DeckToolError("고정을 풀 앱 bundleId(bundleIds)가 필요합니다.") }
            let s = try changedSettings { $0.usage.pinnedApps.removeAll { ids.contains($0.bundleId) } }
            return .object(["ok": .bool(true), "operation": .string(operation), "personalization": serializePersonalization(s.usage)])
        case "reset_app":
            let ids = stringList(args["bundleIds"] ?? args["bundleId"])
            guard !ids.isEmpty else { throw DeckToolError("점수를 지울 앱 bundleId(bundleIds)가 필요합니다.") }
            let removed = tracker.removeApps(ids)
            host.onUsageChanged?()
            return .object(["ok": .bool(true), "operation": .string(operation), "removed": .int(removed)])
        case "reset_button":
            var ids = stringList(args["buttonIds"])
            if let q = nonEmpty(args["buttonIdOrTitle"]?.stringValue) {
                if UUID(uuidString: q) != nil {
                    ids.append(q)
                } else {
                    let config = try configStore.loadOrCreate()
                    let match = try locateButton(in: config, query: q, pageQuery: args["pageNameOrId"]?.stringValue,
                                                 pinnedOnly: args["pinned"]?.boolValue, profileQuery: args["profileNameOrId"]?.stringValue)
                    ids.append(match.button.id.uuidString)
                }
            }
            guard !ids.isEmpty else { throw DeckToolError("누른 횟수를 지울 버튼(buttonIdOrTitle 또는 buttonIds)이 필요합니다.") }
            let removed = tracker.removeButtons(ids)
            host.onUsageChanged?()
            return .object(["ok": .bool(true), "operation": .string(operation), "removed": .int(removed)])
        case "reset_all":
            guard args["confirm"]?.boolValue == true else {
                throw DeckToolError("모든 이용 기록(앱 점수와 버튼 누른 횟수)을 지웁니다. 사용자에게 확인한 뒤 confirm: true를 넣어 다시 요청해 주세요.")
            }
            tracker.reset()
            host.onUsageChanged?()
            return .object(["ok": .bool(true), "operation": .string(operation), "message": .string("이용 기록을 모두 지웠습니다. 개인화 설정(제외, 고정, 반감 주기)은 그대로 둡니다.")])
        default:
            throw DeckToolError("지원하지 않는 이용 기록 작업입니다: \(operation). get, settings, set, exclude, include, pin, unpin, reset_app, reset_button, reset_all 중 하나를 써 주세요.")
        }
    }

    // MARK: 일괄 편집(zerodeck_bulk_edit)

    public func bulkEdit(args: [String: JSONValue]) throws -> JSONValue {
        guard let array = args["items"]?.arrayValue, !array.isEmpty else {
            throw DeckToolError("작업 목록(items)이 필요합니다.")
        }
        guard array.count <= 200 else { throw DeckToolError("한 번에 200개까지 처리할 수 있습니다.") }
        let defaultOp = nonEmpty(args["operation"]?.stringValue)?.lowercased()
        let topProfile = args["profileNameOrId"]?.stringValue
        let allowed = ["add", "update", "delete", "move", "copy"]
        var prepared: [(String, [String: JSONValue], DeckButton?)] = []
        for (index, element) in array.enumerated() {
            guard let obj = element.objectValue else { throw DeckToolError("items[\(index)]: 항목은 객체여야 합니다.") }
            guard let op = nonEmpty(obj["operation"]?.stringValue)?.lowercased() ?? defaultOp, allowed.contains(op) else {
                throw DeckToolError("items[\(index)]: 작업(operation)은 add, update, delete, move, copy 중 하나여야 합니다.")
            }
            var built: DeckButton?
            if op == "add" {
                do { built = try buildButton(from: obj) } catch { throw DeckToolError("items[\(index)]: \(error.localizedDescription)") }
            }
            prepared.append((op, obj, built))
        }
        var results: [JSONValue] = []
        let version = try mutateConfig(source: "Claude Code 일괄 편집") { config in
            results = []
            for (index, (op, obj, built)) in prepared.enumerated() {
                let profile = obj["profileNameOrId"]?.stringValue ?? topProfile
                do {
                    var r: [String: JSONValue] = ["index": .int(index), "operation": .string(op)]
                    switch op {
                    case "add":
                        let button = built!
                        let placed = try placeButton(button, args: obj, profileQuery: profile, in: &config)
                        r["location"] = .string(placed.location)
                        r["button"] = serializeButton(button, slot: placed.slot)
                    case "update":
                        let (b, loc) = try applyUpdate(obj, profileQuery: profile, in: &config)
                        r["location"] = .string(loc)
                        r["button"] = serializeButton(b, slot: nil)
                    case "delete":
                        let (b, loc) = try applyDelete(obj, profileQuery: profile, in: &config)
                        r["location"] = .string(loc)
                        r["deletedId"] = .string(b.id.uuidString)
                        r["deletedTitle"] = .string(b.title)
                    default:
                        let m = try applyMove(obj, profileQuery: profile, copy: op == "copy", in: &config)
                        r["from"] = .string(m.from)
                        r["to"] = .string(m.to)
                        r["slot"] = .int(m.slot)
                        r["button"] = m.button.map { serializeButton($0, slot: m.slot) } ?? .null
                    }
                    results.append(.object(r))
                } catch {
                    throw DeckToolError("items[\(index)](\(op)): \(error.localizedDescription) 아무것도 저장하지 않았습니다.")
                }
            }
        }
        return .object([
            "ok": .bool(true),
            "configVersion": .int(version),
            "count": .int(results.count),
            "results": .array(results)
        ])
    }

    // MARK: 페이지 복제와 항목 복사(zerodeck_manage_page의 duplicate, copy_items)

    func duplicatePage(args: [String: JSONValue], in config: inout DeckConfig) throws -> (Profile, Page) {
        let source = try findProfile(in: config, query: args["profileNameOrId"]?.stringValue)
        guard let q = nonEmpty(args["pageNameOrId"]?.stringValue), let page = findPage(in: source, query: q) else {
            throw DeckToolError("복제할 페이지(pageNameOrId)를 찾지 못했습니다.")
        }
        let target = try nonEmpty(args["toProfileNameOrId"]?.stringValue).map { try findProfile(in: config, query: $0) } ?? source
        let copy = Page(name: nonEmpty(args["name"]?.stringValue) ?? "\(page.name) 사본", symbol: nonEmpty(args["symbol"]?.stringValue) ?? page.symbol,
                        layout: page.layout, items: page.items.map(freshCopy))
        guard let pi = config.profiles.firstIndex(where: { $0.id == target.id }) else {
            throw DeckToolError("대상 프로필을 찾지 못했습니다.")
        }
        let defaultIndex = target.id == source.id
            ? (source.pages.firstIndex { $0.id == page.id }.map { $0 + 1 } ?? config.profiles[pi].pages.count)
            : config.profiles[pi].pages.count
        let index = min(max(args["position"]?.intValue ?? defaultIndex, 0), config.profiles[pi].pages.count)
        config.profiles[pi].pages.insert(copy, at: index)
        return (config.profiles[pi], copy)
    }

    func copyPageItems(args: [String: JSONValue], in config: inout DeckConfig) throws -> (from: String, to: String, count: Int) {
        let source = try findProfile(in: config, query: args["profileNameOrId"]?.stringValue)
        guard let q = nonEmpty(args["pageNameOrId"]?.stringValue), let page = findPage(in: source, query: q) else {
            throw DeckToolError("복사할 원본 페이지(pageNameOrId)를 찾지 못했습니다.")
        }
        let target = try nonEmpty(args["toProfileNameOrId"]?.stringValue).map { try findProfile(in: config, query: $0) } ?? source
        guard let tq = nonEmpty(args["toPageNameOrId"]?.stringValue), let dest = findPage(in: target, query: tq) else {
            throw DeckToolError("복사할 대상 페이지(toPageNameOrId)를 찾지 못했습니다.")
        }
        guard dest.id != page.id else { throw DeckToolError("원본과 대상 페이지가 같습니다. duplicate로 페이지를 복제해 주세요.") }
        let items = DeckEditing.trimmingTrailingSpacers(page.items).map(freshCopy)
        let container = ItemContainer(profileId: target.id, pageId: dest.id)
        let base = args["replace"]?.boolValue == true ? [] : DeckEditing.trimmingTrailingSpacers(dest.items)
        config.setItems(base + items, in: container)
        return ("\(source.name) / \(page.name)", "\(target.name) / \(dest.name)", items.filter { !$0.isSpacer }.count)
    }

    // MARK: 에이전트 진단(zerodeck_agent)

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public func agent(args: [String: JSONValue]) async throws -> JSONValue {
        let operation = (nonEmpty(args["operation"]?.stringValue) ?? "status").lowercased()
        func need<T>(_ hook: T?, _ what: String) throws -> T {
            guard let hook else { throw DeckToolError("\(what)은(는) 맥 에이전트가 실행 중일 때만 할 수 있습니다.") }
            return hook
        }
        switch operation {
        case "status":
            var obj = host.agentStatus?() ?? [:]
            obj["operation"] = .string(operation)
            obj["agentVersion"] = .string(host.agentVersion)
            obj["running"] = .bool(host.agentStatus != nil)
            if let trusted = host.accessibilityTrusted?() { obj["accessibility"] = .bool(trusted) }
            if let scripts = host.scriptsAllowed?() { obj["scriptsAllowed"] = .bool(scripts) }
            if let devices = host.devices?() {
                obj["pairedDevices"] = .int(devices.count)
                obj["connectedDevices"] = .int(devices.filter(\.connected).count)
            }
            let config = try? configStore.loadOrCreate()
            obj["configVersion"] = config.map { .int($0.version) } ?? .null
            obj["configPath"] = .string(configStore.fileURL.path)
            obj["historyCount"] = .int(configStore.history().count)
            obj["historyLimit"] = .int(configStore.historyLimit)
            obj["backupCount"] = .int(listBackups().count)
            var hints: [String] = []
            if host.accessibilityTrusted?() == false {
                hints.append("손쉬운 사용 권한이 없어 단축키, 글자 입력, 미디어 키, 메뉴 읽기가 되지 않습니다. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent를 켜 주세요.")
            }
            if host.scriptsAllowed?() == false { hints.append("스크립트 동작(셸, AppleScript)이 꺼져 있습니다(메뉴 막대 창에서 켬).") }
            obj["hints"] = .array(hints.map(JSONValue.string))
            return .object(obj)
        case "devices":
            let devices = try need(host.devices, "연결된 아이패드 확인")()
            return .object([
                "operation": .string(operation),
                "devices": .array(devices.map { d -> JSONValue in
                    var o: [String: JSONValue] = ["id": .string(d.id), "name": .string(d.name),
                                                  "pairedAt": .string(Self.iso(d.pairedAt)), "connected": .bool(d.connected)]
                    if d.connected { o["appVersion"] = .string(d.appVersion ?? "1.0.15 이하(버전을 보내지 않음)") }
                    return .object(o)
                })
            ])
        case "pair":
            guard let info = try need(host.issuePairingCode, "페어링 번호 발급")() else {
                throw DeckToolError("페어링 번호를 만들지 못했습니다. 맥 에이전트 서버가 대기 중인지 확인해 주세요.")
            }
            var obj: [String: JSONValue] = [
                "ok": .bool(true), "operation": .string(operation),
                "code": .string(info.code),
                "howTo": .string("아이패드 zerodeck 앱의 연결 화면에서 이 맥을 고르고 번호를 입력하거나, 맥 메뉴 막대 창의 QR 코드를 아이패드 카메라로 읽어 주세요. 번호는 사용자가 직접 입력해야 합니다.")
            ]
            if let e = info.expiresAt { obj["expiresAt"] = .string(Self.iso(e)) }
            if let link = info.link { obj["qrLink"] = .string(link) }
            if let fp = info.shortFingerprint { obj["fingerprint"] = .string(fp) }
            return .object(obj)
        case "cancel_pair":
            try need(host.cancelPairingCode, "페어링 번호 취소")()
            return .object(["ok": .bool(true), "operation": .string(operation)])
        case "revoke":
            let devices = try need(host.devices, "페어링 해제")()
            guard let q = nonEmpty(args["deviceIdOrName"]?.stringValue) else {
                throw DeckToolError("해제할 기기 ID 또는 이름(deviceIdOrName)이 필요합니다. devices로 확인해 주세요.")
            }
            let found = devices.filter { $0.id == q || $0.name.caseInsensitiveCompare(q) == .orderedSame }
            guard let device = found.first else { throw DeckToolError("기기를 찾지 못했습니다: \(q)") }
            guard found.count == 1 else { throw DeckToolError("이름이 같은 기기가 여러 대입니다. 기기 ID로 지정해 주세요.") }
            guard args["confirm"]?.boolValue == true else {
                throw DeckToolError("'\(device.name)' 기기의 페어링을 해제하면 그 아이패드에서 다시 페어링해야 합니다. 사용자에게 확인한 뒤 confirm: true를 넣어 다시 요청해 주세요.")
            }
            try need(host.revokeDevice, "페어링 해제")(device.id)
            return .object(["ok": .bool(true), "operation": .string(operation), "revoked": .string(device.name)])
        case "check_update":
            let check = try need(host.checkUpdate, "업데이트 확인")
            do {
                let info = try await check()
                var obj: [String: JSONValue] = [
                    "operation": .string(operation),
                    "currentVersion": .string(info.currentVersion),
                    "latestVersion": .string(info.latestVersion),
                    "updateAvailable": .bool(info.updateAvailable)
                ]
                if let u = info.downloadURL { obj["downloadURL"] = .string(u) }
                if let u = info.releaseURL { obj["releaseURL"] = .string(u) }
                obj["howTo"] = .string(info.updateAvailable
                    ? "맥 메뉴 막대 창의 업데이트 버튼을 누르거나, Homebrew로 설치했다면 brew upgrade --cask zerodeck-agent를 실행해 주세요."
                    : "최신 버전입니다.")
                return .object(obj)
            } catch {
                throw DeckToolError("업데이트 정보를 가져오지 못했습니다: \(error.localizedDescription)")
            }
        case "logs":
            let lines = min(max(args["lines"]?.intValue ?? 50, 1), AgentLog.capacity)
            var obj: [String: JSONValue] = [
                "operation": .string(operation),
                "agentLog": .array(AgentLog.shared.recent(lines).map(JSONValue.string))
            ]
            if args["includeSystemLog"]?.boolValue == true {
                let read = try need(host.systemLog, "시스템 기록 조회")
                let minutes = min(max(args["minutes"]?.intValue ?? 10, 1), 120)
                obj["systemLog"] = .array(await read(minutes, lines).map(JSONValue.string))
            }
            return .object(obj)
        default:
            throw DeckToolError("지원하지 않는 에이전트 작업입니다: \(operation). status, devices, pair, cancel_pair, revoke, check_update, logs 중 하나를 써 주세요.")
        }
    }

    // MARK: 사용자 앱 묶음(zerodeck_manage_user_presets)

    func serializePreset(_ p: UserAppPreset, full: Bool) -> JSONValue {
        var obj: [String: JSONValue] = [
            "bundleId": .string(p.bundleId), "name": .string(p.name),
            "updatedAt": .string(Self.iso(p.updatedAt)),
            "buttonCount": .int(p.items.filter { !$0.isSpacer }.count)
        ]
        if full {
            obj["buttons"] = .array(p.items.enumerated().map { serializeItem($1, slot: $0) })
        } else {
            obj["titles"] = .array(p.items.compactMap {
                if case .button(let b) = $0 { return .string(b.title) }
                if case .folder(let f) = $0 { return .string(f.title) }
                return nil
            })
        }
        return .object(obj)
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    public func manageUserPresets(args: [String: JSONValue]) throws -> JSONValue {
        let operation = (nonEmpty(args["operation"]?.stringValue) ?? "list").lowercased()
        let bundleId = nonEmpty(args["bundleId"]?.stringValue)
        func requireBundle() throws -> String {
            guard let bundleId else { throw DeckToolError("앱 bundleId가 필요합니다.") }
            return bundleId
        }
        func store(_ preset: UserAppPreset) throws {
            let settings = try agentSettings.update { s in
                s.userPresets.removeAll { $0.bundleId == preset.bundleId }
                s.userPresets.append(preset)
                s.userPresets.sort { $0.bundleId < $1.bundleId }
            }
            host.onAgentSettingsChanged?(settings)
        }
        func displayName(_ id: String) -> String { appName(id) ?? id }
        switch operation {
        case "list":
            let presets = agentSettings.load().userPresets
            return .object([
                "operation": .string(operation),
                "presets": .array(presets.map { serializePreset($0, full: false) }),
                "note": .string("사용자 앱 묶음은 맥 에이전트에 보관합니다. 아이패드에 보이게 하려면 apply(또는 zerodeck_import_app_preset)로 앱별 프로필에 복사해 주세요.")
            ])
        case "get", "export":
            if let bundleId {
                guard let p = agentSettings.load().userPresets.first(where: { $0.bundleId == bundleId }) else {
                    throw DeckToolError("이 앱의 사용자 묶음이 없습니다: \(bundleId)")
                }
                var obj = serializePreset(p, full: true).objectValue ?? [:]
                obj["operation"] = .string(operation)
                if operation == "export" { obj["json"] = .string(String(decoding: try JSONEncoder.sortedISO.encode(p), as: UTF8.self)) }
                return .object(obj)
            }
            guard operation == "export" else { throw DeckToolError("조회할 앱 bundleId가 필요합니다.") }
            let all = agentSettings.load().userPresets
            return .object([
                "operation": .string(operation),
                "count": .int(all.count),
                "json": .string(String(decoding: try JSONEncoder.sortedISO.encode(all), as: UTF8.self))
            ])
        case "create":
            let id = try requireBundle()
            guard let array = args["buttons"]?.arrayValue, !array.isEmpty else {
                throw DeckToolError("묶음에 넣을 버튼 목록(buttons)이 필요합니다. 각 항목은 zerodeck_add_button과 같은 필드(title, action, iconType, iconValue, color, stateBinding)를 씁니다.")
            }
            var items: [DeckItem] = []
            for (i, element) in array.enumerated() {
                guard let obj = element.objectValue else { throw DeckToolError("buttons[\(i)]: 버튼 항목은 객체여야 합니다.") }
                do { items.append(.button(try buildButton(from: obj))) } catch {
                    throw DeckToolError("buttons[\(i)]: \(error.localizedDescription)")
                }
            }
            let preset = UserAppPreset(bundleId: id, name: nonEmpty(args["name"]?.stringValue) ?? displayName(id), items: items)
            try store(preset)
            var obj = serializePreset(preset, full: false).objectValue ?? [:]
            obj["ok"] = .bool(true)
            obj["operation"] = .string(operation)
            return .object(obj)
        case "save_from_profile":
            let config = try configStore.loadOrCreate()
            guard let pq = nonEmpty(args["profileNameOrId"]?.stringValue) else {
                throw DeckToolError("버튼을 가져올 프로필(profileNameOrId)이 필요합니다.")
            }
            let profile = try findProfile(in: config, query: pq)
            guard let id = bundleId ?? profile.bundleIds.first else {
                throw DeckToolError("이 프로필에 연결된 앱이 없습니다. 묶음을 둘 앱 bundleId를 지정해 주세요.")
            }
            let pages: [Page]
            if let q = nonEmpty(args["pageNameOrId"]?.stringValue) {
                guard let page = findPage(in: profile, query: q) else { throw DeckToolError("페이지를 찾지 못했습니다: \(q)") }
                pages = [page]
            } else {
                pages = profile.pages
            }
            let items = pages.flatMap { DeckEditing.trimmingTrailingSpacers($0.items) }.map(freshCopy)
            guard !items.isEmpty else { throw DeckToolError("가져올 버튼이 없습니다.") }
            let preset = UserAppPreset(bundleId: id, name: nonEmpty(args["name"]?.stringValue) ?? profile.name, items: items)
            try store(preset)
            var obj = serializePreset(preset, full: false).objectValue ?? [:]
            obj["ok"] = .bool(true)
            obj["operation"] = .string(operation)
            return .object(obj)
        case "copy_builtin":
            let id = try requireBundle()
            guard let builtin = AppButtonCatalog.buttons(for: id) else {
                throw DeckToolError("이 앱의 기본 버튼 묶음이 없습니다: \(id). zerodeck_list_app_presets로 목록을 확인해 주세요.")
            }
            let preset = UserAppPreset(bundleId: id, name: nonEmpty(args["name"]?.stringValue) ?? displayName(id), items: builtin.map(freshCopy))
            try store(preset)
            var obj = serializePreset(preset, full: false).objectValue ?? [:]
            obj["ok"] = .bool(true)
            obj["operation"] = .string(operation)
            return .object(obj)
        case "import":
            guard let raw = args["json"]?.stringValue ?? (try? args["preset"]?.encodeData()).map({ String(decoding: $0, as: UTF8.self) }) else {
                throw DeckToolError("가져올 묶음 JSON(json 문자열 또는 preset 객체)이 필요합니다.")
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let data = Data(raw.utf8)
            let list: [UserAppPreset]
            if let many = try? decoder.decode([UserAppPreset].self, from: data) {
                list = many
            } else if let one = try? decoder.decode(UserAppPreset.self, from: data) {
                list = [one]
            } else {
                throw DeckToolError("묶음 JSON 형식이 올바르지 않습니다. export로 만든 JSON을 넣어 주세요.")
            }
            for p in list {
                for case .button(let b) in p.items {
                    do { try b.action.validate() } catch {
                        throw DeckToolError("'\(p.bundleId)' 묶음의 '\(b.title)' 버튼 동작이 올바르지 않습니다: \(ActionCheck.describe(error))")
                    }
                }
            }
            for p in list { try store(UserAppPreset(bundleId: p.bundleId, name: p.name, items: p.items.map(freshCopy))) }
            return .object(["ok": .bool(true), "operation": .string(operation), "imported": .array(list.map { .string($0.bundleId) })])
        case "delete":
            let id = try requireBundle()
            guard agentSettings.load().userPresets.contains(where: { $0.bundleId == id }) else {
                throw DeckToolError("이 앱의 사용자 묶음이 없습니다: \(id)")
            }
            let settings = try agentSettings.update { $0.userPresets.removeAll { $0.bundleId == id } }
            host.onAgentSettingsChanged?(settings)
            return .object(["ok": .bool(true), "operation": .string(operation), "deleted": .string(id)])
        case "apply":
            var forwarded = args
            forwarded["source"] = .string("user")
            return try importAppPreset(args: forwarded)
        default:
            throw DeckToolError("지원하지 않는 사용자 묶음 작업입니다: \(operation). list, get, create, save_from_profile, copy_builtin, export, import, delete, apply 중 하나를 써 주세요.")
        }
    }

    /// 앱 묶음 항목(source: user, builtin, 비우면 사용자 묶음 먼저)
    func presetItems(bundleId: String, source: String?) throws -> (items: [DeckItem], source: String) {
        let user = agentSettings.load().userPresets.first { $0.bundleId == bundleId }
        switch source?.lowercased() {
        case "user":
            guard let user else { throw DeckToolError("이 앱의 사용자 묶음이 없습니다: \(bundleId)") }
            return (user.items, "user")
        case "builtin":
            guard let items = AppButtonCatalog.buttons(for: bundleId) else {
                throw DeckToolError("이 앱의 기본 버튼 묶음이 없습니다: \(bundleId)")
            }
            return (items, "builtin")
        case nil, "", "auto":
            if let user { return (user.items, "user") }
            guard let items = AppButtonCatalog.buttons(for: bundleId) else {
                throw DeckToolError("이 앱의 기본 버튼 묶음이 없습니다: \(bundleId)")
            }
            return (items, "builtin")
        default:
            throw DeckToolError("source는 user, builtin, auto 중 하나여야 합니다.")
        }
    }
}

extension JSONEncoder {
    static var sortedISO: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}
