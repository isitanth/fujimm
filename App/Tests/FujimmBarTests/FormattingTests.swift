import XCTest
@testable import FujimmBar

/// `Fmt` writes every number in the panel. It formats in the user's locale,
/// so these assertions stay on what is locale-independent: which unit is
/// chosen, how many digits, and what happens to input it cannot parse.
final class FormattingTests: XCTestCase {

    /// Decimal units, like Finder — not the binary units the CLI prints.
    /// 1000 bytes is a kilobyte here, and the two outputs differ by a few
    /// percent on purpose (Fmt.bytes says why).
    func testBytesUseDecimalUnits() {
        XCTAssertEqual(Fmt.bytes(0), "0 bytes")
        XCTAssertEqual(Fmt.bytes(999), "999 bytes")
        XCTAssertEqual(Fmt.bytes(1_000), "1 KB")
        XCTAssertEqual(Fmt.bytes(1_000_000), "1 MB")
        XCTAssertEqual(Fmt.bytes(1_000_000_000), "1 GB")
        XCTAssertEqual(Fmt.bytes(1_000_000_000_000), "1 TB")
    }

    /// Nothing larger than terabytes: the last unit absorbs the rest rather
    /// than running off the end of the table.
    func testVeryLargeSizesStayInTerabytes() {
        XCTAssertTrue(Fmt.bytes(5_000_000_000_000).hasSuffix(" TB"))
    }

    /// One decimal below ten, none above, so the column stays narrow.
    func testOneDecimalBelowTenAndNoneAbove() {
        XCTAssertTrue(Fmt.bytes(3_100_000_000).hasSuffix(" GB"))
        XCTAssertTrue(Fmt.bytes(3_100_000_000).contains("3"))
        XCTAssertEqual(Fmt.bytes(64_000_000_000), "64 GB")
        XCTAssertEqual(Fmt.bytes(128_000_000_000), "128 GB")
    }

    func testRateIsASizePerSecond() {
        XCTAssertEqual(Fmt.rate(123_700_000), "124 MB/s")
        XCTAssertEqual(Fmt.rate(0), "0 bytes/s")
    }

    func testFilesAgreeWithTheirCount() {
        XCTAssertEqual(Fmt.files(0), "0 files")
        XCTAssertEqual(Fmt.files(1), "1 file")
        XCTAssertEqual(Fmt.files(245), "245 files")
    }

    func testDurationIsNotEmpty() {
        XCTAssertFalse(Fmt.duration(124).isEmpty)
        XCTAssertFalse(Fmt.duration(0).isEmpty)
    }

    /// A day the CLI wrote is reformatted for the strip's 60 pt column.
    func testAValidDayIsShortened() {
        let short = Fmt.shortDay("2026-08-05")

        XCTAssertNotEqual(short, "2026-08-05")
        XCTAssertFalse(short.isEmpty)
    }

    /// `--date-format 'yyyy/MM/dd'` changes the folder name, so the strip can
    /// be handed something it cannot parse. It shows it unchanged rather than
    /// showing nothing.
    func testAnUnparseableDayIsLeftAlone() {
        XCTAssertEqual(Fmt.shortDay("2026/08/05"), "2026/08/05")
        XCTAssertEqual(Fmt.shortDay("Iceland"), "Iceland")
        XCTAssertEqual(Fmt.shortDay(""), "")
    }
}
