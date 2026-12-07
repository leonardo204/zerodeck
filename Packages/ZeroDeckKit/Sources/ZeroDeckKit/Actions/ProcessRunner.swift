#if os(macOS)
import Foundation

/// 외부 명령 실행(셸, 단축어, osascript). 제한 시간이나 작업 취소 시 프로세스를 종료합니다.
public enum ProcessRunner {
    public struct Output: Sendable {
        public var status: Int32
        public var stdout: String
        public var stderr: String
    }

    static let outputLimit = 4096

    public static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval,
                           stdin: Data? = nil) async throws(ActionFailure) -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let input = Pipe()
        process.standardInput = stdin == nil ? FileHandle.nullDevice : input
        let collector = OutputCollector()
        out.fileHandleForReading.readabilityHandler = { h in collector.append(h.availableData, err: false) }
        err.fileHandleForReading.readabilityHandler = { h in collector.append(h.availableData, err: true) }

        let box = ProcessBox(process)
        do {
            try process.run()
        } catch {
            throw ActionFailure(.script, "실행하지 못했습니다: \(error.localizedDescription)")
        }
        if let stdin {
            input.fileHandleForWriting.write(stdin)
            try? input.fileHandleForWriting.close()
        }
        let timedOut = await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                let once = ResumeOnce(c)
                process.terminationHandler = { _ in once.resume(false) }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if box.terminate() { once.resume(true) }
                }
                if !process.isRunning { once.resume(false) }
            }
        } onCancel: {
            box.terminate()
        }
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        collector.append(out.fileHandleForReading.readDataToEndOfFile(), err: false)
        collector.append(err.fileHandleForReading.readDataToEndOfFile(), err: true)
        if timedOut || Task.isCancelled { throw ActionFailure(.timeout) }
        let (o, e) = collector.strings()
        return Output(status: process.terminationStatus, stdout: o, stderr: e)
    }
}

private final class ProcessBox: @unchecked Sendable {
    let process: Process
    init(_ p: Process) { process = p }
    /// 실행 중이었으면 종료하고 true
    @discardableResult
    func terminate() -> Bool {
        guard process.isRunning else { return false }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if self.process.isRunning { kill(pid, SIGKILL) }
        }
        return true
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var c: CheckedContinuation<Bool, Never>?
    init(_ c: CheckedContinuation<Bool, Never>) { self.c = c }
    func resume(_ v: Bool) {
        let cont: CheckedContinuation<Bool, Never>? = lock.withLock { defer { c = nil }; return c }
        cont?.resume(returning: v)
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data(), err = Data()
    func append(_ d: Data, err isErr: Bool) {
        guard !d.isEmpty else { return }
        lock.withLock {
            if isErr { if err.count < ProcessRunner.outputLimit { err.append(d.prefix(ProcessRunner.outputLimit - err.count)) } }
            else { if out.count < ProcessRunner.outputLimit { out.append(d.prefix(ProcessRunner.outputLimit - out.count)) } }
        }
    }
    func strings() -> (String, String) {
        lock.withLock { (String(decoding: out, as: UTF8.self), String(decoding: err, as: UTF8.self)) }
    }
}
#endif
