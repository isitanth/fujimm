import Foundation

// What the menu bar glyph says, as values: the state it shows (GlyphState),
// what stands behind it (GlyphSummary, derived from the store), the event
// between two states (GlyphEvent) and the plan for a run of changes
// (GlyphPlan). All pure, so the brief's tables
// (design/icon/carte-v2/brief/states.md) are unit-tested as written.
// GlyphDirector applies the timing rules; Presentation.swift has the words.

/// One of the nine states of the brief; copying carries its 10 % step.
enum GlyphState: Hashable, Sendable {
    case noCard
    case notMounted
    case checking
    case toBackUp
    /// 0 to 10, tenths of the bytes copied, rounded down: 10 only once the
    /// copy is complete (MR9).
    case copying(step: Int)
    case copied
    case empty
    case incomplete
    case error

    /// The copying step for a byte fraction from `--progress`. Rounded down,
    /// so a card is never shown at 100 % while a byte is left to copy, and
    /// the glyph changes only when the step does, not at the CLI's line rate.
    static func copying(fraction: Double) -> GlyphState {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        // The epsilon keeps 0.3 at step 3 where binary floating point gives
        // 2.9999999999999996.
        return .copying(step: Int((clamped * 10 + 1e-9).rounded(.down)))
    }

    /// The state's name in the file contract.
    var name: String {
        switch self {
        case .noCard: "no-card"
        case .notMounted: "not-mounted"
        case .checking: "checking"
        case .toBackUp: "to-back-up"
        case .copying: "copying"
        case .copied: "copied"
        case .empty: "empty"
        case .incomplete: "incomplete"
        case .error: "error"
        }
    }

    /// The still that shows it (GlyphLibrary): the state's name, or
    /// "copying@pNNN" for a copying step.
    var key: String {
        if case .copying(let step) = self {
            return String(format: "copying@p%03d", min(max(step, 0), 10) * 10)
        }
        return name
    }

    /// The brief's order for several cards, most urgent first: what the
    /// glyph shows is the state that needs the user soonest.
    static let urgencyOrder = [
        "copying", "error", "incomplete", "to-back-up", "checking",
        "not-mounted", "copied", "empty", "no-card",
    ]

    /// Lower is more urgent.
    var urgency: Int {
        Self.urgencyOrder.firstIndex(of: name) ?? Self.urgencyOrder.count
    }

    /// Every state but `noCard` has a card in the reader. A card that is not
    /// mounted is still a card: pulling it out is an eject.
    var hasCard: Bool { self != .noCard }

    /// The states with a mounted card behind them: the ones `unmount` can
    /// start from.
    var isMounted: Bool {
        switch self {
        case .noCard, .notMounted: false
        default: true
        }
    }

    var isCopying: Bool {
        if case .copying = self { return true }
        return false
    }
}

extension GlyphState {
    /// A card's own state, read from its dry run or its import. The app
    /// decides nothing here: the CLI's answer is mapped, one to one.
    init(_ backup: BackupState) {
        switch backup {
        case .unknown, .checking: self = .checking
        case .notBackedUp, .partial: self = .toBackUp
        case .importing(let progress): self = .copying(fraction: progress.fraction)
        case .backedUp: self = .copied
        // Nothing left to import, and still not safe to format: not the tick.
        case .backedUpExcept: self = .incomplete
        case .empty: self = .empty
        case .failed: self = .error
        }
    }
}

/// What stands behind the glyph: the state it shows and how many cards
/// that state was chosen from. A device the panel presents as a card
/// waiting to be mounted counts as a card, `notMounted`.
struct GlyphSummary: Hashable, Sendable {
    var state: GlyphState
    /// Cards (mounted or waiting to be mounted) behind the glyph.
    var count: Int
    /// What the words can say that the state does not (Presentation.swift).
    var detail: Detail = .none

    enum Detail: Hashable, Sendable {
        case none
        /// `toBackUp` from a partial backup, not a card with nothing saved.
        case partlyBackedUp
        /// `error` from a dry run that failed, not from an import.
        case checkFailed
        /// `incomplete` because the card holds files fujimm does not copy,
        /// not because an import stopped short.
        case leftovers
        /// `notMounted` for a volume the app cannot tell from a card
        /// (VolumeRole.unknown), shown because there is no card at all. It
        /// changes the events as well as the words (GlyphEvent.between).
        case standIn
    }

    static let noCard = GlyphSummary(state: .noCard, count: 0)

    /// Not a card the app knows of: a volume that may or may not be one.
    var isStandIn: Bool { detail == .standIn }

    /// One card shows its own state; several show the most urgent, in the
    /// brief's order (ties go to the first, cards before devices). Nothing
    /// at all is `noCard`.
    /// - Parameters:
    ///   - cards: the panel's cards.
    ///   - devices: the panel's other volumes; those not mounted are the
    ///     ones it offers to mount. Each one `volumes` calls a card counts
    ///     as a card not mounted; one it cannot tell from a card stands in
    ///     for a card only when there is none (a backup disk left unmounted
    ///     and no card: the glyph cannot say better than not-mounted;
    ///     `Detail.standIn`, which changes its words and events), and
    ///     never makes two, so it never pins the glyph to not-mounted over
    ///     a mounted card nor turns the event animations off (MR13).
    ///   - outcomes: how the last import on each card ended, which the
    ///     glyph keeps over the card's own state (GlyphOutcomes).
    ///   - volumes: what each volume was the last time it was mounted.
    init(cards: [CardItem], devices: [RemovableDevice], outcomes: GlyphOutcomes, volumes: KnownVolumes = KnownVolumes()) {
        let waiting = devices.filter { !$0.isMounted }
        var candidates = cards.map { Self.candidate($0, outcomes: outcomes) }
            + waiting.filter { volumes.role(of: $0) == .card }.map { _ in (GlyphState.notMounted, Detail.none) }
        if candidates.isEmpty, waiting.contains(where: { volumes.role(of: $0) == .unknown }) {
            candidates = [(.notMounted, .standIn)]
        }
        guard var best = candidates.first else {
            self = .noCard
            return
        }
        for candidate in candidates.dropFirst() where candidate.0.urgency < best.0.urgency {
            best = candidate
        }
        self.init(state: best.0, count: candidates.count, detail: best.1)
    }

    init(state: GlyphState, count: Int, detail: Detail = .none) {
        self.state = state
        self.count = count
        self.detail = detail
    }

    private static func candidate(_ card: CardItem, outcomes: GlyphOutcomes) -> (GlyphState, Detail) {
        // An import running is always what the card shows; an outcome kept
        // from the last one comes next; then the card's own dry run.
        if !card.state.isImporting, let kept = outcomes.state(for: card.glyphKey) {
            return (kept, .none)
        }
        let detail: Detail
        switch card.state {
        case .partial: detail = .partlyBackedUp
        case .backedUpExcept: detail = .leftovers
        case .failed: detail = .checkFailed
        default: detail = .none
        }
        return (GlyphState(card.state), detail)
    }
}

extension CardItem {
    /// How the glyph knows a card across refreshes: its volume UUID from
    /// DiskArbitration when there is one (live mode), its path otherwise.
    var glyphKey: String { device?.volumeUUID ?? info.id }
}

/// An animation of the brief, by its name in motion.json.
enum GlyphEvent: String, CaseIterable, Sendable {
    case insert
    case checkLoop = "check-loop"
    case copyStart = "copy-start"
    case done
    case incomplete
    case error
    case stop
    case unmount
    case mount
    case eject

    /// Where the event rests. A copy starts at 0 %; the loop stays on its
    /// state.
    var target: GlyphState {
        switch self {
        case .insert, .checkLoop, .mount: .checking
        case .copyStart: .copying(step: 0)
        case .done: .copied
        case .incomplete: .incomplete
        case .error: .error
        case .stop: .toBackUp
        case .unmount: .notMounted
        case .eject: .noCard
        }
    }

    /// The event from one state to another, exactly the brief's table; nil
    /// for a change with no animation of its own (checking to to-back-up, a
    /// progress step, ...). `check-loop` is not a change: the director starts
    /// it while checking holds.
    static func between(_ from: GlyphState, _ to: GlyphState) -> GlyphEvent? {
        guard from != to else { return nil }
        switch (from, to) {
        case (_, .error):
            return .error
        case (.noCard, .checking):
            return .insert
        case (.notMounted, .checking):
            return .mount
        case (_, .notMounted) where from.isMounted:
            return .unmount
        case (_, .noCard):
            return .eject
        case (.toBackUp, .copying), (.incomplete, .copying), (.error, .copying):
            return .copyStart
        case (.copying, .copied):
            return .done
        case (.copying, .incomplete):
            return .incomplete
        case (.copying, .toBackUp):
            return .stop
        default:
            return nil
        }
    }

    /// The same, when either end may be the stand-in (`GlyphSummary.isStandIn`).
    /// The brief's table is about a card; the stand-in may not be one, so
    /// only what is certain plays: a card the app knew of giving way to the
    /// stand-in has left (`eject`, not `unmount`: a card the app saw mounted
    /// is never the stand-in), and the stand-in giving way to no card is a
    /// plain switch (it may have been the backup disk, mounted). From the
    /// stand-in to `checking` stays `mount`, the panel's own offer for it.
    static func between(_ from: GlyphState, _ to: GlyphState, standIn: (from: Bool, to: Bool)) -> GlyphEvent? {
        if standIn.to, to == .notMounted {
            return from.hasCard && !standIn.from ? .eject : nil
        }
        if standIn.from, from == .notMounted, to == .noCard { return nil }
        return between(from, to)
    }
}

/// What to draw for a run of state changes the timing rules let through
/// together, from the state on screen.
///
/// The event is the last one along the way: a fast dry run after an insert
/// still plays `insert` before settling on its answer, a copy that fails at
/// once plays `error` and not `copy-start`. When the state on screen leads
/// to the event's landing state by an event of its own (a card that showed
/// as not mounted for an instant before it mounted is still an `insert`
/// from no card), that one is played. After the event, the glyph switches
/// without animation to where the run ended.
struct GlyphPlan: Hashable, Sendable {
    /// The event to play, nil for a plain switch.
    var event: GlyphEvent?
    /// The still the event's frames start from: the state on screen, except
    /// that `done` starts from 100 %, since exit 0 means the copy is complete
    /// and the last progress line rarely says so.
    var origin: GlyphState
    /// Where in the run the event lands; the rest of the run follows it.
    var landing: Int
    /// Where the run ends.
    var final: GlyphState

    /// A switch from one copying step to another: information, drawn at
    /// once, never faded (MR14).
    var isProgressStep: Bool { event == nil && origin.isCopying && final.isCopying }

    /// - Parameters:
    ///   - screen: the state on screen, or the one a running animation lands on.
    ///   - path: the states the run went through, oldest first.
    ///   - allowsEvents: false with two cards or more, which switch without
    ///     the event animation (MR13).
    ///   - standIns: which of `screen` and `path` are the stand-in for a
    ///     volume that may not be a card (`GlyphSummary.isStandIn`); none
    ///     when nil.
    /// - Returns: nil when the run ends where the glyph already is: nothing to draw.
    static func make(
        from screen: GlyphState, through path: [GlyphState], allowsEvents: Bool,
        standIns: (screen: Bool, path: [Bool])? = nil
    ) -> GlyphPlan? {
        guard let final = path.last, final != screen else { return nil }
        var plan = GlyphPlan(event: nil, origin: screen, landing: path.count - 1, final: final)
        guard allowsEvents else { return plan }
        let screenStandsIn = standIns?.screen ?? false
        func standsIn(_ i: Int) -> Bool { standIns.map { $0.path.indices.contains(i) && $0.path[i] } ?? false }
        var previous = (state: screen, standsIn: screenStandsIn)
        var last: (event: GlyphEvent, index: Int)?
        for (i, state) in path.enumerated() {
            if let event = GlyphEvent.between(previous.state, state, standIn: (previous.standsIn, standsIn(i))) {
                last = (event, i)
            }
            previous = (state, standsIn(i))
        }
        guard let last else { return plan }
        let event = GlyphEvent.between(screen, path[last.index], standIn: (screenStandsIn, standsIn(last.index)))
            ?? last.event
        plan.event = event
        plan.landing = last.index
        if event == .done, case .copying(let step) = screen, step < 10 {
            plan.origin = .copying(step: 10)
        }
        return plan
    }
}
