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

    /// Only the check that follows says 100.
    func testAnImportCarriesThePercentageOnFromWhereTheCardWas() {
        var item = card(summary(saved: 101, planned: 144))
        func at(_ copied: Int, of total: Int = 144) -> Int? {
            item.state = .importing(progress(copied: copied, of: total))
            return item.savedPercent
        }
        item.state = .importing(.starting)
        XCTAssertEqual(item.savedPercent, 41)
        XCTAssertEqual(at(0), 41)
        XCTAssertEqual(at(72), 70)
        XCTAssertEqual(at(144), 99)
        XCTAssertEqual(at(10, of: 10), 45, "one day, and the rest of the card waits")

        item.figures?.leftovers = Leftovers(extensions: ["CR3": 3])
        XCTAssertEqual(at(144), 98)
    }

    /// The last day saved first, then the card: the 101 files the backup has
    /// come last, and fujimm takes them for files to copy until it is there.
    func testTheLastCheckSaysHowMuchThereIsToCopy() {
        let figures = card(summary(saved: 101, planned: 144)).figures!
        func at(_ copied: Int, skipped: Int = 0) -> ImportProgress {
            progress(copied: copied, of: 245 - skipped).limited(to: figures)
        }
        XCTAssertEqual(at(0).statusLine, "1 of 144 · a.RAF · 90 MB/s")
        XCTAssertEqual(at(72).fraction, 0.5)
        XCTAssertEqual(at(72).eta, 72)
        XCTAssertEqual(at(144).statusLine, "144 of 144 · a.RAF · 90 MB/s")
        XCTAssertEqual(at(144).fraction, 1)
        XCTAssertEqual(at(144).eta, 0)
        XCTAssertEqual(at(144, skipped: 100), at(144), "nothing changes while it passes over them")

        // One day has less to copy than the card.
        let day = progress(copied: 4, of: 10)
        XCTAssertEqual(day.limited(to: figures), day)
        // The backup was emptied after the check: fujimm knows better.
        XCTAssertEqual(at(146), progress(copied: 146, of: 245))
    }

    /// Files to copy beside others of the same name are to copy, in bytes too.
    func testFilesThatOnlyClashByNameAreToCopy() {
        var report = summary(saved: 0, planned: 1)
        report.renamed = 5
        report.renamedBytes = 450_000_000
        XCTAssertEqual(BackupState(report: report), .notBackedUp(files: 6, bytes: 540_000_000))
    }

    /// As fujimm says it when `total` files are left to copy: 90 MB each, one a
    /// second.
    private func progress(copied: Int, of total: Int) -> ImportProgress {
        ImportProgress(
            index: min(copied + 1, total), total: total, file: "2026-08-05/Photos/a.RAF",
            bytesDone: Int64(copied) * 90_000_000, bytesTotal: Int64(total) * 90_000_000,
            bytesPerSecond: 90_000_000, eta: Double(total - copied)
        )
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
