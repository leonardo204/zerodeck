#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("MCP 원인 앱 설정 도구")
struct MCPCulpritToolsTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-mcp-culprit-\(UUID().uuidString)", isDirectory: true)
    }

    final class VersionRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var versions: [Int] = []
        func record(_ v: Int) { lock.withLock { versions.append(v) } }
        var all: [Int] { lock.withLock { versions } }
    }

    @Test("설정 조회(기본값), 변경과 저장, 검증 오류, 기본값으로 되돌리기")
    func settings() throws {
        let store = ConfigStore(directory: tempDir())
        let recorder = VersionRecorder()
        let service = DeckToolService(configStore: store, onConfigSaved: { recorder.record($0) })

        let initial = try service.manageCulpritApps(args: ["operation": .string("get")]).objectValue ?? [:]
        #expect(initial["enabled"]?.boolValue == true)
        #expect(initial["kinds"]?.arrayValue?.compactMap(\.stringValue) == ["cpu", "load", "memory"])
        #expect(initial["cpuPercent"]?.doubleValue == StatThresholds().cpuPercent)
        #expect(initial["memoryPercent"]?.doubleValue == StatThresholds().memoryPercent)
        #expect(initial["loadPerCore"]?.doubleValue == StatThresholds().loadPerCore)
        #expect(initial["enterDelaySec"]?.doubleValue == 4)
        #expect(initial["minSharePercent"]?.doubleValue == 25)
        #expect(initial["exitDelaySec"]?.doubleValue == 30)
        #expect(recorder.all.isEmpty)

        let set = try service.manageCulpritApps(args: [
            "operation": .string("set"),
            "kinds": .array([.string("메모리"), .string("cpu")]),
            "cpuPercent": .int(70),
            "memoryPercent": .double(92.5),
            "enterDelaySec": .int(5),
            "exitDelaySec": .int(60)
        ]).objectValue ?? [:]
        #expect(set["kinds"]?.arrayValue?.compactMap(\.stringValue) == ["cpu", "memory"])
        let saved = try #require(try store.loadOrCreate().culpritApps)
        #expect(saved.kinds == [.cpu, .memory])
        #expect(saved.cpuPercent == 70)
        #expect(saved.memoryPercent == 92.5)
        #expect(saved.loadPerCore == 1.0)
        #expect(saved.enterDelaySec == 5 && saved.exitDelaySec == 60)
        #expect(recorder.all.count == 1)

        // 다시 읽어도(새 저장소) 유지
        let reopened = ConfigStore(directory: store.directory)
        #expect(try reopened.loadOrCreate().culpritApps == saved)

        _ = try service.manageCulpritApps(args: ["operation": .string("set"), "enabled": .bool(false)])
        #expect(try store.loadOrCreate().culpritApps?.enabled == false)

        #expect(throws: DeckToolError.self) {
            try service.manageCulpritApps(args: ["operation": .string("set"), "kinds": .array([.string("disk")])])
        }
        #expect(throws: DeckToolError.self) {
            try service.manageCulpritApps(args: ["operation": .string("set"), "cpuPercent": .int(150)])
        }
        #expect(throws: DeckToolError.self) {
            try service.manageCulpritApps(args: ["operation": .string("set")])
        }
        #expect(throws: DeckToolError.self) {
            try service.manageCulpritApps(args: ["operation": .string("bogus")])
        }
        #expect(try store.loadOrCreate().culpritApps?.cpuPercent == 70)

        // 원인 최소 비율
        let share = try service.manageCulpritApps(args: ["operation": .string("set"), "minSharePercent": .int(40)]).objectValue ?? [:]
        #expect(share["minSharePercent"]?.doubleValue == 40)
        #expect(try store.loadOrCreate().culpritApps?.minSharePercent == 40)
        for bad in [0, 101] {
            #expect(throws: DeckToolError.self) {
                try service.manageCulpritApps(args: ["operation": .string("set"), "minSharePercent": .int(bad)])
            }
        }

        _ = try service.manageCulpritApps(args: ["operation": .string("reset")])
        #expect(try store.loadOrCreate().culpritApps == CulpritAppsConfig())
    }

    @Test("지금 원인 앱 조회: 에이전트 상태를 그대로 돌려주고, 상태가 없으면 안내")
    func current() async throws {
        let store = ConfigStore(directory: tempDir())
        let none = DeckToolService(configStore: store)
        let empty = try none.manageCulpritApps(args: ["operation": .string("current")]).objectValue ?? [:]
        #expect(empty["available"]?.boolValue == false)

        let status = CulpritStatus(
            culprits: [CulpritApp(bundleId: "com.google.Chrome", name: "Google Chrome", kinds: [.cpu, .load])],
            alerting: [.cpu, .load],
            topApps: [AppResourceUsage(bundleId: "com.google.Chrome", name: "Google Chrome", appPath: "/Applications/Google Chrome.app",
                                       cpuPercent: 230.5, memoryBytes: 2_147_483_648, processCount: 20)],
            stats: SystemStatsPayload(cpu: 91.23, memUsed: 50, memTotal: 100, netIn: 0, netOut: 0, load1: 12, cpuCores: 8),
            sampledAt: Date())
        let service = DeckToolService(configStore: store, culpritStatusProvider: { status })
        let result = try service.manageCulpritApps(args: ["operation": .string("current")]).objectValue ?? [:]
        #expect(result["available"]?.boolValue == true)
        let culprit = try #require(result["culprits"]?.arrayValue?.first?.objectValue)
        #expect(culprit["name"]?.stringValue == "Google Chrome")
        #expect(culprit["kinds"]?.arrayValue?.compactMap(\.stringValue) == ["cpu", "load"])
        #expect(culprit["explanation"]?.stringValue == "CPU 사용이 많아 시스템 부하를 높이는 앱입니다")
        #expect(result["topApps"]?.arrayValue?.first?.objectValue?["memoryMB"]?.intValue == 2048)
        #expect(result["stats"]?.objectValue?["loadPerCore"]?.doubleValue == 1.5)

        // 프로그램 원인과 프로세스 단위 상위 목록
        let progStatus = CulpritStatus(
            culprits: [CulpritApp(bundleId: "com.apple.Terminal", name: "터미널", kinds: [.cpu], program: "node"),
                       CulpritApp(bundleId: nil, name: "mds_stores", kinds: [.memory], program: "mds_stores")],
            alerting: [.cpu, .memory],
            topApps: [AppResourceUsage(bundleId: "com.apple.Terminal", name: "터미널", appPath: nil, cpuPercent: 900,
                                       memoryBytes: 0, processCount: 3, cpuProgram: "node")],
            topProcesses: [ProcessUsage(pid: 42, name: "node", path: "/opt/homebrew/bin/node", cpuPercent: 880, memoryBytes: 1_048_576 * 3,
                                        ownerBundleId: "com.apple.Terminal", ownerName: "터미널", insideApp: false)],
            stats: nil, sampledAt: Date(),
            candidates: [.cpu: CulpritSource(bundleId: "com.apple.Terminal", name: "터미널", program: "node")],
            readCostMs: 2.5)
        let prog = try DeckToolService(configStore: store, culpritStatusProvider: { progStatus })
            .manageCulpritApps(args: ["operation": .string("current")]).objectValue ?? [:]
        let pc = prog["culprits"]?.arrayValue?.compactMap(\.objectValue) ?? []
        #expect(pc.count == 2)
        #expect(pc[0]["program"]?.stringValue == "node" && pc[0]["type"]?.stringValue == "app")
        #expect(pc[0]["badge"]?.stringValue == "node · CPU")
        #expect(pc[1]["bundleId"] == .null && pc[1]["type"]?.stringValue == "program")
        #expect(pc[1]["explanation"]?.stringValue == "앱이 아닌 프로그램 mds_stores가 메모리를 많이 쓰고 있습니다")
        let proc = try #require(prog["topProcesses"]?.arrayValue?.first?.objectValue)
        #expect(proc["name"]?.stringValue == "node" && proc["pid"]?.intValue == 42 && proc["ownerName"]?.stringValue == "터미널")
        #expect(proc["cpuPercent"]?.doubleValue == 880 && proc["memoryMB"]?.intValue == 3)
        #expect(prog["topApps"]?.arrayValue?.first?.objectValue?["cpuProgram"]?.stringValue == "node")
        #expect(prog["candidates"]?.objectValue?["cpu"]?.objectValue?["program"]?.stringValue == "node")
        #expect(prog["processReadMs"]?.doubleValue == 2.5)

        // MCP 처리기 경유: 도구 목록에 있고 호출 결과가 오류가 아님
        let handler = MCPServerHandler(service: service)
        let names = Set(MCPToolCatalog.definitions.compactMap { $0.objectValue?["name"]?.stringValue })
        #expect(names.contains("zerodeck_manage_culprit_apps"))
        let called = await handler.callTool(name: "zerodeck_manage_culprit_apps",
                                            arguments: ["operation": .string("set"), "loadPerCore": .double(1.5)])
        #expect(called.objectValue?["isError"]?.boolValue == false)
        #expect(try store.loadOrCreate().culpritApps?.loadPerCore == 1.5)
        let bad = await handler.callTool(name: "zerodeck_manage_culprit_apps",
                                         arguments: ["operation": .string("set"), "exitDelaySec": .int(-1)])
        #expect(bad.objectValue?["isError"]?.boolValue == true)
    }
}
#endif
