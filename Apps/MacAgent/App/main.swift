import Foundation
import ZeroDeckKit

let arguments = CommandLine.arguments
if arguments.contains("--mcp") {
    Task.detached(priority: .userInitiated) {
        await MCPStdioBridge.run()
        exit(0)
    }
    dispatchMain()
} else if arguments.contains("--hook") {
    // 예전 개발 버전이 Claude Code 설정에 넣은 훅이 남아 있어도 화면을 띄우지 않고 바로 끝내 터미널 확인이 늦어지지 않게 합니다.
    exit(0)
} else {
    AgentApp.main()
}
