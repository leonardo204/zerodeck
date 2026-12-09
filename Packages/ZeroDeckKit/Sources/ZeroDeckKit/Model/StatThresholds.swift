import Foundation

/// 맥 상태 항목의 경고 단계
public enum StatAlertLevel: Int, Comparable, Sendable {
    case normal, warning, critical
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// 맥 상태 경고 기준(아이패드에 저장). 주의 기준만 사용자가 바꾸고, 위험 기준은 주의 기준에서 정해진 폭만큼 떨어진 값입니다.
/// 기본값은 많이 쓰는 맥 상태 도구(iStat Menus, 활성 상태 보기)의 경고 색 기준과 비슷하게 잡았습니다.
public struct StatThresholds: Codable, Equatable, Sendable {
    /// CPU 사용률(%) 이상이면 주의, +10이면 위험
    public var cpuPercent: Double = 85
    /// 메모리 사용률(%) 이상이면 주의, +7이면 위험
    public var memoryPercent: Double = 88
    /// 디스크 사용률(%) 이상이면 주의, +5이면 위험
    public var diskPercent: Double = 90
    /// 배터리 잔량(%) 이하이고 충전 중이 아니면 주의, 절반 이하이면 위험
    public var batteryPercent: Double = 20
    /// 1분 평균 부하가 CPU 코어 수의 이 배수 이상이면 주의, 1.5배이면 위험
    public var loadPerCore: Double = 1.0
    /// 켜진 시간(일) 이상이면 주의(다시 시작 권장). 위험 단계는 없음
    public var uptimeDays: Double = 14

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case cpuPercent, memoryPercent, diskPercent, batteryPercent, loadPerCore, uptimeDays
    }

    /// 빠진 값은 기본값으로 읽습니다(맥과 공유하는 설정에서 일부만 들어 있어도 읽음).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = StatThresholds()
        func read(_ key: CodingKeys, _ fallback: Double) -> Double {
            ((try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil).flatMap { $0.isFinite ? $0 : nil } ?? fallback
        }
        cpuPercent = read(.cpuPercent, d.cpuPercent)
        memoryPercent = read(.memoryPercent, d.memoryPercent)
        diskPercent = read(.diskPercent, d.diskPercent)
        batteryPercent = read(.batteryPercent, d.batteryPercent)
        loadPerCore = read(.loadPerCore, d.loadPerCore)
        uptimeDays = read(.uptimeDays, d.uptimeDays)
    }

    public func level(_ kind: StatusItemKind, _ s: SystemStatsPayload?) -> StatAlertLevel {
        guard let s else { return .normal }
        func up(_ value: Double, _ warn: Double, _ crit: Double) -> StatAlertLevel {
            value >= crit ? .critical : (value >= warn ? .warning : .normal)
        }
        switch kind {
        case .cpu:
            return up(s.cpu, cpuPercent, min(cpuPercent + 10, 99))
        case .memory:
            guard s.memTotal > 0 else { return .normal }
            return up(Double(s.memUsed) / Double(s.memTotal) * 100, memoryPercent, min(memoryPercent + 7, 99))
        case .disk:
            guard let u = s.diskUsed, let t = s.diskTotal, t > 0 else { return .normal }
            return up(Double(u) / Double(t) * 100, diskPercent, min(diskPercent + 5, 99))
        case .battery:
            guard let p = s.batteryPercent, s.batteryCharging != true else { return .normal }
            let v = Double(p)
            return v <= batteryPercent / 2 ? .critical : (v <= batteryPercent ? .warning : .normal)
        case .load:
            guard let l = s.load1, let cores = s.cpuCores, cores > 0 else { return .normal }
            let ratio = l / Double(cores)
            return up(ratio, loadPerCore, loadPerCore * 1.5)
        case .uptime:
            guard let u = s.uptimeSec else { return .normal }
            return u / 86_400 >= uptimeDays ? .warning : .normal
        case .netIn, .netOut:
            return .normal
        }
    }

    /// 설정 화면에서 바꿀 수 있는 항목인지
    public static func isAdjustable(_ kind: StatusItemKind) -> Bool {
        ![.netIn, .netOut].contains(kind)
    }
}
