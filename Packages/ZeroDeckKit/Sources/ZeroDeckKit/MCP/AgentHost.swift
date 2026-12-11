import Foundation

// MARK: MCP 도구가 맥 에이전트에 묻거나 시키는 일
//
// 패키지(DeckToolService)는 맥 API를 직접 부르지 않고 이 연결점을 거칩니다. 맥 에이전트가 실제 구현을 넣고,
// 테스트는 가짜 구현을 넣습니다. 연결점이 비어 있으면(에이전트 밖, --mcp 목록 조회용) 해당 기능은 안내 오류를 돌려줍니다.

/// 설치된 앱(이름, 번들 ID, 경로)
public struct AppDetail: Equatable, Sendable {
    public var name: String
    public var bundleId: String
    public var path: String
    public init(name: String, bundleId: String, path: String) {
        self.name = name
        self.bundleId = bundleId
        self.path = path
    }
}

/// 실행 중인 앱
public struct RunningAppInfo: Equatable, Sendable {
    public var name: String
    public var bundleId: String
    public var pid: Int32
    public var active: Bool
    public var hidden: Bool
    public init(name: String, bundleId: String, pid: Int32, active: Bool, hidden: Bool) {
        self.name = name
        self.bundleId = bundleId
        self.pid = pid
        self.active = active
        self.hidden = hidden
    }
}

/// 페어링한 아이패드
public struct DeviceStatus: Equatable, Sendable {
    public var id: String
    public var name: String
    public var pairedAt: Date
    public var connected: Bool
    /// 연결된 아이패드 앱 버전(1.0.16부터 알 수 있음, 모르면 nil)
    public var appVersion: String?
    public init(id: String, name: String, pairedAt: Date, connected: Bool, appVersion: String? = nil) {
        self.id = id
        self.name = name
        self.pairedAt = pairedAt
        self.connected = connected
        self.appVersion = appVersion
    }
}

/// 새로 발급한 페어링 번호
public struct PairingCodeInfo: Equatable, Sendable {
    public var code: String
    public var expiresAt: Date?
    /// 아이패드 카메라로 읽는 QR 내용(zerodeck://pair?...)
    public var link: String?
    /// 인증서 지문 앞 4자리(아이패드 화면과 대조)
    public var shortFingerprint: String?
    public init(code: String, expiresAt: Date?, link: String?, shortFingerprint: String?) {
        self.code = code
        self.expiresAt = expiresAt
        self.link = link
        self.shortFingerprint = shortFingerprint
    }
}

/// 업데이트 확인 결과
public struct UpdateInfo: Equatable, Sendable {
    public var currentVersion: String
    public var latestVersion: String
    public var updateAvailable: Bool
    public var downloadURL: String?
    public var releaseURL: String?
    public init(currentVersion: String, latestVersion: String, updateAvailable: Bool, downloadURL: String?, releaseURL: String?) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.updateAvailable = updateAvailable
        self.downloadURL = downloadURL
        self.releaseURL = releaseURL
    }

    /// "1.0.15"와 "1.0.9" 같은 점 구분 버전 비교(a가 b보다 새것이면 true)
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            let clean = s.hasPrefix("v") ? String(s.dropFirst()) : s
            return clean.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// 맥 에이전트 연결점. 모든 값은 선택이며, 없으면 그 기능은 "맥 에이전트에서만 됨" 안내를 돌려줍니다.
public struct AgentHostHooks: Sendable {
    /// 동작을 지금 맥에서 실행합니다(아이패드 버튼과 같은 실행기).
    public var runAction: (@Sendable (Action) async -> ActionResultPayload)?
    /// 설치된 앱(이름, 번들 ID, 경로)
    public var installedApps: (@Sendable () -> [AppDetail])?
    /// 번들 ID로 앱 경로 찾기(설치 여부 확인용, 목록 밖 위치의 앱도 찾음)
    public var appPath: (@Sendable (String) -> String?)?
    public var dockApps: (@Sendable () -> [AppInfo])?
    public var runningApps: (@Sendable () -> [RunningAppInfo])?
    public var frontApp: (@Sendable () -> FrontApp?)?
    /// 메뉴 막대 메뉴 트리(bundleId가 nil이면 앞에 있는 앱, maxDepth, includeDisabled)
    public var menuTree: (@Sendable (String?, Int, Bool) async throws -> JSONValue)?
    /// 맥 상태 지금 값(전 항목)
    public var systemStats: (@Sendable () async -> SystemStatsPayload?)?
    public var accessibilityTrusted: (@Sendable () -> Bool)?
    public var scriptsAllowed: (@Sendable () -> Bool)?
    /// 에이전트 상태(버전, 서버 상태, 포트 등)
    public var agentStatus: (@Sendable () -> [String: JSONValue])?
    public var devices: (@Sendable () -> [DeviceStatus])?
    public var issuePairingCode: (@Sendable () -> PairingCodeInfo?)?
    public var cancelPairingCode: (@Sendable () -> Void)?
    public var revokeDevice: (@Sendable (String) -> Void)?
    public var checkUpdate: (@Sendable () async throws -> UpdateInfo)?
    /// 시스템 기록(분, 최대 줄 수)
    public var systemLog: (@Sendable (Int, Int) async -> [String])?
    /// 이용 기록이나 개인화 설정을 바꾼 뒤(아이패드에 바로 보내기)
    public var onUsageChanged: (@Sendable () -> Void)?
    /// 맥 에이전트 전용 설정을 바꾼 뒤(원인 앱 제외 목록, 이용 기록 개인화 다시 적용)
    public var onAgentSettingsChanged: (@Sendable (AgentSettings) -> Void)?
    /// AI 작업 상태(Claude Code, naby 세션과 대기 중인 권한 요청)
    public var aiStatus: (@Sendable () -> AIStatusPayload)?
    /// naby 앱 번들 ID(/Applications/Naby.app의 Info.plist에서 읽음, 없으면 nil)
    public var nabyBundleId: (@Sendable () -> String?)?
    /// 권한 요청 훅에 넣을 맥 에이전트 실행 파일 경로
    public var agentExecutablePath: String?
    /// 훅을 등록할 Claude Code 설정 파일(비우면 ~/.claude/settings.json, 테스트에서 바꿈)
    public var claudeSettingsURL: URL?
    /// 에이전트 버전(백업 파일에 기록)
    public var agentVersion: String

    public init(agentVersion: String = MCPServerHandler.serverVersion) {
        self.agentVersion = agentVersion
    }
}
