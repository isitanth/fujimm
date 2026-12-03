import AppKit
import GlassMenuKit
import SwiftUI

/// The menu bar panel. Same skeleton as the Weather panel, fujimm content:
///
///   Weather                     fujimm
///   ─────────────────────────   ─────────────────────────────────────
///   city / temperature          selected card / share backed up
///   condition, high / low       backup state, files saved / left
///   air quality gauge           coverage marker, or import progress bar
///   hourly forecast             last five shooting days, per-day state
///   city list                   cards (click to select, right-click for actions)
///   "Other Places"              other removable volumes, mount / eject
///   "Open Weather"              back up, deep check, eject, folder, settings, quit
struct FujimmPanel: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard

    @State private var othersExpanded = true
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        GlassPanel(background: background) {
            header

            if let card = store.selectedCard {
                PanelDivider()
                gauge(for: card)

                if !card.days.isEmpty {
                    PanelDivider()
                    ColumnStrip(items: card.days.suffix(5).map(stripItem))
                }
            }

            if !store.cards.isEmpty {
                PanelDivider()
                ForEach(store.cards) { card in
                    ListRow(
                        card.info.name,
                        icon: card.state.icon,
                        value: card.state.shortValue,
                        isSelected: card.id == store.selectedCard?.id,
                        action: { store.select(card.id) }
                    )
                    .contextMenu { cardMenu(card) }
                }
            }

            if !store.otherDevices.isEmpty {
                PanelDivider()
                DisclosureSection("Other devices", isExpanded: $othersExpanded) {
                    ForEach(store.otherDevices) { device in
                        deviceRow(device)
                    }
                }
            }

            if let error = store.lastError {
                PanelDivider()
                PanelSection {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .lineLimit(3)
                }
            }

            PanelDivider()
            actions
        }
        .onAppear { store.panelDidAppear() }
    }

    // MARK: Header and gauge

    @ViewBuilder
    private var header: some View {
        if let card = store.selectedCard {
            HeaderSummary(
                title: card.info.name,
                titleAccessory: .symbol(card.info.fujifilm ? "camera.fill" : "sdcard.fill"),
                value: card.state.heroValue,
                statusIcon: card.state.icon,
                statusTitle: card.state.title,
                statusDetail: card.state.detail
            )
        } else {
            HeaderSummary(
                title: "No card",
                value: "—",
                statusIcon: .symbol("sdcard"),
                statusTitle: "Waiting for a card",
                statusDetail: "Insert one, or mount it below"
            )
        }
    }

    @ViewBuilder
    private func gauge(for card: CardItem) -> some View {
        if case .importing(let progress) = card.state {
            GaugeRow(
                icon: .pulsing("arrow.down.circle", .cyan),
                title: "Importing",
                subtitle: progress.total > 0
                    ? "[\(progress.index)/\(progress.total)] \(progress.file)"
                    : progress.file,
                trailing: Fmt.percent(progress.fraction),
                value: progress.fraction,
                gradient: .importProgress,
                style: .fill
            )
        } else {
            GaugeRow(
                icon: .symbol("externaldrive.badge.checkmark"),
                title: "Backup coverage",
                subtitle: card.coverageSubtitle,
                value: card.state.coverage ?? 0,
                gradient: .coverage,
                style: .marker
            )
        }
    }

    private func stripItem(_ day: DayBucket) -> StripItem {
        StripItem(
            id: day.day,
            label: Fmt.shortDay(day.day),
            icon: day.state.icon,
            caption: day.state.caption,
            value: day.bytes.map(Fmt.bytes) ?? "—"
        )
    }

    // MARK: Rows

    private func deviceRow(_ device: RemovableDevice) -> some View {
        ListRow(
            device.name,
            subtitle: device.isMounted ? nil : "Not mounted",
            icon: .symbol(device.isMounted ? "externaldrive.fill" : "externaldrive"),
            value: Fmt.bytes(device.totalSize)
        ) {
            if device.isMounted {
                RowActionButton(.symbol("eject.fill"), help: "Eject \(device.name)") {
                    store.eject(device)
                }
            } else {
                RowActionButton(.symbol("arrow.up.circle"), help: "Mount \(device.name)") {
                    store.mount(device)
                }
            }
        }
        .contextMenu {
            if device.isMounted {
                Button("Unmount") { store.unmount(device) }
                Button("Eject") { store.eject(device) }
            } else {
                Button("Mount") { store.mount(device) }
                Button("Eject") { store.eject(device) }
            }
        }
    }

    @ViewBuilder
    private func cardMenu(_ card: CardItem) -> some View {
        Button("Back up now") { store.startImport(card.id) }
            .disabled(!card.state.canImport || store.isImporting)
        Button("Deep check (SHA-256)") { store.deepCheck(card.id) }
            .disabled(card.state.isImporting)
        Divider()
        Button("Show in Finder") { store.reveal(card) }
        Button("Unmount") { store.unmount(card) }
            .disabled(card.state.isImporting)
        Button("Eject") { requestEject(card) }
            .disabled(card.state.isImporting)
    }

    // MARK: Footer

    @ViewBuilder
    private var actions: some View {
        if let card = store.selectedCard {
            if card.state.isImporting {
                FooterRow("Stop import", shortcut: KeyboardShortcut(".")) {
                    store.cancelImport()
                }
            } else {
                FooterRow("Back up \(card.info.name)", shortcut: KeyboardShortcut("i")) {
                    store.startImport(card.id)
                }
                .disabled(!card.state.canImport || store.isImporting)

                FooterRow("Deep check (SHA-256)") {
                    store.deepCheck(card.id)
                }

                FooterRow("Eject \(card.info.name)", shortcut: KeyboardShortcut("e")) {
                    requestEject(card)
                }
            }
        }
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

    /// Ejecting is the step before formatting in camera, so a card that is not
    /// fully backed up asks first. Same rule as the CLI's eject gate.
    private func requestEject(_ card: CardItem) {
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

#Preview("Partly backed up") {
    FujimmPanel(store: .preview(.partial))
        .padding(24)
        .background(SnapshotBackdrop())
}

#Preview("Importing") {
    FujimmPanel(store: .preview(.importing))
        .padding(24)
        .background(SnapshotBackdrop())
}

#Preview("No card") {
    FujimmPanel(store: .preview(.noCard))
        .padding(24)
        .background(SnapshotBackdrop())
}
