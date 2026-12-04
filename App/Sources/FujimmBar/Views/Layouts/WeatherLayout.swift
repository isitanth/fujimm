import GlassMenuKit
import SwiftUI

/// A · Weather. The first mockup, unchanged in shape, with one addition: the
/// day strip now holds every shooting day, five per page, and follows a
/// two-finger swipe (chevrons and dots for a mouse).
struct WeatherLayout: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    /// nil = the most recent page.
    @State private var dayPage: Int?

    var body: some View {
        GlassPanel(background: background) {
            if let card = store.selectedCard {
                HeaderSummary(
                    title: card.info.name,
                    titleAccessory: .symbol(card.info.fujifilm ? "camera.fill" : "sdcard.fill"),
                    value: card.state.heroValue,
                    statusIcon: card.state.icon,
                    statusTitle: card.state.title,
                    statusDetail: card.state.detail
                )
                PanelDivider()
                gauge(for: card)

                if !card.days.isEmpty {
                    PanelDivider()
                    dayStrip(card)
                }
            } else {
                NoCardHeader()
            }

            if !store.cards.isEmpty {
                PanelDivider()
                CardList(store: store)
            }
            DevicesSection(store: store)
            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store)
        }
        .onChange(of: store.selectedID) { dayPage = nil }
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

    private func dayStrip(_ card: CardItem) -> some View {
        let pages = pagesFromEnd(card.days, size: 5)
        let page = Binding<Int>(
            get: { dayPage ?? pages.count - 1 },
            set: { dayPage = $0 }
        )
        return SwipePager(count: pages.count, index: page) { i in
            ColumnStrip(items: pages[i].map(stripItem), minimumColumns: 5)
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
}
