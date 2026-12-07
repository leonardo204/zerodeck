import SwiftUI
import ZeroDeckKit

@main
struct AgentApp: App {
    @State private var model = AgentModel()

    var body: some Scene {
        MenuBarExtra {
            StatusMenuView()
                .environment(model)
        } label: {
            Image(model.menuBarImageName)
                .accessibilityLabel("zerodeck Agent")
        }
        .menuBarExtraStyle(.window)
    }
}
