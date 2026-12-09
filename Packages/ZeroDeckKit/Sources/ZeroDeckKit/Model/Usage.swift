import CryptoKit
import Foundation

// MARK: 이용 패턴(개인화)
//
// 맥 에이전트가 이 맥 안에서만 모으고 저장합니다. 외부로 보내지 않고, 연결된 아이패드에만 점수를 알립니다.
// 모으는 것: 앞에 있던 앱의 번들 ID와 이름, 앞에 있던 시간, 앞으로 온 횟수, zerodeck 버튼을 누른 횟수.
// 모으지 않는 것: 창 제목, 문서 이름, 입력한 글자, 방문한 웹 주소.

/// 아이패드로 보내는 점수 요약(state.usage)
public struct UsagePayload: Codable, Equatable, Sendable {
    /// 점수 높은 순(최대 60개)
    public var apps: [AppUsage]
    /// 버튼 ID(UUID 문자열) → 점수
    public var buttons: [String: Double]
    /// 시스템 주의 단계의 원인(1.0.13부터, 예전 에이전트는 보내지 않아 nil). 원인 앱은 apps 맨 앞에도 들어 있습니다.
    /// 1.0.14부터 앱에서 띄운 프로그램 이름(program)과 앱이 아닌 프로그램 원인(bundleId 없음)이 들어올 수 있습니다.
    public var culprits: [CulpritApp]?

    public init(apps: [AppUsage] = [], buttons: [String: Double] = [:], culprits: [CulpritApp]? = nil) {
        self.apps = apps
        self.buttons = buttons
        self.culprits = culprits
    }

    private enum CodingKeys: String, CodingKey { case apps, buttons, culprits }

    /// 원인 항목 중 읽지 못하는 것(이후 버전에서 형식이 바뀐 것)은 건너뛰고 나머지를 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apps = try c.decode([AppUsage].self, forKey: .apps)
        buttons = try c.decode([String: Double].self, forKey: .buttons)
        culprits = (try? c.decodeIfPresent([LossyCulprit].self, forKey: .culprits))?.flatMap { list in list.compactMap(\.value) }
    }

    private struct LossyCulprit: Decodable {
        let value: CulpritApp?
        init(from decoder: Decoder) throws { value = try? CulpritApp(from: decoder) }
    }

    public func appScore(_ bundleId: String) -> Double {
        apps.first { $0.bundleId == bundleId }?.score ?? 0
    }
}

public struct AppUsage: Codable, Equatable, Sendable {
    public var bundleId: String
    public var name: String
    public var score: Double
    public var lastUsed: Date

    public init(bundleId: String, name: String, score: Double, lastUsed: Date) {
        self.bundleId = bundleId
        self.name = name
        self.score = score
        self.lastUsed = lastUsed
    }
}

/// 저장 형식. 점수는 시간이 지나면 줄어듭니다(7일마다 절반). 오래 쓰지 않은 앱은 자연히 뒤로 갑니다.
public struct UsageStore: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var value: Double
        public var updated: Date
        public var name: String?
        public var lastUsed: Date?
    }

    public static let halfLife: TimeInterval = 7 * 86_400
    public static let maxApps = 200
    public static let maxButtons = 500

    public var apps: [String: Entry] = [:]
    public var buttons: [String: Entry] = [:]

    public init() {}

    static func decayed(_ e: Entry, at now: Date, halfLife: TimeInterval = UsageStore.halfLife) -> Double {
        let dt = max(0, now.timeIntervalSince(e.updated))
        return e.value * pow(0.5, dt / halfLife)
    }

    public mutating func addApp(bundleId: String, name: String, amount: Double, at now: Date,
                                halfLife: TimeInterval = UsageStore.halfLife) {
        var e = apps[bundleId] ?? Entry(value: 0, updated: now)
        e.value = Self.decayed(e, at: now, halfLife: halfLife) + amount
        e.updated = now
        e.name = name
        e.lastUsed = now
        apps[bundleId] = e
        Self.prune(&apps, max: Self.maxApps, at: now, halfLife: halfLife)
    }

    public mutating func addButton(id: String, at now: Date, halfLife: TimeInterval = UsageStore.halfLife) {
        var e = buttons[id] ?? Entry(value: 0, updated: now)
        e.value = Self.decayed(e, at: now, halfLife: halfLife) + 1
        e.updated = now
        e.lastUsed = now
        buttons[id] = e
        Self.prune(&buttons, max: Self.maxButtons, at: now, halfLife: halfLife)
    }

    private static func prune(_ dict: inout [String: Entry], max: Int, at now: Date, halfLife: TimeInterval) {
        guard dict.count > max else { return }
        let keep = dict.sorted { decayed($0.value, at: now, halfLife: halfLife) > decayed($1.value, at: now, halfLife: halfLife) }.prefix(max)
        dict = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    public func payload(at now: Date) -> UsagePayload {
        payload(at: now, personalization: nil)
    }

    /// 개인화(제외 앱, 고정 가중치, 반감 주기)를 반영한 점수 요약
    public func payload(at now: Date, personalization: UsagePersonalization?) -> UsagePayload {
        let halfLife = personalization?.halfLife ?? Self.halfLife
        let excluded = Set(personalization?.excludedApps ?? [])
        var apps = self.apps.filter { !excluded.contains($0.key) }.map { id, e in
            AppUsage(bundleId: id, name: e.name ?? id, score: Self.decayed(e, at: now, halfLife: halfLife), lastUsed: e.lastUsed ?? e.updated)
        }
        for pin in personalization?.pinnedApps ?? [] where !excluded.contains(pin.bundleId) {
            if let idx = apps.firstIndex(where: { $0.bundleId == pin.bundleId }) {
                apps[idx].score += pin.weight
            } else {
                apps.append(AppUsage(bundleId: pin.bundleId, name: pin.name, score: pin.weight, lastUsed: now))
            }
        }
        let sorted = apps.filter { $0.score > 0.05 }.sorted { $0.score > $1.score }
        let buttons = self.buttons.mapValues { Self.decayed($0, at: now, halfLife: halfLife) }.filter { $0.value > 0.05 }
        return UsagePayload(apps: Array(sorted.prefix(60)), buttons: buttons)
    }

    /// 지금 점수(줄어든 값)
    public func score(of entry: Entry, at now: Date, halfLife: TimeInterval = UsageStore.halfLife) -> Double {
        Self.decayed(entry, at: now, halfLife: halfLife)
    }
}

/// 앞에 있는 앱이 바뀔 때와 버튼을 누를 때 점수를 올리고 파일에 보관합니다(맥 에이전트).
public final class UsageTracker: @unchecked Sendable {
    /// 점수에 넣지 않는 앱(에이전트 자신, 로그인 화면, 화면 보호기)
    public static let excluded: Set<String> = ["com.leonardo204.zerodeck.agent", "com.apple.loginwindow",
                                               "com.apple.ScreenSaver.Engine"]
    /// 한 번 앞에 있던 시간은 최대 15분까지만 셉니다(자리를 비운 시간이 점수를 부풀리지 않도록).
    public static let maxSegment: TimeInterval = 15 * 60

    private let lock = NSLock()
    private let fileURL: URL?
    private var store: UsageStore
    private var current: (bundleId: String, name: String, since: Date)?
    private var _personalization = UsagePersonalization()

    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let url = fileURL, let data = try? Data(contentsOf: url),
           let s = try? JSONDecoder().decode(UsageStore.self, from: data) {
            store = s
        } else {
            store = UsageStore()
        }
    }

    /// 개인화 설정(맥 에이전트 설정 파일 agent-settings.json에서 읽어 넣음)
    public var personalization: UsagePersonalization {
        get { lock.withLock { _personalization } }
        set { lock.withLock { _personalization = newValue } }
    }

    public func frontChanged(bundleId: String, name: String, at now: Date = Date()) {
        lock.withLock {
            closeSegment(at: now)
            guard !Self.excluded.contains(bundleId), !_personalization.excludedApps.contains(bundleId) else { current = nil; return }
            // 앞으로 올 때마다 1점
            store.addApp(bundleId: bundleId, name: name, amount: 1, at: now, halfLife: _personalization.halfLife)
            current = (bundleId, name, now)
        }
    }

    public func buttonPressed(_ id: UUID, at now: Date = Date()) {
        lock.withLock { store.addButton(id: id.uuidString, at: now, halfLife: _personalization.halfLife) }
    }

    /// 앞에 있던 시간: 1분에 0.5점
    private func closeSegment(at now: Date) {
        guard let c = current else { return }
        let seconds = min(max(0, now.timeIntervalSince(c.since)), Self.maxSegment)
        if seconds >= 5 {
            store.addApp(bundleId: c.bundleId, name: c.name, amount: seconds / 60 * 0.5, at: now, halfLife: _personalization.halfLife)
        }
        current = (c.bundleId, c.name, now)
    }

    public func payload(at now: Date = Date()) -> UsagePayload {
        lock.withLock {
            closeSegment(at: now)
            return store.payload(at: now, personalization: _personalization)
        }
    }

    /// 저장된 원본 기록(조회용)
    public func snapshot(at now: Date = Date()) -> UsageStore {
        lock.withLock {
            closeSegment(at: now)
            return store
        }
    }

    /// 지정한 앱의 점수를 지웁니다. 지운 개수를 돌려줍니다.
    @discardableResult
    public func removeApps(_ bundleIds: [String]) -> Int {
        let removed: Int = lock.withLock {
            var n = 0
            for id in bundleIds where store.apps.removeValue(forKey: id) != nil { n += 1 }
            if let c = current, bundleIds.contains(c.bundleId) { current = (c.bundleId, c.name, Date()) }
            return n
        }
        save()
        return removed
    }

    /// 지정한 버튼(UUID 문자열)의 누른 횟수 점수를 지웁니다. 지운 개수를 돌려줍니다.
    @discardableResult
    public func removeButtons(_ ids: [String]) -> Int {
        let removed: Int = lock.withLock {
            var n = 0
            for id in ids where store.buttons.removeValue(forKey: id) != nil { n += 1 }
            return n
        }
        save()
        return removed
    }

    public func reset() {
        lock.withLock {
            store = UsageStore()
            current = nil
        }
        save()
    }

    public func save() {
        guard let url = fileURL else { return }
        let data = lock.withLock { try? JSONEncoder().encode(store) }
        guard let data else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// MARK: 개인화 배치(아이패드)

public enum Personalizer {
    /// 앱 열기 버튼끼리만 자주 쓰는 순서로 바꿉니다. 다른 버튼과 빈칸은 제자리에 둡니다.
    public static func orderApps(_ items: [DeckItem], usage: UsagePayload) -> [DeckItem] {
        let slots = items.indices.filter { appBundleId(items[$0]) != nil }
        guard slots.count > 1 else { return items }
        let sorted = slots.enumerated().sorted { a, b in
            let sa = usage.appScore(appBundleId(items[a.element])!), sb = usage.appScore(appBundleId(items[b.element])!)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map { items[$0.element] }
        var result = items
        for (slot, item) in zip(slots, sorted) { result[slot] = item }
        return result
    }

    /// 버튼을 누른 횟수 순서(같으면 원래 순서)
    public static func orderByButtonScore(_ items: [DeckItem], usage: UsagePayload) -> [DeckItem] {
        items.enumerated().sorted { a, b in
            let sa = usage.buttons[a.element.id.uuidString] ?? 0, sb = usage.buttons[b.element.id.uuidString] ?? 0
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
    }

    static func appBundleId(_ item: DeckItem) -> String? {
        if case .button(let b) = item, case .appOpen(let id) = b.action { return id }
        return nil
    }

    public static let frequentAppCount = 4

    /// 앞에 있는 앱에 사용자가 만든 프로필이 있는지(없으면 앱별 기본 묶음이나 기본 단축키를 씁니다)
    public static func hasUserProfile(config: DeckConfig, frontBundleId: String?) -> Bool {
        guard let id = frontBundleId else { return false }
        return config.profiles.contains { $0.id != config.defaultProfileId && $0.bundleIds.contains(id) }
    }

    /// "현재 앱" 탭에 보일 버튼
    /// 1) 지금 앞에 있는 앱에 맞춘 버튼(설정의 앱별 프로필 → 앱별 기본 묶음(AppButtonCatalog) → 대부분의 앱에서 쓰는 기본 단축키 순서)
    /// 2) 자주 쓰는 앱 바로가기(최대 4개). 시스템 주의 단계의 원인 앱을 맨 앞에 두고, 원인 앱은 지금 앞에 있는 앱이거나
    ///    이미 버튼이 있는 앱이어도 넣습니다. 나머지는 지금 앱과 이미 버튼이 있는 앱을 뺍니다.
    public static func currentItems(config: DeckConfig, frontBundleId: String?, usage: UsagePayload?,
                                    personalize: Bool) -> [DeckItem] {
        var base: [DeckItem]
        if let id = frontBundleId,
           let profile = config.profiles.first(where: { $0.id != config.defaultProfileId && $0.bundleIds.contains(id) }) {
            base = profile.pages.flatMap { page in
                page.items.flatMap { item -> [DeckItem] in
                    switch item {
                    case .spacer: []
                    case .folder(let f): f.items.filter { !$0.isSpacer }
                    case .button: [item]
                    }
                }
            }
        } else if let id = frontBundleId, let preset = AppButtonCatalog.buttons(for: id) {
            base = preset
        } else {
            base = genericAppButtons()
        }
        if personalize, let usage { base = orderByButtonScore(base, usage: usage) }
        guard let usage else { return base }
        let present = Set(base.compactMap(appBundleId))
        let culprits = usage.culprits ?? []
        let programs = culprits.filter(\.isProgram).compactMap { c in c.program.map { (program: $0, culprit: c) } }
        let appCulprits = culprits.compactMap { c in c.bundleId.map { (bundleId: $0, name: c.name) } }
        let culpritIds = Set(appCulprits.map(\.bundleId))
        let used = programs.count + appCulprits.count
        let others = usage.apps
            .filter { !culpritIds.contains($0.bundleId) && $0.bundleId != frontBundleId && !present.contains($0.bundleId) }
            .filter { programs.isEmpty || $0.bundleId != activityMonitorBundleId }
            .prefix(max(0, frequentAppCount - used))
            .map { (bundleId: $0.bundleId, name: $0.name) }
        // 앱이 아닌 프로그램 원인: 누르면 맥에서 활동 상태 보기를 엽니다.
        let programItems = programs.map { p in
            DeckItem.button(DeckButton(id: programButtonId(p.program), title: p.program,
                                       icon: .symbol("terminal"), style: ButtonStyle(colorIndex: 0),
                                       action: .appOpen(bundleId: activityMonitorBundleId)))
        }
        let appItems = (appCulprits + others).map { app in
            DeckItem.button(DeckButton(id: frequentAppButtonId(app.bundleId), title: app.name,
                                       icon: .appIcon(bundleId: app.bundleId), style: ButtonStyle(colorIndex: 0),
                                       action: .appOpen(bundleId: app.bundleId)))
        }
        return base + programItems + appItems
    }

    /// 맥 활동 상태 보기(Activity Monitor). 앱이 아닌 프로그램 원인 버튼이 엽니다.
    public static let activityMonitorBundleId = "com.apple.ActivityMonitor"

    /// "현재 앱" 탭의 자주 쓰는 앱 바로가기 버튼 ID
    public static func frequentAppButtonId(_ bundleId: String) -> UUID { stableId("app:" + bundleId) }

    /// "현재 앱" 탭의 앱이 아닌 프로그램 원인 버튼 ID
    public static func programButtonId(_ program: String) -> UUID { stableId("program:" + program) }

    /// 이 항목이 원인 바로가기이면 원인 정보(빨간 테두리와 원인 항목 표시용). 예전 에이전트처럼 정보가 없으면 nil
    public static func culprit(for item: DeckItem, in culprits: [CulpritApp]?) -> CulpritApp? {
        guard let culprits, !culprits.isEmpty else { return nil }
        if let c = culprits.first(where: { c in c.isProgram && c.program.map(programButtonId) == item.id }) { return c }
        guard let id = appBundleId(item),
              let c = culprits.first(where: { $0.bundleId == id }), item.id == frequentAppButtonId(id) else { return nil }
        return c
    }

    /// 앱에 맞춘 버튼 묶음이 없을 때 쓰는 기본 단축키(지금 앞에 있는 앱으로 보냄)
    public static func genericAppButtons() -> [DeckItem] {
        func key(_ title: String, _ symbol: String, _ color: Int, _ k: String, _ mods: [KeyModifier]) -> DeckItem {
            .button(DeckButton(id: stableId("generic:" + title), title: title, icon: .symbol(symbol),
                               style: ButtonStyle(colorIndex: color), action: .hotkey(Hotkey(key: k, modifiers: mods))))
        }
        return [
            key("새로 만들기", "plus.square", 2, "n", [.cmd]),
            key("열기", "folder", 2, "o", [.cmd]),
            key("저장", "square.and.arrow.down", 3, "s", [.cmd]),
            key("찾기", "magnifyingglass", 9, "f", [.cmd]),
            key("실행 취소", "arrow.uturn.backward", 0, "z", [.cmd]),
            key("다시 실행", "arrow.uturn.forward", 0, "z", [.cmd, .shift]),
            key("복사", "doc.on.doc", 1, "c", [.cmd]),
            key("붙여넣기", "doc.on.clipboard", 1, "v", [.cmd]),
            key("새 탭", "plus.square.on.square", 2, "t", [.cmd]),
            key("창 닫기", "xmark.square", 7, "w", [.cmd]),
            key("전체 화면", "arrow.up.left.and.arrow.down.right", 9, "f", [.cmd, .control]),
            key("앱 전환", "square.stack.3d.up", 4, "tab", [.cmd]),
        ]
    }

    /// 같은 이름이면 늘 같은 UUID(누른 횟수를 이어서 셀 수 있도록)
    public static func stableId(_ key: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(key.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

// MARK: 빈칸 채우기

extension Personalizer {
    /// 맥에 늘 들어 있는 기본 앱(이용 기록이 적을 때 빈칸을 채움)
    public static let builtInApps: [(bundleId: String, name: String)] = [
        ("com.apple.Safari", "Safari"), ("com.apple.finder", "Finder"), ("com.apple.Notes", "메모"),
        ("com.apple.iCal", "캘린더"), ("com.apple.MobileSMS", "메시지"), ("com.apple.mail", "메일"),
        ("com.apple.Photos", "사진"), ("com.apple.Music", "음악"), ("com.apple.systempreferences", "시스템 설정"),
        ("com.apple.AppStore", "App Store"), ("com.apple.Preview", "미리보기"), ("com.apple.TextEdit", "텍스트 편집기"),
        ("com.apple.calculator", "계산기"), ("com.apple.Terminal", "터미널"), ("com.apple.reminders", "미리 알림"),
        ("com.apple.FaceTime", "FaceTime"),
    ]

    /// 앱 바로가기가 절반 이상인 페이지는 빈칸을 앱으로 채웁니다(시스템, 미디어처럼 기능 버튼 페이지는 그대로).
    public static func isAppPage(_ items: [DeckItem]) -> Bool {
        let buttons = items.filter { if case .button = $0 { true } else { false } }
        guard !buttons.isEmpty else { return false }
        return buttons.filter { appBundleId($0) != nil }.count * 2 >= buttons.count
    }

    /// 채울 후보: 이용 점수 순 앱, 설정에 있는 앱 바로가기, 기본 앱 순서(중복 제외)
    public static func fillCandidates(config: DeckConfig, usage: UsagePayload?) -> [(bundleId: String, name: String)] {
        var seen = Set<String>()
        var result: [(String, String)] = []
        func add(_ id: String, _ name: String) {
            guard id != ActionTarget.defaultBrowser, !UsageTracker.excluded.contains(id), seen.insert(id).inserted else { return }
            result.append((id, name))
        }
        for app in usage?.apps ?? [] { add(app.bundleId, app.name) }
        func visit(_ items: [DeckItem]) {
            for item in items {
                switch item {
                case .button(let b): if let id = appBundleId(item) { add(id, b.title) }
                case .folder(let f): visit(f.items)
                case .spacer: break
                }
            }
        }
        for profile in config.profiles { for page in profile.pages { visit(page.items) } }
        for app in builtInApps { add(app.bundleId, app.name) }
        return result
    }

    /// 빈칸(빈칸 항목과 마지막 화면의 남은 자리)을 후보 앱으로 채워 항목 수를 target에 맞춥니다.
    public static func fill(_ items: [DeckItem], to target: Int,
                            candidates: [(bundleId: String, name: String)]) -> [DeckItem] {
        let present = Set(items.compactMap(appBundleId))
        var pool = candidates.filter { !present.contains($0.bundleId) }.makeIterator()
        func next() -> DeckItem? {
            guard let app = pool.next() else { return nil }
            return .button(DeckButton(id: stableId("fill:" + app.bundleId), title: app.name,
                                      icon: .appIcon(bundleId: app.bundleId), style: ButtonStyle(colorIndex: 0),
                                      action: .appOpen(bundleId: app.bundleId)))
        }
        var result = items.map { item -> DeckItem in
            if item.isSpacer, let filled = next() { return filled }
            return item
        }
        while result.count < target, let filled = next() { result.append(filled) }
        return result
    }
}
