import XCTest
@testable import FujimmBar

/// BarStore's side of the menu bar glyph, through a world that answers at
/// once: what an import's end leaves on the glyph when the panel is open or
/// not, how long a card reported gone keeps it, and which volumes in "Other
/// volumes" count as cards after an unmount.
@MainActor
final class BarStoreGlyphTests: XCTestCase {

    // MARK: Harness

    /// Cards and disks with no delay, unless the test holds them. An import
    /// ends the way the test says.
    actor World: FujimmEngine, DiskControlling {
        struct Volume: Sendable {
            var device: RemovableDevice
            /// Has a DCIM folder: fujimm lists it while it is mounted.
            var isCard: Bool
            var dryRun: RunSummary
            /// diskutil lists it.
            var isListed = true
        }

        /// What an import was started with.
        struct Import: Hashable, Sendable {
            var card: String
            var destination: String
            var day: String?
        }

        /// What waits for the test to let it through.
        private struct Gate {
            private(set) var isClosed = false
            private var waiting: [CheckedContinuation<Void, Never>] = []

            mutating func close() { isClosed = true }
            mutating func wait(_ continuation: CheckedContinuation<Void, Never>) { waiting.append(continuation) }
            mutating func openToTheFirst() { waiting.removeFirst().resume() }
            mutating func open() {
                isClosed = false
                waiting.forEach { $0.resume() }
                waiting = []
            }
        }

        private var volumes: [Volume]
        /// How each import ends: its summary, or nil for exit 2.
        private let importEnd: RunSummary?
        private(set) var reports = 0
        private(set) var imports: [Import] = []
        /// What was asked of the disks, in order: "unmount disk5s1".
        private(set) var diskRequests: [String] = []
        private var diskGate = Gate()
        private var importGate = Gate()
        private var reportGate = Gate()
        private var refusal: String?

        init(_ volumes: [Volume], importEnd: RunSummary? = nil) {
            self.volumes = volumes
            self.importEnd = importEnd
        }

        func attach(_ volume: Volume) {
            volumes.append(volume)
        }

        /// From now on macOS takes its time: nothing asked of a disk is done
        /// or answered before `releaseDisks`.
        func holdDisks() { diskGate.close() }

        /// - Parameter refusal: what diskutil says when the answer is no.
        func releaseDisks(refusal: String? = nil) {
            self.refusal = refusal
            diskGate.open()
        }

        /// The answer to what was asked first; the rest still waits.
        func refuseTheFirst(_ refusal: String) {
            self.refusal = refusal
            diskGate.openToTheFirst()
        }

        /// From now on an import runs until `releaseImports`.
        func holdImports() { importGate.close() }
        func releaseImports() { importGate.open() }

        func holdReports() { reportGate.close() }
        func releaseReports() { reportGate.open() }

        /// What macOS or Finder does to a volume without being asked by the app.
        func change(_ target: String, _ body: @Sendable (inout Volume) -> Void) {
            guard let i = index(target) else { return }
            body(&volumes[i])
        }

        func listCards() async throws -> [CardInfo] {
            volumes.filter { $0.isCard && $0.device.isMounted }.map { v in
                let path = v.device.mountPoint!
                return CardInfo(path: path, name: v.device.name, fujifilm: true, dcim: path + "/DCIM",
                                capacity: v.device.totalSize, free: 0)
            }
        }

        func report(for card: CardInfo, destination: URL, deep: Bool) async throws -> RunSummary {
            reports += 1
            if reportGate.isClosed { await withCheckedContinuation { reportGate.wait($0) } }
            guard let volume = volumes.first(where: { $0.device.mountPoint == card.path }) else {
                throw EngineError.cli(status: 2, message: "not a readable folder: \(card.path)")
            }
            return volume.dryRun
        }

        nonisolated func importCard(_ card: CardInfo, destination: URL, options: ImportOptions) -> ImportRun {
            ImportRun { report in
                await self.run(Import(card: card.path, destination: destination.path, day: options.day))
                guard let summary = self.importEnd else {
                    throw EngineError.cli(status: 2, message: "Not enough space on the destination.")
                }
                report(.finished(summary))
            }
        }

        private func run(_ started: Import) async {
            imports.append(started)
            if importGate.isClosed { await withCheckedContinuation { importGate.wait($0) } }
        }

        func removableVolumes() async throws -> [RemovableDevice] {
            volumes.filter(\.isListed).map(\.device)
        }

        func mount(_ target: String) async throws {
            try await ask("mount", target)
            guard let i = index(target) else { throw EngineError.diskutil("no disk \(target)") }
            volumes[i].device.mountPoint = "/Volumes/\(volumes[i].device.name)"
        }

        func unmount(_ target: String) async throws {
            try await ask("unmount", target)
            guard let i = index(target) else { throw EngineError.diskutil("no disk \(target)") }
            volumes[i].device.mountPoint = nil
        }

        func eject(_ target: String) async throws {
            try await ask("eject", target)
            guard let i = index(target) else { throw EngineError.diskutil("no disk \(target)") }
            volumes.remove(at: i)
        }

        private func ask(_ what: String, _ target: String) async throws {
            diskRequests.append("\(what) \(target)")
            if diskGate.isClosed { await withCheckedContinuation { diskGate.wait($0) } }
            if let refusal { throw EngineError.diskutil(refusal) }
        }

        private func index(_ target: String) -> Int? {
            volumes.firstIndex { $0.device.identifier == target || $0.device.mountPoint == target }
        }
    }

    /// Six files on the card, four of them already backed up.
    static let partial = RunSummary(
        schemaVersion: 1, status: "ok", dryRun: true, scanned: 10, renamed: 0, skipped: 4, planned: 6,
        plannedBytes: 600
    )
    static let backedUp = RunSummary(
        schemaVersion: 1, status: "ok", dryRun: true, scanned: 10, renamed: 0, skipped: 10, planned: 0,
        plannedBytes: 0
    )

    static func volume(_ name: String, _ identifier: String, card: Bool, mounted: Bool = true,
                       dryRun: RunSummary = backedUp, uuid: String? = nil) -> World.Volume {
        World.Volume(
            device: RemovableDevice(identifier: identifier, name: name, mountPoint: mounted ? "/Volumes/\(name)" : nil,
                                    totalSize: 64_000_000_000, busProtocol: "USB", volumeUUID: uuid),
            isCard: card, dryRun: dryRun
        )
    }

    private func store(_ world: World) -> BarStore {
        BarStore(engine: world, disks: world, isLive: false, engineDescription: "test")
    }

    /// Polls, since the store's actions run in tasks of their own.
    private func wait(
        _ what: String, file: StaticString = #filePath, line: UInt = #line, until condition: () async -> Bool
    ) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("timed out waiting for \(what)", file: file, line: line)
    }

    // MARK: Sticky outcomes and the open panel

    /// An import that fails or ends incomplete while the panel is open has
    /// been seen: the glyph shows it over the dry run that follows, then the
    /// card's own state. With the panel closed it stays until the panel opens.
    func testAnOutcomeThatArrivesWhileThePanelIsOpenLastsUntilTheNextDryRun() async throws {
        let ends: [(RunSummary?, GlyphState)] = [(nil, .error), (RunSummary(schemaVersion: 1, status: "partial"), .incomplete)]
        for (end, outcome) in ends {
            for panelOpen in [false, true] {
                let label = "\(outcome.name), panel \(panelOpen ? "open" : "closed")"
                let world = World([Self.volume("A", "disk5s1", card: true, dryRun: Self.partial)], importEnd: end)
                let store = store(world)
                store.isPanelOpen = { panelOpen }
                await store.refresh(.launch)
                XCTAssertEqual(store.glyphSummary.state, .toBackUp, label)
                let card = try XCTUnwrap(store.cards.first)

                store.startImport(card.id)
                // The dry run after the import has answered: only it puts the
                // card back from checking to its own state.
                try await wait("the dry run after the import, \(label)") {
                    let reports = await world.reports
                    return reports >= 2 && !store.isImporting && store.cards.first?.state == BackupState(report: Self.partial)
                }
                XCTAssertEqual(store.glyphSummary.state, panelOpen ? .toBackUp : outcome, label)

                guard !panelOpen else { continue }
                // Closed: the user sees it when the panel opens, and the
                // panel's own refresh lets it go.
                store.panelDidAppear()
                try await wait("the panel's refresh, \(label)") { store.glyphSummary.state == .toBackUp }
            }
        }
    }

    /// DiskArbitration reports a card gone before the refresh that drops it
    /// from the list. Until that refresh the glyph keeps the failed import
    /// on the card, so the card leaves from `error` and not from its dry
    /// run's state.
    func testACardReportedGoneKeepsItsOutcomeUntilTheListDropsIt() async throws {
        let world = World([Self.volume("A", "disk5s1", card: true, dryRun: Self.partial, uuid: "UUID-A")])
        let store = store(world)
        await store.refresh(.launch)
        let card = try XCTUnwrap(store.cards.first)
        XCTAssertEqual(card.glyphKey, "UUID-A")
        store.startImport(card.id)
        try await wait("the dry run after the failed import") {
            let reports = await world.reports
            return reports >= 2 && !store.isImporting && store.cards.first?.state == BackupState(report: Self.partial)
        }
        XCTAssertEqual(store.glyphSummary.state, .error)

        // Pulled out: DiskArbitration says so at once, and a refresh that
        // listed the card before it went still lists it.
        store.volumeGone("UUID-A")
        XCTAssertEqual(store.glyphSummary.state, .error, "the card is still listed")
        await store.refresh(.workspace)
        XCTAssertEqual(store.glyphSummary.state, .error, "still listed by a refresh that started before")

        try await world.eject("disk5s1")
        await store.refresh(.diskWatcher)
        XCTAssertEqual(store.glyphSummary, .noCard)
        XCTAssertNil(store.glyphOutcomes.state(for: "UUID-A"))
    }

    // MARK: Not mounted

    /// A card in a USB reader the user unmounts from the panel is still a
    /// card; the backup disk unmounted is not; a disk never seen mounted is
    /// no card next to a mounted one.
    func testOtherVolumesCountAsCardsOnlyWhenThePanelCallsThemCards() async throws {
        let world = World([
            Self.volume("A", "disk5s1", card: true),
            Self.volume("T7", "disk6s1", card: false),
            Self.volume("B", "disk7s1", card: true),
        ])
        let store = store(world)
        await store.refresh(.launch)
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .copied, count: 2))
        XCTAssertEqual(store.otherDevices.map(\.name), ["T7"])

        // Card A unmounted from the panel: a card waiting to be mounted.
        let a = try XCTUnwrap(store.cards.first { $0.info.name == "A" })
        store.unmount(a)
        try await wait("A unmounted") { store.otherDevices.contains { $0.name == "A" } }
        let waitingA = try XCTUnwrap(store.otherDevices.first { $0.name == "A" })
        XCTAssertEqual(store.role(of: waitingA), .card)
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .notMounted, count: 2))

        // The backup disk unmounted too: not a card, so it changes nothing.
        let t7 = try XCTUnwrap(store.otherDevices.first { $0.name == "T7" })
        store.unmount(t7)
        try await wait("T7 unmounted") { store.otherDevices.contains { $0.name == "T7" && !$0.isMounted } }
        XCTAssertEqual(store.role(of: try XCTUnwrap(store.otherDevices.first { $0.name == "T7" })), .notACard)
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .notMounted, count: 2))

        // A ejected: B alone, the unmounted backup disk beside it is no card.
        store.eject(waitingA)
        try await wait("A ejected") { !store.otherDevices.contains { $0.name == "A" } }
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .copied, count: 1))

        // A disk attached unmounted, never seen mounted: cannot be told from
        // a card, and B is there, so it does not count.
        await world.attach(Self.volume("NO NAME", "disk9s1", card: true, mounted: false))
        await store.refresh(.action)
        let unknown = try XCTUnwrap(store.otherDevices.first { $0.name == "NO NAME" })
        XCTAssertEqual(store.role(of: unknown), .unknown)
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .copied, count: 1))

        // B unmounted: the known card is what the glyph shows, as one card.
        let b = try XCTUnwrap(store.cards.first)
        store.unmount(b)
        try await wait("B unmounted") { store.cards.isEmpty }
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .notMounted, count: 1))

        // B ejected: only the unknown disk is left, and it stands in.
        store.eject(try XCTUnwrap(store.otherDevices.first { $0.name == "B" }))
        try await wait("B ejected") { !store.otherDevices.contains { $0.name == "B" } }
        XCTAssertEqual(store.glyphSummary, GlyphSummary(state: .notMounted, count: 1, detail: .standIn))

        // Mounted, it turns out to be a card: from here on the panel knows.
        store.mount(unknown)
        try await wait("NO NAME mounted") { !store.cards.isEmpty }
        XCTAssertEqual(store.glyphSummary.count, 1)
    }
}
