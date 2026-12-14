import Foundation
import Security
import ZeroDeckKit

/// 마지막으로 연결한 맥
enum SavedTarget: Codable, Equatable {
    case service(name: String)
    case host(String, port: UInt16)

    var label: String {
        switch self {
        case .service(let name): name
        case .host(let host, let port): "\(host):\(port)"
        }
    }
}

/// 페어링 정보(토큰, 인증서 지문)는 키체인에, 기기 ID와 연결 대상은 UserDefaults에 보관합니다.
enum CredentialStore {
    private static let service = "com.leonardo204.zerodeck.credentials"
    private static let account = "agent"

    static var deviceId: String {
        let key = "deviceId"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    static var savedTarget: SavedTarget? {
        get {
            guard let data = UserDefaults.standard.data(forKey: "savedTarget") else { return nil }
            return try? JSONDecoder().decode(SavedTarget.self, from: data)
        }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "savedTarget")
        }
    }

    /// 페어링한 맥의 Bonjour 서비스 이름(IP 주소가 바뀌었을 때 다시 찾는 데 씁니다)
    static var savedServiceName: String? {
        get { UserDefaults.standard.string(forKey: "savedServiceName") }
        set { UserDefaults.standard.set(newValue, forKey: "savedServiceName") }
    }

    static func load() -> ClientCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(ClientCredentials.self, from: data)
    }

    static func save(_ credentials: ClientCredentials) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        delete()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// 마지막으로 받은 설정 사본(연결이 끊겨도 화면 표시용)
enum ConfigCache {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("config-cache.json")
    }

    static func load() -> DeckConfig? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DeckConfig.self, from: data)
    }

    static func save(_ config: DeckConfig) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(config).write(to: url, options: [.atomic])
    }
}
