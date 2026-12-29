import GlassMenuKit
import SwiftUI

/// One volume: what it is, the action that sends it to the other zone, and,
/// for a mounted camera card, its backup underneath.
struct DeviceTile: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: BarStore
    let device: PanelDevice

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row
            if let problem = device.problem {
                NoteLine(problem, tint: .red)
                    .padding(.horizontal, CardDetail.margin)
                    .padding(.bottom, 8)
            }
            if device.isMounted, let card = device.card {
                CardDetail(store: store, card: card)
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
            }
        }
        .contentShape(Rectangle())
        .contextMenu { DeviceMenu(store: store, device: device) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(device.name)
    }

    private var row: some View {
        HStack(spacing: 10) {
            Image(systemName: device.symbol)
                .font(.system(size: 18))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: 13, weight: .semibold))
                Text(device.subtitle(isBackupDisk: device.volume.map(store.isDestination) == true))
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 6)
            actions
        }
        .padding(.leading, theme.horizontalPadding - theme.tileInset)
        .padding(.trailing, 8)
        .frame(height: 48)
    }

    @ViewBuilder
    private var actions: some View {
        if let operation = device.pending {
            PanelSpinner()
                .frame(width: 24, height: 24)
                .accessibilityLabel("\(operation.inProgress) \(device.name)")
        } else if device.isMounted {
            Button("Unmount") { store.unmount(device) }
                .buttonStyle(PanelButtonStyle())
                .disabled(store.isBusy(device, for: .unmount))
                .accessibilityLabel("Unmount \(device.name)")
        } else {
            HStack(spacing: 2) {
                Button("Mount") { store.mount(device) }
                    .buttonStyle(PanelButtonStyle())
                    .accessibilityLabel("Mount \(device.name)")
                RowActionButton(.symbol("eject.fill"), help: "Eject \(device.name)") {
                    EjectFlow.request(device, store: store)
                }
                .disabled(store.isBusy(device, for: .eject))
            }
        }
    }
}

/// A right click on a tile: everything that can be done with the volume,
/// Eject included for one that is still mounted.
struct DeviceMenu: View {
    let store: BarStore
    let device: PanelDevice

    var body: some View {
        if device.isMounted {
            if let card = device.card {
                Button("Back Up Now") { store.startImport(card.id) }
                    .disabled(!store.canBackUp(card))
                Button("Deep Check (SHA-256)") { store.deepCheck(card.id) }
                    .disabled(card.state.isImporting || store.destinationInfo == nil)
            }
            Button("Show in Finder") { store.showInFinder(device) }
            Divider()
            Button("Unmount") { store.unmount(device) }
                .disabled(store.isBusy(device, for: .unmount))
        } else {
            Button("Mount") { store.mount(device) }
        }
        Button("Eject") { EjectFlow.request(device, store: store) }
            .disabled(store.isBusy(device, for: .eject))
    }
}
