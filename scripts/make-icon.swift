// Draws the app icon and writes an .iconset folder for iconutil.
// Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

/// Draws on Apple's 1024-point icon grid, scaled to `pixels`.
func icon(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    func color(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    // Tile
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x0A4A5C), ending: color(0x17809A))!.draw(in: tile, angle: 90)
    // Gauge
    let gauge = NSRect(x: 212, y: 402, width: 600, height: 220)
    let outline = NSBezierPath(roundedRect: gauge.insetBy(dx: 16, dy: 16), xRadius: 94, yRadius: 94)
    outline.lineWidth = 32
    NSColor.white.setStroke()
    outline.stroke()
    let inner = gauge.insetBy(dx: 58, dy: 58)
    NSBezierPath(roundedRect: inner, xRadius: 52, yRadius: 52).addClip()
    color(0xFFD25E).setFill()
    NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: inner.width * 0.62, height: inner.height),
                 xRadius: 52, yRadius: 52).fill()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try icon(pixels: size).write(to: output.appendingPathComponent("icon_\(size)x\(size).png"))
    try icon(pixels: size * 2).write(to: output.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
