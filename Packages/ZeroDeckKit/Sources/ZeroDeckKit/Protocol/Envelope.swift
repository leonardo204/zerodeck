import Foundation

public enum ZeroDeckProtocol {
    public static let version = 1
    public static let bonjourType = "_zerodeck._tcp"
    public static let defaultPort: UInt16 = 52520
    public static let pingIntervalSec: Double = 10
    public static let pingTimeoutSec: Double = 25
    public static let reconnectDelaysSec: [Double] = [1, 2, 4, 8, 15]
    public static let maxQueuedActions = 20
    public static let maxAssetBytes = 512 * 1024
    public static let maxAssetPixels = 256
    public static let pairingCodeLifetimeSec: Double = 180
    public static let pairingMaxFailures = 5
}

/// 모든 텍스트 메시지의 공통 형식: `{ "v": 1, "id": "...", "type": "...", "replyTo": "...", "payload": {...} }`
public struct Envelope<Payload: Codable & Sendable>: Codable, Sendable {
    public var v: Int
    public var id: String
    public var type: MessageType
    public var replyTo: String?
    public var payload: Payload

    public init(type: MessageType, payload: Payload, replyTo: String? = nil, id: String = UUID().uuidString) {
        self.v = ZeroDeckProtocol.version
        self.id = id
        self.type = type
        self.replyTo = replyTo
        self.payload = payload
    }
}

/// 종류만 먼저 읽기 위한 머리 부분
public struct EnvelopeHeader: Codable, Sendable {
    public var v: Int
    public var id: String
    public var type: MessageType
    public var replyTo: String?
}

public struct EmptyPayload: Codable, Equatable, Sendable {
    public init() {}
}

public enum MessageType: String, Codable, CaseIterable, Sendable {
    case hello
    case pairRequest = "pair.request"
    case pairAccept = "pair.accept"
    case pairReject = "pair.reject"
    case auth
    case authOk = "auth.ok"
    case authFail = "auth.fail"
    case configGet = "config.get"
    case configFull = "config.full"
    case configSave = "config.save"
    case configSaved = "config.saved"
    case configChanged = "config.changed"
    case assetGet = "asset.get"
    case assetPut = "asset.put"
    case assetStored = "asset.stored"
    case assetMissing = "asset.missing"
    case appIconGet = "appicon.get"
    case appIconInfo = "appicon.info"
    case appsList = "apps.list"
    case shortcutsList = "shortcuts.list"
    case actionRun = "action.run"
    case actionResult = "action.result"
    case stateFrontApp = "state.frontApp"
    case stateNowPlaying = "state.nowPlaying"
    case stateSystem = "state.system"
    case stateToggles = "state.toggles"
    case statePermissions = "state.permissions"
    /// 이용 패턴 점수(개인화). 예전 아이패드 앱은 모르는 종류라 무시합니다.
    case stateUsage = "state.usage"
    /// 실시간 표시 값(명령 결과, AI 작업 상태, 켜짐 상태). 1.0.17부터. live.subscribe를 보낸 아이패드에만 보냅니다.
    case stateLive = "state.live"
    /// 아이패드 → 맥: 실시간 표시 받기 시작(맥이 "liveButtons" 기능을 알릴 때만 보냄)
    case liveSubscribe = "live.subscribe"
    /// 아이패드 → 맥: 명령 결과 지금 새로 고침
    case liveRefresh = "live.refresh"
    /// 아이패드 → 맥: 실시간 버튼 누름(AI 작업 앱 앞으로, 켜짐 상태 바꾸기)
    case livePress = "live.press"
    /// 아이패드 → 맥: AI 세션을 띄운 앱(터미널, naby) 앞으로(확인 대기 알림의 "터미널 열기")
    case liveFocus = "live.focus"
    /// 아이패드 → 맥: 맥 알림 목록 받기 시작(맥이 "macNotifications" 기능을 알릴 때만 보냄). 응답은 notifications.snapshot입니다.
    case notificationsGet = "notifications.get"
    /// 맥 → 아이패드: 맥 알림 센터 목록 전체. notifications.get을 보낸 아이패드에만 보냅니다.
    case notificationsSnapshot = "notifications.snapshot"
    /// 아이패드 → 맥: 알림 하나 삭제(맥 알림 센터에서도 지움). 응답은 notification.dismissResult입니다.
    case notificationDismiss = "notification.dismiss"
    case notificationDismissResult = "notification.dismissResult"
    /// 아이패드 → 맥: 알림 여러 개를 한 번에 삭제(그룹 삭제, 모두 지우기). 맥이 "macNotificationsBatch" 기능을 알릴 때만 보냅니다.
    /// 응답은 notification.dismissBatchResult입니다.
    case notificationDismissBatch = "notification.dismissBatch"
    case notificationDismissBatchResult = "notification.dismissBatchResult"
    case subscribe
    case error

    /// 인증 전에 처리할 수 있는 메시지
    public var allowedBeforeAuth: Bool {
        switch self {
        case .hello, .pairRequest, .auth: true
        default: false
        }
    }
}

public enum MessageCoder {
    public static func encode<P>(_ envelope: Envelope<P>) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(envelope)
    }

    public static func header(of data: Data) throws -> EnvelopeHeader {
        try JSONDecoder().decode(EnvelopeHeader.self, from: data)
    }

    public static func decode<P>(_ type: P.Type, from data: Data) throws -> Envelope<P> {
        try JSONDecoder().decode(Envelope<P>.self, from: data)
    }
}
