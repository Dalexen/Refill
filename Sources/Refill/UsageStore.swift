import AppKit
import Combine
import RefillCore

/// Owns the latest usage numbers and decides when to fetch new ones.
@MainActor
final class UsageStore: ObservableObject {
    /// The last good reading. Kept when a refresh fails, so the panel can still show it.
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var error: ClaudeError?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isSigningIn = false

    private let settings: AppSettings
    private var refreshTask: Task<Void, Never>?
    private var signInTask: Task<Void, Never>?
    private var timer: Timer?
    private var observers: Set<AnyCancellable> = []

    /// Sample numbers for screenshots and design work: `Refill --demo`.
    private let isDemo = CommandLine.arguments.contains("--demo")

    init(settings: AppSettings) {
        self.settings = settings
    }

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

    /// The limit shown in the menu bar, following the user's choice where the plan has it.
    var trackedLimit: UsageLimit? {
        guard let snapshot else { return nil }
        switch settings.tracked {
        case .automatic: return snapshot.mostPressing
        case .session: return snapshot.session ?? snapshot.mostPressing
        case .weekly: return snapshot.weekly ?? snapshot.mostPressing
        }
    }

    // MARK: Refreshing

    func refresh() {
        guard refreshTask == nil, !isSigningIn else { return }
        isRefreshing = true
        refreshTask = Task {
            do {
                snapshot = isDemo ? .demo : try await client.fetchUsage()
                error = nil
            } catch is CancellationError {
                // Nothing to report.
            } catch {
                let reason = error as? ClaudeError ?? .failed
                self.error = reason
                // Old numbers only make sense while the same account can still be reached.
                if reason != .temporarilyUnavailable, reason != .failed { snapshot = nil }
            }
            isRefreshing = false
            refreshTask = nil
            scheduleNext()
        }
    }

    /// Called when the panel opens. Skips the fetch if the numbers are under a minute old.
    func refreshIfStale() {
        if let snapshot, error == nil, Date().timeIntervalSince(snapshot.fetchedAt) < 60 { return }
        refresh()
    }

    /// Waits for the chosen interval, or until just after the next reset if that comes first.
    private func scheduleNext() {
        timer?.invalidate()
        let now = Date()
        var next = now.addingTimeInterval(Double(settings.refreshMinutes) * 60)
        if let reset = snapshot?.nextReset(after: now) { next = min(next, reset.addingTimeInterval(5)) }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 5
        // Common modes keep it firing while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Connecting

    func signIn() {
        guard signInTask == nil else { return }
        isSigningIn = true
        signInTask = Task {
            try? await client.signIn()
            isSigningIn = false
            signInTask = nil
            refresh()
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    /// Lets the user point at Claude Code when it's installed somewhere unusual.
    func chooseClaude() {
        let panel = NSOpenPanel()
        panel.message = "Choose the claude command"
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.claudePath = url.path
        refresh()
    }

    private var client: ClaudeClient { ClaudeClient(override: settings.claudePath) }
}

private extension UsageSnapshot {
    static var demo: UsageSnapshot {
        let now = Date()
        return UsageSnapshot(
            limits: [
                UsageLimit(kind: "session", percent: 62, resetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60), isActive: true),
                UsageLimit(kind: "weekly_all", percent: 38, resetsAt: now.addingTimeInterval(3 * 86400 + 5 * 3600)),
                UsageLimit(kind: "weekly_scoped", scopeName: "Opus", percent: 81,
                           resetsAt: now.addingTimeInterval(3 * 86400 + 5 * 3600), severity: .warning),
            ],
            credits: UsageCredits(used: 1240, limit: 5000, currency: "USD"),
            fetchedAt: now
        )
    }
}
