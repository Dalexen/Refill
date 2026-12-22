import Foundation

/// Runs a command line tool without blocking the caller.
public enum ProcessRunner {
    public struct Result: Sendable {
        public let status: Int32
        public let output: Data
        public let timedOut: Bool
    }

    /// - Parameters:
    ///   - input: Written to standard input, which is then closed.
    ///   - timeout: The process is terminated after this many seconds.
    /// Cancelling the surrounding task also terminates the process.
    public static func run(_ executable: URL, _ arguments: [String], input: Data? = nil,
                           environment: [String: String]? = nil, directory: URL? = nil,
                           timeout: TimeInterval) async throws -> Result {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }

        // A file rather than a pipe: helpers the tool leaves running in the background would
        // keep a pipe open, and reading it would then never finish.
        let outputFile = FileManager.default.temporaryDirectory.appendingPathComponent("refill-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: outputFile.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: outputFile) }
        let stdout = try FileHandle(forWritingTo: outputFile)
        defer { try? stdout.close() }
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        let stdin = input.map { _ in Pipe() }
        process.standardInput = stdin ?? FileHandle.nullDevice

        let deadline = Deadline()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do { try process.run() } catch {
                        continuation.resume(throwing: error)
                        return
                    }
                    // Cancellation that landed before launch had nothing to terminate.
                    if deadline.isCancelled { process.terminate() }

                    let timer = DispatchWorkItem {
                        deadline.expire()
                        process.terminate()
                    }
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)

                    if let stdin, let input {
                        // The throwing variant matters: the child may exit without reading.
                        try? stdin.fileHandleForWriting.write(contentsOf: input)
                        try? stdin.fileHandleForWriting.close()
                    }
                    process.waitUntilExit()
                    timer.cancel()
                    let output = (try? Data(contentsOf: outputFile)) ?? Data()
                    continuation.resume(returning: Result(
                        status: process.terminationStatus, output: output, timedOut: deadline.isExpired
                    ))
                }
            }
        } onCancel: {
            deadline.cancel()
            if process.isRunning { process.terminate() }
        }
    }

    /// Lock-protected flags shared between the timer, the worker and the cancellation handler.
    private final class Deadline: @unchecked Sendable {
        private let lock = NSLock()
        private var expired = false
        private var cancelled = false
        func expire() { lock.withLock { expired = true } }
        func cancel() { lock.withLock { cancelled = true } }
        var isExpired: Bool { lock.withLock { expired } }
        var isCancelled: Bool { lock.withLock { cancelled } }
    }
}
