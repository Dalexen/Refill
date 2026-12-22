import AppKit
import RefillCore

/// Draws the little usage bar for the menu bar.
enum MenuBarImage {
    private static let size = NSSize(width: 30, height: 16)

    /// - Parameter percent: 0...100, or nil when there's nothing to show yet.
    static func bar(percent: Double?, severity: LimitSeverity) -> NSImage {
        // The handler runs each time the image is drawn, so dynamic colors
        // follow the menu bar between light and dark.
        let image = NSImage(size: size, flipped: false) { rect in
            let track = NSRect(x: 1, y: rect.midY - 4.5, width: rect.width - 2, height: 9)
            let outline = NSBezierPath(roundedRect: track.insetBy(dx: 0.6, dy: 0.6), xRadius: 3.9, yRadius: 3.9)
            outline.lineWidth = 1.2
            NSColor.labelColor.withAlphaComponent(percent == nil ? 0.35 : 0.6).setStroke()
            outline.stroke()

            guard let percent, percent > 0 else { return true }
            let inner = track.insetBy(dx: 2.4, dy: 2.4)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: inner, xRadius: 2.1, yRadius: 2.1).addClip()
            fill(for: severity).setFill()
            // At least a sliver, so 1% doesn't look like nothing.
            NSRect(x: inner.minX, y: inner.minY, width: max(1.5, inner.width * percent / 100),
                   height: inner.height).fill()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        // Template images let the system tint them, but lose color, so only plain bars use it.
        image.isTemplate = severity == .normal
        return image
    }

    private static func fill(for severity: LimitSeverity) -> NSColor {
        switch severity {
        case .normal: return .labelColor
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }
}
