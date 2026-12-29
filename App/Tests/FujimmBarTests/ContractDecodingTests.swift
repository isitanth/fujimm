import XCTest
@testable import FujimmBar

/// The boundary with the CLI's JSON contract (schemaVersion 1, documented in
/// docs/menubar-app.md). Phase 1 adds `byDay` and `--progress ndjson` to that
/// contract; these tests are what will say whether the app still reads what
/// the CLI writes, without needing a card or a subprocess.
final class ContractDecodingTests: XCTestCase {

    // MARK: - The three summary shapes

    /// `fujimm --list --json` with no card: exit 1, and this on stdout. The
    /// engine treats it as an answer, not a failure, so it has to decode.
    func testNoCardShapeDecodes() throws {
        let line = #"{"status":"no-card","cards":[],"imported":0}"#
        let summary = try JSONDecoder().decode(RunSummary.self, from: Data(line.utf8))

        XCTAssertEqual(summary.status, "no-card")
        XCTAssertNil(summary.scanned)
        XCTAssertNil(summary.byDay)
    }

    /// A card with no media. Every count is absent rather than zero, which is
    /// why the counts are optional on RunSummary.
    func testNothingToImportShapeDecodes() throws {
        let line = #"{"schemaVersion":1,"status":"nothing-to-import","dryRun":true,"destination":"/x"}"#
        let summary = try JSONDecoder().decode(RunSummary.self, from: Data(line.utf8))

        XCTAssertEqual(summary.status, "nothing-to-import")
        XCTAssertEqual(summary.schemaVersion, 1)
        XCTAssertEqual(summary.dryRun, true)
    }

    /// The same document from a card that holds only files fujimm does not
    /// copy. A binary without the two keys is the case above, and reads as an
    /// empty card.
    func testNothingToImportSaysWhatIsLeftOnTheCard() throws {
        let line = #"{"schemaVersion":1,"status":"nothing-to-import","imported":0,"failed":0,"unreadable":[],"unknownExtensions":{"CR3":2}}"#
        let summary = try JSONDecoder().decode(RunSummary.self, from: Data(line.utf8))

        XCTAssertEqual(BackupState(report: summary), .backedUpExcept(files: 0, leftovers: Leftovers(extensions: ["CR3": 2])))
    }

    /// A dry run over a partly imported card, with the phase 1 `byDay` field.
    func testDryRunSummaryWithByDayDecodes() throws {
        let line = """
        {"schemaVersion":1,"status":"ok","dryRun":true,"destination":"/dest",\
        "scanned":245,"skipped":101,"planned":144,"renamed":0,"failed":0,\
        "plannedBytes":13000000000,"days":["2026-08-04","2026-08-05"],\
        "byDay":[{"day":"2026-08-04","photos":31,"videos":0,"other":0,\
        "bytes":2680000000,"planned":10,"skipped":21}],\
        "failures":[],"unreadable":[],"unknownExtensions":{"CR3":2},"seconds":1.5}
        """
        let summary = try JSONDecoder().decode(RunSummary.self, from: Data(line.utf8))

        XCTAssertEqual(summary.scanned, 245)
        XCTAssertEqual(summary.skipped, 101)
        XCTAssertEqual(summary.planned, 144)
        XCTAssertEqual(summary.plannedBytes, 13_000_000_000)
        XCTAssertEqual(summary.days?.count, 2)
        XCTAssertEqual(summary.unknownExtensions?["CR3"], 2)

        let day = try XCTUnwrap(summary.byDay?.first)
        XCTAssertEqual(day.day, "2026-08-04")
        XCTAssertEqual(day.photos, 31)
        XCTAssertEqual(day.planned, 10)
        XCTAssertEqual(day.skipped, 21)
    }

    /// A 1.1.1 binary prints no `byDay`. The app must keep working against it:
    /// the panel then shows days without a per-day state.
    func testSummaryWithoutByDayStillDecodes() throws {
        let line = #"{"schemaVersion":1,"status":"ok","scanned":10,"skipped":10,"planned":0}"#
        let summary = try JSONDecoder().decode(RunSummary.self, from: Data(line.utf8))

        XCTAssertNil(summary.byDay)
        XCTAssertEqual(summary.scanned, 10)
    }

    // MARK: - CLIEngine.decode(line:)

    /// fujimm counts the files it passes over because the backup has them. The
    /// panel is about the ones to copy.
    func testProgressLineBecomesAProgressEvent() throws {
        let line = """
        {"event":"progress","index":161,"total":245,"skipped":101,\
        "file":"2026-08-05/Photos/DSCF6892.RAF","bytesDone":13070000000,\
        "bytesTotal":22250000000,"bytesSkipped":9650000000,"rate":123700000,"eta":74}
        """
        guard case .progress(let p)? = CLIEngine.decode(line: line) else {
            return XCTFail("expected a progress event")
        }

        XCTAssertEqual(p.index, 60)
        XCTAssertEqual(p.total, 144)
        XCTAssertEqual(p.file, "2026-08-05/Photos/DSCF6892.RAF")
        XCTAssertEqual(p.bytesDone, 3_420_000_000)
        XCTAssertEqual(p.bytesTotal, 12_600_000_000)
        XCTAssertEqual(p.bytesPerSecond, 123_700_000)
        XCTAssertEqual(p.eta, 74)
        XCTAssertEqual(p.fraction, 3_420_000_000 / 12_600_000_000, accuracy: 0.0001)
    }

    /// Before 1.3.0 a line did not say how much of it was only passed over.
    /// Better a bar that waits than one that calls it copied.
    func testAProgressLineThatDoesNotSayWhatItPassedOverIsLeftOut() {
        let line = #"{"event":"progress","index":161,"total":245,"file":"a.RAF","bytesDone":130,"bytesTotal":200}"#
        XCTAssertNil(CLIEngine.decode(line: line))
    }

    /// The contract calls `rate` and `eta` optional. Missing them must not
    /// drop the line: the file name and the counts are still worth showing.
    func testProgressLineWithoutRateOrEtaStillDecodes() throws {
        let line = """
        {"event":"progress","index":1,"total":2,"skipped":0,"file":"a.RAF",\
        "bytesDone":10,"bytesTotal":100,"bytesSkipped":0}
        """
        guard case .progress(let p)? = CLIEngine.decode(line: line) else {
            return XCTFail("expected a progress event")
        }

        XCTAssertEqual(p.bytesPerSecond, 0)
        XCTAssertNil(p.eta)
    }

    /// The summary is the last line of the run, with no `event` key.
    func testSummaryLineBecomesAFinishedEvent() throws {
        let line = #"{"schemaVersion":1,"status":"ok","scanned":3,"copied":3}"#
        guard case .finished(let summary)? = CLIEngine.decode(line: line) else {
            return XCTFail("expected a finished event")
        }

        XCTAssertEqual(summary.status, "ok")
        XCTAssertEqual(summary.copied, 3)
    }

    /// `"event":"summary"` is accepted too, so the CLI may label the last line
    /// without breaking the app.
    func testExplicitSummaryEventBecomesAFinishedEvent() throws {
        let line = #"{"event":"summary","schemaVersion":1,"status":"ok","scanned":1}"#
        guard case .finished? = CLIEngine.decode(line: line) else {
            return XCTFail("expected a finished event")
        }
    }

    /// Without --progress the CLI writes its human progress to the TTY only,
    /// but a non-JSON line must never crash or half-decode.
    func testNonJSONLinesAreIgnored() {
        XCTAssertNil(CLIEngine.decode(line: ""))
        XCTAssertNil(CLIEngine.decode(line: "27%  [60/245] DSCF6892.RAF  123.7 MB/s"))
        XCTAssertNil(CLIEngine.decode(line: "Card /Volumes/Untitled  Fujifilm"))
        XCTAssertNil(CLIEngine.decode(line: "{not json"))
    }

    /// An event the app does not know is not an error: a later CLI may add
    /// line kinds, and this one keeps working.
    func testUnknownEventIsIgnored() {
        XCTAssertNil(CLIEngine.decode(line: #"{"event":"verifying","file":"a.RAF"}"#))
    }

    /// A progress line missing a required field is dropped rather than
    /// yielded half-filled: a progress bar built on zeros is worse than none.
    func testIncompleteProgressLineIsIgnored() {
        XCTAssertNil(CLIEngine.decode(line: #"{"event":"progress","index":1}"#))
    }
}
