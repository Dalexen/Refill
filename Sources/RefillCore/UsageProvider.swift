import Foundation

/// A service whose limits Refill can show.
///
/// Every provider follows the same rule: run the vendor's own, unmodified command line tool and
/// read what it prints. Refill never touches a password, cookie or token, which both Anthropic's
/// and Google's terms forbid third-party apps from doing.
public protocol UsageProvider: Sendable {
    func fetchUsage() async throws -> UsageSnapshot
    /// Starts the tool's own browser sign-in and returns when it finishes. Cancel the task to give up.
    func signIn() async throws
}

/// Why usage couldn't be shown. Each case maps to one message in the panel.
public enum ProviderError: Error, Equatable, Sendable {
    case notInstalled
    case outdated(found: String)
    case signedOut
    /// Signed in with an API key or a cloud provider, which have no plan limits.
    case noPlan
    /// The tool answered, but had no limits to report right now.
    case temporarilyUnavailable
    case failed
}

/// A located command line tool, ready to run in a controlled environment.
struct ProviderCommand: Sendable {
    let executable: URL
    let environment: [String: String]

    /// Finds the tool and checks it's recent enough.
    /// - Parameter environment: Adjusts the inherited environment before PATH is added.
    static func prepare(_ locator: CommandLocator, override: String?, minimumVersion: String,
                        environment: ([String: String]) -> [String: String]) async throws -> ProviderCommand {
        guard let executable = await locator.locate(override: override) else { throw ProviderError.notInstalled }
        var variables = environment(ProcessInfo.processInfo.environment)
        // Apps get a minimal PATH; npm installs need to find `node`.
        variables["PATH"] = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin",
                             "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        let command = ProviderCommand(executable: executable, environment: variables)

        guard let version = version(in: try await command.run(["--version"], timeout: 15).output) else {
            throw ProviderError.failed
        }
        guard version.compare(minimumVersion, options: .numeric) != .orderedAscending else {
            throw ProviderError.outdated(found: version)
        }
        return command
    }

    func run(_ arguments: [String], input: Data? = nil, timeout: TimeInterval) async throws -> ProcessRunner.Result {
        let result: ProcessRunner.Result
        do {
            result = try await ProcessRunner.run(
                executable, arguments, input: input, environment: environment,
                directory: Self.workingDirectory(), timeout: timeout
            )
        } catch { throw ProviderError.failed }
        try Task.checkCancellation()
        if result.timedOut { throw ProviderError.failed }
        return result
    }

    /// Reads "2.1.354" out of text such as "2.1.354 (Claude Code)".
    static func version(in output: Data) -> String? {
        let text = String(decoding: output, as: UTF8.self)
        return text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression).map { String(text[$0]) }
    }

    /// An empty folder of our own, so the tools don't start inside one of the user's projects.
    private static func workingDirectory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = support.appendingPathComponent("Refill", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
