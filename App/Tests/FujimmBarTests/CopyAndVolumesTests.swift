import Observation
import XCTest
@testable import FujimmBar

/// A copy and the volumes under it, while macOS takes its time to answer:
/// none starts from or onto a volume that is leaving, and none loses its card
/// or its disk on the way, whoever asks.
@MainActor
final class CopyAndVolumesTests: XCTestCase {
    private typealias World = BarStoreGlyphTests.World

    private let card = "disk5s1", backupDisk = "disk6s1", stick = "disk7s1"
    private let cardUUID = "UUID-CARD"

    /// What the backup disk is mounted on. A real folder: the store looks for
    /// the one it backs up to, and "/Volumes/Backup" is not on this Mac.
    private var mountPoint: URL!

    override func setUp() async throws {
        mountPoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("fujimm-volumes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: mountPoint)
    }

    // MARK: Harness

    /// A card with files to back up, the disk they go to, and a stick that has
    /// nothing to do with either.
    private func makeWorld(cardMounted: Bool = true) -> World {
        var disk = BarStoreGlyphTests.volume("Backup", backupDisk, card: false)
        disk.device.mountPoint = mountPoint.path
        return World([
            BarStoreGlyphTests.volume(
                "Untitled", card, card: true, mounted: cardMounted, dryRun: BarStoreGlyphTests.partial, uuid: cardUUID
            ),
            disk,
            BarStoreGlyphTests.volume("Stick", stick, card: false),
        ], importEnd: RunSummary(schemaVersion: 1, status: "ok"))
    }

    private func makeStore(_ world: World) async -> BarStore {
        let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
        store.destination = mountPoint.appendingPathComponent("Fujifilm")
        await store.refresh(.launch)
        return store
    }

    private func tile(_ store: BarStore, _ id: String, line: UInt = #line) throws -> PanelDevice {
        try XCTUnwrap(store.panelDevices.first { $0.id == id }, "no tile for \(id)", line: line)
    }

    private func item(_ store: BarStore, line: UInt = #line) throws -> CardItem {
        try XCTUnwrap(tile(store, card, line: line).card, line: line)
    }

    private func ask(_ store: BarStore, to operation: DiskOperation, _ device: PanelDevice) {
        switch operation {
        case .mount: store.mount(device)
        case .unmount: store.unmount(device)
        case .eject: store.eject(device)
        }
    }

    /// Lets the store's own tasks run until the condition holds.
    private func until(_ what: String, line: UInt = #line, _ condition: () async -> Bool) async {
        for _ in 0..<400 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("never happened: \(what)", line: line)
    }

    // MARK: A volume that is leaving

    func testNoCopyStartsFromACardBeingUnmounted() async throws {
        try await assertNoCopyStarts(while: .unmount, of: card)
    }

    func testNoCopyStartsFromACardBeingEjected() async throws {
        try await assertNoCopyStarts(while: .eject, of: card)
    }

    func testNoCopyStartsOntoABackupDiskBeingUnmounted() async throws {
        try await assertNoCopyStarts(while: .unmount, of: backupDisk)
    }

    func testNoCopyStartsOntoABackupDiskBeingEjected() async throws {
        try await assertNoCopyStarts(while: .eject, of: backupDisk)
    }

    /// The button is off, and so is the action behind it: a menu opened
    /// before the click on Unmount can still send it.
    private func assertNoCopyStarts(
        while operation: DiskOperation, of id: String, line: UInt = #line
    ) async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        XCTAssertTrue(store.canBackUp(try item(store)), "nothing is leaving yet", line: line)

        await world.holdDisks()
        ask(store, to: operation, try tile(store, id))
        XCTAssertEqual(store.pending, [id: operation], line: line)
        XCTAssertFalse(store.canBackUp(try item(store)), line: line)
        store.startImport(try item(store).id)
        XCTAssertFalse(store.isImporting, line: line)

        await world.releaseDisks()
        await until("the volume is gone from where it was", line: line) {
            store.pending.isEmpty && store.panelDevices.first { $0.id == id }?.zone != .mounted
        }
        let imports = await world.imports
        XCTAssertEqual(imports, [], line: line)
    }

    func testNoSingleDayIsCopiedEither() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        for id in [card, backupDisk] {
            await world.holdDisks()
            store.unmount(try tile(store, id))
            store.startImport(try item(store).id, day: "2026-08-05")
            XCTAssertFalse(store.isImporting, id)
            await world.releaseDisks(refusal: "in use")
            await until("the refusal") { store.pending.isEmpty }
        }
        let imports = await world.imports
        XCTAssertEqual(imports, [])
    }

    /// The click is not lost: the panel shows the volume on its way out.
    func testTheNotificationOpensThePanelInstead() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        var opened = 0
        store.showPanel = { opened += 1 }

        await world.holdDisks()
        store.unmount(try tile(store, backupDisk))
        store.backUp(volumeUUID: cardUUID)
        XCTAssertFalse(store.isImporting)
        XCTAssertEqual(opened, 1)

        await world.releaseDisks()
        await until("the backup disk is unmounted") { store.pending.isEmpty }
    }

    func testAnotherVolumeLeavingBlocksNothing() async throws {
        for operation in [DiskOperation.unmount, .eject] {
            let world = makeWorld()
            let store = await makeStore(world)
            await world.holdDisks()
            ask(store, to: operation, try tile(store, stick))
            XCTAssertEqual(store.pending, [stick: operation])
            XCTAssertTrue(store.canBackUp(try item(store)))
            store.startImport(try item(store).id)
            XCTAssertTrue(store.isImporting)

            await world.releaseDisks()
            await until("copied, and the stick gone") { !store.isImporting && store.pending.isEmpty }
            let imports = await world.imports
            XCTAssertEqual(imports.map(\.card), ["/Volumes/Untitled"])
        }
    }

    /// Cards formatted in the camera are all "Untitled", and the path of one
    /// that was unmounted goes to the next. One leaving says nothing of the
    /// other, not even of one that has to be mounted first.
    func testACardIsNotTakenForAnotherOfTheSameName() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        store.unmount(try tile(store, card))
        await until("the first is unmounted") { store.cards.isEmpty }
        await world.attach(BarStoreGlyphTests.volume(
            "Untitled", "disk8s1", card: true, dryRun: BarStoreGlyphTests.partial
        ))
        await store.refresh(.workspace)
        let first = try item(store), second = try XCTUnwrap(store.cards.first)
        XCTAssertEqual(second.info.path, first.info.path, "the path the first one had")

        await world.holdDisks()
        store.eject(try tile(store, card))
        XCTAssertFalse(store.canStartImport(first))
        XCTAssertTrue(store.canBackUp(second))
        await world.releaseDisks(refusal: "in use")
        await until("the refusal") { store.pending.isEmpty }

        await world.holdDisks()
        store.unmount(try tile(store, "disk8s1"))
        XCTAssertTrue(store.canStartImport(first))
        XCTAssertFalse(store.canBackUp(second))
        await world.releaseDisks(refusal: "in use")
        await until("the second refusal") { store.pending.isEmpty }
    }

    func testAfterARefusalBackUpIsBackAndTheReasonStays() async throws {
        for id in [card, backupDisk] {
            let world = makeWorld()
            let store = await makeStore(world)
            await world.holdDisks()
            store.unmount(try tile(store, id))
            XCTAssertFalse(store.canBackUp(try item(store)), id)

            await world.releaseDisks(
                refusal: "Volume on \(id) failed to unmount: dissented by PID 437 (/Applications/Photos.app/Contents/MacOS/Photos)"
            )
            await until("the refusal") { store.pending.isEmpty }
            await store.refresh(.workspace)
            XCTAssertTrue(store.canBackUp(try item(store)), id)
            XCTAssertEqual(try tile(store, id).problem, "Not unmounted: in use by Photos")

            store.startImport(try item(store).id)
            await until("copied") { await world.imports.count == 1 && !store.isImporting }
        }
    }

    /// The button belongs to one tile and the operation to another: it has to
    /// hear of it.
    func testTheCardHearsThatTheBackupDiskIsLeaving() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        let item = try item(store), disk = try tile(store, backupDisk)
        await world.holdDisks()

        let heard = expectation(description: "canBackUp may have changed")
        withObservationTracking { _ = store.canBackUp(item) } onChange: { heard.fulfill() }
        store.unmount(disk)
        await fulfillment(of: [heard], timeout: 1)

        await world.releaseDisks()
        await until("the backup disk is unmounted") { store.pending.isEmpty }
    }

    /// After a refusal the card is compared again, which can last long enough
    /// for a second click on Unmount. The end of the first is not its answer.
    func testTheEndOfARefusedUnmountIsNotTakenForTheNextOnes() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        await world.holdDisks()
        await world.holdReports()
        store.unmount(try tile(store, card))
        await world.releaseDisks(refusal: "in use")
        await until("refused, and the card is being compared") {
            let reports = await world.reports
            return store.pending.isEmpty && reports == 2
        }

        await world.holdDisks()
        store.unmount(try tile(store, card))
        await world.releaseReports()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(store.pending, [card: .unmount], "macOS has not answered")
        XCTAssertFalse(store.canBackUp(try item(store)))

        await world.releaseDisks()
        await until("the card is unmounted") { store.pending.isEmpty && store.cards.isEmpty }
    }

    /// The question before Eject offers "Back Up First" on the same rule.
    func testTheQuestionBeforeEjectOffersOnlyWhatCanStart() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        let device = try tile(store, card)
        XCTAssertEqual(EjectFlow.remedy(.backUp, for: device, store: store)?.title, "Back Up First")

        await world.holdDisks()
        store.unmount(try tile(store, backupDisk))
        XCTAssertNil(EjectFlow.remedy(.backUp, for: device, store: store))
        XCTAssertNotNil(EjectFlow.remedy(.showInFinder, for: device, store: store))
        await world.releaseDisks()
        await until("the backup disk is unmounted") { store.pending.isEmpty }
    }

    // MARK: A volume on its way in

    /// macOS lists the card before diskutil has answered, and that is when
    /// what follows the mount runs.
    func testACardMountedToBeBackedUpIsBackedUp() async throws {
        let world = makeWorld(cardMounted: false)
        let store = await makeStore(world)
        await world.holdDisks()
        store.mount(try tile(store, stick))
        store.mount(try tile(store, card)) { store.startImport($0.id) }
        XCTAssertEqual(store.pending, [card: .mount, stick: .mount])

        await world.change(card) { $0.device.mountPoint = "/Volumes/Untitled" }
        await store.refresh(.workspace)
        await until("copied") { await world.imports.count == 1 && !store.isImporting }
        await world.releaseDisks()
        await until("diskutil has answered") { store.pending.isEmpty }
    }

    /// What follows a mount runs once the card is compared, which leaves time
    /// for a click on Unmount. It is one more way to start a copy, and it does
    /// not start this one.
    func testACardMountedToBeBackedUpCanBeUnmountedInstead() async throws {
        let world = makeWorld(cardMounted: false)
        let store = await makeStore(world)
        await world.holdReports()
        store.mount(try tile(store, card)) { store.startImport($0.id) }
        await until("mounted, and being compared") {
            let reports = await world.reports
            return store.pending.isEmpty && reports == 1
        }

        await world.holdDisks()
        store.unmount(try tile(store, card))
        await world.releaseReports()
        await until("compared") { store.cards.first?.state.canImport == true }
        XCTAssertFalse(store.isImporting)

        await world.releaseDisks()
        await until("the card is unmounted") { store.pending.isEmpty && store.cards.isEmpty }
        let imports = await world.imports
        XCTAssertEqual(imports, [])
    }

    /// The volume can be seen to leave before diskutil says how it went. What
    /// is asked next is not answered by that.
    func testALateAnswerIsNotTakenForTheNextOnes() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        await world.holdDisks()
        store.unmount(try tile(store, card))
        await until("diskutil is at it") { await world.diskRequests.count == 1 }
        await world.change(card) { $0.device.mountPoint = nil }
        await store.refresh(.workspace)
        XCTAssertEqual(store.pending, [:])

        store.mount(try tile(store, card)) { store.startImport($0.id) }
        await until("diskutil is at both") { await world.diskRequests.count == 2 }
        await world.refuseTheFirst("already unmounted")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(store.pending, [card: .mount])
        XCTAssertNil(try tile(store, card).problem)
        await world.releaseDisks()
        await until("copied") { await world.imports.count == 1 && !store.isImporting }
    }

    func testAMountInProgressIsNotADeparture() async throws {
        for id in [card, backupDisk] {
            let world = makeWorld()
            let store = await makeStore(world)
            await world.holdDisks()
            store.mount(try tile(store, id))
            XCTAssertEqual(store.pending, [id: .mount])
            XCTAssertTrue(store.canBackUp(try item(store)), id)
            store.startImport(try item(store).id)
            XCTAssertTrue(store.isImporting, id)

            await world.releaseDisks()
            await until("copied") { !store.isImporting && store.pending.isEmpty }
        }
    }

    /// "Back Up First", in the question before Eject, is offered for a card
    /// that is still being compared. The button is not.
    func testACardBeingCheckedCanStillBeBackedUpFirst() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        store.deepCheck(try item(store).id)
        XCTAssertEqual(try item(store).state, .checking)
        XCTAssertFalse(store.canBackUp(try item(store)))
        store.startImport(try item(store).id)
        XCTAssertTrue(store.isImporting)
        await until("copied") { !store.isImporting }
    }

    // MARK: A copy in progress

    /// With the tiles as they are, and as they were before the copy: the
    /// question before Eject keeps the one it was asked about while it waits.
    func testNothingACopyNeedsCanLeave() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        let before = [try tile(store, card), try tile(store, backupDisk)]
        await world.holdImports()
        store.startImport(try item(store).id)

        for device in before + [try tile(store, card), try tile(store, backupDisk)] {
            for operation in [DiskOperation.unmount, .eject] {
                XCTAssertTrue(store.isBusy(device, for: operation), device.name)
                ask(store, to: operation, device)
                XCTAssertEqual(store.pending, [:], "\(operation) \(device.name)")
            }
        }

        // Anything else can.
        XCTAssertFalse(store.isBusy(try tile(store, stick), for: .unmount))
        store.unmount(try tile(store, stick))
        await until("the stick is unmounted") { store.panelDevices.first { $0.id == stick }?.zone == .unmounted }

        await world.releaseImports()
        await until("copied") { !store.isImporting }
        store.unmount(try tile(store, card))
        await until("the card is unmounted") { store.cards.isEmpty }
        let requests = await world.diskRequests
        XCTAssertEqual(requests, ["unmount \(stick)", "unmount \(card)"])
    }

    /// A volume renamed in Finder is mounted somewhere else, and a card that
    /// fujimm misses in a listing is a volume like any other. The copy still
    /// uses them.
    func testBothVolumesStayWhateverHappensToTheirNames() async throws {
        let rename: @Sendable (inout World.Volume) -> Void = {
            $0.device.name = "X100"
            $0.device.mountPoint = "/Volumes/X100"
        }
        let changes: [(String, String, @Sendable (inout World.Volume) -> Void)] = [
            ("a renamed card", card, rename),
            ("a card not listed as one", card, { $0.isCard = false }),
            ("a renamed backup disk", backupDisk, rename),
        ]
        for (what, id, change) in changes {
            let world = makeWorld()
            let store = await makeStore(world)
            await world.holdImports()
            store.startImport(try item(store).id)
            await world.change(id, change)
            await store.refresh(.workspace)

            XCTAssertTrue(store.isBusy(try tile(store, id), for: .unmount), what)
            store.unmount(try tile(store, id))
            XCTAssertEqual(store.pending, [:], what)
            await world.releaseImports()
            await until("copied") { !store.isImporting }
        }
    }

    /// diskutil can miss a card for one listing, on its way in for instance.
    /// Its tile goes by its path then, and by its volume at the next one.
    func testACopyKnowsItsCardUnderBothItsIds() async throws {
        for isListedFirst in [true, false] {
            let world = makeWorld()
            await world.change(card) { $0.isListed = isListedFirst }
            let store = await makeStore(world)
            let path = try XCTUnwrap(store.cards.first).id
            await world.holdImports()
            store.startImport(path)
            await world.change(card) { $0.isListed = !isListedFirst }
            await store.refresh(.workspace)

            let id = isListedFirst ? path : card
            XCTAssertTrue(store.isBusy(try tile(store, id), for: .unmount), id)
            store.unmount(try tile(store, id))
            XCTAssertEqual(store.pending, [:], id)
            await world.releaseImports()
            await until("copied") { !store.isImporting }
        }
    }

    /// Mounted a moment ago, the backup disk can be copied to while the last
    /// listing still has it unmounted. It goes by its name then, as its tile
    /// does, unless another disk of that name is the one.
    func testTheBackupDiskGoesByItsNameUntilItIsListedAsMounted() {
        func disk(_ id: String, mounted: Bool) -> PanelDevice {
            PanelDevice(
                volume: BarStoreGlyphTests.volume("Backup", id, card: false, mounted: mounted).device, role: .notACard
            )
        }
        let source = CardItem(
            info: CardInfo(path: "/Volumes/Untitled", name: "Untitled", fujifilm: true, dcim: "/Volumes/Untitled/DCIM",
                           capacity: 64_000_000_000, free: 0),
            device: BarStoreGlyphTests.volume("Untitled", card, card: true).device, state: .checking, days: []
        )
        let folder = URL(fileURLWithPath: "/Volumes/Backup/Fujifilm")
        let late = disk(backupDisk, mounted: false), namesake = disk("disk9s1", mounted: true)

        let route = ImportRoute(from: source, to: folder, among: [PanelDevice(card: source), late])
        XCTAssertTrue(route.needs(late))
        XCTAssertTrue(route.needs(disk(backupDisk, mounted: true)), "listed at last")

        let other = ImportRoute(from: source, to: folder, among: [PanelDevice(card: source), late, namesake])
        XCTAssertTrue(other.needs(namesake))
        XCTAssertFalse(other.needs(late), "the copy goes to the other one")
    }

    /// The panel shows a Stop at once, and compares the card again. fujimm may
    /// still have a file to finish: until it has left it uses both volumes, and
    /// a second copy would meet it.
    func testAStoppedCopyKeepsItsVolumesUntilFujimmIsGone() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        await world.holdImports()
        store.startImport(try item(store).id)
        store.cancelImport()
        await until("the card is compared again") { store.cards.first?.state.canImport == true }

        for id in [card, backupDisk] {
            XCTAssertTrue(store.isBusy(try tile(store, id), for: .unmount), id)
            store.unmount(try tile(store, id))
            XCTAssertEqual(store.pending, [:], id)
        }
        XCTAssertFalse(store.canBackUp(try item(store)))

        await world.releaseImports()
        await until("fujimm is gone") { !store.isImporting }
        XCTAssertFalse(store.isBusy(try tile(store, backupDisk), for: .unmount))
        XCTAssertTrue(store.canBackUp(try item(store)))
    }

    /// Nothing of the backup disk's own tile changes when a copy starts or
    /// ends: its buttons have to hear of both.
    func testTheBackupDiskHearsOfTheCopy() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        let item = try item(store), disk = try tile(store, backupDisk)
        await world.holdImports()

        let started = expectation(description: "isBusy may have changed: a copy starts")
        withObservationTracking { _ = store.isBusy(disk, for: .unmount) } onChange: { started.fulfill() }
        store.startImport(item.id)
        await fulfillment(of: [started], timeout: 1)

        let ended = expectation(description: "isBusy may have changed: it is over")
        withObservationTracking { _ = store.isBusy(disk, for: .unmount) } onChange: { ended.fulfill() }
        await world.releaseImports()
        await fulfillment(of: [ended], timeout: 1)
        await until("copied") { !store.isImporting }
        XCTAssertFalse(store.isBusy(disk, for: .unmount))
    }

    /// The question before Eject keeps its buttons while things change behind
    /// it. Without a word, a card nobody ejected would be pulled out, and one
    /// nobody backed up formatted.
    func testAnAnswerThatComesTooLateOpensThePanel() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        var opened = 0
        store.showPanel = { opened += 1 }
        let asked = try tile(store, card)

        await world.holdImports()
        store.startImport(try item(store).id)
        store.eject(asked)
        XCTAssertEqual(store.pending, [:])
        XCTAssertEqual(opened, 1, "a copy has started")
        await world.releaseImports()
        await until("copied") { !store.isImporting }

        await world.holdDisks()
        store.unmount(try tile(store, backupDisk))
        store.startImport(try item(store).id)
        XCTAssertFalse(store.isImporting)
        XCTAssertEqual(opened, 2, "the backup disk is leaving")
        await world.releaseDisks()
        await until("the backup disk is unmounted") { store.pending.isEmpty }
    }

    /// The backup folder can be changed in Settings while a copy runs. The
    /// copy still goes where it was going.
    func testTheDiskACopyWritesToStaysWhenTheBackupFolderChanges() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        await world.holdImports()
        store.startImport(try item(store).id)
        store.destination = URL(fileURLWithPath: "/Volumes/Stick/Fujifilm")

        XCTAssertTrue(store.isBusy(try tile(store, backupDisk), for: .unmount))
        store.unmount(try tile(store, backupDisk))
        XCTAssertEqual(store.pending, [:])
        XCTAssertFalse(store.isBusy(try tile(store, stick), for: .unmount), "nothing is written there yet")

        await world.releaseImports()
        await until("copied") { !store.isImporting }
        let imports = await world.imports
        XCTAssertEqual(imports.map(\.destination), [mountPoint.appendingPathComponent("Fujifilm").path])
        XCTAssertFalse(store.isBusy(try tile(store, backupDisk), for: .unmount))

        // Where it went is not where the backup is now, and the stick is away.
        await until("the refresh that follows") { store.cards.first?.state != .checking }
        XCTAssertEqual(try item(store).state, .failed("Stick is not mounted"))
        XCTAssertNil(try item(store).figures)
    }

    /// The disk itself can be the backup folder, days at its top level.
    func testABackupFolderCanBeTheWholeDisk() async throws {
        let world = makeWorld()
        let store = await makeStore(world)
        store.destination = mountPoint

        await world.holdDisks()
        store.unmount(try tile(store, backupDisk))
        XCTAssertFalse(store.canBackUp(try item(store)))
        await world.releaseDisks(refusal: "in use")
        await until("the refusal") { store.pending.isEmpty }

        await world.releaseDisks()
        await world.holdImports()
        store.startImport(try item(store).id)
        XCTAssertTrue(store.isBusy(try tile(store, backupDisk), for: .unmount))
        store.unmount(try tile(store, backupDisk))
        XCTAssertEqual(store.pending, [:])
        await world.releaseImports()
        await until("copied") { !store.isImporting }
    }

    // MARK: Two volumes on one disk

    /// Eject takes the whole disk away, so also the volume next to the one it
    /// was asked on, whichever way the two share it. Unmount takes one volume.
    func testEjectingTheBackupDisksOtherVolumeCountsAsEjectingIt() async throws {
        var inAContainer = BarStoreGlyphTests.volume("Archive", "disk9s1", card: false)
        inAContainer.device.physicalDisk = "disk6"
        for archive in [BarStoreGlyphTests.volume("Archive", "disk6s2", card: false), inAContainer] {
            let world = makeWorld(), id = archive.device.identifier
            await world.attach(archive)
            let store = await makeStore(world)
            let other = try tile(store, id)

            await world.holdDisks()
            store.unmount(other)
            XCTAssertTrue(store.canBackUp(try item(store)), id)
            await world.releaseDisks(refusal: "in use")
            await until("the refusal") { store.pending.isEmpty }

            await world.holdDisks()
            store.eject(other)
            XCTAssertFalse(store.canBackUp(try item(store)), id)
            await world.releaseDisks(refusal: "in use")
            await until("the second refusal") { store.pending.isEmpty }

            await world.releaseDisks()
            await world.holdImports()
            store.startImport(try item(store).id)
            XCTAssertTrue(store.isBusy(other, for: .eject), id)
            store.eject(other)
            XCTAssertEqual(store.pending, [:], id)
            XCTAssertFalse(store.isBusy(other, for: .unmount), id)
            store.unmount(other)
            XCTAssertEqual(store.pending, [id: .unmount])
            await until("it is unmounted") { store.pending.isEmpty }
            await world.releaseImports()
            await until("copied") { !store.isImporting }
        }
    }

    // MARK: The previews

    /// They set their state by hand, and are what the design is judged on.
    func testThePreviewsFollowTheRule() {
        for scenario in PreviewScenario.allCases {
            let store = BarStore.preview(scenario)
            for operation in [DiskOperation.unmount, .eject] {
                let busy = store.panelDevices.filter { store.isBusy($0, for: operation) }.map(\.name)
                XCTAssertEqual(busy, scenario == .importing ? ["Untitled", "Samsung T7"] : [], scenario.rawValue)
            }
            for card in store.cards {
                let isFree = scenario != .importing && scenario != .unmounting
                XCTAssertEqual(store.canBackUp(card), isFree && card.state.canImport, scenario.rawValue)
            }
        }
    }
}
