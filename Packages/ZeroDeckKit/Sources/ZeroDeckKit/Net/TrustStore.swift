import Foundation

public struct TrustedDevice: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var tokenHash: String
    public var pairedAt: Date

    public init(id: String, name: String, tokenHash: String, pairedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.tokenHash = tokenHash
        self.pairedAt = pairedAt
    }
}

/// 맥에 페어링된 기기 목록. 토큰 원문은 저장하지 않고 해시만 저장합니다.
public final class TrustStore: @unchecked Sendable {
    private struct Stored: Codable {
        var devices: [TrustedDevice]
        var revoked: [String: AuthFailReason]
    }

    private let fileURL: URL?
    private let lock = NSLock()
    private var stored = Stored(devices: [], revoked: [:])

    /// fileURL이 nil이면 메모리에만 보관합니다(테스트용).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(Stored.self, from: data) {
            stored = loaded
        }
    }

    public var devices: [TrustedDevice] {
        lock.withLock { stored.devices }
    }

    public func add(_ device: TrustedDevice) {
        lock.withLock {
            stored.devices.removeAll { $0.id == device.id }
            stored.devices.append(device)
            stored.revoked[device.id] = nil
            persist()
        }
    }

    public enum Verdict: Equatable, Sendable {
        case ok(TrustedDevice)
        case fail(AuthFailReason)
    }

    public func verify(deviceId: String, token: String) -> Verdict {
        lock.withLock {
            if let device = stored.devices.first(where: { $0.id == deviceId }) {
                return Pairing.tokenMatches(token, storedHash: device.tokenHash) ? .ok(device) : .fail(.unknownDevice)
            }
            return .fail(stored.revoked[deviceId] ?? .unknownDevice)
        }
    }

    /// 페어링 해제
    public func revoke(deviceId: String) {
        lock.withLock {
            guard stored.devices.contains(where: { $0.id == deviceId }) else { return }
            stored.devices.removeAll { $0.id == deviceId }
            stored.revoked[deviceId] = .revoked
            persist()
        }
    }

    /// 인증서를 다시 만들 때 모든 기기의 페어링을 해제합니다.
    public func resetForNewIdentity() {
        lock.withLock {
            for device in stored.devices { stored.revoked[device.id] = .identityReset }
            stored.devices.removeAll()
            persist()
        }
    }

    private func persist() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(stored)
            try data.write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            NSLog("zerodeck: 기기 목록 저장 실패: \(error)")
        }
    }
}
