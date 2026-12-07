import Foundation
import Observation
import ZeroDeckKit

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case connected(macName: String)

    var label: String {
        switch self {
        case .disconnected: "연결 안 됨"
        case .connecting: "연결 중"
        case .connected(let name): name
        }
    }
}

/// 화면 상태와 설정 사본. M1에서 ConnectionManager가 연결 상태와 설정을 채웁니다.
@MainActor
@Observable
final class AppState {
    var config: DeckConfig
    var status: ConnectionStatus = .disconnected
    var frontApp: FrontApp?
    var nowPlaying: NowPlayingPayload?
    var selectedPageId: UUID?
    var openFolderId: UUID?
    var isEditing = false
    var toast: String?
    var keepAwake = true
    var preferredButtonSide: Double = 120

    init(config: DeckConfig = DefaultConfig.make()) {
        self.config = config
        self.selectedPageId = config.defaultProfile?.pages.first?.id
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
            guard case .connected = status else {
                showToast("맥에 연결되지 않았습니다.")
                return
            }
            // M1: ConnectionManager.run(action:)
        case .spacer:
            break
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
