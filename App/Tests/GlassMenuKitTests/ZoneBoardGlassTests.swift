import AppKit
import SwiftUI
import XCTest
@testable import GlassMenuKit

/// What is drawn over what, on the real glass.
///
/// A snapshot imitates the glass and cannot tell. The words of a board were
/// once drawn under its glass, which blurred them past reading, while every
/// picture of the panel was right. So this looks at the layers of a board in a
/// window, back to front, as the system built them.
@MainActor
final class ZoneBoardGlassTests: XCTestCase {
    func testNothingIsDrawnUnderTheGlass() throws {
        let window = window(on: Rows())
        defer { window.close() }
        turn(for: 0.4)
        try assertTheGlassIsBehindEverything(in: window)
    }

    func testNothingIsDrawnUnderTheGlassWhileAnItemTravels() throws {
        let rows = Rows()
        let window = window(on: rows)
        defer { window.close() }
        turn(for: 0.4)
        rows.places.removeAll()
        rows.items[0].zone = 1
        // The drop forms, crosses the gap, settles and dissolves.
        for _ in 0..<18 {
            turn(for: 0.1)
            try assertTheGlassIsBehindEverything(in: window)
        }
        // Gliding, it has been in many places. Where no animation plays, it is
        // where it goes at once.
        try XCTSkipUnless(rows.places.count > 2, "Nothing travelled here: there is no trip to look at.")
    }

    // MARK: A board in a window

    fileprivate struct Row: Identifiable, Equatable {
        let id: Int
        var zone: Int
    }

    @Observable
    fileprivate final class Rows {
        var items = [Row(id: 1, zone: 0), Row(id: 2, zone: 0), Row(id: 3, zone: 1)]
        /// Everywhere item 1 has been.
        @ObservationIgnored var places: Set<CGFloat> = []
    }

    private struct Board: View {
        let rows: Rows

        /// A slow trip, for a slow machine to see more than one step of it.
        private var theme: GlassMenuTheme {
            var theme = GlassMenuTheme()
            theme.motion.travelDuration = 1
            return theme
        }

        var body: some View {
            ZoneBoard(zones: [0, 1], items: rows.items, zone: { $0.zone }) { zone in
                Text("Zone \(zone)")
            } tile: { row in
                Text("Item \(row.id)").padding(8)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: {
                        if row.id == 1 { rows.places.insert($0) }
                    }
                    // Without it, a Mac that asks for less motion, as GitHub's do,
                    // tells of the last place only, though the item glides.
                    .geometryGroup()
            } placeholder: { _ in
                Text("Nothing here")
            }
            .glassMenuTheme(theme)
            .environment(\.isPanelOpen, true)
            // Asked for less motion, the board moves nothing.
            .environment(\._accessibilityReduceMotion, false)
            .padding(24)
        }
    }

    /// Off every screen: only its layers matter.
    private func window(on rows: Rows) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: Board(rows: rows))
        host.frame.size = host.fittingSize
        let window = NSWindow(
            contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        return window
    }

    private func turn(for seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    // MARK: Its layers

    private enum Paint: Equatable {
        case glass
        /// Text or a drawing: a layer with something in it.
        case content
    }

    private func assertTheGlassIsBehindEverything(
        in window: NSWindow, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let root = try XCTUnwrap(window.contentView?.layer, file: file, line: line)
        let paints = Self.paints(of: root)
        guard let lastGlass = paints.lastIndex(of: .glass) else {
            throw XCTSkip("No layer here says it is glass: there is no order to check.")
        }
        // Two headers and three items: without them the order proves nothing.
        XCTAssertGreaterThanOrEqual(paints.filter { $0 == .content }.count, 5, file: file, line: line)
        XCTAssertEqual(
            paints[..<lastGlass].filter { $0 == .content }.count, 0,
            "drawn under the glass, and blurred by it", file: file, line: line
        )
    }

    /// Back to front. Glass is known by its filter, the one thing Core
    /// Animation says of it; a system that names it otherwise skips the test
    /// rather than fail it.
    private static func paints(of layer: CALayer) -> [Paint] {
        var paints: [Paint] = []
        if layer.filters?.contains(where: { "\($0)".localizedCaseInsensitiveContains("glass") }) == true {
            paints.append(.glass)
        } else if layer.contents != nil {
            paints.append(.content)
        }
        let sublayers = (layer.sublayers ?? []).enumerated().sorted {
            ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
        }
        for (_, sublayer) in sublayers { paints += Self.paints(of: sublayer) }
        return paints
    }
}
