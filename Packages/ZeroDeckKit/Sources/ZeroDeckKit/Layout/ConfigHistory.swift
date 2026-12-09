import Foundation

// MARK: 설정 변경 이력, 백업, 비교, 검사와 수리

/// 설정을 한 번 저장할 때 남기는 기록. config는 바뀌기 전 설정입니다.
public struct ConfigHistoryEntry: Codable, Equatable, Sendable {
    /// 바뀌기 전 설정 버전(항목 번호)
    public var key: Int
    /// 이 저장으로 바뀐 뒤의 버전
    public var newVersion: Int
    public var savedAt: Date
    /// 저장한 곳(아이패드, Claude Code, Dock 동기화, 되돌리기 등)
    public var source: String
    /// 되돌리기로 저장했으면 되살린 이력 항목 번호
    public var restoredFrom: Int?
    public var config: DeckConfig

    public init(key: Int, newVersion: Int, savedAt: Date, source: String, restoredFrom: Int? = nil, config: DeckConfig) {
        self.key = key
        self.newVersion = newVersion
        self.savedAt = savedAt
        self.source = source
        self.restoredFrom = restoredFrom
        self.config = config
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

/// 백업 파일 형식. 설정(config)과 맥 에이전트 전용 설정(agentSettings)을 함께 담습니다.
/// 복원할 때는 이 형식과 config.json 그대로(DeckConfig)인 파일을 모두 읽습니다.
public struct ConfigBackup: Codable, Sendable {
    public static let format = "zerodeck-backup"
    public var format: String
    public var createdAt: Date
    public var agentVersion: String
    public var note: String?
    public var config: DeckConfig
    public var agentSettings: AgentSettings?

    public init(createdAt: Date = Date(), agentVersion: String, note: String?, config: DeckConfig, agentSettings: AgentSettings?) {
        self.format = Self.format
        self.createdAt = createdAt
        self.agentVersion = agentVersion
        self.note = note
        self.config = config
        self.agentSettings = agentSettings
    }

    /// 백업 파일 내용을 읽습니다(백업 형식 또는 DeckConfig 그대로).
    public static func decode(_ data: Data) throws -> ConfigBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let backup = try? decoder.decode(ConfigBackup.self, from: data), backup.format == format {
            return backup
        }
        let config = try JSONDecoder().decode(DeckConfig.self, from: data)
        return ConfigBackup(createdAt: Date(timeIntervalSince1970: 0), agentVersion: "?", note: nil, config: config, agentSettings: nil)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// 백업 파일 이름에 쓰는 시각(로컬 시간, 예 20261209-153012)
    public static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }
}

/// 두 설정의 차이 요약
public enum ConfigDiff {
    public struct Summary: Equatable, Sendable {
        public var lines: [String] = []
        public var addedButtons = 0
        public var removedButtons = 0
        public var changedButtons = 0
        public var isEmpty: Bool { lines.isEmpty }
    }

    private struct Placed {
        var item: DeckItem
        var place: String
    }

    private static func items(_ config: DeckConfig) -> [UUID: Placed] {
        var result: [UUID: Placed] = [:]
        func visit(_ items: [DeckItem], _ place: String) {
            for item in items where !item.isSpacer {
                result[item.id] = Placed(item: item, place: place)
                if case .folder(let f) = item { visit(f.items, "\(place) > \(f.title)") }
            }
        }
        for profile in config.profiles {
            for page in profile.pages { visit(page.items, "\(profile.name) / \(page.name)") }
        }
        visit(config.pinned.map { .button($0) }, "고정 버튼")
        return result
    }

    private static func title(_ item: DeckItem) -> String {
        switch item {
        case .button(let b): b.title
        case .folder(let f): "폴더 \(f.title)"
        case .spacer: "빈칸"
        }
    }

    /// old에서 new로 바뀐 내용
    public static func summarize(from old: DeckConfig, to new: DeckConfig, maxLines: Int = 40) -> Summary {
        var s = Summary()
        let oldProfiles = Dictionary(old.profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newProfiles = Dictionary(new.profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in new.profiles where oldProfiles[p.id] == nil { s.lines.append("프로필 추가: \(p.name)") }
        for p in old.profiles where newProfiles[p.id] == nil { s.lines.append("프로필 삭제: \(p.name)") }
        for p in new.profiles {
            guard let o = oldProfiles[p.id] else { continue }
            if o.name != p.name { s.lines.append("프로필 이름 변경: \(o.name) → \(p.name)") }
            if o.bundleIds != p.bundleIds { s.lines.append("프로필 연결 앱 변경: \(p.name)") }
            let oldPages = Dictionary(o.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let newPages = Dictionary(p.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for page in p.pages where oldPages[page.id] == nil { s.lines.append("페이지 추가: \(p.name) / \(page.name)") }
            for page in o.pages where newPages[page.id] == nil { s.lines.append("페이지 삭제: \(o.name) / \(page.name)") }
            for page in p.pages {
                if let op = oldPages[page.id], op.name != page.name {
                    s.lines.append("페이지 이름 변경: \(op.name) → \(page.name)")
                }
            }
            if o.pages.map(\.id) != p.pages.map(\.id), Set(o.pages.map(\.id)) == Set(p.pages.map(\.id)) {
                s.lines.append("페이지 순서 변경: \(p.name)")
            }
        }
        let oldItems = items(old), newItems = items(new)
        for (id, placed) in newItems.sorted(by: { $0.value.place < $1.value.place }) where oldItems[id] == nil {
            s.addedButtons += 1
            s.lines.append("추가: \(title(placed.item)) (\(placed.place))")
        }
        for (id, placed) in oldItems.sorted(by: { $0.value.place < $1.value.place }) where newItems[id] == nil {
            s.removedButtons += 1
            s.lines.append("삭제: \(title(placed.item)) (\(placed.place))")
        }
        for (id, placed) in newItems.sorted(by: { $0.value.place < $1.value.place }) {
            guard let o = oldItems[id] else { continue }
            var changes: [String] = []
            switch (o.item, placed.item) {
            case (.button(let a), .button(let b)):
                if a.title != b.title { changes.append("이름 \(a.title) → \(b.title)") }
                if a.action != b.action { changes.append("동작") }
                if a.icon != b.icon { changes.append("아이콘") }
                if a.style != b.style { changes.append("색상") }
                if a.stateBinding != b.stateBinding { changes.append("상태 표시") }
            case (.folder(let a), .folder(let b)):
                if a.title != b.title { changes.append("이름 \(a.title) → \(b.title)") }
                if a.icon != b.icon || a.style != b.style { changes.append("모양") }
            default:
                break
            }
            if o.place != placed.place { changes.append("위치 \(o.place) → \(placed.place)") }
            if !changes.isEmpty {
                s.changedButtons += 1
                s.lines.append("변경: \(title(placed.item)) (\(changes.joined(separator: ", ")))")
            }
        }
        if old.autoSwitch != new.autoSwitch { s.lines.append("프로필 자동 전환: \(new.autoSwitch ? "켬" : "끔")") }
        if old.statusDisplay != new.statusDisplay { s.lines.append("맥 상태 표시줄 항목 변경") }
        if old.culpritApps != new.culpritApps { s.lines.append("원인 앱 표시 설정 변경") }
        if old.ipadSettings != new.ipadSettings { s.lines.append("아이패드 화면 설정 변경") }
        if s.lines.count > maxLines {
            let more = s.lines.count - maxLines
            s.lines = Array(s.lines.prefix(maxLines)) + ["외 \(more)건"]
        }
        return s
    }
}

/// 설정 검사와 자동 수리
public enum ConfigDoctor {
    public enum Severity: String, Sendable {
        case error, warning, info
    }

    public struct Issue: Equatable, Sendable {
        public var code: String
        public var severity: Severity
        public var message: String
        /// 자동 수리(repair)로 고칠 수 있는지
        public var fixable: Bool
    }

    public struct Options: Sendable {
        /// 버튼이 하나도 없는 페이지를 지울지(프로필의 마지막 페이지는 남김)
        public var removeEmptyPages: Bool
        public init(removeEmptyPages: Bool = false) { self.removeEmptyPages = removeEmptyPages }
    }

    /// 검사만 합니다. imageExists가 있으면 이미지 아이콘 파일도 확인합니다.
    public static func check(_ config: DeckConfig, imageExists: ((String) -> Bool)? = nil) -> [Issue] {
        run(config, imageExists: imageExists, options: Options()).issues
    }

    /// 고칠 수 있는 문제를 고친 설정과 고친 내용, 남은 문제를 돌려줍니다.
    public static func repair(_ config: DeckConfig, imageExists: ((String) -> Bool)? = nil,
                              options: Options = Options()) -> (config: DeckConfig, fixed: [String], remaining: [Issue]) {
        let result = run(config, imageExists: imageExists, options: options)
        let remaining = check(result.config, imageExists: imageExists)
        return (result.config, result.fixed, remaining)
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private static func run(_ input: DeckConfig, imageExists: ((String) -> Bool)?,
                            options: Options) -> (config: DeckConfig, issues: [Issue], fixed: [String]) {
        var config = input
        var issues: [Issue] = []
        var fixed: [String] = []
        func issue(_ code: String, _ severity: Severity, _ message: String, fixable: Bool) {
            issues.append(Issue(code: code, severity: severity, message: message, fixable: fixable))
        }

        // 프로필이 없으면 기본 설정 일부로 채울 수 없으니 알리기만 합니다.
        if config.profiles.isEmpty {
            issue("no_profiles", .error, "프로필이 하나도 없습니다.", fixable: false)
            return (config, issues, fixed)
        }
        if !config.profiles.contains(where: { $0.id == config.defaultProfileId }) {
            issue("unknown_default_profile", .error, "기본 프로필 ID가 프로필 목록에 없습니다.", fixable: true)
            config.defaultProfileId = config.profiles[0].id
            fixed.append("기본 프로필을 첫 프로필(\(config.profiles[0].name))로 정했습니다.")
        }

        // 이름 없는 프로필, 페이지가 없는 프로필
        for pi in config.profiles.indices {
            if config.profiles[pi].name.trimmingCharacters(in: .whitespaces).isEmpty {
                issue("empty_profile_name", .warning, "이름 없는 프로필이 있습니다.", fixable: true)
                config.profiles[pi].name = "이름 없는 프로필 \(pi + 1)"
                fixed.append("이름 없는 프로필에 '\(config.profiles[pi].name)' 이름을 붙였습니다.")
            }
            if config.profiles[pi].pages.isEmpty {
                issue("profile_without_pages", .error, "'\(config.profiles[pi].name)' 프로필에 페이지가 없습니다.", fixable: true)
                config.profiles[pi].pages = [Page(name: "버튼", symbol: "square.grid.2x2", items: [])]
                fixed.append("'\(config.profiles[pi].name)' 프로필에 빈 페이지 '버튼'을 넣었습니다.")
            }
        }

        // 같은 이름의 프로필
        var names: [String: Int] = [:]
        for p in config.profiles { names[p.name.lowercased(), default: 0] += 1 }
        for (name, count) in names where count > 1 {
            issue("duplicate_profile_name", .warning, "이름이 같은 프로필이 \(count)개 있습니다(\(name)). 이름으로 찾을 때 헷갈릴 수 있습니다.", fixable: false)
        }

        // 여러 앱별 프로필에 연결된 앱: 처음 프로필에만 남김
        var owner: [String: UUID] = [:]
        for pi in config.profiles.indices where config.profiles[pi].id != config.defaultProfileId {
            var kept: [String] = []
            for id in config.profiles[pi].bundleIds {
                if let other = owner[id], other != config.profiles[pi].id {
                    let otherName = config.profiles.first { $0.id == other }?.name ?? ""
                    issue("bundle_conflict", .warning, "'\(id)' 앱이 '\(otherName)'와 '\(config.profiles[pi].name)' 프로필에 함께 연결되어 있습니다.", fixable: true)
                    fixed.append("'\(id)' 앱을 '\(config.profiles[pi].name)' 프로필에서 뺐습니다('\(otherName)'에 남김).")
                } else if !kept.contains(id) {
                    owner[id] = config.profiles[pi].id
                    kept.append(id)
                }
            }
            config.profiles[pi].bundleIds = kept
        }

        // 폴더 안 폴더: 폴더 안 항목을 바깥 폴더에 펼침
        func flatten(_ items: [DeckItem], where place: String) -> [DeckItem] {
            items.flatMap { item -> [DeckItem] in
                if case .folder(let inner) = item {
                    issue("nested_folder", .error, "폴더 안에 폴더가 있습니다(\(place) > \(inner.title)).", fixable: true)
                    fixed.append("\(place) 안의 '\(inner.title)' 폴더를 풀어 항목을 꺼냈습니다.")
                    return flatten(inner.items, where: place)
                }
                return [item]
            }
        }
        for pi in config.profiles.indices {
            for gi in config.profiles[pi].pages.indices {
                let page = config.profiles[pi].pages[gi]
                config.profiles[pi].pages[gi].items = page.items.map { item in
                    guard case .folder(var f) = item else { return item }
                    f.items = flatten(f.items, where: "\(page.name) > \(f.title)")
                    return .folder(f)
                }
            }
        }

        // 고정 버튼 개수
        if config.pinned.count > DeckConfig.maxPinned {
            issue("too_many_pinned", .error, "고정 버튼이 \(config.pinned.count)개로 최대 \(DeckConfig.maxPinned)개를 넘습니다.", fixable: true)
            let dropped = config.pinned.dropFirst(DeckConfig.maxPinned).map(\.title)
            config.pinned = Array(config.pinned.prefix(DeckConfig.maxPinned))
            fixed.append("고정 버튼 뒤쪽 \(dropped.count)개(\(dropped.joined(separator: ", ")))를 뺐습니다.")
        }

        // ID 중복: 처음 것만 두고 나머지는 새 ID
        var seen = Set<UUID>()
        func unique(_ id: inout UUID, _ what: String) {
            if !seen.insert(id).inserted {
                issue("duplicate_id", .error, "ID가 겹치는 항목이 있습니다(\(what)).", fixable: true)
                id = UUID()
                seen.insert(id)
                fixed.append("ID가 겹친 \(what)에 새 ID를 붙였습니다.")
            }
        }
        func uniqueItems(_ items: inout [DeckItem]) {
            for i in items.indices {
                switch items[i] {
                case .button(var b):
                    unique(&b.id, "버튼 \(b.title)")
                    items[i] = .button(b)
                case .folder(var f):
                    unique(&f.id, "폴더 \(f.title)")
                    uniqueItems(&f.items)
                    items[i] = .folder(f)
                case .spacer(var id):
                    unique(&id, "빈칸")
                    items[i] = .spacer(id: id)
                }
            }
        }
        for pi in config.profiles.indices {
            unique(&config.profiles[pi].id, "프로필 \(config.profiles[pi].name)")
            for gi in config.profiles[pi].pages.indices {
                unique(&config.profiles[pi].pages[gi].id, "페이지 \(config.profiles[pi].pages[gi].name)")
                uniqueItems(&config.profiles[pi].pages[gi].items)
            }
        }
        for i in config.pinned.indices { unique(&config.pinned[i].id, "고정 버튼 \(config.pinned[i].title)") }

        // 동작, 페이지 이동 대상, 이미지 아이콘
        let pageIds = Set(config.profiles.flatMap { $0.pages.map(\.id) })
        func inspect(_ items: inout [DeckItem], _ place: String) {
            for i in items.indices {
                switch items[i] {
                case .button(var b):
                    do { try b.action.validate() } catch {
                        issue("invalid_action", .error, "'\(b.title)' 버튼(\(place))의 동작이 올바르지 않습니다: \(ActionCheck.describe(error)).", fixable: false)
                    }
                    if case .page(let target) = b.action, !pageIds.contains(target) {
                        issue("broken_page_link", .warning, "'\(b.title)' 버튼(\(place))이 없는 페이지로 이동합니다. 누르면 아무 일도 일어나지 않습니다.", fixable: false)
                    }
                    if case .image(let sha) = b.icon, let imageExists, !imageExists(sha) {
                        issue("missing_image", .error, "'\(b.title)' 버튼(\(place))의 이미지 파일이 없습니다.", fixable: true)
                        b.icon = .symbol("photo")
                        items[i] = .button(b)
                        fixed.append("'\(b.title)' 버튼의 없는 이미지 아이콘을 기본 아이콘으로 바꿨습니다.")
                    }
                case .folder(var f):
                    if case .image(let sha) = f.icon, let imageExists, !imageExists(sha) {
                        issue("missing_image", .error, "'\(f.title)' 폴더(\(place))의 이미지 파일이 없습니다.", fixable: true)
                        f.icon = .symbol("folder.fill")
                        fixed.append("'\(f.title)' 폴더의 없는 이미지 아이콘을 기본 아이콘으로 바꿨습니다.")
                    }
                    inspect(&f.items, "\(place) > \(f.title)")
                    items[i] = .folder(f)
                case .spacer:
                    break
                }
            }
        }
        for pi in config.profiles.indices {
            for gi in config.profiles[pi].pages.indices {
                let place = "\(config.profiles[pi].name) / \(config.profiles[pi].pages[gi].name)"
                inspect(&config.profiles[pi].pages[gi].items, place)
            }
        }
        var pinnedItems = config.pinned.map { DeckItem.button($0) }
        inspect(&pinnedItems, "고정 버튼")
        config.pinned = pinnedItems.compactMap { if case .button(let b) = $0 { b } else { nil } }

        // 빈 페이지와 끝의 빈칸
        for pi in config.profiles.indices {
            var pages: [Page] = []
            let total = config.profiles[pi].pages.count
            for (index, original) in config.profiles[pi].pages.enumerated() {
                var page = original
                let trimmed = DeckEditing.trimmingTrailingSpacers(page.items)
                if trimmed.count != page.items.count {
                    issue("trailing_spacers", .info, "'\(page.name)' 페이지 끝에 빈칸이 \(page.items.count - trimmed.count)개 있습니다.", fixable: true)
                    page.items = trimmed
                    fixed.append("'\(page.name)' 페이지 끝의 빈칸을 정리했습니다.")
                }
                if page.items.allSatisfy(\.isSpacer) {
                    // 프로필에 페이지가 하나는 남아야 합니다.
                    let canRemove = options.removeEmptyPages && pages.count + (total - index - 1) > 0
                    issue("empty_page", .warning, "'\(config.profiles[pi].name) / \(page.name)' 페이지가 비어 있습니다.", fixable: options.removeEmptyPages)
                    if canRemove {
                        fixed.append("빈 페이지 '\(config.profiles[pi].name) / \(page.name)'를 지웠습니다.")
                        continue
                    }
                }
                pages.append(page)
            }
            if pages.isEmpty { pages = [config.profiles[pi].pages[0]] }
            config.profiles[pi].pages = pages
        }

        // 상태 표시줄 항목 정리(겹친 항목, 빠진 항목)
        if let display = config.statusDisplay {
            let normalized = StatusItemEntry.normalized(display.items)
            if normalized != display.items {
                issue("status_items", .info, "맥 상태 표시줄 항목 목록에 겹치거나 빠진 항목이 있습니다.", fixable: true)
                config.statusDisplay?.items = normalized
                config.statusDisplay?.revision += 1
                fixed.append("맥 상태 표시줄 항목 목록을 정리했습니다.")
            }
        }
        return (config, issues, fixed)
    }
}

/// 동작 검증 오류를 한국어 문장으로
public enum ActionCheck {
    public static func describe(_ error: Error) -> String {
        guard let e = error as? ActionValidationError else { return "\(error)" }
        switch e {
        case .unknownKey(let k): return "알 수 없는 키 이름입니다(\(k))"
        case .emptyValue(let f): return "\(f) 값이 비어 있습니다"
        case .invalidURL(let u): return "주소 형식이 올바르지 않습니다(\(u)). https:// 같은 스킴을 넣어 주세요"
        case .timeoutOutOfRange(let t): return "제한 시간은 1~\(Action.maxShellTimeoutSec)초여야 합니다(\(t))"
        case .volumeOutOfRange(let v): return "음량 값은 범위를 벗어났습니다(\(v))"
        case .tooManySteps(let n): return "연속 동작은 최대 \(Action.maxSequenceSteps)단계입니다(\(n))"
        case .nestedSequence: return "연속 동작 안에 연속 동작을 넣을 수 없습니다"
        case .delayOutOfRange(let d): return "단계 사이 대기 시간은 0~10000ms여야 합니다(\(d))"
        }
    }
}
