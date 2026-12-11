import Foundation

// The app's vocabulary. Every type here mirrors something the fujimm CLI
// already prints with --json, or something proposed for it in
// docs/menubar-app.md ("CLI contract"). The app holds no import policy of
// its own: it asks the CLI and displays the answer.

/// A camera card, as `fujimm --list --json` describes it.
struct CardInfo: Identifiable, Hashable, Sendable, Decodable {
    var path: String
    var name: String
    var fujifilm: Bool
    var dcim: String
    var capacity: Int64
    var free: Int64

    var id: String { path }
}

struct PathReason: Hashable, Sendable, Decodable {
    var path: String
    var reason: String
}

/// Per-day breakdown of a run.
///
/// Not in fujimm 1.1.1's JSON: the summary only lists day names. Proposed as an
/// additive `byDay` field (phase 1). Until then the strip shows days without
/// a per-day state.
struct DayEntry: Hashable, Sendable, Decodable {
    var day: String
    var photos: Int
    var videos: Int
    var other: Int?
    var bytes: Int64
    /// Files of this day still to copy (dry run).
    var planned: Int?
    /// Files of this day already at the destination.
    var skipped: Int?
}

/// The one-line summary `fujimm --json` prints (schemaVersion 1), in all
/// three shapes: a run, a dry run, and `nothing-to-import`.
struct RunSummary: Hashable, Sendable, Decodable {
    var schemaVersion: Int?
    var status: String
    var dryRun: Bool?
    var destination: String?
    var days: [String]?
    var byDay: [DayEntry]?
    var scanned: Int?
    var copied: Int?
    var renamed: Int?
    var skipped: Int?
    var planned: Int?
    var failed: Int?
    var bytes: Int64?
    var plannedBytes: Int64?
    var failures: [PathReason]?
    var unreadable: [PathReason]?
    var unknownExtensions: [String: Int]?
    var seconds: Double?
}

struct ImportOptions: Hashable, Sendable {
    var verify = false
    /// Passed to the CLI as --eject, so the CLI's eject gate decides.
    var ejectWhenDone = false
    /// One shooting day only ("yyyy-MM-dd"), passed as --since and --until.
    var day: String?
}

struct ImportProgress: Hashable, Sendable {
    var index: Int
    var total: Int
    var file: String
    var bytesDone: Int64
    var bytesTotal: Int64
    var bytesPerSecond: Double
    var eta: TimeInterval?

    /// Clamped, so a bar cannot be driven past its own track. 1.2.0 never
    /// reports more bytes done than there are, but an older binary — or one
    /// whose card grew mid-run — is not something to take on trust here.
    var fraction: Double {
        bytesTotal > 0 ? min(1, Double(bytesDone) / Double(bytesTotal)) : 0
    }

    static let starting = ImportProgress(
        index: 0, total: 0, file: "Preparing…",
        bytesDone: 0, bytesTotal: 0, bytesPerSecond: 0, eta: nil
    )
}

enum ImportEvent: Sendable {
    case progress(ImportProgress)
    case finished(RunSummary)
}

/// What the panel says about one card.
enum BackupState: Hashable, Sendable {
    case unknown
    case checking
    case empty
    case notBackedUp(files: Int, bytes: Int64)
    case partial(done: Int, total: Int, remainingBytes: Int64)
    case backedUp(files: Int)
    case importing(ImportProgress)
    case failed(String)

    /// Read a dry-run summary. "Already there" is the CLI's own decision
    /// (same size at the expected path, or same SHA-256 under --verify).
    init(report: RunSummary) {
        if report.status == "nothing-to-import" {
            self = .empty
            return
        }
        let scanned = report.scanned ?? 0
        let skipped = report.skipped ?? 0
        let toCopy = (report.planned ?? 0) + (report.renamed ?? 0)
        let unreadable = report.unreadable?.count ?? 0

        if scanned == 0 {
            self = .empty
        } else if toCopy == 0 && unreadable == 0 {
            self = .backedUp(files: scanned)
        } else if skipped == 0 {
            self = .notBackedUp(files: toCopy, bytes: report.plannedBytes ?? 0)
        } else {
            self = .partial(done: skipped, total: scanned, remainingBytes: report.plannedBytes ?? 0)
        }
    }

    /// Share of the card already safe at the destination, when known.
    var coverage: Double? {
        switch self {
        case .notBackedUp: 0
        case .partial(let done, let total, _): total > 0 ? Double(done) / Double(total) : 0
        case .backedUp: 1
        default: nil
        }
    }

    var isImporting: Bool {
        if case .importing = self { return true }
        return false
    }

    var canImport: Bool {
        switch self {
        case .notBackedUp, .partial, .unknown, .failed: true
        case .backedUp, .empty, .importing, .checking: false
        }
    }

    var isFullyBackedUp: Bool {
        switch self {
        case .backedUp, .empty: true
        default: false
        }
    }
}

enum DayState: Hashable, Sendable {
    case backedUp
    case partial(left: Int)
    case missing
    case unknown
}

struct DayBucket: Identifiable, Hashable, Sendable {
    /// yyyy-MM-dd, the CLI's default day folder name.
    var day: String
    var photos: Int
    var videos: Int
    var bytes: Int64?
    var state: DayState

    var id: String { day }

    init(day: String, photos: Int = 0, videos: Int = 0, bytes: Int64? = nil, state: DayState = .unknown) {
        self.day = day
        self.photos = photos
        self.videos = videos
        self.bytes = bytes
        self.state = state
    }

    init(entry: DayEntry) {
        let total = entry.photos + entry.videos + (entry.other ?? 0)
        let state: DayState
        switch (entry.planned, entry.skipped) {
        case (0?, _):
            state = .backedUp
        case (let left?, let done?) where done > 0:
            state = .partial(left: left)
        case (let left?, _) where left == total:
            state = .missing
        case (let left?, _):
            state = .partial(left: left)
        default:
            state = .unknown
        }
        self.init(day: entry.day, photos: entry.photos, videos: entry.videos, bytes: entry.bytes, state: state)
    }
}

/// A card in the panel: what the CLI said about it, plus the disk it sits on.
struct CardItem: Identifiable, Hashable, Sendable {
    var info: CardInfo
    var device: RemovableDevice?
    var state: BackupState
    var days: [DayBucket]

    var id: String { info.id }

    /// What to hand diskutil: the BSD identifier when known, else the mount path.
    var diskTarget: String { device?.identifier ?? info.path }
}
