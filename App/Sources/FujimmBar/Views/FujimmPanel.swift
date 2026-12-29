import AppKit
import GlassMenuKit
import SwiftUI

/// The menu bar panel: what is mounted above, what is not below.
///
/// One rule places everything. A volume is in the zone its own state puts it
/// in, whatever kind of volume it is, and it travels to the other one when
/// that state changes: when macOS says so, not when the button is pressed.
/// The rest follows from it. The action offered is the one that leads to the
/// other zone (Unmount above, Mount below), and only a mounted camera card has
/// something to say about its backup, so only that tile unfolds.
///
/// The design and its measurements are in docs/menubar-app.md, "Two zones".
struct FujimmPanel: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    var theme: GlassMenuTheme = .fujimm

    var body: some View {
        ZoneBoard(
            zones: PanelZone.allCases,
            items: store.panelDevices,
            zone: \.zone,
            background: background,
            onMove: { AccessibilityNotification.Announcement($0.arrival).post() }
        ) { zone in
            ZoneHeader(store: store, zone: zone)
        } tile: { device in
            DeviceTile(store: store, device: device)
        } placeholder: { zone in
            Text(zone.placeholder)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .padding(.leading, theme.horizontalPadding - theme.tileInset)
                .frame(height: 30)
        }
        // The one change a tile shows that its item does not hold: after a
        // Stop, Unmount is back only once fujimm has exited.
        .animation(theme.motion.settle, value: store.isImporting)
        .background {
            // The menu's commands once more, out of sight, so that their
            // shortcuts work while it is closed.
            PanelCommands(store: store)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .glassMenuTheme(theme)
        // No onAppear refresh: the panel's view stays alive between openings,
        // so MenuBarPanel calls store.panelDidAppear() each time it opens.
    }
}

extension GlassMenuTheme {
    /// The fujimm look: the system's own glass, untinted, so that it follows
    /// the appearance, the wallpaper and the user's glass setting.
    static let fujimm: GlassMenuTheme = {
        var theme = GlassMenuTheme.standard
        theme.panelWidth = 320
        theme.surfaceCornerRadius = 22
        theme.horizontalPadding = 16
        return theme
    }()
}

private struct ZoneHeader: View {
    @Environment(\.glassMenuTheme) private var theme
    let store: BarStore
    let zone: PanelZone

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(zone.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if zone == .mounted {
                    RowActionButton(.symbol("arrow.clockwise"), help: "Check again") {
                        Task { await store.refresh(.action) }
                    }
                    PanelMenu(store: store)
                }
            }
            .frame(height: 26)
            if zone == .mounted, let error = store.lastError {
                NoteLine(error, tint: .red)
                    .padding(.bottom, 6)
            }
        }
        .padding(.top, 4)
        .padding(.leading, theme.horizontalPadding)
        .padding(.trailing, 10)
    }
}

/// Everything that is not about a volume, behind one button: three rows of
/// commands under the zones would weigh as much as the volumes.
private struct PanelMenu: View {
    @Environment(\.isPanelSnapshot) private var isSnapshot
    let store: BarStore

    var body: some View {
        if isSnapshot {
            // A menu is an AppKit control, which ImageRenderer cannot draw.
            RowActionButton(.symbol("ellipsis"), help: "More") {}
        } else {
            Menu {
                PanelCommands(store: store)
            } label: {
                PanelIconView(.symbol("ellipsis"), size: 12)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(PanelButtonStyle(.icon))
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
    }
}

private struct PanelCommands: View {
    @Environment(\.openSettings) private var openSettings
    let store: BarStore

    var body: some View {
        Button("Open Backup Folder") { store.openDestination() }
            .keyboardShortcut("o")
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

/// A line the user has to read: why something did not work, or what is about
/// to be left behind. The symbol carries the colour and the text does not, so
/// that it reads on any wallpaper.
struct NoteLine: View {
    @Environment(\.glassMenuTheme) private var theme
    private let text: String
    private let tint: Color

    init(_ text: String, tint: Color) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(theme.fonts.secondary)
    }
}

#Preview("Partly backed up") {
    GlassPreviewStage { FujimmPanel(store: .preview(.partial), background: .simulatedGlass) }
}

#Preview("Files left out") {
    GlassPreviewStage { FujimmPanel(store: .preview(.leftovers), background: .simulatedGlass) }
}

#Preview("Demo, live") {
    let store = BarStore.makeDefault()
    GlassPreviewStage { FujimmPanel(store: store) }
        .task { await store.refresh(.launch) }
}
