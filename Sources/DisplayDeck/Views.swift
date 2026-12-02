import SwiftUI
import CoreGraphics

enum SidebarItem: Hashable {
    case display(CGDirectDisplayID)
    case stretch
}

struct ContentView: View {
    @ObservedObject var manager = DisplayManager.shared
    @ObservedObject var stretch = StretchController.shared
    // `-startPage display` on the command line opens straight onto the main display.
    @State private var selection: SidebarItem? =
        UserDefaults.standard.string(forKey: "startPage") == "display" ? .display(CGMainDisplayID()) : .stretch

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Gaming") {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Stretched Resolution")
                            Text(verbatim: stretch.active.map { "On · \($0.width)×\($0.height)" } ?? "Off")
                                .font(.caption).foregroundStyle(stretch.active == nil ? Color.secondary : Color.green)
                        }
                    } icon: { Image(systemName: "arrow.left.and.right.square") }
                    .tag(SidebarItem.stretch)
                }
                Section("Displays") {
                    ForEach(manager.displays) { d in
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(d.name)
                                Text(verbatim: d.current.map { "\($0.width) × \($0.height) · \($0.refreshLabel)" } ?? "—")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: d.symbol) }
                        .tag(SidebarItem.display(d.id))
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            switch selection {
            case .display(let id):
                if let d = manager.display(id) { DisplayDetailView(display: d) } else { placeholder }
            case .stretch, .none:
                StretchView()
            }
        }
        .sheet(item: $manager.pending) { p in KeepChangesSheet(change: p) }
        .onChange(of: manager.displays) { _, list in
            if case .display(let id) = selection, !list.contains(where: { $0.id == id }) { selection = .stretch }
        }
    }

    private var placeholder: some View {
        ContentUnavailableView("Display disconnected", systemImage: "display.trianglebadge.exclamationmark")
    }
}

// MARK: - Display detail

struct DisplayDetailView: View {
    let display: DisplayInfo
    @ObservedObject var manager = DisplayManager.shared
    @AppStorage("showLowRes") private var showLowRes = false
    @State private var brightness: Float = 0.5
    @State private var hasBrightness = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ArrangementView(selected: display.id)
                    .frame(height: 170)
                    .padding(14)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))

                header
                controls

                HStack {
                    Text("Resolutions").font(.title3.weight(.semibold))
                    Spacer()
                    Toggle("Show low-resolution (1×) modes", isOn: $showLowRes)
                        .toggleStyle(.switch).controlSize(.small)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(display.groups(showLowRes: showLowRes || !display.isBuiltin)) { g in
                        ResolutionCard(group: g, isCurrent: display.current.map { $0.sizeKey == g.id } ?? false) {
                            pick(g)
                        }
                    }
                }
                if let err = manager.lastError {
                    Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .padding(24)
        }
        .navigationTitle(display.name)
        .onAppear(perform: loadBrightness)
        .onChange(of: display.id) { _, _ in loadBrightness() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(display.name).font(.largeTitle.weight(.bold))
                    if display.isMain { Badge("Main", .blue) }
                    if display.isVirtual { Badge("Virtual", .purple) }
                    if display.mirrorOf != 0 { Badge("Mirroring", .orange) }
                }
                if let m = display.current {
                    Text(verbatim: "\(m.width) × \(m.height) · \(m.refreshLabel) · \(m.aspectLabel)\(m.isHiDPI ? " · Retina (\(m.pixelWidth)×\(m.pixelHeight) px)" : "")")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasBrightness {
                HStack(spacing: 10) {
                    Image(systemName: "sun.min")
                    Slider(value: $brightness, in: 0...1) { _ in }
                        .onChange(of: brightness) { _, v in Brightness.set(display.id, v) }
                    Image(systemName: "sun.max.fill")
                }
                .foregroundStyle(.secondary)
            }
            if let cur = display.current {
                let rates = display.modes.filter { $0.sizeKey == cur.sizeKey }
                    .reduce(into: [ModeInfo]()) { acc, m in if !acc.contains(where: { Int($0.refresh.rounded()) == Int(m.refresh.rounded()) }) { acc.append(m) } }
                    .sorted { $0.refresh > $1.refresh }
                if rates.count > 1 {
                    HStack {
                        Text("Refresh rate").frame(width: 100, alignment: .leading)
                        Picker("Refresh rate", selection: Binding(get: { cur.refresh }, set: { hz in
                            if let m = rates.first(where: { $0.refresh == hz }) { manager.setMode(m, on: display.id) }
                        })) {
                            ForEach(rates, id: \.refresh) { Text($0.refreshLabel).tag($0.refresh) }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
                    }
                }
            }
            HStack(spacing: 10) {
                Button { manager.makeMain(display.id) } label: { Label("Make Main Display", systemImage: "menubar.rectangle") }
                    .disabled(display.isMain || display.mirrorOf != 0)
                let others = manager.displays.filter { $0.id != display.id && $0.mirrorOf == 0 }
                Menu {
                    if display.mirrorOf != 0 {
                        Button("Stop Mirroring") { manager.mirror(display.id, of: kCGNullDirectDisplay) }
                    }
                    ForEach(others) { o in Button("Show same as \(o.name)") { manager.mirror(display.id, of: o.id) } }
                } label: { Label("Mirroring", systemImage: "rectangle.on.rectangle") }
                    .fixedSize()
                    .disabled(others.isEmpty && display.mirrorOf == 0)
                Button { manager.resetToDefault(display.id) } label: { Label("Default Resolution", systemImage: "arrow.counterclockwise") }
                Spacer()
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    private func pick(_ g: ResolutionGroup) {
        let currentHz = display.current?.refresh ?? 0
        let m = g.modes.first { $0.refresh == currentHz } ?? g.modes.max { $0.refresh < $1.refresh }
        if let m { manager.setMode(m, on: display.id) }
    }

    private func loadBrightness() {
        if let b = Brightness.get(display.id) { brightness = b; hasBrightness = true } else { hasBrightness = false }
    }
}

struct Badge: View {
    let text: String, color: Color
    init(_ text: String, _ color: Color) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct ResolutionCard: View {
    let group: ResolutionGroup
    let isCurrent: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                AspectGlyph(width: group.width, height: group.height, highlighted: isCurrent)
                    .frame(height: 44)
                Text(verbatim: "\(group.width) × \(group.height)").font(.headline.monospacedDigit())
                HStack(spacing: 4) {
                    Text(group.aspectLabel)
                    if group.isHiDPI { Text("· Retina") }
                    if group.isNative { Text("· Default").foregroundStyle(.blue) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hover ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// Small rectangle drawn in a mode's aspect ratio.
struct AspectGlyph: View {
    let width: Int, height: Int
    var highlighted = false
    var body: some View {
        GeometryReader { geo in
            let r = CGFloat(width) / CGFloat(height)
            let h = min(geo.size.height, geo.size.width / r)
            RoundedRectangle(cornerRadius: 4)
                .fill(highlighted ? Color.accentColor.gradient : Color.secondary.opacity(0.35).gradient)
                .frame(width: h * r, height: h)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// Mini map of how the displays are arranged, drawn to scale.
struct ArrangementView: View {
    let selected: CGDirectDisplayID
    @ObservedObject var manager = DisplayManager.shared

    var body: some View {
        GeometryReader { geo in
            let shown = manager.displays.filter { $0.mirrorOf == 0 }
            let union = shown.reduce(CGRect.null) { $0.union($1.bounds) }
            let scale = union.isNull ? 1 : min(geo.size.width / union.width, geo.size.height / union.height) * 0.9
            let ox = (geo.size.width - union.width * scale) / 2, oy = (geo.size.height - union.height * scale) / 2
            ZStack(alignment: .topLeading) {
                ForEach(shown) { d in
                    let r = d.bounds
                    let mirrors = manager.displays.filter { $0.mirrorOf == d.id }
                    let isSel = d.id == selected || mirrors.contains { $0.id == selected }
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isSel ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.3))
                        if d.isMain {
                            Rectangle().fill(.white.opacity(0.55)).frame(height: 5).clipShape(.rect(topLeadingRadius: 6, topTrailingRadius: 6))
                        }
                        VStack(spacing: 2) {
                            Image(systemName: d.symbol)
                            Text(d.name).font(.caption2.weight(.medium)).lineLimit(1)
                            if !mirrors.isEmpty {
                                Text(verbatim: "+ \(mirrors.map(\.name).joined(separator: ", "))").font(.caption2).lineLimit(1)
                            }
                        }
                        .foregroundStyle(isSel ? .white : .primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: r.width * scale - 3, height: r.height * scale - 3)
                    .offset(x: ox + (r.minX - union.minX) * scale, y: oy + (r.minY - union.minY) * scale)
                }
            }
        }
    }
}

// MARK: - Stretched resolution

struct StretchView: View {
    @ObservedObject var stretch = StretchController.shared
    @ObservedObject var manager = DisplayManager.shared
    @AppStorage("lastW") private var width = 1440
    @AppStorage("lastH") private var height = 1080
    @AppStorage("lastHz") private var refresh = 60
    @State private var target: CGDirectDisplayID = 0

    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stretched Resolution").font(.largeTitle.weight(.bold))
                    Text("Run your Mac at a gaming resolution like 1440 × 1080. Games see that size, and your screen shows it. Quit DisplayDeck or press ⌃⌥⌘R anytime to go back to normal.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                statusCard

                Text("Presets").font(.title3.weight(.semibold))
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(StretchPreset.builtIns + stretch.customPresets) { p in
                        PresetCard(preset: p, selected: p.width == width && p.height == height,
                                   custom: stretch.customPresets.contains(p)) {
                            width = p.width; height = p.height
                        } onDelete: {
                            stretch.customPresets.removeAll { $0 == p }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text("Custom size").frame(width: 100, alignment: .leading)
                        TextField("Width", value: $width, format: .number.grouping(.never)).frame(width: 80)
                        Text("×")
                        TextField("Height", value: $height, format: .number.grouping(.never)).frame(width: 80)
                        Text(aspectName(max(width, 1), max(height, 1))).foregroundStyle(.secondary).frame(width: 60)
                        Button("Save Preset") {
                            let p = StretchPreset(width: width, height: height, note: "Custom")
                            if !(StretchPreset.builtIns + stretch.customPresets).contains(where: { $0.id == p.id }) {
                                stretch.customPresets.append(p)
                            }
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    HStack {
                        Text("Refresh rate").frame(width: 100, alignment: .leading)
                        Picker("Refresh", selection: $refresh) {
                            Text("60 Hz").tag(60); Text("120 Hz").tag(120)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                    }
                    HStack {
                        Text("Screen").frame(width: 100, alignment: .leading)
                        Picker("Screen", selection: $target) {
                            ForEach(manager.displays.filter { !$0.isVirtual }) { d in Text(d.name).tag(d.id) }
                        }
                        .labelsHidden().frame(width: 260)
                    }
                }
                .padding(16)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))

                VStack(alignment: .leading, spacing: 6) {
                    Label("Then in your game: set the same resolution (" + String(width) + " × " + String(height) + ") and Fullscreen.", systemImage: "gamecontroller")
                    Label("⌃⌥⌘S turns stretched mode on/off from anywhere, even mid-game.", systemImage: "keyboard")
                    Label("⌃⌥⌘R is the panic button: everything goes back to normal.", systemImage: "lifepreserver")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .navigationTitle("Stretched Resolution")
        .onAppear { if target == 0 { target = stretch.defaultTarget() } }
    }

    private var statusCard: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill((stretch.active == nil ? Color.secondary : Color.green).opacity(0.18))
                Image(systemName: stretch.active == nil ? "rectangle.arrowtriangle.2.outward" : "checkmark")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(stretch.active == nil ? Color.secondary : Color.green)
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                if let a = stretch.active {
                    Text(verbatim: "Stretched \(a.width) × \(a.height) is on").font(.headline)
                    Text(verbatim: "\(stretch.activeRefresh) Hz on \(manager.display(stretch.targetID)?.name ?? "your screen")").foregroundStyle(.secondary)
                } else {
                    Text("Normal desktop").font(.headline)
                    Text("Pick a size below, then press Start.").foregroundStyle(.secondary)
                }
                if let msg = stretch.message { Text(msg).foregroundStyle(.orange).font(.callout) }
            }
            Spacer()
            if stretch.busy { ProgressView().controlSize(.small) }
            if stretch.active != nil {
                Button(role: .destructive) { stretch.stop() } label: { Text("Stop").frame(width: 90) }
                    .controlSize(.large)
            }
            Button {
                stretch.start(StretchPreset(width: width, height: height), refresh: refresh,
                              on: target == 0 ? stretch.defaultTarget() : target)
            } label: {
                Text(stretch.active == nil ? "Start" : "Apply").frame(width: 90)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            .disabled(stretch.busy || width < 320 || height < 240)
        }
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct PresetCard: View {
    let preset: StretchPreset
    let selected: Bool
    let custom: Bool
    let action: () -> Void
    let onDelete: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                StretchPreview(width: preset.width, height: preset.height, highlighted: selected)
                    .frame(height: 64)
                HStack {
                    Text(verbatim: "\(preset.width) × \(preset.height)").font(.headline.monospacedDigit())
                    Spacer()
                    Text(preset.aspect).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(preset.note.isEmpty ? " " : preset.note).font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hover ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu { if custom { Button("Delete Preset", role: .destructive, action: onDelete) } }
    }
}

/// Shows a circle "as the game draws it" squashed into the wider laptop screen.
struct StretchPreview: View {
    let width: Int, height: Int
    var highlighted = false
    var body: some View {
        GeometryReader { geo in
            let screenAspect: CGFloat = 16.0 / 10.0
            let h = min(geo.size.height, geo.size.width / screenAspect)
            let w = h * screenAspect
            let stretch = screenAspect / (CGFloat(width) / CGFloat(height))
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(highlighted ? Color.accentColor.opacity(0.9) : Color.secondary.opacity(0.28))
                Ellipse().stroke(highlighted ? Color.white : Color.primary.opacity(0.55), lineWidth: 2)
                    .frame(width: h * 0.62 * stretch, height: h * 0.62)
                Rectangle().fill(highlighted ? Color.white : Color.primary.opacity(0.55)).frame(width: 2, height: h * 0.25)
                Rectangle().fill(highlighted ? Color.white : Color.primary.opacity(0.55)).frame(width: h * 0.25 * stretch, height: 2)
            }
            .frame(width: w, height: h)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Keep / revert sheet

struct KeepChangesSheet: View {
    let change: PendingChange
    @ObservedObject var manager = DisplayManager.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
            let left = max(0, change.deadline.timeIntervalSince(ctx.date))
            VStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                    Circle().trim(from: 0, to: left / 15).stroke(Color.accentColor, style: .init(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(left.rounded(.up)))").font(.title.weight(.bold).monospacedDigit())
                }
                .frame(width: 70, height: 70)
                Text(verbatim: "Keep \(change.title)?").font(.title3.weight(.semibold))
                Text("If you can't see this clearly, do nothing. It switches back by itself.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack {
                    Button("Revert") { manager.resolvePending(keep: false) }.keyboardShortcut(.cancelAction)
                    Button("Keep") { manager.resolvePending(keep: true) }.keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
            .padding(28)
            .frame(width: 340)
        }
    }
}

// MARK: - Menu bar

struct MenuBarContent: View {
    @ObservedObject var manager = DisplayManager.shared
    @ObservedObject var stretch = StretchController.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let a = stretch.active {
            Text(verbatim: "Stretched \(a.width)×\(a.height) on")
            Button("Stop Stretched Mode") { stretch.stop() }
        } else {
            Menu("Start Stretched") {
                ForEach(StretchPreset.builtIns + stretch.customPresets) { p in
                    Button(String("\(p.width) × \(p.height)  (\(p.aspect))")) {
                        stretch.start(p, refresh: stretch.lastRefresh, on: stretch.defaultTarget())
                    }
                }
            }
        }
        Divider()
        ForEach(manager.displays.filter { !$0.isVirtual }) { d in
            Menu(String("\(d.name): \(d.current.map { "\($0.width)×\($0.height)" } ?? "—")")) {
                ForEach(d.groups(showLowRes: !d.isBuiltin)) { g in
                    Button {
                        let hz = d.current?.refresh ?? 0
                        if let m = g.modes.first(where: { $0.refresh == hz }) ?? g.modes.first { manager.setMode(m, on: d.id) }
                    } label: {
                        Text(verbatim: "\(d.current?.sizeKey == g.id ? "✓ " : "")\(g.width) × \(g.height)\(g.isNative ? "  (Default)" : "")")
                    }
                }
            }
        }
        Divider()
        Button("Open DisplayDeck…") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button("Quit DisplayDeck") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
