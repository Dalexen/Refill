import Foundation

/// Why usage couldn't be shown. Each case maps to one screen in the panel.
public enum ClaudeError: Error, Equatable, Sendable {
    case notInstalled
    case outdated(found: String)
    case signedOut
    /// Signed in with an API key or a cloud provider, which have no plan limits.
    case noPlan
    /// Claude Code answered, but had no limits to report right now.
    case temporarilyUnavailable
    case failed
}

/// Talks to Claude by running the user's own, unmodified Claude Code.
///
/// Refill never sees a password, cookie or token: Claude Code does the signing in and makes
/// the network request, and Refill only reads the finished report. `/usage` is a local
/// command, so no prompt is sent to a model and no usage is consumed.
public struct ClaudeClient: Sendable {
    /// First version whose `/usage` output includes the structured `usage_report` field.
    /// Older versions are refused, so `/usage` can never be mistaken for a prompt.
    public static let minimumVersion = "2.1.273"

    let locator: ClaudeLocator
    let override: String?

    public init(locator: ClaudeLocator = ClaudeLocator(), override: String? = nil) {
        self.locator = locator
        self.override = override
    }

    // MARK: Usage

    public func fetchUsage() async throws -> UsageSnapshot {
        let claude = try await usableBinary()
        let result = try await run(claude, Self.usageArguments, input: Self.usageRequest, timeout: 45)
        switch UsageReportParser.parse(result.output) {
        case .snapshot(let snapshot): return snapshot
        case .limitsUnavailable: throw ClaudeError.temporarilyUnavailable
        case .noReport: throw await explainMissingReport(claude)
        }
    }

    /// Loads nothing from the user's setup (settings, hooks, MCP servers, tools) and saves no session.
    static let usageArguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--tools", "",
    ]
    static let usageRequest = Data(#"{"type":"user","message":{"role":"user","content":"/usage"}}"#.utf8 + [0x0A])

    private func explainMissingReport(_ claude: URL) async -> ClaudeError {
        struct Status: Decodable { let loggedIn: Bool; let authMethod: String? }
        guard let result = try? await run(claude, ["auth", "status"], timeout: 15),
              let status = try? JSONDecoder().decode(Status.self, from: result.output) else { return .failed }
        if !status.loggedIn { return .signedOut }
        return status.authMethod == "claude.ai" ? .temporarilyUnavailable : .noPlan
    }

    // MARK: Signing in

    /// Runs `claude auth login`, which opens Anthropic's sign-in page in the browser
    /// and finishes on its own. Cancel the task to give up.
    public func signIn() async throws {
        let claude = try await usableBinary()
        let result = try await run(claude, ["auth", "login"], timeout: 600)
        guard result.status == 0 else { throw ClaudeError.signedOut }
    }

    // MARK: Helpers

    private func usableBinary() async throws -> URL {
        guard let claude = await locator.locate(override: override) else { throw ClaudeError.notInstalled }
        let result = try await run(claude, ["--version"], timeout: 15)
        guard let version = Self.version(in: result.output) else { throw ClaudeError.failed }
        guard version.compare(Self.minimumVersion, options: .numeric) != .orderedAscending else {
            throw ClaudeError.outdated(found: version)
        }
        return claude
    }

    /// Reads "2.1.354" out of "2.1.354 (Claude Code)".
    static func version(in output: Data) -> String? {
        let text = String(decoding: output, as: UTF8.self)
        return text.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression).map { String(text[$0]) }
    }

    private func run(_ claude: URL, _ arguments: [String], input: Data? = nil,
                     timeout: TimeInterval) async throws -> ProcessRunner.Result {
        let result: ProcessRunner.Result
        do {
            result = try await ProcessRunner.run(
                claude, arguments, input: input,
                environment: Self.environment(for: claude, base: ProcessInfo.processInfo.environment),
                directory: Self.workingDirectory(), timeout: timeout
            )
        } catch { throw ClaudeError.failed }
        try Task.checkCancellation()
        if result.timedOut { throw ClaudeError.failed }
        return result
    }

    /// Drops variables that would point Claude Code at an API key instead of the signed-in plan,
    /// and extends PATH so npm installs can find `node`.
    static func environment(for claude: URL, base: [String: String]) -> [String: String] {
        var environment = base.filter { key, _ in
            !key.hasPrefix("ANTHROPIC_") && !key.hasPrefix("CLAUDE_CODE_") && key != "CLAUDECODE"
        }
        let folders = [claude.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin",
                       "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        environment["PATH"] = folders.joined(separator: ":")
        return environment
    }

    /// An empty folder of our own, so Claude Code doesn't start inside one of the user's projects.
    private static func workingDirectory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = support.appendingPathComponent("Refill", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
