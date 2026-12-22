import AppKit
import RefillCore

/// The state of one service: its latest numbers, or why there aren't any.
@MainActor
final class ServiceStore: ObservableObject, Identifiable {
    let service: Service
    /// The last good reading. Kept when a refresh fails, so the panel can still show it.
    @Published private(set) var snapshot: UsageSnapshot?
    @Published private(set) var error: ProviderError?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isSigningIn = false

    /// Called after each refresh, whether or not it worked.
    var onRefreshed: (() -> Void)?

    private let settings: AppSettings
    private var refreshTask: Task<Void, Never>?
    private var signInTask: Task<Void, Never>?

    init(service: Service, settings: AppSettings) {
        self.service = service
        self.settings = settings
    }

    private var provider: any UsageProvider { service.provider(path: settings.path(for: service)) }

    func refresh() {
        guard refreshTask == nil, !isSigningIn else { return }
        isRefreshing = true
        refreshTask = Task {
            do {
                snapshot = DemoData.isOn ? DemoData.snapshot(for: service) : try await provider.fetchUsage()
                error = nil
            } catch is CancellationError {
                // Nothing to report.
            } catch {
                let reason = error as? ProviderError ?? .failed
                self.error = reason
                // Old numbers only make sense while the same account can still be reached.
                if reason != .temporarilyUnavailable, reason != .failed { snapshot = nil }
            }
            isRefreshing = false
            refreshTask = nil
            onRefreshed?()
        }
    }

    /// Skips the fetch if the numbers are under a minute old.
    func refreshIfStale() {
        if let snapshot, error == nil, Date().timeIntervalSince(snapshot.fetchedAt) < 60 { return }
        refresh()
    }

    /// The limit to show in the menu bar, following the user's choice where the plan has it.
    func limit(following tracked: TrackedLimit) -> UsageLimit? {
        guard let snapshot else { return nil }
        switch tracked {
        case .automatic: return snapshot.mostPressing
        case .session: return snapshot.fullest(.session) ?? snapshot.mostPressing
        case .weekly: return snapshot.fullest(.weekly) ?? snapshot.mostPressing
        }
    }

    // MARK: Connecting

    func signIn() {
        guard signInTask == nil else { return }
        isSigningIn = true
        signInTask = Task {
            try? await provider.signIn()
            isSigningIn = false
            signInTask = nil
            refresh()
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    /// Lets the user point at the tool when it's installed somewhere unusual.
    func chooseTool() {
        let panel = NSOpenPanel()
        panel.message = "Choose the \(service.command) command"
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.setPath(url.path, for: service)
        refresh()
    }

    func findToolAutomatically() {
        settings.setPath(nil, for: service)
        refresh()
    }
}
