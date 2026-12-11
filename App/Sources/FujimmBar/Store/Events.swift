import Foundation

// What the app tells the user about outside the panel, as values: which
// event happened (BarEvent), how an import ended (ImportOutcome), and which
// cards count as just inserted (InsertionTracker). Pure, so all of it is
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
    /// Exit 3: finished, but files failed or folders could not be read.
    case incomplete(RunSummary)
    /// Exit 2, or anything else that kept the run from finishing.
    case failed(String)
    /// The user pressed Stop (exit 130). Not a failure: nothing to say.
    case stopped

    init(summary: RunSummary?, error: Error?, stopRequested: Bool) {
        if stopRequested {
            self = .stopped
        } else if let error {
            self = .failed(error.localizedDescription)
        } else if let summary {
            switch summary.status {
            case "interrupted": self = .stopped
            case "partial": self = .incomplete(summary)
            default: self = .finished(summary)
            }
        } else {
            // Wording from EngineError, with the app's other error messages.
            self = .failed(EngineError.unreadableOutput("fujimm's summary").localizedDescription)
        }
    }
}

/// Decides which cards were just inserted, so each insertion is announced
/// once and only once.
///
/// - A card is known by its volume UUID, from DiskArbitration, not from the
///   CLI. Unmounting and mounting again is not an insertion: the disk never
///   left, so its UUID stays known. A UUID is forgotten when DiskArbitration
///   no longer reports it, so taking the card out and putting it back is.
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
            guard let uuid = card.device?.volumeUUID, !known.contains(uuid), Self.isSettled(card.state)
            else { continue }
            known.insert(uuid)
            inserted.append(card)
        }
        return inserted
    }

    /// The dry run has answered, one way or the other.
    static func isSettled(_ state: BackupState) -> Bool {
        switch state {
        case .checking, .importing, .unknown: false
        case .empty, .notBackedUp, .partial, .backedUp, .failed: true
        }
    }
}
