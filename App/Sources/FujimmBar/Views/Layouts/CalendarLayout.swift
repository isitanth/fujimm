import GlassMenuKit
import SwiftUI

/// B · Calendar. The card's shooting days on a month grid that swipes from
/// month to month. A filled disc is a day already backed up, a dashed ring a
/// day that is not; click a day to see it and back up that day alone.
///
/// Best when a card spans weeks: "did I back up the Iceland week?" is one
/// glance instead of a scroll.
struct CalendarLayout: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard
    @State private var selectedDay: String?
    @State private var monthPage: Int?

    var body: some View {
        GlassPanel(background: background) {
            if let card = store.selectedCard {
                CardCompactHeader(card: card)
                PanelDivider()

                if card.days.isEmpty {
                    PanelSection {
                        Text("No shooting days to show.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    calendar(card)
                    legend
                    if let day = selected(in: card) {
                        PanelDivider()
                        DayDetail(store: store, card: card, day: day)
                    }
                }
            } else {
                NoCardHeader()
            }

            if store.cards.count > 1 {
                PanelDivider()
                CardList(store: store)
            }
            DevicesSection(store: store)
            ErrorSection(store: store)
            PanelDivider()
            PanelFooter(store: store)
        }
        .onChange(of: store.selectedID) {
            selectedDay = nil
            monthPage = nil
        }
    }

    private func calendar(_ card: CardItem) -> some View {
        let keys = card.days.map(\.day)
        let months = YearMonth.range(
            YearMonth(dayKey: keys.first!) ?? YearMonth(year: 2026, month: 1),
            YearMonth(dayKey: keys.last!) ?? YearMonth(year: 2026, month: 1)
        )
        let marks = Dictionary(uniqueKeysWithValues: card.days.map { ($0.day, $0.state.mark) })
        let focusMonth = selected(in: card).flatMap { YearMonth(dayKey: $0.day) }
        let defaultPage = focusMonth.flatMap { months.firstIndex(of: $0) } ?? months.count - 1

        return MonthCalendar(
            months: months,
            marks: marks,
            selection: Binding(
                get: { selected(in: card)?.day },
                set: { selectedDay = $0 }
            ),
            monthIndex: Binding(
                get: { monthPage ?? defaultPage },
                set: { monthPage = $0 }
            )
        )
    }

    private func selected(in card: CardItem) -> DayBucket? {
        if let selectedDay, let day = card.days.first(where: { $0.day == selectedDay }) {
            return day
        }
        return card.focusDay
    }

    private var legend: some View {
        HStack(spacing: 12) {
            LegendItem(mark: DayState.backedUp.mark, title: "Backed up")
            LegendItem(mark: DayState.partial(left: 1).mark, title: "Partly")
            LegendItem(mark: DayState.missing.mark, title: "Not yet")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }
}

private struct LegendItem: View {
    let mark: CalendarMark
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Group {
                switch mark.style {
                case .filled:
                    Circle().fill(mark.tint)
                case .ring:
                    Circle().strokeBorder(mark.tint, lineWidth: 1.2)
                case .dashed:
                    Circle().strokeBorder(mark.tint, style: StrokeStyle(lineWidth: 1.2, dash: [2, 1.6]))
                }
            }
            .frame(width: 9, height: 9)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
