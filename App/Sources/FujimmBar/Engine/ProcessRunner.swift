import Foundation

struct ProcessResult: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: Data

    var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
    var stderrText: String {
        String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The last line of stdout that looks like a JSON object. fujimm prints
    /// exactly one in --json mode; NDJSON progress (phase 1) ends with it too.
    var lastJSONLine: Data? {
        stdoutText
            .split(separator: "\n")
            .last { $0.hasPrefix("{") }
            .map { Data($0.utf8) }
    }
}

/// Runs a command, collecting stdout and stderr concurrently (so neither pipe
/// can fill and stall the child), optionally handing each stdout line to
/// `onLine` as it arrives. Cancelling the calling task sends SIGINT, which is
/// what fujimm handles as Ctrl-C; a command not launched yet never is.
enum ProcessRunner {
    static func run(
        _ executable: URL,
        _ arguments: [String],
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let out = OutputBuffer(onLine: onLine)
        let err = OutputBuffer(onLine: nil)
        stdoutPipe.fileHandleForReading.readabilityHandler = { out.feed($0.availableData) }
        stderrPipe.fileHandleForReading.readabilityHandler = { err.feed($0.availableData) }

        let handle = InterruptHandle(process)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, Error>) in
                process.terminationHandler = { finished in
                    // Stop the handlers, then drain whatever they had not read yet.
                    if let pipe = finished.standardOutput as? Pipe {
                        pipe.fileHandleForReading.readabilityHandler = nil
                        out.feed(pipe.fileHandleForReading.readDataToEndOfFile())
                    }
                    if let pipe = finished.standardError as? Pipe {
                        pipe.fileHandleForReading.readabilityHandler = nil
                        err.feed(pipe.fileHandleForReading.readDataToEndOfFile())
                    }
                    out.flush()
                    continuation.resume(returning: ProcessResult(
                        status: finished.terminationStatus,
                        stdout: out.data,
                        stderr: err.data
                    ))
                }
                do {
                    try handle.launch()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            handle.interrupt()
        }
    }
}

/// The cancellation comes from another thread, and can come before the launch:
/// there is nothing to signal then, and nothing would stop the run afterwards.
private final class InterruptHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var isInterrupted = false

    init(_ process: Process) { self.process = process }

    func launch() throws {
        try lock.withLock {
            guard !isInterrupted else { throw CancellationError() }
            try process.run()
        }
    }

    func interrupt() {
        lock.withLock {
            isInterrupted = true
            if process.isRunning { process.interrupt() }
        }
    }
}

/// Accumulates bytes and splits them into lines. Called from the pipes'
/// background queues, hence the lock.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var all = Data()
    private var pending = Data()
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) {
        self.onLine = onLine
    }

    var data: Data { lock.withLock { all } }

    func feed(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        var lines: [String] = []
        lock.withLock {
            all.append(chunk)
            guard onLine != nil else { return }
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 0x0A) {
                lines.append(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                pending.removeSubrange(pending.startIndex...newline)
            }
        }
        lines.forEach { onLine?($0) }
    }

    func flush() {
        let rest: String? = lock.withLock {
            guard !pending.isEmpty else { return nil }
            defer { pending.removeAll() }
            return String(decoding: pending, as: UTF8.self)
        }
        if let rest { onLine?(rest) }
    }
}
