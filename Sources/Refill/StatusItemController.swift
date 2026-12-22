import AppKit
import Combine
import RefillCore

/// Manages the menu bar item: draws it, keeps it current, and toggles the panel.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: UsageStore
    private let settings: AppSettings
    private let panel: PanelController
    private var observers: Set<AnyCancellable> = []

    init(store: UsageStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        panel = PanelController(store: store, settings: settings)
        super.init()

        item.autosaveName = "Refill"
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.onVisibilityChange = { [weak self] visible in self?.item.button?.highlight(visible) }

        // objectWillChange fires before the new value lands; hopping to the next
        // run loop pass means update() reads the value after the change.
        store.objectWillChange.merge(with: settings.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &observers)
        // Keeps the countdown moving between refreshes.
        Timer.publish(every: 30, tolerance: 5, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.update() }
            .store(in: &observers)
        update()

        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.togglePanel() }
        }
    }

    @objc private func togglePanel() {
        guard let button = item.button else { return }
        panel.toggle(below: button)
        // The button clears its own highlight when the click ends, so set it again afterwards.
        DispatchQueue.main.async { [self] in button.highlight(panel.isVisible) }
    }

    private func update() {
        guard let button = item.button else { return }
        let limit = store.trackedLimit
        button.image = MenuBarImage.bar(percent: limit?.percent, severity: limit?.severity ?? .normal)

        var parts: [String] = []
        if let limit {
            if settings.style != .bar { parts.append("\(Int(limit.percent.rounded()))%") }
            if settings.style == .barPercentAndReset, let reset = limit.resetsAt {
                parts.append(ResetText.countdown(to: reset, from: Date()))
            }
        }
        button.imagePosition = parts.isEmpty ? .imageOnly : .imageLeading
        button.attributedTitle = NSAttributedString(
            string: parts.isEmpty ? "" : " " + parts.joined(separator: "  "),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
        )

        let description = limit.map { limit in
            var text = "\(limit.title): \(Int(limit.percent.rounded()))% used"
            if let reset = limit.resetsAt { text += ", resets in \(ResetText.countdown(to: reset, from: Date()))" }
            return text
        } ?? "Claude usage not available"
        button.toolTip = description
        button.setAccessibilityLabel(description)
    }
}
