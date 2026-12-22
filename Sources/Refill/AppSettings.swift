import Foundation
import ServiceManagement

/// What the menu bar item shows next to, or instead of, the bar.
enum MenuBarStyle: String, CaseIterable, Identifiable {
    case bar, barAndPercent, barPercentAndReset
    var id: Self { self }
    var title: String {
        switch self {
        case .bar: return "Bar only"
        case .barAndPercent: return "Bar and percentage"
        case .barPercentAndReset: return "Bar, percentage and reset time"
        }
    }
}

/// Which limit the menu bar item follows.
enum TrackedLimit: String, CaseIterable, Identifiable {
    case automatic, session, weekly
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: return "Most pressing limit"
        case .session: return "Current session"
        case .weekly: return "This week"
        }
    }
}

/// User preferences, saved in UserDefaults.
///
/// `ObservableObject` rather than `@Observable`, which needs macOS 14.
@MainActor
final class AppSettings: ObservableObject {
    static let refreshChoices = [2, 5, 15, 30]

    @Published var style: MenuBarStyle { didSet { defaults.set(style.rawValue, forKey: "menuBarStyle") } }
    @Published var tracked: TrackedLimit { didSet { defaults.set(tracked.rawValue, forKey: "trackedLimit") } }
    @Published var refreshMinutes: Int { didSet { defaults.set(refreshMinutes, forKey: "refreshMinutes") } }
    /// Location of Claude Code when it was picked by hand; nil means find it automatically.
    @Published var claudePath: String? { didSet { defaults.set(claudePath, forKey: "claudePath") } }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        style = defaults.string(forKey: "menuBarStyle").flatMap(MenuBarStyle.init) ?? .barAndPercent
        tracked = defaults.string(forKey: "trackedLimit").flatMap(TrackedLimit.init) ?? .automatic
        let minutes = defaults.integer(forKey: "refreshMinutes")
        refreshMinutes = Self.refreshChoices.contains(minutes) ? minutes : 5
        claudePath = defaults.string(forKey: "claudePath")
    }

    /// Not stored here: the system owns this, and the user can also change it in System Settings.
    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Refill: couldn't change the login item: \(error.localizedDescription)")
            }
            if newValue, SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
    }
}
