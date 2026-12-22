import Foundation

/// Decodes the output of `/usage` run through Claude Code's stream-json mode.
///
/// Claude Code prints one JSON object per line. The one that matters is an `assistant` message
/// carrying a `usage_report` field. The field is documented as `SDKUsageReport`:
/// https://code.claude.com/docs/en/agent-sdk/typescript#sdkusagereport
/// It is marked experimental, so every field here is optional and unknown ones are ignored.
public enum UsageReportParser {
    public enum Outcome: Equatable, Sendable {
        case snapshot(UsageSnapshot)
        /// A report arrived, but Claude Code couldn't fetch the plan limits this time.
        case limitsUnavailable
        /// No report at all: signed out, using an API key, or an old version.
        case noReport
    }

    public static func parse(_ output: Data, now: Date = Date()) -> Outcome {
        let decoder = JSONDecoder()
        for line in output.split(separator: UInt8(ascii: "\n")) {
            // Lines of other types, or partial lines, simply don't match and are skipped.
            guard let message = try? decoder.decode(Message.self, from: Data(line)),
                  message.type == "assistant",
                  let report = message.usage_report else { continue }
            guard let rateLimits = report.rate_limits, let rows = rateLimits.limits else {
                return .limitsUnavailable
            }
            return .snapshot(UsageSnapshot(
                limits: rows.compactMap(\.model),
                credits: rateLimits.extra_usage?.model,
                fetchedAt: now
            ))
        }
        return .noReport
    }

    /// Accepts ISO 8601 with or without fractional seconds.
    /// `ISO8601DateFormatter` only parses millisecond precision, so longer fractions are dropped.
    static func date(from string: String) -> Date? {
        let trimmed = string.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }

    // MARK: Wire format (names match the JSON)

    private struct Message: Decodable {
        let type: String
        let usage_report: Report?
    }

    private struct Report: Decodable {
        let rate_limits: RateLimits?
    }

    private struct RateLimits: Decodable {
        let limits: [Row]?
        let extra_usage: Extra?
    }

    private struct Row: Decodable {
        struct Named: Decodable { let display_name: String? }
        struct Scope: Decodable { let model: Named?; let surface: Named? }
        let kind: String?
        let percent: Double?
        let resets_at: String?
        let scope: Scope?
        let severity: String?
        let is_active: Bool?

        var model: UsageLimit? {
            guard let kind, let percent else { return nil }
            return UsageLimit(
                kind: kind,
                scopeName: scope?.model?.display_name ?? scope?.surface?.display_name,
                percent: percent,
                resetsAt: resets_at.flatMap(UsageReportParser.date(from:)),
                severity: LimitSeverity(serverValue: severity),
                isActive: is_active ?? false
            )
        }
    }

    private struct Extra: Decodable {
        let is_enabled: Bool?
        let monthly_limit: Double?
        let used_credits: Double?
        let currency: String?

        var model: UsageCredits? {
            guard is_enabled == true, let used_credits else { return nil }
            return UsageCredits(used: used_credits, limit: monthly_limit, currency: currency ?? "USD")
        }
    }
}
