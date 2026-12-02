// Draws the DisplayDeck app icon into an .iconset folder. Run by build.sh.
import AppKit

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024

    // Rounded tile with a deep blue-violet gradient.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.18, blue: 0.42, alpha: 1), NSColor(red: 0.05, green: 0.06, blue: 0.16, alpha: 1)])!
        .draw(in: tile, angle: -90)

    // Screen bezel and glass.
    let screen = NSRect(x: 200 * s, y: 330 * s, width: 624 * s, height: 400 * s)
    NSColor(white: 0.92, alpha: 1).setFill()
    NSBezierPath(roundedRect: screen, xRadius: 34 * s, yRadius: 34 * s).fill()
    let glass = screen.insetBy(dx: 22 * s, dy: 22 * s)
    let glassPath = NSBezierPath(roundedRect: glass, xRadius: 16 * s, yRadius: 16 * s)
    NSGradient(colors: [NSColor(red: 0.27, green: 0.62, blue: 1.0, alpha: 1), NSColor(red: 0.58, green: 0.33, blue: 1.0, alpha: 1)])!
        .draw(in: glassPath, angle: -30)

    // Stretched crosshair: an ellipse wider than tall.
    NSColor.white.setStroke()
    let c = NSPoint(x: glass.midX, y: glass.midY)
    let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 150 * s, y: c.y - 100 * s, width: 300 * s, height: 200 * s))
    ring.lineWidth = 22 * s; ring.stroke()
    let cross = NSBezierPath()
    cross.move(to: NSPoint(x: c.x - 70 * s, y: c.y)); cross.line(to: NSPoint(x: c.x + 70 * s, y: c.y))
    cross.move(to: NSPoint(x: c.x, y: c.y - 46 * s)); cross.line(to: NSPoint(x: c.x, y: c.y + 46 * s))
    cross.lineWidth = 18 * s; cross.lineCapStyle = .round; cross.stroke()

    // Stretch arrows under the screen.
    let arrow = NSBezierPath()
    let y = 245 * s
    arrow.move(to: NSPoint(x: 260 * s, y: y)); arrow.line(to: NSPoint(x: 764 * s, y: y))
    arrow.move(to: NSPoint(x: 310 * s, y: y + 42 * s)); arrow.line(to: NSPoint(x: 260 * s, y: y)); arrow.line(to: NSPoint(x: 310 * s, y: y - 42 * s))
    arrow.move(to: NSPoint(x: 714 * s, y: y + 42 * s)); arrow.line(to: NSPoint(x: 764 * s, y: y)); arrow.line(to: NSPoint(x: 714 * s, y: y - 42 * s))
    arrow.lineWidth = 26 * s; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    NSColor(white: 0.92, alpha: 1).setStroke(); arrow.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = draw(CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try! data.write(to: dir.appendingPathComponent(name))
    }
}
