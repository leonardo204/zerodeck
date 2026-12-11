import AppKit
import Darwin
import Foundation
import ZeroDeckKit

/// 실시간 표시 버튼(1.0.17부터)의 맥 쪽 중심.
/// live.subscribe를 보낸 아이패드가 연결된 동안만 명령을 실행하고, AI 세션 파일과 켜짐 상태를 살펴 바뀌면 state.live로 보냅니다.
/// 예전 아이패드(1.0.16 이하)는 live.subscribe를 보내지 않으므로 state.live를 받지 않습니다.
final class LiveHub: @unchecked Sendable {
    static let pollInterval: TimeInterval = 2
    static let minSendInterval: TimeInterval = 0.5

    let runner = LiveValueRunner()
    let broker = ApprovalBroker()
    private let reader = AISessionReader()
    private let queue = DispatchQueue(label: "zerodeck.live")
    private let configStore: ConfigStore
    private let agentSettings: AgentSettingsStore

    // 아래 값은 queue에서만 바꿉니다.
    private var subscribers: Set<String> = []
    private var sessions: [AISession] = []
    private var toggles: LiveToggles?
    private var wantsToggles = false
    private var lastSent: LivePayload?
    private var lastSentAt = Date.distantPast
    private var sendScheduled = false
    private var pollTimer: DispatchSourceTimer?
    private var watchers: [String: DispatchSourceFileSystemObject] = [:]
    private var nabyBundleId: String?

    /// 지정한 기기에 보내기(AgentServerController가 서버로 연결)
    var send: (@Sendable (LivePayload, Set<String>) -> Void)?
    /// 동작 실행(아이패드 버튼과 같은 실행기)
    var runAction: (@Sendable (Action) async -> ActionResultPayload)?

    init(configStore: ConfigStore, agentSettings: AgentSettingsStore) {
        self.configStore = configStore
        self.agentSettings = agentSettings
        runner.onChange = { [weak self] in self?.scheduleSend() }
        broker.onChange = { [weak self] in self?.scheduleSend() }
    }

    /// 실시간 표시를 받는 아이패드가 있는지
    var hasSubscribers: Bool { queue.sync { !subscribers.isEmpty } }

    // MARK: 구독

    func subscribe(deviceId: String, enabled: Bool) {
        queue.sync {
            if enabled { subscribers.insert(deviceId) } else { subscribers.remove(deviceId) }
            updateActive()
        }
    }

    /// 연결이 끊긴 기기 정리
    func prune(connected ids: [String]) {
        queue.async {
            self.subscribers.formIntersection(ids)
            self.updateActive()
        }
    }

    /// 설정이 바뀌면 실행할 명령과 살펴볼 항목을 다시 맞춥니다.
    func configChanged() {
        guard let config = try? configStore.loadOrCreate() else { return }
        let buttons = config.liveButtons
        runner.update(buttons: buttons)
        queue.async {
            let wants = buttons.contains { if case .toggle = $0.live?.kind { true } else { false } }
            if wants != self.wantsToggles {
                self.wantsToggles = wants
                if wants, !self.subscribers.isEmpty { self.toggles = MacToggles.current() }
                if !wants { self.toggles = nil }
                self.scheduleSendLocked()
            }
        }
    }

    private func updateActive() {
        let active = !subscribers.isEmpty
        runner.setActive(active)
        if active, pollTimer == nil {
            nabyBundleId = NabyApp.bundleId()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: Self.pollInterval, leeway: .milliseconds(300))
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            pollTimer = timer
        } else if !active, let timer = pollTimer {
            timer.cancel()
            pollTimer = nil
            for w in watchers.values { w.cancel() }
            watchers.removeAll()
            lastSent = nil
            // 받을 아이패드가 없으면 기다리던 권한 요청은 터미널로 넘깁니다.
            broker.cancelAll()
        }
    }

    // MARK: 살펴보기

    /// 2초마다: 세션 파일(폴더 감시를 놓친 경우 대비)과 켜짐 상태를 읽습니다.
    private func poll() {
        refreshWatchers()
        readSessions()
        if wantsToggles {
            let now = MacToggles.current()
            if now != toggles {
                toggles = now
                scheduleSendLocked()
            }
        }
    }

    private func readSessions() {
        let now = reader.read()
        if now != sessions {
            sessions = now
            scheduleSendLocked()
        }
    }

    /// 세션 폴더가 바뀌면(파일 생성, 삭제, 이름 바꿈) 바로 다시 읽습니다.
    private func refreshWatchers() {
        let dirs = Set(reader.watchDirectories().map(\.path))
        for (path, w) in watchers where !dirs.contains(path) {
            w.cancel()
            watchers[path] = nil
        }
        for path in dirs where watchers[path] == nil {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: queue)
            source.setEventHandler { [weak self] in self?.readSessions() }
            source.setCancelHandler { close(fd) }
            source.resume()
            watchers[path] = source
        }
    }

    func refreshToggles() {
        queue.async {
            guard self.wantsToggles else { return }
            self.toggles = MacToggles.current()
            self.scheduleSendLocked()
        }
    }

    // MARK: 보내기

    /// MCP 도구용 AI 작업 상태(아이패드가 없어도 세션 파일을 새로 읽음)
    func freshAIStatus() -> AIStatusPayload {
        let approvals = broker.pending
        var sessions = reader.read()
        for i in sessions.indices { sessions[i].pendingApproval = approvals.first { $0.sessionId == sessions[i].id } }
        return AIStatusPayload(sessions: sessions, approvals: approvals, nabyBundleId: NabyApp.bundleId())
    }

    func payload() -> LivePayload {
        queue.sync { payloadLocked() }
    }

    private func payloadLocked() -> LivePayload {
        let approvals = broker.pending
        var withApprovals = sessions
        for i in withApprovals.indices {
            withApprovals[i].pendingApproval = approvals.first { $0.sessionId == withApprovals[i].id }
        }
        return LivePayload(values: runner.snapshot(),
                           ai: AIStatusPayload(sessions: withApprovals, approvals: approvals, nabyBundleId: nabyBundleId),
                           toggles: toggles)
    }

    func scheduleSend() {
        queue.async { self.scheduleSendLocked() }
    }

    /// 바뀐 값이 있을 때만, 0.5초에 한 번까지 보냅니다.
    private func scheduleSendLocked() {
        guard !subscribers.isEmpty, !sendScheduled else { return }
        sendScheduled = true
        let wait = max(0, Self.minSendInterval - Date().timeIntervalSince(lastSentAt))
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.sendScheduled = false
            let payload = self.payloadLocked()
            guard payload != self.lastSent, !self.subscribers.isEmpty else { return }
            self.lastSent = payload
            self.lastSentAt = Date()
            self.send?(payload, self.subscribers)
        }
    }

    // MARK: 아이패드 요청

    /// 실시간 버튼 누름: AI 작업 상태는 그 앱을 앞으로, 켜짐 상태는 바꾸기, 그 밖에는 버튼 동작을 실행합니다.
    func press(buttonId: UUID) async -> ActionResultPayload {
        let started = Date()
        func result(_ ok: Bool, _ message: String? = nil) -> ActionResultPayload {
            ActionResultPayload(ok: ok, errorCode: ok ? nil : .invalid, message: message,
                                elapsedMs: Int(Date().timeIntervalSince(started) * 1000))
        }
        guard let config = try? configStore.loadOrCreate(), let button = config.button(id: buttonId) else {
            return result(false, "버튼을 찾지 못했습니다. 설정을 다시 받아 주세요.")
        }
        switch button.live?.kind {
        case .toggle(let kind) where kind.isSettable:
            do {
                try MacToggles.toggle(kind)
                refreshToggles()
                return result(true)
            } catch {
                return result(false, error.message ?? error.code.userMessage)
            }
        case .aiSessions(let source, let project):
            let matched = queue.sync { sessions.filter { $0.matches(source: source) && $0.matches(project: project) } }
            let target = matched.sorted { a, b in
                func rank(_ s: AISession) -> Int { s.isWaiting ? 0 : (s.status == .busy ? 1 : 2) }
                if rank(a) != rank(b) { return rank(a) < rank(b) }
                return (a.statusSince ?? .distantPast) > (b.statusSince ?? .distantPast)
            }.first
            if let target, let bundleId = await appBundleId(for: target) {
                return await runAction?(.appOpen(bundleId: bundleId)) ?? result(false)
            }
            return await runAction?(button.action) ?? result(false)
        default:
            return await runAction?(button.action) ?? result(false)
        }
    }

    /// 세션을 띄운 앱: naby는 설치된 naby 앱, Claude Code는 세션 프로세스의 부모를 따라 올라가 만나는 일반 앱(없으면 터미널)
    @MainActor
    private func appBundleId(for session: AISession) -> String? {
        switch session.source {
        case .naby:
            return NabyApp.bundleId()
        case .claudeCode:
            var pid = session.pid ?? 0
            for _ in 0..<24 where pid > 1 {
                if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                   let id = app.bundleIdentifier {
                    return id
                }
                guard let parent = Self.parentPid(of: pid), parent != pid else { break }
                pid = parent
            }
            return LiveSource.defaultTerminalBundleId
        }
    }

    static func parentPid(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    func decide(requestId: String, allow: Bool) -> Bool {
        broker.decide(requestId: requestId, allow: allow)
    }

    // MARK: Claude Code 권한 요청 훅

    /// 로컬 API로 들어온 훅 요청. 아이패드 승인이 꺼져 있거나 받을 아이패드가 없으면 바로 "결정 없음"입니다.
    func handleHook(body: Data, connectionId: String) async -> HookDecision {
        let settings = agentSettings.load().aiApproval
        guard settings.enabled, hasSubscribers,
              let input = try? JSONDecoder().decode(PermissionHookInput.self, from: body) else { return .none }
        AgentLog.shared.log("Claude Code 권한 요청을 아이패드로 보냄(\(input.toolName ?? "도구"))", alsoNSLog: false)
        let decision = await broker.submit(input, waitSec: settings.clampedWaitSec, connectionId: connectionId)
        AgentLog.shared.log("Claude Code 권한 요청 결과: \(decision.rawValue)", alsoNSLog: false)
        return decision
    }
}
