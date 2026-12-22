import Foundation

/// How close a limit is to running out, as judged by Anthropic's server.
public enum LimitSeverity: String, Sendable {
    case normal, warning, critical

    /// Unknown severities fall back to `normal`, so a new server value never breaks the app.
    init(serverValue: String?) {
        self = serverValue.flatMap(LimitSeverity.init(rawValue:)) ?? .normal
    }
}

/// One usage meter, such as the five-hour session or the weekly allowance.
public struct UsageLimit: Identifiable, Equatable, Sendable {
    /// Stable across refreshes: built from the kind and scope, never from the position.
    public let id: String
    /// The server's meter kind: `session`, `weekly_all`, `weekly_scoped`, …
    public let kind: String
    /// Display name of the model or surface a scoped meter applies to.
    public let scopeName: String?
    /// Share of the window used, clamped to 0...100.
    public let percent: Double
    public let resetsAt: Date?
    public let severity: LimitSeverity
    /// True on the row the server suggests for a single-value indicator.
    public let isActive: Bool

    public init(kind: String, scopeName: String? = nil, percent: Double, resetsAt: Date?,
                severity: LimitSeverity = .normal, isActive: Bool = false) {
        self.id = [kind, scopeName].compactMap { $0 }.joined(separator: ":")
        self.kind = kind
        self.scopeName = scopeName
        self.percent = min(max(percent, 0), 100)
        self.resetsAt = resetsAt
        self.severity = severity
        self.isActive = isActive
    }

    /// Human-readable title for the row.
    public var title: String {
        switch kind {
        case "session": return "Current session"
        case "weekly_all": return "This week, all models"
        case "weekly_scoped": return "This week, \(scopeName ?? "limited models")"
        default:
            let name = kind.replacingOccurrences(of: "_", with: " ")
            let title = name.prefix(1).uppercased() + name.dropFirst()
            return scopeName.map { "\(title), \($0)" } ?? title
        }
    }
}

/// Pay-as-you-go usage credits, present only when the plan has them turned on.
public struct UsageCredits: Equatable, Sendable {
    /// Amount spent, in minor units (cents for USD).
    public let used: Double
    /// Spending cap in minor units, or nil when the account reports none.
    public let limit: Double?
    public let currency: String

    public init(used: Double, limit: Double?, currency: String) {
        self.used = used
        self.limit = limit
        self.currency = currency
    }

    public var summary: String {
        guard let limit else { return "\(format(used)) spent" }
        return "\(format(used)) of \(format(limit))"
    }

    /// Currencies differ in how many minor units they have (JPY has none), so ask the formatter.
    private func format(_ minorUnits: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        let divisor = pow(10, Double(formatter.maximumFractionDigits))
        return formatter.string(from: NSNumber(value: minorUnits / divisor)) ?? "\(minorUnits / divisor)"
    }
}

/// Everything read from Claude Code in one refresh.
public struct UsageSnapshot: Equatable, Sendable {
    public let limits: [UsageLimit]
    public let credits: UsageCredits?
    public let fetchedAt: Date

    public init(limits: [UsageLimit], credits: UsageCredits?, fetchedAt: Date) {
        self.limits = limits
        self.credits = credits
        self.fetchedAt = fetchedAt
    }

    public var session: UsageLimit? { limits.first { $0.kind == "session" } }
    public var weekly: UsageLimit? { limits.first { $0.kind == "weekly_all" } }
    /// The limit most worth watching: the server's pick, otherwise the fullest one.
    public var mostPressing: UsageLimit? {
        limits.first(where: \.isActive) ?? limits.max { $0.percent < $1.percent }
    }

    /// The next moment these numbers become wrong because a window rolled over.
    public func nextReset(after date: Date) -> Date? {
        limits.compactMap(\.resetsAt).filter { $0 > date }.min()
    }
}
