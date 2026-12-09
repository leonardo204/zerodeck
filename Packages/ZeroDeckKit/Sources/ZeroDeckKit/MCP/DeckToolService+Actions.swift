import Foundation

// MARK: 즉시 실행, 동작 시험, 맥 정보

extension DeckToolService {
    /// 동작 검사 결과
    struct ActionReport {
        var errors: [String] = []
        var warnings: [String] = []
        /// 실행 전에 confirm: true가 필요한 이유
        var confirmReasons: [String] = []
        /// 맥에서 실행할 수 있는 동작인지(페이지 이동은 아이패드 안에서만 됨)
        var runnable = true
        var summary = ""
    }

    /// 키 이름 별칭(자주 틀리는 이름 → zerodeck 키 이름)
    static let keyAliases: [String: String] = [
        "enter": "return", "↩": "return", "esc": "escape", "backspace": "delete", "bksp": "delete",
        "del": "forwarddelete", "spacebar": "space", " ": "space", "pgup": "pageup", "pgdn": "pagedown",
        "page_up": "pageup", "page_down": "pagedown", "arrowleft": "left", "arrowright": "right",
        "arrowup": "up", "arrowdown": "down", "←": "left", "→": "right", "↑": "up", "↓": "down",
        "minus": "-", "plus": "=", "equal": "=", "comma": ",", "period": ".", "slash": "/", "backslash": "\\",
        "semicolon": ";", "quote": "'", "backtick": "`", "grave": "`", "leftbracket": "[", "rightbracket": "]",
    ]

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    /// 비슷한 이름(대소문자 무시, 포함 관계 또는 편집 거리 2 이하) 최대 count개
    static func similar(_ query: String, in names: [String], count: Int = 3) -> [String] {
        let q = query.lowercased()
        let scored = names.map { name -> (String, Int) in
            let n = name.lowercased()
            if n == q { return (name, 0) }
            if min(n.count, q.count) >= 3, n.contains(q) || q.contains(n) { return (name, 1) }
            return (name, levenshtein(q, n) + 1)
        }
        return scored.filter { $0.1 <= 3 }.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }.prefix(count).map(\.0)
    }

    func appName(_ bundleId: String) -> String? {
        if bundleId == ActionTarget.defaultBrowser { return "기본 브라우저" }
        return host.installedApps?().first { $0.bundleId == bundleId }?.name
            ?? appsProvider().first { $0.bundleId == bundleId }?.name
    }

    /// 앱 설치 여부. 확인할 방법이 없으면 nil
    func appInstalled(_ bundleId: String) -> Bool? {
        if bundleId == ActionTarget.defaultBrowser { return true }
        if let appPath = host.appPath { return appPath(bundleId) != nil }
        if let apps = host.installedApps?() { return apps.contains { $0.bundleId == bundleId } }
        let apps = appsProvider()
        return apps.isEmpty ? nil : apps.contains { $0.bundleId == bundleId }
    }

    /// 동작을 사람이 읽는 한국어로
    func describeAction(_ action: Action) -> String {
        func app(_ id: String) -> String { appName(id) ?? id }
        switch action {
        case .hotkey(let h):
            let target = h.target.map { " (\(app($0.bundleId))에)" } ?? " (지금 앞에 있는 앱에)"
            return "\(h.displayString) 단축키 입력\(target)"
        case .text(let t):
            let preview = t.text.count > 20 ? String(t.text.prefix(20)) + "..." : t.text
            let target = t.target.map { " (\(app($0.bundleId))에)" } ?? " (지금 앞에 있는 앱에)"
            return "글자 입력 \"\(preview)\"\(target)"
        case .appOpen(let id): return "\(app(id)) 열기"
        case .appQuit(let id): return "\(app(id)) 종료"
        case .openURL(let u): return "주소 열기 \(u)"
        case .openPath(let p): return "파일이나 폴더 열기 \(p)"
        case .media(let m):
            switch m {
            case .playPause: return "재생/일시 정지"
            case .next: return "다음 곡"
            case .previous: return "이전 곡"
            }
        case .volume(let v):
            switch v {
            case .up(let s): return "음량 \(s) 높이기"
            case .down(let s): return "음량 \(s) 낮추기"
            case .set(let value): return "음량 \(value)으로 맞추기"
            case .toggleMute: return "음소거 켜고 끄기"
            }
        case .shortcut(let name, _): return "단축어 '\(name)' 실행"
        case .appleScript: return "AppleScript 실행"
        case .shell(let cmd, _):
            return "셸 명령 실행: \(cmd.count > 40 ? String(cmd.prefix(40)) + "..." : cmd)"
        case .system(let c):
            switch c {
            case .lockScreen: return "화면 잠금"
            case .screenshot: return "스크린샷"
            case .missionControl: return "Mission Control"
            case .showDesktop: return "데스크탑 보기"
            case .sleepDisplay: return "디스플레이 끄기"
            }
        case .sequence(let steps): return "연속 동작 \(steps.count)단계(" + steps.map { describeAction($0.action) }.joined(separator: " → ") + ")"
        case .page: return "아이패드 페이지 이동"
        }
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func inspect(_ action: Action, prefix: String, config: DeckConfig?, shortcuts: [String]?, into r: inout ActionReport) {
        let p = prefix.isEmpty ? "" : "\(prefix): "
        do { try action.validate() } catch {
            if case .sequence = action {
                // 단계별로 아래에서 자세히 봅니다.
            } else {
                var message = "\(p)\(ActionCheck.describe(error))"
                if case .unknownKey(let key) = error {
                    let lower = key.lowercased()
                    if let alias = Self.keyAliases[lower] {
                        message += ". '\(alias)'을(를) 쓰세요"
                    } else if KeyCodes.code(for: lower) != nil {
                        message += ". 키 이름은 소문자로 써 주세요('\(lower)')"
                    } else {
                        let near = Self.similar(lower, in: Array(KeyCodes.table.keys))
                        if !near.isEmpty { message += ". 비슷한 키: \(near.joined(separator: ", "))" }
                        message += ". 전체 키 이름은 zerodeck_mac_info(operation: keys)로 볼 수 있습니다"
                    }
                }
                r.errors.append(message)
            }
        }
        func checkApp(_ id: String, role: String, isError: Bool) {
            guard !id.isEmpty else { return }
            switch appInstalled(id) {
            case false?:
                let near = Self.similar(id, in: (host.installedApps?().map(\.bundleId) ?? appsProvider().map(\.bundleId)))
                let hint = near.isEmpty ? " zerodeck_mac_info(operation: apps)로 정확한 bundleId를 찾아 주세요." : " 비슷한 앱: \(near.joined(separator: ", "))"
                let msg = "\(p)\(role) 앱을 이 맥에서 찾지 못했습니다(\(id)).\(hint)"
                if isError { r.errors.append(msg) } else { r.warnings.append(msg) }
            case nil:
                r.warnings.append("\(p)\(role) 앱 설치 여부는 맥 에이전트가 실행 중일 때만 확인할 수 있습니다(\(id)).")
            default:
                break
            }
        }
        switch action {
        case .hotkey(let h):
            if let t = h.target { checkApp(t.bundleId, role: "입력 대상", isError: true) }
            if h.target == nil { r.warnings.append("\(p)대상 앱(target)이 없어 지금 앞에 있는 앱으로 키가 들어갑니다. Claude Code에서 실행하면 터미널에 들어갈 수 있습니다.") }
            r.confirmReasons.append("키 입력을 보냅니다")
        case .text(let t):
            if let target = t.target { checkApp(target.bundleId, role: "입력 대상", isError: true) }
            if t.target == nil { r.warnings.append("\(p)대상 앱(target)이 없어 지금 앞에 있는 앱으로 글자가 들어갑니다.") }
            r.confirmReasons.append("글자를 입력합니다")
        case .appOpen(let id):
            checkApp(id, role: "열", isError: true)
        case .appQuit(let id):
            checkApp(id, role: "종료할", isError: false)
            r.confirmReasons.append("앱을 종료합니다(저장하지 않은 내용이 사라질 수 있습니다)")
        case .openURL(let u):
            if let url = URL(string: u), let scheme = url.scheme?.lowercased(), !["http", "https"].contains(scheme) {
                r.warnings.append("\(p)\(scheme):// 주소는 그 스킴을 여는 앱이 있어야 열립니다.")
            }
        case .openPath(let path):
            let expanded = (path as NSString).expandingTildeInPath
            if !path.isEmpty, !FileManager.default.fileExists(atPath: expanded) {
                r.errors.append("\(p)파일이나 폴더를 찾지 못했습니다: \(path)")
            }
        case .shortcut(let name, _):
            if let shortcuts {
                if shortcuts.isEmpty {
                    r.warnings.append("\(p)단축어 목록을 읽지 못해 '\(name)' 단축어가 있는지 확인하지 못했습니다.")
                } else if !shortcuts.contains(name) {
                    let near = Self.similar(name, in: shortcuts)
                    r.errors.append("\(p)'\(name)' 단축어가 없습니다." + (near.isEmpty ? "" : " 비슷한 단축어: \(near.joined(separator: ", "))"))
                }
            }
        case .appleScript, .shell:
            if host.scriptsAllowed?() == false {
                r.warnings.append("\(p)맥 에이전트 메뉴 막대 창에서 '스크립트 동작 허용'이 꺼져 있어 실행되지 않습니다.")
            }
            r.confirmReasons.append("스크립트를 실행합니다")
        case .system(let c):
            if c == .lockScreen { r.confirmReasons.append("화면을 잠급니다") }
            if c == .sleepDisplay { r.confirmReasons.append("디스플레이를 끕니다") }
        case .sequence(let steps):
            if steps.isEmpty { r.errors.append("\(p)연속 동작에 단계(steps)가 없습니다") }
            if steps.count > Action.maxSequenceSteps {
                r.errors.append("\(p)연속 동작은 최대 \(Action.maxSequenceSteps)단계입니다(\(steps.count))")
            }
            if steps.contains(where: { if case .sequence = $0.action { true } else { false } }) {
                r.errors.append("\(p)연속 동작 안에 연속 동작을 넣을 수 없습니다")
            }
            for (i, step) in steps.enumerated() {
                if step.delayMs < 0 || step.delayMs > 10_000 {
                    r.errors.append("\(p)steps[\(i)]: 단계 사이 대기 시간은 0~10000ms여야 합니다(\(step.delayMs))")
                }
                inspect(step.action, prefix: "\(prefix.isEmpty ? "" : prefix + " > ")steps[\(i)]", config: config, shortcuts: shortcuts, into: &r)
            }
        case .page(let id):
            r.runnable = false
            if let config, !config.profiles.contains(where: { $0.pages.contains { $0.id == id } }) {
                r.errors.append("\(p)이동할 페이지가 설정에 없습니다(\(id.uuidString)).")
            }
            r.warnings.append("\(p)페이지 이동은 아이패드 안에서만 동작해 맥에서 바로 실행할 수 없습니다.")
        case .media, .volume:
            break
        }
        if action.requiresAccessibility, host.accessibilityTrusted?() == false {
            r.warnings.append("\(p)손쉬운 사용 권한이 없어 실행하면 실패합니다. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent를 켜 주세요.")
        }
    }

    func checkAction(_ action: Action) async -> ActionReport {
        var report = ActionReport()
        report.summary = describeAction(action)
        let config = try? configStore.loadOrCreate()
        var needsShortcuts = false
        func scan(_ a: Action) {
            if case .shortcut = a { needsShortcuts = true }
            if case .sequence(let steps) = a { steps.forEach { scan($0.action) } }
        }
        scan(action)
        let shortcuts: [String]? = needsShortcuts ? await shortcutsProvider() : nil
        inspect(action, prefix: "", config: config, shortcuts: shortcuts, into: &report)
        var seen = Set<String>()
        report.confirmReasons = report.confirmReasons.filter { seen.insert($0).inserted }
        return report
    }

    /// 인자에서 동작을 꺼냅니다(action 객체 또는 저장된 버튼).
    func resolveAction(_ args: [String: JSONValue]) throws -> (Action, button: DeckButton?, location: String?) {
        if let value = args["action"], value != .null {
            do {
                return (try JSONDecoder().decode(Action.self, from: try value.encodeData()), nil, nil)
            } catch {
                throw DeckToolError("동작(action) 형식이 올바르지 않습니다: \(error). zerodeck_describe_actions로 형식을 확인해 주세요.")
            }
        }
        guard let query = nonEmpty(args["buttonIdOrTitle"]?.stringValue) else {
            throw DeckToolError("실행하거나 시험할 동작(action) 또는 저장된 버튼(buttonIdOrTitle)이 필요합니다.")
        }
        let config = try configStore.loadOrCreate()
        let match = try locateButton(in: config, query: query, pageQuery: args["pageNameOrId"]?.stringValue,
                                     pinnedOnly: args["pinned"]?.boolValue, profileQuery: args["profileNameOrId"]?.stringValue)
        let location: String = switch match.location {
        case .pinned: "고정 버튼"
        case .container(_, let name): name
        }
        return (match.button.action, match.button, location)
    }

    func serializeReport(_ r: ActionReport) -> [String: JSONValue] {
        [
            "valid": .bool(r.errors.isEmpty),
            "runnableOnMac": .bool(r.runnable),
            "summary": .string(r.summary),
            "errors": .array(r.errors.map(JSONValue.string)),
            "warnings": .array(r.warnings.map(JSONValue.string)),
            "needsConfirm": .bool(!r.confirmReasons.isEmpty),
            "confirmReasons": .array(r.confirmReasons.map(JSONValue.string))
        ]
    }

    /// zerodeck_action: run(지금 맥에서 실행), check(저장하지 않고 검사만)
    public func action(args: [String: JSONValue]) async throws -> JSONValue {
        let operation = (nonEmpty(args["operation"]?.stringValue) ?? "run").lowercased()
        guard ["run", "check"].contains(operation) else {
            throw DeckToolError("지원하지 않는 작업입니다: \(operation). run 또는 check를 써 주세요.")
        }
        let action: Action
        let button: DeckButton?
        let location: String?
        do {
            (action, button, location) = try resolveAction(args)
        } catch {
            if operation == "check", args["action"] != nil {
                return .object([
                    "operation": .string("check"),
                    "valid": .bool(false),
                    "errors": .array([.string(error.localizedDescription)]),
                    "warnings": .array([]),
                    "needsConfirm": .bool(false)
                ])
            }
            throw error
        }
        let report = await checkAction(action)
        var result = serializeReport(report)
        result["operation"] = .string(operation)
        result["action"] = (try? JSONValue.fromEncodable(action)) ?? .null
        if let button {
            result["button"] = .object(["id": .string(button.id.uuidString), "title": .string(button.title),
                                        "location": .string(location ?? "")])
        }
        if operation == "check" { return .object(result) }

        guard report.runnable else {
            throw DeckToolError("페이지 이동 동작은 아이패드 안에서만 동작해 맥에서 실행할 수 없습니다.")
        }
        guard report.errors.isEmpty else {
            throw DeckToolError("실행하지 않았습니다. 동작에 문제가 있습니다: " + report.errors.joined(separator: " / "))
        }
        if !report.confirmReasons.isEmpty, args["confirm"]?.boolValue != true {
            throw DeckToolError("'\(report.summary)' 동작은 \(report.confirmReasons.joined(separator: ", ")). 사용자에게 확인한 뒤 confirm: true를 넣어 다시 요청해 주세요.")
        }
        guard let run = host.runAction else {
            throw DeckToolError("동작 실행은 맥 에이전트가 실행 중일 때만 할 수 있습니다.")
        }
        let outcome = await run(action)
        result["ok"] = .bool(outcome.ok)
        result["elapsedMs"] = .int(outcome.elapsedMs)
        if let code = outcome.errorCode {
            result["errorCode"] = .string(code.rawValue)
            result["message"] = .string(outcome.message.map { "\(code.userMessage) (\($0))" } ?? code.userMessage)
        } else {
            result["message"] = .string("실행했습니다: \(report.summary)")
        }
        return .object(result)
    }

    // MARK: 맥 정보

    public func macInfo(args: [String: JSONValue]) async throws -> JSONValue {
        let operation = (nonEmpty(args["operation"]?.stringValue) ?? "front").lowercased()
        let query = nonEmpty(args["query"]?.stringValue)
        func matches(_ fields: String...) -> Bool {
            guard let query else { return true }
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
        func need<T>(_ hook: T?, _ what: String) throws -> T {
            guard let hook else { throw DeckToolError("\(what)은(는) 맥 에이전트가 실행 중일 때만 확인할 수 있습니다.") }
            return hook
        }
        let limit = min(max(args["limit"]?.intValue ?? 200, 1), 1000)
        switch operation {
        case "apps":
            let apps: [AppDetail]
            if let installed = host.installedApps {
                apps = installed()
            } else {
                apps = appsProvider().map { AppDetail(name: $0.name, bundleId: $0.bundleId, path: "") }
            }
            let filtered = apps.filter { matches($0.name, $0.bundleId, $0.path) }
            return .object([
                "operation": .string(operation),
                "total": .int(filtered.count),
                "apps": .array(filtered.prefix(limit).map { a in
                    .object(["name": .string(a.name), "bundleId": .string(a.bundleId), "path": .string(a.path)])
                })
            ])
        case "dock":
            let dock = try need(host.dockApps, "Dock 앱 목록")()
            return .object([
                "operation": .string(operation),
                "apps": .array(dock.map { .object(["name": .string($0.name), "bundleId": .string($0.bundleId)]) })
            ])
        case "running":
            let running = try need(host.runningApps, "실행 중인 앱 목록")().filter { matches($0.name, $0.bundleId) }
            return .object([
                "operation": .string(operation),
                "total": .int(running.count),
                "apps": .array(running.prefix(limit).map { a in
                    .object(["name": .string(a.name), "bundleId": .string(a.bundleId), "pid": .int(Int(a.pid)),
                             "active": .bool(a.active), "hidden": .bool(a.hidden)])
                })
            ])
        case "front":
            let front = try need(host.frontApp, "앞에 있는 앱")()
            var result: [String: JSONValue] = ["operation": .string(operation)]
            if let front {
                result["app"] = .object(["name": .string(front.name), "bundleId": .string(front.bundleId)])
                if let config = try? configStore.loadOrCreate() {
                    let profile = config.profiles.first { $0.id != config.defaultProfileId && $0.bundleIds.contains(front.bundleId) }
                    result["linkedProfile"] = profile.map { .string($0.name) } ?? .null
                    result["hasBuiltinPreset"] = .bool(AppButtonCatalog.buttons(for: front.bundleId) != nil)
                    result["hasUserPreset"] = .bool(agentSettings.load().userPresets.contains { $0.bundleId == front.bundleId })
                    result["currentTabSource"] = .string(profile != nil ? "프로필(\(profile!.name))"
                        : (AppButtonCatalog.buttons(for: front.bundleId) != nil ? "앱별 기본 묶음" : "기본 단축키"))
                }
            } else {
                result["app"] = .null
            }
            return .object(result)
        case "shortcuts":
            let names = await shortcutsProvider()
            let filtered = names.filter { matches($0) }
            var result: [String: JSONValue] = [
                "operation": .string(operation),
                "total": .int(filtered.count),
                "shortcuts": .array(filtered.prefix(limit).map(JSONValue.string))
            ]
            if names.isEmpty { result["message"] = .string("단축어가 없거나 목록을 읽지 못했습니다(맥 에이전트가 실행 중이어야 합니다).") }
            return .object(result)
        case "menu", "menus":
            let read = try need(host.menuTree, "메뉴 막대 항목")
            let depth = min(max(args["maxDepth"]?.intValue ?? 3, 1), 6)
            do {
                return try await read(nonEmpty(args["bundleId"]?.stringValue), depth, args["includeDisabled"]?.boolValue ?? true)
            } catch {
                throw DeckToolError(error.localizedDescription)
            }
        case "keys":
            let all = KeyCodes.table.keys.sorted()
            let letters = all.filter { $0.count == 1 && $0.first!.isLetter }
            let digits = all.filter { $0.count == 1 && $0.first!.isNumber }
            let symbols = all.filter { $0.count == 1 && !$0.first!.isLetter && !$0.first!.isNumber }
            let function = all.filter { $0.count >= 2 && $0.hasPrefix("f") && Int($0.dropFirst()) != nil }
                .sorted { Int($0.dropFirst())! < Int($1.dropFirst())! }
            let special = all.filter { $0.count >= 2 && !function.contains($0) }
            return .object([
                "operation": .string(operation),
                "letters": .array(letters.map(JSONValue.string)),
                "digits": .array(digits.map(JSONValue.string)),
                "symbols": .array(symbols.map(JSONValue.string)),
                "special": .array(special.map { .object(["key": .string($0), "display": .string(KeyCodes.displayName(for: $0))]) }),
                "function": .array(function.map(JSONValue.string)),
                "modifiers": .array(KeyModifier.allCases.map { .string($0.rawValue) }),
                "aliases": .object(Dictionary(uniqueKeysWithValues: Self.keyAliases.filter { $0.key.count > 1 }.map { ($0.key, JSONValue.string($0.value)) })),
                "note": .string("hotkey 동작의 key에는 위 이름을 소문자로 씁니다. 예: {type:'hotkey', key:'t', modifiers:['cmd','shift']}")
            ])
        case "stats", "status":
            let read = try need(host.systemStats, "맥 상태 수치")
            guard let s = await read() else { throw DeckToolError("맥 상태를 읽지 못했습니다.") }
            return .object(serializeStats(s))
        default:
            throw DeckToolError("지원하지 않는 맥 정보 작업입니다: \(operation). apps, dock, running, front, shortcuts, menu, keys, stats 중 하나를 써 주세요.")
        }
    }

    static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    static func bytesText(_ b: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(b), i = 0
        while v >= 1024, i < units.count - 1 { v /= 1024; i += 1 }
        return i == 0 ? "\(b) B" : String(format: "%.1f %@", v, units[i])
    }

    func serializeStats(_ s: SystemStatsPayload) -> [String: JSONValue] {
        let config = try? configStore.loadOrCreate()
        let thresholds = StatThresholds()
        let culprit = config?.culpritApps ?? CulpritAppsConfig()
        func level(_ kind: StatusItemKind) -> String {
            switch thresholds.level(kind, s) {
            case .normal: "normal"
            case .warning: "warning"
            case .critical: "critical"
            }
        }
        var items: [String: JSONValue] = [:]
        items["cpu"] = .object(["percent": .double(Self.round1(s.cpu)), "cores": s.cpuCores.map(JSONValue.int) ?? .null, "level": .string(level(.cpu))])
        if s.memTotal > 0 {
            items["memory"] = .object([
                "percent": .double(Self.round1(Double(s.memUsed) / Double(s.memTotal) * 100)),
                "used": .string(Self.bytesText(s.memUsed)), "total": .string(Self.bytesText(s.memTotal)),
                "level": .string(level(.memory))
            ])
        }
        if let u = s.diskUsed, let t = s.diskTotal, t > 0 {
            items["disk"] = .object([
                "percent": .double(Self.round1(Double(u) / Double(t) * 100)),
                "used": .string(Self.bytesText(u)), "total": .string(Self.bytesText(t)),
                "free": .string(Self.bytesText(t > u ? t - u : 0)), "level": .string(level(.disk))
            ])
        }
        if let p = s.batteryPercent {
            items["battery"] = .object(["percent": .int(p), "charging": s.batteryCharging.map(JSONValue.bool) ?? .null, "level": .string(level(.battery))])
        } else {
            items["battery"] = .object(["available": .bool(false)])
        }
        if let up = s.uptimeSec {
            let days = Int(up) / 86_400, hours = Int(up) % 86_400 / 3600, minutes = Int(up) % 3600 / 60
            items["uptime"] = .object(["seconds": .int(Int(up)), "text": .string("\(days)일 \(hours)시간 \(minutes)분"), "level": .string(level(.uptime))])
        }
        if let l = s.load1 {
            var load: [String: JSONValue] = ["load1": .double((l * 100).rounded() / 100), "level": .string(level(.load))]
            if let c = s.cpuCores, c > 0 { load["perCore"] = .double((l / Double(c) * 100).rounded() / 100) }
            items["load"] = .object(load)
        }
        items["netIn"] = .object(["bytesPerSec": .int(Int(s.netIn)), "text": .string(Self.bytesText(s.netIn) + "/s")])
        items["netOut"] = .object(["bytesPerSec": .int(Int(s.netOut)), "text": .string(Self.bytesText(s.netOut) + "/s")])
        let display = config?.statusDisplay ?? StatusDisplayConfig()
        return [
            "operation": .string("stats"),
            "items": .object(items),
            "statusBar": .array(display.items.map { .object(["item": .string($0.item.rawValue), "title": .string($0.item.title), "on": .bool($0.on)]) }),
            "culpritAlerting": .array(culprit.kinds.filter { culprit.alertingKinds(s).contains($0) }.map { .string($0.rawValue) }),
            "note": .string("level은 아이패드 기본 경고 기준(CPU 85%, 메모리 88%, 디스크 90%, 배터리 20%, 부하 코어당 1.0, 켜진 시간 14일)으로 계산했습니다. 아이패드에서 경고 기준을 바꿨다면 아이패드 표시와 다를 수 있습니다. culpritAlerting은 원인 앱 기능의 기준(zerodeck_manage_culprit_apps)으로 본 주의 항목입니다.")
        ]
    }
}
