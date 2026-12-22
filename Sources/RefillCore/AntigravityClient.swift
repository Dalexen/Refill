import Foundation

/// Reads Google Antigravity limits through the Antigravity CLI, `agy`.
///
/// Google's terms permit running the unmodified CLI headlessly from another app, and forbid using
/// Antigravity's login tokens anywhere else. `agy usage` starts no conversation and calls no model.
/// https://antigravity.google/docs/cli/reference/
public struct AntigravityClient: UsageProvider {
    /// First version with the `agy usage` command.
    public static let minimumVersion = "1.5.22"

    let locator: CommandLocator
    let override: String?

    public init(locator: CommandLocator = CommandLocator(command: "agy"), override: String? = nil) {
        self.locator = locator
        self.override = override
    }

    public func fetchUsage() async throws -> UsageSnapshot {
        let agy = try await command()
        let result = try await agy.run(["usage", "--json"], timeout: 45)
        if let limits = AntigravityReportParser.parse(result.output) {
            return UsageSnapshot(limits: limits, credits: nil, fetchedAt: Date())
        }
        // Documented to exit with 0 when signed in and 1 when not.
        let status = try await agy.run(["login", "--status"], timeout: 30)
        throw status.status == 0 ? ProviderError.temporarilyUnavailable : .signedOut
    }

    public func signIn() async throws {
        let result = try await command().run(["login"], timeout: 600)
        guard result.status == 0 else { throw ProviderError.signedOut }
    }

    private func command() async throws -> ProviderCommand {
        try await .prepare(locator, override: override, minimumVersion: Self.minimumVersion) { base in
            // Checking usage shouldn't also start an update in the background.
            base.merging(["AGY_CLI_DISABLE_AUTO_UPDATE": "true"]) { $1 }
        }
    }
}
