import XCTest

/// `byDay` in the `--json` summary (1.2.0, additive to schemaVersion 1).
///
/// The menu bar app draws a day strip from it and colours each day by whether
/// it is already at the destination, so the figures have to agree with the
/// top-level counts they are a breakdown of — a day strip that sums to a
/// different number than the header is worse than no day strip.
final class ByDayTests: XCTestCase {

    private func byDay(_ run: RunResult) throws -> [[String: Any]] {
        let json = try XCTUnwrap(run.json, "no JSON summary on stdout")
        return try XCTUnwrap(json["byDay"] as? [[String: Any]], "no byDay in the summary")
    }

    private func sum(_ entries: [[String: Any]], _ key: String) -> Int {
        entries.reduce(0) { $0 + (($1[key] as? Int) ?? 0) }
    }

    // MARK: - The totals have to add up

    func testDryRunByDayTotalsMatchTheTopLevelCounts() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json"]))
        XCTAssertEqual(run.exitCode, 0)

        let entries = try byDay(run)
        let json = try XCTUnwrap(run.json)

        XCTAssertEqual(entries.count, FixtureCard.expectedDays.count)
        XCTAssertEqual(entries.compactMap { $0["day"] as? String }, FixtureCard.expectedDays,
                       "byDay must be ordered by day, like `days`")

        // photos + videos + other over every day is what the run scanned.
        let files = sum(entries, "photos") + sum(entries, "videos") + sum(entries, "other")
        XCTAssertEqual(files, json["scanned"] as? Int)
        XCTAssertEqual(files, FixtureCard.expectedMediaCount)

        // planned and skipped are the top-level keys split by day.
        XCTAssertEqual(sum(entries, "planned"), json["planned"] as? Int)
        XCTAssertEqual(sum(entries, "skipped"), json["skipped"] as? Int)
    }

    func testRealRunByDayTotalsMatchTheTopLevelCounts() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--json"]))
        XCTAssertEqual(run.exitCode, 0)

        let entries = try byDay(run)
        let json = try XCTUnwrap(run.json)

        let files = sum(entries, "photos") + sum(entries, "videos") + sum(entries, "other")
        XCTAssertEqual(files, json["scanned"] as? Int)
        XCTAssertEqual(sum(entries, "skipped"), json["skipped"] as? Int)
        // Zero here because this run *completed* — every file reached the
        // destination — not because a real run always reports zero. An
        // interrupted one must not, which is the next test.
        XCTAssertEqual(json["copied"] as? Int, FixtureCard.expectedMediaCount)
        XCTAssertEqual(sum(entries, "planned"), 0)
    }

    /// The mode that makes `planned` worth trusting: Ctrl-C part-way through.
    /// A day the run never reached still holds every one of its files, and
    /// reporting 0 for it would tell a caller that a card is safe while most of
    /// it is only on the card.
    func testAnInterruptedRunStillReportsWhatIsOnTheCard() throws {
        let sandbox = try Sandbox()
        let card = try sandbox.card("card")
        // Big enough, and enough of them, that the signal lands mid-run.
        for n in 0..<24 {
            try writeFixture(card.images.appendingPathComponent(String(format: "DSCF%04d.RAF", n)),
                             bytes: 2 * 1024 * 1024,
                             day: n < 12 ? FixtureCard.dayA : FixtureCard.dayB)
        }
        let dest = try sandbox.directory("dest")

        let run = try Harness.runInterrupted(
            sandbox.arguments(source: card.root, dest: dest,
                              ["--json", "--progress", "ndjson"]),
            onceLineMatches: { $0.contains("\"event\":\"progress\"") }
        )
        XCTAssertEqual(run.exitCode, 130)

        let json = try XCTUnwrap(run.json)
        XCTAssertEqual(json["status"] as? String, "interrupted")

        let entries = try byDay(run)
        let files = sum(entries, "photos") + sum(entries, "videos") + sum(entries, "other")
        XCTAssertEqual(files, json["scanned"] as? Int)

        // Everything the run did not put at the destination is still planned —
        // the files it failed on, the one it was copying, and every file it
        // never reached.
        let copied = try XCTUnwrap(json["copied"] as? Int)
        XCTAssertEqual(sum(entries, "planned"), files - copied - sum(entries, "skipped"))
        XCTAssertGreaterThan(sum(entries, "planned"), 0,
                             "an interrupted run must not report every day as done")
    }

    /// Every byte of the day, planned or already there — `plannedBytes` is the
    /// planned subtotal, and on a fresh card the two coincide.
    func testBytesPerDaySumToThePlannedBytesOfAFreshCard() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json"]))

        let entries = try byDay(run)
        let bytes = entries.reduce(Int64(0)) { $0 + (($1["bytes"] as? NSNumber)?.int64Value ?? 0) }
        XCTAssertEqual(bytes, (try XCTUnwrap(run.json)["plannedBytes"] as? NSNumber)?.int64Value)
        XCTAssertGreaterThan(bytes, 0)
    }

    // MARK: - Every key is there, with the right type

    func testEveryDayCarriesTheSevenContractedKeys() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json"]))

        for entry in try byDay(run) {
            XCTAssertNotNil(entry["day"] as? String)
            for key in ["photos", "videos", "other", "planned", "skipped"] {
                XCTAssertNotNil(entry[key] as? Int, "\(key) must be a number")
            }
            XCTAssertNotNil(entry["bytes"] as? NSNumber)
        }
    }

    /// The panel reads a day whose files are all `skipped` as safe. A second
    /// run over an imported card is exactly that case.
    func testASecondRunReportsEveryDayAsSkippedAndNothingPlanned() throws {
        let card = try FixtureCard()
        XCTAssertEqual(try Harness.run(card.arguments(["--json"])).exitCode, 0)

        let again = try Harness.run(card.arguments(["--dry-run", "--json"]))
        let entries = try byDay(again)
        XCTAssertFalse(entries.isEmpty)

        for entry in entries {
            let files = (entry["photos"] as? Int ?? 0)
                + (entry["videos"] as? Int ?? 0)
                + (entry["other"] as? Int ?? 0)
            XCTAssertEqual(entry["planned"] as? Int, 0)
            XCTAssertEqual(entry["skipped"] as? Int, files)
        }
    }

    /// Another card, with other photographs under the same names. A dry run
    /// says so in the top-level `renamed` and in neither figure of the day, so
    /// `planned == 0` alone does not make a day safe.
    func testFilesThatOnlyClashByNameAreNotReportedAsThere() throws {
        let sandbox = try Sandbox()
        let saved = try sandbox.card("saved"), other = try sandbox.card("other")
        let dest = try sandbox.directory("dest")
        for n in 1...3 {
            for (variant, card) in [saved, other].enumerated() {
                try writeFixture(card.images.appendingPathComponent("DSCF000\(n).JPG"),
                                 bytes: 4_000, day: FixtureCard.dayA, variant: UInt64(variant + 1))
            }
        }
        XCTAssertEqual(try Harness.run(sandbox.arguments(source: saved.root, dest: dest, ["--json"])).int("copied"), 3)

        let run = try Harness.run(sandbox.arguments(source: other.root, dest: dest, ["--dry-run", "--json"]))
        XCTAssertEqual(run.int("renamed"), 3)
        XCTAssertEqual(run.int("renamedBytes"), 12_000, "to copy, and in no other figure")
        XCTAssertEqual(run.int("plannedBytes"), 0)
        let day = try XCTUnwrap(byDay(run).first)
        XCTAssertEqual(day["photos"] as? Int, 3)
        XCTAssertEqual(day["planned"] as? Int, 0)
        XCTAssertEqual(day["skipped"] as? Int, 0)
    }

    /// A day the run filtered away entirely must not appear: the strip would
    /// show a day with nothing in it.
    func testAFilteredDayIsAbsentRatherThanEmpty() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments([
            "--dry-run", "--json", "--since", FixtureCard.dayB,
        ]))

        let entries = try byDay(run)
        XCTAssertEqual(entries.compactMap { $0["day"] as? String }, [FixtureCard.dayB])
    }

    // MARK: - What must not change

    /// The nothing-to-import shape is a different, deliberately minimal
    /// document. Adding byDay to it would break the app's decoding of it.
    func testNothingToImportShapeGainsNoByDay() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json", "--only", "photos",
                                                  "--since", "2030-01-01"]))
        XCTAssertEqual(run.exitCode, 0)

        let json = try XCTUnwrap(run.json)
        XCTAssertEqual(json["status"] as? String, "nothing-to-import")
        XCTAssertNil(json["byDay"])
        XCTAssertEqual(json["schemaVersion"] as? Int, 1)
    }

    func testSchemaVersionIsStillOne() throws {
        let card = try FixtureCard()
        let run = try Harness.run(card.arguments(["--dry-run", "--json"]))
        XCTAssertEqual(try XCTUnwrap(run.json)["schemaVersion"] as? Int, 1)
    }

    /// `--list --json` is its own document: cards, and no run figures at all.
    func testListShapeGainsNoByDay() throws {
        let card = try FixtureCard()
        let run = try Harness.run(["--list", "--json", "--source", card.root.path])
        XCTAssertEqual(run.exitCode, 0)

        let json = try XCTUnwrap(run.json)
        XCTAssertEqual((json["cards"] as? [[String: Any]])?.count, 1)
        XCTAssertNil(json["byDay"])
        XCTAssertNil(json["days"])
    }
}
