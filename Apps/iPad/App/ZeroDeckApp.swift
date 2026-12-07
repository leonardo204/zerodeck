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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { state.connection.resume() }
        }
    }
}
