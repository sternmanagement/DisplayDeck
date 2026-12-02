import SwiftUI

@main
struct DisplayDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("DisplayDeck", id: "main") {
            ContentView()
                .frame(minWidth: 820, minHeight: 600)
        }
        .defaultSize(width: 1000, height: 720)
        .commands {
            CommandMenu("Displays") {
                Button("Toggle Stretched Mode") { StretchController.shared.toggle() }
                    .keyboardShortcut("s", modifiers: [.control, .option, .command])
                Button("Restore Normal Displays") {
                    DisplayManager.shared.resolvePending(keep: false)
                    StretchController.shared.stop()
                }
                .keyboardShortcut("r", modifiers: [.control, .option, .command])
            }
        }

        MenuBarExtra("DisplayDeck", systemImage: "display.2") {
            MenuBarContent()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        HotKeys.shared.install()
        _ = DisplayManager.shared
        if CommandLine.arguments.contains("--selftest") { MainActor.assumeIsolated { selfTest() } }
    }

    /// `DisplayDeck --selftest`: turns stretched mode on for a few seconds, logs what
    /// macOS reports, then restores everything and quits. Handy after macOS updates.
    @MainActor private func selfTest() {
        let stretch = StretchController.shared, manager = DisplayManager.shared
        func dump(_ tag: String) {
            print("[\(tag)]")
            for d in manager.displays {
                print("  \(d.name) id=\(d.id) main=\(d.isMain) mirrorOf=\(d.mirrorOf) mode=\(d.current.map { "\($0.width)x\($0.height)@\($0.refreshLabel)" } ?? "-")")
            }
        }
        dump("before")
        stretch.start(stretch.lastPreset, refresh: stretch.lastRefresh, on: stretch.defaultTarget(), confirm: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            dump("stretched (frames drawn: \(stretch.framesDrawn)): \(stretch.active.map { "\($0.width)x\($0.height)" } ?? "FAILED \(stretch.message ?? "")")")
            stretch.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                dump("after")
                fflush(stdout)
                exit(stretch.active == nil ? 0 : 1)
            }
        }
    }

    // Keep running in the menu bar after the window closes, so stretched mode stays on.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { StretchController.shared.stop() }
    }
}
