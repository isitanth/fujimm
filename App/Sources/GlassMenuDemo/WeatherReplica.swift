import AppKit
import GlassMenuKit
import SwiftUI

// A section-for-section replica of the macOS Tahoe Weather menu bar panel,
// built only from GlassMenuKit. It exists to keep the kit honest: if this
// stops looking like the reference capture, a component drifted.
//
// The place names are placeholders, not the ones in the capture.

@main
enum GlassMenuDemoMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            _ = NSApplication.shared
            let view = WeatherReplicaPanel(background: .flat(Color(white: 0.24, opacity: 0.9)))
                .padding(28)
                .background(SnapshotBackdrop())
            do {
                try PanelSnapshot.write(view, to: URL(fileURLWithPath: args[i + 1]))
                print("wrote \(args[i + 1])")
                exit(0)
            } catch {
                FileHandle.standardError.write("snapshot failed: \(error)\n".data(using: .utf8)!)
                exit(1)
            }
        }
        GlassMenuDemoApp.main()
    }
}

struct GlassMenuDemoApp: App {
    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra("GlassMenuKit demo", systemImage: "cloud.fill") {
            WeatherReplicaPanel()
        }
        .menuBarExtraStyle(.window)
    }
}

struct WeatherReplicaPanel: View {
    var background: GlassPanelBackground = .glassCard
    @State private var othersExpanded = true

    var body: some View {
        GlassPanel(background: background) {
            HeaderSummary(
                title: "Oslo",
                titleAccessory: .symbol("location.fill"),
                value: "7°",
                statusIcon: .symbol("cloud.fill"),
                statusTitle: "Cloudy",
                statusDetail: "↑ 12° ↓ 7°"
            )

            PanelDivider()

            GaugeRow(
                icon: .symbol("aqi.medium"),
                title: "Air Quality",
                subtitle: "6 – Poor",
                value: 0.56,
                gradient: .airQuality
            )

            PanelDivider()

            ColumnStrip(items: [
                StripItem(id: "23", label: "23 h", icon: .symbol("cloud.fill"), value: "7°"),
                StripItem(id: "00", label: "00 h", icon: .symbol("cloud.fill"), value: "7°"),
                StripItem(id: "01", label: "01 h", icon: .symbol("cloud.fill"), value: "7°"),
                StripItem(id: "02", label: "02 h", icon: .symbol("cloud.moon.rain.fill"), caption: "10 %", value: "6°"),
                StripItem(id: "03", label: "03 h", icon: .symbol("cloud.fill"), value: "6°"),
            ])

            PanelDivider()

            ListRow("Tokyo", icon: .symbol("moon.stars.fill"), value: "24°", isSelected: true, action: {})
            ListRow("Reykjavík", icon: .symbol("cloud.fill"), value: "-2°", action: {})
            ListRow("Rotterdam", icon: .symbol("cloud.fill"), value: "7°", action: {})
            ListRow("Marseille", icon: .symbol("cloud.moon.fill"), value: "10°", action: {})
            ListRow("Kraków", icon: .symbol("cloud.fill"), value: "1°", action: {})

            PanelDivider()

            DisclosureSection("Other Places", isExpanded: $othersExpanded) {
                ListRow("Lyon", icon: .symbol("cloud.fill"), value: "7°", action: {})
                ListRow("Singapore", icon: .symbol("cloud.moon.rain.fill"), value: "25°", action: {})
                ListRow("Hanoi", icon: .symbol("cloud.moon.fill"), value: "26°", action: {})
                ListRow("Bali", icon: .symbol("cloud.moon.fill"), value: "26°", action: {})
            }

            PanelDivider()

            FooterRow("Open Weather") {}
        }
    }
}

extension Gradient {
    static let airQuality = Gradient(colors: [
        Color(red: 0.20, green: 0.55, blue: 1.00),
        Color(red: 0.20, green: 0.85, blue: 0.90),
        Color(red: 0.35, green: 0.85, blue: 0.35),
        Color(red: 1.00, green: 0.85, blue: 0.20),
        Color(red: 1.00, green: 0.55, blue: 0.15),
        Color(red: 0.95, green: 0.25, blue: 0.25),
        Color(red: 0.65, green: 0.20, blue: 0.75),
    ])
}

#Preview("Weather replica") {
    WeatherReplicaPanel()
        .padding(24)
        .background(SnapshotBackdrop())
}
