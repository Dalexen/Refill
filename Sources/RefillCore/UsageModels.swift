import Foundation

/// How close a limit is to running out, as judged by Anthropic's server.
public enum LimitSeverity: String, Sendable {
    case normal, warning, critical

    /// Unknown severities fall back to `normal`, so a new server value never breaks the app.
    init(serverValue: String?) {
        self = serverValue.flatMap(LimitSeverity.init(rawValue:)) ?? .normal
    }
}

/// The kind of period a limit covers, so both services can be compared.
public enum LimitWindow: Sendable {
    /// The short rolling window: Claude's session, Antigravity's five hours.
    case session
    case weekly
    case other
}

/// One usage meter, such as the five-hour session or the weekly allowance.
public struct UsageLimit: Identifiable, Equatable, Sendable {
    /// Stable across refreshes: built from the kind and scope, never from the position.
    public let id: String
    /// Human-readable name for the row.
    public let title: String
    public let window: LimitWindow
    /// Share of the window used, clamped to 0...100.
    public let percent: Double
    public let resetsAt: Date?
    public let severity: LimitSeverity
    /// True on the row the server suggests for a single-value indicator.
    public let isActive: Bool

    public init(id: String, title: String, window: LimitWindow, percent: Double, resetsAt: Date?,
                severity: LimitSeverity = .normal, isActive: Bool = false) {
        self.id = id
        self.title = title
        self.window = window
        self.percent = min(max(percent, 0), 100)
        self.resetsAt = resetsAt
        self.severity = severity
        self.isActive = isActive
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

/// Everything read from one service in one refresh.
public struct UsageSnapshot: Equatable, Sendable {
    public let limits: [UsageLimit]
    public let credits: UsageCredits?
    public let fetchedAt: Date

    public init(limits: [UsageLimit], credits: UsageCredits?, fetchedAt: Date) {
        self.limits = limits
        self.credits = credits
        self.fetchedAt = fetchedAt
    }

    /// The fullest limit of one kind. Antigravity has a separate set for each group of models.
    public func fullest(_ window: LimitWindow) -> UsageLimit? {
        limits.filter { $0.window == window }.max { $0.percent < $1.percent }
    }

    /// The limit most worth watching: the server's pick, otherwise the fullest one.
    public var mostPressing: UsageLimit? {
        limits.first(where: \.isActive) ?? limits.max { $0.percent < $1.percent }
    }

    /// The next moment these numbers become wrong because a window rolled over.
    public func nextReset(after date: Date) -> Date? {
        limits.compactMap(\.resetsAt).filter { $0 > date }.min()
    }
}
