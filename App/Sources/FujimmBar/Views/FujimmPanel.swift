import GlassMenuKit
import SwiftUI

/// The menu bar panel, final design.
///
/// Built on candidate E (volumes first) with two pieces of candidate A: the
/// swipeable strip of shooting days, and the folding list of other volumes.
/// Three levels, top to bottom, each with one job:
///
///   1. Header       where the backup goes, how much room is left, refresh
///   2. Card platter the camera card: capacity, backup state and its one
///                   action, import progress, then its days (swipe)
///   3. Other volumes every other removable volume, mount / eject
///   then the commands (backup folder, settings, quit)
///
/// Every volume, card or not, shares one row anatomy: glyph in a 26 pt
/// column, name over a one-line subtitle, the action on the right (a glass
/// circle for a glyph, a glass capsule for a word).
struct FujimmPanel: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    var theme: GlassMenuTheme = .fujimm

    var body: some View {
        GlassPanel(background: background) {
            PanelHeader(store: store)
                .padding(.bottom, 8)

            // The platters carry their own edges: no hairline around them.
            if store.cards.isEmpty {
                NoCardPlatter()
            } else {
                VStack(spacing: 8) {
                    ForEach(store.cards) { card in
                        CardPlatter(
                            store: store,
                            card: card,
                            isSelected: card.id == store.selectedCard?.id,
                            showsSelection: store.cards.count > 1
                        )
                    }
                }
            }

            OtherVolumesSection(store: store)
            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store)
        }
        .glassMenuTheme(theme)
        // Dark glass on any wallpaper, light or dark mode: white text stays
        // readable and the panel reads as one material.
        .environment(\.colorScheme, .dark)
        .onAppear { store.panelDidAppear() }
    }
}

extension GlassMenuTheme {
    /// The fujimm look: standard metrics, glass tinted dark.
    static let fujimm: GlassMenuTheme = {
        var theme = GlassMenuTheme.standard
        theme.glassTint = Color.black.opacity(0.42)
        return theme
    }()

    /// The same look, with the card filling its window instead of floating
    /// inside it. For the real `MenuBarExtra` only: that window draws glass of
    /// its own, so an inset card leaves a lighter frame around the panel. The
    /// floating inset is still right for the snapshots and previews, which
    /// compose the panel onto a wallpaper themselves.
    static let fujimmMenuBar: GlassMenuTheme = {
        var theme = GlassMenuTheme.fujimm
        theme.cardInset = 0
        return theme
    }()
}

#Preview("Partly backed up") {
    GlassPreviewStage { FujimmPanel(store: .preview(.partial), background: .simulatedGlass) }
}

#Preview("Importing") {
    GlassPreviewStage { FujimmPanel(store: .preview(.importing), background: .simulatedGlass) }
}

#Preview("Two cards") {
    GlassPreviewStage { FujimmPanel(store: .preview(.twoCards), background: .simulatedGlass) }
}

#Preview("No card") {
    GlassPreviewStage { FujimmPanel(store: .preview(.noCard), background: .simulatedGlass) }
}
