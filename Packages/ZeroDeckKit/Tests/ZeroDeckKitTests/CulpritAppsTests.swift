import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("원인 앱 찾기와 표시")
struct CulpritAppsTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    static let apps: [String: AppIdentity] = [
        "/Applications/Google Chrome.app": AppIdentity(bundleId: "com.google.Chrome", name: "Google Chrome"),
        "/Applications/Xcode.app": AppIdentity(bundleId: "com.apple.dt.Xcode", name: "Xcode"),
        "/System/Applications/Notes.app": AppIdentity(bundleId: "com.apple.Notes", name: "메모"),
        "/System/Library/CoreServices/Finder.app": AppIdentity(bundleId: "com.apple.finder", name: "Finder"),
        "/System/Library/CoreServices/Dock.app": AppIdentity(bundleId: "com.apple.dock", name: "Dock"),
        "/Applications/zerodeck Agent.app": AppIdentity(bundleId: "com.leonardo204.zerodeck.agent", name: "zerodeck Agent"),
    ]
    func resolve(_ path: String) -> AppIdentity? { Self.apps[path] }

    func sample(_ pid: Int32, _ path: String, cpu: UInt64 = 0, mem: UInt64 = 0) -> ProcessSample {
        ProcessSample(pid: pid, path: path, cpuTimeNs: cpu, residentBytes: mem)
    }

    @Test("가장 바깥 .app 번들: 도우미 앱은 본체 앱으로, .app이 없으면 nil")
    func outermost() {
        #expect(CulpritFinder.outermostAppBundle("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
                == "/Applications/Google Chrome.app")
        #expect(CulpritFinder.outermostAppBundle(
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/A/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)")
                == "/Applications/Google Chrome.app")
        #expect(CulpritFinder.outermostAppBundle("/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator")
                == "/Applications/Xcode.app")
        #expect(CulpritFinder.outermostAppBundle("/usr/libexec/syspolicyd") == nil)
        #expect(CulpritFinder.outermostAppBundle("kernel_task") == nil)
        #expect(CulpritFinder.isUserAppLocation("/System/Applications/Notes.app"))
        #expect(CulpritFinder.isUserAppLocation("/System/Library/CoreServices/Finder.app"))
        #expect(!CulpritFinder.isUserAppLocation("/System/Library/CoreServices/Dock.app"))
        #expect(!CulpritFinder.isUserAppLocation("/Library/Apple/System/Library/CoreServices/XProtect.app"))
        #expect(CulpritFinder.isUserAppLocation("/Users/me/Applications/Foo.app"))
    }

    @Test("소속 단위로 묶기: 도우미 CPU와 메모리를 합치고, 시스템 프로세스와 에이전트 자신은 제외, CPU 순")
    func aggregate() {
        let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        let previous: [Int32: UInt64] = [1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0]
        let current = [
            sample(1, chrome, cpu: 300_000_000, mem: 500),
            sample(2, helper, cpu: 900_000_000, mem: 1500),
            sample(3, "/Applications/Xcode.app/Contents/MacOS/Xcode", cpu: 1_000_000_000, mem: 4000),
            sample(4, "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock", cpu: 5_000_000_000, mem: 9000),
            sample(5, "/usr/sbin/WindowServer", cpu: 5_000_000_000, mem: 9000),
            sample(6, "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent", cpu: 5_000_000_000, mem: 9000),
            sample(7, "/Applications/Unknown.app/Contents/MacOS/Unknown", cpu: 0, mem: 10), // 번들 ID 없음 → 부모 앱 없는 프로그램
            sample(8, "/System/Applications/Notes.app/Contents/MacOS/Notes", cpu: 7_000_000_000, mem: 100), // 이전 값 없음
        ]
        let usages = CulpritFinder.aggregate(previous: previous, current: current, elapsed: 1,
                                             excluded: ["com.leonardo204.zerodeck.agent"], resolve: resolve)
        // Dock, WindowServer는 사용자가 어쩔 수 없는 시스템 프로세스라 빠지고, 에이전트 자신도 빠짐
        #expect(usages.map(\.key) == ["com.google.Chrome", "com.apple.dt.Xcode", "com.apple.Notes", "program:Unknown"])
        #expect(usages[0].cpuProgram == nil)   // 앱 자신(도우미 포함)이 쓴 것
        #expect(usages[0].cpuPercent == 120)
        #expect(usages[0].memoryBytes == 2000)
        #expect(usages[0].processCount == 2)
        #expect(usages[0].name == "Google Chrome")
        #expect(usages[2].cpuPercent == 0)   // 처음 본 프로세스는 CPU 0
        #expect(CulpritFinder.topByCPU(usages)?.bundleId == "com.google.Chrome")
        #expect(CulpritFinder.topByMemory(usages)?.bundleId == "com.apple.dt.Xcode")
        let c = CulpritFinder.candidates(for: [.cpu, .load, .memory], usages: usages)
        #expect(c[.cpu]?.bundleId == "com.google.Chrome")
        #expect(c[.load]?.bundleId == "com.google.Chrome")
        #expect(c[.memory]?.bundleId == "com.apple.dt.Xcode")
        #expect(CulpritFinder.candidates(for: [.memory], usages: usages)[.cpu] == nil)
        #expect(CulpritFinder.topByCPU([]) == nil)
    }

    @Test("주의 단계 판단은 설정의 기준값을 따름")
    func alerting() {
        var config = CulpritAppsConfig()
        #expect(config.cpuPercent == StatThresholds().cpuPercent)
        #expect(config.memoryPercent == StatThresholds().memoryPercent)
        #expect(config.loadPerCore == StatThresholds().loadPerCore)
        let stats = SystemStatsPayload(cpu: 70, memUsed: 90, memTotal: 100, netIn: 0, netOut: 0, load1: 9, cpuCores: 8)
        #expect(config.alertingKinds(stats) == [.memory, .load])
        config.cpuPercent = 60
        config.kinds = [.cpu]
        #expect(config.alertingKinds(stats) == [.cpu])
        config.enabled = false
        #expect(config.alertingKinds(stats).isEmpty)
    }

    @Test("대기 시간: 진입 15초(설정), 해제 30초, 잠깐 튀는 값은 무시")
    func trackerDelays() {
        let chrome = CulpritSource(bundleId: "com.google.Chrome", name: "Chrome")
        var config = CulpritAppsConfig()
        config.enterDelaySec = 15
        var tracker = CulpritTracker()
        // 10초 튀었다 내려감 → 표시하지 않음
        #expect(tracker.update(now: t0, alerting: [.cpu], top: [.cpu: chrome], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 10, alerting: [.cpu], top: [.cpu: chrome], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 12, alerting: [], top: [:], config: config).isEmpty)
        // 다시 시작해 15초 이어짐 → 표시
        #expect(tracker.update(now: t0 + 20, alerting: [.cpu], top: [.cpu: chrome], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 30, alerting: [.cpu], top: [.cpu: chrome], config: config).isEmpty)
        let shown = tracker.update(now: t0 + 35, alerting: [.cpu], top: [.cpu: chrome], config: config)
        #expect(shown == [CulpritApp(bundleId: "com.google.Chrome", name: "Chrome", kinds: [.cpu])])
        // 잠깐 풀렸다 다시 주의 → 계속 표시
        #expect(tracker.update(now: t0 + 40, alerting: [], top: [:], config: config) == shown)
        #expect(tracker.update(now: t0 + 60, alerting: [.cpu], top: [.cpu: chrome], config: config) == shown)
        // 풀린 상태가 30초 이어져야 지움
        #expect(tracker.update(now: t0 + 65, alerting: [], top: [:], config: config) == shown)
        #expect(tracker.update(now: t0 + 90, alerting: [], top: [:], config: config) == shown)
        #expect(tracker.update(now: t0 + 95, alerting: [], top: [:], config: config).isEmpty)
    }

    @Test("항목별 원인 앱을 앱 단위로 합치고, 1위가 바뀌어도 진입 대기 시간만큼 이어질 때만 바꿈, 끄면 바로 지움")
    func trackerMergeAndSwitch() {
        let chrome = CulpritSource(bundleId: "com.google.Chrome", name: "Chrome")
        let xcode = CulpritSource(bundleId: "com.apple.dt.Xcode", name: "Xcode")
        var config = CulpritAppsConfig()
        config.enterDelaySec = 10
        var tracker = CulpritTracker()
        let top: [StatusItemKind: CulpritSource] = [.cpu: chrome, .load: chrome, .memory: xcode]
        tracker.update(now: t0, alerting: [.cpu, .load, .memory], top: top, config: config)
        let shown = tracker.update(now: t0 + 10, alerting: [.cpu, .load, .memory], top: top, config: config)
        #expect(shown == [CulpritApp(bundleId: "com.google.Chrome", name: "Chrome", kinds: [.cpu, .load]),
                          CulpritApp(bundleId: "com.apple.dt.Xcode", name: "Xcode", kinds: [.memory])])
        // CPU 1위가 Xcode로 바뀜: 5초만으로는 그대로, 10초 이어지면 Xcode 하나로 합쳐짐
        let swapped: [StatusItemKind: CulpritSource] = [.cpu: xcode, .load: xcode, .memory: xcode]
        #expect(tracker.update(now: t0 + 15, alerting: [.cpu, .load, .memory], top: swapped, config: config) == shown)
        #expect(tracker.update(now: t0 + 20, alerting: [.cpu, .load, .memory], top: swapped, config: config) == shown)
        let merged = tracker.update(now: t0 + 25, alerting: [.cpu, .load, .memory], top: swapped, config: config)
        #expect(merged == [CulpritApp(bundleId: "com.apple.dt.Xcode", name: "Xcode", kinds: [.cpu, .load, .memory])])
        // 대상 항목에서 빼면 그 항목은 바로 지움
        config.kinds = [.memory]
        #expect(tracker.update(now: t0 + 26, alerting: [.cpu, .load, .memory], top: swapped, config: config)
                == [CulpritApp(bundleId: "com.apple.dt.Xcode", name: "Xcode", kinds: [.memory])])
        config.enabled = false
        #expect(tracker.update(now: t0 + 27, alerting: [.memory], top: swapped, config: config).isEmpty)
        #expect(tracker.culprits.isEmpty)
    }

    @Test("이용 기록 맨 앞에 넣고(점수 유지), 원인 앱이 없으면 원래 순서로 되돌림")
    func placement() {
        let usage = UsagePayload(apps: [AppUsage(bundleId: "a", name: "A", score: 9, lastUsed: t0),
                                        AppUsage(bundleId: "b", name: "B", score: 5, lastUsed: t0),
                                        AppUsage(bundleId: "c", name: "C", score: 1, lastUsed: t0)],
                                 buttons: ["x": 1])
        let culprits = [CulpritApp(bundleId: "c", name: "C", kinds: [.cpu]),
                        CulpritApp(bundleId: "new", name: "New", kinds: [.memory])]
        let placed = CulpritPlacement.apply(culprits, to: usage, now: t0)
        #expect(placed.apps.map(\.bundleId) == ["c", "new", "a", "b"])
        #expect(placed.appScore("c") == 1)
        #expect(placed.appScore("new") == 0)
        #expect(placed.culprits == culprits)
        #expect(placed.buttons == usage.buttons)
        let restored = CulpritPlacement.apply([], to: usage, now: t0)
        #expect(restored == usage)
        #expect(restored.culprits == nil)
    }

    @Test("현재 앱 탭: 원인 앱은 앞에 있는 앱이거나 이미 버튼이 있어도 자주 쓰는 앱 맨 앞, 전체 4개")
    func currentItemsCulpritException() {
        let config = DefaultConfig.make()
        let apps = ["com.google.Chrome", "com.apple.Notes", "com.apple.mail", "com.apple.Music", "com.apple.Photos"]
        var usage = UsagePayload(apps: apps.map { AppUsage(bundleId: $0, name: $0, score: 1, lastUsed: t0) })
        // 원인 앱 없음: 앞에 있는 Chrome은 빠짐
        let plain = Personalizer.currentItems(config: config, frontBundleId: "com.google.Chrome", usage: usage, personalize: false)
        let plainApps = plain.compactMap(Personalizer.appBundleId)
        #expect(!plainApps.contains("com.google.Chrome"))
        #expect(plainApps.suffix(4) == ["com.apple.Notes", "com.apple.mail", "com.apple.Music", "com.apple.Photos"])
        #expect(plain.allSatisfy { Personalizer.culprit(for: $0, in: usage.culprits) == nil })

        // Chrome이 원인 앱: 앞에 있는 앱이어도 맨 앞
        let culprit = CulpritApp(bundleId: "com.google.Chrome", name: "Google Chrome", kinds: [.cpu])
        usage = CulpritPlacement.apply([culprit], to: usage, now: t0)
        let items = Personalizer.currentItems(config: config, frontBundleId: "com.google.Chrome", usage: usage, personalize: false)
        let frequent = Array(items.suffix(4))
        #expect(frequent.compactMap(Personalizer.appBundleId) == ["com.google.Chrome", "com.apple.Notes", "com.apple.mail", "com.apple.Music"])
        #expect(Personalizer.culprit(for: frequent[0], in: usage.culprits) == culprit)
        #expect(Personalizer.culprit(for: frequent[1], in: usage.culprits) == nil)

        // 이미 버튼이 있는 앱(사용자 프로필에 Notes 버튼)도 원인 앱이면 넣음
        var withButton = config
        let notesButton = DeckButton(title: "메모", action: .appOpen(bundleId: "com.apple.Notes"))
        withButton.profiles.append(Profile(name: "X", bundleIds: ["com.example.x"],
                                           pages: [Page(name: "p", items: [.button(notesButton)])]))
        let notesCulprit = CulpritApp(bundleId: "com.apple.Notes", name: "메모", kinds: [.memory])
        let u2 = CulpritPlacement.apply([notesCulprit], to: UsagePayload(apps: usage.apps), now: t0)
        let items2 = Personalizer.currentItems(config: withButton, frontBundleId: "com.example.x", usage: u2, personalize: false)
        #expect(items2.first?.id == notesButton.id)
        let notes = items2.filter { Personalizer.appBundleId($0) == "com.apple.Notes" }
        #expect(notes.count == 2)
        #expect(Personalizer.culprit(for: notes[0], in: u2.culprits) == nil)   // 사용자가 만든 버튼에는 표시하지 않음
        #expect(Personalizer.culprit(for: notes[1], in: u2.culprits) == notesCulprit)
    }

    @Test("예전 형식과 호환: 원인 앱 정보가 없거나 모르는 항목이 있어도 읽음")
    func compatibility() throws {
        let old = #"{"apps":[{"bundleId":"a","name":"A","score":1,"lastUsed":0}],"buttons":{}}"#
        let decoded = try JSONDecoder().decode(UsagePayload.self, from: Data(old.utf8))
        #expect(decoded.culprits == nil)
        let future = #"{"apps":[],"buttons":{},"culprits":[{"bundleId":"a","name":"A","kinds":["cpu","gpu","memory"]}]}"#
        let f = try JSONDecoder().decode(UsagePayload.self, from: Data(future.utf8))
        #expect(f.culprits?.first?.kinds == [.cpu, .memory])
        // 새 형식을 예전 앱이 읽어도 apps 순서로 원인 앱이 맨 앞
        let placed = CulpritPlacement.apply([CulpritApp(bundleId: "z", name: "Z", kinds: [.cpu])], to: decoded, now: t0)
        let data = try JSONEncoder().encode(placed)
        let roundTrip = try JSONDecoder().decode(UsagePayload.self, from: data)
        #expect(roundTrip == placed)

        // 설정 파일: 값이 없으면 기본값, 일부만 있으면 나머지는 기본값
        var config = DefaultConfig.make()
        #expect(config.culpritApps == nil)
        let partial = #"{"enabled":false,"kinds":["memory","cpu","disk"]}"#
        let c = try JSONDecoder().decode(CulpritAppsConfig.self, from: Data(partial.utf8))
        #expect(c.enabled == false)
        #expect(c.kinds == [.cpu, .memory])
        #expect(c.enterDelaySec == 4 && c.exitDelaySec == 30 && c.minSharePercent == 25)
        config.culpritApps = c
        let reloaded = try JSONDecoder().decode(DeckConfig.self, from: try JSONEncoder().encode(config))
        #expect(reloaded.culpritApps == c)
    }

    @Test("설명 문구와 작은 표시")
    func texts() {
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.cpu]).explanation == "CPU 사용이 많은 앱입니다")
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.memory]).explanation == "메모리 사용이 많은 앱입니다")
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.load]).explanation == "CPU 사용이 많아 시스템 부하를 높이는 앱입니다")
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.cpu, .memory]).explanation == "CPU와 메모리 사용이 많은 앱입니다")
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.cpu, .load, .memory]).badgeText == "CPU·부하·메모리")
        for kinds in [[StatusItemKind.cpu], [.load], [.memory], [.cpu, .load], [.cpu, .memory], [.load, .memory], [.cpu, .load, .memory]] {
            let text = CulpritApp(bundleId: "a", name: "A", kinds: kinds).explanation
            #expect(text.hasSuffix("입니다"))
            #expect(!text.contains("\u{2014}"))
        }
    }
}

#if os(macOS)
@Suite("원인 앱 감시(맥)")
struct CulpritMonitorTests {
    final class FakeReader: ProcessReading, @unchecked Sendable {
        let lock = NSLock()
        var samples: [ProcessSample] = []
        func snapshot() -> [ProcessSample] { lock.withLock { samples } }
        func set(_ s: [ProcessSample]) { lock.withLock { samples = s } }
    }

    struct FakeResolver: AppBundleResolving {
        func identity(forAppPath path: String) -> AppIdentity? {
            path == "/Applications/Busy.app" ? AppIdentity(bundleId: "com.example.busy", name: "Busy") : nil
        }
    }

    final class StatsBox: @unchecked Sendable {
        var cpu = 10.0
    }

    @Test("감시: 주의 단계가 이어지면 원인 앱이 생기고(변경 알림), 풀린 뒤 해제 대기 시간이 지나면 사라짐")
    func monitorTicks() {
        let reader = FakeReader()
        let box = StatsBox()
        let monitor = CulpritMonitor(reader: reader, resolver: FakeResolver(), excluded: [], statsProvider: {
            SystemStatsPayload(cpu: box.cpu, memUsed: 10, memTotal: 100, netIn: 0, netOut: 0, load1: 1, cpuCores: 8)
        })
        var config = CulpritAppsConfig()
        config.enterDelaySec = 10
        config.exitDelaySec = 10
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let path = "/Applications/Busy.app/Contents/MacOS/Busy"
        #expect(monitor.tick(now: t0, config: config) == false)
        box.cpu = 95
        var cpuTime: UInt64 = 0
        for i in 1...4 {
            cpuTime += 4_000_000_000
            reader.set([ProcessSample(pid: 10, path: path, cpuTimeNs: cpuTime, residentBytes: 1000),
                        ProcessSample(pid: 11, ppid: 10, path: "/usr/libexec/busyd", cpuTimeNs: cpuTime * 2, residentBytes: 1000)])
            let changed = monitor.tick(now: t0 + Double(i * 5), config: config)
            #expect(changed == (i == 3))
        }
        // Busy가 띄운 busyd가 더 많이 써서 Busy 묶음(80 + 160)이 1위, 프로그램 이름은 busyd
        #expect(monitor.current == [CulpritApp(bundleId: "com.example.busy", name: "Busy", kinds: [.cpu], program: "busyd")])
        let status = monitor.status(fresh: false)
        #expect(status.alerting == [.cpu])
        #expect(status.topApps.first?.cpuPercent == 240)
        #expect(status.topProcesses.first?.name == "busyd")
        #expect(status.topProcesses.first?.ownerBundleId == "com.example.busy")
        #expect(status.readCostMs != nil)
        box.cpu = 20
        #expect(monitor.tick(now: t0 + 25, config: config) == false)
        #expect(monitor.tick(now: t0 + 36, config: config) == true)
        #expect(monitor.current.isEmpty)
    }

    @Test("실제 맥: 앱 단위 사용량 상위가 사람이 아는 앱 이름으로 나옴")
    func realMacRanking() {
        let monitor = CulpritMonitor(excluded: UsageTracker.excluded)
        let start = Date()
        _ = LibprocProcessReader().snapshot()
        let once = Date().timeIntervalSince(start) * 1000
        let ranked = monitor.rankNow(interval: 1.0)
        let top = ranked.analysis.groups
        let lines = top.prefix(8).map { "\($0.name) [\($0.bundleId ?? "프로그램")] CPU \($0.cpuPercent)% 메모리 \($0.memoryBytes / 1_048_576)MB 프로세스 \($0.processCount) 프로그램 \($0.cpuProgram ?? "-")" }
        print("원인 후보(CPU 순):\n" + lines.joined(separator: "\n"))
        let procs = ranked.analysis.processes.prefix(8).map { "\($0.name)(\($0.pid)) → \($0.ownerName ?? "없음") CPU \($0.cpuPercent)%" }
        print("프로세스 상위:\n" + procs.joined(separator: "\n"))
        print("프로세스 목록 1회 읽기: \(String(format: "%.2f", once))ms, 다시 \(ranked.readCostMs)ms, 맥 전체 CPU \(ranked.hostCPUPercent ?? -1)%")
        if let mem = CulpritFinder.topByMemory(top) { print("메모리 1위: \(mem.name) \(mem.memoryBytes / 1_048_576)MB") }
        #expect(!top.isEmpty)
        #expect(!ranked.analysis.processes.isEmpty)
        for u in top {
            #expect(!u.name.isEmpty)
            #expect(!u.name.hasSuffix(".app"))
            guard !u.isProgram else {
                #expect(!CulpritFinder.ignoredSystemPrograms.contains(u.name))
                continue
            }
            #expect(!(u.appPath ?? "").hasPrefix("/System/Library/") || u.bundleId == "com.apple.finder")
            #expect(!u.name.contains("Helper"))
        }
    }
}
#endif
