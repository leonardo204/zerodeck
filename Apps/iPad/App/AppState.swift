import Foundation
import Observation
import AudioToolbox
import UIKit
import ZeroDeckKit

/// 화면 상태와 설정 사본. ConnectionManager가 연결 상태와 설정을 채웁니다.
@MainActor
@Observable
final class AppState {
    var config: DeckConfig
    let connection = ConnectionManager()
    var frontApp: FrontApp?
    var nowPlaying: NowPlayingPayload?
    var selectedPageId: UUID?
    var openFolderId: UUID?
    var isEditing = false
    var toast: String?
    /// 실행에 실패한 버튼(1초 동안 붉은 테두리)
    var failedButtonId: UUID?
    /// 앱을 켜 두는 동안 아이패드 자동 잠금 끄기
    var keepAwake = UserDefaults.standard.object(forKey: "keepAwake") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepAwake, forKey: "keepAwake")
            applyIdleTimer()
            localSettingChanged(.keepAwake)
        }
    }

    /// 앱이 앞에 있는 동안 화면이 어두워지거나 꺼지지 않게 합니다(설정의 "자동 잠금 끄기").
    func applyIdleTimer() {
        let active = UIApplication.shared.applicationState != .background
        UIApplication.shared.isIdleTimerDisabled = keepAwake && active
    }
    /// 자동 배치에서 목표로 하는 버튼 크기(pt)
    var preferredButtonSide: Double = UserDefaults.standard.object(forKey: "buttonSide") as? Double ?? 120 {
        didSet {
            UserDefaults.standard.set(preferredButtonSide, forKey: "buttonSide")
            localSettingChanged(.buttonSide)
        }
    }
    /// 버튼을 누를 때 효과음
    var tapSound = UserDefaults.standard.bool(forKey: "tapSound") {
        didSet {
            UserDefaults.standard.set(tapSound, forKey: "tapSound")
            localSettingChanged(.tapSound)
        }
    }
    /// 화면 테마(기기에 저장하고, 맥 에이전트 1.0.16 이상이면 맥 공유 설정에도 저장)
    var theme: DeckTheme = DeckTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .dark {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "theme")
            // 저전력 테마는 맥 상태를 받는 간격이 다르므로 구독을 다시 보냅니다.
            if theme.systemIntervalSec != oldValue.systemIntervalSec { sendSubscription() }
            localSettingChanged(.theme)
        }
    }
    /// 아래쪽 재생 정보 표시줄을 언제 보여 줄지(기기에 저장)
    var nowPlayingVisibility: NowPlayingVisibility =
        NowPlayingVisibility(rawValue: UserDefaults.standard.string(forKey: "nowPlayingVisibility") ?? "") ?? .whenPlaying {
        didSet {
            UserDefaults.standard.set(nowPlayingVisibility.rawValue, forKey: "nowPlayingVisibility")
            localSettingChanged(.nowPlayingVisibility)
        }
    }

    var showsNowPlayingBar: Bool {
        switch nowPlayingVisibility {
        case .always: true
        case .whenPlaying: nowPlaying != nil
        case .hidden: false
        }
    }

    /// 프로필 메뉴의 자동 선택 항목 문구: 지금 맥에서 앞에 있는 앱과 그에 맞는 프로필
    var autoProfileDescription: String {
        guard config.autoSwitch else { return "앞에 있는 앱에 맞춰 자동 선택(프로필 관리에서 꺼져 있음)" }
        guard let app = frontApp else { return "맥의 앞에 있는 앱에 맞춰 자동 선택" }
        let profile = config.profile(forFrontApp: app.bundleId)
        let matched = config.profiles.contains { $0.bundleIds.contains(app.bundleId) }
        return matched
            ? "자동 선택: 지금 \(app.name) → \(profile?.name ?? "")"
            : "자동 선택: 지금 \(app.name)(연결된 프로필 없음 → \(profile?.name ?? "기본"))"
    }

    /// 버튼 모양(기기에 저장)
    var buttonLook: ButtonLook = ButtonLook(rawValue: UserDefaults.standard.string(forKey: "buttonLook") ?? "") ?? .iconFill {
        didSet {
            UserDefaults.standard.set(buttonLook.rawValue, forKey: "buttonLook")
            localSettingChanged(.buttonLook)
        }
    }
    /// 화면 아래 고정 버튼 줄 표시(기기에 저장)
    var showPinnedBar: Bool = UserDefaults.standard.object(forKey: "showPinnedBar") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showPinnedBar, forKey: "showPinnedBar")
            localSettingChanged(.showPinnedBar)
        }
    }
    /// 화면 아래 고정 버튼 크기(pt, 40~120, 기기에 저장). nil이면 자동(작은 화면 60, 큰 화면 72)
    var pinnedButtonSide: Double? = UserDefaults.standard.object(forKey: "pinnedButtonSide") as? Double {
        didSet {
            if let pinnedButtonSide {
                UserDefaults.standard.set(pinnedButtonSide, forKey: "pinnedButtonSide")
            } else {
                UserDefaults.standard.removeObject(forKey: "pinnedButtonSide")
            }
            localSettingChanged(.pinnedButtonSide)
        }
    }
    /// 옆 페이지 목록 펼침(기본은 접힌 막대)
    var sidebarExpanded: Bool = UserDefaults.standard.bool(forKey: "sidebarExpanded") {
        didSet {
            UserDefaults.standard.set(sidebarExpanded, forKey: "sidebarExpanded")
            localSettingChanged(.sidebarExpanded)
        }
    }
    var showSettings = false
    /// 사용자가 직접 고른 프로필(앞에 있는 앱이 바뀌면 해제)
    var profileOverrideId: UUID?

    // 편집 상태
    var editorTarget: EditorTarget?
    var showProfiles = false
    /// 위쪽 맥 상태 표시줄 항목(켜기, 순서). 기기에 저장합니다.
    var statEntries: [StatEntry] = StatEntry.migrated(
        (UserDefaults.standard.data(forKey: "statEntries")).flatMap { try? JSONDecoder().decode([StatEntry].self, from: $0) }
            ?? StatItem.defaultEntries) {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(statEntries), forKey: "statEntries")
            localStatusChanged()
        }
    }
    var showStatEditor = false
    /// 맥 상태가 기준을 넘으면 색과 표시로 알리기(기본: 켜짐)
    var statAlerts: Bool = UserDefaults.standard.object(forKey: "statAlerts") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(statAlerts, forKey: "statAlerts")
            sendSubscription()
            localSettingChanged(.statAlerts)
        }
    }
    /// 경고 기준(주의 기준). 기기에 저장합니다.
    var statThresholds: StatThresholds =
        UserDefaults.standard.data(forKey: "statThresholds").flatMap { try? JSONDecoder().decode(StatThresholds.self, from: $0) }
        ?? StatThresholds() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(statThresholds), forKey: "statThresholds")
            localSettingChanged(.statThresholds)
        }
    }

    func statLevel(_ kind: StatItem) -> StatAlertLevel {
        statAlerts ? statThresholds.level(kind, systemStats) : .normal
    }

    /// 켜 둔 항목 가운데 가장 높은 경고 단계
    var worstStatAlert: StatAlertLevel {
        statEntries.filter(\.on).map { statLevel($0.item) }.max() ?? .normal
    }
    /// 맥 상태 표시줄 크기(작은 아이콘, 큰 아이콘)
    /// 기본은 큰 아이콘. 예전 기본값(작은 아이콘)으로 저장된 값은 한 번만 큰 아이콘으로 바꾸고, 그 뒤 사용자가 고른 값은 유지합니다.
    var statSize: StatSize = AppState.initialStatSize() {
        didSet {
            UserDefaults.standard.set(statSize.rawValue, forKey: "statSize")
            localStatusChanged()
        }
    }

    static func initialStatSize() -> StatSize {
        let d = UserDefaults.standard
        let key = "statSize.defaultLarge.v1"
        if !d.bool(forKey: key) {
            d.set(true, forKey: key)
            d.set(StatSize.large.rawValue, forKey: "statSize")
            return .large
        }
        return StatSize(rawValue: d.string(forKey: "statSize") ?? "") ?? .large
    }

    func moveStat(at index: Int, by delta: Int) {
        let target = index + delta
        guard statEntries.indices.contains(index), statEntries.indices.contains(target) else { return }
        statEntries.swapAt(index, target)
    }

    func openStatEditor() { showStatEditor = true }

    /// 맨 위 "현재 앱" 탭을 보고 있는지
    var showingCurrent = true  // 앱을 열면 "현재 앱" 탭부터 보여 줍니다.
    /// 맥이 보낸 최신 이용 점수
    var usage: UsagePayload?
    /// 화면에 반영한 이용 점수. 보는 도중 버튼이 움직이지 않도록 탭을 고를 때만 바꿉니다.
    var appliedUsage: UsagePayload?
    /// 이용 패턴에 맞춰 버튼 순서 바꾸기
    var personalize: Bool = UserDefaults.standard.object(forKey: "personalize") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(personalize, forKey: "personalize")
            localSettingChanged(.personalize)
        }
    }
    var pageSettingsId: UUID?
    var isSaving = false
    private(set) var hasUnsavedChanges = false
    private var editSnapshot: DeckConfig?
    var catalogApps: [AppInfo] = []
    var catalogShortcuts: [String] = []

    // 상태 표시(M4)
    var toggles: TogglesPayload?
    var systemStats: SystemStatsPayload?
    var permissions: PermissionsPayload?
    var permissionBannerDismissed = false
    var showStats = false {
        didSet { if showStats != oldValue { sendSubscription() } }
    }
    /// 이미지가 새로 들어오면 증가(화면 갱신용)
    var assetRevision = 0
    @ObservationIgnored let assets = AssetStore(directory:
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("assets", isDirectory: true))
    @ObservationIgnored private let imageCache = NSCache<NSString, UIImage>()
    /// 맥 앱 번들 식별자 → 아이콘 이미지 해시
    /// 맥 앱 아이콘 번들 ID → 이미지 해시. 아이콘 형식이 바뀌면 키 이름을 바꿔 한 번 다시 받습니다.
    /// v2: 맥 에이전트 1.0.7부터 여백 없는 512px 아이콘(예전 128px 아이콘은 버튼 안에서 작게 보임)
    static let appIconHashesKey = "appIconHashes.v2"
    private(set) var appIconHashes: [String: String] =
        (UserDefaults.standard.dictionary(forKey: AppState.appIconHashesKey) as? [String: String]) ?? [:]

    init(config: DeckConfig = ConfigCache.load() ?? DefaultConfig.make()) {
        self.config = config
        self.selectedPageId = config.defaultProfile?.pages.first?.id
        connection.app = self
        #if DEBUG
        if Self.previewNotificationsPanel { loadNotificationsPreview() }
        if Self.previewWaiting {
            live = LivePayload(values: [:], ai: AIStatusPayload(sessions: [
                AISession(id: "w1", source: .claudeCode, project: "/tmp/834caf7d", name: "네이티브 시제품 기능·성능 비교", status: .waiting,
                          waitingFor: "permission", statusSince: Date(timeIntervalSince1970: 1), appName: "Indigo"),
                AISession(id: "w2", source: .naby, project: "/tmp/zerodeck", name: "알림 수정", status: .waiting,
                          waitingFor: "input needed", statusSince: Date(timeIntervalSince1970: 2), appName: "Naby")
            ]), toggles: nil)
        }
        #endif
    }

    #if DEBUG
    /// 맥 없이 확인 대기 알림을 보는 시험 화면(디버그 빌드에서만). ZD_PREVIEW_WAITING=1
    static let previewWaiting = ProcessInfo.processInfo.environment["ZD_PREVIEW_WAITING"] != nil
    /// 맥 없이 알림 패널 배치를 확인하는 시험 화면(디버그 빌드에서만). ZD_PREVIEW_NOTIFICATIONS=1
    static let previewNotificationsPanel = ProcessInfo.processInfo.environment["ZD_PREVIEW_NOTIFICATIONS"] != nil

    private func loadNotificationsPreview() {
        let now = Date()
        macNotifications = NotificationsSnapshotPayload(accessGranted: true, items: [
            MacNotification(id: "p1", bundleId: "com.apple.MobileSMS", appName: "메시지", title: "김민수",
                            body: "오늘 회의 자료 공유해 주실 수 있을까요?", date: now.addingTimeInterval(-120)),
            MacNotification(id: "p4", bundleId: "com.apple.MobileSMS", appName: "메시지", title: "이지은",
                            body: "점심 같이 드실래요?", date: now.addingTimeInterval(-600)),
            MacNotification(id: "p5", bundleId: "com.apple.MobileSMS", appName: "메시지", title: "김민수",
                            body: "자료는 공유 폴더에 올려 두었습니다.", date: now.addingTimeInterval(-1800)),
            MacNotification(id: "p2", bundleId: "com.apple.iCal", appName: "캘린더", title: "주간 회의",
                            subtitle: "10분 후 시작", body: "3층 회의실", date: now.addingTimeInterval(-900)),
            MacNotification(id: "p3", bundleId: "com.apple.mail", appName: "메일", title: "배포 완료 안내",
                            body: "zerodeck Agent 1.0.19 배포가 끝났습니다. 변경 내용을 확인해 주십시오.", date: now.addingTimeInterval(-3600)),
            MacNotification(id: "p6", bundleId: "com.apple.mail", appName: "메일", title: "주간 보고",
                            subtitle: "팀 공유", body: "이번 주 진행 상황을 정리했습니다.", date: now.addingTimeInterval(-7200)),
        ])
        showNotifications = true
        if ProcessInfo.processInfo.environment["ZD_PREVIEW_ARRIVAL"] != nil, let first = macNotifications {
            // 알림 화면을 닫아 둔 채 새 알림이 오는 경우(자동 열기 확인용)
            showNotifications = false
            applyMacNotifications(first)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                var next = first
                next.items.insert(MacNotification(id: "new", bundleId: "com.apple.mail", appName: "메일", title: "새로 온 알림",
                                                  body: "알림 화면이 자동으로 열려야 합니다.", date: Date()), at: 0)
                self.applyMacNotifications(next)
                if ProcessInfo.processInfo.environment["ZD_PREVIEW_CLEAR_ALL"] != nil {
                    // "모두 지우기" 뒤 화면이 닫히고, 다음 새 알림에 다시 열리는지 확인용
                    try? await Task.sleep(for: .seconds(6))
                    self.clearAllMacNotifications()
                    try? await Task.sleep(for: .seconds(6))
                    next.items.insert(MacNotification(id: "new2", bundleId: "com.apple.mail", appName: "메일", title: "지운 뒤 온 알림",
                                                      body: "이 알림만 보여야 합니다.", date: Date()), at: 0)
                    self.applyMacNotifications(next)
                }
            }
        }
        if ProcessInfo.processInfo.environment["ZD_PREVIEW_STATS"] != nil { showStats = true }
        // 맥이 없으면 연결 화면이 뜨므로 시험 화면에서는 닫습니다.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            self.connection.showSetup = false
        }
    }
    #endif

    var isConnected: Bool { connection.isConnected }

    // MARK: 연결 이벤트

    func connected(_ ok: AuthOkPayload) {
        frontApp = ok.frontApp
        toggles = TogglesPayload(muted: ok.muted, volume: ok.volume, runningApps: toggles?.runningApps ?? [])
        sharedSettingsSupported = ok.supports(IPadSettingsSync.feature)
        liveSupported = ok.supports(LiveButtons.feature)
        macNotificationsSupported = ok.supports(MacNotifications.feature)
        notificationArrivals = NotificationArrivals()
        pendingNotificationsOpen = false
        if macNotificationsSupported {
            requestMacNotifications()
        } else {
            // 패널은 notificationsVisible로 숨깁니다. 사용자가 고른 값은 지우지 않아 지원하는 맥에 다시 연결하면 돌아옵니다.
            macNotifications = nil
        }
        if liveSupported {
            // 맥 에이전트 1.0.17 이상: 실시간 표시 값을 받겠다고 알립니다.
            Task { _ = try? await connection.request(.liveSubscribe, LiveSubscribePayload(), expecting: EmptyPayload.self) }
        } else {
            live = nil
        }
        if !sharedSettingsSupported {
            // 예전 맥 에이전트(1.0.15 이하): 화면 설정은 기기 값만 씁니다. 올릴 항목을 쌓아 두지 않습니다.
            dirtySettingKeys.removeAll()
            statusDirty = false
            pendingSettingsMigration = false
        }
        sendSubscription()
        if sharedSettingsSupported {
            // 맥이 화면 설정을 공유하면(1.0.16 이상) 늘 최신 설정을 받은 뒤, 맥에 비어 있는 항목을 이 아이패드 값으로 채웁니다(첫 연결 이전).
            // 예전 버전 앱이 저장한 설정 사본에는 공유 설정이 빠져 있을 수 있어 버전이 같아도 다시 받습니다.
            pendingSettingsMigration = true
            Task {
                await refreshConfig()
                await uploadSharedSettings()
                #if DEBUG
                await runTestDemo()
                #endif
            }
        } else if ok.configVersion != config.version || ConfigCache.load() == nil {
            Task {
                await refreshConfig()
                #if DEBUG
                await runTestDemo()
                #endif
            }
        } else {
            // 설정이 같아도 이미지(앱 아이콘, 사진)는 연결할 때마다 확인합니다.
            Task {
                await ensureAssets()
                #if DEBUG
                await runTestDemo()
                #endif
            }
        }
    }

    #if DEBUG
    /// 자동 확인용 시연(디버그 빌드에서만). ZD_TEST_DEMO=edit | editor | profiles | save
    private static var demoStarted = false

    private func runTestDemo() async {
        guard let demo = ProcessInfo.processInfo.environment["ZD_TEST_DEMO"], !Self.demoStarted else { return }
        Self.demoStarted = true
        try? await Task.sleep(for: .milliseconds(500))
        beginEditing()
        try? await Task.sleep(for: .seconds(1))
        switch demo {
        case "editor":
            if let c = currentContainer { editorTarget = .new(slot: visibleItems.count, c) }
        case "sequence":
            // 연속 동작 버튼 설정 화면(저장하지 않는 시연용 버튼)
            if let c = currentContainer {
                let seq = Action.sequence([
                    SequenceStep(action: .appOpen(bundleId: "com.apple.Safari")),
                    SequenceStep(action: .hotkey(Hotkey(key: "t", modifiers: [.cmd])), delayMs: 300),
                    SequenceStep(action: .text(TextInput(text: "zerodeck")), delayMs: 200),
                ])
                editorTarget = .edit(.button(DeckButton(title: "새 탭 검색", action: seq)), c)
            }
        case "profiles":
            showProfiles = true
        case "save":
            guard let profile = activeProfile else { return }
            edit { config in
                if let pageId = config.addPage(to: profile.id, name: "시험 페이지") {
                    let c = ItemContainer(profileId: profile.id, pageId: pageId)
                    config.place(.button(DeckButton(title: "시험 셸", icon: .symbol("terminal"),
                                                    style: ButtonStyle(colorIndex: 9),
                                                    action: .shell(command: "true", timeoutSec: 5))),
                                 atSlot: 2, in: c)
                }
            }
            await finishEditing()
            if let page = activeProfile?.pages.last { select(page: page) }
        case "stats":
            cancelEditing()
            showStats = true
        case "notifications":
            // 맥 상태 표시와 맥 알림 패널을 함께 켠 화면(자동 확인용)
            cancelEditing()
            showStats = true
            showNotifications = true
        case "settings":
            cancelEditing()
            showSettings = true
        case "layout":
            // 설정 화면의 "버튼 배치 편집"을 누른 것과 같은 처리
            cancelEditing()
            showSettings = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                self.beginLayoutEditing()
            }
        case "stats8":
            // 맥 상태 항목 8개를 모두 켠 화면(자동 확인용)
            cancelEditing()
            statSize = .small
            statEntries = StatItem.allCases.map { StatEntry(item: $0, on: true) }
            showStats = true
        case "stats7large":
            // 큰 아이콘, 항목 7개(줄마다 고르게 나뉘어 빈 칸이 없는지 확인용)
            cancelEditing()
            statSize = .large
            statEntries = StatItem.allCases.map { StatEntry(item: $0, on: $0 != .load) }
            showStats = true
        case "current":
            cancelEditing()
            selectCurrent()
        case "apps":
            cancelEditing()
            if let page = activeProfile?.pages.dropFirst().first { select(page: page) }
            showStats = true
        case "photo":
            // 시험용 그라데이션 이미지를 올리고 첫 페이지 첫 버튼 아이콘으로 지정
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400))
            let img = renderer.image { ctx in
                UIColor.systemTeal.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
                UIColor.systemPurple.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 150, y: 50, width: 300, height: 300))
            }
            guard let data = img.pngData(), let sha = await uploadImage(data),
                  let c = currentContainer, case .button(var b)? = visibleItems.first else { return }
            b.icon = .image(sha256: sha)
            edit { $0.replaceItem(.button(b), in: c) }
            await finishEditing()
        default:
            break
        }
    }
    #endif

    func connectionLost() {
        nowPlaying = nil
        live = nil
        macNotifications = nil
        notificationArrivals = NotificationArrivals()
        pendingNotificationsOpen = false
        systemStats = nil
        // 연결이 끊기면 원인 앱 표시(빨간 테두리)는 지웁니다.
        usage?.culprits = nil
        appliedUsage?.culprits = nil
    }

    // MARK: 상태와 이미지(M4)

    func sendSubscription() {
        guard isConnected else { return }
        // 경고 표시가 켜져 있으면 맥 상태 표시줄을 닫아 둔 동안에도 10초마다 받아, 위쪽 맥 상태 버튼에 경고를 표시합니다.
        let watch = showStats || statAlerts
        let interval = showStats ? theme.systemIntervalSec : max(theme.systemIntervalSec ?? 10, 10)
        let payload = SubscribePayload(system: watch, nowPlaying: true, systemIntervalSec: interval)
        Task { _ = try? await connection.request(.subscribe, payload, expecting: EmptyPayload.self) }
    }

    /// 맥에서 받은 이미지 프레임 저장 후 화면 갱신
    func assetArrived() {
        assetRevision += 1
    }

    func image(sha256: String) -> UIImage? {
        _ = assetRevision
        if let cached = imageCache.object(forKey: sha256 as NSString) { return cached }
        guard let data = assets.data(for: sha256), let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: sha256 as NSString)
        return image
    }

    func appIconImage(_ bundleId: String) -> UIImage? {
        guard let sha = appIconHashes[bundleId] else { return nil }
        return image(sha256: sha)
    }

    /// 설정과 재생 정보에 필요한 이미지 중 없는 것을 맥에 요청합니다.
    /// extraBundleIds: 아직 설정에 저장하지 않은 앱(편집 시트에서 막 고른 앱)
    func ensureAssets(extraBundleIds: Set<String> = []) async {
        guard isConnected else { return }
        var bundleIds = extraBundleIds
        var hashes = config.referencedImageHashes
        func visit(_ items: [DeckItem]) {
            for item in items {
                switch item {
                case .button(let b): if case .appIcon(let id) = b.icon { bundleIds.insert(id) }
                case .folder(let f):
                    if case .appIcon(let id) = f.icon { bundleIds.insert(id) }
                    visit(f.items)
                case .spacer: break
                }
            }
        }
        for profile in config.profiles { for page in profile.pages { visit(page.items) } }
        visit(currentItems)
        // 빈칸 채우기에 쓸 수 있는 앱 아이콘도 미리 받습니다(앞쪽 30개).
        for app in fillCandidates.prefix(30) { bundleIds.insert(app.bundleId) }
        if let id = frontApp?.bundleId { bundleIds.insert(id) }
        let unknownApps = bundleIds.filter { id in appIconHashes[id].map { !assets.contains($0) } ?? true }
        if !unknownApps.isEmpty,
           let reply = try? await connection.request(.appIconGet, AppIconGetPayload(bundleIds: unknownApps.sorted()),
                                                     expecting: AppIconInfoPayload.self) {
            for item in reply.payload.items { appIconHashes[item.bundleId] = item.sha256 }
            UserDefaults.standard.set(appIconHashes, forKey: Self.appIconHashesKey)
        }
        for id in bundleIds { if let sha = appIconHashes[id] { hashes.insert(sha) } }
        if let art = nowPlaying?.artworkSha256 { hashes.insert(art) }
        let missing = hashes.filter { !assets.contains($0) }
        if !missing.isEmpty {
            _ = try? await connection.request(.assetGet, HashListPayload(sha256: missing.sorted()),
                                              expecting: HashListPayload.self)
        }
        assetRevision += 1
    }

    /// 사진을 256px PNG로 줄여 맥에 올리고 해시를 돌려줍니다.
    func uploadImage(_ data: Data) async -> String? {
        guard let png = ImageResizer.squarePNG(from: data, size: 256), let sha = assets.store(png: png),
              let frame = try? AssetFrame.make(png: png) else {
            showToast("이미지를 처리하지 못했습니다.")
            return nil
        }
        connection.sendBinary(frame)
        do {
            let reply = try await connection.request(.assetPut, HashListPayload(sha256: [sha]), expecting: HashListPayload.self)
            guard reply.type == .assetStored else {
                showToast("맥에 이미지를 저장하지 못했습니다.")
                return nil
            }
            assetRevision += 1
            return sha
        } catch {
            showToast("맥에 이미지를 올리지 못했습니다.")
            return nil
        }
    }

    /// 버튼의 켜진 상태(켜짐 상태 실시간 표시가 있으면 그 값, 없으면 상태 연결 조건)
    func isLit(_ button: DeckButton) -> Bool {
        if liveSupported, let kind = button.live?.kind {
            switch kind {
            case .toggle(let t): return live?.toggles?.value(t) == true
            case .aiSessions(let source, let project):
                return live?.ai?.summary(source: source, project: project).state == .waiting
            case .command, .shortcut: break
            }
        }
        return isLit(button.stateBinding)
    }

    func isLit(_ binding: StateBinding?) -> Bool {
        switch binding {
        case .muted?: toggles?.muted == true
        case .playing?: nowPlaying?.isPlaying == true
        case .appRunning(let id)?: toggles?.runningApps.contains(id) == true
        case nil: false
        }
    }

    func refreshConfig() async {
        do {
            let reply = try await connection.request(.configGet, EmptyPayload(), expecting: DeckConfig.self)
            apply(config: reply.payload)
        } catch {
            showToast("설정을 받지 못했습니다.")
        }
    }

    func apply(config newConfig: DeckConfig) {
        config = newConfig
        ConfigCache.save(newConfig)
        // 아이패드에서 바꾸고 아직 맥에 올리지 못한 맥 상태 표시줄 값은 덮어쓰지 않습니다.
        if let display = newConfig.statusDisplay, !statusDirty {
            let key = Self.statusAppliedRevisionKey
            let applied = UserDefaults.standard.integer(forKey: key)
            if display.revision != applied {
                applyingShared = true
                statSize = display.size
                statEntries = StatusItemEntry.normalized(display.items)
                applyingShared = false
                UserDefaults.standard.set(display.revision, forKey: key)
            }
        }
        applySharedSettings(from: newConfig)
        Task { await ensureAssets() }
        if selectedPage == nil || !(activeProfile?.pages.contains { $0.id == selectedPageId } ?? false) {
            selectedPageId = activeProfile?.pages.first?.id
            openFolderId = nil
        }
    }

    func handleNotification(_ header: EnvelopeHeader, _ data: Data) {
        switch header.type {
        case .stateFrontApp:
            if let app = try? MessageCoder.decode(FrontApp.self, from: data).payload {
                frontApp = app
                // "현재 앱" 탭은 앞에 있는 앱이 바뀌면 그 앱의 버튼으로 바로 바뀝니다. 다른 페이지는 그대로 둡니다.
                if showingCurrent { appliedUsage = usage }
                Task { await ensureAssets() }
            }
        case .configChanged:
            if isEditing { return }
            if let v = try? MessageCoder.decode(ConfigVersionPayload.self, from: data).payload, v.version != config.version {
                Task { await refreshConfig() }
            }
        case .stateNowPlaying:
            let np = try? MessageCoder.decode(NowPlayingPayload.self, from: data).payload
            nowPlaying = (np?.title.isEmpty ?? true) ? nil : np
            if let art = nowPlaying?.artworkSha256, !assets.contains(art) {
                Task { _ = try? await connection.request(.assetGet, HashListPayload(sha256: [art]), expecting: HashListPayload.self) }
            }
        case .stateToggles:
            toggles = try? MessageCoder.decode(TogglesPayload.self, from: data).payload
        case .stateSystem:
            systemStats = try? MessageCoder.decode(SystemStatsPayload.self, from: data).payload
        case .stateUsage:
            if let u = try? MessageCoder.decode(UsagePayload.self, from: data).payload {
                usage = u
                if appliedUsage == nil { appliedUsage = u }
                Task { await ensureAssets() }
            }
        case .stateLive:
            if let payload = try? MessageCoder.decode(LivePayload.self, from: data).payload {
                live = payload
                pruneDismissedWaiting()
            }
        case .notificationsSnapshot:
            if let payload = try? MessageCoder.decode(NotificationsSnapshotPayload.self, from: data).payload {
                applyMacNotifications(payload)
            }
        case .statePermissions:
            permissions = try? MessageCoder.decode(PermissionsPayload.self, from: data).payload
            if permissions?.accessibility == true { permissionBannerDismissed = false }
        default:
            break
        }
    }

    /// 페이지 목록은 늘 기본 프로필을 씁니다. 앱별 버튼은 "현재 앱" 탭에서 보여 줍니다.
    var activeProfile: Profile? { config.defaultProfile }

    var currentTabTitle: String { frontApp?.name ?? "현재 앱" }

    /// "현재 앱" 탭의 버튼(앞에 있는 앱에 맞춘 버튼과 자주 쓰는 앱)
    /// 원인 앱은 화면에 반영한 점수(appliedUsage)를 기다리지 않고 맥이 보낸 최신 값을 바로 씁니다.
    /// 이용 패턴 맞춤을 꺼도 원인 앱은 표시합니다. 예전 맥 에이전트는 값을 보내지 않아 표시하지 않습니다.
    var currentItems: [DeckItem] {
        var shown: UsagePayload? = personalize ? appliedUsage : nil
        if let culprits = culprits, !culprits.isEmpty {
            if shown == nil { shown = UsagePayload() }
            shown?.culprits = culprits
        } else {
            shown?.culprits = nil
        }
        return Personalizer.currentItems(config: config, frontBundleId: frontApp?.bundleId,
                                         usage: shown, personalize: personalize)
    }

    /// 지금 표시할 원인 앱(시스템 주의 단계)
    var culprits: [CulpritApp]? { isConnected ? usage?.culprits : nil }

    /// 이 항목이 원인 앱 바로가기이면 원인 앱 정보
    func culprit(for item: DeckItem) -> CulpritApp? {
        guard showingCurrent, !isEditing else { return nil }
        return Personalizer.culprit(for: item, in: culprits)
    }

    /// "현재 앱" 탭이 기본 묶음(앱별 기본 묶음 또는 기본 단축키)을 보여 주는지.
    /// 기본 묶음은 한 화면에 모두 보여야 하므로 버튼 크기를 최소 크기까지 줄여 맞춥니다.
    var showingBuiltInSet: Bool {
        showingCurrent && openFolderId == nil && !isEditing
            && !Personalizer.hasUserProfile(config: config, frontBundleId: frontApp?.bundleId)
    }

    /// 빈칸을 앱으로 채울 화면인지: 편집 중이 아니고, "현재 앱" 탭이거나 앱 바로가기 위주 페이지
    func fillsEmptySlots(_ items: [DeckItem]) -> Bool {
        guard personalize, !isEditing, openFolderId == nil else { return false }
        return showingCurrent || Personalizer.isAppPage(items)
    }

    /// 빈칸 채울 후보(이용 점수 순, 설정의 앱, 맥 기본 앱)
    var fillCandidates: [(bundleId: String, name: String)] {
        let all = Personalizer.fillCandidates(config: config, usage: appliedUsage)
        // "현재 앱" 탭에서는 지금 앞에 있는 앱 자신은 넣지 않습니다.
        guard showingCurrent, let front = frontApp?.bundleId else { return all }
        return all.filter { $0.bundleId != front }
    }

    func selectCurrent() {
        showingCurrent = true
        openFolderId = nil
        appliedUsage = usage
    }

    /// 지금 화면에 보이는 항목 목록의 위치
    var currentContainer: ItemContainer? {
        if showingCurrent { return nil }
        guard let profile = activeProfile, let page = selectedPage else { return nil }
        return ItemContainer(profileId: profile.id, pageId: page.id, folderId: openFolderId)
    }

    func selectProfile(_ id: UUID?) {
        profileOverrideId = id
        selectedPageId = activeProfile?.pages.first?.id
        openFolderId = nil
    }

    var selectedPage: Page? {
        guard let profile = activeProfile else { return nil }
        return profile.pages.first { $0.id == selectedPageId } ?? profile.pages.first
    }

    var openFolder: Folder? {
        guard let id = openFolderId, let page = selectedPage else { return nil }
        for item in page.items {
            if case .folder(let f) = item, f.id == id { return f }
        }
        return nil
    }

    /// 현재 화면에 보일 항목(폴더가 열려 있으면 폴더 안 항목)
    var visibleItems: [DeckItem] {
        if showingCurrent && !isEditing { return currentItems }
        let items = openFolder?.items ?? selectedPage?.items ?? []
        // 편집하지 않을 때는 앱 바로가기를 자주 쓰는 순서로 보여 줍니다(저장된 순서는 바꾸지 않음).
        if personalize, !isEditing, let u = appliedUsage { return Personalizer.orderApps(items, usage: u) }
        return items
    }

    func select(page: Page) {
        showingCurrent = false
        appliedUsage = usage
        selectedPageId = page.id
        openFolderId = nil
    }

    /// - Parameter fromPinned: 고정 버튼은 편집 중에도 설정 화면 대신 그대로 실행합니다.
    func tap(_ item: DeckItem, fromPinned: Bool = false) {
        if isEditing, !fromPinned, let container = currentContainer {
            switch item {
            case .folder(let f) where container.folderId == nil:
                openFolderId = f.id
            case .button, .folder:
                editorTarget = .edit(item, container)
            case .spacer:
                break
            }
            return
        }
        if tapSound { AudioServicesPlaySystemSound(1104) }
        switch item {
        case .folder(let f):
            openFolderId = f.id
        case .button(let b):
            if case .page(let pageId) = b.action {
                selectedPageId = pageId
                openFolderId = nil
                return
            }
            guard isConnected else {
                showToast("맥에 연결되지 않았습니다.")
                return
            }
            if pressLive(b) { return }
            run(b)
        case .spacer:
            break
        }
    }

    func run(_ button: DeckButton) {
        Task {
            do {
                let reply = try await connection.request(.actionRun,
                                                         ActionRunPayload(buttonId: button.id, action: button.action),
                                                         expecting: ActionResultPayload.self)
                if !reply.payload.ok {
                    let code = reply.payload.errorCode
                    if code == .permissionAccessibility {
                        permissions = PermissionsPayload(accessibility: false)
                        permissionBannerDismissed = false
                    }
                    // 권한 오류는 원인이 분명한 안내 문구를, 그 밖에는 맥이 보낸 상세 내용을 보여 줍니다.
                    let message = code.map { [.permissionAccessibility, .permission, .busy, .activateTimeout, .timeout].contains($0) } == true
                        ? code?.userMessage : (reply.payload.message ?? code?.userMessage)
                    markFailed(button.id, message ?? "실행하지 못했습니다.")
                }
            } catch ClientError.server(let code, let message) {
                markFailed(button.id, message ?? code.userMessage)
            } catch {
                markFailed(button.id, "맥에서 응답이 없습니다.")
            }
        }
    }

    // MARK: 실시간 표시(맥 에이전트 1.0.17 이상)

    /// AI 작업 상태와 켜짐 상태 버튼을 처리합니다. 처리했으면 true(명령, 단축어 결과 버튼은 보통 동작을 실행).
    func pressLive(_ button: DeckButton) -> Bool {
        guard liveSupported, let kind = button.live?.kind else { return false }
        switch kind {
        case .command, .shortcut:
            return false
        case .aiSessions:
            // 확인 대기 > 작업 중 > 쉬는 중 순서로 고른 세션의 앱(터미널, naby)을 맥에서 앞으로 가져옵니다. 응답은 터미널에서 합니다.
            break
        case .toggle(let t):
            if !t.isSettable { return false }
        }
        Task {
            do {
                let reply = try await connection.request(.livePress, LiveButtonPayload(buttonId: button.id),
                                                         expecting: ActionResultPayload.self)
                if !reply.payload.ok { markFailed(button.id, reply.payload.message ?? "실행하지 못했습니다.") }
            } catch ClientError.server(let code, let message) {
                markFailed(button.id, message ?? code.userMessage)
            } catch {
                markFailed(button.id, "맥에서 응답이 없습니다.")
            }
        }
        return true
    }

    /// 명령, 단축어 결과를 지금 새로 고칩니다.
    func refreshLive(_ button: DeckButton) {
        guard liveSupported else { return }
        Task { _ = try? await connection.request(.liveRefresh, LiveButtonPayload(buttonId: button.id), expecting: EmptyPayload.self) }
    }

    /// 명령, 단축어 결과(없으면 nil)
    func liveValue(_ button: DeckButton) -> LiveValue? {
        live?.values[button.id.uuidString]
    }

    /// 위쪽 알림에 보여 줄 확인 대기 세션(먼저 기다린 순). 닫은 대기는 빼고, 세션이 대기에서 벗어나면 저절로 사라집니다.
    var waitingSessions: [AISession] {
        #if DEBUG
        let available = Self.previewWaiting || (liveSupported && isConnected)
        #else
        let available = liveSupported && isConnected
        #endif
        guard available else { return [] }
        return (live?.ai?.waitingSessions ?? []).filter { !dismissedWaiting.contains(Self.waitingKey($0)) }
    }

    /// 확인 대기 한 번을 나타내는 값(같은 세션이 다시 대기에 들어가면 새 알림)
    static func waitingKey(_ session: AISession) -> String {
        "\(session.id)|\(session.statusSince?.timeIntervalSince1970 ?? 0)"
    }

    /// x 버튼이나 위로 밀기로 이번 확인 대기 알림만 닫습니다.
    func dismissWaiting(_ session: AISession) {
        dismissedWaiting.insert(Self.waitingKey(session))
    }

    /// 대기에서 벗어난 세션의 닫힘 기록은 지웁니다.
    private func pruneDismissedWaiting() {
        guard !dismissedWaiting.isEmpty else { return }
        let current = Set((live?.ai?.waitingSessions ?? []).map(Self.waitingKey))
        dismissedWaiting.formIntersection(current)
    }

    /// 확인 대기 알림의 "<앱 이름> 열기": 세션을 띄운 앱을 맥에서 앞으로 가져옵니다.
    func focusSession(_ session: AISession) {
        guard liveSupported else { return }
        Task {
            do {
                let reply = try await connection.request(.liveFocus, LiveFocusPayload(sessionId: session.id),
                                                         expecting: ActionResultPayload.self)
                if !reply.payload.ok { showToast(reply.payload.message ?? "앱을 앞으로 가져오지 못했습니다.") }
            } catch ClientError.server(_, let message) {
                showToast(message ?? "앱을 앞으로 가져오지 못했습니다.")
            } catch {
                showToast("맥에서 응답이 없습니다.")
            }
        }
    }

    // MARK: 편집

    /// 설정 화면의 "버튼 배치 편집": 설정을 닫고 편집 상태로 들어갑니다.
    func beginLayoutEditing() {
        guard isConnected else {
            showToast("맥에 연결된 상태에서만 버튼 배치를 바꿀 수 있습니다.")
            return
        }
        showSettings = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            self.beginEditing()
            if self.isEditing {
                self.showToast("버튼을 길게 눌러 원하는 칸으로 끌어 놓은 뒤 위쪽 \"완료\"를 누르면 맥에 저장합니다.")
            }
        }
    }

    func beginEditing() {
        // 이미 편집 중이거나 저장 중이면 다시 시작하지 않습니다(저장 중 스냅샷이 섞이는 것 방지).
        guard !isEditing, !isSaving else { return }
        guard isConnected else {
            showToast("맥에 연결된 상태에서만 편집할 수 있습니다.")
            return
        }
        editSnapshot = config
        hasUnsavedChanges = false
        // "현재 앱" 탭은 자동으로 구성되므로 편집은 원래 페이지에서 합니다.
        showingCurrent = false
        isEditing = true
        Task { await loadCatalog() }
    }

    func edit(_ change: (inout DeckConfig) -> Void) {
        change(&config)
        hasUnsavedChanges = true
    }

    func cancelEditing() {
        if let editSnapshot { config = editSnapshot }
        editSnapshot = nil
        hasUnsavedChanges = false
        isEditing = false
        editorTarget = nil
        fixSelection()
        resumeSharedSettingsUpload()
    }

    /// 편집 완료: 맥에 저장합니다(baseVersion 충돌 검사).
    func finishEditing() async {
        guard hasUnsavedChanges, let base = editSnapshot?.version else {
            isEditing = false
            editSnapshot = nil
            return
        }
        do {
            try config.validate()
        } catch {
            showToast("설정이 올바르지 않습니다: \(error)")
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let reply = try await connection.request(.configSave, ConfigSavePayload(baseVersion: base, config: config),
                                                     expecting: ConfigVersionPayload.self)
            config.version = reply.payload.version
            ConfigCache.save(config)
            hasUnsavedChanges = false
            editSnapshot = nil
            isEditing = false
            showToast("맥에 저장했습니다.")
            await ensureAssets()
            resumeSharedSettingsUpload()
        } catch ClientError.server(.conflict, _) {
            showToast(ErrorCode.conflict.userMessage)
            hasUnsavedChanges = false
            editSnapshot = nil
            isEditing = false
            await refreshConfig()
        } catch ClientError.server(let code, let message) {
            showToast(message ?? code.userMessage)
        } catch {
            showToast("맥에 저장하지 못했습니다. 연결을 확인해 주세요.")
        }
    }

    // MARK: 화면 설정 공유(맥 에이전트 1.0.16 이상)

    static let statusAppliedRevisionKey = "statusDisplay.appliedRevision"

    /// 맥 에이전트가 화면 설정 공유(ipadSettings)를 지원하는지. 예전 에이전트(1.0.15 이하)면 기기 값만 씁니다.
    private(set) var sharedSettingsSupported = false
    /// 맥 에이전트가 실시간 표시 버튼을 지원하는지(1.0.17 이상, auth.ok features의 "liveButtons")
    private(set) var liveSupported = false
    /// 실시간 표시 값(명령 결과, AI 작업 상태, 켜짐 상태)
    var live: LivePayload?

    // MARK: 맥 알림(auth.ok features의 "macNotifications")

    /// 맥 에이전트가 맥 알림 목록을 지원하는지
    private(set) var macNotificationsSupported = false
    /// 알림 카드용 앱 아이콘을 이미 요청한 번들 ID(맥이 아이콘을 못 주는 앱을 거듭 요청하지 않음)
    @ObservationIgnored var requestedNotificationIconIds: Set<String> = []
    /// 맥 알림을 앱별로 묶어 보일지(기기에 저장)
    var groupMacNotifications: Bool = UserDefaults.standard.object(forKey: "groupMacNotifications") as? Bool ?? true {
        didSet { UserDefaults.standard.set(groupMacNotifications, forKey: "groupMacNotifications") }
    }
    /// 새 맥 알림이 오면 닫아 둔 알림 화면을 자동으로 열지(기기에 저장, 기본 켬)
    var autoShowNotifications: Bool = UserDefaults.standard.object(forKey: "autoShowMacNotifications") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoShowNotifications, forKey: "autoShowMacNotifications")
            if !autoShowNotifications { pendingNotificationsOpen = false }
        }
    }
    /// 이번 연결에서 새로 온 알림을 가려내는 기록
    @ObservationIgnored var notificationArrivals = NotificationArrivals()
    /// 편집 중이거나 다른 창이 떠 있어 미뤄 둔 자동 열기
    @ObservationIgnored var pendingNotificationsOpen = false
    /// 맥이 보낸 알림 목록(최신순)
    var macNotifications: NotificationsSnapshotPayload?
    /// 아이패드 목록에서만 지운 알림(기기에 저장, 맥 알림 센터에는 영향 없음)
    var clearedNotifications = ClearedNotifications(
        keys: UserDefaults.standard.stringArray(forKey: "clearedMacNotifications") ?? [])
    /// 맥 알림 패널을 켜 둔 상태(사용자가 고른 값, 기기에 저장). 연결이 끊기면 패널만 숨기고 이 값은 그대로 둡니다.
    var showNotifications: Bool = UserDefaults.standard.bool(forKey: "showMacNotifications") {
        didSet {
            if showNotifications != oldValue { UserDefaults.standard.set(showNotifications, forKey: "showMacNotifications") }
        }
    }
    /// 맥 알림 패널(또는 좁은 화면의 시트)을 지금 보여 주는지
    var notificationsVisible: Bool {
        #if DEBUG
        if Self.previewNotificationsPanel { return showNotifications }
        #endif
        return showNotifications && isConnected && macNotificationsSupported
    }
    /// 알림 목록을 열어 이미 본 알림(안 읽은 개수 배지용)
    var seenNotificationIds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "seenMacNotifications") ?? [])
    /// 닫은 확인 대기 알림(세션 ID와 대기 시작 시각). 앱을 다시 켜도 나타나지 않게 기기에 저장
    private var dismissedWaiting: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "dismissedWaiting") ?? []) {
        didSet {
            if dismissedWaiting != oldValue { UserDefaults.standard.set(Array(dismissedWaiting), forKey: "dismissedWaiting") }
        }
    }
    /// 맥에서 받은 값을 화면 설정에 넣는 중(이때 바뀐 값은 맥으로 다시 올리지 않음)
    @ObservationIgnored private var applyingShared = false
    /// 아이패드에서 바꾸고 아직 맥에 올리지 못한 항목
    @ObservationIgnored private var dirtySettingKeys: Set<IPadSettingKey> = []
    /// 아이패드에서 바꾸고 아직 맥에 올리지 못한 맥 상태 표시줄(크기, 항목)
    @ObservationIgnored private var statusDirty = false
    /// 연결 직후 한 번: 맥에 비어 있는 공유 설정을 이 아이패드 값으로 채웁니다.
    @ObservationIgnored private var pendingSettingsMigration = false
    @ObservationIgnored private var settingsUploadTask: Task<Void, Never>?
    @ObservationIgnored private var settingsUploading = false

    /// 지금 이 아이패드의 화면 설정 값
    var localSettingsValues: IPadSettingsValues {
        var v = IPadSettingsValues()
        v.theme = theme.rawValue
        v.buttonLook = buttonLook.rawValue
        v.buttonSide = preferredButtonSide
        v.tapSound = tapSound
        v.showPinnedBar = showPinnedBar
        v.keepAwake = keepAwake
        v.nowPlayingVisibility = nowPlayingVisibility.rawValue
        v.statAlerts = statAlerts
        v.statThresholds = statThresholds
        v.personalize = personalize
        v.sidebarExpanded = sidebarExpanded
        v.pinnedButtonSide = pinnedButtonSide
        return v
    }

    private func localSettingChanged(_ key: IPadSettingKey) {
        guard !applyingShared else { return }
        dirtySettingKeys.insert(key)
        scheduleSharedSettingsUpload()
    }

    private func localStatusChanged() {
        guard !applyingShared else { return }
        statusDirty = true
        scheduleSharedSettingsUpload()
    }

    /// 맥 공유 설정을 화면 설정에 넣습니다. 기기 값(UserDefaults)도 함께 바뀌어 연결이 끊겨도 같은 값을 씁니다.
    private func applySharedSettings(from cfg: DeckConfig) {
        guard sharedSettingsSupported, let shared = cfg.ipadSettings else { return }
        let current = localSettingsValues
        let target = shared.applied(to: current, except: dirtySettingKeys)
        guard target != current else { return }
        applyingShared = true
        defer { applyingShared = false }
        if let t = DeckTheme(rawValue: target.theme), t != theme { theme = t }
        if let b = ButtonLook(rawValue: target.buttonLook), b != buttonLook { buttonLook = b }
        if target.buttonSide != preferredButtonSide { preferredButtonSide = target.buttonSide }
        if target.tapSound != tapSound { tapSound = target.tapSound }
        if target.showPinnedBar != showPinnedBar { showPinnedBar = target.showPinnedBar }
        if target.keepAwake != keepAwake { keepAwake = target.keepAwake }
        if let n = NowPlayingVisibility(rawValue: target.nowPlayingVisibility), n != nowPlayingVisibility { nowPlayingVisibility = n }
        if target.statAlerts != statAlerts { statAlerts = target.statAlerts }
        if target.statThresholds != statThresholds { statThresholds = target.statThresholds }
        if target.personalize != personalize { personalize = target.personalize }
        if target.sidebarExpanded != sidebarExpanded { sidebarExpanded = target.sidebarExpanded }
        if target.pinnedButtonSide != pinnedButtonSide { pinnedButtonSide = target.pinnedButtonSide }
    }

    /// 설정 화면에서 값을 바꾸면 잠시 모았다가(슬라이더, 단계 버튼) 맥에 올립니다.
    private func scheduleSharedSettingsUpload() {
        guard sharedSettingsSupported, isConnected else { return }
        settingsUploadTask?.cancel()
        settingsUploadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.uploadSharedSettings()
        }
    }

    /// 편집이나 다른 저장이 끝난 뒤 남은 공유 설정을 올립니다.
    private func resumeSharedSettingsUpload() {
        if pendingSettingsMigration || !dirtySettingKeys.isEmpty || statusDirty { scheduleSharedSettingsUpload() }
    }

    /// 바뀐 화면 설정(또는 첫 연결 이전 값)을 맥 공유 설정에 저장합니다. 겹쳐 저장되면 최신 설정을 받아 다시 시도합니다.
    func uploadSharedSettings() async {
        guard sharedSettingsSupported, isConnected else { return }
        // 버튼 편집 중에는 편집 내용이 섞이지 않도록 편집이 끝난 뒤 올립니다.
        guard !isEditing, !isSaving, !settingsUploading else {
            if !isEditing {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(1))
                    self?.resumeSharedSettingsUpload()
                }
            }
            return
        }
        settingsUploading = true
        isSaving = true
        defer {
            settingsUploading = false
            isSaving = false
        }
        for _ in 0..<3 {
            let keys = dirtySettingKeys
            let wasStatusDirty = statusDirty
            let local = localSettingsValues
            let localStatus = (size: statSize, items: statEntries)
            let baseStatus = config.statusDisplay
            guard let next = IPadSettingsSync.upload(base: config, local: local, changedKeys: keys,
                                                     status: wasStatusDirty ? localStatus : nil,
                                                     localStatus: localStatus, migration: pendingSettingsMigration) else {
                // 올릴 것이 없으면(맥에 이미 값이 있음) 맥 값을 따릅니다.
                pendingSettingsMigration = false
                dirtySettingKeys.subtract(keys)
                if wasStatusDirty { statusDirty = false }
                applySharedSettings(from: config)
                return
            }
            do {
                let reply = try await connection.request(.configSave, ConfigSavePayload(baseVersion: config.version, config: next),
                                                         expecting: ConfigVersionPayload.self)
                var saved = next
                saved.version = reply.payload.version
                config = saved
                ConfigCache.save(saved)
                pendingSettingsMigration = false
                // 올리는 동안 다시 바뀐 항목은 남겨 두고 다음에 올립니다.
                let changedAgain = localSettingsValues.differingKeys(from: local)
                dirtySettingKeys.subtract(keys.subtracting(changedAgain))
                if let display = saved.statusDisplay, display != baseStatus {
                    // 이 아이패드가 올린 맥 상태 표시줄 값은 이미 화면에 있으므로 다시 적용하지 않습니다.
                    UserDefaults.standard.set(display.revision, forKey: Self.statusAppliedRevisionKey)
                }
                if wasStatusDirty, statSize == localStatus.size, statEntries == localStatus.items { statusDirty = false }
                applySharedSettings(from: saved)
                if !dirtySettingKeys.isEmpty || statusDirty { scheduleSharedSettingsUpload() }
                return
            } catch ClientError.server(.conflict, _) {
                // 다른 기기나 Claude Code가 먼저 저장했습니다. 최신 설정을 받아 다시 시도합니다.
                guard let latest = try? await connection.request(.configGet, EmptyPayload(), expecting: DeckConfig.self) else { return }
                apply(config: latest.payload)
            } catch {
                // 연결 문제: 바뀐 항목은 남겨 두고 다음 연결 때 올립니다.
                return
            }
        }
    }

    // MARK: 고정 버튼

    /// 버튼을 화면 아래 고정 버튼에 추가합니다. 편집 중이면 "완료" 때 저장하고, 아니면 바로 맥에 저장합니다.
    func pin(_ button: DeckButton) {
        guard config.pinned.count < DeckConfig.maxPinned else {
            showToast("고정 버튼은 \(DeckConfig.maxPinned)개까지 둘 수 있습니다.")
            return
        }
        changePinned { _ = $0.pin(button) }
    }

    func unpin(_ button: DeckButton) {
        changePinned { config in
            for p in config.pinned where p.id == button.id || p.action == button.action { config.unpin(id: p.id) }
        }
    }

    func movePinned(from: IndexSet, to: Int) {
        changePinned { $0.pinned.move(fromOffsets: from, toOffset: to) }
    }

    private func changePinned(_ change: @escaping (inout DeckConfig) -> Void) {
        if isEditing {
            edit(change)
            return
        }
        guard isConnected, !isSaving else {
            showToast("맥에 연결된 상태에서만 고정 버튼을 바꿀 수 있습니다.")
            return
        }
        var next = config
        change(&next)
        let base = config.version
        isSaving = true
        Task { @MainActor in
            defer { self.isSaving = false }
            do {
                let reply = try await self.connection.request(.configSave, ConfigSavePayload(baseVersion: base, config: next),
                                                              expecting: ConfigVersionPayload.self)
                next.version = reply.payload.version
                self.config = next
                ConfigCache.save(next)
                self.showToast("고정 버튼을 바꿨습니다.")
                self.resumeSharedSettingsUpload()
            } catch ClientError.server(.conflict, _) {
                self.showToast(ErrorCode.conflict.userMessage)
                await self.refreshConfig()
            } catch {
                self.showToast("맥에 저장하지 못했습니다. 연결을 확인해 주세요.")
            }
        }
    }

    func loadCatalog() async {
        if let apps = try? await connection.request(.appsList, EmptyPayload(), expecting: AppsListPayload.self) {
            catalogApps = apps.payload.apps
        }
        if let list = try? await connection.request(.shortcutsList, EmptyPayload(), expecting: ShortcutsListPayload.self) {
            catalogShortcuts = list.payload.names
        }
    }

    func appName(_ bundleId: String) -> String {
        catalogApps.first { $0.bundleId == bundleId }?.name ?? bundleId
    }

    /// 프로필이나 페이지가 지워졌을 때 선택을 바로잡습니다.
    func fixSelection() {
        if let id = profileOverrideId, !config.profiles.contains(where: { $0.id == id }) { profileOverrideId = nil }
        if !(activeProfile?.pages.contains { $0.id == selectedPageId } ?? false) {
            selectedPageId = activeProfile?.pages.first?.id
            openFolderId = nil
        }
        if openFolderId != nil, openFolder == nil { openFolderId = nil }
    }

    /// 저장하지 않고 동작만 시험 실행
    func testRun(_ action: Action) {
        run(DeckButton(title: "", action: action))
    }

    func markFailed(_ id: UUID, _ message: String) {
        failedButtonId = id
        showToast(message)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if failedButtonId == id { failedButtonId = nil }
        }
    }

    func showToast(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if toast == message { toast = nil }
        }
    }
}

/// 버튼 설정 시트 대상
enum EditorTarget: Identifiable {
    case new(slot: Int, ItemContainer)
    case edit(DeckItem, ItemContainer)

    var id: String {
        switch self {
        case .new(let slot, let c): "new-\(slot)-\(c.folderId?.uuidString ?? c.pageId.uuidString)"
        case .edit(let item, _): item.id.uuidString
        }
    }

    var container: ItemContainer {
        switch self {
        case .new(_, let c), .edit(_, let c): c
        }
    }
}
