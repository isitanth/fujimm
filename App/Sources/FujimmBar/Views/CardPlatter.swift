import GlassMenuKit
import SwiftUI

/// The camera card, grouped on one platter: what it is, how full it is,
/// whether it is backed up and the one thing to do about it, then its
/// shooting days. With several cards, the selected one shows its days and
/// the others stay one block high; click one to select it.
struct CardPlatter: View {
    let store: BarStore
    let card: CardItem
    let isSelected: Bool
    let showsSelection: Bool

    @Environment(\.glassMenuTheme) private var theme
    /// nil = the most recent page of days.
    @State private var dayPage: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VolumeIdentity(
                symbol: "sdcard.fill",
                isMounted: true,
                title: card.info.name,
                subtitle: card.capacityLine
            ) {
                RowActionButton(.symbol("eject.fill"), help: "Eject \(card.info.name)") {
                    EjectFlow.request(card, store: store)
                }
                .disabled(card.state.isImporting)
            }

            GradientBar(value: card.usedFraction, gradient: .capacity, style: .fill)
                .padding(.horizontal, theme.horizontalPadding)

            statusRow

            if case .importing(let progress) = card.state {
                importProgress(progress)
            } else {
                Text(card.coverageSubtitle)
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, theme.horizontalPadding)
            }

            if isSelected && !card.days.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)
                    .padding(.horizontal, theme.horizontalPadding)
                dayStrip
            }
        }
        .panelPlatter(isHighlighted: showsSelection && isSelected)
        .contentShape(Rectangle())
        .onTapGesture { store.select(card.id) }
        .contextMenu { CardMenu(store: store, card: card) }
        .onChange(of: card.id) { dayPage = nil }
    }

    // MARK: Status

    private var statusRow: some View {
        HStack(spacing: 8) {
            StatusChip(card.state.title, icon: card.state.icon, tint: card.state.tint)
            Text(card.state.heroValue)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Spacer(minLength: 6)
            if card.state.isImporting {
                PillButton("Stop", icon: .symbol("stop.fill")) { store.cancelImport() }
            } else if card.state.canImport {
                PillButton("Back up", icon: .symbol("arrow.down.circle.fill"), tint: .accentColor) {
                    store.startImport(card.id)
                }
                .disabled(store.isImporting)
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
    }

    private func importProgress(_ progress: ImportProgress) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            GradientBar(value: progress.fraction, gradient: .importProgress, style: .fill)
            Text(progress.statusLine)
                .font(theme.fonts.secondary)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, theme.horizontalPadding)
    }

    // MARK: Days

    private var dayStrip: some View {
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

    /// Right-click on a day: back up that day alone (fujimm --since D
    /// --until D), or open it in the backup.
    @ViewBuilder
    private func dayMenu(_ key: String) -> some View {
        if let day = card.days.first(where: { $0.day == key }) {
            Button("Back up \(Fmt.shortDay(key)) only") {
                store.startImport(card.id, day: key)
            }
            .disabled(!day.state.needsBackup || store.isImporting)
            Button("Show in backup") { store.revealBackup(day: key) }
        }
    }
}

/// Shown instead of a card platter when no camera card is mounted.
struct NoCardPlatter: View {
    var body: some View {
        VolumeIdentity(
            symbol: "sdcard",
            isMounted: false,
            title: "No camera card",
            subtitle: "Insert one, or mount it below"
        ) {
            EmptyView()
        }
        .panelPlatter()
    }
}

/// The row anatomy every volume shares: a glyph in a fixed column, name over
/// one line of detail, the action on the right.
struct VolumeIdentity<Action: View>: View {
    let symbol: String
    let isMounted: Bool
    let title: String
    let subtitle: String
    @ViewBuilder let action: () -> Action

    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isMounted ? Color.primary : Color.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            action()
        }
        .padding(.horizontal, theme.horizontalPadding)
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

extension CardItem {
    var usedFraction: Double {
        guard info.capacity > 0 else { return 0 }
        return Double(info.capacity - info.free) / Double(info.capacity)
    }

    var capacityLine: String {
        let kind = info.fujifilm ? "Fujifilm card" : "Camera card"
        return "\(kind) · \(Fmt.bytes(info.capacity - info.free)) of \(Fmt.bytes(info.capacity))"
    }
}

extension ImportProgress {
    /// "60/144 · DSCF6892.RAF · 124 MB/s · 2m 4s left"
    var statusLine: String {
        var parts: [String] = []
        if total > 0 { parts.append("\(index)/\(total)") }
        parts.append((file as NSString).lastPathComponent)
        if bytesPerSecond > 0 { parts.append(Fmt.rate(bytesPerSecond)) }
        if let eta { parts.append("\(Fmt.duration(eta)) left") }
        return parts.joined(separator: " · ")
    }
}
