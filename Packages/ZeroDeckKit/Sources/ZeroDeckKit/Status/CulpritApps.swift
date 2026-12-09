import Foundation

// MARK: 원인 앱(시스템 주의 단계일 때 CPU, 부하, 메모리를 많이 쓰는 앱이나 프로그램)
//
// 맥 에이전트가 주의 단계가 된 항목별로 원인을 찾아, 아이패드 "현재 앱" 탭의 자주 쓰는 앱 맨 앞에 보냅니다.
// 사용량은 프로세스 단위로 본 뒤 소속 앱으로 묶습니다. .app 밖 실행 파일(node, python 등)은 부모 프로세스를 따라
// 올라가 처음 만나는 일반 앱(이 프로그램을 띄운 앱)에 넣고, 부모 앱이 없으면 그 프로그램 자체를 원인으로 봅니다.
// 이 파일의 판단 로직(묶기, 부모 추적, 제외, 비율, 순위, 대기 시간, 순서 넣기)은 순수 함수라 테스트할 수 있고,
// 실제 프로세스 읽기는 ProcessReading, 앱 번들 읽기는 AppBundleResolving 뒤에 둡니다.

/// 원인 하나(아이패드로 보내는 정보). 앱 원인은 bundleId가 있고, 앱이 아닌 프로그램 원인은 bundleId 없이 program만 있습니다.
public struct CulpritApp: Codable, Equatable, Hashable, Sendable {
    /// 원인 앱 번들 ID. 앱이 아닌 프로그램 원인(1.0.14부터)은 nil
    public var bundleId: String?
    /// 앱 이름(프로그램 원인은 프로그램 이름)
    public var name: String
    /// 원인 항목(cpu, load, memory). 순서는 cpu, load, memory
    public var kinds: [StatusItemKind]
    /// 실제로 자원을 많이 쓰는 프로그램(실행 파일 이름, 예 "node"). 앱 자신이 쓰면 nil(1.0.14부터)
    public var program: String?

    public init(bundleId: String?, name: String, kinds: [StatusItemKind], program: String? = nil) {
        self.bundleId = bundleId
        self.name = name
        self.kinds = kinds
        self.program = program
    }

    private enum CodingKeys: String, CodingKey { case bundleId, name, kinds, program }

    /// 모르는 항목 이름(이후 버전에서 늘어난 항목)은 건너뛰고 읽습니다. 앱도 프로그램도 없으면 읽지 않습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleId = try c.decodeIfPresent(String.self, forKey: .bundleId).flatMap { $0.isEmpty ? nil : $0 }
        program = try c.decodeIfPresent(String.self, forKey: .program).flatMap { $0.isEmpty ? nil : $0 }
        guard let fallback = bundleId ?? program else {
            throw DecodingError.dataCorruptedError(forKey: .bundleId, in: c, debugDescription: "bundleId와 program이 모두 없습니다")
        }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? fallback
        kinds = (try c.decodeIfPresent([String].self, forKey: .kinds) ?? []).compactMap(StatusItemKind.init(rawValue:))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(bundleId, forKey: .bundleId)
        try c.encode(name, forKey: .name)
        try c.encode(kinds.map(\.rawValue), forKey: .kinds)
        try c.encodeIfPresent(program, forKey: .program)
    }

    /// 앱이 아닌 프로그램 원인인지(부모 앱이 없는 프로그램)
    public var isProgram: Bool { bundleId == nil }

    /// 같은 원인인지 가리는 키(앱은 번들 ID, 프로그램은 프로그램 이름)
    public var key: String { bundleId ?? "program:" + (program ?? name) }

    /// 버튼 안 작은 표시(예: "CPU", "CPU·메모리", 앱에서 띄운 프로그램이면 "node · CPU")
    public var badgeText: String {
        let k = kinds.map(\.title).joined(separator: "·")
        if !isProgram, let program { return k.isEmpty ? program : "\(program) · \(k)" }
        return k
    }

    /// 길게 누를 때 보이는 짧은 설명
    public var explanation: String {
        let cpu = kinds.contains(.cpu), load = kinds.contains(.load), memory = kinds.contains(.memory)
        if let program {
            let what: String
            switch (cpu || load, memory) {
            case (true, true): what = "CPU와 메모리를"
            case (false, true): what = "메모리를"
            default: what = "CPU를"
            }
            let tail = load && !memory ? "많이 써 시스템 부하를 높이고 있습니다" : "많이 쓰고 있습니다"
            let subject = program + Self.subjectParticle(program)
            return isProgram ? "앱이 아닌 프로그램 \(subject) \(what) \(tail)"
                : "이 앱에서 실행한 \(subject) \(what) \(tail)"
        }
        switch (cpu || load, load, memory) {
        case (true, true, true): return "CPU와 메모리 사용이 많아 시스템 부하를 높이는 앱입니다"
        case (true, true, false): return "CPU 사용이 많아 시스템 부하를 높이는 앱입니다"
        case (true, false, true): return "CPU와 메모리 사용이 많은 앱입니다"
        case (true, false, false): return "CPU 사용이 많은 앱입니다"
        case (false, _, true): return "메모리 사용이 많은 앱입니다"
        default: return "시스템 자원을 많이 쓰는 앱입니다"
        }
    }

    /// 주격 조사(이/가). 한글은 받침으로, 영문과 숫자는 읽는 소리로 어림합니다(node가, python이, python3.12가 아닌 python3.12이).
    static func subjectParticle(_ word: String) -> String {
        guard let last = word.unicodeScalars.last(where: { CharacterSet.alphanumerics.contains($0) }) else { return "가" }
        let v = last.value
        if (0xAC00...0xD7A3).contains(v) { return (v - 0xAC00) % 28 == 0 ? "가" : "이" }
        switch Character(last).lowercased() {
        case "0", "1", "3", "6", "7", "8", "l", "m", "n": return "이"
        default: return "가"
        }
    }
}

/// 원인 앱 기능 설정(맥 에이전트 설정 파일 config.json에 저장, MCP 도구로 변경)
public struct CulpritAppsConfig: Codable, Equatable, Sendable {
    /// 원인 앱을 찾을 수 있는 항목
    public static let supportedKinds: [StatusItemKind] = [.cpu, .load, .memory]
    /// 설정 형식 판(2부터 진입 대기 기본값 4초). 1(1.0.13)에서 저장된 옛 기본값 15초는 읽을 때 4초로 바꿉니다.
    public static let currentRevision = 2
    public static let defaultEnterDelaySec: Double = 4
    static let legacyDefaultEnterDelaySec: Double = 15

    public var enabled: Bool
    /// 대상 항목(cpu, load, memory)
    public var kinds: [StatusItemKind]
    /// CPU 사용률(%) 이상이면 주의
    public var cpuPercent: Double
    /// 1분 평균 부하가 코어 수의 이 배수 이상이면 주의
    public var loadPerCore: Double
    /// 메모리 사용률(%) 이상이면 주의
    public var memoryPercent: Double
    /// 주의 단계가 이만큼(초) 이어지면 원인 앱을 표시(최근 2회 이상 연속 주의여야 함)
    public var enterDelaySec: Double
    /// 주의 단계가 풀린 상태가 이만큼(초) 이어지면 원래 순서로 되돌림
    public var exitDelaySec: Double
    /// 1위 묶음이 전체 사용량에서 차지하는 비율(%)이 이보다 작으면 원인 없음으로 봄(엉뚱한 앱을 지목하지 않게)
    public var minSharePercent: Double
    /// 설정 형식 판
    public var revision: Int

    public init(enabled: Bool = true,
                kinds: [StatusItemKind] = CulpritAppsConfig.supportedKinds,
                cpuPercent: Double = StatThresholds().cpuPercent,
                loadPerCore: Double = StatThresholds().loadPerCore,
                memoryPercent: Double = StatThresholds().memoryPercent,
                enterDelaySec: Double = CulpritAppsConfig.defaultEnterDelaySec,
                exitDelaySec: Double = 30,
                minSharePercent: Double = 25) {
        self.enabled = enabled
        self.kinds = Self.normalizedKinds(kinds)
        self.cpuPercent = cpuPercent
        self.loadPerCore = loadPerCore
        self.memoryPercent = memoryPercent
        self.enterDelaySec = enterDelaySec
        self.exitDelaySec = exitDelaySec
        self.minSharePercent = minSharePercent
        self.revision = Self.currentRevision
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, kinds, cpuPercent, loadPerCore, memoryPercent, enterDelaySec, exitDelaySec, minSharePercent, revision
    }

    /// 빠진 값은 기본값으로 읽습니다. 예전 판(revision 없음)에 저장된 진입 대기 15초(옛 기본값)는 새 기본값 4초로 바꿉니다.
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
        minSharePercent = try c.decodeIfPresent(Double.self, forKey: .minSharePercent) ?? d.minSharePercent
        let savedRevision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 1
        if savedRevision < 2, enterDelaySec == Self.legacyDefaultEnterDelaySec {
            enterDelaySec = Self.defaultEnterDelaySec
        }
        revision = Self.currentRevision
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
    /// 부모 프로세스 pid(모르면 0)
    public var ppid: Int32
    /// 실행 파일 경로(읽지 못하면 빈 문자열)
    public var path: String
    /// 경로를 읽지 못할 때 쓰는 짧은 이름(커널이 아는 프로세스 이름)
    public var shortName: String?
    /// 누적 CPU 시간(나노초, 사용자 + 시스템). 다른 사용자 프로세스처럼 읽지 못하면 0
    public var cpuTimeNs: UInt64
    /// 실제 메모리 사용량(바이트)
    public var residentBytes: UInt64

    public init(pid: Int32, ppid: Int32 = 0, path: String, shortName: String? = nil, cpuTimeNs: UInt64, residentBytes: UInt64) {
        self.pid = pid
        self.ppid = ppid
        self.path = path
        self.shortName = shortName
        self.cpuTimeNs = cpuTimeNs
        self.residentBytes = residentBytes
    }

    /// 프로그램 이름(실행 파일 이름, 예 "node", "python3.12")
    public var programName: String {
        if let last = path.split(separator: "/").last, !last.isEmpty { return String(last) }
        if let shortName, !shortName.isEmpty { return shortName }
        return "pid \(pid)"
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

/// 원인 후보(항목별 1위 묶음). 앱 원인은 bundleId가 있고, 프로그램 원인은 bundleId 없이 program만 있습니다.
public struct CulpritSource: Equatable, Hashable, Sendable {
    public var bundleId: String?
    public var name: String
    public var program: String?

    public init(bundleId: String?, name: String, program: String? = nil) {
        self.bundleId = bundleId
        self.name = name
        self.program = program
    }

    public var key: String { bundleId ?? "program:" + (program ?? name) }
}

/// 프로세스 하나의 사용량과 소속(본인 .app 또는 부모 앱)
public struct ProcessUsage: Equatable, Sendable {
    public var pid: Int32
    public var name: String
    public var path: String
    /// CPU 사용률(%, 코어 하나 = 100)
    public var cpuPercent: Double
    public var memoryBytes: UInt64
    /// 소속 앱(본인 .app 또는 부모 프로세스를 따라 찾은 앱). 없으면 nil
    public var ownerBundleId: String?
    public var ownerName: String?
    /// 앱 번들 안의 프로세스(본체, 도우미)인지. false면 .app 밖 실행 파일
    public var insideApp: Bool

    public init(pid: Int32, name: String, path: String, cpuPercent: Double, memoryBytes: UInt64,
                ownerBundleId: String?, ownerName: String?, insideApp: Bool) {
        self.pid = pid
        self.name = name
        self.path = path
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.ownerBundleId = ownerBundleId
        self.ownerName = ownerName
        self.insideApp = insideApp
    }
}

/// 소속 단위로 묶은 사용량(앱이면 도우미와 그 앱에서 띄운 프로그램 포함, 부모 앱이 없는 프로그램은 이름별로 하나)
public struct AppResourceUsage: Equatable, Sendable {
    /// 앱 번들 ID. 부모 앱이 없는 프로그램 묶음은 nil
    public var bundleId: String?
    /// 앱 이름(프로그램 묶음은 프로그램 이름)
    public var name: String
    public var appPath: String?
    /// CPU 사용률(%, 코어 하나 = 100)
    public var cpuPercent: Double
    public var memoryBytes: UInt64
    public var processCount: Int
    /// CPU를 가장 많이 쓴 .app 밖 프로그램(앱 자신이 더 많이 쓰면 nil). 프로그램 묶음은 그 프로그램 이름
    public var cpuProgram: String?
    /// 메모리를 가장 많이 쓴 .app 밖 프로그램(앱 자신이 더 많이 쓰면 nil)
    public var memoryProgram: String?

    public init(bundleId: String?, name: String, appPath: String?, cpuPercent: Double, memoryBytes: UInt64, processCount: Int,
                cpuProgram: String? = nil, memoryProgram: String? = nil) {
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.processCount = processCount
        self.cpuProgram = cpuProgram
        self.memoryProgram = memoryProgram
    }

    public var isProgram: Bool { bundleId == nil }
    public var key: String { bundleId ?? "program:" + name }

    func source(program: String?) -> CulpritSource {
        CulpritSource(bundleId: bundleId, name: name, program: isProgram ? name : program)
    }
}

/// 한 번 측정한 결과(프로세스 단위와 소속 단위)
public struct CulpritAnalysis: Equatable, Sendable {
    /// 프로세스 단위(CPU 순, 제외한 프로세스 빼고)
    public var processes: [ProcessUsage]
    /// 소속 단위(CPU 순). 사용자가 어쩔 수 없는 시스템 프로세스와 제외 앱은 빠집니다.
    public var groups: [AppResourceUsage]
    /// 읽은 모든 프로세스의 CPU 합(%, 제외한 것 포함)
    public var totalCPUPercent: Double
    /// 읽은 모든 프로세스의 메모리 합(제외한 것 포함)
    public var totalMemoryBytes: UInt64

    public init(processes: [ProcessUsage] = [], groups: [AppResourceUsage] = [], totalCPUPercent: Double = 0, totalMemoryBytes: UInt64 = 0) {
        self.processes = processes
        self.groups = groups
        self.totalCPUPercent = totalCPUPercent
        self.totalMemoryBytes = totalMemoryBytes
    }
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
    /// 부모 앱이 없을 때도 원인으로 보지 않는 시스템 프로세스(사용자가 어쩔 수 없는 것). 이 묶음은 빼고 다음 순위를 봅니다.
    public static let ignoredSystemPrograms: Set<String> = [
        "kernel_task", "launchd", "WindowServer", "loginwindow", "logd", "hidd", "coreaudiod", "powerd",
        "thermalmonitord", "watchdogd", "configd", "notifyd", "distnoted", "cfprefsd", "opendirectoryd",
        "runningboardd", "UserEventAgent", "Dock", "SystemUIServer", "ControlCenter", "corebrightnessd",
        "airportd", "bluetoothd", "syslogd", "securityd", "trustd", "coreservicesd", "launchservicesd",
    ]

    /// 부모 추적 최대 깊이
    static let maxParentDepth = 64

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

    private enum Owner {
        case app(AppIdentity, appPath: String)
        case program
        case excluded
    }

    /// 프로세스 측정값을 프로세스 단위로 본 뒤 소속 단위로 묶습니다.
    /// - .app 안(본체, 도우미): 그 앱
    /// - .app 밖 실행 파일(또는 일반 앱이 아닌 번들): 부모 프로세스를 따라 올라가 처음 만나는 일반 앱. launchd(pid 1)까지 가면 프로그램 자체
    /// - Parameters:
    ///   - previous: 이전 측정의 pid → 누적 CPU 시간(나노초). 이전 값이 없는 프로세스의 CPU는 0으로 셉니다.
    ///   - elapsed: 이전 측정과의 간격(초)
    ///   - excluded: 원인으로 보지 않을 번들 ID(에이전트 자신 등). 이 앱과 이 앱에서 띄운 프로그램은 빠집니다.
    ///   - ignoredPrograms: 부모 앱이 없어도 원인으로 보지 않을 프로그램 이름(기본값은 시스템 프로세스 목록, 맥 에이전트 설정에서 바꿀 수 있음)
    public static func analyze(previous: [Int32: UInt64], current: [ProcessSample], elapsed: TimeInterval,
                               excluded: Set<String> = [],
                               ignoredPrograms: Set<String> = CulpritFinder.ignoredSystemPrograms,
                               resolve: (String) -> AppIdentity?) -> CulpritAnalysis {
        var appCache: [String: AppIdentity?] = [:]
        let byPid = Dictionary(current.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        let elapsedNs = max(elapsed, 0.001) * 1e9

        /// 이 프로세스 자신이 속한 일반 앱(.app 안이고 번들 ID가 있고 시스템 위치가 아님)
        func ownApp(_ p: ProcessSample) -> (AppIdentity, String)? {
            guard let appPath = outermostAppBundle(p.path), isUserAppLocation(appPath) else { return nil }
            let identity: AppIdentity?
            if let cached = appCache[appPath] {
                identity = cached
            } else {
                identity = resolve(appPath)
                appCache[appPath] = identity
            }
            guard let identity, !identity.bundleId.isEmpty else { return nil }
            return (identity, appPath)
        }

        var ownerCache: [Int32: Owner] = [:]
        func owner(_ p: ProcessSample) -> (Owner, insideApp: Bool) {
            if let (app, path) = ownApp(p) {
                return (excluded.contains(app.bundleId) ? .excluded : .app(app, appPath: path), true)
            }
            if let cached = ownerCache[p.pid] { return (cached, false) }
            var result = Owner.program
            var visited: Set<Int32> = [p.pid]
            var ppid = p.ppid
            var depth = 0
            while ppid > 1, depth < maxParentDepth, !visited.contains(ppid), let parent = byPid[ppid] {
                if let (app, path) = ownApp(parent) {
                    result = excluded.contains(app.bundleId) ? .excluded : .app(app, appPath: path)
                    break
                }
                visited.insert(ppid)
                ppid = parent.ppid
                depth += 1
            }
            ownerCache[p.pid] = result
            return (result, false)
        }

        struct Group {
            var usage: AppResourceUsage
            var cpuNs: UInt64 = 0
            var inAppCpuNs: UInt64 = 0
            var inAppMemory: UInt64 = 0
            var programCpuNs: [String: UInt64] = [:]
            var programMemory: [String: UInt64] = [:]
        }
        var groups: [String: Group] = [:]
        var processes: [ProcessUsage] = []
        var totalCpuNs: UInt64 = 0
        var totalMemory: UInt64 = 0
        func percent(_ ns: UInt64) -> Double { (Double(ns) / elapsedNs * 1000).rounded() / 10 }

        for p in current {
            let delta: UInt64 = previous[p.pid].map { p.cpuTimeNs >= $0 ? p.cpuTimeNs - $0 : 0 } ?? 0
            totalCpuNs += delta
            totalMemory += p.residentBytes
            let (o, insideApp) = owner(p)
            let name = p.programName
            let key: String
            let initial: AppResourceUsage
            switch o {
            case .excluded:
                continue
            case .app(let app, let appPath):
                processes.append(ProcessUsage(pid: p.pid, name: name, path: p.path, cpuPercent: percent(delta), memoryBytes: p.residentBytes,
                                              ownerBundleId: app.bundleId, ownerName: app.name, insideApp: insideApp))
                key = app.bundleId
                initial = AppResourceUsage(bundleId: app.bundleId, name: app.name, appPath: appPath, cpuPercent: 0, memoryBytes: 0, processCount: 0)
            case .program:
                processes.append(ProcessUsage(pid: p.pid, name: name, path: p.path, cpuPercent: percent(delta), memoryBytes: p.residentBytes,
                                              ownerBundleId: nil, ownerName: nil, insideApp: false))
                guard !ignoredPrograms.contains(name) else { continue }
                key = "program:" + name
                initial = AppResourceUsage(bundleId: nil, name: name, appPath: nil, cpuPercent: 0, memoryBytes: 0, processCount: 0)
            }
            var g = groups[key] ?? Group(usage: initial)
            g.cpuNs += delta
            g.usage.memoryBytes += p.residentBytes
            g.usage.processCount += 1
            if insideApp {
                g.inAppCpuNs += delta
                g.inAppMemory += p.residentBytes
            } else {
                g.programCpuNs[name, default: 0] += delta
                g.programMemory[name, default: 0] += p.residentBytes
            }
            groups[key] = g
        }

        /// 묶음에서 가장 많이 쓴 .app 밖 프로그램(앱 자신이 같거나 더 많이 쓰면 nil)
        func topProgram(_ byName: [String: UInt64], inApp: UInt64) -> String? {
            let best = byName.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }
            guard let best, best.value > inApp, best.value > 0 else { return nil }
            return best.key
        }
        func ordered(_ a: AppResourceUsage, _ b: AppResourceUsage) -> Bool {
            if a.cpuPercent != b.cpuPercent { return a.cpuPercent > b.cpuPercent }
            if a.memoryBytes != b.memoryBytes { return a.memoryBytes > b.memoryBytes }
            return a.key < b.key
        }

        let unsorted: [AppResourceUsage] = groups.values.map { (g: Group) -> AppResourceUsage in
            var u = g.usage
            u.cpuPercent = percent(g.cpuNs)
            if u.isProgram {
                u.cpuProgram = u.name
                u.memoryProgram = u.name
            } else {
                u.cpuProgram = topProgram(g.programCpuNs, inApp: g.inAppCpuNs)
                u.memoryProgram = topProgram(g.programMemory, inApp: g.inAppMemory)
            }
            return u
        }
        let usages = unsorted.sorted(by: ordered)
        processes.sort { a, b in
            a.cpuPercent != b.cpuPercent ? a.cpuPercent > b.cpuPercent
                : (a.memoryBytes != b.memoryBytes ? a.memoryBytes > b.memoryBytes : a.pid < b.pid)
        }
        return CulpritAnalysis(processes: processes, groups: usages, totalCPUPercent: percent(totalCpuNs), totalMemoryBytes: totalMemory)
    }

    /// 소속 단위 사용량만(예전 호출용)
    public static func aggregate(previous: [Int32: UInt64], current: [ProcessSample], elapsed: TimeInterval,
                                 excluded: Set<String> = [],
                                 resolve: (String) -> AppIdentity?) -> [AppResourceUsage] {
        analyze(previous: previous, current: current, elapsed: elapsed, excluded: excluded, resolve: resolve).groups
    }

    /// CPU를 가장 많이 쓰는 묶음(CPU 사용이 없으면 nil)
    public static func topByCPU(_ usages: [AppResourceUsage]) -> AppResourceUsage? {
        usages.filter { $0.cpuPercent > 0 }.max { a, b in
            a.cpuPercent != b.cpuPercent ? a.cpuPercent < b.cpuPercent
                : (a.memoryBytes != b.memoryBytes ? a.memoryBytes < b.memoryBytes : a.key > b.key)
        }
    }

    /// 메모리를 가장 많이 쓰는 묶음
    public static func topByMemory(_ usages: [AppResourceUsage]) -> AppResourceUsage? {
        usages.filter { $0.memoryBytes > 0 }.max { a, b in
            a.memoryBytes != b.memoryBytes ? a.memoryBytes < b.memoryBytes
                : (a.cpuPercent != b.cpuPercent ? a.cpuPercent < b.cpuPercent : a.key > b.key)
        }
    }

    /// 항목별 원인 후보: CPU와 부하는 CPU 사용이 가장 많은 묶음, 메모리는 메모리를 가장 많이 쓰는 묶음.
    /// 1위 묶음이 전체 사용량의 minSharePercent(%) 미만이면 그 항목은 원인 없음으로 봅니다.
    /// - Parameter hostCPUPercent: 맥 전체 CPU 사용량(%, 코어 하나 = 100). 읽지 못하는 다른 사용자 프로세스까지 합친 값이라
    ///   프로세스 합보다 크면 이 값을 전체로 씁니다.
    public static func candidates(for kinds: Set<StatusItemKind>, analysis: CulpritAnalysis,
                                  minSharePercent: Double = 0, hostCPUPercent: Double? = nil) -> [StatusItemKind: CulpritSource] {
        var result: [StatusItemKind: CulpritSource] = [:]
        let totalCPU = max(analysis.totalCPUPercent, hostCPUPercent ?? 0)
        let totalMemory = Double(analysis.totalMemoryBytes)
        let cpuTop = topByCPU(analysis.groups).flatMap { top -> CulpritSource? in
            guard totalCPU > 0, top.cpuPercent / totalCPU * 100 >= minSharePercent else { return nil }
            return top.source(program: top.cpuProgram)
        }
        let memoryTop = topByMemory(analysis.groups).flatMap { top -> CulpritSource? in
            guard totalMemory > 0, Double(top.memoryBytes) / totalMemory * 100 >= minSharePercent else { return nil }
            return top.source(program: top.memoryProgram)
        }
        for kind in kinds {
            switch kind {
            case .cpu, .load: if let cpuTop { result[kind] = cpuTop }
            case .memory: if let memoryTop { result[kind] = memoryTop }
            default: break
            }
        }
        return result
    }

    /// 묶음 목록만으로 후보(비율 확인 없음, 예전 호출용)
    public static func candidates(for kinds: Set<StatusItemKind>, usages: [AppResourceUsage]) -> [StatusItemKind: CulpritSource] {
        candidates(for: kinds, analysis: CulpritAnalysis(groups: usages,
                                                         totalCPUPercent: usages.reduce(0) { $0 + $1.cpuPercent },
                                                         totalMemoryBytes: usages.reduce(0) { $0 + $1.memoryBytes }))
    }
}

// MARK: 대기 시간(잠깐 튀는 값에 흔들리지 않게)

/// 항목별로 주의 단계가 최근 2회 이상 연속이고 진입 대기 시간만큼 이어지면 원인을 정하고, 풀린 상태가 해제 대기 시간만큼 이어지면 지웁니다.
/// 주의 단계인 동안 원인이 바뀌어도 새 원인이 진입 대기 시간만큼 계속 1위일 때만 바꿉니다.
/// 같은 앱 안에서 프로그램 이름만 바뀌면(node → python) 바로 고칩니다.
public struct CulpritTracker: Equatable, Sendable {
    /// 진입하려면 연속으로 주의 단계여야 하는 횟수(CPU 사용률 순간값이 튀는 것을 막음)
    public static let minConsecutiveAlerts = 2

    struct KindState: Equatable, Sendable {
        var aboveSince: Date?
        var aboveCount = 0
        var belowSince: Date?
        var culprit: CulpritSource?
        var pending: CulpritSource?
        var pendingSince: Date?
    }

    private(set) var states: [StatusItemKind: KindState] = [:]

    public init() {}

    /// 한 번 측정한 결과를 넣고 지금 표시할 원인 목록을 돌려줍니다.
    /// - Parameters:
    ///   - alerting: 지금 주의 단계인 항목
    ///   - top: 항목별 지금 1위(주의 단계인 항목만 있으면 됨)
    @discardableResult
    public mutating func update(now: Date, alerting: Set<StatusItemKind>, top: [StatusItemKind: CulpritSource],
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
                s.aboveCount += 1
                if s.culprit == nil {
                    if let candidate = top[kind], s.aboveCount >= Self.minConsecutiveAlerts,
                       now.timeIntervalSince(s.aboveSince!) >= config.enterDelaySec {
                        s.culprit = candidate
                        s.pending = nil
                        s.pendingSince = nil
                    }
                } else if let candidate = top[kind], candidate.key != s.culprit?.key {
                    if s.pending?.key == candidate.key, let since = s.pendingSince {
                        if now.timeIntervalSince(since) >= config.enterDelaySec {
                            s.culprit = candidate
                            s.pending = nil
                            s.pendingSince = nil
                        } else {
                            s.pending = candidate
                        }
                    } else {
                        s.pending = candidate
                        s.pendingSince = now
                    }
                } else {
                    if let candidate = top[kind] { s.culprit = candidate }   // 같은 원인: 프로그램 이름만 최신으로
                    s.pending = nil
                    s.pendingSince = nil
                }
            } else {
                s.aboveSince = nil
                s.aboveCount = 0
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

    /// 지금 표시할 원인(같은 앱이나 프로그램은 하나로 묶고 원인 항목을 모읍니다). 순서는 cpu, load, memory 원인 순
    public var culprits: [CulpritApp] {
        var result: [CulpritApp] = []
        for kind in CulpritAppsConfig.supportedKinds {
            guard let source = states[kind]?.culprit else { continue }
            if let idx = result.firstIndex(where: { $0.key == source.key }) {
                result[idx].kinds.append(kind)
                if result[idx].program == nil { result[idx].program = source.program }
            } else {
                result.append(CulpritApp(bundleId: source.bundleId, name: source.name, kinds: [kind], program: source.program))
            }
        }
        return result
    }
}

// MARK: 이용 기록에 넣기

public enum CulpritPlacement {
    /// 원인 앱을 이용 기록(usage.apps) 맨 앞에 넣고 원인 정보를 붙입니다. 원인이 없으면 원래 순서 그대로입니다.
    /// 점수는 바꾸지 않습니다(다른 페이지의 앱 정렬이 흔들리지 않도록). 기록에 없던 앱은 점수 0으로 넣습니다.
    /// 앱이 아닌 프로그램 원인은 이용 기록에 넣지 않고 원인 정보에만 둡니다.
    public static func apply(_ culprits: [CulpritApp], to payload: UsagePayload, now: Date = Date()) -> UsagePayload {
        var result = payload
        guard !culprits.isEmpty else {
            result.culprits = nil
            return result
        }
        let appCulprits = culprits.compactMap { c in c.bundleId.map { (bundleId: $0, name: c.name) } }
        let ids = Set(appCulprits.map(\.bundleId))
        let front = appCulprits.map { c in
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
    /// 소속 단위 사용량 상위(CPU 순)
    public var topApps: [AppResourceUsage]
    /// 프로세스 단위 사용량 상위(CPU 순)
    public var topProcesses: [ProcessUsage]
    public var stats: SystemStatsPayload?
    public var sampledAt: Date?
    /// 지금 측정으로 본 항목별 1위 후보(비율 기준 적용). 주의 단계가 아니어도 채웁니다.
    public var candidates: [StatusItemKind: CulpritSource]
    /// 이번 측정의 프로세스 목록 1회 읽기 시간(밀리초)
    public var readCostMs: Double?

    public init(culprits: [CulpritApp], alerting: [StatusItemKind], topApps: [AppResourceUsage],
                topProcesses: [ProcessUsage] = [], stats: SystemStatsPayload?, sampledAt: Date?,
                candidates: [StatusItemKind: CulpritSource] = [:], readCostMs: Double? = nil) {
        self.culprits = culprits
        self.alerting = alerting
        self.topApps = topApps
        self.topProcesses = topProcesses
        self.stats = stats
        self.sampledAt = sampledAt
        self.candidates = candidates
        self.readCostMs = readCostMs
    }
}
