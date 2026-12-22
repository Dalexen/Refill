import AppKit
import RefillCore

/// Draws the menu bar item: a gauge per service, each with optional text.
///
/// Everything goes into one image because NSStatusBarButton holds only one image and one title,
/// which isn't enough for two gauges side by side.
enum MenuBarImage {
    struct Item {
        /// Shown before the gauge to tell services apart, such as "C".
        let prefix: String?
        /// 0...100, or nil when there's nothing to show yet.
        let percent: Double?
        let severity: LimitSeverity
        /// Shown after the gauge, such as "62%".
        let text: String?
    }

    private static let height: CGFloat = 18
    private static let barSize = NSSize(width: 44, height: 13)
    private static let ringDiameter: CGFloat = 17
    private static let gap: CGFloat = 5
    private static let itemGap: CGFloat = 11
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)

    static func make(_ items: [Item], shape: GaugeShape) -> NSImage {
        let gaugeSize = shape == .bar ? barSize : NSSize(width: ringDiameter, height: ringDiameter)
        func width(_ text: String?) -> CGFloat { text.map { ceil(attributed($0).size().width) + gap } ?? 0 }
        let widths = items.map { width($0.prefix) + gaugeSize.width + width($0.text) }
        let total = widths.reduce(0, +) + itemGap * CGFloat(max(items.count - 1, 0))

        // The handler runs each time the image is drawn, so dynamic colors
        // follow the menu bar between light and dark.
        let image = NSImage(size: NSSize(width: max(total, 1), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (item, itemWidth) in zip(items, widths) {
                var cursor = x
                if let prefix = item.prefix {
                    draw(prefix, at: cursor)
                    cursor += width(prefix)
                }
                let frame = NSRect(x: cursor, y: (height - gaugeSize.height) / 2,
                                   width: gaugeSize.width, height: gaugeSize.height)
                switch shape {
                case .bar: drawBar(item, in: frame)
                case .ring: drawRing(item, in: frame)
                }
                if let text = item.text { draw(text, at: frame.maxX + gap) }
                x += itemWidth + itemGap
            }
            return true
        }
        // Template images let the system tint them, but lose color, so only plain gauges use it.
        image.isTemplate = items.allSatisfy { $0.severity == .normal }
        return image
    }

    // MARK: Parts

    private static func drawBar(_ item: Item, in frame: NSRect) {
        let outline = NSBezierPath(roundedRect: frame.insetBy(dx: 0.75, dy: 0.75), xRadius: 4.5, yRadius: 4.5)
        outline.lineWidth = 1.5
        trackColor(item).setStroke()
        outline.stroke()

        guard let percent = item.percent, percent > 0 else { return }
        let inner = frame.insetBy(dx: 3, dy: 3)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: inner, xRadius: 2.25, yRadius: 2.25).addClip()
        fillColor(item.severity).setFill()
        // At least a sliver, so 1% doesn't look like nothing.
        NSRect(x: inner.minX, y: inner.minY, width: max(2, inner.width * percent / 100), height: inner.height).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawRing(_ item: Item, in frame: NSRect) {
        let lineWidth: CGFloat = 3
        let track = NSBezierPath(ovalIn: frame.insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
        track.lineWidth = lineWidth
        trackColor(item).withAlphaComponent(0.28).setStroke()
        track.stroke()

        guard let percent = item.percent, percent > 0 else { return }
        let arc = NSBezierPath()
        // Clockwise from the top.
        arc.appendArc(withCenter: NSPoint(x: frame.midX, y: frame.midY), radius: (frame.width - lineWidth) / 2,
                      startAngle: 90, endAngle: 90 - 3.6 * max(percent, 3), clockwise: true)
        arc.lineWidth = lineWidth
        arc.lineCapStyle = percent < 97 ? .round : .butt
        fillColor(item.severity).setStroke()
        arc.stroke()
    }

    private static func draw(_ text: String, at x: CGFloat) {
        let string = attributed(text)
        string.draw(at: NSPoint(x: x, y: (height - string.size().height) / 2))
    }

    private static func attributed(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
    }

    private static func trackColor(_ item: Item) -> NSColor {
        .labelColor.withAlphaComponent(item.percent == nil ? 0.35 : 0.65)
    }

    private static func fillColor(_ severity: LimitSeverity) -> NSColor {
        switch severity {
        case .normal: return .labelColor
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }
}
