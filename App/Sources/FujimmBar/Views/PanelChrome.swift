import AppKit
import GlassMenuKit
import SwiftUI

// Everything around the card: the header, the other volumes, errors, the
// commands, the context menus and the eject confirmation.

struct PanelHeader: View {
    let store: BarStore
    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Volumes")
                    .font(theme.fonts.title)
                Text(destinationLine)
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            RowActionButton(.symbol("arrow.clockwise"), help: "Check again") {
                Task { await store.refresh(.action) }
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 2)
    }

    private var destinationLine: String {
        guard let destination = store.destinationInfo else { return "Backup folder not reachable" }
        return "Backup on \(destination.volumeName) · \(Fmt.bytes(destination.freeSpace)) free"
    }
}

/// "Other volumes ˅": every removable volume that is not a camera card.
struct OtherVolumesSection: View {
    let store: BarStore
    @State private var isExpanded = true

    var body: some View {
        if !store.otherDevices.isEmpty {
            DisclosureSection("Other volumes", isExpanded: $isExpanded) {
                VStack(spacing: 2) {
                    ForEach(store.otherDevices) { device in
                        VolumeRow(store: store, device: device)
                    }
                }
            }
            .padding(.top, 8)
        }
    }
}

/// One other volume, in the same anatomy as the card, one line shorter.
struct VolumeRow: View {
    let store: BarStore
    let device: RemovableDevice
    @Environment(\.glassMenuTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        VolumeIdentity(
            symbol: device.isInSDSlot || isCard ? "sdcard" : "externaldrive.fill",
            isMounted: device.isMounted,
            title: device.name,
            subtitle: subtitle
        ) {
            if device.isMounted {
                RowActionButton(.symbol("eject.fill"), help: "Eject \(device.name)") {
                    store.eject(device)
                }
                .disabled(isBackupDisk && store.isImporting)
            } else {
                PillButton("Mount", icon: .symbol("arrow.up.circle")) {
                    store.mount(device)
                }
            }
        }
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: theme.rowCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? theme.highlightOpacity : 0))
                .padding(.horizontal, theme.rowHighlightInset)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { DeviceMenu(store: store, device: device) }
    }

    private var isBackupDisk: Bool { store.isDestination(device) }

    /// A camera card waiting to be mounted, as the menu bar glyph counts it.
    private var isCard: Bool { store.role(of: device) == .card }

    private var subtitle: String {
        guard device.isMounted else {
            return "\(isCard ? "Card not mounted" : "Not mounted") · \(Fmt.bytes(device.totalSize))"
        }
        var parts: [String] = []
        parts.append(isBackupDisk ? "Backup disk" : (device.busProtocol ?? "External"))
        if let free = device.freeSpace {
            parts.append("\(Fmt.bytes(device.totalSize - free)) of \(Fmt.bytes(device.totalSize))")
        } else {
            parts.append(Fmt.bytes(device.totalSize))
        }
        return parts.joined(separator: " · ")
    }
}

struct ErrorSection: View {
    let store: BarStore

    var body: some View {
        if let error = store.lastError {
            PanelDivider()
            PanelSection {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(3)
            }
        }
    }
}

struct PanelFooter: View {
    let store: BarStore
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        FooterRow("Open backup folder", shortcut: KeyboardShortcut("o")) {
            store.openDestination()
        }
        FooterRow("Settings…", shortcut: KeyboardShortcut(",")) {
            NSApp.activate()
            openSettings()
        }
        FooterRow("Quit", shortcut: KeyboardShortcut("q")) {
            NSApp.terminate(nil)
        }
    }
}

struct CardMenu: View {
    let store: BarStore
    let card: CardItem

    var body: some View {
        Button("Back up now") { store.startImport(card.id) }
            .disabled(!card.state.canImport || store.isImporting)
        Button("Deep check (SHA-256)") { store.deepCheck(card.id) }
            .disabled(card.state.isImporting)
        Divider()
        Button("Show in Finder") { store.reveal(card) }
        Button("Unmount") { store.unmount(card) }
            .disabled(card.state.isImporting)
        Button("Eject") { EjectFlow.request(card, store: store) }
            .disabled(card.state.isImporting)
    }
}

struct DeviceMenu: View {
    let store: BarStore
    let device: RemovableDevice

    var body: some View {
        if device.isMounted {
            Button("Unmount") { store.unmount(device) }
        } else {
            Button("Mount") { store.mount(device) }
        }
        Button("Eject") { store.eject(device) }
    }
}

/// Ejecting is the step before formatting in camera, so a card that is not
/// fully backed up asks first. Same rule as the CLI's eject gate.
@MainActor
enum EjectFlow {
    static func request(_ card: CardItem, store: BarStore) {
        guard !card.state.isFullyBackedUp else {
            store.eject(card)
            return
        }
        let alert = NSAlert()
        alert.messageText = "\(card.info.name) holds files that are not backed up."
        alert.informativeText = "Ejecting does not delete anything, but it usually comes right before formatting the card in camera."
        alert.addButton(withTitle: "Back Up First")
        alert.addButton(withTitle: "Eject Anyway")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: store.startImport(card.id)
        case .alertSecondButtonReturn: store.eject(card)
        default: break
        }
    }
}
