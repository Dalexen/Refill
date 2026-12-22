import Foundation
import RefillCore

/// Sample numbers for screenshots and design work: `Refill --demo`.
enum DemoData {
    static let isOn = CommandLine.arguments.contains("--demo")

    static func snapshot(for service: Service) -> UsageSnapshot {
        let now = Date()
        func after(days: Double = 0, hours: Double, minutes: Double = 0) -> Date {
            now.addingTimeInterval(((days * 24 + hours) * 60 + minutes) * 60)
        }
        switch service {
        case .claude:
            return UsageSnapshot(limits: [
                UsageLimit(id: "session", title: "Current session", window: .session, percent: 62,
                           resetsAt: after(hours: 2, minutes: 14), isActive: true),
                UsageLimit(id: "weekly", title: "This week, all models", window: .weekly, percent: 38,
                           resetsAt: after(days: 3, hours: 5)),
            ], credits: UsageCredits(used: 1240, limit: 5000, currency: "USD"), fetchedAt: now)
        case .antigravity:
            return UsageSnapshot(limits: [
                UsageLimit(id: "5h", title: "Gemini, 5 hours", window: .session, percent: 24,
                           resetsAt: after(hours: 3, minutes: 40)),
                UsageLimit(id: "weekly", title: "Gemini, this week", window: .weekly, percent: 81,
                           resetsAt: after(days: 4, hours: 9), severity: .warning),
            ], credits: nil, fetchedAt: now)
        }
    }
}
