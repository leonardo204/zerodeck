import Foundation

/// 앱 활성화에 필요한 작업 공간 기능. 맥에서는 NSWorkspace 구현, 테스트에서는 가짜 구현을 씁니다.
public protocol WorkspaceProviding: Sendable {
    func frontmostBundleId() async -> String?
    func isRunning(_ bundleId: String) async -> Bool
    /// 실행하고 활성화합니다. 앱이 없으면 E_APP_NOT_FOUND
    func launch(_ bundleId: String) async throws(ActionFailure)
    func activate(_ bundleId: String) async
    /// 활성화 알림을 기다립니다. 시간 안에 오면 true
    func waitForActivation(of bundleId: String, timeout: TimeInterval) async -> Bool
    /// 대상 앱 창이 지금 데스크톱 화면에 있는지
    func hasWindowOnActiveSpace(_ bundleId: String) async -> Bool
}

/// 대상 앱 활성화(설계서 6절 TargetActivator)
public struct TargetActivator: Sendable {
    public struct Timing: Sendable {
        public var launchTimeout: TimeInterval = 5
        public var activationTimeout: TimeInterval = 1.5
        public var settle: TimeInterval = 0.05
        public var extraWait: TimeInterval = 0.7
        public var poll: TimeInterval = 0.05
        public init() {}
    }

    public let workspace: any WorkspaceProviding
    public let timing: Timing

    public init(workspace: any WorkspaceProviding, timing: Timing = Timing()) {
        self.workspace = workspace
        self.timing = timing
    }

    public enum Path: Equatable, Sendable {
        /// 이미 앞에 있어 대기를 건너뜀
        case alreadyFront
        /// 활성화 알림을 받고 확인함
        case activated
        /// 다른 데스크톱, 전체 화면 전환으로 추가 대기 후 확인함
        case activatedAfterExtraWait
        /// 실행 후 활성화함
        case launched
    }

    /// 대상 앱을 앞으로 가져옵니다. 확인되지 않으면 E_ACTIVATE_TIMEOUT을 던지고 키를 보내지 않게 합니다.
    @discardableResult
    public func activate(_ bundleId: String) async throws(ActionFailure) -> (path: Path, previous: String?) {
        let previous = await workspace.frontmostBundleId()
        var launched = false
        if !(await workspace.isRunning(bundleId)) {
            try await workspace.launch(bundleId)
            launched = true
            let deadline = Date().addingTimeInterval(timing.launchTimeout)
            while await workspace.frontmostBundleId() != bundleId, Date() < deadline {
                try? await Task.sleep(for: .seconds(timing.poll))
            }
        }
        if await workspace.frontmostBundleId() == bundleId {
            return (launched ? .launched : .alreadyFront, previous)
        }

        await workspace.activate(bundleId)
        let notified = await workspace.waitForActivation(of: bundleId, timeout: timing.activationTimeout)
        let frontNow = await workspace.frontmostBundleId()
        guard notified || frontNow == bundleId else {
            throw ActionFailure(.activateTimeout)
        }
        try? await Task.sleep(for: .seconds(timing.settle))

        if await isReady(bundleId) {
            return (launched ? .launched : .activated, previous)
        }
        // 다른 데스크톱이나 전체 화면 앱으로 전환하는 애니메이션 동안 추가로 기다립니다.
        let deadline = Date().addingTimeInterval(timing.extraWait)
        while Date() < deadline {
            try? await Task.sleep(for: .seconds(timing.poll))
            if await isReady(bundleId) {
                return (.activatedAfterExtraWait, previous)
            }
        }
        // 창이 없는 앱(메뉴 막대 앱 등)은 앞에만 있으면 진행합니다.
        if await workspace.frontmostBundleId() == bundleId {
            return (.activatedAfterExtraWait, previous)
        }
        throw ActionFailure(.activateTimeout)
    }

    private func isReady(_ bundleId: String) async -> Bool {
        guard await workspace.frontmostBundleId() == bundleId else { return false }
        return await workspace.hasWindowOnActiveSpace(bundleId)
    }
}
