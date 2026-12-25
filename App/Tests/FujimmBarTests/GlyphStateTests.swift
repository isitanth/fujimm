import XCTest
@testable import FujimmBar

/// The menu bar glyph's values, against the brief's tables
/// (design/icon/carte-v2/brief/states.md): which state a card shows, which
/// one wins among several, which event a change plays, what a run of
/// changes draws, what the glyph keeps of an import's end, and the words.
final class GlyphStateTests: XCTestCase {

    // MARK: Fixtures

    private func card(
        _ name: String = "Untitled",
        state: BackupState,
        uuid: String? = nil
    ) -> CardItem {
        let info = CardInfo(
            path: "/Volumes/\(name)", name: name, fujifilm: true,
            dcim: "/Volumes/\(name)/DCIM", capacity: 64_000_000_000, free: 60_000_000_000
        )
        let device = RemovableDevice(
            identifier: "disk6s1", name: name, mountPoint: info.path,
            totalSize: 64_000_000_000, busProtocol: "Secure Digital", volumeUUID: uuid
        )
        return CardItem(info: info, device: device, state: state, days: [])
    }

    private func device(
        _ name: String, mounted: Bool, bus: String = "USB", identifier: String = "disk7s1", uuid: String? = nil
    ) -> RemovableDevice {
        RemovableDevice(
            identifier: identifier, name: name, mountPoint: mounted ? "/Volumes/\(name)" : nil,
            totalSize: 1_000_000_000_000, busProtocol: bus, volumeUUID: uuid
        )
    }

    /// A device in the built-in reader, not mounted: a card waiting to be
    /// mounted even before the app has seen it mounted.
    private func slot(_ name: String = "NO NAME", identifier: String = "disk8s1") -> RemovableDevice {
        device(name, mounted: false, bus: "Secure Digital", identifier: identifier)
    }

    private func importing(_ fraction: Double) -> BackupState {
        .importing(ImportProgress(
            index: 1, total: 10, file: "x", bytesDone: Int64(fraction * 1000), bytesTotal: 1000,
            bytesPerSecond: 1, eta: nil
        ))
    }

    private func summary(
        _ cards: [CardItem], _ devices: [RemovableDevice] = [],
        outcomes: GlyphOutcomes = GlyphOutcomes(), volumes: KnownVolumes = KnownVolumes()
    ) -> GlyphSummary {
        GlyphSummary(cards: cards, devices: devices, outcomes: outcomes, volumes: volumes)
    }

    private let allStates: [GlyphState] = [
        .noCard, .notMounted, .checking, .toBackUp, .copying(step: 4),
        .copied, .empty, .incomplete, .error,
    ]

    // MARK: States

    func testEveryStateHasTheContractsNameAndStill() {
        XCTAssertEqual(allStates.map(\.name), GlyphLibrary.states)
        XCTAssertEqual(GlyphState.copying(step: 4).key, "copying@p040")
        XCTAssertEqual(GlyphState.copying(step: 10).key, "copying@p100")
        XCTAssertEqual(GlyphState.toBackUp.key, "to-back-up")
    }

    func testBackupStateMapsOneToOne() {
        XCTAssertEqual(GlyphState(.unknown), .checking)
        XCTAssertEqual(GlyphState(.checking), .checking)
        XCTAssertEqual(GlyphState(.notBackedUp(files: 3, bytes: 9)), .toBackUp)
        XCTAssertEqual(GlyphState(.partial(done: 1, total: 3, remainingBytes: 9)), .toBackUp)
        XCTAssertEqual(GlyphState(.backedUp(files: 3)), .copied)
        XCTAssertEqual(GlyphState(.empty), .empty)
        XCTAssertEqual(GlyphState(.failed("no")), .error)
        XCTAssertEqual(GlyphState(importing(0.47)), .copying(step: 4))
    }

    /// MR9: rounded down, so 100 % shows only when the copy is complete.
    func testCopyingRoundsDownToATenPercentStep() {
        XCTAssertEqual(GlyphState.copying(fraction: 0), .copying(step: 0))
        XCTAssertEqual(GlyphState.copying(fraction: 0.099), .copying(step: 0))
        XCTAssertEqual(GlyphState.copying(fraction: 0.3), .copying(step: 3))
        XCTAssertEqual(GlyphState.copying(fraction: 0.999), .copying(step: 9))
        XCTAssertEqual(GlyphState.copying(fraction: 1), .copying(step: 10))
        XCTAssertEqual(GlyphState.copying(fraction: 7), .copying(step: 10))
        XCTAssertEqual(GlyphState.copying(fraction: -1), .copying(step: 0))
        XCTAssertEqual(GlyphState.copying(fraction: .nan), .copying(step: 0))
        XCTAssertEqual(GlyphState(importing(0.999)), .copying(step: 9))
    }

    // MARK: Summary

    func testNothingIsNoCard() {
        XCTAssertEqual(summary([]), GlyphSummary(state: .noCard, count: 0))
        // A mounted disk that is not a card (the backup drive) is nothing.
        XCTAssertEqual(summary([], [device("Samsung T7", mounted: true)]), .noCard)
    }

    func testOneCardShowsItsOwnState() {
        XCTAssertEqual(summary([card(state: .backedUp(files: 3))]), GlyphSummary(state: .copied, count: 1))
        XCTAssertEqual(summary([card(state: importing(0.4))]).state, .copying(step: 4))
    }

    func testACardWaitingToBeMountedIsACardNotMounted() {
        XCTAssertEqual(summary([], [slot()]), GlyphSummary(state: .notMounted, count: 1))
        XCTAssertEqual(summary([], [slot("A", identifier: "disk8s1"), slot("B", identifier: "disk9s1")]),
                       GlyphSummary(state: .notMounted, count: 2))
    }

    // MARK: Not mounted: what counts as a card

    /// The panel's own memory: a USB card the user unmounted is still a card,
    /// the backup disk the user unmounted is still not one, an SD slot holds
    /// cards, and anything else is unknown until it mounts.
    func testAVolumeIsWhatFujimmListedTheLastTimeItWasMounted() {
        let reader = device("NO NAME", mounted: true, identifier: "disk5s1", uuid: "CARD")
        let backup = device("Samsung T7", mounted: true, identifier: "disk6s1", uuid: "DISK")
        let listed = CardItem(
            info: CardInfo(path: "/Volumes/NO NAME", name: "NO NAME", fujifilm: true, dcim: "/Volumes/NO NAME/DCIM",
                           capacity: 1, free: 1),
            device: reader, state: .checking, days: []
        )
        var volumes = KnownVolumes()
        volumes.update(cards: [listed], devices: [reader, backup])
        XCTAssertEqual(volumes.role(of: reader), .card)
        XCTAssertEqual(volumes.role(of: backup), .notACard)

        // Both unmounted from the panel: same volumes, no mount point.
        var unmountedReader = reader, unmountedBackup = backup
        unmountedReader.mountPoint = nil
        unmountedBackup.mountPoint = nil
        volumes.update(cards: [], devices: [unmountedReader, unmountedBackup])
        XCTAssertEqual(volumes.role(of: unmountedReader), .card)
        XCTAssertEqual(volumes.role(of: unmountedBackup), .notACard)

        // Never seen mounted: the SD slot holds cards, USB could be anything.
        XCTAssertEqual(volumes.role(of: slot()), .card)
        XCTAssertEqual(volumes.role(of: device("Stick", mounted: false, identifier: "disk9s1")), .unknown)

        // Gone, then back: forgotten, so unknown again until it mounts.
        volumes.update(cards: [], devices: [unmountedBackup])
        XCTAssertEqual(volumes.role(of: unmountedReader), .unknown)
        XCTAssertEqual(volumes.role(of: unmountedBackup), .notACard)
    }

    /// Known by its volume UUID when it has one, by its BSD identifier
    /// otherwise: a UUID reported only while mounted still finds the card,
    /// and another disk given the same identifier is not taken for it.
    func testAVolumeIsKnownByItsUUIDThenItsIdentifier() {
        let mounted = device("NO NAME", mounted: true, identifier: "disk5s1", uuid: "CARD")
        let listed = CardItem(
            info: CardInfo(path: "/Volumes/NO NAME", name: "NO NAME", fujifilm: true, dcim: "/Volumes/NO NAME/DCIM",
                           capacity: 1, free: 1),
            device: mounted, state: .checking, days: []
        )
        var volumes = KnownVolumes()
        volumes.update(cards: [listed], devices: [mounted])

        let withoutUUID = device("NO NAME", mounted: false, identifier: "disk5s1")
        volumes.update(cards: [], devices: [withoutUUID])
        XCTAssertEqual(volumes.role(of: withoutUUID), .card)

        let anotherDisk = device("Samsung T7", mounted: false, identifier: "disk5s1", uuid: "DISK")
        XCTAssertEqual(volumes.role(of: anotherDisk), .unknown)
    }

    /// The last time it was mounted wins: a card reformatted in the Mac
    /// (no DCIM any more) is no longer one.
    func testTheLastMountDecides() {
        var stick = device("X", mounted: true, identifier: "disk5s1")
        let item = CardItem(
            info: CardInfo(path: "/Volumes/X", name: "X", fujifilm: true, dcim: "/Volumes/X/DCIM", capacity: 1, free: 1),
            device: stick, state: .checking, days: []
        )
        var volumes = KnownVolumes()
        volumes.update(cards: [item], devices: [stick])
        volumes.update(cards: [], devices: [stick])
        stick.mountPoint = nil
        XCTAssertEqual(volumes.role(of: stick), .notACard)
        // An SD card the app saw mounted as something else is not a card
        // because it sits in the slot.
        var sd = device("NOTES", mounted: true, bus: "Secure Digital", identifier: "disk8s1")
        volumes.update(cards: [], devices: [sd])
        sd.mountPoint = nil
        XCTAssertEqual(volumes.role(of: sd), .notACard)
    }

    /// A known card waiting to be mounted counts like any card; a backup
    /// disk left unmounted does not count at all.
    func testOnlyAVolumeThePanelCallsACardCountsAsOne() {
        let copied = card(state: .backedUp(files: 1))
        var usbCard = device("NO NAME", mounted: false, identifier: "disk5s1", uuid: "CARD")
        var backup = device("Samsung T7", mounted: false, identifier: "disk6s1", uuid: "DISK")
        var volumes = KnownVolumes()
        usbCard.mountPoint = "/Volumes/NO NAME"
        backup.mountPoint = "/Volumes/Samsung T7"
        let listed = CardItem(
            info: CardInfo(path: "/Volumes/NO NAME", name: "NO NAME", fujifilm: true, dcim: "/Volumes/NO NAME/DCIM",
                           capacity: 1, free: 1),
            device: usbCard, state: .checking, days: []
        )
        volumes.update(cards: [listed], devices: [usbCard, backup])
        usbCard.mountPoint = nil
        backup.mountPoint = nil

        XCTAssertEqual(summary([copied], [usbCard, backup], volumes: volumes), GlyphSummary(state: .notMounted, count: 2))
        XCTAssertEqual(summary([copied], [backup], volumes: volumes), GlyphSummary(state: .copied, count: 1))
        XCTAssertEqual(summary([], [backup], volumes: volumes), .noCard, "a disk known not to be a card is no card")
    }

    /// A device the app cannot tell from a card (on USB, never seen
    /// mounted) says not-mounted when there is no card, as one, and nothing
    /// at all next to a card: it neither hides the card's state nor turns
    /// the event animations off.
    func testADeviceThatCannotBeToldFromACardStandsInOnlyForNoCard() {
        let unknown = device("Samsung T7", mounted: false, identifier: "disk6s1")
        let other = device("Stick", mounted: false, identifier: "disk9s1")

        let standIn = GlyphSummary(state: .notMounted, count: 1, detail: .standIn)
        XCTAssertEqual(summary([], [unknown]), standIn)
        XCTAssertTrue(standIn.isStandIn)
        XCTAssertEqual(summary([], [unknown, other]), standIn, "never two cards")
        for state: BackupState in [.backedUp(files: 1), .empty, .checking] {
            let mounted = card(state: state)
            XCTAssertEqual(summary([mounted], [unknown]), GlyphSummary(state: GlyphState(state), count: 1), "\(state)")
        }
        // Next to a card waiting in the slot, it adds nothing either, and the
        // card is no stand-in.
        XCTAssertEqual(summary([], [slot(), unknown]), GlyphSummary(state: .notMounted, count: 1))
        XCTAssertFalse(summary([], [slot(), unknown]).isStandIn)
    }

    /// The brief's order: copying, error, incomplete, to-back-up, checking,
    /// not-mounted, copied, empty, no-card.
    func testSeveralShowTheMostUrgent() {
        let order: [BackupState] = [
            importing(0.2), .failed("x"), .notBackedUp(files: 1, bytes: 1), .checking, .backedUp(files: 1), .empty,
        ]
        for (i, winner) in order.enumerated() {
            for loser in order.dropFirst(i + 1) {
                let s = summary([card("A", state: loser), card("B", state: winner)])
                XCTAssertEqual(s.state, GlyphState(winner), "\(winner) over \(loser)")
                XCTAssertEqual(s.count, 2)
            }
        }
        // A card waiting to be mounted: after checking, before copied.
        XCTAssertEqual(summary([card(state: .checking)], [slot()]).state, .checking)
        let unmounted = summary([card(state: .backedUp(files: 1))], [slot()])
        XCTAssertEqual(unmounted, GlyphSummary(state: .notMounted, count: 2))
        // Incomplete, from a kept outcome, sits between error and to-back-up.
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.incomplete(RunSummary(status: "partial")), card: "/Volumes/A")
        let kept = summary([card("A", state: .backedUp(files: 1)), card("B", state: .notBackedUp(files: 1, bytes: 1))], outcomes: outcomes)
        XCTAssertEqual(kept.state, .incomplete)
        let withError = summary([card("A", state: .backedUp(files: 1)), card("C", state: .failed("x"))], outcomes: outcomes)
        XCTAssertEqual(withError.state, .error)
        XCTAssertEqual(GlyphState.urgencyOrder, [
            "copying", "error", "incomplete", "to-back-up", "checking", "not-mounted", "copied", "empty", "no-card",
        ])
    }

    func testTheSummaryKeepsWhatTheWordsNeed() {
        XCTAssertEqual(summary([card(state: .partial(done: 1, total: 3, remainingBytes: 9))]).detail, .partlyBackedUp)
        XCTAssertEqual(summary([card(state: .notBackedUp(files: 3, bytes: 9))]).detail, .none)
        XCTAssertEqual(summary([card(state: .failed("unreadable"))]).detail, .checkFailed)
    }

    // MARK: Outcomes

    func testAnImportsEndShowsAtOnceOverTheDryRunThatFollows() {
        let key = "UUID-1"
        let checking = card(state: .checking, uuid: key)
        let cases: [(ImportOutcome, GlyphState)] = [
            (.finished(RunSummary(status: "ok")), .copied),
            (.incomplete(RunSummary(status: "partial")), .incomplete),
            (.interrupted, .incomplete),
            (.failed("no space"), .error),
            (.stopped, .toBackUp),
        ]
        for (outcome, expected) in cases {
            var outcomes = GlyphOutcomes()
            outcomes.importEnded(outcome, card: key)
            XCTAssertEqual(summary([checking], outcomes: outcomes).state, expected, "\(outcome)")
        }
    }

    func testCopiedAndStoppedGiveWayToTheDryRun() {
        for outcome in [ImportOutcome.finished(RunSummary(status: "ok")), .stopped] {
            var outcomes = GlyphOutcomes()
            outcomes.importEnded(outcome, card: "K")
            outcomes.cardSettled("K")
            XCTAssertNil(outcomes.state(for: "K"), "\(outcome)")
        }
    }

    func testIncompleteAndErrorStayUntilThePanelOpens() {
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.failed("no space"), card: "K")
        outcomes.cardSettled("K")
        XCTAssertEqual(outcomes.state(for: "K"), .error, "a dry run alone does not clear it")
        outcomes.panelOpened()
        XCTAssertEqual(outcomes.state(for: "K"), .error, "held until the next dry run answers")
        outcomes.cardSettled("K")
        XCTAssertNil(outcomes.state(for: "K"))
    }

    /// An import that ends while the panel is open has been seen: its
    /// outcome lasts until the card's next dry run answers, as finished does.
    func testAnOutcomeThatEndsWhileThePanelIsOpenGivesWayToTheDryRun() {
        for outcome in [ImportOutcome.incomplete(RunSummary(status: "partial")), .interrupted, .failed("no space")] {
            var outcomes = GlyphOutcomes()
            outcomes.importEnded(outcome, card: "K", seen: true)
            XCTAssertNotNil(outcomes.state(for: "K"), "shown at once over the dry run's checking: \(outcome)")
            outcomes.cardSettled("K")
            XCTAssertNil(outcomes.state(for: "K"), "\(outcome)")
        }
        // Seen or not changes nothing for what never stays.
        for outcome in [ImportOutcome.finished(RunSummary(status: "ok")), .stopped] {
            var outcomes = GlyphOutcomes()
            outcomes.importEnded(outcome, card: "K", seen: true)
            outcomes.cardSettled("K")
            XCTAssertNil(outcomes.state(for: "K"), "\(outcome)")
        }
    }

    func testIncompleteAndErrorGoWithANewImportOrTheCard() {
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.interrupted, card: "A")
        outcomes.importEnded(.failed("x"), card: "B")
        outcomes.importEnded(.failed("x"), card: "C")
        outcomes.importStarted(card: "A")
        outcomes.keep(only: ["C"])
        XCTAssertNil(outcomes.state(for: "A"))
        XCTAssertNil(outcomes.state(for: "B"), "B is no longer listed")
        XCTAssertEqual(outcomes.state(for: "C"), .error)
        outcomes.keep(only: ["D"])
        XCTAssertNil(outcomes.state(for: "C"))
    }

    /// DiskArbitration reports a card gone before the refresh that drops it
    /// from the list: until then the glyph keeps the outcome, so the card
    /// leaves from it and not from its dry run's state.
    func testACardThatLeftKeepsItsOutcomeUntilTheListingDropsIt() {
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.failed("no space"), card: "U")
        outcomes.cardLeft("U")
        let partial = card(state: .partial(done: 1, total: 3, remainingBytes: 9), uuid: "U")
        XCTAssertEqual(summary([partial], outcomes: outcomes).state, .error, "still listed")

        // A refresh that listed it before it left: it stays.
        outcomes.keep(only: ["U"], attached: [])
        XCTAssertEqual(outcomes.state(for: "U"), .error)
        // The next one no longer lists it.
        outcomes.keep(only: [], attached: [])
        XCTAssertNil(outcomes.state(for: "U"))
    }

    /// A card pulled out and put back before a refresh lists it as gone is
    /// a card that left: its outcome went with it.
    func testACardThatLeftAndCameBackStartsAfresh() {
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.failed("no space"), card: "U")
        outcomes.importEnded(.failed("no space"), card: "V")
        outcomes.cardLeft("U")
        outcomes.keep(only: ["U", "V"], attached: ["U", "V"])
        XCTAssertNil(outcomes.state(for: "U"))
        XCTAssertEqual(outcomes.state(for: "V"), .error, "a card that never left keeps it")
    }

    func testAnImportRunningHidesAKeptOutcome() {
        var outcomes = GlyphOutcomes()
        outcomes.importEnded(.failed("x"), card: "/Volumes/Untitled")
        XCTAssertEqual(summary([card(state: importing(0))], outcomes: outcomes).state, .copying(step: 0))
    }

    func testOutcomesAreKeyedByVolumeUUIDThenPath() {
        XCTAssertEqual(card(state: .checking, uuid: "U").glyphKey, "U")
        XCTAssertEqual(card(state: .checking).glyphKey, "/Volumes/Untitled")
    }

    // MARK: Events

    /// The brief's table, every pair of states.
    func testTheEventBetweenTwoStatesIsTheBriefsTable() {
        func expected(_ from: GlyphState, _ to: GlyphState) -> GlyphEvent? {
            if from == to || (from.isCopying && to.isCopying) { return nil }
            switch (from, to) {
            case (_, .error): return .error
            case (.noCard, .checking): return .insert
            case (.notMounted, .checking): return .mount
            case (.noCard, .notMounted): return nil
            case (_, .notMounted): return .unmount
            case (_, .noCard): return .eject
            case (.toBackUp, .copying), (.incomplete, .copying), (.error, .copying): return .copyStart
            case (.copying, .copied): return .done
            case (.copying, .incomplete): return .incomplete
            case (.copying, .toBackUp): return .stop
            default: return nil
            }
        }
        var events = 0
        for from in allStates {
            for to in allStates + [.copying(step: 0), .copying(step: 10)] {
                XCTAssertEqual(GlyphEvent.between(from, to), expected(from, to), "\(from) to \(to)")
                if GlyphEvent.between(from, to) != nil { events += 1 }
            }
        }
        XCTAssertGreaterThan(events, 30)

        // Spelled out, the rows of the table.
        XCTAssertEqual(GlyphEvent.between(.noCard, .checking), .insert)
        XCTAssertEqual(GlyphEvent.between(.notMounted, .checking), .mount)
        XCTAssertEqual(GlyphEvent.between(.copied, .notMounted), .unmount)
        XCTAssertEqual(GlyphEvent.between(.checking, .notMounted), .unmount)
        XCTAssertEqual(GlyphEvent.between(.notMounted, .noCard), .eject)
        XCTAssertEqual(GlyphEvent.between(.copying(step: 3), .noCard), .eject)
        XCTAssertEqual(GlyphEvent.between(.toBackUp, .copying(step: 0)), .copyStart)
        XCTAssertEqual(GlyphEvent.between(.incomplete, .copying(step: 0)), .copyStart)
        XCTAssertEqual(GlyphEvent.between(.error, .copying(step: 0)), .copyStart)
        XCTAssertEqual(GlyphEvent.between(.copying(step: 10), .copied), .done)
        XCTAssertEqual(GlyphEvent.between(.copying(step: 6), .incomplete), .incomplete)
        XCTAssertEqual(GlyphEvent.between(.checking, .error), .error)
        XCTAssertEqual(GlyphEvent.between(.noCard, .error), .error)
        XCTAssertEqual(GlyphEvent.between(.copying(step: 3), .toBackUp), .stop)
        // No animation of their own.
        XCTAssertNil(GlyphEvent.between(.checking, .toBackUp))
        XCTAssertNil(GlyphEvent.between(.checking, .copied))
        XCTAssertNil(GlyphEvent.between(.copied, .checking))
        XCTAssertNil(GlyphEvent.between(.copying(step: 3), .copying(step: 4)))
        XCTAssertNil(GlyphEvent.between(.copied, .toBackUp))
        XCTAssertNil(GlyphEvent.between(.error, .error))
    }

    /// The stand-in (a volume that may not be a card) plays only what is
    /// certain: a known card giving way to it has left, and it giving way
    /// to no card is a plain switch. Everything else is the brief's table.
    func testTheStandInPlaysOnlyWhatIsCertain() {
        for from in allStates where from.hasCard {
            XCTAssertEqual(GlyphEvent.between(from, .notMounted, standIn: (false, true)), .eject, "\(from) to the stand-in: the card left")
        }
        XCTAssertNil(GlyphEvent.between(.noCard, .notMounted, standIn: (false, true)))
        XCTAssertNil(GlyphEvent.between(.notMounted, .notMounted, standIn: (true, true)))
        XCTAssertNil(GlyphEvent.between(.notMounted, .noCard, standIn: (true, false)), "it may have been the backup disk")
        XCTAssertEqual(GlyphEvent.between(.notMounted, .checking, standIn: (true, false)), .mount)
        XCTAssertEqual(GlyphEvent.between(.notMounted, .error, standIn: (true, false)), .error)
        for from in allStates {
            for to in allStates {
                XCTAssertEqual(GlyphEvent.between(from, to, standIn: (false, false)), GlyphEvent.between(from, to), "\(from) to \(to)")
            }
        }

        // The last card ejected beside an unknown disk: eject, then the switch.
        let left = GlyphPlan.make(from: .copied, through: [.notMounted], allowsEvents: true, standIns: (false, [true]))
        XCTAssertEqual(left?.event, .eject)
        XCTAssertEqual(left?.landing, 0)
        XCTAssertEqual(left?.final, .notMounted)
        let after = GlyphPlan.make(from: .noCard, through: [.notMounted], allowsEvents: true, standIns: (false, [true]))
        XCTAssertNil(after?.event)
        // The unknown disk mounted, and it is not a card: a switch, no eject.
        XCTAssertNil(GlyphPlan.make(from: .notMounted, through: [.noCard], allowsEvents: true, standIns: (true, [false]))?.event)
        // Without the flags, the brief's table.
        XCTAssertEqual(GlyphPlan.make(from: .copied, through: [.notMounted], allowsEvents: true)?.event, .unmount)
    }

    @MainActor
    func testEachEventLandsWhereTheLibrarySays() {
        let library = GlyphLibrary.shared
        // As sets: motion.json's order is the designers', and nothing reads it.
        XCTAssertEqual(Set(GlyphEvent.allCases.map(\.rawValue)), Set(library.events))
        XCTAssertEqual(GlyphEvent.allCases.count, library.events.count)
        for event in GlyphEvent.allCases {
            XCTAssertEqual(event.target.key, library.target(of: event.rawValue), event.rawValue)
            XCTAssertEqual(library.isLoop(event.rawValue), event == .checkLoop, event.rawValue)
        }
    }

    // MARK: Plans

    func testAFastDryRunAfterAnInsertStillPlaysTheInsert() {
        let plan = GlyphPlan.make(from: .noCard, through: [.checking, .toBackUp], allowsEvents: true)
        XCTAssertEqual(plan?.event, .insert)
        XCTAssertEqual(plan?.landing, 0)
        XCTAssertEqual(plan?.final, .toBackUp)
    }

    func testACardSeenUnmountedForAnInstantIsStillAnInsert() {
        let plan = GlyphPlan.make(from: .noCard, through: [.notMounted, .checking, .copied], allowsEvents: true)
        XCTAssertEqual(plan?.event, .insert)
        XCTAssertEqual(plan?.landing, 1)
    }

    func testTheLastEventOfARunWins() {
        // A copy that fails at once: error, not copy-start.
        XCTAssertEqual(GlyphPlan.make(from: .toBackUp, through: [.copying(step: 0), .error], allowsEvents: true)?.event, .error)
        // A single day copied on a card with other days left: done, then the dry run's answer.
        let day = GlyphPlan.make(from: .copying(step: 10), through: [.copied, .toBackUp], allowsEvents: true)
        XCTAssertEqual(day?.event, .done)
        XCTAssertEqual(day?.final, .toBackUp)
        // --eject: the card leaves after it is copied.
        XCTAssertEqual(GlyphPlan.make(from: .copying(step: 10), through: [.copied, .noCard], allowsEvents: true)?.event, .eject)
    }

    func testDoneStartsFromAHundredPercent() {
        let plan = GlyphPlan.make(from: .copying(step: 9), through: [.copied], allowsEvents: true)
        XCTAssertEqual(plan?.event, .done)
        XCTAssertEqual(plan?.origin, .copying(step: 10))
        // Every other event starts from the state on screen.
        XCTAssertEqual(GlyphPlan.make(from: .copying(step: 9), through: [.incomplete], allowsEvents: true)?.origin, .copying(step: 9))
    }

    func testARunBackToTheScreenDrawsNothing() {
        XCTAssertNil(GlyphPlan.make(from: .copied, through: [.checking, .copied], allowsEvents: true))
        XCTAssertNil(GlyphPlan.make(from: .copied, through: [], allowsEvents: true))
    }

    func testSeveralCardsOnlySwitch() {
        let plan = GlyphPlan.make(from: .noCard, through: [.checking], allowsEvents: false)
        XCTAssertNil(plan?.event)
        XCTAssertEqual(plan?.final, .checking)
    }

    func testAProgressStepIsAPlainSwitch() {
        let plan = GlyphPlan.make(from: .copying(step: 3), through: [.copying(step: 4)], allowsEvents: true)
        XCTAssertNil(plan?.event)
        XCTAssertEqual(plan?.isProgressStep, true)
        XCTAssertEqual(GlyphPlan.make(from: .checking, through: [.toBackUp], allowsEvents: true)?.isProgressStep, false)
    }

    // MARK: Words

    func testOneDescriptionPerState() {
        let words: [(GlyphSummary, String)] = [
            (.noCard, "fujimm, no card"),
            (GlyphSummary(state: .notMounted, count: 1), "fujimm, card not mounted"),
            (GlyphSummary(state: .notMounted, count: 1, detail: .standIn), "fujimm, volume not mounted"),
            (GlyphSummary(state: .checking, count: 1), "fujimm, checking card"),
            (GlyphSummary(state: .toBackUp, count: 1), "fujimm, card not backed up"),
            (GlyphSummary(state: .toBackUp, count: 1, detail: .partlyBackedUp), "fujimm, card partly backed up"),
            (GlyphSummary(state: .copying(step: 4), count: 1), "fujimm, importing, 40 percent"),
            (GlyphSummary(state: .copying(step: 0), count: 1), "fujimm, importing, 0 percent"),
            (GlyphSummary(state: .copied, count: 1), "fujimm, card backed up"),
            (GlyphSummary(state: .empty, count: 1), "fujimm, nothing to import on the card"),
            (GlyphSummary(state: .incomplete, count: 1), "fujimm, import incomplete"),
            (GlyphSummary(state: .error, count: 1), "fujimm, import failed"),
            (GlyphSummary(state: .error, count: 1, detail: .checkFailed), "fujimm, card could not be checked"),
        ]
        for (summary, text) in words {
            XCTAssertEqual(summary.accessibilityDescription, text)
            XCTAssertFalse(text.contains("button") || text.contains("icon"), text)
        }
    }

    func testSeveralCardsSayHowMany() {
        XCTAssertEqual(GlyphSummary(state: .copying(step: 4), count: 2).accessibilityDescription,
                       "fujimm, 2 cards, importing, 40 percent")
        XCTAssertEqual(GlyphSummary(state: .toBackUp, count: 3).accessibilityDescription,
                       "fujimm, 3 cards, not backed up")
        XCTAssertEqual(GlyphSummary(state: .checking, count: 2).accessibilityDescription,
                       "fujimm, 2 cards, checking")
        XCTAssertEqual(GlyphSummary(state: .empty, count: 2).accessibilityDescription,
                       "fujimm, 2 cards, nothing to import")
    }
}
