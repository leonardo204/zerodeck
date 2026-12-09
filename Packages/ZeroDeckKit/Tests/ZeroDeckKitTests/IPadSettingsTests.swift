#if os(macOS)
import Foundation
import Network
import Testing
@testable import ZeroDeckKit

// MARK: 예전 버전 모델(1.0.12~1.0.15 아이패드와 맥 에이전트가 쓰던 디코딩 방식 그대로)

/// 1.0.14 아이패드의 DeckConfig: ipadSettings 키를 모릅니다. 디코딩, 인코딩 모두 이 키를 다루지 않습니다.
private struct LegacyDeckConfig: Codable, Equatable {
    var schemaVersion: Int
    var version: Int
    var profiles: [Profile]
    var defaultProfileId: UUID
    var autoSwitch: Bool
    var pinned: [DeckButton]
    var statusDisplay: StatusDisplayConfig?
    var culpritApps: CulpritAppsConfig?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, version, profiles, defaultProfileId, autoSwitch, pinned, statusDisplay, culpritApps
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        version = try c.decode(Int.self, forKey: .version)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        defaultProfileId = try c.decode(UUID.self, forKey: .defaultProfileId)
        autoSwitch = try c.decodeIfPresent(Bool.self, forKey: .autoSwitch) ?? true
        pinned = try c.decodeIfPresent([DeckButton].self, forKey: .pinned) ?? []
        statusDisplay = try c.decodeIfPresent(StatusDisplayConfig.self, forKey: .statusDisplay)
        culpritApps = try? c.decodeIfPresent(CulpritAppsConfig.self, forKey: .culpritApps)
    }
}

private struct LegacyConfigSavePayload: Codable {
    var baseVersion: Int
    var config: LegacyDeckConfig
}

/// 1.0.15 이하 아이패드가 받는 auth.ok
private struct LegacyAuthOkPayload: Codable {
    var configVersion: Int
    var frontApp: FrontApp?
    var muted: Bool?
    var volume: Int?
}

/// 1.0.15 이하 맥 에이전트가 받는 auth, pair.request
private struct LegacyAuthPayload: Codable {
    var deviceId: String
    var token: String
}

private struct LegacyPairRequestPayload: Codable {
    var deviceId: String
    var deviceName: String
    var clientNonce: String
    var proof: String
}

@Suite("아이패드 화면 설정 공유(1.0.16)")
struct IPadSettingsTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-ipad-settings-\(UUID().uuidString)", isDirectory: true)
    }

    func o(_ v: JSONValue) -> [String: JSONValue] { v.objectValue ?? [:] }

    static let sampleShared = IPadSettings(theme: "teal", buttonLook: "refined", buttonSide: 100, tapSound: true,
                                           showPinnedBar: false, keepAwake: false, nowPlayingVisibility: "hidden",
                                           statAlerts: false, statThresholds: {
                                               var t = StatThresholds()
                                               t.cpuPercent = 70
                                               return t
                                           }(), personalize: false, sidebarExpanded: true)

    /// 아이패드 설정 화면에서 기본값과 다르게 바꿔 둔 기기 값
    static var customLocal: IPadSettingsValues {
        var v = IPadSettingsValues()
        v.theme = "violet"
        v.buttonSide = 140
        v.tapSound = true
        v.sidebarExpanded = true
        v.statThresholds.batteryPercent = 30
        return v
    }

    // MARK: 예전 모델 디코딩

    @Test("예전 아이패드(1.0.12~1.0.15)는 새 설정 키가 있는 config, auth.ok를 그대로 읽음")
    func legacyIPadDecodesNewConfig() throws {
        var config = DefaultConfig.make()
        config.ipadSettings = Self.sampleShared
        config.statusDisplay = StatusDisplayConfig(revision: 3, size: .small)
        config.culpritApps = CulpritAppsConfig()
        let data = try JSONEncoder().encode(config)
        #expect(String(decoding: data, as: UTF8.self).contains("\"ipadSettings\""))

        let legacy = try JSONDecoder().decode(LegacyDeckConfig.self, from: data)
        #expect(legacy.profiles == config.profiles)
        #expect(legacy.version == config.version)
        #expect(legacy.statusDisplay == config.statusDisplay)

        // 서버 응답 봉투(config.full)째로도 읽힘
        let envelope = Envelope(type: .configFull, payload: config)
        let envData = try JSONEncoder().encode(envelope)
        #expect(try MessageCoder.decode(LegacyDeckConfig.self, from: envData).payload.profiles == config.profiles)

        // 새 auth.ok(features)도 예전 모델로 읽힘
        let ok = AuthOkPayload(configVersion: 4, frontApp: nil, muted: true, volume: 30, features: [IPadSettingsSync.feature])
        let legacyOk = try JSONDecoder().decode(LegacyAuthOkPayload.self, from: JSONEncoder().encode(ok))
        #expect(legacyOk.configVersion == 4 && legacyOk.volume == 30)
    }

    @Test("예전 맥 에이전트(1.0.15 이하)는 새 아이패드의 auth, pair.request(appVersion)를 그대로 읽음")
    func legacyAgentDecodesNewPayloads() throws {
        let auth = AuthPayload(deviceId: "ipad", token: "t", appVersion: "1.0.16")
        let a = try JSONDecoder().decode(LegacyAuthPayload.self, from: JSONEncoder().encode(auth))
        #expect(a.deviceId == "ipad" && a.token == "t")
        let pair = PairRequestPayload(deviceId: "ipad", deviceName: "아이패드", clientNonce: "n", proof: "p", appVersion: "1.0.16")
        let p = try JSONDecoder().decode(LegacyPairRequestPayload.self, from: JSONEncoder().encode(pair))
        #expect(p.proof == "p")
        // 예전 맥 에이전트가 보낸 auth.ok에는 features가 없음 → 새 아이패드는 공유 설정을 쓰지 않음
        let oldOk = try JSONDecoder().decode(AuthOkPayload.self, from: JSONEncoder().encode(LegacyAuthOkPayload(configVersion: 2)))
        #expect(oldOk.features == nil)
        #expect(!oldOk.supports(IPadSettingsSync.feature))
    }

    @Test("새 모델: 예전 설정 파일(키 없음)은 nil, 일부만 있거나 잘못된 값이 있어도 나머지는 읽음")
    func newModelDecoding() throws {
        let plain = try JSONEncoder().encode(DefaultConfig.make())
        #expect(try JSONDecoder().decode(DeckConfig.self, from: plain).ipadSettings == nil)

        var obj = try #require(try JSONSerialization.jsonObject(with: plain) as? [String: Any])
        obj["ipadSettings"] = ["theme": "light", "buttonSide": "큰 값", "tapSound": true,
                               "statThresholds": ["cpuPercent": 75], "futureField": 1]
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: obj))
        let s = try #require(decoded.ipadSettings)
        #expect(s.theme == "light")
        #expect(s.buttonSide == nil)
        #expect(s.tapSound == true)
        #expect(s.statThresholds?.cpuPercent == 75)
        #expect(s.statThresholds?.memoryPercent == StatThresholds().memoryPercent)
        #expect(s.storedKeys == [.theme, .tapSound, .statThresholds])

        // 공유 설정 전체가 잘못된 형식이어도 설정 파일은 읽힘
        obj["ipadSettings"] = "잘못된 값"
        let broken = try JSONDecoder().decode(DeckConfig.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(broken.ipadSettings == nil)
        #expect(broken.profiles.count == DefaultConfig.make().profiles.count)
    }

    // MARK: 예전 아이패드 저장 시 병합

    @Test("예전 아이패드가 설정을 다시 저장해도 공유 설정(아이패드 화면, 원인 앱, 맥 상태 표시줄)은 유지")
    func legacyIPadSaveKeepsSharedSettings() throws {
        let store = ConfigStore(directory: tempDir())
        var config = try store.loadOrCreate()
        config.ipadSettings = Self.sampleShared
        var culprit = CulpritAppsConfig()
        culprit.cpuPercent = 60
        config.culpritApps = culprit
        config.statusDisplay = StatusDisplayConfig(revision: 5, size: .small)
        let v1 = try store.save(config, baseVersion: config.version, source: "Claude Code")

        // 예전 아이패드: 받은 설정을 자기 모델로 읽고, 고정 버튼을 바꿔 다시 보냄(새 키는 빠짐)
        let received = try JSONDecoder().decode(LegacyDeckConfig.self, from: JSONEncoder().encode(try store.loadOrCreate()))
        var edited = received
        edited.pinned = []
        edited.statusDisplay = nil
        edited.culpritApps = nil
        let body = try JSONEncoder().encode(LegacyConfigSavePayload(baseVersion: v1, config: edited))
        #expect(!String(decoding: body, as: UTF8.self).contains("ipadSettings"))

        // 맥 에이전트가 받는 방식 그대로: 새 모델로 읽고 아이패드 저장(keepAgentManaged)
        let payload = try JSONDecoder().decode(ConfigSavePayload.self, from: body)
        #expect(payload.config.ipadSettings == nil)
        let v2 = try store.save(payload.config, baseVersion: payload.baseVersion, source: "아이패드", keepAgentManaged: true)
        let stored = try store.loadOrCreate()
        #expect(v2 == v1 + 1)
        #expect(stored.pinned.isEmpty)
        #expect(stored.ipadSettings == Self.sampleShared)
        #expect(stored.culpritApps == culprit)
        #expect(stored.statusDisplay?.revision == 5)

        // 다시 읽어도(새 저장소) 유지
        #expect(try ConfigStore(directory: store.directory).loadOrCreate().ipadSettings == Self.sampleShared)

        // 새 아이패드가 바꾼 값은 그대로 저장
        var fromNew = stored
        fromNew.ipadSettings?.theme = "light"
        _ = try store.save(fromNew, baseVersion: v2, source: "아이패드", keepAgentManaged: true)
        #expect(try store.loadOrCreate().ipadSettings?.theme == "light")
    }

    // MARK: 공유 설정 없음 → 기기 값

    @Test("공유 설정이 없거나 예전 맥 에이전트면 아이패드 기기 값을 씀")
    func localFallback() {
        let local = Self.customLocal
        #expect(IPadSettingsSync.effective(shared: nil, local: local, agentSupportsShared: true) == local)
        #expect(IPadSettingsSync.effective(shared: Self.sampleShared, local: local, agentSupportsShared: false) == local)
        #expect(IPadSettingsSync.effective(shared: IPadSettings(), local: local, agentSupportsShared: true) == local)
        // 기기 값이 처음 값이면 지금 기본값과 같음
        #expect(IPadSettingsSync.effective(shared: nil, local: .defaults, agentSupportsShared: true) == .defaults)

        // 일부 항목만 있으면 그 항목만 맥 값
        let partial = IPadSettings(theme: "midnight", buttonSide: 95)
        let mixed = IPadSettingsSync.effective(shared: partial, local: local, agentSupportsShared: true)
        #expect(mixed.theme == "midnight" && mixed.buttonSide == 95)
        #expect(mixed.tapSound == local.tapSound && mixed.statThresholds == local.statThresholds)

        // 모르는 값(뒤 버전의 테마 등)과 범위 밖 크기는 기기 값을 쓰거나 범위에 맞춤
        let odd = IPadSettings(theme: "rainbow", buttonSide: 500, nowPlayingVisibility: "sometimes")
        let fixed = IPadSettingsSync.effective(shared: odd, local: local, agentSupportsShared: true)
        #expect(fixed.theme == local.theme)
        #expect(fixed.buttonSide == 160)
        #expect(fixed.nowPlayingVisibility == local.nowPlayingVisibility)

        // 아직 맥에 올리지 못한 항목은 덮어쓰지 않음
        let kept = Self.sampleShared.applied(to: local, except: [.theme])
        #expect(kept.theme == local.theme && kept.buttonLook == "refined")
    }

    // MARK: 첫 연결 이전

    @Test("첫 연결 이전: 맥이 비어 있으면 아이패드 값을 올리고, 이미 있으면 맥 값을 따름")
    func firstConnectMigration() throws {
        let local = Self.customLocal
        let localStatus = (size: StatusDisplaySize.small,
                           items: StatusItemEntry.normalized([.init(item: .cpu, on: true), .init(item: .memory, on: false)]))

        // 1) 맥이 비어 있음 → 아이패드 값 전체와 맥 상태 표시줄을 올림
        let empty = DefaultConfig.make()
        let up = try #require(IPadSettingsSync.upload(base: empty, local: local, changedKeys: [], status: nil,
                                                      localStatus: localStatus, migration: true))
        #expect(up.ipadSettings == IPadSettings(local))
        #expect(up.ipadSettings?.storedKeys.count == IPadSettingKey.allCases.count)
        #expect(up.statusDisplay?.revision == 1)
        #expect(up.statusDisplay?.size == .small)
        #expect(up.statusDisplay?.items == localStatus.items)
        #expect(up.profiles == empty.profiles)

        // 맥에 저장한 뒤 다른 아이패드(기본값)가 처음 연결 → 올릴 것 없음, 맥 값을 따름
        let store = ConfigStore(directory: tempDir())
        let base = try store.loadOrCreate()
        var toSave = up
        toSave.version = base.version
        _ = try store.save(toSave, baseVersion: base.version, source: "아이패드", keepAgentManaged: true)
        let onMac = try store.loadOrCreate()
        #expect(IPadSettingsSync.upload(base: onMac, local: .defaults, changedKeys: [], status: nil,
                                        localStatus: (.large, StatusItemKind.defaultEntries), migration: true) == nil)
        #expect(IPadSettingsSync.effective(shared: onMac.ipadSettings, local: .defaults, agentSupportsShared: true) == local)

        // 2) Claude Code가 일부만 먼저 정해 둠 → 빈 항목만 아이패드 값으로 채우고 정해 둔 값은 유지
        var partialBase = DefaultConfig.make()
        partialBase.ipadSettings = IPadSettings(theme: "teal")
        partialBase.statusDisplay = StatusDisplayConfig(revision: 2)
        let filled = try #require(IPadSettingsSync.upload(base: partialBase, local: local, changedKeys: [], status: nil,
                                                          localStatus: localStatus, migration: true))
        #expect(filled.ipadSettings?.theme == "teal")
        #expect(filled.ipadSettings?.buttonSide == 140)
        #expect(filled.ipadSettings?.storedKeys.count == IPadSettingKey.allCases.count)
        #expect(filled.statusDisplay == partialBase.statusDisplay)

        // 3) 이전 뒤 설정 화면에서 한 항목을 바꿈 → 그 항목만 올림
        var changedLocal = IPadSettingsSync.effective(shared: onMac.ipadSettings, local: .defaults, agentSupportsShared: true)
        changedLocal.sidebarExpanded = false
        let changed = try #require(IPadSettingsSync.upload(base: onMac, local: changedLocal, changedKeys: [.sidebarExpanded],
                                                           status: nil, localStatus: localStatus, migration: false))
        #expect(changed.ipadSettings?.sidebarExpanded == false)
        #expect(changed.ipadSettings?.theme == "violet")
        #expect(changed.statusDisplay == onMac.statusDisplay)

        // 4) 맥 상태 표시줄을 바꾸면 revision을 올려 다른 아이패드에도 적용
        let status = try #require(IPadSettingsSync.upload(base: onMac, local: changedLocal, changedKeys: [],
                                                          status: (.large, StatusItemKind.defaultEntries),
                                                          localStatus: localStatus, migration: false))
        #expect(status.statusDisplay?.revision == 2)
        #expect(status.statusDisplay?.size == .large)
        #expect(Self.customLocal.differingKeys(from: .defaults) == [.theme, .buttonSide, .tapSound, .sidebarExpanded, .statThresholds])
    }

    @Test("앱 버전으로 공유 설정 수신 여부 판단")
    func appVersionGate() {
        #expect(IPadSettingsSync.appReceivesShared("1.0.16"))
        #expect(IPadSettingsSync.appReceivesShared("1.1"))
        #expect(!IPadSettingsSync.appReceivesShared("1.0.15"))
        #expect(!IPadSettingsSync.appReceivesShared("1.0.9"))
        #expect(!IPadSettingsSync.appReceivesShared(nil))
    }

    // MARK: MCP

    final class VersionRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var versions: [Int] = []
        func record(_ v: Int) { lock.withLock { versions.append(v) } }
        var all: [Int] { lock.withLock { versions } }
    }

    @Test("MCP get, set, reset, describe 정상 동작과 변경 알림")
    func mcpNormal() async throws {
        let store = ConfigStore(directory: tempDir())
        store.historyLimit = 10
        let recorder = VersionRecorder()
        let service = DeckToolService(configStore: store, onConfigSaved: { recorder.record($0) })

        let initial = o(try service.manageIPadSettings(args: [:]))
        #expect(initial["ok"]?.boolValue == true)
        #expect(initial["unsetKeys"]?.arrayValue?.count == IPadSettingKey.allCases.count)
        let s0 = o(initial["settings"] ?? .null)
        #expect(s0["theme"]?.stringValue == "dark")
        #expect(s0["buttonSide"]?.doubleValue == 120)
        #expect(s0["sidebarExpanded"]?.boolValue == false)
        #expect(o(s0["statThresholds"] ?? .null)["cpuPercent"]?.doubleValue == 85)
        #expect(initial["warnings"] == nil)
        #expect(recorder.all.isEmpty)

        let set = o(try service.manageIPadSettings(args: [
            "operation": .string("set"),
            "theme": .string("청록"),
            "buttonSide": .int(110),
            "sidebarExpanded": .bool(true),
            "statThresholds": .object(["cpuPercent": .int(80), "loadPerCore": .double(1.5)]),
            "settings": .object(["buttonLook": .string("FILLED"), "tapSound": .string("켬")])
        ]))
        #expect(Set(set["changed"]?.arrayValue?.compactMap(\.stringValue) ?? [])
                == ["theme", "buttonSide", "sidebarExpanded", "statThresholds", "buttonLook", "tapSound"])
        let saved = try #require(try store.loadOrCreate().ipadSettings)
        #expect(saved.theme == "teal")
        #expect(saved.buttonLook == "filled")
        #expect(saved.buttonSide == 110)
        #expect(saved.tapSound == true)
        #expect(saved.sidebarExpanded == true)
        #expect(saved.statThresholds?.cpuPercent == 80)
        #expect(saved.statThresholds?.loadPerCore == 1.5)
        #expect(saved.statThresholds?.memoryPercent == 88)
        #expect(saved.keepAwake == nil)
        #expect(recorder.all.count == 1)
        #expect(store.history().first?.source == "Claude Code")

        // 경고 기준 일부만 다시 바꾸면 나머지는 유지
        _ = try service.manageIPadSettings(args: ["operation": .string("set"), "statThresholds": .object(["uptimeDays": .int(30)])])
        #expect(try store.loadOrCreate().ipadSettings?.statThresholds?.cpuPercent == 80)
        #expect(try store.loadOrCreate().ipadSettings?.statThresholds?.uptimeDays == 30)

        // 항목 하나 되돌리기: 기본값을 명시해서 저장(모든 아이패드가 같은 값)
        let reset1 = o(try service.manageIPadSettings(args: ["operation": .string("reset"), "key": .string("sidebarExpanded")]))
        #expect(reset1["reset"]?.arrayValue?.compactMap(\.stringValue) == ["sidebarExpanded"])
        #expect(try store.loadOrCreate().ipadSettings?.sidebarExpanded == false)
        #expect(try store.loadOrCreate().ipadSettings?.theme == "teal")

        // 전체 되돌리기
        _ = try service.manageIPadSettings(args: ["operation": .string("reset")])
        let all = try #require(try store.loadOrCreate().ipadSettings)
        #expect(all == IPadSettings(.defaults))
        #expect(recorder.all.count == 4)

        let after = o(try service.manageIPadSettings(args: ["operation": .string("get")]))
        #expect(after["unsetKeys"]?.arrayValue?.isEmpty == true)

        let describe = o(try service.manageIPadSettings(args: ["operation": .string("describe")]))
        let items = describe["items"]?.arrayValue?.map { o($0) } ?? []
        #expect(items.count == IPadSettingKey.allCases.count)
        let theme = try #require(items.first { $0["key"]?.stringValue == "theme" })
        #expect(theme["default"]?.stringValue == "dark")
        #expect(theme["allowed"]?.arrayValue?.count == IPadSettingsCatalog.themes.count)
        let side = try #require(items.first { $0["key"]?.stringValue == "buttonSide" })
        #expect(side["min"]?.doubleValue == 90 && side["max"]?.doubleValue == 160)
        let thresholds = try #require(items.first { $0["key"]?.stringValue == "statThresholds" })
        #expect(thresholds["fields"]?.arrayValue?.count == 6)

        // MCP 서버 경로(도구 목록, 호출)
        let handler = MCPServerHandler(service: service)
        #expect(MCPToolCatalog.definitions.contains { $0.objectValue?["name"]?.stringValue == "zerodeck_manage_ipad_settings" })
        let response = await handler.callTool(name: "zerodeck_manage_ipad_settings",
                                              arguments: ["operation": .string("set"), "keepAwake": .bool(false)])
        #expect(response.objectValue?["isError"]?.boolValue == false)
        #expect(try store.loadOrCreate().ipadSettings?.keepAwake == false)
        let help = o(MCPHelp.render(topic: "아이패드 설정"))
        #expect(help["tools"]?.arrayValue?.contains { o($0)["tool"]?.stringValue == "zerodeck_manage_ipad_settings" } == true)
    }

    @Test("MCP 오류: 잘못된 값, 범위 밖, 모르는 항목, 빈 변경, 모르는 작업(설정은 바뀌지 않음)")
    func mcpErrors() throws {
        let store = ConfigStore(directory: tempDir())
        let service = DeckToolService(configStore: store)
        func message(_ args: [String: JSONValue]) -> String {
            do {
                _ = try service.manageIPadSettings(args: args)
                return ""
            } catch {
                return error.localizedDescription
            }
        }
        let set = JSONValue.string("set")
        #expect(message(["operation": set, "theme": .string("무지개")]).contains("테마(theme)에 쓸 수 없는 값입니다"))
        #expect(message(["operation": set, "theme": .string("무지개")]).contains("teal(청록)"))
        #expect(message(["operation": set, "buttonSide": .int(200)]).contains("90~160 사이여야 합니다"))
        #expect(message(["operation": set, "buttonSide": .string("크게")]).contains("숫자여야 합니다"))
        #expect(message(["operation": set, "tapSound": .string("아마도")]).contains("true 또는 false여야 합니다"))
        #expect(message(["operation": set, "nowPlayingVisibility": .string("sometimes")]).contains("always"))
        #expect(message(["operation": set, "statThresholds": .object(["cpuPercent": .int(99)])]).contains("50~95 사이여야 합니다"))
        #expect(message(["operation": set, "statThresholds": .object(["gpu": .int(50)])]).contains("알 수 없는 경고 기준 항목입니다: gpu"))
        #expect(message(["operation": set, "statThresholds": .int(3)]).contains("객체여야 합니다"))
        #expect(message(["operation": set, "fontSize": .int(3)]).contains("알 수 없는 아이패드 설정 항목입니다: fontSize"))
        #expect(message(["operation": set]).contains("바꿀 값이 없습니다"))
        #expect(message(["operation": .string("reset"), "keys": .array([.string("color")])]).contains("알 수 없는 아이패드 설정 항목입니다: color"))
        #expect(message(["operation": .string("delete")]).contains("get, set, reset, describe"))
        // 한 항목이라도 틀리면 아무것도 저장하지 않음
        #expect(!message(["operation": set, "theme": .string("teal"), "buttonSide": .int(10)]).isEmpty)
        #expect(try store.loadOrCreate().ipadSettings == nil)
        #expect(try store.loadOrCreate().version == 1)
    }

    @Test("MCP: 1.0.15 이하 아이패드가 연결돼 있으면 경고")
    func mcpOldIPadWarning() throws {
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.devices = {
            [DeviceStatus(id: "a", name: "거실 아이패드", pairedAt: Date(), connected: true, appVersion: nil),
             DeviceStatus(id: "b", name: "책상 아이패드", pairedAt: Date(), connected: true, appVersion: "1.0.16"),
             DeviceStatus(id: "c", name: "꺼진 아이패드", pairedAt: Date(), connected: false, appVersion: nil)]
        }
        let service = DeckToolService(configStore: ConfigStore(directory: tempDir()), host: hooks)
        let result = o(try service.manageIPadSettings(args: ["operation": .string("set"), "sidebarExpanded": .bool(true)]))
        let warnings = result["warnings"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(warnings.count == 1)
        #expect(warnings.first?.contains("이 아이패드 버전은 이 설정을 아직 받지 못합니다") == true)
        #expect(warnings.first?.contains("거실 아이패드") == true)
        #expect(warnings.first?.contains("책상 아이패드") == false)
        #expect(warnings.first?.contains("꺼진 아이패드") == false)

        var newOnly = AgentHostHooks(agentVersion: "test")
        newOnly.devices = { [DeviceStatus(id: "b", name: "책상", pairedAt: Date(), connected: true, appVersion: "1.0.16")] }
        let clean = DeckToolService(configStore: ConfigStore(directory: tempDir()), host: newOnly)
        #expect(o(try clean.manageIPadSettings(args: [:]))["warnings"] == nil)
    }

    // MARK: 연결: 앱 버전과 기능 알림

    @Test("새 아이패드는 앱 버전을 보내고, 맥은 기기 버전을 알고 auth.ok에 기능을 알림", .timeLimit(.minutes(1)))
    func versionAndFeatureHandshake() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        ts.server.authOkProvider = { AuthOkPayload(configVersion: 1, frontApp: nil, features: [IPadSettingsSync.feature]) }
        let code = ts.server.issuePairingCode()
        let probe = EventProbe()
        func client(_ version: String?, credentials: ClientCredentials? = nil) -> DeckClient {
            DeckClient(endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: ts.port)!),
                       deviceId: "ipad-v", deviceName: "버전 아이패드", credentials: credentials,
                       options: .init(pingInterval: 0.5, pingTimeout: 3, requestTimeout: 3), appVersion: version) { probe.record($0) }
        }
        let first = client("1.0.16")
        first.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        first.pair(code: code)
        guard case .paired(let creds)? = await probe.wait({ if case .paired = $0 { true } else { false } }) else {
            Issue.record("페어링 실패"); return
        }
        guard case .authenticated(let ok)? = await probe.wait({ if case .authenticated = $0 { true } else { false } }) else {
            Issue.record("인증 실패"); return
        }
        #expect(ok.supports(IPadSettingsSync.feature))
        #expect(ts.server.connectedDeviceAppVersions["ipad-v"] == "1.0.16")
        first.stop()
        try await Task.sleep(for: .milliseconds(300))

        // 버전을 보내지 않는 예전 앱처럼 연결하면 버전을 모름
        let legacy = client(nil, credentials: creds)
        legacy.start()
        guard case .authenticated? = await probe.wait({ if case .authenticated = $0 { true } else { false } }) else {
            Issue.record("재인증 실패"); return
        }
        #expect(ts.server.connectedDeviceIds == ["ipad-v"])
        #expect(ts.server.connectedDeviceAppVersions["ipad-v"] == nil)
        legacy.stop()
    }
}
#endif
