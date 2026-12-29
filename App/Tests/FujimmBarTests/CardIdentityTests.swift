import XCTest
@testable import FujimmBar

/// What is known of a card is true of that card, for as long as it stays in the
/// reader. Every card a Fujifilm camera formats is called "Untitled", so the
/// next one is mounted at the same path and often gets the same identifier, and
/// a card that comes back from the camera holds other files. When that happens
/// between two listings (the Mac slept through it), nothing on the path says so.
@MainActor
final class CardIdentityTests: XCTestCase {
    private typealias World = BarStoreGlyphTests.World
    private let slot = "disk4s1"

    /// Where the backup is. A real folder: the store looks for it.
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fujimm-identity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Harness

    private func card(
        saved: Bool, _ identifier: String = "disk4s1", uuid: String?, arrival: Int, mounted: Bool = true
    ) -> World.Volume {
        var volume = BarStoreGlyphTests.volume(
            "Untitled", identifier, card: true, mounted: mounted,
            dryRun: saved ? BarStoreGlyphTests.backedUp : BarStoreGlyphTests.partial, uuid: uuid
        )
        volume.device.arrival = arrival
        return volume
    }

    /// A card that is all in the backup, and what is in the reader at the next
    /// listing, which is not.
    private var changes: [(what: String, before: World.Volume, after: World.Volume)] {
        [
            ("another card", card(saved: true, uuid: "A", arrival: 1), card(saved: false, "disk9s1", uuid: "B", arrival: 1)),
            ("another card, same identifier", card(saved: true, uuid: "A", arrival: 1), card(saved: false, uuid: "B", arrival: 2)),
            ("another card, no UUID on either", card(saved: true, uuid: nil, arrival: 1), card(saved: false, uuid: nil, arrival: 2)),
            ("the same card, back from the camera", card(saved: true, uuid: "A", arrival: 1), card(saved: false, uuid: "A", arrival: 2)),
        ]
    }

    private func makeStore(_ world: World) async -> BarStore {
        let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
        store.destination = folder
        await store.refresh(.launch)
        return store
    }

    /// The backup disk is taken away: from here on nothing can be compared.
    private func takeTheBackupAway(from store: BarStore) async {
        store.readDestination = { _ in nil }
        await store.refresh(.workspace)
        XCTAssertNil(store.destinationInfo)
    }

    /// What fujimm says of a card when the backup folder is not there: every
    /// file reads as missing from it.
    private nonisolated static let missing = RunSummary(
        schemaVersion: 1, status: "ok", dryRun: true, scanned: 10, renamed: 0, skipped: 0, planned: 10,
        plannedBytes: 1000
    )

    /// Lets the store's own tasks run until the condition holds.
    private func until(_ what: String, line: UInt = #line, _ condition: () async -> Bool) async {
        for _ in 0..<400 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("never happened: \(what)", line: line)
    }

    /// Nothing says or implies that the mounted card can be formatted.
    private func assertNothingIsPromised(_ store: BarStore, _ what: String, line: UInt = #line) throws {
        let tile = try XCTUnwrap(store.panelDevices.first(where: \.isMounted), what, line: line)
        let card = try XCTUnwrap(tile.card, what, line: line)
        XCTAssertNil(card.figures, what, line: line)
        XCTAssertNil(card.savedPercent, what, line: line)
        XCTAssertEqual(card.days, [], what, line: line)
        XCTAssertNotNil(EjectQuestion(tile), "\(what): ejected without a question", line: line)
        XCTAssertNotEqual(store.glyphSummary.state, .copied, what, line: line)
    }

    // MARK: The card

    func testWhatTakesThePlaceOfACardIsCheckedAfresh() async throws {
        for (what, before, after) in changes {
            let world = World([before])
            let store = await makeStore(world)
            XCTAssertEqual(store.cards.first?.state, BackupState(report: BarStoreGlyphTests.backedUp), what)

            await world.change(slot) { $0 = after }
            await world.holdReports()
            let refresh = Task { await store.refresh(.diskWatcher) }
            await until("\(what) is being compared") { await world.reports == 2 }
            XCTAssertEqual(store.cards.first?.state, .checking, what)
            try assertNothingIsPromised(store, what)

            await world.releaseReports()
            await refresh.value
            XCTAssertEqual(store.cards.first?.state, BackupState(report: BarStoreGlyphTests.partial), what)
        }
    }

    /// The one that can lose photographs: with the backup disk away nothing is
    /// compared, so what was said of the first card stayed on the second.
    func testWithoutTheBackupDiskWhatTakesThePlaceOfACardIsNotCalledBackedUp() async throws {
        for (what, before, after) in changes {
            let world = World([before])
            let store = await makeStore(world)
            await takeTheBackupAway(from: store)
            XCTAssertEqual(store.cards.first?.savedPercent, 100, "\(what): the card that stayed keeps its figures")

            await world.change(slot) { $0 = after }
            for _ in 1...2 {
                await store.refresh(.diskWatcher)
                XCTAssertEqual(store.cards.first?.state, .failed(DestinationInfo.missing(store.destination)), what)
                try assertNothingIsPromised(store, what)
            }
        }
    }

    /// Pulled out while it was waiting to be mounted, which leaves no card at
    /// that path to compare it with.
    func testACardUnmountedThenTakenOutIsNotCalledBackedUpWhenItIsBack() async throws {
        for (what, before, after) in changes {
            let world = World([before])
            let store = await makeStore(world)
            await world.change(slot) { $0.device.mountPoint = nil }
            await store.refresh(.diskWatcher)
            XCTAssertEqual(store.panelDevices.first?.card?.figures?.savedPercent, 100, "\(what): what was last said of it")
            await takeTheBackupAway(from: store)

            await world.change(slot) { $0 = after }
            await store.refresh(.diskWatcher)
            XCTAssertEqual(store.cards.first?.state, .failed(DestinationInfo.missing(store.destination)), what)
            try assertNothingIsPromised(store, what)
        }
    }

    /// Two cards of the same name in two readers: one is unmounted, the other
    /// is mounted where it was, and a single listing shows both.
    func testTwoCardsThatTradePlacesKeepWhatIsKnownOfEach() async throws {
        let world = World([
            card(saved: true, uuid: "A", arrival: 1),
            card(saved: false, "disk9s1", uuid: "B", arrival: 1, mounted: false),
        ])
        let store = await makeStore(world)
        await takeTheBackupAway(from: store)

        await world.change("disk4s1") { $0.device.mountPoint = nil }
        await world.change("disk9s1") { $0.device.mountPoint = "/Volumes/Untitled" }
        await store.refresh(.diskWatcher)

        XCTAssertEqual(store.cards.map(\.device?.identifier), ["disk9s1"])
        try assertNothingIsPromised(store, "the card that was never compared")
        let unmounted = try XCTUnwrap(store.panelDevices.first { $0.id == "disk4s1" })
        XCTAssertEqual(unmounted.zone, .unmounted)
        XCTAssertEqual(unmounted.card?.figures?.savedPercent, 100, "nothing happened to the first one")
    }

    /// A dry run reads the card that is at the path by the time it starts. When
    /// that is the next one already, it says nothing of the one that was listed.
    func testADryRunThatReadTheNextCardIsNotRememberedOfTheOneBefore() async throws {
        for isKnown in [true, false] {
            let world = World([
                card(saved: false, uuid: "A", arrival: 1),
                card(saved: true, "disk9s1", uuid: "B", arrival: 1, mounted: false),
            ])
            if !isKnown { await world.holdReports() }
            let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
            store.destination = folder
            if isKnown {
                await store.refresh(.launch)
                XCTAssertEqual(store.cards.first?.savedPercent, 40)
                await world.holdReports()
            }
            let reports = await world.reports
            let comparing = Task { await store.refresh(.panel) }
            await until("the first card is being compared") { await world.reports == reports + 1 }

            await world.change("disk4s1") { $0.device.mountPoint = nil }
            await world.change("disk9s1") { $0.device.mountPoint = "/Volumes/Untitled" }
            var isAsked = false
            let next = Task {
                isAsked = true
                await store.refresh(.workspace)
            }
            await until("macOS says that something moved") { isAsked }
            await world.releaseReports()
            await comparing.value
            await next.value

            let first = try XCTUnwrap(store.panelDevices.first { $0.id == "disk4s1" })
            XCTAssertEqual(first.zone, .unmounted)
            XCTAssertEqual(first.card?.savedPercent, isKnown ? 40 : nil)
            XCTAssertNotNil(EjectQuestion(first), "ejected without a question")
            XCTAssertEqual(store.cards.map(\.device?.identifier), ["disk9s1"])
            XCTAssertEqual(store.cards.first?.savedPercent, 100, "the second one is compared for itself")
        }
    }

    /// The UUID is the serial number the card was formatted with, and nothing
    /// says that two cards cannot have the same.
    func testTwoCardsWithOneUUIDAreNotTakenForEachOther() async throws {
        let world = World([
            card(saved: false, uuid: "A", arrival: 1),
            card(saved: true, "disk9s1", uuid: "A", arrival: 1),
        ])
        await world.change("disk9s1") { $0.device.mountPoint = "/Volumes/Untitled 1" }
        let store = await makeStore(world)
        await world.change(slot) { $0.device.mountPoint = nil }
        await store.refresh(.diskWatcher)

        let first = try XCTUnwrap(store.panelDevices.first { $0.id == slot })
        XCTAssertEqual(first.zone, .unmounted)
        XCTAssertEqual(first.card?.figures?.savedPercent, 40)
        XCTAssertNotNil(EjectQuestion(first), "ejected without a question")
    }

    /// What stays in the reader stays known, though a listing can come before
    /// DiskArbitration has said which disk it is.
    func testACardThatStaysKeepsWhatIsKnownOfIt() async throws {
        let world = World([card(saved: true, uuid: nil, arrival: 1)])
        await world.change(slot) { $0.device.arrival = nil }
        let store = await makeStore(world)
        await takeTheBackupAway(from: store)

        for (uuid, arrival) in [("A", 1), (nil, 1), ("A", 1)] as [(String?, Int)] {
            await world.change(slot) {
                $0.device.volumeUUID = uuid
                $0.device.arrival = arrival
            }
            await store.refresh(.diskWatcher)
            let card = try XCTUnwrap(store.cards.first)
            XCTAssertEqual(card.state, BackupState(report: BarStoreGlyphTests.backedUp))
            XCTAssertEqual(card.savedPercent, 100)
        }
    }

    // MARK: What it was compared with

    /// Opening the panel starts a comparison, and Unmount on the backup disk is
    /// one click away. What fujimm does not find there any more is not missing.
    func testAComparisonThatLostTheBackupDiskSaysNothing() async throws {
        for isKnown in [true, false] {
            let world = World([card(saved: true, uuid: "A", arrival: 1)])
            if !isKnown { await world.holdReports() }
            let store = BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
            store.destination = folder
            if isKnown {
                await store.refresh(.launch)
                await world.holdReports()
            }
            let reports = await world.reports
            let comparing = Task { await store.refresh(.panel) }
            await until("the card is being compared") { await world.reports == reports + 1 }

            store.readDestination = { _ in nil }
            await world.change(slot) { $0.dryRun = Self.missing }
            await world.releaseReports()
            await comparing.value
            for _ in 1...2 {
                XCTAssertEqual(store.cards.first?.savedPercent, isKnown ? 100 : nil)
                await store.refresh(.workspace)
            }
            if !isKnown { try assertNothingIsPromised(store, "a card that was never compared") }

            await world.change(slot) { $0.device.mountPoint = nil }
            await store.refresh(.diskWatcher)
            let unmounted = try XCTUnwrap(store.panelDevices.first)
            XCTAssertEqual(unmounted.card?.figures?.savedPercent, isKnown ? 100 : nil)
            XCTAssertEqual(EjectQuestion(unmounted) == nil, isKnown)
        }
    }

    /// The same with the card: it left while fujimm was reading it, asked by
    /// the panel or by something else.
    func testAComparisonThatLostTheCardSaysNothing() async throws {
        for byThePanel in [true, false] {
            let world = World([card(saved: true, uuid: "A", arrival: 1)])
            let store = await makeStore(world)
            await world.holdReports()
            let comparing = Task { await store.refresh(.panel) }
            await until("the card is being compared") { await world.reports == 2 }

            store.isStillMounted = { _ in false }
            await world.change(slot) { $0.dryRun = Self.missing }
            if byThePanel {
                await world.holdDisks()
                store.unmount(try XCTUnwrap(store.panelDevices.first))
            }
            await world.releaseReports()
            await comparing.value
            if byThePanel {
                await world.releaseDisks()
            } else {
                await world.change(slot) { $0.device.mountPoint = nil }
                await store.refresh(.diskWatcher)
            }
            await until("unmounted") { store.panelDevices.first?.zone == .unmounted }
            XCTAssertEqual(store.panelDevices.first?.card?.figures?.savedPercent, 100, "by the panel: \(byThePanel)")
        }
    }

    /// Unmount is one click away from the check that follows an import, too, and
    /// macOS takes a moment. A check that ends before the card has gone has read
    /// all of it: what it says is what is known, better or worse.
    func testAComparisonTheCardStayedForIsRemembered() async throws {
        for (wasSaved, says) in [(false, BarStoreGlyphTests.backedUp), (true, BarStoreGlyphTests.partial)] {
            let world = World([card(saved: wasSaved, uuid: "A", arrival: 1)])
            let store = await makeStore(world)
            await world.holdReports()
            let comparing = Task { await store.refresh(.panel) }
            await until("the card is being compared") { await world.reports == 2 }

            await world.holdDisks()
            store.unmount(try XCTUnwrap(store.panelDevices.first))
            await world.change(slot) { $0.dryRun = says }
            await world.releaseReports()
            await comparing.value
            await world.releaseDisks()
            await until("unmounted") { store.panelDevices.first?.zone == .unmounted }
            let tile = try XCTUnwrap(store.panelDevices.first)
            XCTAssertEqual(tile.card?.figures, CardFigures(report: says))
            XCTAssertEqual(EjectQuestion(tile) != nil, wasSaved, "it asks about what is missing now")
        }
    }

    func testACardIsMountedWhereItsVolumeIs() {
        func isMounted(_ path: String) -> Bool {
            CardInfo(path: path, name: "Untitled", fujifilm: true, dcim: path + "/DCIM", capacity: 0, free: 0).isMounted
        }
        XCTAssertTrue(isMounted("/"))
        XCTAssertFalse(isMounted(folder.path), "a folder that stayed behind")
        XCTAssertFalse(isMounted(folder.appendingPathComponent("gone").path))
    }

    /// Another backup folder has none of the photographs until fujimm says
    /// otherwise, and it cannot be asked about a card that is not mounted.
    func testAnotherBackupFolderMakesEveryCardUnknown() async throws {
        let world = World([
            card(saved: true, uuid: "A", arrival: 1),
            card(saved: true, "disk9s1", uuid: "B", arrival: 1),
        ])
        await world.change("disk9s1") { $0.device.mountPoint = "/Volumes/Untitled 1" }
        let store = await makeStore(world)
        await world.change("disk9s1") { $0.device.mountPoint = nil }
        await store.refresh(.diskWatcher)
        XCTAssertEqual(store.panelDevices.map { $0.card?.figures?.savedPercent }, [100, 100])
        XCTAssertEqual(store.panelDevices.compactMap { EjectQuestion($0) }, [])

        store.destination = folder
        XCTAssertEqual(store.panelDevices.map { $0.card?.figures?.savedPercent }, [100, 100], "the folder is the same")

        // Before any refresh: the panel already names the new disk.
        store.destination = folder.appendingPathComponent("Other")
        XCTAssertEqual(store.cards.first?.state, .checking)
        for tile in store.panelDevices {
            XCTAssertNil(tile.card?.figures, tile.id)
            XCTAssertEqual(tile.card?.days, [], tile.id)
            XCTAssertNotNil(EjectQuestion(tile), "\(tile.id): ejected without a question")
        }

        await store.refresh(.settings)
        XCTAssertEqual(store.panelDevices.map { $0.card?.figures?.savedPercent }, [100, nil])
        XCTAssertNotNil(EjectQuestion(try XCTUnwrap(store.panelDevices.last)))
    }

    func testAComparisonWithTheFormerBackupFolderSaysNothing() async throws {
        let world = World([card(saved: true, uuid: "A", arrival: 1)])
        let store = await makeStore(world)
        await world.holdReports()
        let comparing = Task { await store.refresh(.panel) }
        await until("the card is being compared") { await world.reports == 2 }

        store.destination = folder.appendingPathComponent("Other")
        await world.releaseReports()
        await comparing.value
        XCTAssertEqual(store.cards.first?.state, .checking)
        try assertNothingIsPromised(store, "nothing was compared with this folder")
    }

    // MARK: What was asked of it

    /// The question before Eject keeps the tile it was asked about, however
    /// long the answer takes. A menu left open does too.
    func testWhatIsAskedOfACardIsNotDoneToTheNextOne() async throws {
        for (what, before, after) in changes where after.device.identifier == slot {
            let world = World([before])
            let store = await makeStore(world)
            let asked = try XCTUnwrap(store.panelDevices.first, what)
            await world.change(slot) { $0 = after }
            await store.refresh(.diskWatcher)

            var timesShown = 0
            store.showPanel = { timesShown += 1 }
            store.eject(asked)
            store.unmount(asked)
            store.mount(asked) { store.startImport($0.id) }
            XCTAssertEqual(store.pending, [:], what)
            XCTAssertEqual(timesShown, 3, "\(what): the panel shows what is there now")
            await store.refresh(.diskWatcher)
            XCTAssertFalse(store.isImporting, "\(what): Back Up First was about the other card")

            store.eject(try XCTUnwrap(store.panelDevices.first, what))
            XCTAssertEqual(store.pending, [slot: .eject], what)
            await until("\(what) is ejected") { store.panelDevices.isEmpty }
        }
    }

    func testWhyAnUnmountFailedIsNotToldAboutTheNextCard() async throws {
        let world = World([card(saved: true, uuid: "A", arrival: 1)])
        let store = await makeStore(world)
        await world.releaseDisks(refusal: "Volume Untitled on disk4s1 failed to unmount")
        store.unmount(try XCTUnwrap(store.panelDevices.first))
        await until("the reason") { store.problems[slot] != nil }
        await store.refresh(.workspace)
        XCTAssertNotNil(store.problems[slot], "the card is still there, and so is the reason")

        let next = card(saved: false, uuid: "B", arrival: 2)
        await world.change(slot) { $0 = next }
        await store.refresh(.diskWatcher)
        XCTAssertNil(store.problems[slot])
    }

    /// "Back Up First" mounts the card, then copies it: that card.
    func testWhatWasToFollowAMountIsNotDoneToTheNextCard() async throws {
        let world = World([card(saved: false, uuid: "A", arrival: 1, mounted: false)])
        let store = await makeStore(world)
        await world.holdDisks()
        var followed = false
        store.mount(try XCTUnwrap(store.panelDevices.first)) { _ in followed = true }
        await until("macOS was asked") { await world.diskRequests == ["mount disk4s1"] }

        let next = card(saved: false, uuid: "B", arrival: 2)
        await world.change(slot) { $0 = next }
        await store.refresh(.diskWatcher)
        XCTAssertEqual(store.cards.first?.device?.volumeUUID, "B")
        await world.releaseDisks()
        await until("the mount is over") { store.pending.isEmpty }
        await store.refresh(.action)
        XCTAssertFalse(followed)
    }
}
