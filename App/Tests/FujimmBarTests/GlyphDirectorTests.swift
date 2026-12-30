import AppKit
import XCTest
@testable import FujimmBar

/// The director's timing rules (research/motion.md, MR9 to MR17), on a clock
/// the test moves: every wake-up the director asks for and every animation's
/// end are run in time order, and what reaches the status item is recorded
/// as commands. No Timer, no image, no waiting.
@MainActor
final class GlyphDirectorTests: XCTestCase {

    // MARK: Harness

    final class Clock {
        var t: TimeInterval = 0
    }

    /// What reached the item. An animation's end is due after its length.
    final class Recorder: GlyphOutput {
        enum Command: Equatable, CustomStringConvertible {
            case show(String)
            case play(String, from: String)
            case crossfade(String, TimeInterval)
            case loop(String)

            var description: String {
                switch self {
                case .show(let key): "show \(key)"
                case .play(let event, let origin): "play \(event) from \(origin)"
                case .crossfade(let key, let d): "crossfade to \(key) \(d)"
                case .loop(let event): "loop \(event)"
                }
            }
        }

        let clock: Clock
        let catalog: Catalog
        var log: [(time: TimeInterval, command: Command)] = []
        var descriptions: [String] = []
        var running: (due: TimeInterval, completion: () -> Void)?
        /// The still on screen when nothing runs.
        var still: String?

        init(clock: Clock, catalog: Catalog) {
            self.clock = clock
            self.catalog = catalog
        }

        var commands: [Command] { log.map(\.command) }

        func show(_ key: String) {
            log.append((clock.t, .show(key)))
            running = nil
            still = key
        }

        func play(_ event: GlyphEvent, from origin: String, completion: @escaping () -> Void) {
            log.append((clock.t, .play(event.rawValue, from: origin)))
            running = (clock.t + (catalog.frames["\(event.rawValue) from \(origin)"] ?? 0), completion)
            still = event.target.key
        }

        /// Like StatusItemPlayer: a fade to the still already on screen has
        /// nothing to draw and completes before it returns.
        func crossfade(to key: String, duration: TimeInterval, completion: @escaping () -> Void) {
            log.append((clock.t, .crossfade(key, duration)))
            if running == nil, still == key {
                completion()
                return
            }
            running = (clock.t + duration, completion)
            still = key
        }

        func loop(_ event: GlyphEvent) {
            log.append((clock.t, .loop(event.rawValue)))
            running = nil
            // A loop's frames are not its still until it comes back to it.
            still = nil
        }

        func describe(_ text: String) {
            descriptions.append(text)
        }
    }

    /// The default origins of motion.json, with round lengths; a test adds
    /// the origins it needs.
    final class Catalog: GlyphCatalog {
        var frames: [String: TimeInterval] = [
            "insert from no-card": 0.8,
            "copy-start from to-back-up": 0.5,
            "done from copying@p100": 0.7,
            "incomplete from copying@p100": 0.6,
            "error from copying@p040": 0.6,
            "stop from copying@p030": 0.6,
            "unmount from copied": 0.5,
            "mount from not-mounted": 0.5,
            "eject from copied": 0.7,
        ]
        var reduced: [GlyphEvent: GlyphReduceMotion] = [.done: .crossfade, .checkLoop: .none]
        /// Events listed with no frames at all: no animation.
        var withoutAnimation: Set<GlyphEvent> = []

        func hasFrames(_ event: GlyphEvent, from origin: String) -> Bool {
            animates(event) && frames["\(event.rawValue) from \(origin)"] != nil
        }

        func animates(_ event: GlyphEvent) -> Bool {
            !withoutAnimation.contains(event)
        }

        func reduceMotion(_ event: GlyphEvent) -> GlyphReduceMotion {
            reduced[event] ?? .instant
        }
    }

    private var clock: Clock!
    private var catalog: Catalog!
    private var output: Recorder!
    private var director: GlyphDirector!

    override func setUp() async throws {
        try await super.setUp()
        reset()
    }

    /// A director at t = 0 on the default catalog.
    private func reset() {
        let clock = Clock()
        self.clock = clock
        catalog = Catalog()
        output = Recorder(clock: clock, catalog: catalog)
        director = GlyphDirector(output: output, catalog: catalog, now: { clock.t }, usesTimer: false)
    }

    /// Moves the clock to `time`, running each wake-up and each animation's
    /// end at its own time, in order.
    private func run(until time: TimeInterval) {
        while true {
            let wake = director.wakeDeadline
            let end = output.running?.due
            guard let next = [wake, end].compactMap({ $0 }).min(), next <= time + 1e-9 else { break }
            clock.t = max(clock.t, next)
            if let end, end <= next, let running = output.running {
                output.running = nil
                running.completion()
            } else {
                director.wake()
            }
        }
        clock.t = time
    }

    private func at(_ time: TimeInterval, _ summary: GlyphSummary) {
        run(until: time)
        director.update(summary)
    }

    private func one(_ state: GlyphState) -> GlyphSummary {
        GlyphSummary(state: state, count: state == .noCard ? 0 : 1)
    }

    private func two(_ state: GlyphState) -> GlyphSummary {
        GlyphSummary(state: state, count: 2)
    }

    /// The commands after the first (the `show` that set the scene), with
    /// their times rounded to the millisecond.
    private var drawn: [String] {
        output.log.dropFirst().map { String(format: "%.2f ", $0.time) + $0.command.description }
    }

    // MARK: Launch

    func testShowDrawsTheStillAtOnceWithNoEvent() {
        director.show(one(.copied))

        XCTAssertEqual(output.commands, [.show("copied")])
        XCTAssertEqual(output.descriptions, ["fujimm, card backed up"])
        XCTAssertEqual(director.activity, .idle)
    }

    // MARK: MR12: transient states, coalescing, check-loop

    func testAPlainSwitchIsDrawnOnceItHasHeldThreeTenths() {
        director.show(one(.copied))
        at(0, one(.checking))
        run(until: 0.29)
        XCTAssertEqual(drawn, [])

        run(until: 3)
        XCTAssertEqual(drawn, ["0.30 crossfade to checking 0.2", "0.50 loop check-loop"])
    }

    func testAStateThatLastsLessThanThreeTenthsIsNotDrawn() {
        director.show(one(.copied))
        at(0, one(.checking))
        at(0.29, one(.copied))
        run(until: 5)

        XCTAssertEqual(drawn, [])
        XCTAssertEqual(output.descriptions, ["fujimm, card backed up"])
    }

    func testAFastDryRunAfterAnInsertPlaysTheInsertThenSettles() {
        director.show(.noCard)
        at(0, one(.checking))
        at(0.05, one(.toBackUp))
        run(until: 5)

        XCTAssertEqual(drawn, ["0.30 play insert from no-card", "1.10 crossfade to to-back-up 0.2"])
    }

    func testTheCheckLoopStartsWhenTheInsertLandsIfTheCheckIsStillGoing() {
        director.show(.noCard)
        at(0, one(.checking))
        at(3, one(.copied))
        run(until: 5)

        XCTAssertEqual(drawn, [
            "0.25 play insert from no-card",
            "1.05 loop check-loop",
            // From the loop's frame, at once: a loop never holds a change back.
            "3.30 crossfade to copied 0.2",
        ])
    }

    func testChangesInsideTheWindowShowOnlyTheLast() {
        director.show(two(.copied))
        at(0, two(.toBackUp))
        at(0.1, two(.checking))
        at(0.2, two(.empty))
        run(until: 5)

        XCTAssertEqual(drawn, ["0.50 crossfade to empty 0.2"])
    }

    func testARoutineRefreshDrawsNothing() {
        director.show(one(.copied))
        for i in 0..<20 { at(Double(i) * 0.1, one(.copied)) }
        run(until: 5)

        XCTAssertEqual(drawn, [])
        XCTAssertNil(director.wakeDeadline)
    }

    // MARK: MR9: progress

    func testProgressRedrawsOnlyWhenTheStepChanges() {
        director.show(one(.toBackUp))
        at(0, one(.copying(step: 0)))
        // The CLI's ten lines a second, within one step and then the next.
        for i in 1..<30 { at(Double(i) * 0.1, one(.copying(step: i < 10 ? 0 : i < 20 ? 1 : 2))) }
        run(until: 5)

        XCTAssertEqual(drawn, [
            "0.25 play copy-start from to-back-up",
            "1.25 show copying@p010",
            "2.25 show copying@p020",
        ])
        XCTAssertEqual(output.descriptions, [
            "fujimm, card not backed up",
            "fujimm, importing, 0 percent",
            "fujimm, importing, 10 percent",
            "fujimm, importing, 20 percent",
        ])
    }

    func testStepsFasterThanTheWindowAreStillDrawnOnceASecond() {
        director.show(one(.copying(step: 0)))
        // A step every 0.2 s, from 10 % at t = 0 to 100 % at t = 1.8.
        for i in 1...10 { at(Double(i) * 0.2 - 0.2, one(.copying(step: i))) }
        run(until: 1.95)

        // The burst that began at 0 is drawn at 1.0 with the step it had
        // reached; the one that began at 1.0 is due at 2.0.
        XCTAssertEqual(drawn, ["1.00 show copying@p050"])
        XCTAssertEqual(director.wakeDeadline.map { ($0 * 100).rounded() / 100 }, 2.0)
    }

    // MARK: Events and their origins

    func testDoneStartsFromAHundredPercentWhateverTheLastLineSaid() {
        director.show(one(.copying(step: 9)))
        at(0, one(.copied))
        run(until: 5)

        XCTAssertEqual(drawn, ["0.25 play done from copying@p100"])
    }

    func testAnOriginWithoutFramesFallsBackToTheCrossfade() {
        director.show(one(.toBackUp))
        at(0, one(.error))
        run(until: 5)

        XCTAssertEqual(drawn, ["0.25 crossfade to error 0.2"])
    }

    func testEveryDefaultOriginPlaysItsFrames() {
        let cases: [(GlyphState, GlyphState, String)] = [
            (.noCard, .checking, "play insert from no-card"),
            (.toBackUp, .copying(step: 0), "play copy-start from to-back-up"),
            (.copying(step: 10), .copied, "play done from copying@p100"),
            (.copying(step: 10), .incomplete, "play incomplete from copying@p100"),
            (.copying(step: 4), .error, "play error from copying@p040"),
            (.copying(step: 3), .toBackUp, "play stop from copying@p030"),
            (.copied, .notMounted, "play unmount from copied"),
            (.notMounted, .checking, "play mount from not-mounted"),
            (.copied, .noCard, "play eject from copied"),
        ]
        for (from, to, expected) in cases {
            reset()
            director.show(one(from))
            at(0, one(to))
            run(until: 0.25)
            XCTAssertEqual(output.commands.dropFirst().first?.description, expected)
        }
    }

    // MARK: MR11: an event while a one-shot plays

    func testAnEventThatStartsWhereTheOneShotLandsWaitsForIt() {
        director.show(one(.copied))
        at(0, .noCard)
        at(0.4, one(.checking))
        run(until: 2)

        XCTAssertEqual(drawn, ["0.25 play eject from copied", "0.95 play insert from no-card", "1.75 loop check-loop"])
    }

    func testAnEventWithoutFramesFromThereFadesFromTheScreenAtOnce() {
        director.show(one(.toBackUp))
        at(0, one(.copying(step: 0)))
        at(0.3, one(.error))
        run(until: 2)

        XCTAssertEqual(drawn, ["0.25 play copy-start from to-back-up", "0.55 crossfade to error 0.2"])
    }

    func testAnEventLeavesALoopThroughTheStillItsFramesStartFrom() {
        catalog.frames["error from checking"] = 0.6
        director.show(.noCard)
        at(0, one(.checking))
        at(2, one(.error))
        run(until: 4)

        XCTAssertEqual(drawn, [
            "0.25 play insert from no-card",
            "1.05 loop check-loop",
            "2.25 crossfade to checking 0.2",
            "2.45 play error from checking",
        ])
    }

    /// motion.json may list an event with no frames: "no animation, switch
    /// directly" (states.md). A cut, not the fallback's crossfade, and like
    /// any change without an animation of its own it lets a running
    /// one-shot land first (MR11).
    func testAnEventWithNoAnimationIsACutThatWaitsForTheOneShot() {
        catalog.withoutAnimation = [.done]
        director.show(one(.toBackUp))
        at(0, one(.copying(step: 10)))
        at(0.3, one(.copied))
        run(until: 3)

        XCTAssertEqual(drawn, ["0.25 play copy-start from to-back-up", "0.75 show copied"])
    }

    func testALoopWithNoFramesDoesNotRun() {
        catalog.withoutAnimation = [.checkLoop]
        director.show(one(.copied))
        at(0, one(.checking))
        run(until: 3)

        XCTAssertEqual(drawn, ["0.30 crossfade to checking 0.2"])
        XCTAssertEqual(director.activity, .idle)
    }

    /// The player completes a fade to the image already on screen before
    /// it returns; the director must not be left waiting for it.
    func testAFadeThatCompletesAtOnceDoesNotStallTheDirector() {
        catalog.frames["error from checking"] = 0.6
        director.show(.noCard)
        at(0, one(.checking))
        run(until: 2)
        // The loop is back on its first frame, which is the checking still.
        output.still = "checking"
        at(2, one(.error))
        run(until: 4)

        XCTAssertEqual(drawn.suffix(2), ["2.25 crossfade to checking 0.2", "2.25 play error from checking"])
        XCTAssertEqual(director.screen, .error)
        XCTAssertEqual(director.activity, .idle)
    }

    // MARK: MR13: two cards

    func testSeveralCardsSwitchWithoutTheEventAnimation() {
        director.show(one(.copied))
        at(0, two(.checking))
        at(2, two(.toBackUp))
        at(4, one(.copied))
        run(until: 6)

        XCTAssertEqual(drawn, [
            "0.30 crossfade to checking 0.2",
            "0.50 loop check-loop",
            "2.30 crossfade to to-back-up 0.2",
            "4.30 crossfade to copied 0.2",
        ])
        XCTAssertEqual(output.descriptions.last, "fujimm, card backed up")
        XCTAssertTrue(output.descriptions.contains("fujimm, 2 cards, not backed up"))
    }

    /// The stand-in for a volume that may not be a card: the last card
    /// leaving beside it is an eject, then a switch to it; it giving way to
    /// no card (the disk mounted and was not a card) is a plain switch.
    func testTheLastCardEjectedBesideAnUnknownDiskLeavesThenSwitches() {
        let standIn = GlyphSummary(state: .notMounted, count: 1, detail: .standIn)
        director.show(one(.copied))
        at(0, standIn)
        run(until: 2)

        XCTAssertEqual(drawn, ["0.25 play eject from copied", "0.95 crossfade to not-mounted 0.2"])
        XCTAssertEqual(output.descriptions.last, "fujimm, volume not mounted")

        at(3, .noCard)
        run(until: 5)
        XCTAssertEqual(drawn.last, "3.30 crossfade to no-card 0.2")
    }

    func testACountAloneChangesTheWordsNotTheGlyph() {
        director.show(one(.copied))
        at(0, two(.copied))
        run(until: 2)

        XCTAssertEqual(drawn, [])
        XCTAssertEqual(output.descriptions, ["fujimm, card backed up", "fujimm, 2 cards, backed up"])
    }

    // MARK: MR12: after an import

    /// The summaries BarStore produces around the end of an import, derived
    /// from its cards and kept outcomes: the glyph goes from copying to
    /// copied and never shows the dry run that follows.
    func testAnImportsEndNeverReplaysChecking() {
        func card(_ state: BackupState) -> CardItem {
            CardItem(
                info: CardInfo(path: "/Volumes/U", name: "U", fujifilm: true, dcim: "/Volumes/U/DCIM", capacity: 1, free: 1),
                device: nil, state: state, days: []
            )
        }
        var outcomes = GlyphOutcomes()
        let copying = GlyphSummary(cards: [card(.importing(ImportProgress(
            index: 9, total: 10, file: "x", bytesDone: 97, bytesTotal: 100, bytesPerSecond: 1, eta: nil
        )))], devices: [], outcomes: outcomes)
        director.show(copying)

        outcomes.importEnded(.finished(RunSummary(status: "ok")), card: "/Volumes/U")
        at(0, GlyphSummary(cards: [card(.checking)], devices: [], outcomes: outcomes))
        outcomes.cardSettled("/Volumes/U")
        at(0.1, GlyphSummary(cards: [card(.backedUp(files: 10))], devices: [], outcomes: outcomes))
        run(until: 3)

        XCTAssertEqual(drawn, ["0.25 play done from copying@p100"])
        XCTAssertFalse(output.descriptions.contains("fujimm, checking card"))
    }

    // MARK: MR14: Reduce Motion

    func testReduceMotionFollowsTheManifestAndRunsNoLoop() {
        director.setReduceMotion(true)
        director.show(.noCard)
        at(0, one(.checking))
        at(2, one(.toBackUp))
        at(4, one(.copying(step: 0)))
        at(5, one(.copying(step: 10)))
        at(6, one(.copied))
        run(until: 8)

        XCTAssertEqual(drawn, [
            "0.25 show checking",
            "2.30 crossfade to to-back-up 0.2",
            "4.25 show copying@p000",
            "5.25 show copying@p100",
            "6.25 crossfade to copied 0.2",
        ])
    }

    func testReduceMotionTurnedOnMidAnimationJumpsToTheTarget() {
        director.show(.noCard)
        at(0, one(.checking))
        run(until: 0.5)
        director.setReduceMotion(true)
        run(until: 3)

        XCTAssertEqual(drawn, ["0.25 play insert from no-card", "0.50 show checking"])
    }

    func testReduceMotionStopsTheLoopOnItsStill() {
        director.show(one(.copied))
        at(0, one(.checking))
        run(until: 1)
        director.setReduceMotion(true)
        run(until: 3)

        XCTAssertEqual(drawn, ["0.30 crossfade to checking 0.2", "0.50 loop check-loop", "1.00 show checking"])
    }

    // MARK: MR16: not visible

    func testNotVisibleShowsEachChangeAsAStillWithNoClock() {
        director.show(one(.copied))
        at(0, one(.checking))
        run(until: 1)
        director.setVisible(false)
        at(2, one(.toBackUp))
        at(2.05, one(.copying(step: 0)))

        XCTAssertNil(director.wakeDeadline)
        XCTAssertEqual(director.activity, .idle)
        XCTAssertEqual(drawn, [
            "0.30 crossfade to checking 0.2",
            "0.50 loop check-loop",
            "1.00 show checking",
            "2.00 show to-back-up",
            "2.05 show copying@p000",
        ])

        // Back in view: nothing replays; the next change animates again.
        director.setVisible(true)
        at(3, one(.copying(step: 10)))
        at(3.5, one(.copied))
        run(until: 5)
        XCTAssertEqual(drawn.suffix(2), ["3.25 show copying@p100", "3.75 play done from copying@p100"])
    }

    /// A count that changes while the item cannot be seen, its still
    /// unchanged, still decides whether the next change plays its event.
    func testACountThatChangedWhileHiddenStillCounts() {
        director.show(two(.toBackUp))
        director.setVisible(false)
        at(1, one(.toBackUp))
        director.setVisible(true)
        at(2, one(.copying(step: 0)))
        run(until: 4)

        XCTAssertEqual(drawn, ["2.25 play copy-start from to-back-up"])
        XCTAssertEqual(output.descriptions, [
            "fujimm, 2 cards, not backed up", "fujimm, card not backed up", "fujimm, importing, 0 percent",
        ])
    }

    func testTheLoopWaitsForTheItemToBeSeen() {
        director.setVisible(false)
        director.show(one(.copied))
        at(0, one(.checking))
        run(until: 2)
        director.setVisible(true)
        run(until: 3)

        XCTAssertEqual(drawn, ["0.00 show checking", "2.00 loop check-loop"])
    }

    // MARK: The library as the catalog

    func testTheLibraryAnswersForItsOwnFrames() {
        let library = GlyphLibrary.shared
        XCTAssertTrue(library.hasFrames(.insert, from: "no-card"))
        XCTAssertTrue(library.hasFrames(.done, from: "copying@p100"))
        XCTAssertFalse(library.hasFrames(.done, from: "copying@p090"))
        XCTAssertFalse(library.hasFrames(.checkLoop, from: "checking"), "a loop is not a one-shot")
        for event in GlyphEvent.allCases {
            XCTAssertEqual(library.reduceMotion(event), library.reduceMotion(event.rawValue))
            // An event animates when some origin has frames; "frames": [] is
            // the contract's "no animation" (states.md), which an export may use.
            let name = event.rawValue
            let drawn = library.isLoop(name)
                ? !library.loop(name).isEmpty
                : library.origins(of: name).contains { library.animation(name, from: $0) != nil }
            XCTAssertEqual(library.animates(event), drawn, name)
        }
        XCTAssertFalse(library.animates("no-such-event"))
    }

    // MARK: The real frames, offline

    /// Consecutive repeats removed: the player sends an image only when it
    /// changes.
    private func distinct(_ images: [NSImage]) -> [ObjectIdentifier] {
        var out: [ObjectIdentifier] = []
        for image in images where out.last != ObjectIdentifier(image) { out.append(ObjectIdentifier(image)) }
        return out
    }

    private func contains(_ sequence: [ObjectIdentifier], _ part: [ObjectIdentifier]) -> Bool {
        guard part.count <= sequence.count else { return false }
        return (0...(sequence.count - part.count)).contains { Array(sequence[$0..<($0 + part.count)]) == part }
    }

    func testTheHappyPathReachesTheItemFrameByFrame() {
        let library = GlyphLibrary.shared
        let recording = GlyphRecording.record(GlyphDemo.happyPath)
        let sent = recording.frames.map { ObjectIdentifier($0.image) }

        XCTAssertEqual(sent.first, ObjectIdentifier(library.still("no-card")))
        XCTAssertEqual(sent.last, ObjectIdentifier(library.still("no-card")))
        for (event, origin) in [
            ("insert", "no-card"), ("copy-start", "to-back-up"), ("done", "copying@p100"),
            ("unmount", "copied"), ("mount", "not-mounted"), ("eject", "copied"),
        ] where library.animates(event) {
            guard let frames = library.animation(event, from: origin) else {
                XCTFail("\(event) from \(origin): no frames to play")
                continue
            }
            XCTAssertTrue(contains(sent, distinct(frames)), "\(event): every frame, in order")
        }
        let loop = Set(library.loop("check-loop").dropFirst().map(ObjectIdentifier.init))
        XCTAssertTrue(sent.contains(where: loop.contains), "check-loop ran")
        for step in 0...10 {
            XCTAssertTrue(sent.contains(ObjectIdentifier(library.still(GlyphState.copying(step: step).key))), "step \(step)")
        }
        XCTAssertEqual(recording.descriptions.map(\.text).filter { $0.hasPrefix("fujimm, importing") }.count, 11)
    }

    /// The second storyboard: every event it plays draws its own frames
    /// from the state on screen, the retry after an incomplete import
    /// included (copy-start from incomplete), with no crossfade at all.
    func testTheTroublePathReachesTheItemFrameByFrame() {
        let library = GlyphLibrary.shared
        let recording = GlyphRecording.record(GlyphDemo.trouble)
        let sent = recording.frames.map { ObjectIdentifier($0.image) }

        for (event, origin) in [
            ("copy-start", "to-back-up"), ("error", "copying@p040"), ("incomplete", "copying@p100"),
            ("copy-start", "incomplete"), ("stop", "copying@p030"),
        ] where library.animates(event) {
            guard let frames = library.animation(event, from: origin) else {
                XCTFail("\(event) from \(origin): no frames to play")
                continue
            }
            XCTAssertTrue(contains(sent, distinct(frames)), "\(event) from \(origin): every frame, in order")
        }
        // A crossfade step is drawn by the player, not taken from the
        // library: an image no still or frame is.
        var known = Set(library.stillKeys.map { ObjectIdentifier(library.still($0)) })
        for event in library.events where !library.isLoop(event) {
            for origin in library.origins(of: event) {
                known.formUnion((library.animation(event, from: origin) ?? []).map(ObjectIdentifier.init))
            }
        }
        // The one plain switch of the storyboard (error to to-back-up) fades.
        // Only the recording holds the images of a fade. Optimised code lets go
        // of it at its last use, and an image made since could then have the
        // identity of one of them: it has to last until they are compared.
        let drawn = withExtendedLifetime(recording) { sent.filter { !known.contains($0) } }
        XCTAssertEqual(drawn.count, Int((GlyphLibrary.crossfadeDuration * Double(library.fps)).rounded()) - 1,
                       "only the error to to-back-up switch is a crossfade")
    }

    func testUnderReduceMotionNoEventFrameAndNoLoopReachTheItem() {
        let library = GlyphLibrary.shared
        let stills = Set(library.stillKeys.map { ObjectIdentifier(library.still($0)) })
        var motion = Set(library.loop("check-loop").map(ObjectIdentifier.init))
        for event in library.events where !library.isLoop(event) {
            for origin in library.origins(of: event) {
                motion.formUnion((library.animation(event, from: origin) ?? []).map(ObjectIdentifier.init))
            }
        }
        motion.subtract(stills)

        for steps in [GlyphDemo.happyPath, GlyphDemo.trouble] {
            let sent = GlyphRecording.record(steps, reduceMotion: true).frames.map { ObjectIdentifier($0.image) }
            XCTAssertFalse(sent.contains(where: motion.contains))
        }
    }

    func testAnItemThatCannotBeSeenGetsOnlyStills() {
        let library = GlyphLibrary.shared
        let stills = Set(library.stillKeys.map { ObjectIdentifier(library.still($0)) })
        let recording = GlyphRecording.record(GlyphDemo.happyPath, visibleUntil: 1.6)

        let hidden = recording.frames.filter { $0.time >= 1.6 }
        XCTAssertFalse(hidden.isEmpty)
        XCTAssertTrue(hidden.allSatisfy { stills.contains(ObjectIdentifier($0.image)) })
        XCTAssertEqual(hidden.last.map { ObjectIdentifier($0.image) }, ObjectIdentifier(library.still("no-card")))
    }

    func testARendererSendsANewDescriptionWithTheImageOnScreen() {
        let library = GlyphLibrary.shared
        var sent: [(NSImage, String)] = []
        let renderer = GlyphRenderer(library: library, now: { 0 }) { sent.append(($0, $1)) }
        renderer.describe("fujimm, no card")
        renderer.show("no-card")
        renderer.describe("fujimm, 2 cards, backed up")

        XCTAssertEqual(sent.map(\.1), ["fujimm, no card", "fujimm, 2 cards, backed up"])
        XCTAssertTrue(sent.allSatisfy { $0.0 === library.still("no-card") })
    }

    // MARK: Demo

    func testTheDemoPlaysTheBriefsStoryboards() {
        let names = GlyphDemo.steps.map(\.state.key)
        XCTAssertEqual(Array(names.prefix(4)), ["no-card", "checking", "to-back-up", "copying@p000"])
        XCTAssertEqual(GlyphDemo.happyPath.filter(\.state.isCopying).count, 11)
        XCTAssertEqual(Array(GlyphDemo.happyPath.suffix(5).map(\.state)), [.copied, .notMounted, .checking, .copied, .noCard])
        XCTAssertEqual(GlyphDemo.trouble.first?.state, .toBackUp)
        XCTAssertEqual(GlyphDemo.trouble.last?.state, .toBackUp)
        // Every one-shot of the brief plays somewhere in the two storyboards.
        var events = Set<GlyphEvent>()
        let states = GlyphDemo.steps.map(\.state)
        for (from, to) in zip(states, states.dropFirst()) {
            if let event = GlyphEvent.between(from, to) { events.insert(event) }
        }
        XCTAssertEqual(events, Set(GlyphEvent.allCases).subtracting([.checkLoop]))
    }
}
