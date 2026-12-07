import SwiftUI
import ZeroDeckKit

@main
struct ZeroDeckApp: App {
    @State private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ThemedRoot()
                .environment(state)
                .preferredColorScheme(state.theme.colorScheme)
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = state.keepAwake
                    state.connection.start()
                }
                // 카메라 앱으로 맥의 페어링 QR 코드를 비추면 zerodeck:// 주소로 앱이 열립니다.
                .onOpenURL { url in
                    if url.scheme?.lowercased() == PairingLink.scheme {
                        state.connection.pair(withLinkString: url.absoluteString)
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { state.connection.resume() }
        }
    }
}

/// 고른 테마와 아이패드의 밝은 화면, 어두운 화면 설정으로 화면 색을 정합니다.
private struct ThemedRoot: View {
    @Environment(AppState.self) private var state
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = state.theme.style(for: scheme)
        DeckRootView()
            .environment(\.deckStyle, style)
            // 저전력 테마: 화면 전환 움직임을 끕니다.
            .transaction { t in
                if style.reduceEffects { t.animation = nil; t.disablesAnimations = true }
            }
    }
}
