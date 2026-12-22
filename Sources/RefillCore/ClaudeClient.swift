import Foundation

/// Reads Claude limits through Claude Code.
///
/// `/usage` is a local command, so no prompt is sent to a model and no usage is consumed.
public struct ClaudeClient: UsageProvider {
    /// First version whose `/usage` output includes the structured `usage_report` field.
    /// Older versions are refused, so `/usage` can never be mistaken for a prompt.
    public static let minimumVersion = "2.1.273"

    let locator: CommandLocator
    let override: String?

    public init(locator: CommandLocator = CommandLocator(command: "claude"), override: String? = nil) {
        self.locator = locator
        self.override = override
    }

    public func fetchUsage() async throws -> UsageSnapshot {
        let claude = try await command()
        let result = try await claude.run(Self.usageArguments, input: Self.usageRequest, timeout: 45)
        switch ClaudeReportParser.parse(result.output) {
        case .snapshot(let snapshot): return snapshot
        case .limitsUnavailable: throw ProviderError.temporarilyUnavailable
        case .noReport: throw await explainMissingReport(claude)
        }
    }

    public func signIn() async throws {
        let result = try await command().run(["auth", "login"], timeout: 600)
        guard result.status == 0 else { throw ProviderError.signedOut }
    }

    /// Loads nothing from the user's setup (settings, hooks, MCP servers, tools) and saves no session.
    static let usageArguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--tools", "",
    ]
    static let usageRequest = Data(#"{"type":"user","message":{"role":"user","content":"/usage"}}"#.utf8 + [0x0A])

    private func explainMissingReport(_ claude: ProviderCommand) async -> ProviderError {
        struct Status: Decodable { let loggedIn: Bool; let authMethod: String? }
        guard let result = try? await claude.run(["auth", "status"], timeout: 15),
              let status = try? JSONDecoder().decode(Status.self, from: result.output) else { return .failed }
        if !status.loggedIn { return .signedOut }
        return status.authMethod == "claude.ai" ? .temporarilyUnavailable : .noPlan
    }

    private func command() async throws -> ProviderCommand {
        try await .prepare(locator, override: override, minimumVersion: Self.minimumVersion,
                           environment: Self.environment)
    }

    /// Drops variables that would point Claude Code at an API key instead of the signed-in plan.
    static func environment(_ base: [String: String]) -> [String: String] {
        base.filter { key, _ in
            !key.hasPrefix("ANTHROPIC_") && !key.hasPrefix("CLAUDE_CODE_") && key != "CLAUDECODE"
        }
    }
}
