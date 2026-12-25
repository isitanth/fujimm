import XCTest
@testable import FujimmBar
@testable import GlassMenuKit

/// `--tune` (Tuning/MotionTuning.swift): the values it hands over, and the
/// volumes it keeps moving.
@MainActor
final class MotionTuningTests: XCTestCase {
    /// What is copied is what `PanelMotion` takes: the numbers of the sliders,
    /// not those of the slow motion they are watched in.
    func testSlowMotionStaysOutOfTheValuesToKeep() {
        let tuning = MotionTuning()
        XCTAssertEqual(tuning.motion, GlassMenuTheme.fujimm.motion, "starts from what the app uses")
        tuning.motion.travelDuration = 0.4
        tuning.motion.travelBounce = 0.3
        tuning.motion.fusion = 26
        tuning.isSlow = true
        XCTAssertEqual(tuning.theme.motion.travelDuration, 1.6, accuracy: 1e-9)
        XCTAssertEqual(tuning.summary, "travelDuration = 0.40, travelBounce = 0.30, fusion = 26")
        tuning.reset()
        XCTAssertEqual(tuning.motion, GlassMenuTheme.fujimm.motion)
    }

    /// Four trips bring the demo back to where it started, so it can go on for
    /// as long as someone is watching.
    func testTheDemoVolumesComeAndGo() async throws {
        let world = MockWorld()
        let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
        await store.refresh(.launch)
        func zones() -> [String: PanelZone] {
            Dictionary(uniqueKeysWithValues: store.panelDevices.map { ($0.name, $0.zone) })
        }
        let start = zones()
        XCTAssertEqual(start["Samsung T7"], .mounted)
        XCTAssertEqual(start["NO NAME"], .unmounted)

        let tuning = MotionTuning()
        for expected in [
            ["Samsung T7": PanelZone.unmounted, "NO NAME": .unmounted],
            ["Samsung T7": .unmounted, "NO NAME": .mounted],
            ["Samsung T7": .mounted, "NO NAME": .mounted],
            ["Samsung T7": .mounted, "NO NAME": .unmounted],
        ] {
            tuning.moveNext(in: store)
            for _ in 0..<400 where zones().filter({ expected[$0.key] != nil }) != expected || !store.pending.isEmpty {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertEqual(zones().filter { expected[$0.key] != nil }, expected)
        }
        XCTAssertEqual(zones(), start)
    }
}
