import Foundation

public struct ProcessOutput: Sendable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32
    public let duration: TimeInterval
}

public enum ProcessRunnerError: Error, Sendable {
    case cannotRun(String)
    case timedOut
    case cancelled
    case nonZero(Int32, String)

    public var message: String {
        switch self {
        case .cannotRun(let detail):
            return detail
        case .timedOut:
            return "The engine did not respond in time."
        case .cancelled:
            return "The update was cancelled."
        case .nonZero(let code, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                return "hammer-control exited with status \(code)."
            }

            return trimmed
        }
    }
}

public final class ProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public init() {}

    public func attach(_ process: Process) {
        lock.lock()
        self.process = process
        let shouldCancel = cancelled
        lock.unlock()

        if shouldCancel, process.isRunning {
            process.terminate()
        }
    }

    public func detach() {
        lock.lock()
        process = nil
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()

        if running?.isRunning == true {
            running?.terminate()
        }
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

public enum ProcessRunner {
    public static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval? = 15,
        handle: ProcessHandle? = nil,
        environment: [String: String]? = nil,
        allowNonZero: Bool = false
    ) async -> Result<ProcessOutput, ProcessRunnerError> {
        await Task.detached(priority: .userInitiated) {
            runBlocking(
                executable: executable,
                arguments: arguments,
                timeout: timeout,
                handle: handle,
                environment: environment,
                allowNonZero: allowNonZero
            )
        }.value
    }

    private static func runBlocking(
        executable: String,
        arguments: [String],
        timeout: TimeInterval?,
        handle: ProcessHandle?,
        environment: [String: String]?,
        allowNonZero: Bool
    ) -> Result<ProcessOutput, ProcessRunnerError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        if let environment {
            process.environment = ProcessInfo.processInfo.environment.merging(
                environment,
                uniquingKeysWith: { $1 }
            )
        }

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let started = Date()

        do {
            try process.run()
        } catch {
            return .failure(
                .cannotRun("Cannot run \(executable): \(error.localizedDescription)")
            )
        }

        handle?.attach(process)

        let output = OutputBox()
        let timedOut = FlagBox()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            output.setStdout(readAll(stdout.fileHandleForReading))
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            output.setStderr(readAll(stderr.fileHandleForReading))
            group.leave()
        }

        var timeoutItem: DispatchWorkItem?

        if let timeout, timeout > 0 {
            let item = DispatchWorkItem {
                guard process.isRunning else {
                    return
                }

                timedOut.set()
                process.terminate()
            }

            timeoutItem = item
            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + timeout,
                execute: item
            )
        }

        process.waitUntilExit()
        timeoutItem?.cancel()
        group.wait()
        handle?.detach()

        let duration = Date().timeIntervalSince(started)

        if handle?.isCancelled == true {
            return .failure(.cancelled)
        }

        if timedOut.value {
            return .failure(.timedOut)
        }

        let result = ProcessOutput(
            stdout: output.stdout,
            stderr: output.stderr,
            exitCode: process.terminationStatus,
            duration: duration
        )

        if process.terminationStatus != 0 && !allowNonZero {
            let detail = result.stderr.isEmpty ? result.stdout : result.stderr
            return .failure(.nonZero(result.exitCode, detail))
        }

        return .success(result)
    }

    private static let outputLimit = 256_000

    private static func readAll(_ handle: FileHandle) -> String {
        var data = Data()

        while true {
            let chunk: Data?

            do {
                chunk = try handle.read(upToCount: 8_192)
            } catch {
                break
            }

            guard let chunk, !chunk.isEmpty else {
                break
            }

            if data.count < outputLimit {
                data.append(chunk.prefix(outputLimit - data.count))
            }
        }

        return String(decoding: data, as: UTF8.self)
    }
}

private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()

    func setStdout(_ data: String) {
        lock.lock()
        stdoutData = Data(data.utf8)
        lock.unlock()
    }

    func setStderr(_ data: String) {
        lock.lock()
        stderrData = Data(data.utf8)
        lock.unlock()
    }

    var stdout: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: stdoutData, as: UTF8.self)
    }

    var stderr: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: stderrData, as: UTF8.self)
    }
}

private final class FlagBox: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set() {
        lock.lock()
        flag = true
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}
