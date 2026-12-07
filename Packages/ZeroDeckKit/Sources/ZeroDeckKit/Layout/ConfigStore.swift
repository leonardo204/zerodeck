import Foundation

public enum ConfigStoreError: Error, Equatable {
    case conflict(current: Int)
    case invalid(String)
}

/// 설정 원본 저장소. `config.json`을 임시 파일에 쓴 뒤 교체하는 원자적 방식으로 저장합니다.
public final class ConfigStore: @unchecked Sendable {
    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("zerodeck", isDirectory: true)
    }

    public let directory: URL
    private let lock = NSLock()
    private var config: DeckConfig?
    /// 읽지 못해 따로 보관한 설정 파일(메뉴 막대 창 안내용)
    public private(set) var corruptBackupURL: URL?

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL { directory.appendingPathComponent("config.json") }
    public var assetsURL: URL { directory.appendingPathComponent("assets", isDirectory: true) }

    public var currentVersion: Int {
        lock.withLock { config?.version ?? 0 }
    }

    public func loadOrCreate() throws -> DeckConfig {
        try lock.withLock {
            if let config { return config }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: fileURL) {
                if let loaded = try? JSONDecoder().decode(DeckConfig.self, from: data) {
                    config = loaded
                    return loaded
                }
                // 읽을 수 없는 설정 파일은 덮어쓰지 않고 따로 보관한 뒤 기본 설정으로 시작합니다.
                let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
                let backup = directory.appendingPathComponent("config.corrupt-\(stamp).json")
                try? FileManager.default.moveItem(at: fileURL, to: backup)
                NSLog("zerodeck: 설정 파일을 읽지 못해 \(backup.lastPathComponent)로 보관하고 기본 설정으로 시작합니다.")
                corruptBackupURL = backup
            }
            let created = DefaultConfig.make()
            try write(created)
            config = created
            return created
        }
    }

    /// baseVersion이 현재 버전과 같을 때만 저장하고, 버전을 1 올립니다.
    @discardableResult
    public func save(_ newConfig: DeckConfig, baseVersion: Int) throws -> Int {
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
