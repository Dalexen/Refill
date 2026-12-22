import Foundation

/// Finds a command line tool the user has installed: `claude` or `agy`.
///
/// Apps started from Finder don't inherit the shell's PATH, so the usual install
/// locations are checked directly before asking a login shell.
public struct CommandLocator: Sendable {
    let command: String
    let home: URL

    public init(command: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.command = command
        self.home = home
    }

    /// - Parameter override: A path the user picked by hand. When set, nothing else is tried.
    public func locate(override: String? = nil) async -> URL? {
        if let override, !override.isEmpty {
            return executable(URL(fileURLWithPath: (override as NSString).expandingTildeInPath))
        }
        if let found = standardLocations.lazy.compactMap(executable).first { return found }
        if command == "claude", let bundled = bundledWithClaudeDesktop() { return bundled }
        return await askLoginShell()
    }

    var standardLocations: [URL] {
        [
            home.appendingPathComponent(".local/bin/\(command)"),        // both official installers
            URL(fileURLWithPath: "/opt/homebrew/bin/\(command)"),        // Homebrew or npm, Apple silicon
            URL(fileURLWithPath: "/usr/local/bin/\(command)"),           // Homebrew or npm, Intel
            home.appendingPathComponent(".claude/local/\(command)"),     // older Claude Code install
            home.appendingPathComponent(".npm-global/bin/\(command)"),
        ]
    }

    /// The Claude desktop app keeps versioned copies of Claude Code in Application Support.
    /// The newest version wins.
    func bundledWithClaudeDesktop() -> URL? {
        let root = home.appendingPathComponent("Library/Application Support/Claude/claude-code")
        let binary = "claude.app/Contents/MacOS/claude"
        return children(of: root)
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
            .lazy
            .flatMap { version in
                // Either <version>/claude.app or <version>/<build>/claude.app.
                [version.appendingPathComponent(binary)]
                    + self.children(of: version).map { $0.appendingPathComponent(binary) }
            }
            .compactMap(executable)
            .first
    }

    private func children(of url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    }

    /// Last resort, for version managers such as nvm or mise.
    private func askLoginShell() async -> URL? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let result = try? await ProcessRunner.run(
            URL(fileURLWithPath: shell), ["-lc", "command -v \(command)"], timeout: 5
        )
        guard let result, result.status == 0,
              let path = String(data: result.output, encoding: .utf8)?
                .split(separator: "\n").last.map(String.init),
              path.hasPrefix("/") else { return nil }
        return executable(URL(fileURLWithPath: path))
    }

    private func executable(_ url: URL) -> URL? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        return url
    }
}
