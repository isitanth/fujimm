import GlassMenuKit
import SwiftUI

/// E · Volumes. The Disk Utility shortcut first: every removable volume with
/// its capacity and a mount or eject control; a camera card additionally
/// carries its backup state and a "Back up" button.
///
/// Best if mounting and ejecting is what you do most; the backup detail
/// (days) is one level down, in the other layouts.
struct VolumesLayout: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        GlassPanel(background: background) {
            header

            let total = store.cards.count + store.otherDevices.count
            if total == 0 {
                PanelDivider()
                PanelSection {
                    Text("No removable volume. Insert a card or plug in a drive.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(store.cards) { card in
                PanelDivider()
                VolumeBlock(store: store, card: card, device: card.device)
            }
            ForEach(store.otherDevices) { device in
                PanelDivider()
                VolumeBlock(store: store, card: nil, device: device)
            }

            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store, cardActions: false)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Volumes")
                    .font(theme.fonts.title)
                if let destination = store.destinationInfo {
                    Text("Backup on \(destination.volumeName) · \(Fmt.bytes(destination.freeSpace)) free")
                        .font(theme.fonts.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            RowActionButton(.symbol("arrow.clockwise"), help: "Refresh") {
                Task { await store.refresh() }
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 2)
    }
}

private struct VolumeBlock: View {
    let store: BarStore
    let card: CardItem?
    let device: RemovableDevice?
    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isMounted ? Color.primary : Color.secondary)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                mountControl
            }

            if let used = usedFraction {
                GradientBar(value: used, gradient: .capacity, style: .fill)
            }

            if let card {
                HStack(spacing: 8) {
                    StatusChip(card.state.title, icon: card.state.icon, tint: card.state.tint)
                    Text(card.state.heroValue)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                    Spacer()
                    if card.state.isImporting {
                        PillButton("Stop", icon: .symbol("stop.fill")) { store.cancelImport() }
                    } else if card.state.canImport {
                        PillButton("Back up", icon: .symbol("arrow.down.circle.fill"), tint: .accentColor) {
                            store.startImport(card.id)
                        }
                        .disabled(store.isImporting)
                    }
                }
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 3)
        .contextMenu {
            if let card {
                CardMenu(store: store, card: card)
            } else if let device {
                DeviceMenu(store: store, device: device)
            }
        }
    }

    // MARK: Derived

    private var isMounted: Bool { card != nil || device?.isMounted == true }

    private var name: String { card?.info.name ?? device?.name ?? "Volume" }

    private var symbol: String {
        if card != nil || device?.busProtocol == "Secure Digital" { return "sdcard.fill" }
        return isMounted ? "externaldrive.fill" : "externaldrive"
    }

    private var capacity: Int64 { card?.info.capacity ?? device?.totalSize ?? 0 }

    private var free: Int64? { card?.info.free ?? device?.freeSpace }

    private var usedFraction: Double? {
        guard isMounted, let free, capacity > 0 else { return nil }
        return Double(capacity - free) / Double(capacity)
    }

    private var subtitle: String {
        if !isMounted {
            return "Not mounted · \(Fmt.bytes(capacity))"
        }
        var parts: [String] = []
        if card?.info.fujifilm == true { parts.append("Fujifilm card") }
        else if let bus = device?.busProtocol { parts.append(bus) }
        if let free {
            parts.append("\(Fmt.bytes(capacity - free)) of \(Fmt.bytes(capacity))")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var mountControl: some View {
        if isMounted {
            RowActionButton(.symbol("eject.fill"), help: "Eject \(name)") {
                if let card {
                    EjectFlow.request(card, store: store)
                } else if let device {
                    store.eject(device)
                }
            }
        } else if let device {
            PillButton("Mount", icon: .symbol("arrow.up.circle")) { store.mount(device) }
        }
    }
}
