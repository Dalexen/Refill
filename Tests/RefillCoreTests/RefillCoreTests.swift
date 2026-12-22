import XCTest
@testable import RefillCore

final class UsageReportParserTests: XCTestCase {
    private func fixture() throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "usage", withExtension: "jsonl", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testReadsLimitsAndCredits() throws {
        guard case .snapshot(let snapshot) = UsageReportParser.parse(try fixture()) else { return XCTFail("no snapshot") }
        XCTAssertEqual(snapshot.limits.map(\.title), ["Current session", "This week, all models", "This week, Opus"])
        XCTAssertEqual(snapshot.limits.map(\.percent), [42, 71.5, 100], "out-of-range values are clamped")
        XCTAssertEqual(snapshot.limits.map(\.severity), [.normal, .warning, .normal], "unknown severity is normal")
        XCTAssertEqual(snapshot.session?.resetsAt, ISO8601DateFormatter().date(from: "2026-12-22T15:00:00Z"))
        XCTAssertNil(snapshot.limits[2].resetsAt)
        XCTAssertEqual(snapshot.mostPressing?.kind, "session")
        XCTAssertEqual(snapshot.credits, UsageCredits(used: 1240, limit: 5000, currency: "USD"))
    }

    func testDistinguishesMissingLimitsFromMissingReport() {
        let unavailable = #"{"type":"assistant","usage_report":{"rate_limits":null}}"#
        let noRows = #"{"type":"assistant","usage_report":{"rate_limits":{"limits":null}}}"#
        let plain = #"{"type":"assistant","message":{}}"#
        XCTAssertEqual(UsageReportParser.parse(Data(unavailable.utf8)), .limitsUnavailable)
        XCTAssertEqual(UsageReportParser.parse(Data(noRows.utf8)), .limitsUnavailable)
        XCTAssertEqual(UsageReportParser.parse(Data(plain.utf8)), .noReport)
        XCTAssertEqual(UsageReportParser.parse(Data()), .noReport)
    }

    func testNextResetIgnoresThePast() {
        let now = Date()
        let snapshot = UsageSnapshot(limits: [
            UsageLimit(kind: "session", percent: 1, resetsAt: now.addingTimeInterval(-10)),
            UsageLimit(kind: "weekly_all", percent: 1, resetsAt: now.addingTimeInterval(50)),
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

    private func assertFails(_ client: ClaudeClient, with expected: ClaudeError, line: UInt = #line) async {
        do {
            _ = try await client.fetchUsage()
            XCTFail("expected \(expected)", line: line)
        } catch { XCTAssertEqual(error as? ClaudeError, expected, line: line) }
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
        } catch { XCTAssertEqual(error as? ClaudeError, .signedOut) }
    }

    func testEnvironmentDropsCredentialsAndKeepsTheRest() {
        let result = ClaudeClient.environment(for: URL(fileURLWithPath: "/x/bin/claude"), base: [
            "ANTHROPIC_API_KEY": "k", "CLAUDE_CODE_OAUTH_TOKEN": "t", "CLAUDECODE": "1",
            "HOME": "/h", "CLAUDE_CONFIG_DIR": "/c",
        ])
        XCTAssertEqual(result["HOME"], "/h")
        XCTAssertEqual(result["CLAUDE_CONFIG_DIR"], "/c")
        XCTAssertEqual(result.count, 3)
        XCTAssertTrue(result["PATH"]!.hasPrefix("/x/bin:"))
    }

    func testLocatorPrefersNewestBundledVersion() throws {
        for version in ["2.1.99", "2.1.354"] {
            let macOS = folder.appendingPathComponent(
                "Library/Application Support/Claude/claude-code/\(version)/abc/claude.app/Contents/MacOS")
            try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: macOS.appendingPathComponent("claude").path, contents: Data(),
                                           attributes: [.posixPermissions: 0o755])
        }
        let found = try XCTUnwrap(ClaudeLocator(home: folder).bundledWithDesktopApp())
        XCTAssertTrue(found.path.contains("2.1.354"))
    }

    func testRunnerTimesOut() async throws {
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["20"], timeout: 0.3)
        XCTAssertTrue(result.timedOut)
    }
}
