import Foundation
import ZeroDeckKit

enum ConfigStoreError: Error, Equatable {
    case conflict(current: Int)
    case invalid(String)
}

/// 설정 원본 저장소. `config.json`을 임시 파일에 쓴 뒤 교체하는 원자적 방식으로 저장합니다.
final class ConfigStore: @unchecked Sendable {
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("zerodeck", isDirectory: true)
    }

    let directory: URL
    private let lock = NSLock()
    private var config: DeckConfig?

    init(directory: URL) {
        self.directory = directory
    }

    var fileURL: URL { directory.appendingPathComponent("config.json") }
    var assetsURL: URL { directory.appendingPathComponent("assets", isDirectory: true) }

    var currentVersion: Int {
        lock.withLock { config?.version ?? 0 }
    }

    func loadOrCreate() throws -> DeckConfig {
        try lock.withLock {
            if let config { return config }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: fileURL),
               let loaded = try? JSONDecoder().decode(DeckConfig.self, from: data) {
                config = loaded
                return loaded
            }
            let created = DefaultConfig.make()
            try write(created)
            config = created
            return created
        }
    }

    /// baseVersion이 현재 버전과 같을 때만 저장하고, 버전을 1 올립니다.
    @discardableResult
    func save(_ newConfig: DeckConfig, baseVersion: Int) throws -> Int {
        try lock.withLock {
            let current = config?.version ?? 0
            guard baseVersion == current else { throw ConfigStoreError.conflict(current: current) }
            do { try newConfig.validate() } catch { throw ConfigStoreError.invalid("\(error)") }
            let missing = newConfig.referencedImageHashes.filter {
                !FileManager.default.fileExists(atPath: assetsURL.appendingPathComponent("\($0).png").path)
            }
            guard missing.isEmpty else { throw ConfigStoreError.invalid("없는 이미지: \(missing.sorted())") }
            var stored = newConfig
            stored.version = current + 1
            try write(stored)
            config = stored
            return stored.version
        }
    }

    private func write(_ value: DeckConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: fileURL, options: [.atomic])
    }
}
