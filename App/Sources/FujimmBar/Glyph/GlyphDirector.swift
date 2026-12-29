import Foundation

/// What the director asks of the menu bar item. GlyphRenderer draws it with
/// StatusItemPlayer and GlyphLibrary; the tests record it.
@MainActor
protocol GlyphOutput: AnyObject {
    /// Shows the still at once, cutting whatever runs.
    func show(_ key: String)
    /// Plays the event's frames from the origin still and rests on the
    /// event's target. `completion` runs when it gets there, never when a
    /// later command cuts it.
    func play(_ event: GlyphEvent, from origin: String, completion: @escaping () -> Void)
    /// Fades from what is on screen to the still.
    func crossfade(to key: String, duration: TimeInterval, completion: @escaping () -> Void)
    /// Runs a loop until the next command.
    func loop(_ event: GlyphEvent)
    /// The item's accessibility label and tooltip.
    func describe(_ text: String)
}

/// Which frames exist: GlyphLibrary, or a stand-in in the tests.
@MainActor
protocol GlyphCatalog: AnyObject {
    /// Whether the one-shot has a frame list from that origin still.
    func hasFrames(_ event: GlyphEvent, from origin: String) -> Bool
    /// False for an event motion.json lists with no frames at all: "no
    /// animation, switch directly" (states.md), from any origin.
    func animates(_ event: GlyphEvent) -> Bool
    func reduceMotion(_ event: GlyphEvent) -> GlyphReduceMotion
}

/// Sits between the store and the player: turns the summaries the store
/// derives into what the menu bar item draws, under the timing rules of
/// design/icon/carte-v2/research/motion.md.
///
/// - A change is drawn once it has held: 0.25 s when it plays an event or is
///   a progress step, 0.3 s for a plain switch. Changes inside that window
///   coalesce and only the last is drawn (MR12, MR13), so a state that lasts
///   less than 0.3 s is never drawn on its own. Under a stream of changes
///   faster than the window, the latest is drawn at least once a second.
/// - What a run of changes draws is GlyphPlan's: the event, from the still
///   on screen (GlyphLibrary's frames from that origin, or the 0.2 s
///   crossfade when that origin has none), then a switch to where the run
///   ended. With two cards or more, no event plays: a 0.2 s crossfade. An
///   event motion.json gives no frames at all is a switch drawn at once.
/// - While a one-shot or a crossfade runs (MR11, with no jump): a switch
///   waits for it to land, and so do an event whose frames start from where
///   it lands and an event with no animation at all; an event without
///   frames from there crossfades from what is on screen at once. A running
///   loop is left at once: a switch fades from the loop's frame, and an
///   event first fades back to the still its frames start from.
/// - `check-loop` starts once `checking` has held 0.3 s and nothing else
///   runs, so after `insert` lands when the check is still going (MR12).
/// - Progress steps are swapped at once, never faded (MR9, MR14).
/// - Reduce Motion: a one-shot follows motion.json (`instant`, or a
///   crossfade of at most 0.25 s), loops do not run, progress steps still
///   update. Turned on mid-animation, the glyph jumps to where it was going.
/// - Not visible (screens asleep, menu bar hidden): no clock runs, each
///   change is shown as a still at once (MR16), and the count of cards
///   stays current for when the item is seen again.
/// - Around the stand-in for a volume that may not be a card, only the
///   events GlyphEvent.between(_:_:standIn:) calls certain play.
/// - The description goes out when a change is drawn, never per frame (MR17).
///
/// The clock is injectable: `now` is read for every decision, and the tests
/// call `wake()` at `wakeDeadline` instead of waiting on a Timer.
@MainActor
final class GlyphDirector {
    /// How long a change that plays an event, or a progress step, waits for
    /// the next one.
    static let coalescing: TimeInterval = 0.25
    /// How long a plain switch must hold before it is drawn, and `checking`
    /// before its loop starts.
    static let shortestState: TimeInterval = 0.3
    /// The longest a stream of changes holds the glyph back.
    static let longestWait: TimeInterval = 1.0
    /// A switch without an event, and the fallback from an origin without
    /// frames.
    static let crossfade = GlyphLibrary.crossfadeDuration
    /// A one-shot under Reduce Motion: opacity only, at most 0.25 s (MR14).
    static let reducedCrossfade = min(GlyphLibrary.crossfadeDuration, 0.25)
    /// A Timer fires a little late, never early; this absorbs rounding.
    private static let slack: TimeInterval = 0.002

    enum Activity: Equatable {
        case idle
        case oneShot(GlyphEvent)
        case crossfade
        case loop
    }

    /// What the item is doing.
    private(set) var activity: Activity = .idle
    /// The state on screen, or the one the running animation lands on.
    private(set) var screen: GlyphState = .noCard
    private(set) var reduceMotion = false
    /// True while the item cannot be seen.
    private(set) var isPaused = false
    /// When the director wants `wake()`; a Timer calls it in the app.
    private(set) var wakeDeadline: TimeInterval?
    /// The text last sent to `describe`.
    private(set) var description: String?
    var now: () -> TimeInterval

    private let output: GlyphOutput
    private let catalog: GlyphCatalog
    private let usesTimer: Bool
    private var timer: Timer?

    /// The last summary received.
    private var latest = GlyphSummary.noCard
    /// Changes still inside their window, oldest first.
    private var burst: [GlyphSummary] = []
    /// Changes the window let through, waiting for a running animation.
    private var accepted: [GlyphSummary] = []
    private var burstStart: TimeInterval = 0
    private var lastChange: TimeInterval = 0
    /// When the latest summary became `checking`.
    private var checkingSince: TimeInterval?
    /// How many cards stood behind the state on screen.
    private var screenCount = 0
    /// Whether the state on screen is the stand-in for a volume that may
    /// not be a card (GlyphSummary.isStandIn), which changes its events.
    private var screenStandsIn = false
    /// Bumped by every command, so the completion of one that was cut
    /// cannot act.
    private var token = 0

    /// - Parameters:
    ///   - output: draws on the item.
    ///   - catalog: which frames exist.
    ///   - now: the clock, in seconds.
    ///   - usesTimer: false in the tests, which call `wake()` themselves.
    init(
        output: GlyphOutput,
        catalog: GlyphCatalog,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        usesTimer: Bool = true
    ) {
        self.output = output
        self.catalog = catalog
        self.now = now
        self.usesTimer = usesTimer
    }

    // MARK: Input

    /// Shows the summary's still at once, with no rule and no animation, and
    /// drops anything pending: at launch (a card already in the reader did
    /// not just arrive) and to start a demo.
    func show(_ summary: GlyphSummary) {
        cancelWake()
        token += 1
        burst = []
        accepted = []
        latest = summary
        checkingSince = summary.state == .checking ? now() : nil
        screen = summary.state
        screenCount = summary.count
        screenStandsIn = summary.isStandIn
        activity = .idle
        describe(summary)
        output.show(summary.state.key)
        evaluate()
    }

    /// The store's summary, as often as it likes: an unchanged summary
    /// draws nothing (a routine refresh, a progress line within one step).
    func update(_ summary: GlyphSummary) {
        guard summary != latest else { return }
        let t = now()
        if summary.state != .checking {
            checkingSince = nil
        } else if latest.state != .checking {
            checkingSince = t
        }
        latest = summary
        if burst.isEmpty { burstStart = t }
        burst.append(summary)
        lastChange = t
        evaluate()
    }

    /// NSWorkspace's `accessibilityDisplayShouldReduceMotion`.
    func setReduceMotion(_ on: Bool) {
        guard on != reduceMotion else { return }
        reduceMotion = on
        if on, activity != .idle {
            // MR14: at once to where the glyph was going.
            token += 1
            if let last = accepted.last {
                screen = last.state
                screenCount = last.count
                screenStandsIn = last.isStandIn
                accepted = []
            }
            activity = .idle
            output.show(screen.key)
        }
        evaluate()
    }

    /// Whether the item can be seen (MenuBarPanel.isItemVisible).
    func setVisible(_ visible: Bool) {
        guard visible == isPaused else { return }
        isPaused = !visible
        if isPaused {
            cancelWake()
            drawLatestAtOnce()
        } else {
            evaluate()
        }
    }

    /// The deadline has come: apply whatever rule was waiting for it.
    func wake() {
        wakeDeadline = nil
        timer?.invalidate()
        timer = nil
        evaluate()
    }

    // MARK: Rules

    private func evaluate() {
        if isPaused {
            drawLatestAtOnce()
            return
        }
        if !burst.isEmpty {
            let path = accepted + burst
            let plan = makePlan(through: path)
            let quick = plan.map { $0.event != nil || $0.isProgressStep } ?? false
            let due = min(lastChange + (quick ? Self.coalescing : Self.shortestState), burstStart + Self.longestWait)
            if now() + Self.slack >= due {
                accepted += burst
                burst = []
                describe(latest)
            } else {
                arm(due)
            }
        }
        run()
    }

    /// Draws what the window let through, unless a running animation must
    /// land first.
    private func run() {
        if let last = accepted.last {
            guard let plan = makePlan(through: accepted) else {
                // The run came back to where the glyph is or is going.
                screenCount = last.count
                screenStandsIn = last.isStandIn
                accepted = []
                startLoopIfDue()
                return
            }
            switch activity {
            case .oneShot, .crossfade:
                if waits(for: plan) { return }
            case .idle, .loop:
                break
            }
            execute(plan)
        }
        startLoopIfDue()
    }

    /// MR11 without a jump: a switch, or an event whose frames start where
    /// the running animation lands, waits for it (its completion runs the
    /// plan). An event with no frames from there fades from what is on
    /// screen at once. An event with no animation at all is a switch.
    private func waits(for plan: GlyphPlan) -> Bool {
        guard let event = plan.event, !reduceMotion, catalog.animates(event) else { return true }
        return catalog.hasFrames(event, from: plan.origin.key)
    }

    /// The director's own state is set before each command goes out: the
    /// player completes at once when there is nothing to animate (a fade to
    /// the image already on screen), and that completion re-enters here.
    private func execute(_ plan: GlyphPlan) {
        token += 1
        let token = self.token
        let landed: () -> Void = { [weak self] in self?.landed(token) }

        if let event = plan.event, !reduceMotion, catalog.hasFrames(event, from: plan.origin.key) {
            if activity == .loop {
                // A loop frame is not the still the event's first frame
                // follows: fade back to it, and the plan runs on landing.
                activity = .crossfade
                output.crossfade(to: screen.key, duration: Self.crossfade, completion: landed)
                return
            }
            activity = .oneShot(event)
            screen = event.target
            screenCount = accepted[plan.landing].count
            // No event lands on the stand-in (GlyphEvent.between).
            screenStandsIn = false
            // The rest of the run, from where the event lands: switched to
            // when it ends.
            accepted.removeFirst(plan.landing)
            output.play(event, from: plan.origin.key, completion: landed)
            return
        }

        let final = accepted[accepted.count - 1]
        accepted = []
        screen = final.state
        screenCount = final.count
        screenStandsIn = final.isStandIn
        let fade: TimeInterval
        if let event = plan.event, !catalog.animates(event) {
            // Listed with no frames: "no animation, switch directly", under
            // Reduce Motion too, since a cut has no motion to reduce.
            fade = 0
        } else if let event = plan.event, reduceMotion {
            fade = catalog.reduceMotion(event) == .crossfade ? Self.reducedCrossfade : 0
        } else if plan.isProgressStep {
            fade = 0
        } else {
            // A switch, or an event with no frames from this origin.
            fade = Self.crossfade
        }
        if fade > 0 {
            activity = .crossfade
            output.crossfade(to: final.state.key, duration: fade, completion: landed)
        } else {
            activity = .idle
            output.show(final.state.key)
        }
    }

    private func landed(_ token: Int) {
        guard token == self.token else { return }
        activity = .idle
        evaluate()
    }

    private func startLoopIfDue() {
        guard !reduceMotion, !isPaused, activity == .idle, accepted.isEmpty, burst.isEmpty,
              screen == .checking, latest.state == .checking, let since = checkingSince,
              catalog.animates(.checkLoop)
        else { return }
        let due = since + Self.shortestState
        guard now() + Self.slack >= due else { return arm(due) }
        token += 1
        activity = .loop
        output.loop(.checkLoop)
    }

    /// Not visible: the latest summary as a still, no clock.
    private func drawLatestAtOnce() {
        burst = []
        accepted = []
        describe(latest)
        // Even when the still stays: a count that changed while hidden
        // decides whether the next change may play an event (MR13).
        screenCount = latest.count
        screenStandsIn = latest.isStandIn
        guard screen != latest.state || activity != .idle else { return }
        token += 1
        screen = latest.state
        activity = .idle
        output.show(screen.key)
    }

    /// What a run of changes draws from the screen (GlyphPlan).
    private func makePlan(through path: [GlyphSummary]) -> GlyphPlan? {
        GlyphPlan.make(
            from: screen, through: path.map(\.state), allowsEvents: allowsEvents(path),
            standIns: (screenStandsIn, path.map(\.isStandIn))
        )
    }

    /// MR13: with two cards or more, every change is a switch.
    private func allowsEvents(_ path: [GlyphSummary]) -> Bool {
        screenCount <= 1 && path.allSatisfy { $0.count <= 1 }
    }

    private func describe(_ summary: GlyphSummary) {
        let text = summary.accessibilityDescription
        guard text != description else { return }
        description = text
        output.describe(text)
    }

    // MARK: Clock

    /// One wake-up at a time, the earliest wanted: each wake re-applies
    /// every rule and asks again for what is still to come.
    private func arm(_ deadline: TimeInterval) {
        if let current = wakeDeadline, current <= deadline { return }
        wakeDeadline = deadline
        guard usesTimer else { return }
        timer?.invalidate()
        let timer = Timer(timeInterval: max(0, deadline - now()), repeats: false) { [weak self] _ in
            // Added to the main run loop just below.
            MainActor.assumeIsolated { self?.wake() }
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func cancelWake() {
        wakeDeadline = nil
        timer?.invalidate()
        timer = nil
    }
}

extension GlyphLibrary: GlyphCatalog {
    func hasFrames(_ event: GlyphEvent, from origin: String) -> Bool {
        !isLoop(event.rawValue) && duration(event.rawValue, from: origin) != nil
    }

    func animates(_ event: GlyphEvent) -> Bool {
        animates(event.rawValue)
    }

    func reduceMotion(_ event: GlyphEvent) -> GlyphReduceMotion {
        reduceMotion(event.rawValue)
    }
}
