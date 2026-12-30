import AppKit
import SwiftUI
import XCTest
@testable import GlassMenuKit

/// The panel hangs from the menu bar: whatever its content does, its top edge
/// stays where it is. Checked on `PanelRoot`, which is all that the panel's
/// window holds.
@MainActor
final class PanelHangingTests: XCTestCase {
    private let room = PanelRoom.standard

    /// For the instant between the content growing and the window following. A
    /// hosting view centres what is larger than itself, and the whole panel
    /// used to jump down by half of what it gained, then glide back.
    func testContentTallerThanTheWindowRunsPastTheBottom() {
        XCTAssertEqual(top(ofContent: 300, inWindow: 100), room.top)
    }

    func testContentShorterThanTheWindowStaysAtTheTop() {
        XCTAssertEqual(top(ofContent: 100, inWindow: 300), room.top)
    }

    /// Offered nothing, it says what the content needs: how the panel knows
    /// its size before it opens.
    func testItIsMeasuredByOfferingItNothing() {
        let controller = NSHostingController(rootView: root(Color.clear.frame(width: 80, height: 300)))
        XCTAssertEqual(
            controller.sizeThatFits(in: .zero),
            CGSize(width: 80 + 2 * room.sides, height: 300 + room.top + room.bottom)
        )
    }

    private func root(_ content: some View) -> PanelRoot {
        PanelRoot(presence: PanelPresence(), content: AnyView(content)) { _ in }
    }

    /// Where the content's top edge is, from the top of the window.
    private func top(ofContent content: CGFloat, inWindow height: CGFloat) -> CGFloat? {
        _ = NSApplication.shared
        var top: CGFloat?
        let host = NSHostingView(rootView: root(
            Color.clear
                .frame(width: 80, height: content)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top = $0 }
        ))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 80 + 2 * room.sides, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        return top
    }
}
