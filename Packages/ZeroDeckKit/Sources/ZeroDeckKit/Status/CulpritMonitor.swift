#if os(macOS)
import Darwin
import Foundation

/// libproc으로 실행 중인 프로세스의 경로, 누적 CPU 시간, 실제 메모리를 읽습니다(샌드박스 없는 앱).
/// 다른 사용자(root 등)의 프로세스는 읽지 못하면 건너뜁니다.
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
            var info = proc_taskinfo()
            let size = Int32(MemoryLayout<proc_taskinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { continue }
            let len = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            guard len > 0 else { continue }
            let path = String(decoding: pathBuffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
            // 누적 CPU 시간은 mach 시간 단위(애플 실리콘은 나노초가 아님)라 나노초로 바꿉니다.
            let ticks = info.pti_total_user &+ info.pti_total_system
            let ns = ticks.multipliedReportingOverflow(by: numer).overflow ? ticks / denom * numer : ticks * numer / denom
            result.append(ProcessSample(pid: pid, path: path, cpuTimeNs: ns, residentBytes: info.pti_resident_size))
        }
        return result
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

/// 맥 에이전트에서 주기적으로 맥 상태를 재고, 주의 단계인 동안 원인 앱을 정합니다.
/// 프로세스 목록은 주의 단계인 항목이 있거나 원인 앱을 표시 중일 때만 읽습니다.
public final class CulpritMonitor: @unchecked Sendable {
    private let reader: ProcessReading
    private let resolver: AppBundleResolving
    private let excluded: Set<String>
    private let statsProvider: () -> SystemStatsPayload
    private let lock = NSLock()
    private var tracker = CulpritTracker()
    private var lastProcesses: (cpu: [Int32: UInt64], time: Date)?
    private var lastUsages: [AppResourceUsage] = []
    private var lastStats: SystemStatsPayload?
    private var lastAlerting: Set<StatusItemKind> = []
    private var lastSampled: Date?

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

    public var current: [CulpritApp] { lock.withLock { tracker.culprits } }

    /// 한 번 측정합니다. 표시할 원인 앱이 바뀌었으면 true
    @discardableResult
    public func tick(now: Date = Date(), config: CulpritAppsConfig) -> Bool {
        lock.withLock {
            let before = tracker.culprits
            let stats = statsProvider()
            lastStats = stats
            let alerting = config.alertingKinds(stats)
            lastAlerting = alerting
            var top: [StatusItemKind: AppIdentity] = [:]
            if config.enabled, !alerting.isEmpty || !before.isEmpty {
                let usages = sampleProcesses(now: now)
                top = CulpritFinder.candidates(for: alerting, usages: usages)
            } else {
                lastProcesses = nil
            }
            let after = tracker.update(now: now, alerting: alerting, top: top, config: config)
            return before != after
        }
    }

    /// 지금 앱 단위 사용량(간격 interval초로 두 번 읽음). MCP 조회용
    public func rankNow(interval: TimeInterval = 0.5) -> [AppResourceUsage] {
        let first = reader.snapshot()
        let start = Date()
        Thread.sleep(forTimeInterval: interval)
        let second = reader.snapshot()
        let elapsed = Date().timeIntervalSince(start)
        return CulpritFinder.aggregate(previous: Dictionary(first.map { ($0.pid, $0.cpuTimeNs) }, uniquingKeysWith: { a, _ in a }),
                                       current: second, elapsed: elapsed, excluded: excluded,
                                       resolve: resolver.identity(forAppPath:))
    }

    public func status(fresh: Bool) -> CulpritStatus {
        let top = fresh ? rankNow() : lock.withLock { lastUsages }
        return lock.withLock {
            CulpritStatus(culprits: tracker.culprits,
                          alerting: CulpritAppsConfig.supportedKinds.filter(lastAlerting.contains),
                          topApps: Array(top.prefix(8)), stats: lastStats, sampledAt: fresh ? Date() : lastSampled)
        }
    }

    private func sampleProcesses(now: Date) -> [AppResourceUsage] {
        let samples = reader.snapshot()
        let cpu = Dictionary(samples.map { ($0.pid, $0.cpuTimeNs) }, uniquingKeysWith: { a, _ in a })
        defer { lastProcesses = (cpu, now) }
        guard let last = lastProcesses else { return [] }
        let usages = CulpritFinder.aggregate(previous: last.cpu, current: samples, elapsed: now.timeIntervalSince(last.time),
                                             excluded: excluded, resolve: resolver.identity(forAppPath:))
        lastUsages = usages
        lastSampled = now
        return usages
    }
}
#endif
