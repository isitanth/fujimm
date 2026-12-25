import XCTest
@testable import GlassMenuKit

/// Where the board puts its surfaces, headers and tiles. The numbers are the
/// fujimm panel's: 320 pt wide, 48 pt rows, 6 pt in from the edges.
final class ZoneGeometryTests: XCTestCase {

    private let metrics = ZoneGeometry.Metrics(width: 320, zoneSpacing: 8, tileInset: 6, tileSpacing: 2)

    private func zone(_ tiles: CGFloat...) -> ZoneGeometry.Zone {
        ZoneGeometry.Zone(header: 30, tiles: tiles, placeholder: 30)
    }

    func testASurfaceHoldsItsHeaderItsTilesAndTheInsetBelow() {
        let board = ZoneGeometry([zone(214, 48)], metrics: metrics)

        XCTAssertEqual(board.zones[0].surface, CGRect(x: 0, y: 0, width: 320, height: 30 + 214 + 2 + 48 + 6))
        XCTAssertEqual(board.zones[0].header, CGRect(x: 0, y: 0, width: 320, height: 30))
        XCTAssertEqual(board.zones[0].tiles, [
            CGRect(x: 6, y: 30, width: 308, height: 214),
            CGRect(x: 6, y: 246, width: 308, height: 48),
        ])
    }

    func testAnEmptyZoneIsAsTallAsItsPlaceholder() {
        let board = ZoneGeometry([zone()], metrics: metrics)

        XCTAssertEqual(board.zones[0].surface.height, 30 + 30 + 6)
        XCTAssertEqual(board.zones[0].placeholder, CGRect(x: 6, y: 30, width: 308, height: 30))
    }

    /// The placeholder fades in place: it must not depend on the tiles.
    func testThePlaceholderStaysWhereItIsWhenTilesArrive() {
        XCTAssertEqual(
            ZoneGeometry([zone()], metrics: metrics).zones[0].placeholder,
            ZoneGeometry([zone(48)], metrics: metrics).zones[0].placeholder
        )
    }

    func testTheSecondZoneStartsOneGapBelowTheFirst() {
        let board = ZoneGeometry([zone(48), zone(48)], metrics: metrics)

        XCTAssertEqual(board.zones[1].surface.minY, board.zones[0].surface.maxY + 8)
        XCTAssertEqual(board.size, CGSize(width: 320, height: 84 + 8 + 84))
    }

    /// What a move looks like to the layout: the same tile, elsewhere, and
    /// both surfaces resized around it.
    func testATileThatChangesZoneResizesBoth() {
        let before = ZoneGeometry([zone(48, 48), zone()], metrics: metrics)
        let after = ZoneGeometry([zone(48), zone(48)], metrics: metrics)

        XCTAssertEqual(before.zones[0].surface.height - after.zones[0].surface.height, 50)
        XCTAssertEqual(after.zones[1].surface.height - before.zones[1].surface.height, 18)
        XCTAssertGreaterThan(after.zones[1].tiles[0].minY, before.zones[0].tiles[1].minY)
    }

    func testNoZonesTakeNoRoom() {
        XCTAssertEqual(ZoneGeometry([], metrics: metrics).size.height, 0)
    }
}
