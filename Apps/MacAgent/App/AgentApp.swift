import AppKit
import SwiftUI
import ZeroDeckKit

/// 서버는 메뉴 막대 화면 구성과 상관없이 앱 실행이 끝나면 바로 시작합니다.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var model = AgentModel()
    lazy var updater = UpdateChecker()

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = model
        updater.startAutoCheck()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.controller.stop()
    }
}

struct AgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            StatusMenuView()
                .environment(delegate.model)
                .environment(delegate.updater)
        } label: {
            Image(delegate.model.menuBarImageName)
                .accessibilityLabel("zerodeck Agent")
        }
        .menuBarExtraStyle(.window)
    }
}
