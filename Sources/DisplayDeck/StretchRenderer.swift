import AppKit
import CoreMedia
import QuartzCore
import ScreenCaptureKit

/// Draws the (invisible) virtual gaming display onto a real panel, scaled to fill
/// every pixel: true stretched resolution with no black bars.
///
/// macOS mirroring always keeps the aspect ratio (pillarboxing a 4:3 picture on a
/// 16:10 laptop), so instead we capture the virtual display with ScreenCaptureKit
/// and show the frames in a borderless, click-through window that covers the panel.
final class StretchRenderer: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var window: NSWindow?
    private let layer = CALayer()
    private let queue = DispatchQueue(label: "DisplayDeck.stretch", qos: .userInteractive)
    private(set) var frames = 0
    var onError: ((String) -> Void)?

    enum Failure: LocalizedError {
        case noPermission, noSource, noScreen
        var errorDescription: String? {
            switch self {
            case .noPermission: "DisplayDeck needs Screen Recording permission to stretch the picture. Turn it on in System Settings › Privacy & Security › Screen & System Audio Recording, then press Start again."
            case .noSource: "Couldn't find the stretch display to capture."
            case .noScreen: "Couldn't find your screen to draw on."
            }
        }
    }

    @MainActor
    func start(source: CGDirectDisplayID, target: CGDirectDisplayID, width: Int, height: Int, fps: Int) async throws {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw Failure.noPermission
        }
        let content: SCShareableContent
        do { content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) }
        catch { throw Failure.noPermission }
        guard let display = content.displays.first(where: { $0.displayID == source }) else { throw Failure.noSource }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let screen = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == target })
        else { throw Failure.noScreen }

        // Click-through window covering the whole panel, above everything incl. the menu bar.
        let win = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
        win.level = .screenSaver
        win.backgroundColor = .black
        win.isOpaque = true
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.isReleasedWhenClosed = false
        win.sharingType = .none                 // never capture ourselves
        win.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        layer.frame = view.bounds
        layer.contentsGravity = .resize         // <- the stretch: fill, ignore aspect ratio
        layer.magnificationFilter = .linear
        layer.minificationFilter = .linear
        layer.backgroundColor = NSColor.black.cgColor
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        win.contentView = view
        win.setFrame(screen.frame, display: true)
        win.orderFrontRegardless()
        window = win

        let cfg = SCStreamConfiguration()
        cfg.width = width
        cfg.height = height
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(fps, 30)))
        cfg.queueDepth = 3
        cfg.showsCursor = true
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.scalesToFit = true
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let s = SCStream(filter: filter, configuration: cfg, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }

    @MainActor
    func stop() {
        if let s = stream { Task { try? await s.stopCapture() } }
        stream = nil
        window?.orderOut(nil)
        window = nil
        layer.contents = nil
        layer.removeFromSuperlayer()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixels = CMSampleBufferGetImageBuffer(buffer),
              let surface = CVPixelBufferGetIOSurface(pixels)?.takeUnretainedValue()
        else { return }
        // Hand the IOSurface straight to Core Animation: zero copies, lowest latency.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        CATransaction.commit()
        frames += 1
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.onError?("Stretching stopped: \(error.localizedDescription)") }
    }
}

/// Keeps the pointer on the gaming display, so it can't drift onto the panel
/// underneath the stretched picture.
final class CursorFence {
    private var monitors: [Any] = []
    private var bounds: CGRect = .zero

    func start(fence: CGRect) {
        stop()
        bounds = fence
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.clamp() }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.clamp(); return e }) { monitors.append(l) }
        clamp()
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func clamp() {
        guard let p = CGEvent(source: nil)?.location, !bounds.isEmpty, !bounds.contains(p) else { return }
        let x = min(max(p.x, bounds.minX), bounds.maxX - 1)
        let y = min(max(p.y, bounds.minY), bounds.maxY - 1)
        CGWarpMouseCursorPosition(CGPoint(x: x, y: y))
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}
