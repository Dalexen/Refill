import Foundation

/// Decodes `agy usage --json`.
///
/// Models are grouped, and each group has a bucket per window. Google documents the command
/// but not the format, so anything unexpected is skipped rather than guessed at.
enum AntigravityReportParser {
    /// - Returns: nil when the output isn't a usage report at all.
    static func parse(_ output: Data) -> [UsageLimit]? {
        guard let report = try? JSONDecoder().decode(Report.self, from: output),
              let groups = report.command?.data?.groups else { return nil }
        return groups.flatMap { group -> [UsageLimit] in
            let name = shortName(group.name)
            let limits = (group.buckets ?? []).compactMap { $0.limit(group: name) }
            // The five-hour window first, as for Claude.
            return limits.filter { $0.window == .session } + limits.filter { $0.window != .session }
        }
    }

    /// "Gemini Models" becomes "Gemini".
    private static func shortName(_ name: String?) -> String {
        (name ?? "Models").replacingOccurrences(of: #"\s+models$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    // MARK: Wire format (names match the JSON)

    private struct Report: Decodable {
        struct Command: Decodable { let data: Payload? }
        struct Payload: Decodable { let groups: [Group]? }
        let command: Command?
    }

    private struct Group: Decodable {
        let name: String?
        let buckets: [Bucket]?
    }

    private struct Bucket: Decodable {
        let id: String?
        let window: String?
        let remaining_fraction: Double?
        let reset_time: String?
        let disabled: Bool?

        func limit(group: String) -> UsageLimit? {
            guard disabled != true, let id, let remaining_fraction, (0...1).contains(remaining_fraction) else { return nil }
            let kind: LimitWindow, period: String
            switch window {
            case "5h": (kind, period) = (.session, "5 hours")
            case "weekly": (kind, period) = (.weekly, "this week")
            default: (kind, period) = (.other, window ?? id)
            }
            let used = (1 - remaining_fraction) * 100
            // Untouched buckets report a reset in 1970, which means the window hasn't started.
            let reset = reset_time.flatMap(Date.init(serverValue:)).flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
            // Google sends no severity, so use fixed steps.
            let severity: LimitSeverity = used >= 95 ? .critical : used >= 80 ? .warning : .normal
            return UsageLimit(id: id, title: "\(group), \(period)", window: kind, percent: used,
                              resetsAt: reset, severity: severity)
        }
    }
}
