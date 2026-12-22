import AppKit
import Combine
import RefillCore

/// Holds a store per service and decides when they fetch new numbers.
@MainActor
final class UsageStore: ObservableObject {
    private let all: [ServiceStore]
    private let settings: AppSettings
    private var timer: Timer?
    private var observers: Set<AnyCancellable> = []

    init(settings: AppSettings) {
        self.settings = settings
        all = Service.allCases.map { ServiceStore(service: $0, settings: settings) }
        for store in all {
            store.onRefreshed = { [weak self] in self?.scheduleNext() }
            // Views and the menu bar item can watch this one object for changes in any service.
            store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &observers)
        }
    }

    /// The services that are turned on, in a fixed order.
    var active: [ServiceStore] { all.filter { settings.enabledServices.contains($0.service) } }
    var isRefreshing: Bool { active.contains(where: \.isRefreshing) }
    /// The age of the oldest numbers on screen.
    var oldestReading: Date? { active.compactMap(\.snapshot?.fetchedAt).min() }
    var hasStaleNumbers: Bool { active.contains { $0.error != nil && $0.snapshot != nil } }

    func start() {
        refresh()
        // Timers don't fire during sleep, so catch up on wake.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observers)
        settings.$refreshMinutes.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleNext() }
            .store(in: &observers)
    }

    func refresh() { active.forEach { $0.refresh() } }
    func refreshIfStale() { active.forEach { $0.refreshIfStale() } }

    func setEnabled(_ service: Service, _ isOn: Bool) {
        objectWillChange.send()
        settings.setEnabled(service, isOn)
        if isOn { refreshIfStale() }
    }

    /// What the menu bar item should show: one limit, or one per service.
    var menuBarItems: [(service: Service, limit: UsageLimit?)] {
        let items = active.map { (service: $0.service, limit: $0.limit(following: settings.tracked)) }
        func only(_ service: Service) -> [(service: Service, limit: UsageLimit?)] {
            let match = items.filter { $0.service == service }
            return match.isEmpty ? Array(items.prefix(1)) : match
        }
        switch settings.source {
        case .both: return items
        case .claude: return only(.claude)
        case .antigravity: return only(.antigravity)
        case .automatic:
            // Services without numbers count as -1, so one that's signed out never hides one that isn't.
            return items.max { ($0.limit?.percent ?? -1) < ($1.limit?.percent ?? -1) }.map { [$0] } ?? []
        }
    }

    /// Waits for the chosen interval, or until just after the next reset if that comes first.
    private func scheduleNext() {
        timer?.invalidate()
        let now = Date()
        var next = now.addingTimeInterval(Double(settings.refreshMinutes) * 60)
        if let reset = active.compactMap({ $0.snapshot?.nextReset(after: now) }).min() {
            next = min(next, reset.addingTimeInterval(5))
        }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 5
        // Common modes keep it firing while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
