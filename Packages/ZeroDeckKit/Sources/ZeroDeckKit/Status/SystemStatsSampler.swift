#if os(macOS)
import Darwin
import Foundation

/// CPU, 메모리, 네트워크 사용량(설계서 7절 SystemStatsMonitor)
public final class SystemStatsSampler: @unchecked Sendable {
    public struct CPUTicks: Equatable, Sendable {
        public var busy: UInt64
        public var total: UInt64
    }

    private var lastCPU: CPUTicks?
    private var lastNet: (inBytes: UInt64, outBytes: UInt64, time: Date)?

    public init() {}

    /// 두 시점의 틱 차이로 사용률(0~100)을 구합니다.
    public static func cpuPercent(previous: CPUTicks, current: CPUTicks) -> Double {
        guard current.total > previous.total else { return 0 }
        let busy = Double(current.busy &- previous.busy)
        let total = Double(current.total &- previous.total)
        return min(100, max(0, busy / total * 100))
    }

    public static func readCPU() -> CPUTicks? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var busy: UInt64 = 0, total: UInt64 = 0
        for cpu in 0..<Int(count) {
            let base = cpu * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            busy += user + system + nice
            total += user + system + nice + idle
        }
        return CPUTicks(busy: busy, total: total)
    }

    /// (사용 중, 전체) 바이트. 사용 중 = 앱 메모리 + 고정 + 압축(활성 상태 보기와 비슷한 기준)
    public static func readMemory() -> (used: UInt64, total: UInt64) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(getpagesize())
        let app = UInt64(stats.internal_page_count) &- UInt64(stats.purgeable_count)
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    /// 루프백을 제외한 인터페이스의 누적 송수신 바이트
    public static func readNetwork() -> (inBytes: UInt64, outBytes: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return (0, 0) }
        defer { freeifaddrs(head) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            let ifa = ptr.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) == 0, let data = ifa.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                inBytes += UInt64(d.ifi_ibytes)
                outBytes += UInt64(d.ifi_obytes)
            }
            cursor = ifa.ifa_next
        }
        return (inBytes, outBytes)
    }

    /// 한 번 측정. 첫 호출의 CPU, 네트워크 속도는 0입니다.
    public func sample(now: Date = Date()) -> SystemStatsPayload {
        var cpu = 0.0
        if let current = Self.readCPU() {
            if let lastCPU { cpu = Self.cpuPercent(previous: lastCPU, current: current) }
            lastCPU = current
        }
        let mem = Self.readMemory()
        let net = Self.readNetwork()
        var inRate: UInt64 = 0, outRate: UInt64 = 0
        if let lastNet {
            let dt = max(now.timeIntervalSince(lastNet.time), 0.001)
            // 카운터가 줄었으면(인터페이스 재시작 등) 0으로 봅니다.
            let din = net.inBytes >= lastNet.inBytes ? net.inBytes - lastNet.inBytes : 0
            let dout = net.outBytes >= lastNet.outBytes ? net.outBytes - lastNet.outBytes : 0
            inRate = UInt64(Double(din) / dt)
            outRate = UInt64(Double(dout) / dt)
        }
        lastNet = (net.inBytes, net.outBytes, now)
        return SystemStatsPayload(cpu: (cpu * 10).rounded() / 10, memUsed: mem.used, memTotal: mem.total,
                                  netIn: inRate, netOut: outRate)
    }
}
#endif
