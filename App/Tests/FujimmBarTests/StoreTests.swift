import XCTest
@testable import FujimmBar

/// The store from the panel's side: a volume moves when macOS says it has, a
/// failure is explained and stays explained, and a card is not judged against
/// a backup that is not there.
@MainActor
final class StoreTests: XCTestCase {

    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fujimm-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func store(_ world: FakeWorld) -> BarStore {
        let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
        store.destination = folder
        return store
    }

    private func tile(_ store: BarStore, _ id: String = "disk4s1") -> PanelDevice? {
        store.panelDevices.first { $0.id == id }
    }

    /// Lets the store's own tasks run until the condition holds.
    private func until(
        _ what: String, line: UInt = #line, _ condition: () async -> Bool
    ) async {
        for _ in 0..<400 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("never happened: \(what)", line: line)
    }

    // MARK: Moving

    func testACardMovesOnceMacOSListsItUnmountedAndKeepsItsFigures() async {
        let store = store(FakeWorld())
        await store.refresh(.launch)
        XCTAssertEqual(tile(store)?.zone, .mounted)
        XCTAssertEqual(tile(store)?.card?.savedPercent, 41)

        store.unmount(tile(store)!)
        XCTAssertEqual(store.pending["disk4s1"], .unmount)
        XCTAssertEqual(tile(store)?.zone, .mounted, "it must not move before macOS says so")

        await until("the card is unmounted") { tile(store)?.zone == .unmounted }
        XCTAssertNil(store.pending["disk4s1"])
        XCTAssertEqual(tile(store)?.card?.figures?.savedPercent, 41)
    }

    func testACardMountedAgainShowsItsLastFiguresWhileItIsChecked() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        store.unmount(tile(store)!)
        await until("unmounted") { tile(store)?.zone == .unmounted }

        await world.holdReports()
        store.mount(tile(store)!)
        await until("mounted") { tile(store)?.zone == .mounted }
        XCTAssertEqual(tile(store)?.card?.state, .checking)
        XCTAssertEqual(tile(store)?.card?.savedPercent, 41)
        XCTAssertNil(store.pending["disk4s1"], "the move is over; the check is the card's own business")

        await world.releaseReports()
        await until("checked") { tile(store)?.card?.state != .checking }
    }

    func testAnEjectedCardLeaves() async {
        let store = store(FakeWorld())
        await store.refresh(.launch)
        store.eject(tile(store)!)
        await until("gone") { tile(store) == nil }
        XCTAssertTrue(store.pending.isEmpty)
    }

    /// The two listings are not from the same instant.
    func testACardOnItsWayOutIsNotInBothZones() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)

        // diskutil already has it unmounted, fujimm still lists it.
        await world.set(mounted: false, listed: true)
        await store.refresh(.diskWatcher)
        XCTAssertEqual(store.panelDevices.filter { $0.name == "Untitled" }.map(\.zone), [.unmounted])
    }

    // MARK: Failing

    /// The refresh that follows every action used to wipe the reason before
    /// anyone could read it.
    func testAFailedUnmountSaysWhyAndKeepsSayingIt() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        await world.fail("Volume Untitled on disk4s1 failed to unmount: dissented by PID 437 (/Applications/Photos.app/Contents/MacOS/Photos)")

        store.unmount(tile(store)!)
        await until("the reason") { store.problems["disk4s1"] != nil }
        await store.refresh(.workspace)
        XCTAssertEqual(store.problems["disk4s1"], "Not unmounted: in use by Photos")
        XCTAssertEqual(tile(store)?.zone, .mounted)
        XCTAssertNil(store.pending["disk4s1"])

        await world.fail(nil)
        store.unmount(tile(store)!)
        XCTAssertNil(store.problems["disk4s1"], "trying again starts afresh")
        await until("unmounted") { tile(store)?.zone == .unmounted }
        XCTAssertNil(store.problems["disk4s1"])
    }

    func testAFailedImportSaysWhyOnTheCard() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        await world.fail("error: not enough space at /x.\n  need 22 GB, free 12 GB")

        store.startImport(store.cards[0].id)
        await until("the reason") { store.problems["disk4s1"] != nil }
        XCTAssertEqual(store.problems["disk4s1"], "Not enough space at /x. Need 22 GB, free 12 GB")
        XCTAssertNil(store.lastError)
    }

    // MARK: Backing up

    /// Between the end of a copy and what the check that follows says, the
    /// card is not back to what it was before the copy.
    func testThePercentageStaysWhereTheCopyGotUntilTheCardIsChecked() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        await world.holdReports()
        await world.report(copied: 72)

        store.startImport(store.cards[0].id)
        await until("the copy has ended") { store.cards[0].state == .checking }
        XCTAssertEqual(store.cards[0].savedPercent, 70)
        XCTAssertNotNil(EjectQuestion(tile(store)!), "nothing is known for sure before the check")

        // fujimm is believed, whatever the copy seemed to have done.
        await until("the check has started") { await world.waitingReports == 1 }
        await world.releaseReports()
        await until("checked") { store.cards[0].state != .checking }
        XCTAssertEqual(store.cards[0].savedPercent, 41)

        store.deepCheck(store.cards[0].id)
        XCTAssertEqual(store.cards[0].state, .checking)
        XCTAssertEqual(store.cards[0].savedPercent, 41, "the copy is history by now")
        await until("checked again") { store.cards[0].state != .checking }
    }

    func testACardCanBeMountedInOrderToBeBackedUp() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        store.unmount(tile(store)!)
        await until("unmounted") { tile(store)?.zone == .unmounted }

        store.mount(tile(store)!) { store.startImport($0.id) }
        await until("imported") { await world.imports == 1 }
    }

    /// With the backup disk unmounted, every file would read as missing from
    /// the backup. What was known stands, and nothing can be started.
    func testWithoutTheBackupDiskACardKeepsWhatWasKnownOfIt() async {
        let world = FakeWorld()
        let store = store(world)
        await store.refresh(.launch)
        XCTAssertTrue(store.canBackUp(store.cards[0]))

        store.readDestination = { _ in nil }
        await store.refresh(.workspace)
        XCTAssertNil(store.destinationInfo)
        XCTAssertEqual(store.cards[0].savedPercent, 41)
        XCTAssertFalse(store.canBackUp(store.cards[0]))
        store.startImport(store.cards[0].id)
        XCTAssertFalse(store.isImporting)
    }

    func testTheBackupDiskIsKnownByItsPathInBothZones() {
        let store = store(FakeWorld())
        store.destination = URL(fileURLWithPath: "/Volumes/Samsung T7/Fujifilm")
        func disk(_ name: String, mounted: Bool) -> RemovableDevice {
            RemovableDevice(
                identifier: "disk6s1", name: name, mountPoint: mounted ? "/Volumes/\(name)" : nil,
                totalSize: 1, busProtocol: "USB"
            )
        }
        XCTAssertTrue(store.isDestination(disk("Samsung T7", mounted: true)))
        XCTAssertTrue(store.isDestination(disk("Samsung T7", mounted: false)))
        XCTAssertFalse(store.isDestination(disk("Samsung", mounted: true)))
        XCTAssertFalse(store.isDestination(disk("Untitled", mounted: false)))
    }

    // MARK: Refreshing

    /// A refresh asked for while one runs is not the one that runs: that one
    /// may have listed the volumes before whatever the caller just did.
    func testARefreshReturnsAfterOneThatStartedLater() async {
        let world = FakeWorld()
        let store = store(world)
        await world.holdReports()
        let first = Task { await store.refresh(.launch) }
        await until("the first is at its dry run") { await world.waitingReports == 1 }
        let before = await world.listings

        var isDone = false
        let second = Task {
            await store.refresh(.action)
            isDone = true
        }
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(isDone)

        await world.releaseReports()
        await second.value
        await first.value
        let after = await world.listings
        XCTAssertEqual(after, before + 1)
    }
}

/// One Fujifilm card in a reader, 101 of its 245 files backed up. Everything
/// answers at once unless told to wait or to fail.
private actor FakeWorld: FujimmEngine, DiskControlling {
    private(set) var listings = 0
    private(set) var imports = 0
    private var isAttached = true
    private var isMounted = true
    private var isListed = true
    private var failure: String?
    private var isHolding = false
    private var held: [CheckedContinuation<Void, Never>] = []
    private var progress: ImportProgress?

    var waitingReports: Int { held.count }

    /// How far an import says it got: this many of the 144 files to copy, with
    /// the 101 the backup has still ahead of it, videos most of them.
    func report(copied: Int) {
        progress = ImportProgress(
            index: copied, total: 245, file: "a.RAF",
            bytesDone: 13_000_000_000 * Int64(copied) / 144, bytesTotal: 60_000_000_000,
            bytesPerSecond: 1, eta: nil
        )
    }

    func set(mounted: Bool, listed: Bool) {
        isMounted = mounted
        isListed = listed
    }

    func fail(_ message: String?) { failure = message }

    func holdReports() { isHolding = true }

    func releaseReports() {
        isHolding = false
        held.forEach { $0.resume() }
        held = []
    }

    // MARK: FujimmEngine

    func listCards() async throws -> [CardInfo] {
        listings += 1
        guard isAttached, isListed else { return [] }
        return [CardInfo(
            path: "/Volumes/Untitled", name: "Untitled", fujifilm: true,
            dcim: "/Volumes/Untitled/DCIM", capacity: 128_000_000_000, free: 106_000_000_000
        )]
    }

    func report(for card: CardInfo, destination: URL, deep: Bool) async throws -> RunSummary {
        if isHolding { await withCheckedContinuation { held.append($0) } }
        var report = RunSummary(status: "ok")
        report.scanned = 245
        report.skipped = 101
        report.planned = 144
        report.plannedBytes = 13_000_000_000
        return report
    }

    nonisolated func importCard(_ card: CardInfo, destination: URL, options: ImportOptions) -> ImportRun {
        ImportRun { report in
            try await self.importOnce()
            if let progress = await self.progress { report(.progress(progress)) }
            report(.finished(RunSummary(status: "ok")))
        }
    }

    private func importOnce() throws {
        if let failure { throw EngineError.cli(status: 2, message: failure) }
        imports += 1
    }

    // MARK: DiskControlling

    func removableVolumes() async throws -> [RemovableDevice] {
        guard isAttached else { return [] }
        return [RemovableDevice(
            identifier: "disk4s1", name: "Untitled", mountPoint: isMounted ? "/Volumes/Untitled" : nil,
            totalSize: 128_000_000_000, busProtocol: "Secure Digital"
        )]
    }

    func mount(_ target: String) async throws { try change { isMounted = true; isListed = true } }
    func unmount(_ target: String) async throws { try change { isMounted = false; isListed = false } }
    func eject(_ target: String) async throws { try change { isAttached = false } }

    private func change(_ apply: () -> Void) throws {
        if let failure { throw EngineError.diskutil(failure) }
        apply()
    }
}
