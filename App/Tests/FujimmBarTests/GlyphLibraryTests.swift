import AppKit
import XCTest
@testable import FujimmBar
@testable import GlassMenuKit

/// The menu bar glyph as shipped: the frames `scripts/menubar-glyph.mjs`
/// embedded in GlyphFrames.generated.swift, read back through GlyphLibrary.
/// What the file contract promises (design/icon/carte-v2/brief/states.md and
/// its origins extension) is checked on the decoded images themselves, pixel
/// for pixel, so a bad export or a slicing bug fails here and not in the bar.
final class GlyphLibraryTests: XCTestCase {

    // MARK: Fixtures

    private let states = [
        "no-card", "not-mounted", "checking", "to-back-up", "copying",
        "copied", "empty", "incomplete", "error",
    ]
    private let steps = (0...10).map { String(format: "copying@p%03d", $0 * 10) }
    private let events = [
        "insert", "check-loop", "copy-start", "done", "incomplete",
        "error", "stop", "unmount", "mount", "eject",
    ]
    /// The contract's target of each event; copy-start lands on 0 %.
    private let targets = [
        "insert": "checking", "check-loop": "checking", "copy-start": "copying@p000",
        "done": "copied", "incomplete": "incomplete", "error": "error",
        "stop": "to-back-up", "unmount": "not-mounted", "mount": "checking", "eject": "no-card",
    ]
    /// The default origins of the contract extension (the bench's "before").
    private let defaultOrigins = [
        "insert": "no-card", "check-loop": "checking", "copy-start": "to-back-up",
        "done": "copying@p100", "incomplete": "copying@p100", "error": "copying@p040",
        "stop": "copying@p030", "unmount": "copied", "mount": "not-mounted", "eject": "copied",
    ]

    /// Every origin the contract extension asks to draw (states.md,
    /// amendment of 16 December 2026), the default first.
    private var contractOrigins: [String: [String]] {
        let copying = steps
        return [
            "insert": ["no-card"],
            "check-loop": ["checking"],
            // A retry starts from the last outcome.
            "copy-start": ["to-back-up", "incomplete", "error"],
            "done": ["copying@p100"],
            // Exit 130 from outside can stop a copy anywhere.
            "incomplete": ["copying@p100"] + copying.dropLast(),
            "error": ["copying@p040"] + copying.filter { $0 != "copying@p040" } + ["checking", "to-back-up"],
            "stop": ["copying@p030"] + copying.filter { $0 != "copying@p030" },
            "unmount": ["copied", "checking", "to-back-up", "empty", "incomplete", "error"],
            "mount": ["not-mounted"],
            "eject": ["copied", "not-mounted", "checking", "to-back-up", "empty", "incomplete", "error"],
        ]
    }

    /// The bitmap a frame carries for `px`, as premultiplied sRGB bytes.
    @MainActor
    private func pixels(_ image: NSImage, _ px: Int, file: StaticString = #filePath, line: UInt = #line) -> [UInt8] {
        guard let rep = image.representations.first(where: { $0.pixelsWide == px }) as? NSBitmapImageRep,
              let cg = rep.cgImage else {
            XCTFail("no \(px) px bitmap", file: file, line: line)
            return []
        }
        let ctx = Self.context(px)
        ctx.setBlendMode(.copy)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: px, height: px))
        return Self.bytes(ctx, px)
    }

    static func context(_ px: Int) -> CGContext {
        CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func bytes(_ ctx: CGContext, _ px: Int) -> [UInt8] {
        Array(UnsafeBufferPointer(start: ctx.data!.bindMemory(to: UInt8.self, capacity: px * px * 4), count: px * px * 4))
    }

    // MARK: Stills

    @MainActor
    func testEveryStateAndEveryCopyingStepHasAStill() {
        let library = GlyphLibrary.shared

        XCTAssertEqual(library.stillKeys, states + steps)
        XCTAssertEqual(GlyphLibrary.states, states)
        for key in states + steps {
            XCTAssertTrue(library.hasStill(key), key)
        }
        XCTAssertFalse(library.hasStill("copying@p045"))
    }

    /// Every pair of states differs in its pixels (MR2). Also what would fail
    /// first if the atlases were sliced at the wrong offsets.
    @MainActor
    func testTheNineStateStillsAllDiffer() {
        let library = GlyphLibrary.shared
        for px in [18, 36] {
            let images = states.map { pixels(library.still($0), px) }
            for i in images.indices {
                XCTAssertTrue(images[i].enumerated().contains { $0.offset % 4 == 3 && $0.element > 0 }, "\(states[i]) has no ink at \(px) px")
                for j in images.indices where j > i {
                    XCTAssertNotEqual(images[i], images[j], "\(states[i]) and \(states[j]) at \(px) px")
                }
            }
        }
    }

    @MainActor
    func testAStillIsBuiltOnce() {
        let library = GlyphLibrary.shared

        XCTAssertTrue(library.still("no-card") === library.still("no-card"))
        XCTAssertTrue(library.still("copying@p040") === library.still("copying@p040"))
    }

    func testCopyingStepsRoundDownToTenPercent() {
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0), "copying@p000")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0.09), "copying@p000")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0.3), "copying@p030")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0.1 * 3), "copying@p030")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0.7), "copying@p070")
        // 100 % shows only once everything is copied.
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 0.999), "copying@p090")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 1), "copying@p100")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: 1.5), "copying@p100")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: -0.2), "copying@p000")
        XCTAssertEqual(GlyphLibrary.copyingKey(progress: .nan), "copying@p000")
    }

    // MARK: Events

    @MainActor
    func testEveryEventOfTheContractIsThere() {
        let library = GlyphLibrary.shared

        XCTAssertEqual(Set(library.events), Set(events))
        XCTAssertEqual(library.fps, 25)
        for event in events {
            XCTAssertEqual(library.isLoop(event), event == "check-loop", event)
            XCTAssertEqual(library.target(of: event), targets[event], event)
            XCTAssertEqual(library.origin(of: event), defaultOrigins[event], event)
            XCTAssertEqual(library.origins(of: event).first, defaultOrigins[event], "the default origin comes first: \(event)")
        }
    }

    /// The shipped export draws every origin of the contract extension, so
    /// no state the app can be in falls back to the crossfade for an event
    /// the brief draws from it. An event listed with no frames has no
    /// animation (states.md): it cuts, from any origin, and needs none.
    @MainActor
    func testEveryOriginOfTheContractHasItsFrames() {
        let library = GlyphLibrary.shared
        for event in events {
            let expected = contractOrigins[event]!
            XCTAssertEqual(library.origins(of: event).first, expected.first, "the default first: \(event)")
            guard library.animates(event) else {
                XCTAssertEqual(library.origins(of: event), [expected[0]], "no animation, no further origin: \(event)")
                continue
            }
            XCTAssertEqual(Set(library.origins(of: event)), Set(expected), event)
            for origin in expected where !library.isLoop(event) {
                XCTAssertNotNil(library.animation(event, from: origin), "\(event) from \(origin)")
            }
        }
        XCTAssertEqual(contractOrigins.values.reduce(0) { $0 + $1.count }, 55)
    }

    @MainActor
    func testEveryAnimationAndEveryOriginDecodes() {
        let library = GlyphLibrary.shared
        for event in library.events {
            let origins = library.origins(of: event)
            XCTAssertFalse(origins.isEmpty, event)
            XCTAssertEqual(Set(origins).count, origins.count, "an origin listed twice: \(event)")
            for origin in origins {
                XCTAssertTrue(library.hasStill(origin), "\(event): origin \(origin) has no still")
                let frames = library.isLoop(event) ? library.loop(event) : library.animation(event, from: origin)
                let cells = GlyphFrames.events[event]!.cells[origins.firstIndex(of: origin)!]
                guard library.animates(event) else {
                    // "frames": [] is the contract's "no animation, switch directly".
                    XCTAssertTrue(cells.isEmpty, "\(event) from \(origin)")
                    XCTAssertEqual(origins.count, 1, "no animation, no further origin: \(event)")
                    XCTAssertNil(library.duration(event, from: origin), "\(event) from \(origin)")
                    continue
                }
                XCTAssertEqual(frames?.count, cells.count, "\(event) from \(origin)")
                XCTAssertFalse(frames?.isEmpty ?? true, "\(event) from \(origin)")
                XCTAssertTrue(cells.allSatisfy { (0..<GlyphFrames.cellCount).contains($0) }, "\(event) from \(origin)")
                if !library.isLoop(event) {
                    XCTAssertEqual(library.duration(event, from: origin) ?? -1, Double(cells.count) / 25, accuracy: 1e-9)
                }
            }
        }
    }

    @MainActor
    func testEveryFrameIsAnEighteenPointTemplateWithA1xAndA2xBitmap() {
        let library = GlyphLibrary.shared
        var images = library.stillKeys.map(library.still)
        for event in library.events {
            for origin in library.origins(of: event) {
                images += (library.isLoop(event) ? library.loop(event) : library.animation(event, from: origin)) ?? []
            }
        }
        XCTAssertGreaterThan(images.count, 100)
        for image in images {
            XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
            XCTAssertTrue(image.isTemplate)
            let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
            XCTAssertEqual(reps.count, 2)
            XCTAssertEqual(Set(reps.map(\.pixelsWide)), [18, 36])
            XCTAssertEqual(Set(reps.map(\.pixelsHigh)), [18, 36])
            for rep in reps {
                XCTAssertEqual(rep.size, NSSize(width: 18, height: 18))
            }
        }
    }

    /// The contract: a one-shot's last frame renders exactly as its target
    /// still, from every origin, so resting on the still never jumps (MR11).
    @MainActor
    func testEveryOneShotEndsExactlyOnItsTargetStill() {
        let library = GlyphLibrary.shared
        for event in library.events where !library.isLoop(event) && library.animates(event) {
            let still = library.still(library.target(of: event))
            for origin in library.origins(of: event) {
                guard let last = library.animation(event, from: origin)?.last else {
                    XCTFail("\(event) from \(origin): no frames")
                    continue
                }
                for px in [18, 36] {
                    XCTAssertEqual(pixels(last, px), pixels(still, px), "\(event) from \(origin), \(px) px")
                }
            }
        }
    }

    @MainActor
    func testTheCheckLoopStartsOnTheCheckingStill() {
        let library = GlyphLibrary.shared
        let frames = library.loop("check-loop")
        // Listed with no frames, it does not run (GlyphDirector).
        guard library.animates("check-loop") else { return XCTAssertTrue(frames.isEmpty) }

        XCTAssertGreaterThan(frames.count, 1)
        for px in [18, 36] {
            XCTAssertEqual(pixels(frames[0], px), pixels(library.still("checking"), px), "\(px) px")
        }
    }

    /// MR19: a one-shot has at most 30 frames, a loop cycle at most 50. The
    /// generator only warns; this is what stops an export over the budget.
    @MainActor
    func testEveryFrameListKeepsToTheBudget() {
        let library = GlyphLibrary.shared
        for event in library.events {
            let budget = library.isLoop(event) ? 50 : 30
            let lists = GlyphFrames.events[event]!.cells
            XCTAssertEqual(lists.count, library.origins(of: event).count, event)
            for (origin, cells) in zip(library.origins(of: event), lists) {
                XCTAssertLessThanOrEqual(cells.count, budget, "\(event) from \(origin): over the budget (MR19)")
            }
        }
    }

    @MainActor
    func testAnOriginWithoutFramesHasNoAnimation() {
        let library = GlyphLibrary.shared

        XCTAssertNil(library.animation("insert", from: "copied"))
        XCTAssertNil(library.duration("insert", from: "copied"))
        // Undrawn by the contract; --glyph-snapshot shows it as the fallback.
        XCTAssertNil(library.animation("error", from: "copied"))
        XCTAssertNil(library.animation("check-loop", from: "checking"), "a loop is read with loop(_:)")
        XCTAssertNil(library.animation("no-such-event", from: "no-card"))
        XCTAssertEqual(GlyphLibrary.crossfadeDuration, 0.2)
    }

    @MainActor
    func testReduceMotionComesFromTheManifest() {
        let library = GlyphLibrary.shared
        for event in library.events {
            let policy = library.reduceMotion(event)
            XCTAssertEqual(policy.rawValue, GlyphFrames.events[event]?.reduceMotion, event)
            // "none" is a loop that stops; a one-shot always ends on its still.
            XCTAssertEqual(policy == .none, library.isLoop(event), event)
        }
    }

    /// Opt-in, because the design folder moves on before the app does:
    /// `FUJIMM_GLYPH_VARIANT=<variant dir> swift test` regenerates from that
    /// folder and compares with the file in the tree, header aside (it names
    /// the folder as it was given). Needs node and Xcode's swiftc.
    func testTheGeneratedFileMatchesTheGenerator() throws {
        guard let variant = ProcessInfo.processInfo.environment["FUJIMM_GLYPH_VARIANT"] else {
            throw XCTSkip("set FUJIMM_GLYPH_VARIANT to a variant dir to compare the generated frames with it")
        }
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let shipped = repo.appendingPathComponent("App/Sources/FujimmBar/Glyph/GlyphFrames.generated.swift")
        let fresh = FileManager.default.temporaryDirectory
            .appendingPathComponent("GlyphFrames-\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: fresh) }

        let node = Process()
        node.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        node.arguments = ["node", repo.appendingPathComponent("scripts/menubar-glyph.mjs").path, variant, "--out", fresh.path]
        node.currentDirectoryURL = repo
        try node.run()
        node.waitUntilExit()
        XCTAssertEqual(node.terminationStatus, 0, "the generator failed")

        // The header and the variant's name say where the frames came from;
        // everything else is the frames.
        func body(_ url: URL) throws -> String {
            try String(contentsOf: url, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.hasPrefix("//") && !$0.hasPrefix("    static let variant = ") }
                .joined(separator: "\n")
        }
        // Not XCTAssertEqual: it would print both files, 60 KB of base64.
        let same = try body(fresh) == body(shipped)
        XCTAssertTrue(same, "GlyphFrames.generated.swift is not what \(variant) gives: regenerate it")
    }
}

/// The frame player, on a clock the test moves by hand. The Timer it starts
/// never fires here: nothing spins the run loop during a test.
final class StatusItemPlayerTests: XCTestCase {

    /// Images by label; NSImage's own names are process-wide, so not those.
    private var labels: [ObjectIdentifier: String] = [:]

    @MainActor
    private func image(_ label: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        labels[ObjectIdentifier(image)] = label
        return image
    }

    /// A player on the test's clock, and what it sent to the bar so far; a
    /// crossfade step, drawn by the player, reads "blend".
    @MainActor
    private func makePlayer(_ time: @escaping () -> TimeInterval) -> (StatusItemPlayer, () -> [String]) {
        var shown: [String] = []
        let player = StatusItemPlayer(framesPerSecond: 25) { [unowned self] in
            shown.append(self.labels[ObjectIdentifier($0)] ?? "blend")
        }
        player.now = time
        return (player, { shown })
    }

    @MainActor
    func testAOneShotPlaysEachFrameThenRestsAndCompletes() {
        var t = 0.0
        let (player, shown) = makePlayer { t }
        var completed = 0
        let frames = ["f0", "f1", "f2"].map(image)

        player.play(frames, restingOn: image("rest")) { completed += 1 }
        XCTAssertTrue(player.isAnimating)
        for step in 1...3 {
            // A tick a few milliseconds late still lands on its own frame.
            t = Double(step) * 0.04 + 0.003
            player.tick()
        }

        XCTAssertEqual(shown(), ["f0", "f1", "f2", "rest"])
        XCTAssertEqual(completed, 1)
        XCTAssertFalse(player.isAnimating)
        XCTAssertEqual(player.current.flatMap { labels[ObjectIdentifier($0)] }, "rest")
    }

    @MainActor
    func testALateTickSkipsAFrameInsteadOfStretchingTheAnimation() {
        var t = 0.0
        let (player, shown) = makePlayer { t }

        player.play(["f0", "f1", "f2", "f3"].map(image))
        t = 0.09
        player.tick()

        XCTAssertEqual(shown(), ["f0", "f2"])
    }

    @MainActor
    func testALoopWrapsUntilFinishShowsItsFirstFrame() {
        var t = 0.0
        let (player, shown) = makePlayer { t }

        player.loop(["l0", "l1", "l2"].map(image))
        XCTAssertTrue(player.isLooping)
        for step in 1...4 {
            t = Double(step) * 0.04
            player.tick()
        }
        player.finish()

        XCTAssertEqual(shown(), ["l0", "l1", "l2", "l0", "l1", "l0"])
        XCTAssertFalse(player.isAnimating)
    }

    @MainActor
    func testACommandCutsTheRunningOneShotAndDropsItsCompletion() {
        var t = 0.0
        let (player, shown) = makePlayer { t }
        var completed = 0

        player.play(["f0", "f1", "f2"].map(image)) { completed += 1 }
        player.show(image("still"))
        t = 1
        player.tick()

        XCTAssertEqual(shown(), ["f0", "still"])
        XCTAssertEqual(completed, 0)
        XCTAssertFalse(player.isAnimating)
    }

    @MainActor
    func testFinishJumpsToTheRestAndCompletes() {
        let (player, shown) = makePlayer { 0 }
        var completed = 0

        player.play(["f0", "f1"].map(image), restingOn: image("rest")) { completed += 1 }
        player.finish()

        XCTAssertEqual(shown(), ["f0", "rest"])
        XCTAssertEqual(completed, 1)
    }

    @MainActor
    func testNoFramesGoesStraightToTheRest() {
        let (player, shown) = makePlayer { 0 }
        var completed = 0

        player.play([], restingOn: image("rest")) { completed += 1 }

        XCTAssertEqual(shown(), ["rest"])
        XCTAssertEqual(completed, 1)
        XCTAssertFalse(player.isAnimating)
    }

    @MainActor
    func testTheSameImageIsNotSentTwice() {
        let (player, shown) = makePlayer { 0 }
        let still = image("still")

        player.show(still)
        player.show(still)

        XCTAssertEqual(shown(), ["still"])
    }

    @MainActor
    func testACrossfadeStepsAtTheFrameRateThenLands() {
        var t = 0.0
        let (player, shown) = makePlayer { t }
        var completed = 0
        player.show(image("from"))

        player.crossfade(to: image("to"), duration: 0.2) { completed += 1 }
        for step in 1...5 {
            t = Double(step) * 0.04
            player.tick()
        }

        XCTAssertEqual(shown(), ["from", "blend", "blend", "blend", "blend", "to"])
        XCTAssertEqual(completed, 1)
        XCTAssertFalse(player.isAnimating)
    }

    /// NSImage may run a drawing handler on whatever thread draws the image:
    /// a crossfade step must draw off the main thread too, where a handler
    /// with main-actor isolation would trap.
    @MainActor
    func testACrossfadeFrameDrawsOffTheMainThread() async {
        let library = GlyphLibrary.shared
        let mixed = StatusItemPlayer.crossfadeFrame(from: library.still("copying@p040"), to: library.still("error"), progress: 0.5)
        let drawn = await Task.detached { () -> Bool in
            XCTAssertFalse(Thread.isMainThread)
            var rect = NSRect(x: 0, y: 0, width: 36, height: 36)
            return mixed.cgImage(forProposedRect: &rect, context: nil, hints: nil) != nil
        }.value
        XCTAssertTrue(drawn)
    }

    /// A crossfade step is the linear mix of both frames, drawn from each
    /// frame's own bitmap at the scale it lands at.
    @MainActor
    func testACrossfadeFrameMixesBothFramesAtTheDestinationScale() {
        let library = GlyphLibrary.shared
        let from = library.still("copying@p040"), to = library.still("error")
        let mixed = StatusItemPlayer.crossfadeFrame(from: from, to: to, progress: 0.25)
        XCTAssertTrue(mixed.isTemplate)

        for px in [18, 36] {
            let ctx = GlyphLibraryTests.context(px)
            ctx.scaleBy(x: CGFloat(px) / 18, y: CGFloat(px) / 18)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            mixed.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            NSGraphicsContext.restoreGraphicsState()
            let got = GlyphLibraryTests.bytes(ctx, px)

            func alpha(_ image: NSImage) -> [UInt8] {
                let rep = image.representations.first { $0.pixelsWide == px } as! NSBitmapImageRep
                let c = GlyphLibraryTests.context(px)
                c.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: px, height: px))
                return GlyphLibraryTests.bytes(c, px)
            }
            let a = alpha(from), b = alpha(to)
            var worst = 0
            for i in stride(from: 3, to: got.count, by: 4) {
                let expected = Double(a[i]) * 0.75 + Double(b[i]) * 0.25
                worst = max(worst, abs(Int(got[i]) - Int(expected.rounded())))
            }
            XCTAssertLessThanOrEqual(worst, 2, "\(px) px")
            XCTAssertNotEqual(got, a, "\(px) px: the mix is not the first frame")
        }
    }
}
