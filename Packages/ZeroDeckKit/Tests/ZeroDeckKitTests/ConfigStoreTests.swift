import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("맥 설정 저장소")
struct ConfigStoreTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-store-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("처음 실행하면 기본 설정 생성, 저장하면 버전 증가, 다시 읽어도 유지")
    func createAndSave() throws {
        let dir = tempDir()
        let store = ConfigStore(directory: dir)
        var config = try store.loadOrCreate()
        #expect(config.version == 1)
        config.profiles[0].name = "바뀜"
        #expect(try store.save(config, baseVersion: 1) == 2)
        let reloaded = try ConfigStore(directory: dir).loadOrCreate()
        #expect(reloaded.version == 2)
        #expect(reloaded.profiles[0].name == "바뀜")
    }

    @Test("버전 충돌, 잘못된 설정, 없는 이미지는 거절")
    func rejections() throws {
        let store = ConfigStore(directory: tempDir())
        let config = try store.loadOrCreate()
        #expect(throws: ConfigStoreError.conflict(current: 1)) { try store.save(config, baseVersion: 0) }
        var nested = config
        let inner = Folder(title: "안", items: [])
        nested.profiles[0].pages[0].items.append(.folder(Folder(title: "밖", items: [.folder(inner)])))
        #expect(throws: ConfigStoreError.self) { try store.save(nested, baseVersion: 1) }
        var withImage = config
        withImage.profiles[0].pages[0].items.append(.button(DeckButton(title: "x", icon: .image(sha256: String(repeating: "b", count: 64)), action: .media(.next))))
        #expect(throws: ConfigStoreError.self) { try store.save(withImage, baseVersion: 1) }
        #expect(store.currentVersion == 1)
    }

    @Test("읽을 수 없는 설정 파일은 덮어쓰지 않고 따로 보관")
    func corruptFileBackedUp() throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{ 망가진 파일".utf8).write(to: dir.appendingPathComponent("config.json"))
        let store = ConfigStore(directory: dir)
        let config = try store.loadOrCreate()
        #expect(config.version == 1)
        let backup = try #require(store.corruptBackupURL)
        #expect(try String(contentsOf: backup, encoding: .utf8) == "{ 망가진 파일")
    }

    @Test("기본 설정의 예시 프로필")
    func exampleProfiles() throws {
        let config = DefaultConfig.make()
        try config.validate()
        #expect(config.profiles.count >= 3)
        #expect(config.profile(forFrontApp: "com.apple.Safari")?.name == "브라우저")
        #expect(config.profile(forFrontApp: "com.microsoft.VSCode")?.name == "개발")
        #expect(config.profile(forFrontApp: "com.apple.TextEdit")?.id == config.defaultProfileId)
    }
}
