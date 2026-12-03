import AppKit
import GlassMenuKit
import SwiftUI

// Entry point.
//
//   swift run FujimmBar                    demo data, no card needed
//   swift run FujimmBar --live             the fujimm binary + diskutil
//   swift run FujimmBar --snapshot <dir>   render each panel state to PNG, exit
//   swift run FujimmBar --probe [--live]   print what the engine sees, exit

@main
enum FujimmBarMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            exit(Snapshots.write(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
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
    static func write(to directory: URL) -> Int32 {
        _ = NSApplication.shared
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scenario in PreviewScenario.allCases {
                let view = FujimmPanel(
                    store: .preview(scenario),
                    background: .flat(Color(white: 0.24, opacity: 0.9))
                )
                .padding(28)
                .background(SnapshotBackdrop())
                let url = directory.appendingPathComponent("fujimmbar-\(scenario.rawValue).png")
                try PanelSnapshot.write(view, to: url)
                print("wrote \(url.path)")
            }
            return 0
        } catch {
            FileHandle.standardError.write("snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }
}
