import AppKit
import SwiftUI

/// Shows the usage panel under the menu bar item.
///
/// A borderless panel rather than NSPopover: a popover draws its own background and arrow,
/// which would sit behind the Liquid Glass and spoil it.
@MainActor
final class PanelController {
    var onVisibilityChange: ((Bool) -> Void)?
    var isVisible: Bool { panel.isVisible }

    private let store: UsageStore
    private let panel = KeyablePanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
    )
    /// The point the panel hangs from: horizontal center of the item, bottom of the menu bar.
    private var anchor = NSPoint.zero
    private var contentSize = NSSize.zero
    private var outsideClicks: Any?
    private var spaceObserver: NSObjectProtocol?

    init(store: UsageStore, settings: AppSettings) {
        self.store = store
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass and material backgrounds bring their own shadows.
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        panel.animationBehavior = .utilityWindow
        panel.onCancel = { [weak self] in self?.close() }

        let root = PanelView(store: store, settings: settings) { [weak self] size in
            self?.contentSize = size
            self?.layout()
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
    }

    func toggle(below button: NSStatusBarButton) {
        if panel.isVisible { close() } else { open(below: button) }
    }

    private func open(below button: NSStatusBarButton) {
        guard let window = button.window else { return }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        anchor = NSPoint(x: frame.midX, y: frame.minY)
        store.refreshIfStale()
        panel.contentView?.layoutSubtreeIfNeeded()
        layout()
        panel.makeKeyAndOrderFront(nil)
        onVisibilityChange?(true)

        // Global monitors only see clicks in other apps, so clicks in the panel don't close it.
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    private func close() {
        panel.orderOut(nil)
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        outsideClicks = nil
        spaceObserver = nil
        onVisibilityChange?(false)
    }

    /// Keeps the top edge fixed while content grows or shrinks, and stays on screen.
    private func layout() {
        guard contentSize.width > 0, anchor != .zero else { return }
        var origin = NSPoint(x: anchor.x - contentSize.width / 2, y: anchor.y - contentSize.height)
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX), visible.maxX - contentSize.width)
        }
        panel.setFrame(NSRect(origin: origin, size: contentSize), display: true)
    }
}

/// Borderless windows refuse keyboard focus by default, which would break Escape and Tab.
private final class KeyablePanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}
