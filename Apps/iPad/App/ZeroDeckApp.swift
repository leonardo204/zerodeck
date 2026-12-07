import SwiftUI
import ZeroDeckKit

@main
struct ZeroDeckApp: App {
    @State private var state = AppState()

    var body: some Scene {
        WindowGroup {
            DeckRootView()
                .environment(state)
                .preferredColorScheme(.dark)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = state.keepAwake }
        }
    }
}
