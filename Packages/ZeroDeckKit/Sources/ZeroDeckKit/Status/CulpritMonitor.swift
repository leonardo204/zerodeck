#if os(macOS)
import Darwin
import Foundation

/// libproc으로 실행 중인 프로세스의 경로, 부모 pid, 누적 CPU 시간, 실제 메모리를 읽습니다(샌드박스 없는 앱).
/// 다른 사용자(root 등)의 프로세스는 CPU와 메모리를 읽지 못해 0으로 두고, 부모를 따라가는 데만 씁니다.
public struct LibprocProcessReader: ProcessReading {
    public init() {}

    public func snapshot() -> [ProcessSample] {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let numer = UInt64(max(timebase.numer, 1)), denom = UInt64(max(timebase.denom, 1))

        let count = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) / MemoryLayout<pid_t>.stride + 64)
        let bytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard bytes > 0 else { return [] }
        let n = Int(bytes) / MemoryLayout<pid_t>.stride
        var result: [ProcessSample] = []
        result.reserveCapacity(n)
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        for pid in pids.prefix(n) where pid > 0 {
            // 부모 pid와 짧은 이름: 자기 프로세스는 BSD 정보, 다른 사용자 프로세스는 짧은 BSD 정보로 읽습니다.
            var ppid: Int32 = 0
            var shortName: String?
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize {
                ppid = Int32(bitPattern: bsd.pbi_ppid)
                shortName = withUnsafeBytes(of: bsd.pbi_comm) { Self.cString($0) }
            } else {
                var short = proc_bsdshortinfo()
                let shortSize = Int32(MemoryLayout<proc_bsdshortinfo>.stride)
                guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, shortSize) == shortSize else { continue }
                ppid = Int32(bitPattern: short.pbsi_ppid)
                shortName = withUnsafeBytes(of: short.pbsi_comm) { Self.cString($0) }
            }
            let len = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let path = len > 0 ? String(decoding: pathBuffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : ""
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.stride)
            var ns: UInt64 = 0
            var resident: UInt64 = 0
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size {
                // 누적 CPU 시간은 mach 시간 단위(애플 실리콘은 나노초가 아님)라 나노초로 바꿉니다.
                let ticks = info.pti_total_user &+ info.pti_total_system
                ns = ticks.multipliedReportingOverflow(by: numer).overflow ? ticks / denom * numer : ticks * numer / denom
                resident = info.pti_resident_size
            }
            result.append(ProcessSample(pid: pid, ppid: ppid, path: path, shortName: shortName, cpuTimeNs: ns, residentBytes: resident))
        }
        return result
    }

    private static func cString(_ raw: UnsafeRawBufferPointer) -> String? {
        let bytes = raw.prefix { $0 != 0 }
        return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
    }
}

/// 앱 번들에서 번들 ID와 사용자에게 보이는 이름을 읽습니다. 번들 ID가 없거나 백그라운드 전용이면 일반 앱이 아닙니다.
public final class BundleAppResolver: AppBundleResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [String: AppIdentity?] = [:]

    public init() {}

    public func identity(forAppPath path: String) -> AppIdentity? {
        if let cached = lock.withLock({ cache[path] }) { return cached }
        let resolved = Self.read(path)
        lock.withLock { cache[path] = resolved }
        return resolved
    }

    static func read(_ path: String) -> AppIdentity? {
        guard let bundle = Bundle(path: path), let id = bundle.bundleIdentifier, !id.isEmpty else { return nil }
        let info = bundle.infoDictionary ?? [:]
        if (info["LSBackgroundOnly"] as? Bool) == true || (info["LSBackgroundOnly"] as? String) == "1" { return nil }
        var name = FileManager.default.displayName(atPath: path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        if name.isEmpty {
            name = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                ?? (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? id
        }
        return AppIdentity(bundleId: id, name: name)
    }
}

/// 맥 에이전트에서 주기적으로 맥 상태를 재고, 주의 단계인 동안 원인 앱(또는 프로그램)을 정합니다.
/// 프로세스 목록은 주의 단계인 항목이 있거나 원인을 표시 중일 때만 읽습니다.
public final class CulpritMonitor: @unchecked Sendable {
    private let reader: ProcessReading
    private let resolver: AppBundleResolving
    private var excluded: Set<String>
    private var ignoredPrograms: Set<String> = CulpritFinder.ignoredSystemPrograms
    private let statsProvider: () -> SystemStatsPayload
    private let lock = NSLock()
    private var tracker = CulpritTracker()
    private var lastProcesses: (cpu: [Int32: UInt64], time: Date)?
    private var lastAnalysis = CulpritAnalysis()
    private var lastCandidates: [StatusItemKind: CulpritSource] = [:]
    private var lastStats: SystemStatsPayload?
    private var lastAlerting: Set<StatusItemKind> = []
    private var lastSampled: Date?
    private var lastReadCostMs: Double?

    public init(reader: ProcessReading = LibprocProcessReader(), resolver: AppBundleResolving = BundleAppResolver(),
                excluded: Set<String> = [], statsProvider: (() -> SystemStatsPayload)? = nil) {
        self.reader = reader
        self.resolver = resolver
        self.excluded = excluded
        self.statsProvider = statsProvider ?? CulpritMonitor.makeDefaultStatsProvider()
    }

    /// CPU, 메모리, 부하만 읽는 가벼운 측정(디스크, 배터리, 네트워크는 읽지 않음)
    static func makeDefaultStatsProvider() -> () -> SystemStatsPayload {
        var last: SystemStatsSampler.CPUTicks?
        return {
            var cpu = 0.0
            if let current = SystemStatsSampler.readCPU() {
                if let last { cpu = SystemStatsSampler.cpuPercent(previous: last, current: current) }
                last = current
            }
            let mem = SystemStatsSampler.readMemory()
            return SystemStatsPayload(cpu: cpu, memUsed: mem.used, memTotal: mem.total, netIn: 0, netOut: 0,
                                      load1: SystemStatsSampler.readLoad1(),
                                      cpuCores: ProcessInfo.processInfo.activeProcessorCount)
        }
    }

    /// 맥 전체 CPU 사용량(%, 코어 하나 = 100)
    static func hostCPUPercent(_ stats: SystemStatsPayload?) -> Double? {
        guard let stats, let cores = stats.cpuCores, cores > 0 else { return nil }
        return stats.cpu * Double(cores)
    }

    public var current: [CulpritApp] { lock.withLock { tracker.culprits } }

    /// 원인으로 보지 않을 앱(번들 ID)과 프로그램(실행 파일 이름)을 바꿉니다. 다음 측정부터 적용됩니다.
    public func setExclusions(apps: Set<String>, programs: Set<String>) {
        lock.withLock {
            excluded = apps
            ignoredPrograms = programs
        }
    }

    public var exclusions: (apps: Set<String>, programs: Set<String>) {
        lock.withLock { (excluded, ignoredPrograms) }
    }

    /// 한 번 측정합니다. 표시할 원인이 바뀌었으면 true
    @discardableResult
    public func tick(now: Date = Date(), config: CulpritAppsConfig) -> Bool {
        lock.withLock {
            let before = tracker.culprits
            let stats = statsProvider()
            lastStats = stats
            let alerting = config.alertingKinds(stats)
            lastAlerting = alerting
            var top: [StatusItemKind: CulpritSource] = [:]
            if config.enabled, !alerting.isEmpty || !before.isEmpty {
                if let analysis = sampleProcesses(now: now) {
                    lastCandidates = CulpritFinder.candidates(for: Set(CulpritAppsConfig.supportedKinds), analysis: analysis,
                                                              minSharePercent: config.minSharePercent,
                                                              hostCPUPercent: Self.hostCPUPercent(stats))
                    top = lastCandidates.filter { alerting.contains($0.key) }
                }
            } else {
                lastProcesses = nil
            }
            let after = tracker.update(now: now, alerting: alerting, top: top, config: config)
            return before != after
        }
    }

    /// 지금 사용량(간격 interval초로 두 번 읽음). MCP 조회용
    public func rankNow(interval: TimeInterval = 0.5) -> (analysis: CulpritAnalysis, hostCPUPercent: Double?, readCostMs: Double) {
        let cpuBefore = SystemStatsSampler.readCPU()
        let readStart = Date()
        let first = reader.snapshot()
        let readCost = Date().timeIntervalSince(readStart) * 1000
        let start = Date()
        Thread.sleep(forTimeInterval: interval)
        let second = reader.snapshot()
        let elapsed = Date().timeIntervalSince(start)
        var host: Double?
        if let cpuBefore, let cpuAfter = SystemStatsSampler.readCPU() {
            host = SystemStatsSampler.cpuPercent(previous: cpuBefore, current: cpuAfter) * Double(ProcessInfo.processInfo.activeProcessorCount)
        }
        let (excludedNow, ignoredNow) = lock.withLock { (excluded, ignoredPrograms) }
        let analysis = CulpritFinder.analyze(previous: Dictionary(first.map { ($0.pid, $0.cpuTimeNs) }, uniquingKeysWith: { a, _ in a }),
                                             current: second, elapsed: elapsed, excluded: excludedNow,
                                             ignoredPrograms: ignoredNow,
                                             resolve: resolver.identity(forAppPath:))
        return (analysis, host, (readCost * 100).rounded() / 100)
    }

    public func status(fresh: Bool, config: CulpritAppsConfig = CulpritAppsConfig()) -> CulpritStatus {
        var analysis: CulpritAnalysis
        var candidates: [StatusItemKind: CulpritSource]
        var readCost: Double?
        if fresh {
            let r = rankNow()
            analysis = r.analysis
            readCost = r.readCostMs
            candidates = CulpritFinder.candidates(for: Set(CulpritAppsConfig.supportedKinds), analysis: analysis,
                                                  minSharePercent: config.minSharePercent, hostCPUPercent: r.hostCPUPercent)
        } else {
            (analysis, candidates, readCost) = lock.withLock { (lastAnalysis, lastCandidates, lastReadCostMs) }
        }
        return lock.withLock {
            CulpritStatus(culprits: tracker.culprits,
                          alerting: CulpritAppsConfig.supportedKinds.filter(lastAlerting.contains),
                          topApps: Array(analysis.groups.prefix(8)), topProcesses: Array(analysis.processes.prefix(10)),
                          stats: lastStats, sampledAt: fresh ? Date() : lastSampled,
                          candidates: candidates, readCostMs: readCost)
        }
    }

    /// 프로세스 목록을 읽어 이전 측정과 비교합니다. 이전 측정이 없으면(주의 단계 첫 회) nil
    private func sampleProcesses(now: Date) -> CulpritAnalysis? {
        let readStart = Date()
        let samples = reader.snapshot()
        lastReadCostMs = (Date().timeIntervalSince(readStart) * 100_000).rounded() / 100
        let cpu = Dictionary(samples.map { ($0.pid, $0.cpuTimeNs) }, uniquingKeysWith: { a, _ in a })
        defer { lastProcesses = (cpu, now) }
        guard let last = lastProcesses else { return nil }
        let analysis = CulpritFinder.analyze(previous: last.cpu, current: samples, elapsed: now.timeIntervalSince(last.time),
                                             excluded: excluded, ignoredPrograms: ignoredPrograms,
                                             resolve: resolver.identity(forAppPath:))
        lastAnalysis = analysis
        lastSampled = now
        return analysis
    }
}
#endif
