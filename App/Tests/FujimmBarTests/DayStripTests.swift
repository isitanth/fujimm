import XCTest
@testable import FujimmBar

/// The swipeable strip of shooting days: one tick per day, five per page, the
/// most recent page open. `DayBucket(entry:)` turns a phase 1 `byDay` entry
/// into that tick; `pagesFromEnd` decides what is on screen.
final class DayStripTests: XCTestCase {

    private func entry(
        day: String = "2026-08-04",
        photos: Int = 0,
        videos: Int = 0,
        other: Int? = 0,
        bytes: Int64 = 0,
        planned: Int? = nil,
        skipped: Int? = nil
    ) -> DayEntry {
        DayEntry(day: day, photos: photos, videos: videos, other: other,
                 bytes: bytes, planned: planned, skipped: skipped)
    }

    // MARK: - DayBucket(entry:)

    func testNothingPlannedMakesTheDayBackedUp() {
        let bucket = DayBucket(entry: entry(photos: 31, planned: 0, skipped: 31))

        XCTAssertEqual(bucket.state, .backedUp)
        XCTAssertEqual(bucket.photos, 31)
        XCTAssertEqual(bucket.id, "2026-08-04")
    }

    func testSomeCopiedAndSomeLeftMakesTheDayPartial() {
        let bucket = DayBucket(entry: entry(photos: 31, planned: 10, skipped: 21))

        XCTAssertEqual(bucket.state, .partial(left: 10))
    }

    /// Every file of the day still to copy: the day is missing, not partial.
    func testEverythingLeftMakesTheDayMissing() {
        let bucket = DayBucket(entry: entry(photos: 20, videos: 5, other: 0, planned: 25, skipped: 0))

        XCTAssertEqual(bucket.state, .missing)
    }

    /// `other` counts towards the day's total, so a day of unrecognised files
    /// copied alongside its photographs does not read as missing.
    func testOtherFilesCountTowardsTheDayTotal() {
        let bucket = DayBucket(entry: entry(photos: 2, videos: 0, other: 3, planned: 2, skipped: 3))

        XCTAssertEqual(bucket.state, .partial(left: 2))
    }

    /// Another camera's photographs under the same names, or this one's after
    /// its numbering started again. fujimm would copy them beside the ones that
    /// are there, and has them in neither figure of the day (ByDayTests).
    func testFilesThatOnlyClashByNameAreLeftToBackUp() {
        XCTAssertEqual(DayBucket(entry: entry(photos: 300, planned: 0, skipped: 0)).state, .missing)
        XCTAssertEqual(DayBucket(entry: entry(photos: 30, planned: 0, skipped: 10)).state, .partial(left: 20))
        XCTAssertEqual(DayBucket(entry: entry(photos: 30, planned: 5, skipped: 10)).state, .partial(left: 20))
        XCTAssertEqual(DayBucket(entry: entry(photos: 30, planned: 5, skipped: 0)).state, .missing)
    }

    /// A 1.1.1 binary lists day names with no per-day counts. The strip shows
    /// the day without claiming anything about it.
    func testMissingCountsLeaveTheDayUnknown() {
        let bucket = DayBucket(entry: entry(photos: 5, planned: nil, skipped: nil))

        XCTAssertEqual(bucket.state, .unknown)
        XCTAssertEqual(bucket.photos, 5)
    }

    func testBytesSurviveTheConversion() {
        let bucket = DayBucket(entry: entry(bytes: 2_680_000_000, planned: 0))

        XCTAssertEqual(bucket.bytes, 2_680_000_000)
    }

    // MARK: - pagesFromEnd

    func testNoDaysMakeNoPages() {
        XCTAssertTrue(pagesFromEnd([Int](), size: 5).isEmpty)
    }

    func testFewerDaysThanAPageMakeOnePage() {
        XCTAssertEqual(pagesFromEnd([1, 2, 3], size: 5), [[1, 2, 3]])
    }

    func testExactlyOnePageMakesOnePage() {
        XCTAssertEqual(pagesFromEnd([1, 2, 3, 4, 5], size: 5), [[1, 2, 3, 4, 5]])
    }

    /// The point of paging from the end: the *last* page is the full one, so
    /// the pager opens on five recent days rather than on one orphan.
    func testTheLastPageIsTheFullOne() {
        XCTAssertEqual(pagesFromEnd([1, 2, 3, 4, 5, 6], size: 5), [[1], [2, 3, 4, 5, 6]])
    }

    func testOnlyTheFirstPageIsEverShort() {
        let pages = pagesFromEnd(Array(1...11), size: 5)

        XCTAssertEqual(pages, [[1], [2, 3, 4, 5, 6], [7, 8, 9, 10, 11]])
        XCTAssertEqual(pages.dropFirst().map(\.count), [5, 5])
    }

    func testEveryDaySurvivesPaging() {
        let days = Array(1...23)

        XCTAssertEqual(pagesFromEnd(days, size: 5).flatMap { $0 }, days)
    }
}
