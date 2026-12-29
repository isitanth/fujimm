import XCTest

/// `--progress ndjson` (1.2.0): stdout becomes one JSON object per line, the
/// summary still last.
///
/// The flag exists for a program driving fujimm — the menu bar app — which
/// could see nothing at all until the summary appeared, because the human
/// progress goes to the tty and `--json` suppresses it. Everything here is
/// contract: the app's own half of it is pinned in
/// App/Tests/FujimmBarTests/ContractDecodingTests.swift.
final class ProgressTests: XCTestCase {

    // MARK: - Reading the stream

    private struct Line {
        var index: Int
        var total: Int
        var file: String
        var bytesDone: Int64
        var bytesTotal: Int64
        var skipped: Int
        var bytesSkipped: Int64
        var rate: Double?
        var eta: Double?
    }

    private func lines(of run: RunResult) throws -> [String] {
        run.stdout.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    /// Parse every progress line, failing on any that does not carry the whole
    /// contracted shape — a half-filled line is worse than none, so the app
    /// drops it, and a dropped line is a frozen progress bar.
    private func progress(of run: RunResult) throws -> [Line] {
        try lines(of: run).compactMap { text -> Line? in
            let data = try XCTUnwrap(text.data(using: .utf8))
            let object = try XCTUnwrap(
                try JSONSerialization.jsonObject(with: data) as? [String: Any],
                "not a JSON object: \(text)"
            )
            guard object["event"] as? String == "progress" else { return nil }
            return Line(
                index: try XCTUnwrap(object["index"] as? Int, "no index: \(text)"),
                total: try XCTUnwrap(object["total"] as? Int, "no total: \(text)"),
                file: try XCTUnwrap(object["file"] as? String, "no file: \(text)"),
                bytesDone: try XCTUnwrap((object["bytesDone"] as? NSNumber)?.int64Value),
                bytesTotal: try XCTUnwrap((object["bytesTotal"] as? NSNumber)?.int64Value),
                skipped: try XCTUnwrap(object["skipped"] as? Int, "no skipped: \(text)"),
                bytesSkipped: try XCTUnwrap((object["bytesSkipped"] as? NSNumber)?.int64Value),
                rate: (object["rate"] as? NSNumber)?.doubleValue,
                eta: (object["eta"] as? NSNumber)?.doubleValue
            )
        }
    }

    /// A card whose files are big enough that copying them takes measurable
    /// time — the default fixture's few kilobytes are done before anything can
    /// be observed about them.
    private func weightyCard(_ sandbox: Sandbox,
                             files: Int,
                             megabytes: Int) throws -> Sandbox.CardDir {
        let card = try sandbox.card("card")
        for n in 0..<files {
            try writeFixture(card.images.appendingPathComponent(String(format: "DSCF%04d.RAF", n)),
                             bytes: megabytes * 1024 * 1024,
                             day: n < files / 2 ? FixtureCard.dayA : FixtureCard.dayB)
        }
        return card
    }

    // MARK: - The shape of the stream

    func testEveryLineParsesAndTheSummaryIsLast() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json", "--progress", "ndjson"]))
        XCTAssertEqual(run.exitCode, 0)

        let all = try lines(of: run)
        XCTAssertGreaterThan(all.count, 1, "no progress lines at all")

        // Every line, progress or summary, is a JSON object on its own line.
        for text in all {
            let data = try XCTUnwrap(text.data(using: .utf8))
            XCTAssertNotNil(try JSONSerialization.jsonObject(with: data) as? [String: Any],
                            "not a JSON object: \(text)")
        }

        // The last one is the summary, and only it.
        let last = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: try XCTUnwrap(all.last?.data(using: .utf8))) as? [String: Any])
        XCTAssertNil(last["event"])
        XCTAssertEqual(last["schemaVersion"] as? Int, 1)
        XCTAssertEqual(last["status"] as? String, "ok")
        XCTAssertEqual(last["copied"] as? Int, FixtureCard.expectedMediaCount)

        let events = try progress(of: run)
        XCTAssertEqual(events.count, all.count - 1, "every line but the last is a progress line")
    }

    func testIndexesIncreaseAndReachTheTotal() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json", "--progress", "ndjson"]))
        let events = try progress(of: run)

        XCTAssertEqual(events.first?.index, 1)
        XCTAssertEqual(events.last?.index, FixtureCard.expectedMediaCount)

        for (previous, next) in zip(events, events.dropFirst()) {
            // Non-decreasing, not strictly increasing: the lines emitted while
            // one large file copies repeat its index with more bytes done.
            XCTAssertGreaterThanOrEqual(next.index, previous.index)
            XCTAssertGreaterThanOrEqual(next.bytesDone, previous.bytesDone)
        }
        for event in events {
            XCTAssertEqual(event.total, FixtureCard.expectedMediaCount)
            XCTAssertLessThanOrEqual(event.index, event.total)
            XCTAssertLessThanOrEqual(event.bytesDone, event.bytesTotal)
            XCTAssertFalse(event.file.isEmpty)
        }
    }

    /// `file` is the destination relative to --dest, which is what the panel
    /// shows, and the same string the day folders are built from.
    func testFileNamesTheDestinationRelativeToTheRoot() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json", "--progress", "ndjson"]))

        let names = try progress(of: run).map(\.file)
        XCTAssertTrue(names.contains("\(FixtureCard.dayA)/Photos/DSCF0001.JPG"), "got \(names)")
        XCTAssertTrue(names.contains("\(FixtureCard.dayB)/Videos/DSCF0003.MOV"), "got \(names)")
        for name in names {
            XCTAssertFalse(name.hasPrefix("/"), "\(name) must be relative")
        }
    }

    func testBytesTotalIsEveryScannedByte() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json", "--progress", "ndjson"]))

        let planned = (try XCTUnwrap(run.json)["plannedBytes"] as? NSNumber)?.int64Value
        for event in try progress(of: run) {
            XCTAssertEqual(event.bytesTotal, planned)
        }
    }

    /// Files that are there already move `index` and `bytesDone` like the
    /// others. A caller that shows how much is copied, or how fast, has to be
    /// able to take them out: 1.3.0 is the first to say (additive).
    func testFilesThatWereThereAreToldApartFromTheOnesCopied() throws {
        let sandbox = try Sandbox()
        let card = try weightyCard(sandbox, files: 6, megabytes: 4)
        let dest = try sandbox.directory("dest")
        let arguments = sandbox.arguments(source: card.root, dest: dest, ["--json", "--progress", "ndjson"])
        let file: Int64 = 4 * 1024 * 1024

        // One of the two days, into an empty folder: nothing to pass over.
        let first = try Harness.run(arguments + ["--since", FixtureCard.dayA, "--until", FixtureCard.dayA])
        XCTAssertEqual(first.int("copied"), 3)
        for event in try progress(of: first) {
            XCTAssertEqual(event.skipped, 0)
            XCTAssertEqual(event.bytesSkipped, 0)
        }

        // Both days. In which order a folder lists its files is not fixed, so
        // the last line can come before the last of either.
        let second = try Harness.run(arguments)
        XCTAssertEqual(second.int("copied"), 3)
        XCTAssertEqual(second.int("skipped"), 3)
        let events = try progress(of: second)
        for event in events {
            XCTAssertEqual(event.bytesSkipped, Int64(event.skipped) * file)
            XCTAssertLessThanOrEqual(event.bytesSkipped, event.bytesDone)
            if event.bytesDone == event.bytesSkipped {
                XCTAssertNil(event.rate, "nothing is copied yet, whatever was passed over")
            }
        }
        let last = try XCTUnwrap(events.last)
        XCTAssertTrue([2, 3].contains(last.skipped), "\(last.skipped) of the 3 files that were there")
        XCTAssertGreaterThanOrEqual(last.bytesDone - last.bytesSkipped, 2 * file)

        // A third run finds everything there.
        let third = try Harness.run(arguments)
        XCTAssertEqual(third.int("skipped"), 6)
        for event in try progress(of: third) {
            XCTAssertEqual(event.bytesDone, event.bytesSkipped)
            XCTAssertNil(event.rate)
            XCTAssertNil(event.eta)
        }
    }

    /// Progress is data for the caller, so it belongs on stdout with the
    /// summary; stderr stays what it was, for failures and warnings.
    func testProgressGoesToStdoutAndNotStderr() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json", "--progress", "ndjson"]))

        XCTAssertFalse(run.stdout.isEmpty)
        XCTAssertFalse(run.stderr.contains("\"event\""))
    }

    // MARK: - The throttle

    /// One line per file boundary, plus at most one roughly every 100 ms while
    /// a file copies. A 32 MB file is eight 4 MB chunks, so an unthrottled
    /// implementation would emit nine lines for it; the bound here is derived
    /// from the run's own duration, which keeps the test honest on a slow disk
    /// instead of pinning a number.
    func testLinesAreThrottledWithinALargeFile() throws {
        let sandbox = try Sandbox()
        let card = try weightyCard(sandbox, files: 1, megabytes: 32)
        let dest = try sandbox.directory("dest")

        let run = try Harness.run(sandbox.arguments(source: card.root, dest: dest,
                                                    ["--json", "--progress", "ndjson"]))
        XCTAssertEqual(run.exitCode, 0)

        let events = try progress(of: run)
        let seconds = try XCTUnwrap((run.json?["seconds"] as? NSNumber)?.doubleValue)
        // 1 boundary line + one per 100 ms elapsed, + 1 for the rounding.
        let ceiling = 1 + Int(seconds / 0.1) + 1

        XCTAssertGreaterThanOrEqual(events.count, 1)
        XCTAssertLessThanOrEqual(events.count, ceiling,
                                 "\(events.count) lines for a \(seconds)s run is not throttled")
        XCTAssertTrue(events.allSatisfy { $0.index == 1 })
    }

    /// Both are optional in the contract, but when they are there they have to
    /// be usable: a rate of zero or a negative ETA would draw a broken bar.
    func testRateAndEtaAreSaneWhenPresent() throws {
        let sandbox = try Sandbox()
        let card = try weightyCard(sandbox, files: 6, megabytes: 4)
        let dest = try sandbox.directory("dest")

        let run = try Harness.run(sandbox.arguments(source: card.root, dest: dest,
                                                    ["--json", "--progress", "ndjson"]))
        let events = try progress(of: run)

        for event in events {
            if let rate = event.rate { XCTAssertGreaterThan(rate, 0) }
            if let eta = event.eta { XCTAssertGreaterThanOrEqual(eta, 0) }
            // Either both or neither: eta is rate applied to what is left.
            XCTAssertEqual(event.rate == nil, event.eta == nil)
        }
        XCTAssertTrue(events.dropFirst().contains { $0.rate != nil },
                      "nothing reported a rate once bytes had been copied")
    }

    // MARK: - Nothing changes for anyone who did not ask

    func testNoProgressLinesWithoutTheFlag() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json"]))
        XCTAssertEqual(run.exitCode, 0)

        let all = try lines(of: run)
        XCTAssertEqual(all.count, 1, "--json alone prints one line, the summary: got \(all)")
        XCTAssertFalse(run.stdout.contains("\"event\""))
    }

    func testTextModePrintsNoJSONAtAll() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments([]))
        XCTAssertEqual(run.exitCode, 0)

        for line in try lines(of: run) {
            XCTAssertFalse(line.hasPrefix("{"), "JSON leaked into the text report: \(line)")
        }
    }

    /// The summary a caller ends up with must not depend on having asked for
    /// progress.
    func testTheSummaryIsTheSameWithAndWithoutTheFlag() throws {
        // Bound to locals: FixtureCard deletes its tree in deinit, and a
        // temporary's is gone before the subprocess can read it.
        let first = try FixtureCard()
        let second = try FixtureCard()
        let plain = try Harness.run(first.arguments(["--dry-run", "--json"]))
        let streamed = try Harness.run(
            second.arguments(["--dry-run", "--json", "--progress", "ndjson"]))

        let a = try XCTUnwrap(plain.json), b = try XCTUnwrap(streamed.json)
        for key in ["schemaVersion", "status", "scanned", "copied", "renamed",
                    "skipped", "planned", "failed"] {
            XCTAssertEqual(a[key] as? Int ?? -1, b[key] as? Int ?? -1, "\(key) differs")
        }
        XCTAssertEqual(a["days"] as? [String], b["days"] as? [String])
        XCTAssertEqual((a["byDay"] as? [[String: Any]])?.count,
                       (b["byDay"] as? [[String: Any]])?.count)
    }

    // MARK: - Usage

    /// Refused rather than ignored: a caller that asked for progress and got a
    /// silent run would wait for lines that are never coming.
    func testProgressWithoutJSONIsAUsageError() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--progress", "ndjson"]))

        XCTAssertEqual(run.exitCode, 2)
        XCTAssertTrue(run.stderr.contains("--progress"), run.stderr)
        XCTAssertEqual(Tree.files(under: card.destination), [], "nothing may be copied")
    }

    func testProgressWithoutJSONIsAUsageErrorWhicheverOrder() throws {
        let card = try FixtureCard()
        XCTAssertEqual(try Harness.run(card.arguments(["--progress", "ndjson", "--dry-run"])).exitCode, 2)
        XCTAssertEqual(try Harness.run(card.arguments(["--json", "--progress", "ndjson"])).exitCode, 0)
    }

    func testUnknownProgressFormatIsAUsageError() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json", "--progress", "csv"]))

        XCTAssertEqual(run.exitCode, 2)
        XCTAssertTrue(run.stderr.contains("ndjson"), run.stderr)
    }

    func testProgressNeedsAValue() throws {
        let card = try FixtureCard()
        XCTAssertEqual(try Harness.run(card.arguments(["--json", "--progress"])).exitCode, 2)
    }

    // MARK: - Ctrl-C

    /// Unchanged by the flag: the partial file is removed, the summary is still
    /// printed and still last, and the exit code is 130.
    func testInterruptingLeavesNoPartialAndStillPrintsTheSummary() throws {
        let sandbox = try Sandbox()
        let card = try weightyCard(sandbox, files: 24, megabytes: 2)
        let dest = try sandbox.directory("dest")
        let before = try Tree.digest(of: card.root)

        let run = try Harness.runInterrupted(
            sandbox.arguments(source: card.root, dest: dest,
                              ["--json", "--progress", "ndjson"]),
            onceLineMatches: { $0.contains("\"event\":\"progress\"") }
        )

        XCTAssertEqual(run.exitCode, 130)

        // The summary is still the last line, and says it was interrupted.
        let all = try lines(of: run)
        let last = try XCTUnwrap(try JSONSerialization.jsonObject(
            with: try XCTUnwrap(all.last?.data(using: .utf8))) as? [String: Any])
        XCTAssertNil(last["event"])
        XCTAssertEqual(last["status"] as? String, "interrupted")

        // No truncated file wearing a real name, and no .part left behind.
        let written = Tree.files(under: dest)
        XCTAssertTrue(written.allSatisfy { !$0.contains(".part") }, "left a partial: \(written)")
        XCTAssertLessThan(written.count, 24, "the run was not actually interrupted")

        // And the card is untouched, interruption or not.
        XCTAssertEqual(try Tree.digest(of: card.root), before)
    }
}
