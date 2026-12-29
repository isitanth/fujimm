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
    /// Since 1.3.0: the files a dry run would copy beside another of the same
    /// name, which are not in `plannedBytes`.
    var renamedBytes: Int64?
    var failures: [PathReason]?
    var unreadable: [PathReason]?
    var unknownExtensions: [String: Int]?
    var seconds: Double?
}

/// What a run leaves on the card without having failed: files of a type
/// fujimm does not copy, and folders it could not open. The CLI's eject gate
/// counts the same two, and formatting the card would lose them.
struct Leftovers: Hashable, Sendable {
    /// Number of files per extension, as the CLI spells it: "CR3", and
    /// "(none)" for a file without one.
    var extensions: [String: Int] = [:]
    var unreadableFolders = 0

    init(extensions: [String: Int] = [:], unreadableFolders: Int = 0) {
        self.extensions = extensions
        self.unreadableFolders = unreadableFolders
    }

    init(report: RunSummary) {
        self.init(extensions: report.unknownExtensions ?? [:], unreadableFolders: report.unreadable?.count ?? 0)
    }

    /// The files that can be counted. What an unreadable folder holds cannot.
    var files: Int { extensions.values.reduce(0, +) }
    var isEmpty: Bool { files == 0 && unreadableFolders == 0 }
}

/// A card's numbers, from its last dry run. They outlive the state: while the
/// card is checked again, or once it is unmounted, they are still the last
/// thing known about it.
struct CardFigures: Hashable, Sendable {
    /// Files already in the backup folder.
    var saved: Int
    /// Files fujimm copies that are not there: to copy, to copy beside another
    /// of the same name, or that it says it could not copy.
    var toCopy: Int
    var bytesToCopy: Int64
    var leftovers = Leftovers()

    init(saved: Int, toCopy: Int, bytesToCopy: Int64, leftovers: Leftovers = Leftovers()) {
        self.saved = saved
        self.toCopy = toCopy
        self.bytesToCopy = bytesToCopy
        self.leftovers = leftovers
    }

    init(report: RunSummary) {
        self.init(
            saved: report.skipped ?? 0,
            toCopy: (report.planned ?? 0) + (report.renamed ?? 0) + (report.failed ?? 0),
            bytesToCopy: (report.plannedBytes ?? 0) + (report.renamedBytes ?? 0),
            leftovers: Leftovers(report: report)
        )
    }

    /// Every file on the card, the ones fujimm does not copy included: a share
    /// of anything less would read 100 % on a card that is not safe to format.
    var files: Int { saved + toCopy + leftovers.files }

    /// How much of the card is in the backup folder, in whole percents; nil
    /// for a card with nothing on it.
    var savedPercent: Int? {
        files > 0 ? percent(Double(saved) / Double(files), isAll: toCopy == 0 && leftovers.isEmpty) : nil
    }

    /// The same during an import, counting the bytes it has copied so far. Never
    /// 100: that is for the check that follows to say.
    func savedPercent(during progress: ImportProgress) -> Int? {
        guard files > 0 else { return nil }
        let done = Double(saved) + Double(progress.total) * progress.fraction
        return percent(done / Double(files), isAll: false)
    }

    /// Rounded down, and 100 only when nothing at all is left on the card:
    /// this is the figure people read before they format it in the camera.
    private func percent(_ share: Double, isAll: Bool) -> Int {
        // The epsilon keeps 0.29 at 29 where binary floating point gives
        // 28.999999999999996.
        min(max(Int(share * 100 + 1e-9), 0), isAll ? 100 : 99)
    }
}

struct ImportOptions: Hashable, Sendable {
    var verify = false
    /// Passed to the CLI as --eject, so the CLI's eject gate decides.
    var ejectWhenDone = false
    /// One shooting day only ("yyyy-MM-dd"), passed as --since and --until.
    var day: String?
}

/// How far a copy has got, counting the files to copy only: CLIEngine takes off
/// the ones fujimm passes over because the backup has them.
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

    /// The same, with no more to copy than the last dry run found. fujimm finds
    /// out file by file what the backup has: it takes the files it has not
    /// reached yet for files to copy.
    func limited(to figures: CardFigures) -> ImportProgress {
        // More copied than there was to copy: the backup has changed since.
        guard index - 1 <= figures.toCopy else { return self }
        var limited = self
        limited.total = min(total, figures.toCopy)
        limited.index = min(index, limited.total)
        limited.bytesTotal = min(bytesTotal, figures.bytesToCopy)
        if bytesPerSecond > 0 { limited.eta = max(0, Double(limited.bytesTotal - bytesDone)) / bytesPerSecond }
        return limited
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
    /// Everything fujimm copies is saved, and the card also holds files it
    /// does not copy: there is nothing to do here, and it is not safe to
    /// format.
    case backedUpExcept(files: Int, leftovers: Leftovers)
    case importing(ImportProgress)
    case failed(String)

    /// Read a dry-run summary. "Already there" is the CLI's own decision
    /// (same size at the expected path, or same SHA-256 under --verify). A
    /// `nothing-to-import` document has no counts: they all read zero here.
    init(report: RunSummary) {
        self.init(figures: CardFigures(report: report))
    }

    init(figures: CardFigures) {
        let leftovers = figures.leftovers
        let scanned = figures.saved + figures.toCopy

        if scanned == 0 && leftovers.isEmpty {
            self = .empty
        } else if figures.toCopy == 0 && leftovers.unreadableFolders == 0 {
            self = leftovers.isEmpty
                ? .backedUp(files: scanned)
                : .backedUpExcept(files: scanned, leftovers: leftovers)
        } else if figures.saved == 0 {
            self = .notBackedUp(files: figures.toCopy, bytes: figures.bytesToCopy)
        } else {
            self = .partial(done: figures.saved, total: scanned, remainingBytes: figures.bytesToCopy)
        }
    }

    /// Share of the card already safe at the destination, when known.
    var coverage: Double? {
        switch self {
        case .notBackedUp: 0
        case .partial(let done, let total, _): total > 0 ? Double(done) / Double(total) : 0
        case .backedUp: 1
        case .backedUpExcept(let files, let leftovers): Double(files) / Double(files + leftovers.files)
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
        case .backedUp, .backedUpExcept, .empty, .importing, .checking: false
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
        // Everything that is not there yet. `planned` alone misses what a dry
        // run would copy beside another file of the same name.
        let left = entry.skipped.map { total - $0 } ?? entry.planned
        let state: DayState = switch left {
        case nil: .unknown
        case 0?: .backedUp
        case total?: .missing
        case let left?: .partial(left: left)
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
    /// From the last dry run that answered; nil before the first one does.
    var figures: CardFigures? = nil
    /// How far the last import got, until the card is compared again.
    var lastImport: ImportProgress? = nil

    var id: String { info.id }

    /// What to hand diskutil: the BSD identifier when known, else the mount path.
    var diskTarget: String { device?.identifier ?? info.path }

    /// Whether it is the card on that volume. By the disk and not by the path:
    /// every card a Fujifilm camera formats is "Untitled".
    func isStill(on volume: RemovableDevice?) -> Bool {
        guard let device else { return true }
        return volume?.isStill(device) ?? false
    }

    /// The same card with nothing known of what is in the backup.
    var unchecked: CardItem { CardItem(info: info, device: device, state: .checking, days: []) }

    /// How much of the card is in the backup folder, in whole percents; nil
    /// when that is not known.
    var savedPercent: Int? {
        switch state {
        case .importing(let progress): figures?.savedPercent(during: progress)
        case .checking: lastImport.map { figures?.savedPercent(during: $0) } ?? figures?.savedPercent
        case .failed, .unknown, .empty: nil
        case .notBackedUp, .partial, .backedUp, .backedUpExcept: figures?.savedPercent
        }
    }
}
