import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("원인 프로그램 추적(부모 앱, 프로그램 원인, 비율, 연속 주의, 설정 이전)")
struct CulpritProgramTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    static let apps: [String: AppIdentity] = [
        "/System/Applications/Utilities/Terminal.app": AppIdentity(bundleId: "com.apple.Terminal", name: "터미널"),
        "/Applications/Naby.app": AppIdentity(bundleId: "com.example.naby", name: "Naby"),
        "/Applications/Visual Studio Code.app": AppIdentity(bundleId: "com.microsoft.VSCode", name: "Visual Studio Code"),
        "/Applications/Google Chrome.app": AppIdentity(bundleId: "com.google.Chrome", name: "Google Chrome"),
        "/Applications/zerodeck Agent.app": AppIdentity(bundleId: "com.leonardo204.zerodeck.agent", name: "zerodeck Agent"),
    ]
    func resolve(_ path: String) -> AppIdentity? { Self.apps[path] }

    /// 초당 CPU 사용률(%)로 누적 CPU 시간 만들기(간격 1초)
    func p(_ pid: Int32, _ ppid: Int32, _ path: String, cpu: Double = 0, mem: UInt64 = 0) -> ProcessSample {
        ProcessSample(pid: pid, ppid: ppid, path: path, cpuTimeNs: UInt64(cpu * 10_000_000), residentBytes: mem)
    }
    func analyze(_ samples: [ProcessSample], excluded: Set<String> = []) -> CulpritAnalysis {
        CulpritFinder.analyze(previous: Dictionary(uniqueKeysWithValues: samples.map { ($0.pid, 0) }), current: samples,
                              elapsed: 1, excluded: excluded, resolve: resolve)
    }

    static let terminal = "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal"
    static let naby = "/Applications/Naby.app/Contents/MacOS/Naby"
    static let code = "/Applications/Visual Studio Code.app/Contents/MacOS/Electron"
    static let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

    @Test("부모 추적: 터미널에서 띄운 .app 밖 프로그램(login 거쳐 zsh 아래 node)은 터미널 + node로 묶임")
    func parentTracking() {
        let samples = [
            p(1, 0, "/sbin/launchd"),
            p(100, 1, Self.terminal, cpu: 3, mem: 100),
            p(101, 100, "/usr/bin/login"),                 // root라 CPU를 못 읽어도 부모 추적에는 씀
            p(102, 101, "/bin/zsh", cpu: 0.5, mem: 10),
            p(103, 102, "/opt/homebrew/bin/node", cpu: 900, mem: 500),
            p(104, 102, "/usr/bin/python3.12", cpu: 40, mem: 900),
            p(200, 1, Self.naby, cpu: 20, mem: 300),
        ]
        let a = analyze(samples)
        #expect(a.groups.map(\.key) == ["com.apple.Terminal", "com.example.naby"])
        let term = a.groups[0]
        #expect(term.cpuPercent == 943.5)
        #expect(term.processCount == 5)
        #expect(term.cpuProgram == "node")
        #expect(term.memoryProgram == "python3.12")
        #expect(a.groups[1].cpuProgram == nil)
        let node = a.processes.first
        #expect(node?.name == "node" && node?.pid == 103 && node?.ownerBundleId == "com.apple.Terminal" && node?.insideApp == false)
        #expect(a.processes.first { $0.pid == 100 }?.insideApp == true)

        let c = CulpritFinder.candidates(for: [.cpu, .load, .memory], analysis: a, minSharePercent: 25, hostCPUPercent: 1000)
        #expect(c[.cpu] == CulpritSource(bundleId: "com.apple.Terminal", name: "터미널", program: "node"))
        #expect(c[.load] == c[.cpu])
        #expect(c[.memory] == CulpritSource(bundleId: "com.apple.Terminal", name: "터미널", program: "python3.12"))

        // 원인 정보와 문구
        var tracker = CulpritTracker()
        var config = CulpritAppsConfig()
        config.enterDelaySec = 0
        tracker.update(now: t0, alerting: [.cpu], top: c, config: config)
        let shown = tracker.update(now: t0 + 2, alerting: [.cpu], top: c, config: config)
        #expect(shown == [CulpritApp(bundleId: "com.apple.Terminal", name: "터미널", kinds: [.cpu], program: "node")])
        #expect(shown[0].badgeText == "node · CPU")
        #expect(shown[0].explanation == "이 앱에서 실행한 node가 CPU를 많이 쓰고 있습니다")
    }

    @Test("같은 앱 아래 여러 프로그램 합계로 순위, 대표 프로그램은 가장 많이 쓴 이름, 순환하는 부모와 제외 앱")
    func groupedPrograms() {
        let samples = [
            p(300, 1, Self.code, cpu: 30),
            p(301, 300, "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper", cpu: 20),
            p(302, 301, "/usr/local/bin/node", cpu: 250),
            p(303, 301, "/usr/local/bin/node", cpu: 200),
            p(304, 300, "/usr/bin/python3", cpu: 100),
            p(400, 1, Self.chrome, cpu: 500),
            p(500, 501, "/tmp/loop-a", cpu: 50),           // 부모가 서로를 가리킴 → 멈추고 프로그램
            p(501, 500, "/tmp/loop-b", cpu: 0),
            p(600, 1, "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent", cpu: 10),
            p(601, 600, "/usr/bin/yes", cpu: 999),        // 에이전트가 띄운 프로그램은 빠짐
        ]
        let a = analyze(samples, excluded: ["com.leonardo204.zerodeck.agent"])
        #expect(a.groups.map(\.key) == ["com.microsoft.VSCode", "com.google.Chrome", "program:loop-a", "program:loop-b"])
        #expect(a.groups[0].cpuPercent == 600)
        #expect(a.groups[0].cpuProgram == "node")
        #expect(a.groups[1].cpuProgram == nil)
        #expect(a.totalCPUPercent == 2159)                // 제외한 것도 전체에는 들어감
        #expect(!a.processes.contains { $0.pid == 601 || $0.pid == 600 })
        // 앱 자신이 더 많이 쓰면 프로그램 이름 없음
        let mostlyApp = analyze([p(300, 1, Self.code, cpu: 300), p(302, 300, "/usr/local/bin/node", cpu: 100)])
        #expect(mostlyApp.groups.first?.cpuProgram == nil)
    }

    @Test("부모 앱 없는 프로그램이 1위면 프로그램 원인(앱 없음), 버튼은 활동 상태 보기")
    func programCulprit() throws {
        let samples = [
            p(1, 0, "/sbin/launchd"),
            p(700, 1, "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds_stores", cpu: 700, mem: 50),
            p(200, 1, Self.naby, cpu: 20, mem: 300),
        ]
        let a = analyze(samples)
        let c = CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 25, hostCPUPercent: 750)
        #expect(c[.cpu] == CulpritSource(bundleId: nil, name: "mds_stores", program: "mds_stores"))

        var tracker = CulpritTracker()
        var config = CulpritAppsConfig()
        config.enterDelaySec = 0
        tracker.update(now: t0, alerting: [.cpu, .load], top: [.cpu: c[.cpu]!, .load: c[.cpu]!], config: config)
        let shown = tracker.update(now: t0 + 2, alerting: [.cpu, .load], top: [.cpu: c[.cpu]!, .load: c[.cpu]!], config: config)
        let culprit = try #require(shown.first)
        #expect(shown.count == 1)
        #expect(culprit.isProgram && culprit.bundleId == nil && culprit.program == "mds_stores")
        #expect(culprit.badgeText == "CPU·부하")
        #expect(culprit.explanation == "앱이 아닌 프로그램 mds_stores가 CPU를 많이 써 시스템 부하를 높이고 있습니다")

        // 이용 기록에는 넣지 않고, 현재 앱 탭 맨 앞에 프로그램 버튼
        let usage = UsagePayload(apps: ["com.apple.Notes", "com.apple.mail", "com.apple.ActivityMonitor", "com.apple.Music", "com.apple.Photos"]
            .map { AppUsage(bundleId: $0, name: $0, score: 1, lastUsed: t0) })
        let placed = CulpritPlacement.apply(shown, to: usage, now: t0)
        #expect(placed.apps == usage.apps)
        #expect(placed.culprits == shown)
        let items = Personalizer.currentItems(config: DefaultConfig.make(), frontBundleId: "com.example.x", usage: placed, personalize: false)
        let frequent = Array(items.suffix(4))
        guard case .button(let b) = frequent[0] else { Issue.record("버튼이 아님"); return }
        #expect(b.title == "mds_stores")
        #expect(b.icon == .symbol("terminal"))
        #expect(b.action == .appOpen(bundleId: "com.apple.ActivityMonitor"))
        #expect(Personalizer.culprit(for: frequent[0], in: placed.culprits) == culprit)
        // 활동 상태 보기 앱 바로가기는 겹치지 않게 뺌
        #expect(frequent.dropFirst().compactMap(Personalizer.appBundleId) == ["com.apple.Notes", "com.apple.mail", "com.apple.Music"])
        #expect(frequent.dropFirst().allSatisfy { Personalizer.culprit(for: $0, in: placed.culprits) == nil })
    }

    @Test("사용자가 어쩔 수 없는 시스템 프로세스는 빼고 다음 순위")
    func ignoredSystem() {
        for name in ["kernel_task", "WindowServer", "launchd", "loginwindow", "coreaudiod"] {
            #expect(CulpritFinder.ignoredSystemPrograms.contains(name))
        }
        #expect(!CulpritFinder.ignoredSystemPrograms.contains("mds_stores"))
        #expect(!CulpritFinder.ignoredSystemPrograms.contains("node"))
        let samples = [
            p(90, 0, "/usr/sbin/WindowServer", cpu: 900),
            p(91, 1, "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow", cpu: 300),
            p(92, 1, "/usr/libexec/mds_stores", cpu: 600),
            p(200, 1, Self.naby, cpu: 20),
        ]
        let a = analyze(samples)
        #expect(a.groups.map(\.key) == ["program:mds_stores", "com.example.naby"])
        #expect(a.processes.first?.name == "WindowServer")   // 프로세스 목록에는 보임
        let c = CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 25)
        #expect(c[.cpu]?.program == "mds_stores")
        // 시스템 프로세스 몫이 커서 1위 비율이 기준에 못 미치면 원인 없음
        #expect(CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 40)[.cpu] == nil)
    }

    @Test("1위 묶음이 전체 사용량의 minSharePercent 미만이면 원인 없음(읽지 못한 프로세스 몫은 맥 전체 CPU로)")
    func minShare() {
        // 실측 상황: 앱이 아닌 프로그램(다른 사용자라 읽지 못함)이 950%, 상관없는 Naby가 20%
        let a = analyze([p(200, 1, Self.naby, cpu: 20, mem: 100), p(201, 1, Self.chrome, cpu: 5, mem: 400)])
        #expect(CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 25, hostCPUPercent: 975).isEmpty)
        #expect(CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 1, hostCPUPercent: 975)[.cpu]?.bundleId == "com.example.naby")
        // 맥 전체 값이 없으면 프로세스 합(25)으로: Naby 80%
        #expect(CulpritFinder.candidates(for: [.cpu], analysis: a, minSharePercent: 25)[.cpu]?.bundleId == "com.example.naby")
        // 메모리도 같은 기준: Chrome 400 / 500 = 80%
        #expect(CulpritFinder.candidates(for: [.memory], analysis: a, minSharePercent: 80)[.memory]?.bundleId == "com.google.Chrome")
        #expect(CulpritFinder.candidates(for: [.memory], analysis: a, minSharePercent: 81)[.memory] == nil)
        #expect(CulpritFinder.candidates(for: [.cpu], analysis: CulpritAnalysis(), minSharePercent: 25).isEmpty)
    }

    @Test("진입은 최근 2회 이상 연속 주의일 때만(진입 대기 0초여도), 끊기면 다시 셈")
    func consecutiveAlerts() {
        let src = CulpritSource(bundleId: "com.google.Chrome", name: "Chrome")
        var config = CulpritAppsConfig()
        config.enterDelaySec = 0
        var tracker = CulpritTracker()
        #expect(tracker.update(now: t0, alerting: [.cpu], top: [.cpu: src], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 2, alerting: [], top: [:], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 4, alerting: [.cpu], top: [.cpu: src], config: config).isEmpty)
        #expect(tracker.update(now: t0 + 6, alerting: [.cpu], top: [.cpu: src], config: config).count == 1)

        // 기본값(4초, 2초 주기): 0, 2초는 아직, 4초에 표시
        var t2 = CulpritTracker()
        let d = CulpritAppsConfig()
        #expect(d.enterDelaySec == 4 && d.exitDelaySec == 30 && d.minSharePercent == 25)
        #expect(t2.update(now: t0, alerting: [.cpu], top: [:], config: d).isEmpty)
        #expect(t2.update(now: t0 + 2, alerting: [.cpu], top: [.cpu: src], config: d).isEmpty)
        #expect(t2.update(now: t0 + 4, alerting: [.cpu], top: [.cpu: src], config: d).count == 1)
        // 같은 앱에서 프로그램 이름만 바뀌면 바로 고침
        let python = CulpritSource(bundleId: "com.google.Chrome", name: "Chrome", program: "python3")
        #expect(t2.update(now: t0 + 6, alerting: [.cpu], top: [.cpu: python], config: d).first?.program == "python3")
    }

    @Test("설정 이전: 예전 판에 저장된 진입 대기 15초(옛 기본값)는 4초로, 직접 바꾼 값과 새 판의 15초는 유지")
    func migration() throws {
        func decode(_ json: String) throws -> CulpritAppsConfig {
            try JSONDecoder().decode(CulpritAppsConfig.self, from: Data(json.utf8))
        }
        #expect(try decode(#"{"enabled":true,"enterDelaySec":15,"exitDelaySec":30}"#).enterDelaySec == 4)
        #expect(try decode(#"{"enterDelaySec":20}"#).enterDelaySec == 20)
        #expect(try decode(#"{"enterDelaySec":15,"revision":2}"#).enterDelaySec == 15)
        #expect(try decode(#"{}"#).enterDelaySec == 4)
        var c = CulpritAppsConfig()
        c.enterDelaySec = 15
        let data = try JSONEncoder().encode(c)
        #expect(String(decoding: data, as: UTF8.self).contains(#""revision":2"#))
        #expect(try JSONDecoder().decode(CulpritAppsConfig.self, from: data).enterDelaySec == 15)
        // 설정 파일 전체를 거쳐도 같음
        var config = DefaultConfig.make()
        config.culpritApps = try decode(#"{"enterDelaySec":15}"#)
        #expect(config.culpritApps?.enterDelaySec == 4)
    }

    @Test("전송 형식: program 선택 필드, 프로그램 원인, 예전 형식, 읽지 못하는 항목은 건너뜀")
    func wireFormat() throws {
        let app = CulpritApp(bundleId: "com.apple.Terminal", name: "터미널", kinds: [.cpu], program: "node")
        let prog = CulpritApp(bundleId: nil, name: "mds_stores", kinds: [.cpu], program: "mds_stores")
        let payload = UsagePayload(apps: [], buttons: [:], culprits: [app, prog])
        let data = try JSONEncoder().encode(payload)
        #expect(try JSONDecoder().decode(UsagePayload.self, from: data) == payload)
        let progJSON = String(decoding: try JSONEncoder().encode(prog), as: UTF8.self)
        #expect(!progJSON.contains("bundleId"))
        let mixed = #"{"apps":[],"buttons":{},"culprits":[{"name":"X","kinds":["cpu"]},{"bundleId":"a","name":"A","kinds":["memory"]},{"program":"yes","kinds":["cpu"]}]}"#
        let m = try JSONDecoder().decode(UsagePayload.self, from: Data(mixed.utf8))
        #expect(m.culprits == [CulpritApp(bundleId: "a", name: "A", kinds: [.memory]),
                               CulpritApp(bundleId: nil, name: "yes", kinds: [.cpu], program: "yes")])
        #expect(m.culprits?[0].program == nil && m.culprits?[0].badgeText == "메모리")
    }

    @Test("문구: 조사(이/가), 존댓말 서술형, 엠대시 없음")
    func texts() {
        #expect(CulpritApp.subjectParticle("node") == "가")
        #expect(CulpritApp.subjectParticle("python") == "이")
        #expect(CulpritApp.subjectParticle("python3.12") == "가")
        #expect(CulpritApp.subjectParticle("java") == "가")
        #expect(CulpritApp.subjectParticle("cc") == "가")
        #expect(CulpritApp.subjectParticle("kernel") == "이")
        #expect(CulpritApp.subjectParticle("노드") == "가")
        #expect(CulpritApp.subjectParticle("터미널") == "이")
        #expect(CulpritApp(bundleId: "a", name: "A", kinds: [.memory], program: "java").explanation
                == "이 앱에서 실행한 java가 메모리를 많이 쓰고 있습니다")
        #expect(CulpritApp(bundleId: nil, name: "python", kinds: [.cpu, .memory], program: "python").explanation
                == "앱이 아닌 프로그램 python이 CPU와 메모리를 많이 쓰고 있습니다")
        for kinds in [[StatusItemKind.cpu], [.load], [.memory], [.cpu, .load, .memory]] {
            for c in [CulpritApp(bundleId: "a", name: "A", kinds: kinds, program: "node"),
                      CulpritApp(bundleId: nil, name: "node", kinds: kinds, program: "node")] {
                #expect(c.explanation.hasSuffix("습니다"))
                #expect(!c.explanation.contains("\u{2014}"))
                #expect(!c.badgeText.contains("\u{2014}"))
            }
        }
    }
}
