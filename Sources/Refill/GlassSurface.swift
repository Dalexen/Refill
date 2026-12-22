import AppKit
import SwiftUI

/// The only place that knows about Liquid Glass.
///
/// - macOS 26 and later: real Liquid Glass through `glassEffect`.
/// - macOS 13 to 15: the blurred material system menus use, with a hairline edge and shadow.
///
/// Both respect Reduce Transparency and Increase Contrast without extra work,
/// because the system draws them.
struct GlassSurface: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *), !Self.forceFallback {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(BlurredMaterial(cornerRadius: cornerRadius))
                .overlay(shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
                .background(shape.fill(.black.opacity(0.2)).blur(radius: 8).offset(y: 3))
        }
    }

    /// Previews the older look on a new Mac: `Refill --classic`.
    static let forceFallback = CommandLine.arguments.contains("--classic")
}

/// Lets neighboring glass shapes sample the same backdrop, which glass can't do by itself.
struct GlassGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(macOS 26.0, *), !GlassSurface.forceFallback {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}

extension View {
    func glassSurface(cornerRadius: CGFloat) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius))
    }
}

/// `NSVisualEffectView` blurs what's behind the window; SwiftUI's own materials only blur within it.
private struct BlurredMaterial: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask(cornerRadius: cornerRadius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// Behind-window blur ignores layer corner radius, so it needs a stretchable mask instead.
    private static func mask(cornerRadius radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
