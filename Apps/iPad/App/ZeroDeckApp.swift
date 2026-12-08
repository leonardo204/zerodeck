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
                    state.applyIdleTimer()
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
            switch phase {
            case .active:
                state.connection.resume()
                // 앱이 다시 앞으로 오면 자동 잠금 끄기를 다시 적용합니다. iPadOS는 앱이 뒤로 갔다 오면
                // 이 값을 지키지 않는 경우가 있어, 예전에는 화면이 어두워졌다가 손을 대면 다시 밝아졌습니다.
                // 활성화 직후에는 값이 무시되는 경우가 있어 잠시 뒤 한 번 더 적용합니다.
                state.applyIdleTimer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { state.applyIdleTimer() }
            case .background:
                // 뒤로 가면 원래대로(자동 잠금 켜짐) 돌려 다른 앱과 잠금 화면에 영향을 주지 않습니다.
                UIApplication.shared.isIdleTimerDisabled = false
            default:
                break
            }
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
