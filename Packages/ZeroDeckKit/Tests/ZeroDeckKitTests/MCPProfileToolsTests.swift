#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("Claude Code MCP 프로필, 앱별 묶음, 폴더, 이동 도구")
struct MCPProfileToolsTests {
    func makeService() -> (ConfigStore, DeckToolService) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-mcp-prof-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: dir)
        return (store, DeckToolService(configStore: store,
                                       appsProvider: { [AppInfo(name: "Naby", bundleId: "dev.naby.app")] }))
    }

    func titles(_ items: [DeckItem]) -> [String] {
        items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
    }

    @Test("프로필 추가, 이름 변경, 앱 연결 충돌, 기본 프로필 삭제 거절")
    func profileOperations() throws {
        let (store, service) = makeService()
        let added = try service.manageProfile(args: [
            "operation": .string("add"),
            "name": .string("작업"),
            "bundleIds": .array([.string("com.example.work")])
        ])
        #expect(added.objectValue?["profile"]?.objectValue?["name"]?.stringValue == "작업")
        var config = try store.loadOrCreate()
        let profile = try #require(config.profiles.first { $0.name == "작업" })
        #expect(profile.bundleIds == ["com.example.work"])
        #expect(profile.pages.count == 1 && profile.pages[0].name == "버튼")

        _ = try service.manageProfile(args: ["operation": .string("rename"), "profileNameOrId": .string("작업"), "name": .string("업무")])
        config = try store.loadOrCreate()
        #expect(config.profiles.contains { $0.name == "업무" && $0.id == profile.id })

        // 이미 개발 프로필에 연결된 VS Code는 거절하고, 오류에 그 프로필 이름이 나옵니다.
        do {
            _ = try service.manageProfile(args: [
                "operation": .string("add_apps"),
                "profileNameOrId": .string("업무"),
                "bundleIds": .array([.string("com.microsoft.VSCode")])
            ])
            Issue.record("충돌한 앱 연결이 거절되지 않았습니다.")
        } catch let error as DeckToolError {
            #expect(error.message.contains("개발"))
        }

        // 연결 앱 bundleId로도 프로필을 찾습니다.
        _ = try service.manageProfile(args: [
            "operation": .string("set_apps"),
            "profileNameOrId": .string("com.example.work"),
            "bundleIds": .array([.string("com.example.a"), .string("com.example.b")])
        ])
        config = try store.loadOrCreate()
        #expect(config.profiles.first { $0.id == profile.id }?.bundleIds == ["com.example.a", "com.example.b"])

        #expect(throws: DeckToolError.self) {
            _ = try service.manageProfile(args: ["operation": .string("delete"), "profileNameOrId": .string(config.defaultProfileId.uuidString)])
        }
        #expect(throws: DeckToolError.self) {
            _ = try service.manageProfile(args: ["operation": .string("set_apps"), "profileNameOrId": .string("기본"),
                                                 "bundleIds": .array([.string("com.example.c")])])
        }

        _ = try service.manageProfile(args: ["operation": .string("set_auto_switch"), "enabled": .bool(false)])
        _ = try service.manageProfile(args: ["operation": .string("delete"), "profileNameOrId": .string("업무")])
        config = try store.loadOrCreate()
        #expect(config.autoSwitch == false)
        #expect(!config.profiles.contains { $0.id == profile.id })

        let listed = try service.manageProfile(args: ["operation": .string("list")])
        #expect(listed.objectValue?["autoSwitch"]?.boolValue == false)
    }

    @Test("이름으로 지정한 프로필에 버튼 추가와 조회")
    func addButtonToNamedProfile() throws {
        let (store, service) = makeService()
        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("작업")])
        _ = try service.addButton(args: [
            "profileNameOrId": .string("작업"),
            "title": .string("저장"),
            "action": .object(["type": .string("hotkey"), "key": .string("s"), "modifiers": .array([.string("cmd")])])
        ])
        let config = try store.loadOrCreate()
        let page = try #require(config.profiles.first { $0.name == "작업" }?.pages.first)
        #expect(titles(page.items) == ["저장"])
        #expect(!(config.defaultProfile?.pages.contains { titles($0.items).contains("저장") } ?? true))

        let listed = try service.listButtons(pageNameOrId: nil, profileNameOrId: "작업")
        #expect(listed.objectValue?["profileName"]?.stringValue == "작업")

        let deleted = try service.deleteButton(args: ["buttonIdOrTitle": .string("저장"), "profileNameOrId": .string("작업")])
        #expect(deleted.objectValue?["deletedTitle"]?.stringValue == "저장")
    }

    @Test("앱별 기본 묶음 가져오기는 새 프로필을 만들고 첫 페이지에 버튼을 넣습니다")
    func importAppPreset() throws {
        let (store, service) = makeService()
        let preset = try #require(AppButtonCatalog.buttons(for: "dev.naby.app"))
        let result = try service.importAppPreset(args: ["bundleId": .string("dev.naby.app")])
        #expect(result.objectValue?["createdProfile"]?.boolValue == true)

        var config = try store.loadOrCreate()
        let profile = try #require(config.profiles.first { $0.bundleIds.contains("dev.naby.app") })
        #expect(profile.name == "Naby")
        let items = try #require(profile.pages.first?.items)
        #expect(titles(items) == titles(preset))
        // 새 UUID로 복사합니다.
        #expect(Set(items.map(\.id)).isDisjoint(with: Set(preset.map(\.id))))

        // 다시 가져오면 같은 프로필을 쓰고, replace이면 개수가 그대로입니다.
        _ = try service.importAppPreset(args: ["bundleId": .string("dev.naby.app"), "replace": .bool(true)])
        config = try store.loadOrCreate()
        #expect(config.profiles.filter { $0.bundleIds.contains("dev.naby.app") }.count == 1)
        #expect(config.profiles.first { $0.id == profile.id }?.pages.first?.items.count == preset.count)

        #expect(throws: DeckToolError.self) {
            _ = try service.importAppPreset(args: ["bundleId": .string("com.example.none")])
        }
        let presets = try service.listAppPresets(bundleId: nil)
        #expect(presets.objectValue?["presets"]?.arrayValue?.contains { $0.objectValue?["bundleId"]?.stringValue == "dev.naby.app" } == true)
    }

    @Test("버튼 순서 변경과 다른 페이지로 이동")
    func moveButton() throws {
        let (store, service) = makeService()
        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("작업")])
        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("이동")])
        for title in ["가", "나", "다"] {
            _ = try service.addButton(args: [
                "profileNameOrId": .string("작업"), "title": .string(title),
                "action": .object(["type": .string("media"), "command": .string("next")])
            ])
        }
        _ = try service.moveButton(args: ["buttonIdOrTitle": .string("다"), "profileNameOrId": .string("작업"), "toSlot": .int(0)])
        var config = try store.loadOrCreate()
        #expect(titles(config.profiles.first { $0.name == "작업" }!.pages[0].items) == ["다", "가", "나"])

        let moved = try service.moveButton(args: [
            "buttonIdOrTitle": .string("가"), "profileNameOrId": .string("작업"),
            "toProfileNameOrId": .string("이동"), "toPageNameOrId": .string("버튼")
        ])
        #expect(moved.objectValue?["slot"]?.intValue == 0)
        config = try store.loadOrCreate()
        #expect(titles(config.profiles.first { $0.name == "작업" }!.pages[0].items) == ["다", "나"])
        #expect(titles(config.profiles.first { $0.name == "이동" }!.pages[0].items) == ["가"])

        // 같은 위치에서 toSlot 없이 옮기면 거절합니다.
        #expect(throws: DeckToolError.self) {
            _ = try service.moveButton(args: ["buttonIdOrTitle": .string("다"), "profileNameOrId": .string("작업")])
        }
    }

    @Test("페이지 순서 변경")
    func movePage() throws {
        let (store, service) = makeService()
        let before = try store.loadOrCreate().defaultProfile!.pages.map(\.name)
        let last = try #require(before.last)
        _ = try service.managePage(args: ["operation": .string("move"), "pageNameOrId": .string(last), "position": .int(0)])
        #expect(try store.loadOrCreate().defaultProfile!.pages.first?.name == last)
        _ = try service.managePage(args: ["operation": .string("move"), "pageNameOrId": .string(last), "position": .int(before.count - 1)])
        #expect(try store.loadOrCreate().defaultProfile!.pages.map(\.name) == before)
    }

    @Test("폴더 추가와 삭제(안의 버튼 보존)")
    func folderAddAndDelete() throws {
        let (store, service) = makeService()
        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("작업")])
        _ = try service.addButton(args: [
            "profileNameOrId": .string("작업"), "title": .string("앞"),
            "action": .object(["type": .string("media"), "command": .string("next")])
        ])
        _ = try service.manageFolder(args: ["operation": .string("add"), "profileNameOrId": .string("작업"),
                                            "title": .string("묶음"), "color": .string("보라")])
        for title in ["안1", "안2"] {
            _ = try service.addButton(args: [
                "profileNameOrId": .string("작업"), "folderNameOrId": .string("묶음"), "title": .string(title),
                "action": .object(["type": .string("media"), "command": .string("next")])
            ])
        }
        _ = try service.addButton(args: [
            "profileNameOrId": .string("작업"), "title": .string("뒤"),
            "action": .object(["type": .string("media"), "command": .string("next")])
        ])
        let listed = try service.manageFolder(args: ["operation": .string("list"), "profileNameOrId": .string("작업")])
        #expect(listed.objectValue?["folders"]?.arrayValue?.first?.objectValue?["items"]?.arrayValue?.count == 2)

        _ = try service.manageFolder(args: ["operation": .string("delete"), "profileNameOrId": .string("작업"),
                                            "folderNameOrId": .string("묶음")])
        let items = try store.loadOrCreate().profiles.first { $0.name == "작업" }!.pages[0].items
        #expect(titles(items) == ["앞", "안1", "안2", "뒤"])
        #expect(!items.contains { if case .folder = $0 { true } else { false } })
    }

    @Test("버튼 일괄 추가는 항목 하나가 잘못되면 아무것도 저장하지 않습니다")
    func addButtonsAtomic() throws {
        let (store, service) = makeService()
        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("작업")])
        let before = try store.loadOrCreate()
        do {
            _ = try service.addButtons(args: [
                "profileNameOrId": .string("작업"),
                "buttons": .array([
                    .object(["title": .string("정상"), "action": .object(["type": .string("media"), "command": .string("next")])]),
                    .object(["title": .string("잘못"), "action": .object(["type": .string("nope")])])
                ])
            ])
            Issue.record("잘못된 항목이 거절되지 않았습니다.")
        } catch let error as DeckToolError {
            #expect(error.message.contains("buttons[1]"))
        }
        // 배치 단계 실패(없는 페이지)도 저장하지 않습니다.
        #expect(throws: DeckToolError.self) {
            _ = try service.addButtons(args: [
                "profileNameOrId": .string("작업"),
                "buttons": .array([
                    .object(["title": .string("정상"), "action": .object(["type": .string("media"), "command": .string("next")])]),
                    .object(["title": .string("없는 페이지"), "pageNameOrId": .string("없음"),
                             "action": .object(["type": .string("media"), "command": .string("next")])])
                ])
            ])
        }
        #expect(try store.loadOrCreate() == before)

        let ok = try service.addButtons(args: [
            "profileNameOrId": .string("작업"),
            "buttons": .array([
                .object(["title": .string("하나"), "action": .object(["type": .string("media"), "command": .string("next")])]),
                .object(["title": .string("둘"), "action": .object(["type": .string("media"), "command": .string("previous")])])
            ])
        ])
        #expect(ok.objectValue?["addedCount"]?.intValue == 2)
        #expect(try store.loadOrCreate().version == before.version + 1)
    }

    @Test("동작 설명의 예시는 모두 실제로 해석되고, 도구 목록에 새 도구가 있습니다")
    func describeActionsAndToolList() async throws {
        let (_, service) = makeService()
        let actions = service.describeActions().objectValue?["actions"]?.arrayValue ?? []
        #expect(actions.count == 14)
        for entry in actions {
            let example = try #require(entry.objectValue?["example"])
            let action = try JSONDecoder().decode(Action.self, from: try example.encodeData())
            try action.validate()
            #expect(action.typeName == entry.objectValue?["type"]?.stringValue)
        }

        let names = Set(MCPToolCatalog.definitions.compactMap { $0.objectValue?["name"]?.stringValue })
        for name in ["zerodeck_manage_profile", "zerodeck_list_app_presets", "zerodeck_import_app_preset",
                     "zerodeck_move_button", "zerodeck_manage_folder", "zerodeck_add_buttons",
                     "zerodeck_describe_actions", "zerodeck_export_config"] {
            #expect(names.contains(name))
        }

        let handler = MCPServerHandler(service: service)
        let exported = await handler.callTool(name: "zerodeck_export_config", arguments: [:])
        #expect(exported.objectValue?["isError"]?.boolValue == false)
    }
}
#endif
