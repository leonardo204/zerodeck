#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("고정 버튼 크기 공유 설정과 zerodeck_manage_pinned_bar(1.0.17)")
struct PinnedBarSettingsTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-pinned-bar-\(UUID().uuidString)", isDirectory: true)
    }

    func o(_ v: JSONValue) -> [String: JSONValue] { v.objectValue ?? [:] }

    func message(_ body: () throws -> Any) -> String {
        do {
            _ = try body()
            return ""
        } catch {
            return error.localizedDescription
        }
    }

    @Test("저장, 읽기, 자동(0), 범위 밖 값은 적용할 때 범위 안으로")
    func roundTripAndClamp() throws {
        let s = IPadSettings(pinnedButtonSide: 84)
        let decoded = try JSONDecoder().decode(IPadSettings.self, from: JSONEncoder().encode(s))
        #expect(decoded.pinnedButtonSide == 84)
        #expect(decoded.storedKeys == [.pinnedButtonSide])
        #expect(decoded.applied(to: .defaults).pinnedButtonSide == 84)

        // 기본값은 자동(nil), 맥에는 0으로 저장
        #expect(IPadSettingsValues.defaults.pinnedButtonSide == nil)
        #expect(IPadSettings(.defaults).pinnedButtonSide == IPadSettingsCatalog.pinnedButtonSideAuto)
        var local = IPadSettingsValues()
        local.pinnedButtonSide = 100
        #expect(IPadSettings(pinnedButtonSide: 0).applied(to: local).pinnedButtonSide == nil)
        // 값이 없으면 기기 값 유지
        #expect(IPadSettings().applied(to: local).pinnedButtonSide == 100)
        // 손으로 고친 설정 파일의 범위 밖 값은 적용할 때 40~120으로
        #expect(IPadSettings(pinnedButtonSide: 300).applied(to: .defaults).pinnedButtonSide == 120)
        #expect(IPadSettings(pinnedButtonSide: 10).applied(to: .defaults).pinnedButtonSide == 40)
        #expect(IPadSettings(pinnedButtonSide: .nan).applied(to: local).pinnedButtonSide == 100)
        // 형식이 틀리면 그 항목만 버림
        let bad = try JSONDecoder().decode(IPadSettings.self, from: Data(#"{"pinnedButtonSide":"큰","theme":"teal"}"#.utf8))
        #expect(bad.pinnedButtonSide == nil && bad.theme == "teal")

        // 아이패드 값이 다르면 바뀐 항목으로 잡힘
        #expect(local.differingKeys(from: .defaults) == [.pinnedButtonSide])
        #expect(IPadSettingKey.pinnedButtonSide.minimumAppVersion == "1.0.17")
        #expect(IPadSettingKey.addedAfterSharedLaunch == [.pinnedButtonSide])
        #expect(IPadSettingKey.pinnedButtonSide.isSupported(byAppVersion: "1.0.17"))
        #expect(!IPadSettingKey.pinnedButtonSide.isSupported(byAppVersion: "1.0.16"))
        #expect(IPadSettingKey.theme.isSupported(byAppVersion: "1.0.16"))
        #expect(IPadSettingsCatalog.title(.pinnedButtonSide) == "고정 버튼 크기(pt)")
        #expect(IPadSettingsCatalog.pinnedButtonSizeLabel(nil) == "자동")
        #expect(IPadSettingsCatalog.pinnedButtonSizeLabel(84) == "크게(84pt)")
        #expect(IPadSettingsCatalog.pinnedButtonSizeLabel(90) == "90pt")
    }

    @Test("1.0.16 아이패드가 고정 버튼 크기를 빼고 저장해도 맥 값 유지, 새 아이패드 값은 그대로 저장")
    func mergeKeepsKey() throws {
        let store = ConfigStore(directory: tempDir())
        var config = try store.loadOrCreate()
        config.ipadSettings = IPadSettings(theme: "teal", pinnedButtonSide: 84)
        let v1 = try store.save(config, baseVersion: config.version, source: "Claude Code")

        // 1.0.16 아이패드: ipadSettings는 알지만 pinnedButtonSide는 몰라서 빼고 보냄
        var fromOld = try store.loadOrCreate()
        fromOld.ipadSettings = IPadSettings(theme: "light")
        let v2 = try store.save(fromOld, baseVersion: v1, source: "아이패드", keepAgentManaged: true)
        let stored = try #require(try store.loadOrCreate().ipadSettings)
        #expect(stored.theme == "light")
        #expect(stored.pinnedButtonSide == 84)

        // 1.0.16 아이패드가 읽는 방식(모르는 키는 무시)으로도 읽힘
        let json = try JSONEncoder().encode(try store.loadOrCreate())
        #expect(try JSONDecoder().decode(DeckConfig.self, from: json).ipadSettings?.pinnedButtonSide == 84)

        // 새 아이패드가 자동으로 바꾸면(0) 그대로 저장
        var fromNew = try store.loadOrCreate()
        fromNew.ipadSettings?.pinnedButtonSide = 0
        _ = try store.save(fromNew, baseVersion: v2, source: "아이패드", keepAgentManaged: true)
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 0)

        // 새 아이패드 업로드: 바꾼 항목만 올리고 자동은 0으로
        var local = IPadSettingsValues()
        local.pinnedButtonSide = 64
        let base = try store.loadOrCreate()
        let next = try #require(IPadSettingsSync.upload(base: base, local: local, changedKeys: [.pinnedButtonSide], status: nil,
                                                       localStatus: (size: .small, items: []), migration: false))
        #expect(next.ipadSettings?.pinnedButtonSide == 64)
        #expect(next.ipadSettings?.theme == "light")
    }

    @Test("zerodeck_manage_ipad_settings: pinnedButtonSide 숫자, 이름, auto, 범위 밖은 오류")
    func ipadSettingsTool() throws {
        let store = ConfigStore(directory: tempDir())
        let service = DeckToolService(configStore: store)
        let set = JSONValue.string("set")
        _ = try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .int(90)])
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 90)
        let named = o(try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .string("large")]))
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 84)
        #expect(o(named["settings"] ?? .null)["pinnedButtonSide"]?.doubleValue == 84)
        let auto = o(try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .string("auto")]))
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 0)
        #expect(o(auto["settings"] ?? .null)["pinnedButtonSide"]?.stringValue == "auto")

        let tooBig = message { try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .int(130)]) }
        #expect(tooBig.contains("40~120 사이 숫자여야 합니다"))
        #expect(message { try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .string("거대")]) }.contains("auto(자동)"))
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 0)

        // reset은 자동(0)
        _ = try service.manageIPadSettings(args: ["operation": set, "pinnedButtonSide": .int(50)])
        _ = try service.manageIPadSettings(args: ["operation": .string("reset"), "key": .string("pinnedButtonSide")])
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 0)

        let describe = o(try service.manageIPadSettings(args: ["operation": .string("describe")]))
        let item = try #require(describe["items"]?.arrayValue?.map { o($0) }.first { $0["key"]?.stringValue == "pinnedButtonSide" })
        #expect(item["min"]?.doubleValue == 40 && item["max"]?.doubleValue == 120)
        #expect(item["default"]?.stringValue == "auto")
        #expect(item["minimumAppVersion"]?.stringValue == "1.0.17")
    }

    @Test("zerodeck_manage_pinned_bar: status, set(size 이름과 숫자, auto, visible), 오류")
    func pinnedBarTool() async throws {
        let store = ConfigStore(directory: tempDir())
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.devices = {
            [DeviceStatus(id: "a", name: "거실", pairedAt: Date(), connected: true, appVersion: "1.0.16"),
             DeviceStatus(id: "b", name: "책상", pairedAt: Date(), connected: true, appVersion: "1.0.17"),
             DeviceStatus(id: "c", name: "꺼짐", pairedAt: Date(), connected: false, appVersion: "1.0.17")]
        }
        let recorder = Recorder()
        let service = DeckToolService(configStore: store, onConfigSaved: { recorder.add($0) }, host: hooks)
        var config = try store.loadOrCreate()
        let pinnedTitles = config.pinned.map(\.title)

        let status = o(try service.managePinnedBar(args: [:]))
        #expect(status["ok"]?.boolValue == true)
        #expect(status["visible"]?.boolValue == true)
        #expect(status["size"]?.stringValue == "auto")
        #expect(status["sizeLabel"]?.stringValue == "자동")
        #expect(status["sizeStored"]?.boolValue == false)
        #expect(status["maxPinned"]?.intValue == 8)
        #expect(status["pinnedCount"]?.intValue == pinnedTitles.count)
        #expect(status["pinned"]?.arrayValue?.compactMap(\.stringValue) == pinnedTitles)
        let devices = status["devices"]?.arrayValue?.map { o($0) } ?? []
        #expect(devices.count == 2)
        #expect(devices.first { $0["name"]?.stringValue == "거실" }?["supportsSize"]?.boolValue == false)
        #expect(devices.first { $0["name"]?.stringValue == "책상" }?["supportsSize"]?.boolValue == true)
        #expect(status["warnings"] == nil)
        #expect(recorder.count == 0)

        let large = o(try service.managePinnedBar(args: ["operation": .string("set"), "size": .string("xlarge")]))
        #expect(large["size"]?.doubleValue == 104)
        #expect(large["sizeLabel"]?.stringValue == "아주 크게(104pt)")
        #expect(large["changed"]?.arrayValue?.compactMap(\.stringValue) == ["pinnedButtonSide"])
        // 1.0.16 아이패드는 크기를 아직 적용하지 못한다는 안내
        let warnings = large["warnings"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("1.0.17부터") == true && warnings.first?.contains("거실") == true)
        #expect(warnings.first?.contains("책상") == false)
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 104)
        #expect(recorder.count == 1)

        for (name, side) in [("small", 48.0), ("medium", 64), ("large", 84), ("크게", 84)] {
            _ = try service.managePinnedBar(args: ["operation": .string("set"), "size": .string(name)])
            #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == side, "\(name)")
        }
        _ = try service.managePinnedBar(args: ["operation": .string("set"), "size": .double(72.5)])
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 72.5)
        _ = try service.managePinnedBar(args: ["operation": .string("set"), "size": .string("96")])
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 96)

        let both = o(try service.managePinnedBar(args: ["operation": .string("set"), "size": .string("auto"), "visible": .bool(false)]))
        #expect(both["size"]?.stringValue == "auto")
        #expect(both["visible"]?.boolValue == false)
        #expect(Set(both["changed"]?.arrayValue?.compactMap(\.stringValue) ?? []) == ["showPinnedBar", "pinnedButtonSide"])
        config = try store.loadOrCreate()
        #expect(config.ipadSettings?.pinnedButtonSide == 0)
        #expect(config.ipadSettings?.showPinnedBar == false)

        // 오류: 범위 밖(고쳐 넣지 않음), 모르는 이름, 빈 변경, 잘못된 표시 값, 모르는 작업. 설정은 바뀌지 않음
        let before = try store.loadOrCreate().version
        #expect(message { try service.managePinnedBar(args: ["operation": .string("set"), "size": .int(200)]) }.contains("40~120"))
        #expect(message { try service.managePinnedBar(args: ["operation": .string("set"), "size": .int(39)]) }.contains("40~120"))
        #expect(message { try service.managePinnedBar(args: ["operation": .string("set"), "size": .string("huge")]) }.contains("xlarge"))
        #expect(message { try service.managePinnedBar(args: ["operation": .string("set")]) }.contains("바꿀 값이 없습니다"))
        #expect(!message { try service.managePinnedBar(args: ["operation": .string("set"), "size": .string("small"), "visible": .string("아마")]) }.isEmpty)
        #expect(message { try service.managePinnedBar(args: ["operation": .string("delete")]) }.contains("status, set"))
        #expect(try store.loadOrCreate().version == before)
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 0)

        // MCP 서버 경로와 안내
        let handler = MCPServerHandler(service: service)
        #expect(MCPToolCatalog.definitions.contains { $0.objectValue?["name"]?.stringValue == "zerodeck_manage_pinned_bar" })
        let response = await handler.callTool(name: "zerodeck_manage_pinned_bar",
                                              arguments: ["operation": .string("set"), "size": .string("large"), "visible": .bool(true)])
        #expect(response.objectValue?["isError"]?.boolValue == false)
        #expect(try store.loadOrCreate().ipadSettings?.pinnedButtonSide == 84)
        #expect(try store.loadOrCreate().ipadSettings?.showPinnedBar == true)
        let help = o(MCPHelp.render(topic: "고정 버튼"))
        let entry = help["tools"]?.arrayValue?.map { o($0) }.first { $0["tool"]?.stringValue == "zerodeck_manage_pinned_bar" }
        #expect(entry?["examples"]?.arrayValue?.compactMap(\.stringValue).contains("고정 버튼 크게 해 줘") == true)
    }

    final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var versions: [Int] = []
        func add(_ v: Int) { lock.withLock { versions.append(v) } }
        var count: Int { lock.withLock { versions.count } }
    }
}
#endif
