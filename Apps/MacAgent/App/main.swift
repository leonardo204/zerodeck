import Foundation
import ZeroDeckKit

if CommandLine.arguments.contains("--mcp") {
    Task.detached(priority: .userInitiated) {
        await MCPStdioBridge.run()
        exit(0)
    }
    dispatchMain()
} else {
    AgentApp.main()
}
