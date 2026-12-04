import XCTest
@testable import FujimmBar

/// "Backed up" is the CLI's own skip rule, read off a dry-run summary
/// (docs/menubar-app.md, decision 5). The panel's whole colour language —
/// green, yellow, orange — comes from this one initialiser, so the thresholds
/// are worth pinning down.
final class BackupStateTests: XCTestCase {

    private func summary(
        status: String = "ok",
        scanned: Int? = nil,
        skipped: Int? = nil,
        planned: Int? = nil,
        renamed: Int? = nil,
        plannedBytes: Int64? = nil,
        unreadable: [PathReason]? = nil
    ) -> RunSummary {
        var s = RunSummary(status: status)
        s.scanned = scanned
        s.skipped = skipped
        s.planned = planned
        s.renamed = renamed
        s.plannedBytes = plannedBytes
        s.unreadable = unreadable
        return s
    }

    func testNothingToImportIsAnEmptyCard() {
        let state = BackupState(report: summary(status: "nothing-to-import"))

        XCTAssertEqual(state, .empty)
        XCTAssertTrue(state.isFullyBackedUp)
        XCTAssertFalse(state.canImport)
    }

    func testNoScannedFilesIsAnEmptyCard() {
        XCTAssertEqual(BackupState(report: summary(scanned: 0)), .empty)
    }

    func testNothingLeftToCopyIsBackedUp() {
        let state = BackupState(report: summary(scanned: 245, skipped: 245, planned: 0, renamed: 0))

        XCTAssertEqual(state, .backedUp(files: 245))
        XCTAssertEqual(state.coverage, 1)
        XCTAssertTrue(state.isFullyBackedUp)
        XCTAssertFalse(state.canImport)
    }

    func testNothingSkippedIsNotBackedUpAtAll() {
        let state = BackupState(report: summary(
            scanned: 245, skipped: 0, planned: 245, plannedBytes: 20_700_000_000))

        XCTAssertEqual(state, .notBackedUp(files: 245, bytes: 20_700_000_000))
        XCTAssertEqual(state.coverage, 0)
        XCTAssertTrue(state.canImport)
    }

    func testSomeSkippedAndSomeLeftIsPartial() {
        let state = BackupState(report: summary(
            scanned: 245, skipped: 101, planned: 144, plannedBytes: 13_000_000_000))

        XCTAssertEqual(state, .partial(done: 101, total: 245, remainingBytes: 13_000_000_000))
        XCTAssertEqual(try XCTUnwrap(state.coverage), 101.0 / 245.0, accuracy: 0.0001)
        XCTAssertTrue(state.canImport)
        XCTAssertFalse(state.isFullyBackedUp)
    }

    /// A collision copy is work still to do: 1.1.0 landed same-name,
    /// different-bytes files beside the original rather than skipping them,
    /// so `renamed` counts towards what is left, not towards what is safe.
    func testRenamedFilesCountAsStillToCopy() {
        let state = BackupState(report: summary(scanned: 10, skipped: 9, planned: 0, renamed: 1))

        XCTAssertEqual(state, .partial(done: 9, total: 10, remainingBytes: 0))
    }

    /// Exit 3: the run finished but a folder could not be read. Every file the
    /// CLI did see is at the destination, yet the card is not provably safe,
    /// so the panel must not say "backed up" — photographs may still be there.
    func testUnreadableContentKeepsTheCardOffBackedUp() {
        let state = BackupState(report: summary(
            scanned: 10, skipped: 10, planned: 0, renamed: 0,
            unreadable: [PathReason(path: "/Volumes/Untitled/DCIM/101_FUJI", reason: "permission")]))

        XCTAssertNotEqual(state, .backedUp(files: 10))
        XCTAssertFalse(state.isFullyBackedUp)
        XCTAssertTrue(state.canImport)
    }

    func testImportingIsNeitherSafeNorStartable() {
        let state = BackupState.importing(.starting)

        XCTAssertTrue(state.isImporting)
        XCTAssertFalse(state.canImport)
        XCTAssertFalse(state.isFullyBackedUp)
        XCTAssertNil(state.coverage)
    }

    /// A failed or unchecked card still offers the button: trying again is the
    /// only way out, and the CLI is the one that decides whether it can.
    func testUncheckedAndFailedCardsCanStillBeImported() {
        XCTAssertTrue(BackupState.unknown.canImport)
        XCTAssertTrue(BackupState.failed("boom").canImport)
        XCTAssertFalse(BackupState.checking.canImport)
    }
}
