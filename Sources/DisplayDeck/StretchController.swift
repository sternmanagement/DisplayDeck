import AppKit
import Carbon.HIToolbox
import CoreGraphics
import VirtualDisplayBridge

/// A gaming resolution preset like 1440 × 1080.
struct StretchPreset: Identifiable, Hashable, Codable {
    var width: Int
    var height: Int
    var note: String = ""
    var id: String { "\(width)x\(height)" }
    var aspect: String { aspectName(width, height) }

    static let builtIns: [StretchPreset] = [
        .init(width: 1440, height: 1080, note: "Classic stretched"),
        .init(width: 1280, height: 960, note: "Lighter 4:3"),
        .init(width: 1024, height: 768, note: "Max FPS"),
        .init(width: 1600, height: 1200, note: "Sharp 4:3"),
        .init(width: 1280, height: 1024, note: "5:4 pro look"),
        .init(width: 1920, height: 1080, note: "16:9 squish"),
    ]
}

/// "Stretched resolution": a virtual display at the gaming resolution becomes the
/// main screen, and the real panel mirrors it, so games only ever see e.g. 1440×1080.
/// Everything is app-scoped: quitting DisplayDeck restores the normal desktop.
@MainActor
final class StretchController: ObservableObject {
    static let shared = StretchController()

    @Published private(set) var active: StretchPreset?
    @Published private(set) var activeRefresh: Int = 60
    @Published private(set) var targetID: CGDirectDisplayID = 0
    @Published private(set) var busy = false
    @Published var message: String?

    @Published var customPresets: [StretchPreset] = [] { didSet { savePresets() } }

    private var virtualDisplay: CGVirtualDisplay?
    private let manager = DisplayManager.shared
    private let renderer = StretchRenderer()
    private let fence = CursorFence()
    private var savedOrigins: [(CGDirectDisplayID, CGPoint)] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: "customPresets"),
           let list = try? JSONDecoder().decode([StretchPreset].self, from: data) { customPresets = list }
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(customPresets) { UserDefaults.standard.set(data, forKey: "customPresets") }
    }

    var lastPreset: StretchPreset {
        let w = UserDefaults.standard.integer(forKey: "lastW"), h = UserDefaults.standard.integer(forKey: "lastH")
        return w > 0 && h > 0 ? StretchPreset(width: w, height: h) : StretchPreset.builtIns[0]
    }
    var lastRefresh: Int { max(UserDefaults.standard.integer(forKey: "lastHz"), 60) }

    func toggle() {
        if active != nil { stop() } else { start(lastPreset, refresh: lastRefresh, on: defaultTarget()) }
    }

    func defaultTarget() -> CGDirectDisplayID {
        manager.displays.first { $0.isBuiltin }?.id ?? CGMainDisplayID()
    }

    func start(_ preset: StretchPreset, refresh: Int, on target: CGDirectDisplayID, confirm: Bool = true) {
        guard !busy else { return }
        if active != nil { stop() }
        guard (320...7680).contains(preset.width), (240...4320).contains(preset.height) else {
            message = "Pick a size between 320×240 and 7680×4320."; return
        }
        busy = true
        message = nil

        let desc = CGVirtualDisplayDescriptor()
        desc.queue = DispatchQueue.main
        desc.name = "DisplayDeck Stretch"
        desc.maxPixelsWide = UInt32(preset.width)
        desc.maxPixelsHigh = UInt32(preset.height)
        // Physical size only affects DPI hints; use a 14" panel's height to keep text sane.
        desc.sizeInMillimeters = CGSize(width: 196.0 * Double(preset.width) / Double(preset.height), height: 196)
        desc.vendorID = 0xD15D
        desc.productID = 0x0001
        desc.serialNum = UInt32(preset.width << 16 | preset.height)

        guard let vd = CGVirtualDisplay(descriptor: desc) else {
            busy = false; message = "macOS wouldn't create the virtual display."; return
        }
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = 0
        settings.modes = [CGVirtualDisplayMode(width: UInt32(preset.width), height: UInt32(preset.height), refreshRate: Double(refresh))]
        guard vd.apply(settings) else {
            busy = false; message = "macOS rejected \(preset.width)×\(preset.height) at \(refresh) Hz."; return
        }
        virtualDisplay = vd
        manager.ownVirtualIDs.insert(vd.displayID)

        // Remember where the real displays sit so stop() can put them back.
        savedOrigins = manager.displays.filter { !$0.isVirtual && $0.mirrorOf == 0 }.map { ($0.id, $0.bounds.origin) }
        let targetWidth = Int32(manager.display(target)?.bounds.width ?? 0)

        waitForDisplay(vd.displayID, tries: 30) { [weak self] ok in
            guard let self else { return }
            guard ok else { self.teardown(); self.busy = false; self.message = "The virtual display never came online."; return }
            // The gaming display becomes main (games and the menu bar live there); the real
            // panel moves beside it and gets covered by the stretched picture.
            // forAppOnly: if DisplayDeck quits or crashes, macOS undoes this by itself.
            let arranged = self.manager.configure(.forAppOnly) { cfg in
                let e = CGConfigureDisplayOrigin(cfg, vd.displayID, 0, 0)
                return e == .success ? CGConfigureDisplayOrigin(cfg, target, -max(targetWidth, 1), 0) : e
            }
            guard arranged else { self.busy = false; self.teardown(); self.message = self.manager.lastError; return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                Task { @MainActor in
                    do {
                        self.renderer.onError = { [weak self] msg in self?.message = msg; self?.stop() }
                        try await self.renderer.start(source: vd.displayID, target: target,
                                                      width: preset.width, height: preset.height, fps: refresh)
                    } catch {
                        self.busy = false
                        self.message = error.localizedDescription
                        self.restoreArrangement()
                        self.teardown()
                        return
                    }
                    self.fence.start(fence: CGDisplayBounds(vd.displayID))
                    self.busy = false
                    self.active = preset
                    self.activeRefresh = refresh
                    self.targetID = target
                    UserDefaults.standard.set(preset.width, forKey: "lastW")
                    UserDefaults.standard.set(preset.height, forKey: "lastH")
                    UserDefaults.standard.set(refresh, forKey: "lastHz")
                    if confirm {
                        self.manager.askToKeep("Stretched \(preset.width) × \(preset.height)",
                                               keep: {}, revert: { [weak self] in self?.stop() })
                    }
                }
            }
        }
    }

    var framesDrawn: Int { renderer.frames }

    func stop() {
        fence.stop()
        renderer.stop()
        guard virtualDisplay != nil else { active = nil; return }
        restoreArrangement()
        teardown()
        active = nil
        targetID = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.manager.refresh() }
    }

    private func restoreArrangement() {
        let saved = savedOrigins
        guard !saved.isEmpty else { return }
        manager.configure(.forAppOnly) { cfg in
            for (id, p) in saved {
                let e = CGConfigureDisplayOrigin(cfg, id, Int32(p.x), Int32(p.y))
                if e != .success { return e }
            }
            return .success
        }
    }

    private func teardown() {
        if let id = virtualDisplay?.displayID { manager.ownVirtualIDs.remove(id) }
        virtualDisplay = nil   // releasing it unplugs the virtual display
        manager.refresh()
    }

    private func waitForDisplay(_ id: CGDirectDisplayID, tries: Int, done: @escaping (Bool) -> Void) {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        CGGetOnlineDisplayList(32, &ids, &count)
        if ids.prefix(Int(count)).contains(id) {
            // Give WindowServer a beat to finish attaching it before reconfiguring.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { done(true) }
        } else if tries <= 0 {
            done(false)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.waitForDisplay(id, tries: tries - 1, done: done) }
        }
    }
}

/// System-wide shortcuts that work even while a game is fullscreen.
///  ⌃⌥⌘S  toggle stretched mode     ⌃⌥⌘R  panic: undo everything back to normal
final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef?] = []

    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            DispatchQueue.main.async {
                switch hk.id {
                case 1: StretchController.shared.toggle()
                case 2:
                    DisplayManager.shared.resolvePending(keep: false)
                    StretchController.shared.stop()
                default: break
                }
            }
            return noErr
        }, 1, &spec, nil, nil)

        let mods = UInt32(controlKey | optionKey | cmdKey)
        for (id, key) in [(UInt32(1), kVK_ANSI_S), (UInt32(2), kVK_ANSI_R)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), mods, EventHotKeyID(signature: OSType(0x44444B59), id: id),
                                GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }
}
