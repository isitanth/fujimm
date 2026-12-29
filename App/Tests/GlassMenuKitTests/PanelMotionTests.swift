import XCTest
@testable import GlassMenuKit

final class PanelMotionTests: XCTestCase {
    /// However far the glass is told to reach, two zones at rest are two
    /// surfaces: only a trip may join them.
    func testZonesNeverJoinAtRest() {
        var motion = PanelMotion()
        for fusion in [0, 7, 8, 26, 44] as [CGFloat] {
            motion.fusion = fusion
            XCTAssertLessThan(motion.glassSpacing(isTravelling: false, gap: 8), 8, "fusion \(fusion)")
            XCTAssertEqual(motion.glassSpacing(isTravelling: true, gap: 8), fusion)
        }
        motion.fusion = 26
        XCTAssertEqual(motion.glassSpacing(isTravelling: false, gap: 0), 0, "no gap, no room to stay under")
    }
}
