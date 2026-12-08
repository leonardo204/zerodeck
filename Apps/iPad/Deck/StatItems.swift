import SwiftUI
import ZeroDeckKit

typealias StatSize = StatusDisplaySize
typealias StatItem = StatusItemKind
typealias StatEntry = StatusItemEntry

extension StatusItemKind {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .battery: "battery.75percent"
        case .uptime: "clock"
        case .load: "gauge.with.dots.needle.50percent"
        case .netIn: "arrow.down.circle"
        case .netOut: "arrow.up.circle"
        }
    }

    var detail: String {
        switch self {
        case .cpu: "전체 CPU 사용률"
        case .memory: "앱이 쓰는 메모리 / 전체 메모리"
        case .disk: "시동 디스크 사용량 / 전체 용량"
        case .battery: "배터리 잔량과 충전 여부(배터리가 없는 맥은 표시 안 함)"
        case .uptime: "맥을 켜거나 다시 시작한 뒤 지난 시간"
        case .load: "1분 평균 부하(실행을 기다리는 작업 수)와 CPU 코어 수"
        case .netIn: "초당 받는 데이터 양"
        case .netOut: "초당 보내는 데이터 양"
        }
    }

    /// 표시줄에 보일 값과 막대(0~1, 없으면 막대 없음)
    func value(_ s: SystemStatsPayload?) -> (text: String, fraction: Double?)? {
        guard let s else { return ("-", nil) }
        switch self {
        case .cpu: return (String(format: "%.0f%%", s.cpu), s.cpu / 100)
        case .memory:
            // 메모리는 활성 상태 보기처럼 1024 기준, 디스크는 Finder처럼 1000 기준으로 씁니다.
            return ("\(StatFormat.gb(s.memUsed, binary: true)) / \(StatFormat.gb(s.memTotal, binary: true))",
                    s.memTotal > 0 ? Double(s.memUsed) / Double(s.memTotal) : 0)
        case .disk:
            guard let u = s.diskUsed, let t = s.diskTotal, t > 0 else { return ("-", nil) }
            return ("\(StatFormat.gb(u, decimals: 0)) / \(StatFormat.gb(t, decimals: 0))", Double(u) / Double(t))
        case .battery:
            // 배터리가 없는 맥(데스크톱)은 항목을 숨깁니다.
            guard let p = s.batteryPercent else { return s.uptimeSec == nil ? ("-", nil) : nil }
            return ("\(p)%" + (s.batteryCharging == true ? " 충전 중" : ""), Double(p) / 100)
        case .uptime:
            guard let u = s.uptimeSec else { return ("-", nil) }
            return (StatFormat.duration(u), nil)
        case .load:
            guard let l = s.load1 else { return ("-", nil) }
            let cores = s.cpuCores ?? 0
            return (cores > 0 ? String(format: "%.2f (코어 %d개)", l, cores) : String(format: "%.2f", l),
                    cores > 0 ? l / Double(cores) : nil)
        case .netIn: return (StatFormat.rate(s.netIn), nil)
        case .netOut: return (StatFormat.rate(s.netOut), nil)
        }
    }

    /// 작은 아이콘 모드의 짧은 값(한 칸이 좁아 비율이나 짧은 단위로 줄임). nil이면 보통 값을 씀
    func shortValue(_ s: SystemStatsPayload?) -> String? {
        guard let s else { return nil }
        switch self {
        case .memory: return s.memTotal > 0 ? String(format: "%.0f%%", Double(s.memUsed) / Double(s.memTotal) * 100) : nil
        case .disk:
            guard let u = s.diskUsed, let t = s.diskTotal, t > 0 else { return nil }
            return String(format: "%.0f%%", Double(u) / Double(t) * 100)
        case .battery:
            guard let p = s.batteryPercent else { return nil }
            return "\(p)%" + (s.batteryCharging == true ? "+" : "")
        case .uptime:
            guard let u = s.uptimeSec else { return nil }
            let d = Int(u / 86_400), h = Int(u / 3600)
            return d > 0 ? "\(d)일" : "\(h)시간"
        case .load: return s.load1.map { String(format: "%.1f", $0) }
        default: return nil
        }
    }
}

extension StatusItemEntry {
    /// 빌드 10, 11의 처음 설정(부하만 꺼짐, 7개)을 그대로 쓰고 있으면 부하를 켜 8개(짝수)로 맞춥니다. 한 번만 바꿉니다.
    static func migrated(_ saved: [StatEntry]) -> [StatEntry] {
        var list = normalized(saved)
        let key = "statEntries.migratedEven"
        if !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
            let oldDefault: [StatItem] = [.cpu, .memory, .disk, .battery, .uptime, .netIn, .netOut]
            if list.filter(\.on).map(\.item) == oldDefault, let i = list.firstIndex(where: { $0.item == .load }) {
                list[i].on = true
            }
        }
        return list
    }
}

enum StatFormat {
    static func gb(_ bytes: UInt64, decimals: Int = 1, binary: Bool = false) -> String {
        let g = Double(bytes) / (binary ? 1_073_741_824 : 1_000_000_000)
        if g >= 1000 { return String(format: "%.1fTB", g / 1000) }
        return String(format: "%.\(decimals)fGB", g)
    }

    static func rate(_ bps: UInt64) -> String {
        let v = Double(bps)
        if v >= 1_048_576 { return String(format: "%.1fMB/s", v / 1_048_576) }
        if v >= 1024 { return String(format: "%.0fKB/s", v / 1024) }
        return "\(bps)B/s"
    }

    static func duration(_ sec: Double) -> String {
        let m = Int(sec / 60), d = m / 1440, h = (m % 1440) / 60, mm = m % 60
        if d > 0 { return "\(d)일 \(h)시간" }
        if h > 0 { return "\(h)시간 \(mm)분" }
        return "\(mm)분"
    }
}

/// 설정 > 맥 상태 항목: 켜고 끄기, 순서 바꾸기(위로, 아래로 버튼)
struct StatItemsEditor: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        List {
            Section {
                Picker("크기", selection: $state.statSize) {
                    ForEach(StatSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("작은 아이콘은 기호와 짧은 값만 보여 주어 8개가 한 줄에 들어갑니다. 큰 아이콘은 이름과 자세한 값을 보여 주고, 5개를 넘으면 두 줄로 나눕니다.")
            }
            Section {
                ForEach(Array(state.statEntries.enumerated()), id: \.element.id) { index, entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.item.symbol).frame(width: 24).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.item.title)
                            Text(entry.item.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { state.moveStat(at: index, by: -1) } label: { Image(systemName: "arrow.up") }
                            .buttonStyle(.borderless).disabled(index == 0)
                            .accessibilityLabel("\(entry.item.title) 위로")
                        Button { state.moveStat(at: index, by: 1) } label: { Image(systemName: "arrow.down") }
                            .buttonStyle(.borderless).disabled(index == state.statEntries.count - 1)
                            .accessibilityLabel("\(entry.item.title) 아래로")
                        Toggle(entry.item.title, isOn: $state.statEntries[index].on).labelsHidden()
                    }
                }
            } footer: {
                Text("켠 항목이 위쪽 맥 상태 표시줄에 이 순서대로 보입니다. 옆으로 밀지 않고 모두 보이며, 줄마다 칸 수를 고르게 나눠 빈 칸이 생기지 않습니다. 온도와 팬 속도는 Apple Silicon 맥에서 공개된 방법으로 읽을 수 없어 넣지 않았습니다.")
            }
            Section {
                Toggle("기준을 넘으면 표시", isOn: $state.statAlerts)
                if state.statAlerts {
                    Stepper("CPU \(Int(state.statThresholds.cpuPercent))% 이상",
                            value: $state.statThresholds.cpuPercent, in: 50...95, step: 5)
                    Stepper("메모리 \(Int(state.statThresholds.memoryPercent))% 이상",
                            value: $state.statThresholds.memoryPercent, in: 50...95, step: 1)
                    Stepper("디스크 \(Int(state.statThresholds.diskPercent))% 이상",
                            value: $state.statThresholds.diskPercent, in: 50...95, step: 1)
                    Stepper("배터리 \(Int(state.statThresholds.batteryPercent))% 이하(충전 중 제외)",
                            value: $state.statThresholds.batteryPercent, in: 5...50, step: 5)
                    Stepper(String(format: "부하 코어 수의 %.1f배 이상", state.statThresholds.loadPerCore),
                            value: $state.statThresholds.loadPerCore, in: 0.5...3, step: 0.1)
                    Stepper("켜진 시간 \(Int(state.statThresholds.uptimeDays))일 이상",
                            value: $state.statThresholds.uptimeDays, in: 1...60, step: 1)
                    Button("기준을 처음 값으로") { state.statThresholds = StatThresholds() }
                }
            } header: {
                Text("경고 표시")
            } footer: {
                Text("기준을 넘은 항목은 주황색(주의)으로, 더 넘으면 빨간색(위험)으로 칸 테두리와 값을 표시합니다. 위험 기준은 CPU +10%, 메모리 +7%, 디스크 +5%, 배터리 기준의 절반, 부하 기준의 1.5배입니다. 맥 상태 표시줄을 닫아 두어도 10초마다 확인해 위쪽 맥 상태 버튼에 점으로 알립니다. 받기, 보내기는 기준이 없습니다.")
            }
            Section {
                Button("처음 설정으로 되돌리기") { state.statEntries = StatItem.defaultEntries }
            }
        }
        .navigationTitle("맥 상태 항목")
    }
}
