import AppKit
import GlassMenuKit

/// The menu bar glyph, driven from the app's state: the store's summary
/// goes to the director, which applies the timing rules and draws through
/// the renderer into the status item. Also follows Reduce Motion and
/// whether the item can be seen, and plays the storyboards in demo mode.
@MainActor
final class MenuBarGlyph {
    let director: GlyphDirector
    private let renderer: GlyphRenderer
    private let library: GlyphLibrary
    private var observers: [NSObjectProtocol] = []
    private var isFollowing = false
    private var demo: Task<Void, Never>?

    init(menuBar: MenuBarPanel, library: GlyphLibrary = .shared) {
        self.library = library
        renderer = GlyphRenderer(library: library) { [weak menuBar] image, text in
            menuBar?.setImage(image, accessibilityDescription: text)
        }
        director = GlyphDirector(output: renderer, catalog: library)
        director.setReduceMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        // Until the first refresh lists the cards.
        director.show(.noCard)

        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                let on = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                Log.glyph.notice("reduce motion: \(on ? "on" : "off", privacy: .public)")
                self?.director.setReduceMotion(on)
            }
        })
        menuBar.onItemVisibilityChange = { [weak self] visible in
            Log.glyph.notice("item \(visible ? "visible" : "not visible", privacy: .public)")
            self?.director.setVisible(visible)
        }
    }

    /// Keeps the glyph on the store's summary. Observation reports one
    /// change and then stops, so each change re-arms it; the director
    /// ignores a summary that did not change, which is most of what a
    /// progress line or a routine refresh produces.
    func follow(_ store: BarStore) {
        let (summary, ready) = withObservationTracking {
            (store.glyphSummary, store.hasRefreshed)
        } onChange: { [weak self, weak store] in
            Task { @MainActor in
                guard let self, let store else { return }
                self.follow(store)
            }
        }
        guard ready, demo == nil else { return }
        if isFollowing {
            director.update(summary)
        } else {
            // The cards already there at launch did not just arrive: no insert.
            isFollowing = true
            director.show(summary)
        }
    }

    // MARK: Demo

    /// `--glyph-demo`, or FUJIMM_GLYPH_DEMO=1 for the bundled app.
    static var isDemoRequested: Bool {
        CommandLine.arguments.contains("--glyph-demo")
            || ProcessInfo.processInfo.environment["FUJIMM_GLYPH_DEMO"] == "1"
    }

    /// Plays the brief's storyboards in a loop through the real director,
    /// whatever the cards: the same rules, frames and Reduce Motion handling
    /// as the app, so a capture shows what a user would see.
    func playDemo() {
        guard demo == nil else { return }
        Log.glyph.notice("demo: the storyboards in a loop")
        let steps = GlyphDemo.steps
        let library = self.library
        demo = Task { @MainActor [weak self] in
            guard let first = steps.first else { return }
            self?.director.show(first.summary)
            var previous: GlyphState?
            while !Task.isCancelled {
                // Read each pass: Reduce Motion may have changed.
                guard let reduceMotion = self?.director.reduceMotion else { return }
                let pass = GlyphDemo.timeline(steps, after: previous) {
                    GlyphDemo.lead(from: $0, to: $1, library: library, reduceMotion: reduceMotion)
                }
                var clock: TimeInterval = 0
                for (i, entry) in pass.entries.enumerated() {
                    try? await Task.sleep(for: .seconds(entry.at - clock))
                    clock = entry.at
                    guard let self, !Task.isCancelled else { return }
                    // The very first summary is already shown.
                    if previous != nil || i > 0 { self.director.update(entry.step.summary) }
                }
                try? await Task.sleep(for: .seconds(pass.end - clock))
                previous = steps.last?.state
            }
        }
    }
}

/// The brief's two storyboards (design/icon/carte-v2/brief/states.md), as
/// the states a single card goes through and how long each rests once
/// drawn. The third storyboard, both under Reduce Motion, is the same with
/// the system setting on.
enum GlyphDemo {
    struct Step: Hashable, Sendable {
        var state: GlyphState
        var hold: TimeInterval

        var summary: GlyphSummary {
            GlyphSummary(state: state, count: state == .noCard ? 0 : 1)
        }
    }

    /// The copying steps from one percentage to another, `each` apart.
    static func progress(_ from: Int, to: Int, each: TimeInterval) -> [Step] {
        stride(from: from / 10, through: to / 10, by: 1).map { Step(state: .copying(step: $0), hold: each) }
    }

    /// no-card, insert, checking (its loop), to-back-up, copy-start, 0 to
    /// 100 % over 4 s, done, copied, unmount, not-mounted, mount, checking,
    /// copied, eject, no-card.
    static let happyPath: [Step] = [
        Step(state: .noCard, hold: 1),
        Step(state: .checking, hold: 2),
        Step(state: .toBackUp, hold: 1.2),
    ] + progress(0, to: 100, each: 0.4) + [
        Step(state: .copied, hold: 1.5),
        Step(state: .notMounted, hold: 1.2),
        Step(state: .checking, hold: 1),
        Step(state: .copied, hold: 1),
        Step(state: .noCard, hold: 1),
    ]

    /// to-back-up, copy-start, 0 to 40 %, error; to-back-up, copy-start,
    /// 0 to 100 % over 3 s, incomplete; copy-start, 0 to 30 %, stop,
    /// to-back-up.
    static let trouble: [Step] = [
        Step(state: .toBackUp, hold: 1),
    ] + progress(0, to: 40, each: 0.4) + [
        Step(state: .error, hold: 1.5),
        Step(state: .toBackUp, hold: 0.6),
    ] + progress(0, to: 100, each: 0.3) + [
        Step(state: .incomplete, hold: 1.5),
    ] + progress(0, to: 30, each: 0.4) + [
        Step(state: .toBackUp, hold: 1),
    ]

    static let steps = happyPath + trouble

    /// When each step reaches the director in one pass of `steps`, the first
    /// at 0, and when the pass ends. Each state is given its hold on top of
    /// `lead`, the time the director takes to draw the change into it.
    /// - Parameter previous: the state before the pass, nil for the first.
    static func timeline(
        _ steps: [Step], after previous: GlyphState?, lead: (GlyphState, GlyphState) -> TimeInterval
    ) -> (entries: [(at: TimeInterval, step: Step)], end: TimeInterval) {
        var entries: [(at: TimeInterval, step: Step)] = []
        var t: TimeInterval = 0
        var before = previous
        for step in steps {
            entries.append((t, step))
            t += (before.map { lead($0, step.state) } ?? 0) + step.hold
            before = step.state
        }
        return (entries, t)
    }

    /// How long the director takes to draw a single card's change: its
    /// window, then the event's frames or the crossfade.
    @MainActor
    static func lead(from previous: GlyphState, to state: GlyphState, library: GlyphLibrary, reduceMotion: Bool) -> TimeInterval {
        guard let plan = GlyphPlan.make(from: previous, through: [state], allowsEvents: true) else { return 0 }
        if plan.isProgressStep { return GlyphDirector.coalescing }
        guard let event = plan.event else { return GlyphDirector.shortestState + GlyphDirector.crossfade }
        // An event with no animation at all is drawn at once.
        guard library.animates(event.rawValue) else { return GlyphDirector.coalescing }
        let frames = reduceMotion ? nil : library.duration(event.rawValue, from: plan.origin.key)
        return GlyphDirector.coalescing + (frames ?? GlyphDirector.crossfade)
    }
}

/// Draws the director's commands: GlyphLibrary's frames through
/// StatusItemPlayer, each frame sent with the current description (which
/// MenuBarPanel applies only when it changes).
@MainActor
final class GlyphRenderer: GlyphOutput {
    private let library: GlyphLibrary
    private let send: (NSImage, String) -> Void
    private var text = "fujimm"
    private lazy var player = StatusItemPlayer(framesPerSecond: Double(library.fps)) { [weak self] image in
        guard let self else { return }
        self.send(image, self.text)
    }

    /// - Parameters:
    ///   - now: the player's clock; set only to render offline, with `tick()`.
    ///   - send: puts a frame and the description on the item.
    init(library: GlyphLibrary, now: (() -> TimeInterval)? = nil, send: @escaping (NSImage, String) -> Void) {
        self.library = library
        self.send = send
        if let now { player.now = now }
    }

    /// Advances the player on its own clock (offline rendering).
    func tick() {
        player.tick()
    }

    func show(_ key: String) {
        Log.glyph.debug("show \(key, privacy: .public)")
        player.show(library.still(key))
    }

    func play(_ event: GlyphEvent, from origin: String, completion: @escaping () -> Void) {
        Log.glyph.notice("play \(event.rawValue, privacy: .public) from \(origin, privacy: .public)")
        let rest = library.still(library.target(of: event.rawValue))
        guard let frames = library.animation(event.rawValue, from: origin) else {
            // The director asks only for frames that exist; the contract's
            // fallback all the same.
            player.crossfade(to: rest, duration: GlyphLibrary.crossfadeDuration, completion: completion)
            return
        }
        player.play(frames, restingOn: rest, completion: completion)
    }

    func crossfade(to key: String, duration: TimeInterval, completion: @escaping () -> Void) {
        Log.glyph.notice("crossfade to \(key, privacy: .public)")
        player.crossfade(to: library.still(key), duration: duration, completion: completion)
    }

    func loop(_ event: GlyphEvent) {
        Log.glyph.notice("loop \(event.rawValue, privacy: .public)")
        player.loop(library.loop(event.rawValue))
    }

    func describe(_ text: String) {
        self.text = text
        // A new description with the same frame: the player sends nothing.
        if let current = player.current { send(current, text) }
    }
}
