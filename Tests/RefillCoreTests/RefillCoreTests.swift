import XCTest
@testable import RefillCore

final class ReportParserTests: XCTestCase {
    private func fixture(_ name: String = "usage", _ type: String = "jsonl") throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: type, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testReadsLimitsAndCredits() throws {
        guard case .snapshot(let snapshot) = ClaudeReportParser.parse(try fixture()) else { return XCTFail("no snapshot") }
        XCTAssertEqual(snapshot.limits.map(\.title), ["Current session", "This week, all models", "This week, Opus"])
        XCTAssertEqual(snapshot.limits.map(\.percent), [42, 71.5, 100], "out-of-range values are clamped")
        XCTAssertEqual(snapshot.limits.map(\.severity), [.normal, .warning, .normal], "unknown severity is normal")
        XCTAssertEqual(snapshot.fullest(.session)?.resetsAt, ISO8601DateFormatter().date(from: "2026-12-22T15:00:00Z"))
        XCTAssertNil(snapshot.limits[2].resetsAt)
        XCTAssertEqual(snapshot.mostPressing?.id, "session")
        XCTAssertEqual(snapshot.credits, UsageCredits(used: 1240, limit: 5000, currency: "USD"))
    }

    func testDistinguishesMissingLimitsFromMissingReport() {
        let unavailable = #"{"type":"assistant","usage_report":{"rate_limits":null}}"#
        let noRows = #"{"type":"assistant","usage_report":{"rate_limits":{"limits":null}}}"#
        let plain = #"{"type":"assistant","message":{}}"#
        XCTAssertEqual(ClaudeReportParser.parse(Data(unavailable.utf8)), .limitsUnavailable)
        XCTAssertEqual(ClaudeReportParser.parse(Data(noRows.utf8)), .limitsUnavailable)
        XCTAssertEqual(ClaudeReportParser.parse(Data(plain.utf8)), .noReport)
        XCTAssertEqual(ClaudeReportParser.parse(Data()), .noReport)
    }

    func testReadsAntigravityGroups() throws {
        let limits = try XCTUnwrap(AntigravityReportParser.parse(try fixture("antigravity", "json")))
        XCTAssertEqual(limits.map(\.title), ["Gemini, 5 hours", "Gemini, this week", "Claude and GPT, this week"],
                       "disabled, incomplete and out-of-range buckets are skipped")
        XCTAssertEqual(limits.map { Int($0.percent.rounded()) }, [3, 75, 90])
        XCTAssertEqual(limits.map(\.severity), [.normal, .normal, .warning])
        XCTAssertNotNil(limits[1].resetsAt)
        XCTAssertNil(limits[2].resetsAt, "a reset in 1970 means the window hasn't started")
        XCTAssertNil(AntigravityReportParser.parse(Data(#"{"status":"ERROR"}"#.utf8)))
        XCTAssertNil(AntigravityReportParser.parse(Data("Please sign in".utf8)))
    }

    func testNextResetIgnoresThePast() {
        let now = Date()
        let snapshot = UsageSnapshot(limits: [
            UsageLimit(id: "a", title: "", window: .session, percent: 1, resetsAt: now.addingTimeInterval(-10)),
            UsageLimit(id: "b", title: "", window: .weekly, percent: 1, resetsAt: now.addingTimeInterval(50)),
        ], credits: nil, fetchedAt: now)
        XCTAssertEqual(snapshot.nextReset(after: now), now.addingTimeInterval(50))
    }
}

final class ResetTextTests: XCTestCase {
    func testCountdown() {
        let now = Date()
        let cases: [(TimeInterval, String)] = [
            (-5, "now"), (0, "now"), (20, "1m"), (540, "9m"), (3600, "1h"), (8040, "2h 14m"),
            (86400, "1d"), (273_600, "3d 4h"),
        ]
        for (seconds, expected) in cases {
            XCTAssertEqual(ResetText.countdown(to: now.addingTimeInterval(seconds), from: now), expected)
        }
    }
}

/// Runs the real client against small shell scripts standing in for Claude Code.
final class ClaudeClientTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func client(version: String = "2.1.354", usage: String = "", auth: String = "") throws -> ClaudeClient {
        let script = folder.appendingPathComponent("claude")
        try """
        #!/bin/sh
        case "$1" in
          --version) echo '\(version) (Claude Code)' ;;
          auth) echo '\(auth)' ;;
          -p) read line; case "$line" in *'"/usage"'*) \(usage) ;; esac ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return ClaudeClient(override: script.path)
    }

    private func assertFails(_ client: any UsageProvider, with expected: ProviderError, line: UInt = #line) async {
        do {
            _ = try await client.fetchUsage()
            XCTFail("expected \(expected)", line: line)
        } catch { XCTAssertEqual(error as? ProviderError, expected, line: line) }
    }

    func testFetchesUsage() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "usage", withExtension: "jsonl", subdirectory: "Fixtures"))
        let snapshot = try await client(usage: "/bin/cat '\(url.path)'").fetchUsage()
        XCTAssertEqual(snapshot.limits.count, 3)
    }

    func testExplainsFailures() async throws {
        await assertFails(ClaudeClient(override: "/nonexistent/claude"), with: .notInstalled)
        await assertFails(try client(version: "2.1.9"), with: .outdated(found: "2.1.9"))
        await assertFails(try client(auth: #"{"loggedIn":false,"authMethod":"none"}"#), with: .signedOut)
        await assertFails(try client(auth: #"{"loggedIn":true,"authMethod":"api_key"}"#), with: .noPlan)
        await assertFails(try client(auth: #"{"loggedIn":true,"authMethod":"claude.ai"}"#), with: .temporarilyUnavailable)
        await assertFails(try client(auth: "nonsense"), with: .failed)
    }

    func testSignInFollowsTheExitStatus() async throws {
        try await client().signIn()
        let refusing = try client(auth: "'; exit 1; echo '")
        do {
            try await refusing.signIn()
            XCTFail("expected a failure")
        } catch { XCTAssertEqual(error as? ProviderError, .signedOut) }
    }

    func testEnvironmentDropsCredentialsAndKeepsTheRest() {
        let result = ClaudeClient.environment([
            "ANTHROPIC_API_KEY": "k", "CLAUDE_CODE_OAUTH_TOKEN": "t", "CLAUDECODE": "1",
            "HOME": "/h", "CLAUDE_CONFIG_DIR": "/c",
        ])
        XCTAssertEqual(result, ["HOME": "/h", "CLAUDE_CONFIG_DIR": "/c"])
    }

    // MARK: Antigravity

    private func antigravity(version: String = "1.6.1", usage: String = "exit 1", signedIn: Bool = true) throws -> AntigravityClient {
        let script = folder.appendingPathComponent("agy")
        try """
        #!/bin/sh
        [ "$AGY_CLI_DISABLE_AUTO_UPDATE" = true ] || exit 9
        case "$*" in
          --version) echo '\(version)' ;;
          'usage --json') \(usage) ;;
          'login --status') exit \(signedIn ? 0 : 1) ;;
          login) exit 0 ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return AntigravityClient(override: script.path)
    }

    func testAntigravityFetchAndFailures() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "antigravity", withExtension: "json", subdirectory: "Fixtures"))
        let snapshot = try await antigravity(usage: "/bin/cat '\(url.path)'").fetchUsage()
        XCTAssertEqual(snapshot.limits.count, 3)
        try await antigravity().signIn()
        await assertFails(AntigravityClient(override: "/nonexistent/agy"), with: .notInstalled)
        await assertFails(try antigravity(version: "1.5.9"), with: .outdated(found: "1.5.9"))
        await assertFails(try antigravity(signedIn: false), with: .signedOut)
        await assertFails(try antigravity(), with: .temporarilyUnavailable)
    }

    func testRunnerIgnoresLeftoverHelpers() async throws {
        let start = Date()
        let result = try await ProcessRunner.run(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "sleep 6 & echo done"], timeout: 10)
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "done\n")
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testLocatorPrefersNewestBundledVersion() throws {
        for version in ["2.1.99", "2.1.354"] {
            let macOS = folder.appendingPathComponent(
                "Library/Application Support/Claude/claude-code/\(version)/abc/claude.app/Contents/MacOS")
            try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: macOS.appendingPathComponent("claude").path, contents: Data(),
                                           attributes: [.posixPermissions: 0o755])
        }
        let found = try XCTUnwrap(CommandLocator(command: "claude", home: folder).bundledWithClaudeDesktop())
        XCTAssertTrue(found.path.contains("2.1.354"))
    }

    func testRunnerTimesOut() async throws {
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["20"], timeout: 0.3)
        XCTAssertTrue(result.timedOut)
    }
}
