import AppKit
import RefillCore

/// The services Refill can follow, and everything the interface needs to know about each.
enum Service: String, CaseIterable, Identifiable {
    case claude, antigravity

    var id: Self { self }

    var name: String {
        switch self {
        case .claude: return "Claude"
        case .antigravity: return "Antigravity"
        }
    }

    /// The command line tool Refill reads from.
    var toolName: String {
        switch self {
        case .claude: return "Claude Code"
        case .antigravity: return "Antigravity CLI"
        }
    }

    var command: String { self == .claude ? "claude" : "agy" }
    var vendor: String { self == .claude ? "Anthropic" : "Google" }

    var minimumVersion: String {
        self == .claude ? ClaudeClient.minimumVersion : AntigravityClient.minimumVersion
    }

    var setupGuide: URL {
        self == .claude
            ? URL(string: "https://code.claude.com/docs/en/setup")!
            : URL(string: "https://antigravity.google/docs/cli/getting-started/")!
    }

    func provider(path: String?) -> any UsageProvider {
        switch self {
        case .claude: return ClaudeClient(override: path)
        case .antigravity: return AntigravityClient(override: path)
        }
    }

    /// Whether to turn the service on before the user has chosen.
    /// Claude always is; Antigravity only if there's a sign of it on this Mac.
    var isOnByDefault: Bool {
        guard self == .antigravity else { return true }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/Applications/Antigravity.app", "\(home)/Applications/Antigravity.app", "\(home)/.local/bin/agy",
                "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
            .contains(where: FileManager.default.fileExists(atPath:))
    }
}
