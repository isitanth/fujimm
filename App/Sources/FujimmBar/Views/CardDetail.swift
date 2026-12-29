import GlassMenuKit
import SwiftUI

/// A mounted card's backup, top to bottom: how much of the card is safe, the
/// one thing to do about it, a line that says why, and its shooting days.
struct CardDetail: View {
    /// Left and right of the text, inside the tile.
    static let margin: CGFloat = 14
    /// Beyond this many mounted cards their days are folded away, so that the
    /// panel fits a laptop's screen.
    private static let mostCardsWithDays = 2

    @Environment(\.glassMenuTheme) private var theme
    let store: BarStore
    let card: CardItem
    /// nil = the most recent page of days.
    @State private var dayPage: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            figures
            if card.savedPercent != nil || hasAction { progress }
            notes
            if !card.days.isEmpty && store.cards.count <= Self.mostCardsWithDays { days }
        }
        .padding(.bottom, 8)
    }

    // MARK: How much is safe

    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let percent = card.savedPercent {
                Text(Fmt.percent(percent))
                    .font(.system(size: 26, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(percent)))
                Text("saved")
            } else {
                Text(card.state.title)
                    .font(.system(size: 15, weight: .semibold))
            }
            Spacer(minLength: 6)
            if let remainder = card.remainder {
                Text(remainder)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .frame(height: 30)
        .padding(.top, 4)
        .padding(.horizontal, Self.margin)
        .accessibilityElement(children: .combine)
    }

    // MARK: What to do

    private var hasAction: Bool { card.state.isImporting || card.state.canImport }

    private var progress: some View {
        HStack(spacing: 12) {
            if let percent = card.savedPercent {
                PanelProgressBar(value: Double(percent) / 100, tint: card.state.tint)
            } else {
                Spacer(minLength: 0)
            }
            if card.state.isImporting {
                Button("Stop") { store.cancelImport() }
                    .buttonStyle(PanelButtonStyle())
            } else if card.state.canImport {
                Button("Back up") { store.startImport(card.id) }
                    .buttonStyle(PanelButtonStyle(.prominent))
                    .disabled(!store.canBackUp(card))
            }
        }
        .frame(height: 34)
        .padding(.leading, Self.margin)
        .padding(.trailing, 10)
    }

    // MARK: Why

    private var notes: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let caption {
                Text(caption)
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(isFailed ? 3 : 1)
                    .truncationMode(isFailed ? .tail : .middle)
            }
            if let warning = card.warning {
                NoteLine(warning, tint: .orange)
            }
        }
        .padding(.top, 3)
        .padding(.horizontal, Self.margin)
    }

    private var caption: String? {
        // Nowhere to back up to: "Back up" cannot be pressed, and this says why.
        if card.state.canImport && store.destinationInfo == nil { return DestinationInfo.missing(store.destination) }
        return card.caption(BackupPlace(store.destination))
    }

    private var isFailed: Bool {
        if case .failed = card.state { return true }
        return false
    }

    // MARK: Days

    private var days: some View {
        let pages = pagesFromEnd(card.days, size: 5)
        let page = Binding<Int>(
            get: { dayPage ?? pages.count - 1 },
            set: { dayPage = $0 }
        )
        return SwipePager(count: pages.count, index: page) { i in
            ColumnStrip(items: pages[i].map(stripItem), minimumColumns: 5) { item in
                dayMenu(item.id)
            }
        }
        .padding(.top, 8)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.primary.opacity(theme.dividerOpacity))
                .frame(height: 1)
                .padding(.horizontal, 8)
        }
        .padding(.top, 9)
    }

    private func stripItem(_ day: DayBucket) -> StripItem {
        let label = Fmt.shortDay(day.day)
        let size = day.bytes.map(Fmt.bytes)
        return StripItem(
            id: day.day,
            label: label,
            icon: day.state.icon,
            value: size ?? "—",
            summary: [label, day.state.title, size].compactMap { $0 }.joined(separator: ", ")
        )
    }

    /// Right-click on a day: back up that day alone (fujimm --since D
    /// --until D), or open it in the backup.
    @ViewBuilder
    private func dayMenu(_ key: String) -> some View {
        if let day = card.days.first(where: { $0.day == key }) {
            Button("Back Up \(Fmt.shortDay(key)) Only") {
                store.startImport(card.id, day: key)
            }
            .disabled(!day.state.needsBackup || !store.canBackUp(card))
            Button("Show in Backup") { store.revealBackup(day: key) }
        }
    }
}

/// Splits `items` into pages of `size`, the most recent page full: the last
/// page is the one the pager opens on.
func pagesFromEnd<T>(_ items: [T], size: Int) -> [[T]] {
    var pages: [[T]] = []
    var end = items.count
    while end > 0 {
        let start = max(0, end - size)
        pages.insert(Array(items[start..<end]), at: 0)
        end = start
    }
    return pages
}
