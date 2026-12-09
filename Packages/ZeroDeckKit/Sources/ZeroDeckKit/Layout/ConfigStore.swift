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
    private var _historyLimit = 0

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL { directory.appendingPathComponent("config.json") }
    public var assetsURL: URL { directory.appendingPathComponent("assets", isDirectory: true) }
    /// 저장할 때마다 바뀌기 전 설정을 남기는 곳(history/v<바뀌기 전 버전>.json)
    public var historyURL: URL { directory.appendingPathComponent("history", isDirectory: true) }
    /// 사용자가 만든 백업(backups/config-<시각>.json)
    public var backupsURL: URL { directory.appendingPathComponent("backups", isDirectory: true) }

    /// 변경 이력 보관 개수. 0이면 남기지 않습니다(맥 에이전트에서 켭니다).
    public var historyLimit: Int {
        get { lock.withLock { _historyLimit } }
        set { lock.withLock { _historyLimit = max(0, newValue) } }
    }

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
    /// - Parameters:
    ///   - source: 변경 이력에 남길 출처(예: 아이패드, Claude Code, Dock 동기화)
    ///   - restoredFrom: 되돌리기로 저장할 때 되살린 이력 항목 번호(이어서 되돌릴 때 씀)
    ///   - keepAgentManaged: 아이패드 저장 요청. 요청에 없는 맥 관리 값(맥 상태 표시줄, 원인 앱, 아이패드 화면 설정)은 기존 값을 유지합니다.
    ///     예전 아이패드는 이 값들을 몰라 빼고 보내기 때문입니다.
    @discardableResult
    public func save(_ newConfig: DeckConfig, baseVersion: Int, source: String? = nil, restoredFrom: Int? = nil,
                     keepAgentManaged: Bool = false) throws -> Int {
        try lock.withLock {
            let current = config?.version ?? 0
            guard baseVersion == current else { throw ConfigStoreError.conflict(current: current) }
            let newConfig = keepAgentManaged ? newConfig.keepingAgentManaged(from: config ?? newConfig) : newConfig
            do { try newConfig.validate() } catch { throw ConfigStoreError.invalid("\(error)") }
            let missing = newConfig.referencedImageHashes.filter {
                !FileManager.default.fileExists(atPath: assetsURL.appendingPathComponent("\($0).png").path)
            }
            guard missing.isEmpty else { throw ConfigStoreError.invalid("없는 이미지: \(missing.sorted())") }
            var stored = newConfig
            stored.version = current + 1
            if _historyLimit > 0, let previous = config {
                writeHistory(ConfigHistoryEntry(key: previous.version, newVersion: stored.version, savedAt: Date(),
                                                source: source ?? "알 수 없음", restoredFrom: restoredFrom, config: previous))
            }
            try write(stored)
            config = stored
            return stored.version
        }
    }

    private func writeHistory(_ entry: ConfigHistoryEntry) {
        do {
            try FileManager.default.createDirectory(at: historyURL, withIntermediateDirectories: true)
            let data = try ConfigHistoryEntry.encoder.encode(entry)
            try data.write(to: historyURL.appendingPathComponent("v\(entry.key).json"), options: .atomic)
            // 오래된 항목부터 지워 보관 개수를 맞춥니다.
            let keys = historyKeysLocked()
            if keys.count > _historyLimit {
                for key in keys.prefix(keys.count - _historyLimit) {
                    try? FileManager.default.removeItem(at: historyURL.appendingPathComponent("v\(key).json"))
                }
            }
        } catch {
            NSLog("zerodeck: 설정 변경 이력을 남기지 못했습니다: \(error)")
        }
    }

    /// 이력 항목 번호(오래된 순)
    private func historyKeysLocked() -> [Int] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: historyURL.path)) ?? []
        return names.compactMap { name -> Int? in
            guard name.hasPrefix("v"), name.hasSuffix(".json") else { return nil }
            return Int(name.dropFirst().dropLast(5))
        }.sorted()
    }

    /// 변경 이력(최근 순)
    public func history() -> [ConfigHistoryEntry] {
        lock.withLock {
            historyKeysLocked().reversed().compactMap { key in
                (try? Data(contentsOf: historyURL.appendingPathComponent("v\(key).json")))
                    .flatMap { try? ConfigHistoryEntry.decoder.decode(ConfigHistoryEntry.self, from: $0) }
            }
        }
    }

    private func write(_ value: DeckConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: fileURL, options: [.atomic])
    }
}
