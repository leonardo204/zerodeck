import Foundation

// MARK: 원인 앱(시스템 주의 단계일 때 CPU, 부하, 메모리를 많이 쓰는 앱)
//
// 맥 에이전트가 주의 단계가 된 항목별로 원인 앱을 찾아, 아이패드 "현재 앱" 탭의 자주 쓰는 앱 맨 앞에 보냅니다.
// 이 파일의 판단 로직(묶기, 제외, 순위, 대기 시간, 순서 넣기)은 순수 함수라 테스트할 수 있고,
// 실제 프로세스 읽기는 ProcessReading, 앱 번들 읽기는 AppBundleResolving 뒤에 둡니다.

/// 원인 앱 하나(아이패드로 보내는 정보)
public struct CulpritApp: Codable, Equatable, Hashable, Sendable {
    public var bundleId: String
    public var name: String
    /// 원인 항목(cpu, load, memory). 순서는 cpu, load, memory
    public var kinds: [StatusItemKind]

    public init(bundleId: String, name: String, kinds: [StatusItemKind]) {
        self.bundleId = bundleId
        self.name = name
        self.kinds = kinds
    }

    private enum CodingKeys: String, CodingKey { case bundleId, name, kinds }

    /// 모르는 항목 이름(이후 버전에서 늘어난 항목)은 건너뛰고 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleId = try c.decode(String.self, forKey: .bundleId)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? bundleId
        kinds = (try c.decodeIfPresent([String].self, forKey: .kinds) ?? []).compactMap(StatusItemKind.init(rawValue:))
    }

    /// 버튼 안 작은 표시(예: "CPU", "CPU·메모리")
    public var badgeText: String {
        kinds.map(\.title).joined(separator: "·")
    }

    /// 길게 누를 때 보이는 짧은 설명
    public var explanation: String {
        let cpu = kinds.contains(.cpu), load = kinds.contains(.load), memory = kinds.contains(.memory)
        switch (cpu || load, load, memory) {
        case (true, true, true): return "CPU와 메모리 사용이 많아 시스템 부하를 높이는 앱입니다"
        case (true, true, false): return "CPU 사용이 많아 시스템 부하를 높이는 앱입니다"
        case (true, false, true): return "CPU와 메모리 사용이 많은 앱입니다"
        case (true, false, false): return "CPU 사용이 많은 앱입니다"
        case (false, _, true): return "메모리 사용이 많은 앱입니다"
        default: return "시스템 자원을 많이 쓰는 앱입니다"
        }
    }
}

/// 원인 앱 기능 설정(맥 에이전트 설정 파일 config.json에 저장, MCP 도구로 변경)
public struct CulpritAppsConfig: Codable, Equatable, Sendable {
    /// 원인 앱을 찾을 수 있는 항목
    public static let supportedKinds: [StatusItemKind] = [.cpu, .load, .memory]

    public var enabled: Bool
    /// 대상 항목(cpu, load, memory)
    public var kinds: [StatusItemKind]
    /// CPU 사용률(%) 이상이면 주의
    public var cpuPercent: Double
    /// 1분 평균 부하가 코어 수의 이 배수 이상이면 주의
    public var loadPerCore: Double
    /// 메모리 사용률(%) 이상이면 주의
    public var memoryPercent: Double
    /// 주의 단계가 이만큼(초) 이어지면 원인 앱을 표시
    public var enterDelaySec: Double
    /// 주의 단계가 풀린 상태가 이만큼(초) 이어지면 원래 순서로 되돌림
    public var exitDelaySec: Double

    public init(enabled: Bool = true,
                kinds: [StatusItemKind] = CulpritAppsConfig.supportedKinds,
                cpuPercent: Double = StatThresholds().cpuPercent,
                loadPerCore: Double = StatThresholds().loadPerCore,
                memoryPercent: Double = StatThresholds().memoryPercent,
                enterDelaySec: Double = 15,
                exitDelaySec: Double = 30) {
        self.enabled = enabled
        self.kinds = Self.normalizedKinds(kinds)
        self.cpuPercent = cpuPercent
        self.loadPerCore = loadPerCore
        self.memoryPercent = memoryPercent
        self.enterDelaySec = enterDelaySec
        self.exitDelaySec = exitDelaySec
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, kinds, cpuPercent, loadPerCore, memoryPercent, enterDelaySec, exitDelaySec
    }

    /// 빠진 값은 기본값으로 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CulpritAppsConfig()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        let rawKinds = try c.decodeIfPresent([String].self, forKey: .kinds)
        kinds = rawKinds.map { Self.normalizedKinds($0.compactMap(StatusItemKind.init(rawValue:))) } ?? d.kinds
        cpuPercent = try c.decodeIfPresent(Double.self, forKey: .cpuPercent) ?? d.cpuPercent
        loadPerCore = try c.decodeIfPresent(Double.self, forKey: .loadPerCore) ?? d.loadPerCore
        memoryPercent = try c.decodeIfPresent(Double.self, forKey: .memoryPercent) ?? d.memoryPercent
        enterDelaySec = try c.decodeIfPresent(Double.self, forKey: .enterDelaySec) ?? d.enterDelaySec
        exitDelaySec = try c.decodeIfPresent(Double.self, forKey: .exitDelaySec) ?? d.exitDelaySec
    }

    /// 지원하는 항목만 정해진 순서(cpu, load, memory)로 남깁니다.
    public static func normalizedKinds(_ kinds: [StatusItemKind]) -> [StatusItemKind] {
        supportedKinds.filter(kinds.contains)
    }

    /// 지금 주의 단계(주의 이상)인 대상 항목
    public func alertingKinds(_ stats: SystemStatsPayload?) -> Set<StatusItemKind> {
        guard enabled, let stats else { return [] }
        var t = StatThresholds()
        t.cpuPercent = cpuPercent
        t.loadPerCore = loadPerCore
        t.memoryPercent = memoryPercent
        return Set(kinds.filter { t.level($0, stats) >= .warning })
    }
}

// MARK: 프로세스와 앱

/// 프로세스 하나의 측정값
public struct ProcessSample: Equatable, Sendable {
    public var pid: Int32
    /// 실행 파일 경로
    public var path: String
    /// 누적 CPU 시간(나노초, 사용자 + 시스템)
    public var cpuTimeNs: UInt64
    /// 실제 메모리 사용량(바이트)
    public var residentBytes: UInt64

    public init(pid: Int32, path: String, cpuTimeNs: UInt64, residentBytes: UInt64) {
        self.pid = pid
        self.path = path
        self.cpuTimeNs = cpuTimeNs
        self.residentBytes = residentBytes
    }
}

/// 사용자가 아는 앱(번들 ID와 이름)
public struct AppIdentity: Equatable, Hashable, Sendable {
    public var bundleId: String
    public var name: String

    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }
}

/// 앱 단위로 묶은 사용량(도우미 프로세스 포함)
public struct AppResourceUsage: Equatable, Sendable {
    public var bundleId: String
    public var name: String
    public var appPath: String
    /// CPU 사용률(%, 코어 하나 = 100)
    public var cpuPercent: Double
    public var memoryBytes: UInt64
    public var processCount: Int

    public init(bundleId: String, name: String, appPath: String, cpuPercent: Double, memoryBytes: UInt64, processCount: Int) {
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.processCount = processCount
    }

    public var identity: AppIdentity { AppIdentity(bundleId: bundleId, name: name) }
}

/// 실행 중인 프로세스 읽기(맥에서는 libproc)
public protocol ProcessReading: Sendable {
    func snapshot() -> [ProcessSample]
}

/// 앱 번들 경로("/Applications/Google Chrome.app")에서 번들 ID와 이름 읽기. 일반 앱이 아니면 nil
public protocol AppBundleResolving: Sendable {
    func identity(forAppPath path: String) -> AppIdentity?
}

public enum CulpritFinder {
    /// 실행 파일 경로에서 가장 바깥 .app 번들 경로. 도우미(Contents/Frameworks, Helpers 안의 .app)는 본체 앱으로 합쳐집니다.
    public static func outermostAppBundle(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard let idx = parts.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return "/" + parts[...idx].joined(separator: "/")
    }

    /// NSWorkspace로 여는 일반 앱 위치인지. /System 아래는 시스템 앱 폴더와 Finder만 허용합니다.
    public static func isUserAppLocation(_ appPath: String) -> Bool {
        if appPath.hasPrefix("/System/Applications/") { return true }
        if appPath == "/System/Library/CoreServices/Finder.app" { return true }
        for prefix in ["/System/", "/Library/Apple/", "/usr/", "/bin/", "/sbin/", "/private/", "/Library/Developer/CommandLineTools/"]
        where appPath.hasPrefix(prefix) { return false }
        return true
    }

    /// 프로세스 측정값을 앱 단위로 묶습니다.
    /// - Parameters:
    ///   - previous: 이전 측정의 pid → 누적 CPU 시간(나노초). 이전 값이 없는 프로세스의 CPU는 0으로 셉니다.
    ///   - elapsed: 이전 측정과의 간격(초)
    ///   - excluded: 원인 앱으로 보지 않을 번들 ID(에이전트 자신 등)
    public static func aggregate(previous: [Int32: UInt64], current: [ProcessSample], elapsed: TimeInterval,
                                 excluded: Set<String> = [],
                                 resolve: (String) -> AppIdentity?) -> [AppResourceUsage] {
        var cache: [String: AppIdentity?] = [:]
        var byId: [String: AppResourceUsage] = [:]
        var cpuNs: [String: UInt64] = [:]
        let elapsedNs = max(elapsed, 0.001) * 1e9
        for p in current {
            guard let appPath = outermostAppBundle(p.path), isUserAppLocation(appPath) else { continue }
            let identity: AppIdentity?
            if let cached = cache[appPath] {
                identity = cached
            } else {
                identity = resolve(appPath)
                cache[appPath] = identity
            }
            guard let identity, !identity.bundleId.isEmpty, !excluded.contains(identity.bundleId) else { continue }
            let delta: UInt64 = previous[p.pid].map { p.cpuTimeNs >= $0 ? p.cpuTimeNs - $0 : 0 } ?? 0
            cpuNs[identity.bundleId, default: 0] += delta
            if var u = byId[identity.bundleId] {
                u.memoryBytes += p.residentBytes
                u.processCount += 1
                byId[identity.bundleId] = u
            } else {
                byId[identity.bundleId] = AppResourceUsage(bundleId: identity.bundleId, name: identity.name, appPath: appPath,
                                                           cpuPercent: 0, memoryBytes: p.residentBytes, processCount: 1)
            }
        }
        return byId.values.map { u in
            var u = u
            u.cpuPercent = (Double(cpuNs[u.bundleId] ?? 0) / elapsedNs * 1000).rounded() / 10
            return u
        }
        .sorted { a, b in
            a.cpuPercent != b.cpuPercent ? a.cpuPercent > b.cpuPercent
                : (a.memoryBytes != b.memoryBytes ? a.memoryBytes > b.memoryBytes : a.bundleId < b.bundleId)
        }
    }

    /// CPU를 가장 많이 쓰는 앱(CPU 사용이 없으면 nil)
    public static func topByCPU(_ usages: [AppResourceUsage]) -> AppResourceUsage? {
        usages.filter { $0.cpuPercent > 0 }.max { a, b in
            a.cpuPercent != b.cpuPercent ? a.cpuPercent < b.cpuPercent
                : (a.memoryBytes != b.memoryBytes ? a.memoryBytes < b.memoryBytes : a.bundleId > b.bundleId)
        }
    }

    /// 메모리를 가장 많이 쓰는 앱
    public static func topByMemory(_ usages: [AppResourceUsage]) -> AppResourceUsage? {
        usages.filter { $0.memoryBytes > 0 }.max { a, b in
            a.memoryBytes != b.memoryBytes ? a.memoryBytes < b.memoryBytes
                : (a.cpuPercent != b.cpuPercent ? a.cpuPercent < b.cpuPercent : a.bundleId > b.bundleId)
        }
    }

    /// 항목별 원인 앱 후보: CPU와 부하는 CPU 사용이 가장 많은 앱, 메모리는 메모리를 가장 많이 쓰는 앱
    public static func candidates(for kinds: Set<StatusItemKind>, usages: [AppResourceUsage]) -> [StatusItemKind: AppIdentity] {
        var result: [StatusItemKind: AppIdentity] = [:]
        let cpu = topByCPU(usages)?.identity
        let memory = topByMemory(usages)?.identity
        for kind in kinds {
            switch kind {
            case .cpu, .load: if let cpu { result[kind] = cpu }
            case .memory: if let memory { result[kind] = memory }
            default: break
            }
        }
        return result
    }
}

// MARK: 대기 시간(잠깐 튀는 값에 흔들리지 않게)

/// 항목별로 주의 단계가 진입 대기 시간만큼 이어지면 원인 앱을 정하고, 풀린 상태가 해제 대기 시간만큼 이어지면 지웁니다.
/// 주의 단계인 동안 원인 앱이 바뀌어도 새 앱이 진입 대기 시간만큼 계속 1위일 때만 바꿉니다.
public struct CulpritTracker: Equatable, Sendable {
    struct KindState: Equatable, Sendable {
        var aboveSince: Date?
        var belowSince: Date?
        var culprit: AppIdentity?
        var pending: AppIdentity?
        var pendingSince: Date?
    }

    private(set) var states: [StatusItemKind: KindState] = [:]

    public init() {}

    /// 한 번 측정한 결과를 넣고 지금 표시할 원인 앱 목록을 돌려줍니다.
    /// - Parameters:
    ///   - alerting: 지금 주의 단계인 항목
    ///   - top: 항목별 지금 1위 앱(주의 단계인 항목만 있으면 됨)
    @discardableResult
    public mutating func update(now: Date, alerting: Set<StatusItemKind>, top: [StatusItemKind: AppIdentity],
                                config: CulpritAppsConfig) -> [CulpritApp] {
        guard config.enabled else {
            states.removeAll()
            return []
        }
        let kinds = Set(config.kinds)
        states = states.filter { kinds.contains($0.key) }
        for kind in config.kinds {
            var s = states[kind] ?? KindState()
            if alerting.contains(kind) {
                s.belowSince = nil
                if s.aboveSince == nil { s.aboveSince = now }
                if s.culprit == nil {
                    if let candidate = top[kind], now.timeIntervalSince(s.aboveSince!) >= config.enterDelaySec {
                        s.culprit = candidate
                        s.pending = nil
                        s.pendingSince = nil
                    }
                } else if let candidate = top[kind], candidate.bundleId != s.culprit?.bundleId {
                    if s.pending?.bundleId == candidate.bundleId, let since = s.pendingSince {
                        if now.timeIntervalSince(since) >= config.enterDelaySec {
                            s.culprit = candidate
                            s.pending = nil
                            s.pendingSince = nil
                        }
                    } else {
                        s.pending = candidate
                        s.pendingSince = now
                    }
                } else {
                    s.pending = nil
                    s.pendingSince = nil
                }
            } else {
                s.aboveSince = nil
                s.pending = nil
                s.pendingSince = nil
                if s.culprit != nil {
                    if s.belowSince == nil { s.belowSince = now }
                    if now.timeIntervalSince(s.belowSince!) >= config.exitDelaySec {
                        s.culprit = nil
                        s.belowSince = nil
                    }
                }
            }
            states[kind] = s
        }
        return culprits
    }

    /// 지금 표시할 원인 앱(같은 앱은 하나로 묶고 원인 항목을 모읍니다). 순서는 cpu, load, memory 원인 순
    public var culprits: [CulpritApp] {
        var result: [CulpritApp] = []
        for kind in CulpritAppsConfig.supportedKinds {
            guard let app = states[kind]?.culprit else { continue }
            if let idx = result.firstIndex(where: { $0.bundleId == app.bundleId }) {
                result[idx].kinds.append(kind)
            } else {
                result.append(CulpritApp(bundleId: app.bundleId, name: app.name, kinds: [kind]))
            }
        }
        return result
    }
}

// MARK: 이용 기록에 넣기

public enum CulpritPlacement {
    /// 원인 앱을 이용 기록(usage.apps) 맨 앞에 넣고 원인 앱 정보를 붙입니다. 원인 앱이 없으면 원래 순서 그대로입니다.
    /// 점수는 바꾸지 않습니다(다른 페이지의 앱 정렬이 흔들리지 않도록). 기록에 없던 앱은 점수 0으로 넣습니다.
    public static func apply(_ culprits: [CulpritApp], to payload: UsagePayload, now: Date = Date()) -> UsagePayload {
        var result = payload
        guard !culprits.isEmpty else {
            result.culprits = nil
            return result
        }
        let ids = Set(culprits.map(\.bundleId))
        let front = culprits.map { c in
            payload.apps.first { $0.bundleId == c.bundleId } ?? AppUsage(bundleId: c.bundleId, name: c.name, score: 0, lastUsed: now)
        }
        result.apps = front + payload.apps.filter { !ids.contains($0.bundleId) }
        result.culprits = culprits
        return result
    }
}

/// MCP 조회용 현재 상태
public struct CulpritStatus: Equatable, Sendable {
    public var culprits: [CulpritApp]
    public var alerting: [StatusItemKind]
    /// 앱 단위 사용량 상위(CPU 순)
    public var topApps: [AppResourceUsage]
    public var stats: SystemStatsPayload?
    public var sampledAt: Date?

    public init(culprits: [CulpritApp], alerting: [StatusItemKind], topApps: [AppResourceUsage],
                stats: SystemStatsPayload?, sampledAt: Date?) {
        self.culprits = culprits
        self.alerting = alerting
        self.topApps = topApps
        self.stats = stats
        self.sampledAt = sampledAt
    }
}
