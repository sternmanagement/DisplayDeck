// Draws the DMG window background (drag-to-Applications arrow). Run by make-dmg.sh.
//   swift Scripts/MakeDMGBackground.swift out.png
import AppKit

let W: CGFloat = 660, H: CGFloat = 420
let scale: CGFloat = 2   // Retina-sharp; make-dmg.sh sets the 1x DPI
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Light background: Finder always draws icon labels in dark text.
NSGradient(colors: [NSColor(red: 0.97, green: 0.97, blue: 1.0, alpha: 1),
                    NSColor(red: 0.89, green: 0.90, blue: 0.97, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, y: CGFloat) {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(red: 0.08, green: 0.09, blue: 0.20, alpha: alpha),
        .paragraphStyle: p]
    (s as NSString).draw(in: NSRect(x: 20, y: y, width: W - 40, height: size * 1.5), withAttributes: attrs)
}

text("Install DisplayDeck", size: 24, weight: .bold, alpha: 0.95, y: H - 62)
text("Drag the app onto the Applications folder", size: 14, weight: .regular, alpha: 0.65, y: H - 90)

// Arrow between the two icons (icons sit at x=170 and x=490, y=210 from the top).
let arrow = NSBezierPath()
let ay = H - 210
arrow.move(to: NSPoint(x: 262, y: ay)); arrow.line(to: NSPoint(x: 398, y: ay))
arrow.move(to: NSPoint(x: 378, y: ay + 16)); arrow.line(to: NSPoint(x: 398, y: ay)); arrow.line(to: NSPoint(x: 378, y: ay - 16))
arrow.lineWidth = 6; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
NSColor(red: 0.33, green: 0.45, blue: 0.95, alpha: 0.85).setStroke()
arrow.stroke()

text("First open: if macOS says it can't check the app, open System Settings › Privacy & Security", size: 11.5, weight: .regular, alpha: 0.55, y: 44)
text("and click “Open Anyway”. Or install with the one-line command on the GitHub page.", size: 11.5, weight: .regular, alpha: 0.55, y: 26)

NSGraphicsContext.restoreGraphicsState()
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
