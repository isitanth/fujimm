import SwiftUI

/// A panel made of zones. Each zone is one Liquid Glass surface, and an item
/// that changes zone glides from one surface to the other: it lifts off, the
/// two surfaces flow together around it, and it settles into its new place.
///
/// ```swift
/// ZoneBoard(zones: [.mounted, .unmounted], items: volumes, zone: \.zone) { zone in
///     Text(zone.title)
/// } tile: { volume in
///     VolumeRow(volume)
/// } placeholder: { _ in
///     Text("Nothing here")
/// }
/// ```
///
/// Every item stays one view for as long as it is in `items`, whatever its
/// zone: a single `ZoneLayout` places everything, so a move is one view going
/// from one place to another, and SwiftUI animates it like any other change
/// of position, interruptible at any point. Two lists would mean removing a
/// view here and inserting another there.
///
/// Everything a tile shows should come from its item. A tile that grows pushes
/// the ones below it and stretches its surface, and the board animates that
/// when it sees the item change; a change it cannot see is a jump.
public struct ZoneBoard<Item, Zone, Header, Tile, Placeholder>: View
where Item: Identifiable & Equatable, Zone: Hashable, Header: View, Tile: View, Placeholder: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isPanelOpen) private var isPanelOpen
    /// The items on their way from one zone to the other.
    @State private var travelling: Set<Item.ID> = []

    private let zones: [Zone]
    private let items: [Item]
    private let zone: (Item) -> Zone
    private let background: GlassPanelBackground
    private let onMove: (Item) -> Void
    private let header: (Zone) -> Header
    private let tile: (Item) -> Tile
    private let placeholder: (Zone) -> Placeholder

    /// - Parameters:
    ///   - zones: top to bottom.
    ///   - items: in the order they show within their zone.
    ///   - zone: where an item is now.
    ///   - onMove: called once for each item that changed zone while the panel
    ///     is open, for whatever has to be said besides showing it (a
    ///     VoiceOver announcement).
    public init(
        zones: [Zone],
        items: [Item],
        zone: @escaping (Item) -> Zone,
        background: GlassPanelBackground = .glassCard,
        onMove: @escaping (Item) -> Void = { _ in },
        @ViewBuilder header: @escaping (Zone) -> Header,
        @ViewBuilder tile: @escaping (Item) -> Tile,
        @ViewBuilder placeholder: @escaping (Zone) -> Placeholder
    ) {
        self.zones = zones
        self.items = items
        self.zone = zone
        self.background = background
        self.onMove = onMove
        self.header = header
        self.tile = tile
        self.placeholder = placeholder
    }

    public var body: some View {
        let entries = self.entries
        let arrangement = entries.map(\.slot)
        ZoneLayout(zoneCount: zones.count, metrics: theme.zoneMetrics) {
            ForEach(zones.indices, id: \.self) { i in
                // Where the surface goes. Its glass is drawn from here, in
                // the layer behind the board.
                Color.clear
                    .accessibilityHidden(true)
                    .glassPiece(id: ZoneRole.surface(i), shape: surfaceShape)
                    .layoutValue(key: ZoneRoleKey.self, value: .surface(i))
            }
            ForEach(zones.indices, id: \.self) { i in
                header(zones[i])
                    .glassContent(on: background)
                    .layoutValue(key: ZoneRoleKey.self, value: .header(i))
            }
            ForEach(zones.indices, id: \.self) { i in
                let isEmpty = !arrangement.contains { $0.zone == i }
                placeholder(zones[i])
                    .glassContent(on: background)
                    .opacity(isEmpty ? 1 : 0)
                    .accessibilityHidden(!isEmpty)
                    .layoutValue(key: ZoneRoleKey.self, value: .placeholder(i))
            }
            ForEach(entries) { entry in
                let isTravelling = travelling.contains(entry.item.id)
                ZoneTile(isTravelling: isTravelling, shape: tileShape) {
                    tile(entry.item)
                }
                .glassContent(on: background)
                .glassPiece(id: entry.id, shape: tileShape, isFormed: isTravelling)
                .layoutValue(key: ZoneRoleKey.self, value: .tile(entry.slot.zone))
                // Over the tiles it crosses.
                .zIndex(isTravelling ? 1 : 0)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
            }
        }
        .glassLayer(background, spacing: theme.motion.glassSpacing(
            isTravelling: !travelling.isEmpty, gap: theme.zoneSpacing
        ))
        // The inner one wins when both change: a volume that moves also has
        // something new to say.
        .animation(reduceMotion ? theme.motion.fade : theme.motion.travel, value: arrangement)
        .animation(theme.motion.settle, value: items)
        .onChange(of: arrangement) { old, new in follow(from: old, to: new) }
        .task(id: arrangement) {
            // Restarted, and so extended, by any further move.
            try? await Task.sleep(for: theme.motion.travelTime)
            guard !Task.isCancelled, !travelling.isEmpty else { return }
            withAnimation(theme.motion.fade) { travelling.removeAll() }
        }
    }

    private var surfaceShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: theme.surfaceCornerRadius, style: .continuous)
    }

    /// Concentric with the surface, whose sides are one inset away.
    private var tileShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: max(0, theme.surfaceCornerRadius - theme.tileInset), style: .continuous
        )
    }

    // MARK: Who is where

    /// An item and its zone's index: what the board animates on.
    private struct Slot: Hashable {
        let id: Item.ID
        let zone: Int
    }

    private struct Entry: Identifiable {
        let item: Item
        let slot: Slot
        /// The item alone, so it keeps its view when it moves. Under Reduce
        /// Motion the zone counts too: the item is replaced where it goes,
        /// with a crossfade, and nothing crosses the panel.
        let id: Key

        struct Key: Hashable {
            let item: Item.ID
            let zone: Int?
        }
    }

    private var entries: [Entry] {
        items.compactMap { item in
            guard let i = zones.firstIndex(of: zone(item)) else { return nil }
            return Entry(
                item: item, slot: Slot(id: item.id, zone: i),
                id: Entry.Key(item: item.id, zone: reduceMotion ? i : nil)
            )
        }
    }

    private func follow(from old: [Slot], to new: [Slot]) {
        guard isPanelOpen else { return }
        let before = Dictionary(old.map { ($0.id, $0.zone) }, uniquingKeysWith: { first, _ in first })
        let moved = Set(new.filter { slot in before[slot.id].map { $0 != slot.zone } ?? false }.map(\.id))
        guard !moved.isEmpty else { return }
        for item in items where moved.contains(item.id) { onMove(item) }
        guard !reduceMotion else { return }
        withAnimation(theme.motion.fade) { travelling.formUnion(moved) }
    }
}

/// One item on the board. At rest it has no surface of its own: it lies on
/// its zone's glass. On its way it is a drop of the same glass with a frosted
/// face, which keeps what it crosses from showing through its text once it
/// has formed. The face is here; the drop is in the layer behind the board,
/// with the rest of the glass.
private struct ZoneTile<Content: View>: View {
    let isTravelling: Bool
    let shape: RoundedRectangle
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            // While its height changes, a tile shows no more than its height.
            .clipShape(shape)
            .background {
                shape
                    .fill(.regularMaterial.shadow(.drop(color: .black.opacity(0.22), radius: 12, y: 6)))
                    .opacity(isTravelling ? 1 : 0)
            }
    }
}

// MARK: - Layout

/// What a subview of the board is, told to the layout.
enum ZoneRole: Hashable, Sendable {
    case surface(Int)
    case header(Int)
    case placeholder(Int)
    case tile(Int)
}

private struct ZoneRoleKey: LayoutValueKey {
    static let defaultValue: ZoneRole? = nil
}

/// Measures the board's subviews and puts them where `ZoneGeometry` says.
private struct ZoneLayout: Layout {
    let zoneCount: Int
    let metrics: ZoneGeometry.Metrics

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        solve(subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let geometry = solve(subviews)
        var placed = Array(repeating: 0, count: zoneCount)
        for subview in subviews {
            guard let role = subview[ZoneRoleKey.self] else { continue }
            let rect: CGRect
            switch role {
            case .surface(let i): rect = geometry.zones[i].surface
            case .header(let i): rect = geometry.zones[i].header
            case .placeholder(let i): rect = geometry.zones[i].placeholder
            case .tile(let i):
                rect = geometry.zones[i].tiles[placed[i]]
                placed[i] += 1
            }
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(rect.size)
            )
        }
    }

    private func solve(_ subviews: Subviews) -> ZoneGeometry {
        var zones = Array(
            repeating: ZoneGeometry.Zone(header: 0, tiles: [], placeholder: 0), count: zoneCount
        )
        for subview in subviews {
            guard let role = subview[ZoneRoleKey.self] else { continue }
            switch role {
            case .surface: break
            case .header(let i): zones[i].header = height(of: subview, width: metrics.width)
            case .placeholder(let i): zones[i].placeholder = height(of: subview, width: metrics.tileWidth)
            case .tile(let i): zones[i].tiles.append(height(of: subview, width: metrics.tileWidth))
            }
        }
        return ZoneGeometry(zones, metrics: metrics)
    }

    private func height(of subview: LayoutSubview, width: CGFloat) -> CGFloat {
        subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}
