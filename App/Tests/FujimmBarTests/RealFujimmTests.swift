import XCTest
@testable import FujimmBar

/// The app against the real command, on folders made up for it. In the other
/// tests, as in the demo data, what fujimm says is written by hand: they once
/// agreed with each other and not with it, and a copy read "100 % saved" half
/// way through.
///
/// Needs FUJIMM_PATH, which scripts/fresh.sh and CI set to the fujimm they have
/// just built:
///
///     FUJIMM_PATH="$PWD/../.build/debug/fujimm" swift test
final class RealFujimmTests: XCTestCase {
    private var root: URL!
    private var engine: CLIEngine!

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["FUJIMM_PATH"] else {
            throw XCTSkip("set FUJIMM_PATH to a fujimm to check the app against it")
        }
        engine = CLIEngine(executable: URL(fileURLWithPath: path))
        root = FileManager.default.temporaryDirectory.appendingPathComponent("fujimm-real-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    // MARK: Harness

    private var backup: URL { root.appendingPathComponent("Backup") }

    /// A card with the same number of photographs on each day, all of one size:
    /// a share of its bytes is a share of its files.
    /// - Parameter seed: two cards with different ones hold different
    ///   photographs under the same names.
    private func card(_ name: String, days: [String], photosPerDay: Int, seed: UInt8 = 0) throws -> CardInfo {
        let volume = root.appendingPathComponent(name)
        let folder = volume.appendingPathComponent("DCIM/100_FUJI")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (d, day) in days.enumerated() {
            let taken = try XCTUnwrap(ISO8601DateFormatter().date(from: day + "T12:00:00Z"))
            for n in 0..<photosPerDay {
                let photo = folder.appendingPathComponent("DSCF\(1000 + d * photosPerDay + n).JPG")
                try Data(repeating: seed &+ UInt8(d * photosPerDay + n), count: 200_000).write(to: photo)
                try FileManager.default.setAttributes([.modificationDate: taken], ofItemAtPath: photo.path)
            }
        }
        return CardInfo(
            path: volume.path, name: name, fujifilm: true, dcim: volume.appendingPathComponent("DCIM").path,
            capacity: 64_000_000_000, free: 60_000_000_000
        )
    }

    private func item(_ info: CardInfo) async throws -> CardItem {
        let report = try await engine.report(for: info, destination: backup, deep: false)
        return CardItem(
            info: info, device: nil, state: BackupState(report: report),
            days: await BarStore.days(from: report), figures: CardFigures(report: report)
        )
    }

    /// Copies the card, or one day of it, and holds each line of progress
    /// against the number of files that are in the backup by then.
    private func assertThePercentageIsRight(
        copying info: CardInfo, day: String? = nil, line: UInt = #line
    ) async throws {
        var card = try await item(info)
        let figures = try XCTUnwrap(card.figures, line: line)
        var lines = 0
        for try await event in engine.importCard(info, destination: backup, options: ImportOptions(day: day)).events {
            guard case .progress(let progress) = event else { continue }
            card.state = .importing(progress.limited(to: figures))
            // The file the line is about can be under way.
            let copied = progress.index - 1
            let least = min(99, (figures.saved + copied) * 100 / figures.files)
            let most = min(99, (figures.saved + copied + 1) * 100 / figures.files)
            let percent = try XCTUnwrap(card.savedPercent, line: line)
            XCTAssertTrue((least...most).contains(percent), "\(percent) %, not \(least) to \(most): \(progress)", line: line)
            lines += 1
        }
        XCTAssertGreaterThan(lines, 0, line: line)
    }

    // MARK: Tests

    /// A day first, then the rest: the second copy passes over the first one's
    /// files, before it copies any or once it has copied all.
    func testThePercentageDuringACopyIsWhatIsInTheBackup() async throws {
        let days = ["2026-08-04", "2026-08-05"]
        for first in days {
            let info = try card("Before " + first, days: days, photosPerDay: 5, seed: first == days[0] ? 0 : 100)
            try await assertThePercentageIsRight(copying: info, day: first)
            let half = try await item(info)
            XCTAssertEqual(half.savedPercent, 50)
            XCTAssertEqual(half.days.map(\.state), days.map { $0 == first ? .backedUp : .missing })

            try await assertThePercentageIsRight(copying: info)
            let all = try await item(info)
            XCTAssertEqual(all.savedPercent, 100)
            XCTAssertEqual(all.days.map(\.state), [.backedUp, .backedUp])
        }
    }

    /// Two cameras, or one whose numbering started again.
    func testOtherPhotographsUnderTheSameNamesAreNotBackedUp() async throws {
        let first = try card("First", days: ["2026-08-04"], photosPerDay: 4)
        let second = try card("Second", days: ["2026-08-04"], photosPerDay: 4, seed: 100)
        try await assertThePercentageIsRight(copying: first)

        let other = try await item(second)
        XCTAssertEqual(other.savedPercent, 0)
        XCTAssertEqual(other.days.map(\.state), [.missing])
        try await assertThePercentageIsRight(copying: second)
        let saved = try await item(second)
        XCTAssertEqual(saved.savedPercent, 100)
    }

    /// fujimm answers that there is nothing to import, and exits 0.
    func testACardThatCannotBeReadIsNotCalledFinished() async throws {
        let info = try card("Untitled", days: ["2026-08-04"], photosPerDay: 2)
        let folder = info.dcim + "/100_FUJI"
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        var last: RunSummary?
        for try await event in engine.importCard(info, destination: backup, options: ImportOptions()).events {
            if case .finished(let summary) = event { last = summary }
        }
        let summary = try XCTUnwrap(last)
        XCTAssertEqual(ImportOutcome(summary: summary, error: nil, stopRequested: false), .incomplete(summary))
        let state = try await item(info).state
        XCTAssertFalse(state.isFullyBackedUp)
    }
}
