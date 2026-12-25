import XCTest
@testable import FujimmBar

/// A card can have everything fujimm copies in the backup and still hold the
/// only copy of something: files of a type fujimm does not copy, folders it
/// could not read. That card must never read as safe to format, whichever
/// part of the app is speaking.
final class LeftoversTests: XCTestCase {

    private func summary(
        saved: Int = 0, planned: Int = 0, failed: Int = 0,
        unknown: [String: Int] = [:], unreadable: Int = 0, status: String = "ok"
    ) -> RunSummary {
        var s = RunSummary(status: status)
        s.scanned = saved + planned + failed
        s.skipped = saved
        s.planned = planned
        s.renamed = 0
        s.failed = failed
        s.plannedBytes = Int64(planned) * 90_000_000
        s.unknownExtensions = unknown
        s.unreadable = (0..<unreadable).map { PathReason(path: "/Volumes/Untitled/DCIM/\($0)", reason: "permission") }
        return s
    }

    private func card(_ report: RunSummary) -> CardItem {
        let info = CardInfo(
            path: "/Volumes/Untitled", name: "Untitled", fujifilm: true,
            dcim: "/Volumes/Untitled/DCIM", capacity: 128_000_000_000, free: 106_000_000_000
        )
        return CardItem(
            info: info, device: nil, state: BackupState(report: report), days: [], figures: CardFigures(report: report)
        )
    }

    // MARK: The state

    func testFilesFujimmDoesNotCopyKeepACardFromBeingBackedUp() {
        let state = BackupState(report: summary(saved: 245, unknown: ["CR3": 3]))

        XCTAssertEqual(state, .backedUpExcept(files: 245, leftovers: Leftovers(extensions: ["CR3": 3])))
        XCTAssertFalse(state.isFullyBackedUp)
        XCTAssertFalse(state.canImport, "there is nothing fujimm could import")
    }

    /// The `nothing-to-import` document of a card that holds only such files.
    func testACardWithNothingButSuchFilesIsNotEmpty() {
        var report = RunSummary(status: "nothing-to-import")
        XCTAssertEqual(BackupState(report: report), .empty)

        report.unknownExtensions = ["CR3": 12]
        XCTAssertFalse(BackupState(report: report).isFullyBackedUp)

        report.unknownExtensions = [:]
        report.unreadable = [PathReason(path: "/Volumes/Untitled/DCIM/100_FUJI", reason: "permission")]
        XCTAssertFalse(BackupState(report: report).isFullyBackedUp)
        XCTAssertTrue(BackupState(report: report).canImport, "reading it again may work")
    }

    /// A dry run counts a file it would refuse to write as failed, not as
    /// planned: it is on the card and not in the backup all the same.
    func testAFileTheDryRunCouldNotPlanIsStillToCopy() {
        XCTAssertEqual(
            BackupState(report: summary(saved: 9, failed: 1)),
            .partial(done: 9, total: 10, remainingBytes: 0)
        )
    }

    // MARK: The percentage

    func testThePercentageCountsEveryFileOnTheCard() {
        XCTAssertEqual(card(summary(saved: 101, planned: 144)).savedPercent, 41)
        XCTAssertEqual(card(summary(saved: 245, unknown: ["CR3": 3])).savedPercent, 98)
        XCTAssertEqual(card(summary(saved: 0, planned: 8)).savedPercent, 0)
        XCTAssertEqual(card(summary(saved: 245)).savedPercent, 100)
        XCTAssertNil(card(summary()).savedPercent, "an empty card has no share of anything")
    }

    /// 9 999 files out of 10 000 round to 100. They are not all there.
    func testAHundredMeansNothingIsLeft() {
        XCTAssertEqual(card(summary(saved: 9_999, planned: 1)).savedPercent, 99)
        XCTAssertEqual(card(summary(saved: 9_999, unknown: ["XMP": 1])).savedPercent, 99)
        XCTAssertEqual(card(summary(saved: 245, unreadable: 1)).savedPercent, 99)
    }

    func testAnImportCarriesThePercentageOnFromWhereTheCardWas() {
        var item = card(summary(saved: 101, planned: 144))
        func at(_ done: Int64) -> Int? {
            item.state = .importing(ImportProgress(
                index: 1, total: 144, file: "a.RAF", bytesDone: done, bytesTotal: 100, bytesPerSecond: 0, eta: nil
            ))
            return item.savedPercent
        }
        item.state = .importing(.starting)
        XCTAssertEqual(item.savedPercent, 41)
        XCTAssertEqual(at(0), 41)
        XCTAssertEqual(at(50), 70)
        XCTAssertEqual(at(100), 100)

        item.figures?.leftovers = Leftovers(extensions: ["CR3": 3])
        XCTAssertEqual(at(100), 98)
    }

    // MARK: The words

    func testTheExplanationNamesTheTypes() {
        func text(_ extensions: [String: Int]) -> String { Leftovers(extensions: extensions).explanation }

        XCTAssertEqual(text(["CR3": 3]), "fujimm does not copy these .CR3 files")
        XCTAssertEqual(text(["XMP": 3, "CR3": 9]), "fujimm does not copy these .CR3 and .XMP files")
        XCTAssertEqual(text(["B": 1, "A": 1, "C": 5]), "fujimm does not copy these .C, .A and other files")
        XCTAssertEqual(text(["(none)": 2]), "fujimm does not copy these files without an extension")
        XCTAssertEqual(text(["XMP": 1, "(none)": 2]), "fujimm does not copy these .XMP and other files")
        XCTAssertEqual(text([:]), "")
    }

    func testFoldersThatCannotBeReadComeFirst() {
        XCTAssertEqual(Leftovers(unreadableFolders: 1).explanation, "1 folder could not be read")
        XCTAssertEqual(
            Leftovers(extensions: ["CR3": 1], unreadableFolders: 2).explanation,
            "2 folders could not be read, fujimm does not copy these .CR3 files"
        )
    }

    func testTheTileSaysHowManyAreLeftOutAndWhy() {
        let item = card(summary(saved: 245, unknown: ["CR3": 3]))

        XCTAssertEqual(item.remainder, "3 files left out")
        XCTAssertNil(item.caption(.volume("Samsung T7")), "the warning says it")
        XCTAssertEqual(item.warning, "fujimm does not copy these .CR3 files")
    }

    func testTheWarningIsThereBeforeTheImportToo() {
        let item = card(summary(saved: 101, planned: 144, unknown: ["CR3": 3]))

        XCTAssertEqual(item.caption(.volume("Samsung T7")), "144 files to copy to Samsung T7")
        XCTAssertEqual(item.warning, "fujimm does not copy these .CR3 files")
    }

    // MARK: Notifications and the menu bar

    func testAFinishedImportSaysWhatItLeftOut() throws {
        var report = RunSummary(status: "ok")
        report.copied = 144
        report.unknownExtensions = ["CR3": 3]
        let notice = try XCTUnwrap(Notice(.importEnded(card: "Untitled", day: nil, outcome: .finished(report))))

        XCTAssertEqual(notice.body, "Untitled · Copied 144 files · 3 files left out")
    }

    func testAnInsertedCardWithLeftoversSaysSoAndOffersNothing() throws {
        let state = BackupState(report: summary(saved: 245, unknown: ["CR3": 3]))
        let notice = try XCTUnwrap(Notice(.cardInserted(name: "Untitled", volumeUUID: "u", state: state)))

        XCTAssertEqual(notice.body, "Untitled · Backed up, with files left out · fujimm does not copy these .CR3 files")
        XCTAssertNil(notice.backUpVolumeUUID)
        XCTAssertTrue(InsertionTracker.isSettled(state))
    }

    /// The tick in the menu bar is what tells the user the card can go back
    /// in the camera.
    func testTheMenuBarNeverShowsTheTickForSuchACard() {
        let item = card(summary(saved: 245, unknown: ["CR3": 3]))
        let glyph = GlyphSummary(cards: [item], devices: [], outcomes: GlyphOutcomes())

        XCTAssertEqual(glyph.state, .incomplete)
        XCTAssertEqual(glyph.accessibilityDescription, "fujimm, card backed up, except files fujimm does not copy")

        var report = RunSummary(status: "ok")
        report.unknownExtensions = ["CR3": 3]
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.finished(report), card: "a")
        XCTAssertEqual(outcomes.state(for: "a"), .incomplete)

        outcomes.importEnded(.finished(RunSummary(status: "ok")), card: "a")
        XCTAssertEqual(outcomes.state(for: "a"), .copied)
    }
}
