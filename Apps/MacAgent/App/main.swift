import Foundation
import ZeroDeckKit

let arguments = CommandLine.arguments
if arguments.contains("--mcp") {
    Task.detached(priority: .userInitiated) {
        await MCPStdioBridge.run()
        exit(0)
    }
    dispatchMain()
} else if let index = arguments.firstIndex(of: "--hook") {
    // Claude Code 훅(화면 없이 실행). 표준 출력에는 결정 JSON 한 줄만 쓰고, 결정이 없으면 아무것도 쓰지 않습니다.
    let name = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
    guard name == "permission-request" else {
        FileHandle.standardError.write(Data("zerodeck hook: 알 수 없는 훅입니다: \(name)\n".utf8))
        exit(0)
    }
    let input = FileHandle.standardInput.readDataToEndOfFile()
    Task.detached(priority: .userInitiated) {
        if let line = await PermissionHookClient.run(input: input) {
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }
        exit(0)
    }
    dispatchMain()
} else {
    AgentApp.main()
}
