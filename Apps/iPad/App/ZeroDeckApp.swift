import SwiftUI
import ZeroDeckKit

@main
struct ZeroDeckApp: App {
    @State private var state = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DeckRootView()
                .environment(state)
                .preferredColorScheme(.dark)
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
