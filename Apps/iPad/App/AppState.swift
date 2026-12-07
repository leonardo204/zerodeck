import Foundation
import Observation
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
    var keepAwake = true
    var preferredButtonSide: Double = 120

    init(config: DeckConfig = ConfigCache.load() ?? DefaultConfig.make()) {
        self.config = config
        self.selectedPageId = config.defaultProfile?.pages.first?.id
        connection.app = self
    }

    var isConnected: Bool { connection.isConnected }

    // MARK: 연결 이벤트

    func connected(_ ok: AuthOkPayload) {
        frontApp = ok.frontApp
        if ok.configVersion != config.version || ConfigCache.load() == nil {
            Task { await refreshConfig() }
        }
    }

    func connectionLost() {
        nowPlaying = nil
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
        if selectedPage == nil || !(activeProfile?.pages.contains { $0.id == selectedPageId } ?? false) {
            selectedPageId = activeProfile?.pages.first?.id
            openFolderId = nil
        }
    }

    func handleNotification(_ header: EnvelopeHeader, _ data: Data) {
        switch header.type {
        case .stateFrontApp:
            if let app = try? MessageCoder.decode(FrontApp.self, from: data).payload {
                let before = activeProfile?.id
                frontApp = app
                if activeProfile?.id != before {
                    selectedPageId = activeProfile?.pages.first?.id
                    openFolderId = nil
                }
            }
        case .configChanged:
            if let v = try? MessageCoder.decode(ConfigVersionPayload.self, from: data).payload, v.version != config.version {
                Task { await refreshConfig() }
            }
        case .stateNowPlaying:
            nowPlaying = try? MessageCoder.decode(NowPlayingPayload.self, from: data).payload
        default:
            break
        }
    }

    var activeProfile: Profile? {
        config.profile(forFrontApp: frontApp?.bundleId)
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
        openFolder?.items ?? selectedPage?.items ?? []
    }

    func select(page: Page) {
        selectedPageId = page.id
        openFolderId = nil
    }

    func tap(_ item: DeckItem) {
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
