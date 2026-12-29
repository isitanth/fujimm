import XCTest
@testable import FujimmBar

/// Which event produces which notification, how an import's end is read, and
/// when a card counts as inserted. None of it touches the notification
/// center: in a test runner, with no app bundle, UNUserNotificationCenter
/// would kill the process.
final class NotificationTests: XCTestCase {

    // MARK: Fixtures

    private let uuid = "6A3B1F7E-2C4D-4E5F-8A9B-0C1D2E3F4A5B"

    private func summary(
        status: String = "ok",
        copied: Int? = nil,
        renamed: Int? = nil,
        bytes: Int64? = nil,
        seconds: Double? = nil,
        failures: [PathReason]? = nil,
        unreadable: [PathReason]? = nil
    ) -> RunSummary {
        var s = RunSummary(status: status)
        s.copied = copied
        s.renamed = renamed
        s.bytes = bytes
        s.seconds = seconds
        s.failures = failures
        s.unreadable = unreadable
        return s
    }

    private func card(
        _ name: String = "Untitled",
        uuid: String?,
        state: BackupState = .notBackedUp(files: 8, bytes: 3_470_000_000),
        fujifilm: Bool = true
    ) -> CardItem {
        let info = CardInfo(
            path: "/Volumes/\(name)", name: name, fujifilm: fujifilm,
            dcim: "/Volumes/\(name)/DCIM", capacity: 64_000_000_000, free: 60_000_000_000
        )
        let device = RemovableDevice(
            identifier: "disk6s1", name: name, mountPoint: info.path,
            totalSize: 64_000_000_000, busProtocol: "Secure Digital", volumeUUID: uuid
        )
        return CardItem(info: info, device: device, state: state, days: [])
    }

    // MARK: ImportOutcome

    func testExitZeroIsFinished() {
        let s = summary(status: "ok", copied: 8)
        XCTAssertEqual(ImportOutcome(summary: s, error: nil, stopRequested: false), .finished(s))
    }

    func testExitThreeIsIncomplete() {
        let s = summary(status: "partial", failures: [PathReason(path: "/a", reason: "I/O error")])
        XCTAssertEqual(ImportOutcome(summary: s, error: nil, stopRequested: false), .incomplete(s))
    }

    /// Exit 0 with nothing to import, because the folder that holds the
    /// photographs cannot be opened: not one of them is in the backup.
    func testACardThatCannotBeReadIsNotAnImportThatFinished() {
        let s = summary(status: "nothing-to-import", unreadable: [
            PathReason(path: "/Volumes/Untitled/DCIM/100_FUJI", reason: "Permission denied"),
        ])
        XCTAssertEqual(ImportOutcome(summary: s, error: nil, stopRequested: false), .incomplete(s))
    }

    /// Exit 2 prints no summary: the reason is fujimm's stderr, carried by
    /// EngineError.cli.
    func testExitTwoIsFailedWithStderr() {
        let error = EngineError.cli(status: 2, message: "Not enough free space at the destination.")
        XCTAssertEqual(
            ImportOutcome(summary: nil, error: error, stopRequested: false),
            .failed("Not enough free space at the destination.")
        )
    }

    func testStopIsNeverAFailure() {
        let interrupted = summary(status: "interrupted")
        XCTAssertEqual(ImportOutcome(summary: interrupted, error: nil, stopRequested: true), .stopped)
        XCTAssertEqual(ImportOutcome(summary: nil, error: nil, stopRequested: true), .stopped)
        XCTAssertEqual(ImportOutcome(summary: nil, error: CancellationError(), stopRequested: true), .stopped)
    }

    /// Exit 130 that the panel did not ask for (a SIGINT or SIGTERM from
    /// outside): files are left on the card, so it is not silent.
    func testAnInterruptionWithoutStopIsSaid() throws {
        XCTAssertEqual(ImportOutcome(summary: summary(status: "interrupted"), error: nil, stopRequested: false), .interrupted)
        let notice = try XCTUnwrap(Notice(.importEnded(card: "Untitled", day: nil, outcome: .interrupted)))
        XCTAssertEqual(notice.title, "Import interrupted")
        XCTAssertTrue(notice.body.contains("Back up again"))
    }

    /// The summary wins over a Stop that came too late to interrupt anything.
    func testARunThatFinishedBeforeALateStopFinished() {
        let ok = summary(status: "ok", copied: 3)
        XCTAssertEqual(ImportOutcome(summary: ok, error: nil, stopRequested: true), .finished(ok))
        let partial = summary(status: "partial", failures: [PathReason(path: "/a", reason: "x")])
        XCTAssertEqual(ImportOutcome(summary: partial, error: nil, stopRequested: true), .incomplete(partial))
    }

    func testNoSummaryAndNoErrorIsAFailure() {
        guard case .failed = ImportOutcome(summary: nil, error: nil, stopRequested: false) else {
            return XCTFail("a run that ended without a summary is not a success")
        }
    }

    // MARK: Notice: insertion

    func testInsertionOfACardToBackUpOffersBackUp() throws {
        let notice = try XCTUnwrap(Notice(.cardInserted(
            name: "Untitled", volumeUUID: uuid, state: .notBackedUp(files: 8, bytes: 3_470_000_000)
        )))

        XCTAssertEqual(notice.title, "Fujifilm card inserted")
        XCTAssertTrue(notice.body.hasPrefix("Untitled · Not backed up · 8 files"))
        XCTAssertEqual(notice.backUpVolumeUUID, uuid)
        XCTAssertEqual(notice.id, "inserted-\(uuid)")
    }

    func testInsertionOfAPartlyBackedUpCardSaysWhatIsLeft() throws {
        let notice = try XCTUnwrap(Notice(.cardInserted(
            name: "Untitled", volumeUUID: uuid, state: .partial(done: 101, total: 245, remainingBytes: 13_000_000_000)
        )))

        XCTAssertTrue(notice.body.contains("Partly backed up"))
        XCTAssertTrue(notice.body.contains("101 of 245 files saved"))
        XCTAssertEqual(notice.backUpVolumeUUID, uuid)
    }

    /// The same rule as the panel's button: nothing to back up, no action.
    func testInsertionOfABackedUpOrEmptyCardOffersNothing() throws {
        for state: BackupState in [.backedUp(files: 8), .empty] {
            let notice = try XCTUnwrap(Notice(.cardInserted(name: "Untitled", volumeUUID: uuid, state: state)))
            XCTAssertNil(notice.backUpVolumeUUID, "\(state)")
        }
        let backedUp = try XCTUnwrap(Notice(.cardInserted(name: "Untitled", volumeUUID: uuid, state: .backedUp(files: 8))))
        XCTAssertTrue(backedUp.body.contains("Backed up"))
    }

    /// A dry run that failed: the panel still offers Back up, so does the
    /// notification, and it says why the check failed.
    func testInsertionOfACardThatCouldNotBeCheckedSaysWhy() throws {
        let notice = try XCTUnwrap(Notice(.cardInserted(
            name: "Untitled", volumeUUID: uuid, state: .failed("Operation not permitted\nmore")
        )))

        XCTAssertTrue(notice.body.hasSuffix("Could not be checked: Operation not permitted"))
        XCTAssertEqual(notice.backUpVolumeUUID, uuid)
    }

    // MARK: Notice: import

    func testFinishedImportGivesItsFigures() throws {
        let notice = try XCTUnwrap(Notice(.importEnded(
            card: "Untitled", day: nil,
            outcome: .finished(summary(copied: 7, renamed: 1, bytes: 3_470_000_000, seconds: 37.4))
        )))

        XCTAssertEqual(notice.title, "Import finished")
        XCTAssertTrue(notice.body.hasPrefix("Untitled · Copied 8 files · "), notice.body)
        XCTAssertNil(notice.backUpVolumeUUID)
    }

    func testFinishedImportWithNothingNew() throws {
        let notice = try XCTUnwrap(Notice(.importEnded(
            card: "Untitled", day: nil, outcome: .finished(summary(copied: 0, renamed: 0))
        )))
        XCTAssertEqual(notice.body, "Untitled · Nothing new to copy")
    }

    func testSingleDayImportNamesTheDay() throws {
        let notice = try XCTUnwrap(Notice(.importEnded(
            card: "Untitled", day: "2026-08-05", outcome: .finished(summary(copied: 3))
        )))
        XCTAssertTrue(notice.body.hasPrefix("Untitled, \(Fmt.shortDay("2026-08-05")) · "), notice.body)
    }

    /// Exit 3: the counts, and the first reason.
    func testIncompleteImportGivesTheCountAndTheFirstReason() throws {
        let s = summary(
            status: "partial",
            failures: [
                PathReason(path: "/Volumes/Untitled/DCIM/100_FUJI/DSCF0001.RAF", reason: "Input/output error"),
                PathReason(path: "/Volumes/Untitled/DCIM/100_FUJI/DSCF0002.RAF", reason: "Input/output error"),
            ],
            unreadable: [PathReason(path: "/Volumes/Untitled/DCIM/101_FUJI", reason: "Permission denied")]
        )
        let notice = try XCTUnwrap(Notice(.importEnded(card: "Untitled", day: nil, outcome: .incomplete(s))))

        XCTAssertEqual(notice.title, "Import incomplete")
        XCTAssertEqual(
            notice.body,
            "Untitled · 2 files could not be copied, 1 folder could not be read. First: DSCF0001.RAF, Input/output error"
        )
    }

    func testIncompleteImportWithOnlyUnreadableFolders() throws {
        let s = summary(status: "partial", unreadable: [
            PathReason(path: "/Volumes/Untitled/DCIM/101_FUJI", reason: "Permission denied"),
            PathReason(path: "/Volumes/Untitled/DCIM/102_FUJI", reason: "Permission denied"),
        ])
        let notice = try XCTUnwrap(Notice(.importEnded(card: "Untitled", day: nil, outcome: .incomplete(s))))

        XCTAssertEqual(notice.body, "Untitled · 2 folders could not be read. First: 101_FUJI, Permission denied")
    }

    /// fujimm's own exit-2 stderr (main.swift, free space check): the
    /// "error:" prefix goes, the indented figures under it stay.
    func testFailedImportGivesTheReasonAndItsDetail() throws {
        let notice = try XCTUnwrap(Notice(.importEnded(
            card: "Untitled", day: nil,
            outcome: .failed("error: not enough space at /Users/me/Fujifilm.\n  need 22 GiB, free 12 GiB\n")
        )))

        XCTAssertEqual(notice.title, "Import failed")
        XCTAssertEqual(notice.body, "Untitled · Not enough space at /Users/me/Fujifilm. Need 22 GiB, free 12 GiB")
    }

    /// A line that is not indented is another message, not a detail.
    func testOnlyAnIndentedLineIsKeptAsDetail() {
        XCTAssertEqual(Notice.reason("\nfirst reason\nsecond message\n"), "First reason")
        XCTAssertEqual(Notice.reason("error: destination is inside the card"), "Destination is inside the card")
        XCTAssertEqual(Notice.reason(""), "")
    }

    func testABackedUpOneFileCardIsSingular() throws {
        let notice = try XCTUnwrap(Notice(.cardInserted(name: "Untitled", volumeUUID: uuid, state: .backedUp(files: 1))))
        XCTAssertEqual(notice.body, "Untitled · Backed up · the file is in the backup folder")
        XCTAssertEqual(card(uuid: uuid, state: .backedUp(files: 1)).caption(.folder), "The file is in the backup folder")
        XCTAssertEqual(card(uuid: uuid, state: .backedUp(files: 2)).caption(.folder), "All 2 files are in the backup folder")
    }

    func testAnEmptyCardSaysSo() throws {
        let notice = try XCTUnwrap(Notice(.cardInserted(name: "Untitled", volumeUUID: uuid, state: .empty)))
        XCTAssertEqual(notice.body, "Untitled · No photos or videos on this card")
    }

    func testAStoppedImportSendsNothing() {
        XCTAssertNil(Notice(.importEnded(card: "Untitled", day: nil, outcome: .stopped)))
    }

    /// One notification per import in Notification Center, the last one.
    func testImportNoticesReplaceEachOther() throws {
        let a = try XCTUnwrap(Notice(.importEnded(card: "A", day: nil, outcome: .finished(summary(copied: 1)))))
        let b = try XCTUnwrap(Notice(.importEnded(card: "B", day: nil, outcome: .failed("x"))))
        XCTAssertEqual(a.id, b.id)
    }

    // MARK: InsertionTracker

    /// At login or after an install, the card already in the reader is not
    /// an insertion.
    func testTheFirstRefreshSeedsAndAnnouncesNothing() {
        var tracker = InsertionTracker()
        let inserted = tracker.update(cards: [card(uuid: uuid)], attached: [uuid])

        XCTAssertTrue(inserted.isEmpty)
        XCTAssertTrue(tracker.isSeeded)
        XCTAssertTrue(tracker.known.contains(uuid))
    }

    func testACardThatAppearsLaterIsAnnouncedOnce() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])

        let first = tracker.update(cards: [card(uuid: uuid)], attached: [uuid])
        let second = tracker.update(cards: [card(uuid: uuid)], attached: [uuid])

        XCTAssertEqual(first.map(\.info.name), ["Untitled"])
        XCTAssertTrue(second.isEmpty, "once per insertion")
    }

    /// Announced only once the dry run has given a state.
    func testACardStillBeingCheckedWaits() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])

        XCTAssertTrue(tracker.update(cards: [card(uuid: uuid, state: .checking)], attached: [uuid]).isEmpty)
        XCTAssertEqual(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).count, 1)
    }

    /// Unmounting and mounting again is not an insertion: the disk never
    /// left, so DiskArbitration still reports its UUID.
    func testUnmountAndMountAgainIsNotAnInsertion() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])
        XCTAssertEqual(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).count, 1)

        // Unmounted: no longer a card on the panel, still attached.
        XCTAssertTrue(tracker.update(cards: [], attached: [uuid]).isEmpty)
        // Mounted again.
        XCTAssertTrue(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).isEmpty)
    }

    /// Taken out and put back: forgotten when the disk went away, so it is
    /// an insertion again.
    func testRemovedAndReinsertedIsAnnouncedAgain() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [card(uuid: uuid)], attached: [uuid])

        XCTAssertTrue(tracker.update(cards: [], attached: []).isEmpty)
        XCTAssertFalse(tracker.known.contains(uuid))
        XCTAssertEqual(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).count, 1)
    }

    /// A card unmounted at launch and mounted later never left the reader.
    func testACardAttachedButUnmountedAtLaunchIsNotAnInsertionWhenMounted() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [uuid])

        XCTAssertTrue(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).isEmpty)
    }

    /// Pulled out during the refresh that would have announced it: its
    /// UUID is no longer attached, so it is not announced as inserted.
    func testACardGoneBeforeTheEndOfTheRefreshIsNotAnnounced() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])

        XCTAssertTrue(tracker.update(cards: [card(uuid: uuid, state: .failed("gone"))], attached: []).isEmpty)
    }

    /// Out and back in between two refreshes: DiskArbitration's
    /// disappearance alone makes the next appearance an insertion.
    func testForgetMakesTheNextAppearanceAnInsertion() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [card(uuid: uuid)], attached: [uuid])

        tracker.forget(uuid)
        XCTAssertEqual(tracker.update(cards: [card(uuid: uuid)], attached: [uuid]).count, 1)
    }

    func testOnlyASettledStateIsAnnounced() {
        for state: BackupState in [.checking, .unknown, .importing(.starting)] {
            XCTAssertFalse(InsertionTracker.isSettled(state), "\(state)")
        }
        for state: BackupState in [.empty, .backedUp(files: 1), .notBackedUp(files: 1, bytes: 1),
                                   .partial(done: 1, total: 2, remainingBytes: 1), .failed("x")] {
            XCTAssertTrue(InsertionTracker.isSettled(state), "\(state)")
        }
    }

    func testOnlyFujifilmCardsWithAVolumeUUIDCount() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])

        let other = card("NIKON", uuid: "11111111-2222-3333-4444-555555555555", fujifilm: false)
        let noUUID = card("NO NAME", uuid: nil)
        XCTAssertTrue(tracker.update(cards: [other, noUUID], attached: ["11111111-2222-3333-4444-555555555555"]).isEmpty)
    }

    func testTwoCardsInsertedTogetherAreBothAnnounced() {
        var tracker = InsertionTracker()
        _ = tracker.update(cards: [], attached: [])
        let other = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"

        let inserted = tracker.update(
            cards: [card("A", uuid: uuid), card("B", uuid: other)],
            attached: [uuid, other]
        )
        XCTAssertEqual(Set(inserted.map(\.info.name)), ["A", "B"])
    }

    // MARK: Where a notifier may exist

    func testOnlyAnAppBundleWithAnIdentifierMayNotify() {
        XCTAssertTrue(Notifiers.canNotify(
            bundleURL: URL(fileURLWithPath: "/Applications/FujimmBar.app"), bundleIdentifier: "com.isitanth.FujimmBar"
        ))
        // swift run, --probe, and the xctest runner.
        XCTAssertFalse(Notifiers.canNotify(
            bundleURL: URL(fileURLWithPath: "/Users/me/Fujimm/App/.build/debug"), bundleIdentifier: nil
        ))
        XCTAssertFalse(Notifiers.canNotify(
            bundleURL: URL(fileURLWithPath: "/Users/me/Fujimm/App/build/FujimmBar.app"), bundleIdentifier: nil
        ))
        XCTAssertFalse(Notifiers.canNotify(
            bundleURL: URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer/usr/bin"),
            bundleIdentifier: "com.apple.dt.xctest.tool"
        ))
    }
}
