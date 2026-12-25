import Foundation

/// Where everything in a `ZoneBoard` goes: arithmetic only, so it is tested
/// without a window. Zones stack from the top; each one is a surface holding
/// a header, then its tiles, or a placeholder when it has none.
struct ZoneGeometry: Equatable, Sendable {
    struct Metrics: Equatable, Sendable {
        var width: CGFloat
        /// The gap between two surfaces.
        var zoneSpacing: CGFloat
        /// How far a tile sits from the surface's sides and its bottom edge.
        var tileInset: CGFloat
        /// The gap between two tiles of one zone.
        var tileSpacing: CGFloat

        var tileWidth: CGFloat { max(0, width - 2 * tileInset) }
    }

    /// The measured heights of one zone.
    struct Zone: Equatable, Sendable {
        var header: CGFloat
        var tiles: [CGFloat]
        /// Shown, and counted, only when there are no tiles.
        var placeholder: CGFloat
    }

    struct Placement: Equatable, Sendable {
        var surface: CGRect
        var header: CGRect
        var placeholder: CGRect
        var tiles: [CGRect]
    }

    let zones: [Placement]
    let size: CGSize

    init(_ zones: [Zone], metrics: Metrics) {
        var placements: [Placement] = []
        var top: CGFloat = 0
        for (i, zone) in zones.enumerated() {
            if i > 0 { top += metrics.zoneSpacing }
            let header = CGRect(x: 0, y: top, width: metrics.width, height: zone.header)
            // The placeholder keeps its place whether or not it shows, so it
            // fades where it stands instead of sliding in.
            let placeholder = CGRect(
                x: metrics.tileInset, y: header.maxY, width: metrics.tileWidth, height: zone.placeholder
            )
            var tiles: [CGRect] = []
            var y = header.maxY
            for (j, height) in zone.tiles.enumerated() {
                if j > 0 { y += metrics.tileSpacing }
                tiles.append(CGRect(x: metrics.tileInset, y: y, width: metrics.tileWidth, height: height))
                y += height
            }
            let content = tiles.last?.maxY ?? placeholder.maxY
            let bottom = content + metrics.tileInset
            placements.append(Placement(
                surface: CGRect(x: 0, y: top, width: metrics.width, height: bottom - top),
                header: header,
                placeholder: placeholder,
                tiles: tiles
            ))
            top = bottom
        }
        self.zones = placements
        self.size = CGSize(width: metrics.width, height: top)
    }
}
