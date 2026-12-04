import GlassMenuKit
import SwiftUI

/// C · Filmstrip. One card per shooting day, swiped like photos in a
/// viewer: date, state, a mosaic of the day's shots, and the day's actions.
///
/// The most photographic of the five, and the one that needs real
/// thumbnails (phase 3) to pay off; the tiles are placeholders until then.
struct FilmstripLayout: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    @State private var dayPage: Int?

    var body: some View {
        GlassPanel(background: background) {
            if let card = store.selectedCard {
                CardCompactHeader(card: card)

                if !card.days.isEmpty {
                    PanelDivider()
                    let focus = card.focusDay.flatMap { f in card.days.firstIndex { $0.day == f.day } }
                    SwipePager(
                        count: card.days.count,
                        index: Binding(
                            get: { dayPage ?? focus ?? card.days.count - 1 },
                            set: { dayPage = $0 }
                        )
                    ) { i in
                        DayCard(store: store, card: card, day: card.days[i])
                    }
                }
            } else {
                NoCardHeader()
            }

            if store.cards.count > 1 {
                PanelDivider()
                CardList(store: store)
            }
            DevicesSection(store: store, initiallyExpanded: false)
            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store)
        }
        .onChange(of: store.selectedID) { dayPage = nil }
    }
}

private struct DayCard: View {
    let store: BarStore
    let card: CardItem
    let day: DayBucket
    @Environment(\.glassMenuTheme) private var theme

    private let columns = 3
    private let rows = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Fmt.weekday(day.day).uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(Fmt.mediumDay(day.day))
                        .font(.system(size: 17, weight: .semibold))
                }
                Spacer(minLength: 6)
                StatusChip(day.state.title, icon: day.state.icon, tint: day.state.tint)
            }

            mosaic

            HStack(spacing: 12) {
                Label("\(day.photos)", systemImage: "photo")
                Label("\(day.videos)", systemImage: "video")
                Spacer()
                Text(day.bytes.map(Fmt.bytes) ?? "—")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .monospacedDigit()

            DayActions(store: store, card: card, day: day)
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 4)
    }

    private var mosaic: some View {
        let shown = columns * rows
        let total = day.photos + day.videos
        return Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { column in
                        let i = row * columns + column
                        ThumbnailTile(seed: day.day, index: i, isVideo: i >= day.photos && i < total)
                            .aspectRatio(3 / 2, contentMode: .fit)
                            .overlay {
                                if i == shown - 1 && total > shown {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.black.opacity(0.45))
                                    Text("+\(total - shown + 1)")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .opacity(i < max(total, 1) ? 1 : 0.15)
                    }
                }
            }
        }
    }
}
