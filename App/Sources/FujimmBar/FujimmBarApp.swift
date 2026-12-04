import AppKit
import GlassMenuKit
import SwiftUI

// Entry point.
//
//   swift run FujimmBar                    demo data, no card needed
//   swift run FujimmBar --live             the fujimm binary + diskutil
//   swift run FujimmBar --snapshot <dir>   render each panel state to PNG, exit
//   swift run FujimmBar --probe [--live]   print what the engine sees, exit
//   swift run FujimmBar --layout calendar  open on a candidate layout (a…e)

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
        await store.refresh()
        if let error = store.lastError {
            print("error    \(error)")
            return 1
        }
        if store.cards.isEmpty { print("cards    none") }
        for card in store.cards {
            print("card     \(card.info.name)  \(card.info.path)  fujifilm=\(card.info.fujifilm)  disk=\(card.device?.identifier ?? "?")")
            print("         \(card.state.title)  \(card.state.heroValue)  \(card.state.detail ?? "")")
            print("         days: \(card.days.map(\.day).joined(separator: " "))")
        }
        for device in store.otherDevices {
            print("device   \(device.name)  \(device.identifier)  \(device.mountPoint ?? "not mounted")  \(Fmt.bytes(device.totalSize))  \(device.busProtocol ?? "")")
        }
        return 0
    }
}

struct FujimmBarApp: App {
    @State private var store: BarStore

    init() {
        // No Dock icon, no main menu: a menu bar app. The bundled .app (phase 2)
        // sets LSUIElement in Info.plist instead.
        NSApplication.shared.setActivationPolicy(.accessory)
        let store = BarStore.makeDefault()
        store.start()
        _store = State(initialValue: store)
    }

    var body: some Scene {
        MenuBarExtra {
            FujimmPanel(store: store)
        } label: {
            Image(systemName: store.menuBarSymbol)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store)
        }
    }
}

@MainActor
enum Snapshots {
    /// Every layout in two states, the original layout in all four, and a
    /// side-by-side sheet of the five candidates.
    static func write(to directory: URL) -> Int32 {
        _ = NSApplication.shared
        let flat = GlassPanelBackground.flat(Color(white: 0.24, opacity: 0.9))
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            for layout in PanelLayout.allCases {
                let scenarios: [PreviewScenario] = layout == .weather
                    ? PreviewScenario.allCases
                    : [.partial, .importing]
                for scenario in scenarios {
                    let view = FujimmPanel(store: .preview(scenario, layout: layout), background: flat)
                        .padding(28)
                        .background(SnapshotBackdrop())
                    let name = "fujimmbar-\(layout.letter.lowercased())-\(layout.rawValue)-\(scenario.rawValue).png"
                    try PanelSnapshot.write(view, to: directory.appendingPathComponent(name))
                    print("wrote \(name)")
                }
            }

            let sheet = HStack(alignment: .top, spacing: 22) {
                ForEach(PanelLayout.allCases, id: \.self) { layout in
                    VStack(spacing: 12) {
                        Text(layout.label)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                        FujimmPanel(store: .preview(.partial, layout: layout), background: flat)
                    }
                }
            }
            .padding(32)
            .background(SnapshotBackdrop())
            try PanelSnapshot.write(sheet, to: directory.appendingPathComponent("candidates.png"), scale: 1.5)
            print("wrote candidates.png")
            return 0
        } catch {
            FileHandle.standardError.write("snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }

    /// Renders each layout through a real NSHostingView in an off-screen
    /// window, so the scroll-view pagers draw as they do in the app (the
    /// ImageRenderer snapshots flatten them). A layout check, not a pixel
    /// match: no glass, no vibrancy.
    static func writeHosted(to directory: URL) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var noGlass = GlassMenuTheme.standard
        noGlass.usesLiquidGlass = false
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for layout in PanelLayout.allCases {
                let root = FujimmPanel(
                    store: .preview(.partial, layout: layout),
                    background: .flat(Color(white: 0.24, opacity: 0.95))
                )
                .padding(20)
                .background(SnapshotBackdrop())
                .environment(\.colorScheme, .dark)
                .glassMenuTheme(noGlass)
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
                let name = "hosted-\(layout.letter.lowercased())-\(layout.rawValue).png"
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
