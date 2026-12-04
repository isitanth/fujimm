import GlassMenuKit
import SwiftUI

/// D · Essential. The question the panel exists to answer, and nothing else
/// on the first screen: is this card backed up? One ring, one sentence, one
/// button whose label is what will happen. Several cards swipe left and right.
///
/// The fastest for "insert, back up, eject"; the weakest for browsing days.
struct EssentialLayout: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    @State private var cardPage: Int?

    var body: some View {
        GlassPanel(background: background) {
            if store.cards.isEmpty {
                EmptyVerdict()
            } else {
                let selected = store.cards.firstIndex { $0.id == store.selectedCard?.id } ?? 0
                SwipePager(
                    count: store.cards.count,
                    index: Binding(
                        get: { cardPage ?? selected },
                        set: { i in
                            cardPage = i
                            store.select(store.cards[i].id)
                        }
                    )
                ) { i in
                    Verdict(store: store, card: store.cards[i])
                }
            }

            if let destination = store.destinationInfo {
                PanelDivider()
                PanelSection {
                    Label(
                        "Backing up to \(destination.volumeName) · \(Fmt.bytes(destination.freeSpace)) free",
                        systemImage: "externaldrive.fill"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }

            DevicesSection(store: store, initiallyExpanded: false)
            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store, cardActions: false)
        }
    }
}

private struct Verdict: View {
    let store: BarStore
    let card: CardItem
    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        let verdict = card.state.verdict
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                Text(card.info.name)
                    .font(theme.fonts.title)
                PanelIconView(.symbol(card.info.fujifilm ? "camera.fill" : "sdcard.fill"), size: 9)
                Spacer()
                StatusChip(card.state.title, icon: card.state.icon, tint: card.state.tint)
            }
            .padding(.horizontal, theme.horizontalPadding)

            RingGauge(value: ringValue, gradient: ringGradient, lineWidth: 11, size: 136) {
                VStack(spacing: 0) {
                    Text(card.state.heroValue)
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(card.state.isImporting ? "copied" : "backed up")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 3) {
                Text(verdict.title)
                    .font(.system(size: 14, weight: .semibold))
                Text(verdict.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, theme.horizontalPadding)

            primaryAction

            HStack(spacing: 8) {
                PillButton("Deep check", icon: .symbol("checkmark.shield")) { store.deepCheck(card.id) }
                    .disabled(card.state.isImporting)
                PillButton("Show files", icon: .symbol("folder")) { store.reveal(card) }
                if !card.state.isFullyBackedUp && !card.state.isImporting {
                    PillButton("Eject", icon: .symbol("eject")) { EjectFlow.request(card, store: store) }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var ringValue: Double {
        if case .importing(let p) = card.state { return p.fraction }
        return card.state.coverage ?? 0
    }

    private var ringGradient: Gradient {
        card.state.isImporting ? .importProgress : .ringCoverage
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch card.state {
        case .importing:
            PrimaryActionButton("Stop import", icon: .symbol("stop.fill"), prominence: .secondary) {
                store.cancelImport()
            }
        case .backedUp, .empty:
            PrimaryActionButton("Eject \(card.info.name)", icon: .symbol("eject.fill"), tint: .green) {
                store.eject(card)
            }
        case .checking:
            PrimaryActionButton("Checking…", prominence: .secondary) {}
                .disabled(true)
        case .partial(_, _, let bytes), .notBackedUp(_, let bytes):
            PrimaryActionButton("Back up \(Fmt.bytes(bytes))", icon: .symbol("arrow.down.circle.fill")) {
                store.startImport(card.id)
            }
            .disabled(store.isImporting)
        case .unknown, .failed:
            PrimaryActionButton("Back up", icon: .symbol("arrow.down.circle.fill")) {
                store.startImport(card.id)
            }
            .disabled(store.isImporting)
        }
    }
}

private struct EmptyVerdict: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "sdcard")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text("Insert a card")
                .font(.system(size: 14, weight: .semibold))
            Text("Its backup state appears here as soon as it mounts.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 14)
    }
}
