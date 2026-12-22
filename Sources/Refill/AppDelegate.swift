import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let settings = AppSettings()
        let store = UsageStore(settings: settings)
        statusItem = StatusItemController(store: store, settings: settings)
        store.start()
    }
}
