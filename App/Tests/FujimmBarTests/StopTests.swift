import XCTest
@testable import FujimmBar

/// Stop, down to the process it has to reach: a script in fujimm's place.
final class StopTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fujimm-stop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func startImport(with script: String) throws -> ImportRun {
        let fujimm = folder.appendingPathComponent("fujimm")
        try "#!/bin/sh\ncd '\(folder.path)'\n\(script)\n".write(to: fujimm, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fujimm.path)
        let card = CardInfo(
            path: "/Volumes/Untitled", name: "Untitled", fujifilm: true,
            dcim: "/Volumes/Untitled/DCIM", capacity: 128_000_000_000, free: 106_000_000_000
        )
        return CLIEngine(executable: fujimm).importCard(
            card, destination: folder, options: ImportOptions(verify: true, ejectWhenDone: false)
        )
    }

    private func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path)
    }

    /// fujimm finishes the file it is verifying. The events end at once, which
    /// is what the panel shows; the run does not, which is what the volumes
    /// wait for.
    ///
    /// The script gives up after a while: a Stop that no longer reaches it has
    /// to fail this test, not hang it.
    func testARunIsOverOnceFujimmHasExited() async throws {
        let run = try startImport(with: """
            [ "$1" = --help ] && exit
            wait_for() { i=0; until [ -e "$1" ] || [ $i -ge 1000 ]; do sleep 0.02; i=$((i + 1)); done; }
            trap 'wait_for leave; touch gone; exit 130' INT
            echo '{"event":"progress","index":1,"total":2,"skipped":0,"file":"a.RAF","bytesDone":1,"bytesTotal":2,"bytesSkipped":0}'
            wait_for stop
            """)
        let copying = expectation(description: "the copy runs"), stopped = expectation(description: "the events end")
        let reading = Task {
            for try await _ in run.events { copying.fulfill() }
            stopped.fulfill()
        }
        await fulfillment(of: [copying], timeout: 10)
        reading.cancel()
        await fulfillment(of: [stopped], timeout: 10)

        try Data().write(to: folder.appendingPathComponent("leave"))
        await run.process.value
        XCTAssertTrue(exists("gone"))
    }

    /// Before it copies, the app asks fujimm what it can do. A Stop at that
    /// moment stops the question, and the copy must not follow.
    func testACopyStoppedBeforeItStartsNeverStarts() async throws {
        let run = try startImport(with: """
            [ "$1" = --help ] && touch asked && exec sleep 10
            touch copying
            """)
        let reading = Task { for try await _ in run.events {} }
        for _ in 0..<2000 where !exists("asked") { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(exists("asked"))
        reading.cancel()
        await run.process.value
        XCTAssertFalse(exists("copying"))
    }
}
