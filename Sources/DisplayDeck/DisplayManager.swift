import AppKit
import CoreGraphics

/// One way a display can be driven: logical size, backing pixels and refresh rate.
struct ModeInfo: Identifiable, Hashable {
    let id: Int32            // ioDisplayModeID
    let width: Int           // logical points ("looks like")
    let height: Int
    let pixelWidth: Int      // real pixels rendered
    let pixelHeight: Int
    let refresh: Double
    let isNative: Bool
    let mode: CGDisplayMode

    var isHiDPI: Bool { pixelWidth > width }
    var sizeKey: String { "\(width)x\(height)\(isHiDPI ? "@2x" : "")" }
    var refreshLabel: String { refresh > 0 ? "\(Int(refresh.rounded())) Hz" : "Default" }
    var aspectLabel: String { aspectName(width, height) }

    static func == (a: ModeInfo, b: ModeInfo) -> Bool { a.id == b.id && a.refresh == b.refresh }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(refresh) }

    init(_ m: CGDisplayMode) {
        id = m.ioDisplayModeID
        width = m.width; height = m.height
        pixelWidth = m.pixelWidth; pixelHeight = m.pixelHeight
        refresh = m.refreshRate
        isNative = (m.ioFlags & 0x0200_0000) != 0   // kDisplayModeNativeFlag
        mode = m
    }
}

/// A group of modes with the same size, one per refresh rate.
struct ResolutionGroup: Identifiable {
    let id: String
    let width: Int, height: Int
    let isHiDPI: Bool
    let isNative: Bool
    var modes: [ModeInfo]
    var aspectLabel: String { aspectName(width, height) }
}

struct DisplayInfo: Identifiable, Hashable {
    let id: CGDirectDisplayID
    var name: String
    var isBuiltin: Bool
    var isMain: Bool
    var isVirtual: Bool
    var bounds: CGRect
    var current: ModeInfo?
    var modes: [ModeInfo]
    var mirrorOf: CGDirectDisplayID      // 0 = not mirroring anything
    var rotation: Double

    static func == (a: DisplayInfo, b: DisplayInfo) -> Bool {
        a.id == b.id && a.current == b.current && a.isMain == b.isMain && a.mirrorOf == b.mirrorOf
            && a.bounds == b.bounds && a.name == b.name && a.modes.count == b.modes.count
    }
    func hash(into h: inout Hasher) { h.combine(id) }

    var symbol: String { isVirtual ? "rectangle.dashed" : (isBuiltin ? "laptopcomputer" : "display") }

    func groups(showLowRes: Bool) -> [ResolutionGroup] {
        var order: [String] = []
        var dict: [String: ResolutionGroup] = [:]
        for m in modes {
            // On Retina panels the 1x copies of every size are noise unless asked for.
            if !showLowRes && isBuiltin && !m.isHiDPI && !m.isNative { continue }
            if dict[m.sizeKey] == nil {
                order.append(m.sizeKey)
                dict[m.sizeKey] = ResolutionGroup(id: m.sizeKey, width: m.width, height: m.height,
                                                  isHiDPI: m.isHiDPI, isNative: m.isNative, modes: [])
            }
            if !dict[m.sizeKey]!.modes.contains(where: { Int($0.refresh.rounded()) == Int(m.refresh.rounded()) }) {
                dict[m.sizeKey]!.modes.append(m)
            }
        }
        return order.compactMap { dict[$0] }.sorted {
            $0.width * $0.height == $1.width * $1.height ? $0.isHiDPI && !$1.isHiDPI
                : $0.width * $0.height > $1.width * $1.height
        }
    }
}

func aspectName(_ w: Int, _ h: Int) -> String {
    let r = Double(w) / Double(h)
    let known: [(String, Double)] = [("4:3", 4/3), ("5:4", 5/4), ("16:10", 16/10), ("16:9", 16/9),
                                     ("21:9", 64/27), ("3:2", 3/2), ("1:1", 1), ("32:9", 32/9)]
    if let k = known.min(by: { abs($0.1 - r) < abs($1.1 - r) }), abs(k.1 - r) < 0.04 { return k.0 }
    return String(format: "%.2f:1", r)
}

/// A change that rolls itself back unless the user confirms it in time.
struct PendingChange: Identifiable {
    let id = UUID()
    let title: String
    let deadline: Date
    let keep: () -> Void
    let revert: () -> Void
}

@MainActor
final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    @Published private(set) var displays: [DisplayInfo] = []
    @Published var pending: PendingChange?
    @Published var lastError: String?

    /// Display IDs of virtual displays this app created (filled by StretchController).
    var ownVirtualIDs: Set<CGDirectDisplayID> = []

    private var revertTimer: Timer?

    private init() {
        refresh()
        let ptr = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, ctx in
            guard !flags.contains(.beginConfigurationFlag), let ctx else { return }
            let me = Unmanaged<DisplayManager>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { me.refresh() }
        }, ptr)
    }

    func refresh() {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        CGGetOnlineDisplayList(32, &ids, &count)
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary

        var out: [DisplayInfo] = []
        for id in ids.prefix(Int(count)) {
            let all = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode] ?? []).map(ModeInfo.init)
            var seen = Set<String>()
            let modes = all.filter { seen.insert("\($0.width)x\($0.height)/\($0.pixelWidth)/\($0.refresh)").inserted }
            let builtin = CGDisplayIsBuiltin(id) != 0
            out.append(DisplayInfo(
                id: id,
                name: displayName(id, builtin: builtin),
                isBuiltin: builtin,
                isMain: CGDisplayIsMain(id) != 0,
                isVirtual: ownVirtualIDs.contains(id),
                bounds: CGDisplayBounds(id),
                current: CGDisplayCopyDisplayMode(id).map(ModeInfo.init),
                modes: modes,
                mirrorOf: CGDisplayMirrorsDisplay(id),
                rotation: CGDisplayRotation(id)))
        }
        func rank(_ d: DisplayInfo) -> Int { d.isBuiltin ? 0 : d.isVirtual ? 2 : 1 }
        out.sort { rank($0) == rank($1) ? $0.id < $1.id : rank($0) < rank($1) }
        if out != displays { displays = out }
    }

    func display(_ id: CGDirectDisplayID) -> DisplayInfo? { displays.first { $0.id == id } }

    private func displayName(_ id: CGDirectDisplayID, builtin: Bool) -> String {
        if ownVirtualIDs.contains(id) { return "Stretch Display" }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let s = NSScreen.screens.first(where: { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }) {
            return s.localizedName
        }
        return builtin ? "Built-in Display" : "Display \(id)"
    }

    // MARK: - Changes

    @discardableResult
    func configure(_ option: CGConfigureOption = .forSession,
                   _ body: (CGDisplayConfigRef?) -> CGError) -> Bool {
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { lastError = "Couldn't start a display change."; return false }
        let err = body(cfg)
        guard err == .success else {
            CGCancelDisplayConfiguration(cfg)
            lastError = "macOS refused the change (error \(err.rawValue))."
            return false
        }
        let done = CGCompleteDisplayConfiguration(cfg, option)
        if done != .success { lastError = "macOS refused the change (error \(done.rawValue))."; return false }
        lastError = nil
        refresh()
        return true
    }

    /// Switches resolution/refresh. Reverts automatically after 15 s unless kept.
    func setMode(_ mode: ModeInfo, on id: CGDirectDisplayID) {
        guard let old = display(id)?.current, old != mode else { return }
        guard configure(.forSession, { CGConfigureDisplayWithDisplayMode($0, id, mode.mode, nil) }) else { return }
        let label = "\(mode.width) × \(mode.height) at \(mode.refreshLabel)"
        askToKeep(label,
                  keep: { [weak self] in self?.configure(.permanently) { CGConfigureDisplayWithDisplayMode($0, id, mode.mode, nil) } },
                  revert: { [weak self] in self?.configure { CGConfigureDisplayWithDisplayMode($0, id, old.mode, nil) } })
    }

    /// Moves `id` to the origin so it gets the menu bar and becomes the main display.
    func makeMain(_ id: CGDirectDisplayID) {
        guard let target = display(id), !target.isMain else { return }
        let dx = target.bounds.minX, dy = target.bounds.minY
        let movable = displays.filter { $0.mirrorOf == 0 }
        configure(.permanently) { cfg in
            for d in movable {
                let e = CGConfigureDisplayOrigin(cfg, d.id, Int32(d.bounds.minX - dx), Int32(d.bounds.minY - dy))
                if e != .success { return e }
            }
            return .success
        }
    }

    /// Mirror `id` so it shows the same picture as `master` (0 stops mirroring).
    func mirror(_ id: CGDirectDisplayID, of master: CGDirectDisplayID) {
        configure(.permanently) { CGConfigureDisplayMirrorOfDisplay($0, id, master) }
    }

    /// Put a display back to the mode macOS marks as default.
    func resetToDefault(_ id: CGDirectDisplayID) {
        guard let d = display(id),
              let native = d.modes.first(where: { $0.isNative && $0.isHiDPI }) ?? d.modes.first(where: \.isNative) else { return }
        setMode(native, on: id)
    }

    func askToKeep(_ title: String, seconds: TimeInterval = 15, keep: @escaping () -> Void, revert: @escaping () -> Void) {
        revertTimer?.invalidate()
        pending = PendingChange(title: title, deadline: Date().addingTimeInterval(seconds), keep: keep, revert: revert)
        revertTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.resolvePending(keep: false) }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func resolvePending(keep: Bool) {
        revertTimer?.invalidate(); revertTimer = nil
        guard let p = pending else { return }
        pending = nil
        keep ? p.keep() : p.revert()
    }
}

// MARK: - Brightness (DisplayServices, built-in panels and Apple displays)

enum Brightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getFn: GetFn? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

    static func get(_ id: CGDirectDisplayID) -> Float? {
        var v: Float = 0
        guard let getFn, getFn(id, &v) == 0 else { return nil }
        return v
    }

    static func set(_ id: CGDirectDisplayID, _ value: Float) {
        _ = setFn?(id, max(0, min(1, value)))
    }
}
