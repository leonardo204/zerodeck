import Foundation

public struct HelloPayload: Codable, Equatable, Sendable {
    public var agentId: String
    public var name: String
    public var serverNonce: String
    public var protocolVersion: Int

    public init(agentId: String, name: String, serverNonce: String, protocolVersion: Int = ZeroDeckProtocol.version) {
        self.agentId = agentId
        self.name = name
        self.serverNonce = serverNonce
        self.protocolVersion = protocolVersion
    }
}

public struct PairRequestPayload: Codable, Equatable, Sendable {
    public var deviceId: String
    public var deviceName: String
    public var clientNonce: String
    /// Base64 HMAC-SHA256 (PairingProof 참고)
    public var proof: String
    /// 아이패드 앱 버전(1.0.16부터 보냄, 예전 맥 에이전트는 읽지 않음)
    public var appVersion: String?

    public init(deviceId: String, deviceName: String, clientNonce: String, proof: String, appVersion: String? = nil) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.clientNonce = clientNonce
        self.proof = proof
        self.appVersion = appVersion
    }
}

public struct PairAcceptPayload: Codable, Equatable, Sendable {
    public var token: String
    public init(token: String) { self.token = token }
}

public struct PairRejectPayload: Codable, Equatable, Sendable {
    public var code: ErrorCode
    public var remainingAttempts: Int
    public init(code: ErrorCode, remainingAttempts: Int) {
        self.code = code
        self.remainingAttempts = remainingAttempts
    }
}

public struct AuthPayload: Codable, Equatable, Sendable {
    public var deviceId: String
    public var token: String
    /// 아이패드 앱 버전(1.0.16부터 보냄, 예전 맥 에이전트는 읽지 않음)
    public var appVersion: String?
    public init(deviceId: String, token: String, appVersion: String? = nil) {
        self.deviceId = deviceId
        self.token = token
        self.appVersion = appVersion
    }
}

public struct FrontApp: Codable, Equatable, Sendable {
    public var bundleId: String
    public var name: String
    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }
}

public struct AuthOkPayload: Codable, Equatable, Sendable {
    public var configVersion: Int
    public var frontApp: FrontApp?
    public var muted: Bool?
    public var volume: Int?
    /// 맥 에이전트가 지원하는 기능 이름(1.0.16부터, 예: "ipadSettings"). 예전 에이전트는 보내지 않습니다.
    public var features: [String]?

    public init(configVersion: Int, frontApp: FrontApp?, muted: Bool? = nil, volume: Int? = nil, features: [String]? = nil) {
        self.configVersion = configVersion
        self.frontApp = frontApp
        self.muted = muted
        self.volume = volume
        self.features = features
    }

    public func supports(_ feature: String) -> Bool { features?.contains(feature) == true }
}

public enum AuthFailReason: String, Codable, Sendable {
    /// 맥에서 페어링 해제
    case revoked
    /// 모르는 기기
    case unknownDevice = "unknown_device"
    /// 맥에서 인증서를 다시 만듦
    case identityReset = "identity_reset"
}

public struct AuthFailPayload: Codable, Equatable, Sendable {
    public var reason: AuthFailReason
    public init(reason: AuthFailReason) { self.reason = reason }
}

public struct ConfigSavePayload: Codable, Equatable, Sendable {
    public var baseVersion: Int
    public var config: DeckConfig
    public init(baseVersion: Int, config: DeckConfig) {
        self.baseVersion = baseVersion
        self.config = config
    }
}

public struct ConfigVersionPayload: Codable, Equatable, Sendable {
    public var version: Int
    public init(version: Int) { self.version = version }
}

public struct HashListPayload: Codable, Equatable, Sendable {
    public var sha256: [String]
    public init(sha256: [String]) { self.sha256 = sha256 }
}

public struct AppIconInfoPayload: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var bundleId: String
        public var sha256: String
        public init(bundleId: String, sha256: String) {
            self.bundleId = bundleId
            self.sha256 = sha256
        }
    }
    public var items: [Item]
    public init(items: [Item]) { self.items = items }
}

public struct ActionRunPayload: Codable, Equatable, Sendable {
    public var buttonId: UUID?
    public var action: Action
    public init(buttonId: UUID?, action: Action) {
        self.buttonId = buttonId
        self.action = action
    }
}

public struct ActionResultPayload: Codable, Equatable, Sendable {
    public var ok: Bool
    public var errorCode: ErrorCode?
    public var message: String?
    public var elapsedMs: Int

    public init(ok: Bool, errorCode: ErrorCode? = nil, message: String? = nil, elapsedMs: Int) {
        self.ok = ok
        self.errorCode = errorCode
        self.message = message
        self.elapsedMs = elapsedMs
    }
}

public struct NowPlayingPayload: Codable, Equatable, Sendable {
    public var source: String
    public var title: String
    public var artist: String
    public var album: String?
    public var isPlaying: Bool
    public var artworkSha256: String?

    public init(source: String, title: String, artist: String, album: String? = nil,
                isPlaying: Bool, artworkSha256: String? = nil) {
        self.source = source
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.artworkSha256 = artworkSha256
    }
}

public struct SystemStatsPayload: Codable, Equatable, Sendable {
    public var cpu: Double
    public var memUsed: UInt64
    public var memTotal: UInt64
    public var netIn: UInt64
    public var netOut: UInt64
    // 1.0.9부터 추가(예전 맥 에이전트는 보내지 않아 비어 있음)
    /// 시동 디스크 사용량과 전체 용량(바이트)
    public var diskUsed: UInt64?
    public var diskTotal: UInt64?
    /// 켜진 뒤 지난 시간(초)
    public var uptimeSec: Double?
    /// 배터리 잔량(%). 배터리가 없는 맥은 비어 있음
    public var batteryPercent: Int?
    public var batteryCharging: Bool?
    /// 1분 평균 부하(실행 대기 중인 작업 수)
    public var load1: Double?
    /// CPU 코어 수(부하를 읽을 때 기준)
    public var cpuCores: Int?

    public init(cpu: Double, memUsed: UInt64, memTotal: UInt64, netIn: UInt64, netOut: UInt64,
                diskUsed: UInt64? = nil, diskTotal: UInt64? = nil, uptimeSec: Double? = nil,
                batteryPercent: Int? = nil, batteryCharging: Bool? = nil, load1: Double? = nil, cpuCores: Int? = nil) {
        self.cpu = cpu
        self.memUsed = memUsed
        self.memTotal = memTotal
        self.netIn = netIn
        self.netOut = netOut
        self.diskUsed = diskUsed
        self.diskTotal = diskTotal
        self.uptimeSec = uptimeSec
        self.batteryPercent = batteryPercent
        self.batteryCharging = batteryCharging
        self.load1 = load1
        self.cpuCores = cpuCores
    }
}

public struct SubscribePayload: Codable, Equatable, Sendable {
    public static let defaultSystemIntervalSec = 2
    public var system: Bool
    public var nowPlaying: Bool
    /// 맥 상태(CPU, 메모리, 네트워크) 측정 간격(초). 없으면 2초. 저전력 테마는 10초를 보냅니다.
    public var systemIntervalSec: Int?
    public init(system: Bool, nowPlaying: Bool, systemIntervalSec: Int? = nil) {
        self.system = system
        self.nowPlaying = nowPlaying
        self.systemIntervalSec = systemIntervalSec
    }

    /// 1~60초 범위로 맞춘 측정 간격
    public var clampedSystemIntervalSec: Int {
        min(max(systemIntervalSec ?? Self.defaultSystemIntervalSec, 1), 60)
    }
}

public struct PermissionsPayload: Codable, Equatable, Sendable {
    public var accessibility: Bool
    /// 앱 이름 → 허용 여부(확인한 앱만)
    public var automation: [String: Bool]
    public init(accessibility: Bool, automation: [String: Bool] = [:]) {
        self.accessibility = accessibility
        self.automation = automation
    }
}

public struct ErrorPayload: Codable, Equatable, Sendable {
    public var code: ErrorCode
    public var message: String?
    public init(code: ErrorCode, message: String? = nil) {
        self.code = code
        self.message = message
    }
}

public enum ErrorCode: String, Codable, CaseIterable, Sendable {
    case unauthorized = "E_UNAUTHORIZED"
    case auth = "E_AUTH"
    case pairCode = "E_PAIR_CODE"
    case pairLocked = "E_PAIR_LOCKED"
    case conflict = "E_CONFLICT"
    case busy = "E_BUSY"
    case permissionAccessibility = "E_PERMISSION_ACCESSIBILITY"
    case permissionAutomation = "E_PERMISSION_AUTOMATION"
    case permission = "E_PERMISSION"
    case appNotFound = "E_APP_NOT_FOUND"
    case activateTimeout = "E_ACTIVATE_TIMEOUT"
    case timeout = "E_TIMEOUT"
    case script = "E_SCRIPT"
    case invalid = "E_INVALID"

    /// 아이패드 화면에 보여 줄 안내 문구
    public var userMessage: String {
        switch self {
        case .unauthorized: "인증되지 않은 요청입니다."
        case .auth: "인증에 실패했습니다. 다시 페어링해 주세요."
        case .pairCode: "페어링 번호가 맞지 않습니다."
        case .pairLocked: "페어링 번호를 5회 잘못 입력해 새 번호를 발급했습니다."
        case .conflict: "다른 기기에서 먼저 저장했습니다. 최신 설정을 다시 불러옵니다."
        case .busy: "맥이 이전 동작을 처리하고 있습니다. 잠시 후 다시 눌러 주세요."
        case .permissionAccessibility: "맥에서 손쉬운 사용 권한이 필요합니다."
        case .permissionAutomation: "맥에서 자동화 권한이 필요합니다."
        case .permission: "맥에서 스크립트 동작 허용이 꺼져 있습니다."
        case .appNotFound: "대상 앱을 찾지 못했습니다."
        case .activateTimeout: "대상 앱이 앞으로 오지 않아 키를 보내지 않았습니다."
        case .timeout: "제한 시간 안에 끝나지 않았습니다."
        case .script: "스크립트 실행 중 오류가 났습니다."
        case .invalid: "동작 설정이 올바르지 않습니다."
        }
    }
}

public struct AppInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var name: String
    public var bundleId: String
    public var id: String { bundleId }
    public init(name: String, bundleId: String) {
        self.name = name
        self.bundleId = bundleId
    }
}

public struct AppsListPayload: Codable, Equatable, Sendable {
    public var apps: [AppInfo]
    public init(apps: [AppInfo]) { self.apps = apps }
}

public struct ShortcutsListPayload: Codable, Equatable, Sendable {
    public var names: [String]
    public init(names: [String]) { self.names = names }
}

public struct TogglesPayload: Codable, Equatable, Sendable {
    public var muted: Bool?
    public var volume: Int?
    /// 실행 중인 일반 앱의 번들 식별자(앱 실행 중 상태 표시용)
    public var runningApps: [String]

    public init(muted: Bool?, volume: Int?, runningApps: [String]) {
        self.muted = muted
        self.volume = volume
        self.runningApps = runningApps
    }
}

public struct AppIconGetPayload: Codable, Equatable, Sendable {
    public var bundleIds: [String]
    public init(bundleIds: [String]) { self.bundleIds = bundleIds }
}
