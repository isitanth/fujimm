import XCTest
@testable import GlassMenuKit

/// The window under the item, its height while the content moves, and what a
/// press lands on. In AppKit's coordinates: y grows upward.
final class PanelPlacementTests: XCTestCase {

    /// A 1512 x 982 pt screen with a 33 pt menu bar.
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let visible = CGRect(x: 0, y: 0, width: 1512, height: 949)
    private let glass = CGSize(width: 320, height: 400)
    private let room = PanelRoom.standard

    private func item(x: CGFloat) -> CGRect { CGRect(x: x, y: 949, width: 34, height: 33) }

    /// What is drawn: the window without the room for the shadow.
    private func glassFrame(_ window: CGRect) -> CGRect {
        CGRect(
            x: window.minX + room.sides, y: window.minY + room.bottom,
            width: window.width - 2 * room.sides, height: window.height - room.top - room.bottom
        )
    }

    // MARK: Place

    func testTheGlassHangsUnderTheItemLeftEdgesAligned() {
        let frame = glassFrame(PanelPlacement.window(glass: glass, under: item(x: 900), on: visible))

        XCTAssertEqual(frame, CGRect(x: 900, y: 949 - 6 - 400, width: 320, height: 400))
    }

    func testItStaysOnTheScreen() {
        let right = glassFrame(PanelPlacement.window(glass: glass, under: item(x: 1470), on: visible))
        XCTAssertEqual(right.maxX, 1512 - 8)

        let left = glassFrame(PanelPlacement.window(glass: glass, under: item(x: 0), on: visible))
        XCTAssertEqual(left.minX, 8)
    }

    /// A screen to the left of the main one has negative coordinates.
    func testItStaysOnTheItemsOwnScreen() {
        let other = CGRect(x: -1920, y: 100, width: 1920, height: 1055)
        let frame = glassFrame(PanelPlacement.window(
            glass: glass, under: CGRect(x: -40, y: 1155, width: 34, height: 25), on: other
        ))

        XCTAssertEqual(frame.maxX, -8)
        XCTAssertEqual(frame.maxY, 1155 - 6)
    }

    // MARK: Height

    func testTheWindowGrowsAtOnce() {
        let change = PanelPlacement.height(from: 300, to: 466)
        XCTAssertEqual(change.now, 466)
        XCTAssertNil(change.later)
    }

    /// Shrinking at once would cut the surfaces still on their way up.
    func testTheWindowShrinksOnlyAfterwards() {
        let change = PanelPlacement.height(from: 466, to: 300)
        XCTAssertEqual(change.now, 466)
        XCTAssertEqual(change.later, 300)
    }

    func testTheWindowWaitsForTheLongestMovement() {
        XCTAssertGreaterThan(PanelPlacement.settlingTime, PanelMotion().travelTime)
    }

    // MARK: Presses

    /// With the panel open under its item: the glass is 900...1220 x 543...943.
    private func target(_ x: CGFloat, _ y: CGFloat) -> PanelPlacement.PressTarget {
        PanelPlacement.target(
            of: CGPoint(x: x, y: y),
            window: PanelPlacement.window(glass: glass, under: item(x: 900), on: visible),
            item: item(x: 900), screens: [(screen, visible)]
        )
    }

    func testAPressIsOnThePanelTheItemTheMenuBarOrElsewhere() {
        XCTAssertEqual(target(1000, 700), .panel)
        XCTAssertEqual(target(910, 960), .item)
        XCTAssertEqual(target(1300, 960), .menuBar)
        XCTAssertEqual(target(500, 500), .elsewhere)
    }

    /// The pointer thrown against the top of the screen reports the very edge.
    func testTheEdgeOfTheScreenIsStillTheItem() {
        XCTAssertEqual(target(910, 982), .item)
        XCTAssertEqual(target(1300, 982), .menuBar)
    }

    func testTheFirstPointUnderTheMenuBarIsNotInIt() {
        XCTAssertEqual(target(1300, 949), .elsewhere)
    }

    func testAPressOnTheRoomAroundTheGlassIsNotOnThePanel() {
        let window = CGSize(width: glass.width + 48, height: glass.height + 30)

        XCTAssertTrue(PanelPlacement.isOnGlass(CGPoint(x: 180, y: 200), of: window))
        XCTAssertFalse(PanelPlacement.isOnGlass(CGPoint(x: 10, y: 200), of: window))
        XCTAssertFalse(PanelPlacement.isOnGlass(CGPoint(x: 180, y: 10), of: window))
    }
}
