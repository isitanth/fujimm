import AppKit
import GlassMenuKit
import SwiftUI

// Entry point.
//
//   swift run FujimmBar                    demo data, no card needed
//   swift run FujimmBar --live             the fujimm binary + diskutil
//   swift run FujimmBar --snapshot <dir>   every panel state as PNG, on simulated glass
//   swift run FujimmBar --window-snapshot <dir>   the same through a real AppKit window
//   swift run FujimmBar --probe [--live]   print what the engine sees, exit

@main
enum FujimmBarMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            exit(Snapshots.write(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
        }
        if let i = args.firstIndex(of: "--window-snapshot"), i + 1 < args.count {
            exit(Snapshots.writeHosted(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
        }
        if args.contains("--probe") {
            Task {
                exit(await Probe.run())
            }
            dispatchMain()
        }
        FujimmBarApp.main()
    }
}

/// Headless check of the engine and disk layer: the same calls the panel
/// makes, printed instead of drawn.
@MainActor
enum Probe {
    static func run() async -> Int32 {
        let store = BarStore.makeDefault()
        print("engine   \(store.engineDescription)")
        print("dest     \(store.destination.path)")
        await store.refresh(.launch)
        if let error = store.lastError {
            print("error    \(error)")
            return 1
        }
        if store.cards.isEmpty { print("cards    none") }
        for card in store.cards {
            print("card     \(card.info.name)  \(card.info.path)  fujifilm=\(card.info.fujifilm)  disk=\(card.device?.identifier ?? "?")")
            print("         \(card.state.title)  \(card.state.heroValue)  \(card.state.detail ?? "")")
            // One line per day, with its state: that state comes from the
            // summary's `byDay`, so this is also how to see from a terminal
            // whether the fujimm on PATH is new enough to report it. Against
            // 1.1.1 every day reads "Not checked".
            for day in card.days {
                print("         \(day.day)  \(day.state.title)"
                      + "  \(day.photos)P \(day.videos)V"
                      + (day.bytes.map { "  \(Fmt.bytes($0))" } ?? ""))
            }
        }
        for device in store.otherDevices {
            print("device   \(device.name)  \(device.identifier)  \(device.mountPoint ?? "not mounted")  \(Fmt.bytes(device.totalSize))  \(device.busProtocol ?? "")")
        }
        return 0
    }
}

struct FujimmBarApp: App {
    @State private var store: BarStore
    /// The menu bar item and its panel. Not a `MenuBarExtra`: that window
    /// draws a glass of its own in corners macOS fixes at about 7 pt, which
    /// no public API changes. `MenuBarPanel` (GlassMenuKit) makes the panel's
    /// own Liquid Glass the only surface, at 18 pt, like the Weather panel.
    @State private var menuBar: MenuBarPanel

    init() {
        // No Dock icon, no main menu: a menu bar app. The bundle's Info.plist
        // sets LSUIElement, which is the proper way and applies before launch;
        // this call is for `swift run`, where there is no Info.plist at all and
        // without it the mockup takes a Dock icon and a menu bar.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
        let store = BarStore.makeDefault()
        let menuBar = MenuBarPanel(
            cornerRadius: GlassMenuTheme.fujimmMenuBar.cardCornerRadius,
            appearance: NSAppearance(named: .darkAqua),
            onOpen: { store.panelDidAppear() }
        ) {
            FujimmPanel(store: store, theme: .fujimmMenuBar)
        }
        // Here, before launch finishes, as Apple wants the notification
        // center's delegate set; and here, because this is where both the
        // store and the panel are. Without an app bundle there is no center
        // to touch (swift run, --probe): the notifier is a NullNotifier.
        let notifier = Notifiers.makeForCurrentProcess()
        if let user = notifier as? UserNotifier {
            user.onOpen = { [weak menuBar] in menuBar?.open() }
            user.onBackUp = { [weak store] uuid in store?.backUp(volumeUUID: uuid) }
        }
        store.notifier = notifier
        store.showPanel = { [weak menuBar] in menuBar?.open() }
        store.start()
        _store = State(initialValue: store)
        _menuBar = State(initialValue: menuBar)
        Self.followSymbol(of: store, in: menuBar)
    }

    var body: some Scene {
        // Never inserted, so it shows nothing: it is here so Settings is not
        // the app's only scene, which SwiftUI opens at launch. The menu bar
        // item is MenuBarPanel's. `defaultLaunchBehavior(.suppressed)` on
        // Settings says this directly but needs macOS 15, and a scene builder
        // has no `if #available … else` to fall back with.
        MenuBarExtra("fujimm", systemImage: "sdcard", isInserted: .constant(false)) {
            EmptyView()
        }

        Settings {
            SettingsView(store: store)
        }
    }

    /// Keeps the menu bar glyph on the store's state. Observation reports one
    /// change and then stops, so each change re-arms it.
    private static func followSymbol(of store: BarStore, in menuBar: MenuBarPanel) {
        withObservationTracking {
            menuBar.setSymbol(store.menuBarSymbol, accessibilityDescription: "fujimm")
        } onChange: {
            Task { @MainActor in followSymbol(of: store, in: menuBar) }
        }
    }
}

@MainActor
enum Snapshots {
    /// Every state on simulated glass, one PNG each, plus final.png with the
    /// states side by side. Real Liquid Glass is drawn by the window server
    /// and never reaches ImageRenderer; `.simulatedGlass` approximates it
    /// (wallpaper blurred and tinted) so the look can be judged offline.
    static func write(to directory: URL) -> Int32 {
        _ = NSApplication.shared
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scenario in PreviewScenario.allCases {
                let view = GlassPreviewStage {
                    FujimmPanel(store: .preview(scenario), background: .simulatedGlass)
                }
                let name = "fujimmbar-\(scenario.rawValue).png"
                try PanelSnapshot.write(view, to: directory.appendingPathComponent(name))
                print("wrote \(name)")
            }

            let shown: [PreviewScenario] = [.partial, .importing, .backedUp, .noCard]
            let sheet = GlassPreviewStage(padding: 40) {
                HStack(alignment: .top, spacing: 30) {
                    ForEach(shown, id: \.self) { scenario in
                        VStack(spacing: 14) {
                            Text(scenario.label)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.4), radius: 6)
                            FujimmPanel(store: .preview(scenario), background: .simulatedGlass)
                        }
                    }
                }
            }
            try PanelSnapshot.write(sheet, to: directory.appendingPathComponent("final.png"), scale: 1.5)
            print("wrote final.png")
            return 0
        } catch {
            FileHandle.standardError.write("snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }

    /// Renders each state through a real NSHostingView in an off-screen
    /// window, so the scroll-view pager draws as it does in the app. A layout
    /// check, not a look check: glass layers defeat `cacheDisplay`, so this
    /// runs with Liquid Glass off and a flat card.
    static func writeHosted(to directory: URL) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var noGlass = GlassMenuTheme.fujimm
        noGlass.usesLiquidGlass = false
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scenario in PreviewScenario.allCases {
                let root = FujimmPanel(
                    store: .preview(scenario),
                    background: .flat(Color(white: 0.2, opacity: 0.95)),
                    theme: noGlass
                )
                .padding(20)
                .background(SnapshotBackdrop())
                let host = NSHostingView(rootView: root)
                host.frame.size = host.fittingSize
                let window = NSWindow(
                    contentRect: host.frame, styleMask: .borderless,
                    backing: .buffered, defer: false
                )
                window.isOpaque = false
                window.backgroundColor = .clear
                window.contentView = host
                window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
                window.orderFrontRegardless()
                // Lazy stacks and scroll positions settle over a few run-loop turns.
                for _ in 0..<15 { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                host.layoutSubtreeIfNeeded()
                host.display()

                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 1 }
                host.cacheDisplay(in: host.bounds, to: rep)
                let name = "hosted-\(scenario.rawValue).png"
                try rep.representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent(name))
                window.orderOut(nil)
                print("wrote \(name)  \(Int(host.bounds.width))x\(Int(host.bounds.height))")
            }
            return 0
        } catch {
            FileHandle.standardError.write("hosted snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }
}
