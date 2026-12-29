import Foundation

// What the app tells the user about outside the panel, as values: which
// event happened (BarEvent), how an import ended (ImportOutcome), which
// cards count as just inserted (InsertionTracker), and what the menu bar
// glyph keeps of an import's end (GlyphOutcomes). Pure, so all of it is
// unit-tested; Notice (Presentation.swift) turns an event into words, and
// the notifier is the only part that touches UserNotifications.

/// Something worth a notification.
enum BarEvent: Hashable, Sendable {
    /// A Fujifilm card was inserted and its dry run has given a state.
    case cardInserted(name: String, volumeUUID: String, state: BackupState)
    /// An import from the panel (or a notification) ended. `day` is set for
    /// a single-day import.
    case importEnded(card: String, day: String?, outcome: ImportOutcome)
}

/// How an import ended, read from what CLIEngine handed back: the summary
/// line (exit 0, 3 and 130 all print one), or the error it threw (exit 2
/// prints no summary; EngineError.cli carries fujimm's stderr).
enum ImportOutcome: Hashable, Sendable {
    /// Exit 0: everything accounted for.
    case finished(RunSummary)
    /// Exit 3: finished, but files failed or folders could not be read. Also
    /// exit 0 with nothing to import and a folder that could not be read: what
    /// it holds is not in the backup.
    case incomplete(RunSummary)
    /// Exit 2, or anything else that kept the run from finishing.
    case failed(String)
    /// The user pressed Stop (exit 130). Not a failure: nothing to say.
    case stopped
    /// Exit 130 without a Stop from the panel: something else interrupted
    /// fujimm (SIGINT or SIGTERM from outside). Files are left on the card,
    /// so it is said, unlike a Stop.
    case interrupted

    init(summary: RunSummary?, error: Error?, stopRequested: Bool) {
        // The summary first: a run that finished before a late Stop reached
        // it finished, and its figures are worth the notification.
        switch summary?.status {
        case "partial"?:
            self = .incomplete(summary!)
        case "interrupted"?:
            self = stopRequested ? .stopped : .interrupted
        case .some:
            self = (summary!.unreadable ?? []).isEmpty ? .finished(summary!) : .incomplete(summary!)
        case nil:
            if stopRequested {
                self = .stopped
            } else if let error {
                self = .failed(error.localizedDescription)
            } else {
                // Wording from EngineError, with the app's other error messages.
                self = .failed(EngineError.unreadableOutput("fujimm's summary").localizedDescription)
            }
        }
    }
}

/// Decides which cards were just inserted, so each insertion is announced
/// once and only once.
///
/// - A card is known by its volume UUID, from DiskArbitration, not from the
///   CLI. Unmounting and mounting again is not an insertion: the disk never
///   left, so its UUID stays known. A UUID is forgotten as soon as
///   DiskArbitration reports the disk gone (`forget`), and at every refresh
///   that no longer sees it, so taking the card out and putting it back is.
/// - A card is announced only while DiskArbitration still reports it: one
///   pulled out during the refresh that would have announced it is not.
/// - A card that is already there at the first successful refresh after
///   launch (at login, after an install) is not an insertion. That refresh
///   seeds the known UUIDs and announces nothing.
/// - An inserted card is announced only once its dry run has given a state;
///   until then it stays unknown and the next refresh looks again.
/// - Only Fujifilm cards with a volume UUID count.
struct InsertionTracker: Sendable {
    private(set) var isSeeded = false
    private(set) var known: Set<String> = []

    /// Call after every successful refresh.
    /// - Parameters:
    ///   - cards: the panel's cards after the refresh, states applied.
    ///   - attached: every volume UUID DiskArbitration reports right now,
    ///     mounted or not.
    /// - Returns: the cards to announce as inserted.
    mutating func update(cards: [CardItem], attached: Set<String>) -> [CardItem] {
        known.formIntersection(attached)
        let candidates = cards.filter { $0.info.fujifilm && $0.device?.volumeUUID != nil }
        guard isSeeded else {
            isSeeded = true
            known.formUnion(attached)
            known.formUnion(candidates.compactMap { $0.device?.volumeUUID })
            return []
        }
        var inserted: [CardItem] = []
        for card in candidates {
            guard let uuid = card.device?.volumeUUID, attached.contains(uuid),
                  !known.contains(uuid), Self.isSettled(card.state)
            else { continue }
            known.insert(uuid)
            inserted.append(card)
        }
        return inserted
    }

    /// DiskArbitration reported the disk gone: the next time it appears is
    /// an insertion, however soon that is.
    mutating func forget(_ volumeUUID: String) {
        known.remove(volumeUUID)
    }

    /// The dry run has answered, one way or the other.
    static func isSettled(_ state: BackupState) -> Bool {
        switch state {
        case .checking, .importing, .unknown: false
        case .empty, .notBackedUp, .partial, .backedUp, .backedUpExcept, .failed: true
        }
    }
}

/// How the last import on each card ended, as the menu bar glyph keeps it
/// (research/motion.md, MR12). Keyed by `CardItem.glyphKey`.
///
/// - The glyph follows the exit code as soon as an import ends: finished is
///   `copied`, or `incomplete` when the run says it left files behind that
///   fujimm does not copy, incomplete and interrupted are `incomplete`,
///   failed is `error`, and a Stop is `toBackUp`, the card's own state after
///   one.
///   BarStore puts the card in `checking` for the dry run that follows; the
///   kept outcome hides that, so the glyph never replays `checking` after an
///   import.
/// - `copied` and `toBackUp` give way as soon as that dry run has answered
///   (`cardSettled`): the card's own state shows, without an animation if it
///   disagrees (a single day copied on a card with other days left).
/// - `incomplete` and `error` stay until the user has looked: the panel
///   opens (`panelOpened`, after which they too give way to the next dry
///   run), a new import starts on that card, or the card goes. An import
///   that ends while the panel is open has been seen as it ended, so its
///   outcome gives way to the next dry run like `copied` does.
/// - A card goes when a refresh no longer lists it (`keep(only:attached:)`),
///   not when DiskArbitration reports it gone (`cardLeft`): until the
///   listing catches up the card is still on the glyph, and it leaves from
///   the outcome it showed. A card that comes back before then starts
///   afresh.
struct GlyphOutcomes: Hashable, Sendable {
    struct Entry: Hashable, Sendable {
        var state: GlyphState
        /// Kept beyond the dry run that follows the import.
        var isSticky: Bool
        /// DiskArbitration reported the volume gone; the card may still be
        /// listed by a refresh that started before.
        var hasLeft = false
    }

    private(set) var entries: [String: Entry] = [:]

    func state(for key: String) -> GlyphState? {
        entries[key]?.state
    }

    /// The import on that card ended.
    /// - Parameter seen: the panel was open when it ended. Without that, a
    ///   failure that ends under the user's eyes would stay on the glyph
    ///   until the panel is opened once more, for something already seen.
    mutating func importEnded(_ outcome: ImportOutcome, card key: String, seen: Bool = false) {
        switch outcome {
        case .finished(let summary):
            let isAll = Leftovers(report: summary).isEmpty
            entries[key] = Entry(state: isAll ? .copied : .incomplete, isSticky: false)
        case .stopped:
            entries[key] = Entry(state: .toBackUp, isSticky: false)
        case .incomplete, .interrupted:
            entries[key] = Entry(state: .incomplete, isSticky: !seen)
        case .failed:
            entries[key] = Entry(state: .error, isSticky: !seen)
        }
    }

    /// A new import starts on that card: its last outcome no longer applies.
    mutating func importStarted(card key: String) {
        entries[key] = nil
    }

    /// The panel opened: the user has seen what went wrong. Each kept
    /// outcome now lasts until its card's next dry run answers, so the glyph
    /// does not drop back to `checking` while that runs.
    mutating func panelOpened() {
        for key in entries.keys { entries[key]?.isSticky = false }
    }

    /// The card's dry run gave a state.
    mutating func cardSettled(_ key: String) {
        if entries[key]?.isSticky == false { entries[key] = nil }
    }

    /// DiskArbitration reported the card's volume gone (ejected or pulled
    /// out). The outcome still shows while the card is listed, so the glyph
    /// does not fall back to the card's dry run for the length of a refresh
    /// and then play `eject` from there.
    mutating func cardLeft(_ key: String) {
        entries[key]?.hasLeft = true
    }

    /// After each refresh: only cards still listed keep an outcome, and a
    /// card that left and is attached again lost its outcome as it left.
    /// - Parameters:
    ///   - keys: the cards the refresh listed.
    ///   - attached: the volume UUIDs DiskArbitration has attached now; nil
    ///     without a DiskWatcher, which reports no card leaving either.
    mutating func keep(only keys: Set<String>, attached: Set<String>? = nil) {
        entries = entries.filter { key, entry in
            keys.contains(key) && !(entry.hasLeft && attached?.contains(key) == true)
        }
    }
}
