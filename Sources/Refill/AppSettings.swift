import Foundation
import ServiceManagement

/// How usage is drawn, both in the menu bar and in the panel.
enum GaugeShape: String, CaseIterable, Identifiable {
    case bar, ring
    var id: Self { self }
    var title: String { self == .bar ? "Bar" : "Ring" }
}

/// Which service the menu bar item shows.
enum MenuBarSource: String, CaseIterable, Identifiable {
    case automatic, claude, antigravity, both
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: return "Whichever Is Fuller"
        case .claude: return "Claude"
        case .antigravity: return "Antigravity"
        case .both: return "Both, Side by Side"
        }
    }
}

/// Which of a service's limits the menu bar item follows.
enum TrackedLimit: String, CaseIterable, Identifiable {
    case automatic, session, weekly
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: return "Most Pressing Limit"
        case .session: return "Current Session"
        case .weekly: return "This Week"
        }
    }
}

/// User preferences, saved in UserDefaults.
///
/// `ObservableObject` rather than `@Observable`, which needs macOS 14.
@MainActor
final class AppSettings: ObservableObject {
    static let refreshChoices = [2, 5, 15, 30]

    @Published var shape: GaugeShape { didSet { defaults.set(shape.rawValue, forKey: "gaugeShape") } }
    @Published var showsPercent: Bool { didSet { defaults.set(showsPercent, forKey: "showsPercent") } }
    @Published var showsReset: Bool { didSet { defaults.set(showsReset, forKey: "showsReset") } }
    @Published var source: MenuBarSource { didSet { defaults.set(source.rawValue, forKey: "menuBarSource") } }
    @Published var tracked: TrackedLimit { didSet { defaults.set(tracked.rawValue, forKey: "trackedLimit") } }
    @Published var refreshMinutes: Int { didSet { defaults.set(refreshMinutes, forKey: "refreshMinutes") } }
    @Published private var enabled: Set<Service>

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Version 1.0 kept these as one "menuBarStyle" choice.
        let oldStyle = defaults.string(forKey: "menuBarStyle")
        shape = defaults.string(forKey: "gaugeShape").flatMap(GaugeShape.init) ?? .bar
        showsPercent = defaults.object(forKey: "showsPercent") == nil
            ? oldStyle != "bar" : defaults.bool(forKey: "showsPercent")
        showsReset = defaults.object(forKey: "showsReset") == nil
            ? oldStyle == "barPercentAndReset" : defaults.bool(forKey: "showsReset")
        source = defaults.string(forKey: "menuBarSource").flatMap(MenuBarSource.init) ?? .automatic
        tracked = defaults.string(forKey: "trackedLimit").flatMap(TrackedLimit.init) ?? .automatic
        let minutes = defaults.integer(forKey: "refreshMinutes")
        refreshMinutes = Self.refreshChoices.contains(minutes) ? minutes : 5
        enabled = Set(Service.allCases.filter {
            defaults.object(forKey: "\($0.rawValue)Enabled") == nil
                ? $0.isOnByDefault : defaults.bool(forKey: "\($0.rawValue)Enabled")
        })
        if enabled.isEmpty { enabled = [.claude] }
    }

    // MARK: Services

    /// In a fixed order, never empty.
    var enabledServices: [Service] { Service.allCases.filter(enabled.contains) }

    func setEnabled(_ service: Service, _ isOn: Bool) {
        if isOn { enabled.insert(service) } else if enabled.count > 1 { enabled.remove(service) }
        defaults.set(enabled.contains(service), forKey: "\(service.rawValue)Enabled")
    }

    /// Where the tool is when it was picked by hand; nil means find it automatically.
    func path(for service: Service) -> String? { defaults.string(forKey: "\(service.rawValue)Path") }

    func setPath(_ path: String?, for service: Service) {
        objectWillChange.send()
        defaults.set(path, forKey: "\(service.rawValue)Path")
    }

    // MARK: Login item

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
