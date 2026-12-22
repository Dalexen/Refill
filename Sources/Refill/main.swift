import AppKit

// A plain AppKit entry point: the app has no main window or Dock icon,
// so there's no SwiftUI `App` scene to declare.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
