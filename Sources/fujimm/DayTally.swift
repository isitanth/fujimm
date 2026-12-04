import Foundation

/// What one shooting day holds, and how much of it is already at the
/// destination.
///
/// One definition serves both readers of the per-day figures: the text plan
/// tree and the `--json` summary's `byDay`. They used to be two loops over the
/// same items, and only one of them counted sidecars.
///
/// `planned` and `skipped` are the summary's own `planned` and `skipped` keys
/// split by day — same meaning, same arithmetic — so they sum to the top-level
/// figures in every mode. A real run therefore reports `planned: 0` for every
/// day, because nothing is left planned once the copying has happened; what
/// could not be copied is in `failures`.
struct DayTally {
    let day: String
    var photos = 0
    var videos = 0
    var other = 0
    /// Every scanned byte of this day, planned or already there. The planned
    /// subtotal is the summary's `plannedBytes`.
    var bytes: Int64 = 0
    var planned = 0
    var skipped = 0

    var files: Int { photos + videos + other }

    /// Group `items` by day, then fold in the outcome of each record.
    ///
    /// The two lists are deliberately separate rather than one list of
    /// records: an interrupted run stops producing records partway, and the
    /// day figures still have to describe the whole card — `scanned` does.
    static func tally(items: [MediaItem], records: [CopyRecord] = []) -> [DayTally] {
        var byDay: [String: DayTally] = [:]

        for item in items {
            var e = byDay[item.date.day] ?? DayTally(day: item.date.day)
            switch item.kind {
            case .photo: e.photos += 1
            case .video: e.videos += 1
            case .other: e.other += 1
            }
            e.bytes += item.size
            byDay[item.date.day] = e
        }

        for record in records {
            let day = record.item.date.day
            guard var e = byDay[day] else { continue }
            switch record.outcome {
            case .wouldCopy:        e.planned += 1
            case .skippedIdentical: e.skipped += 1
            // Copied, overwritten, renamed, failed and interrupted are counted
            // at the top level only; adding them here would mean adding keys to
            // the contract, and the panel asks the question "is this day safe?"
            // of a dry run.
            default:                break
            }
            byDay[day] = e
        }

        return byDay.keys.sorted().map { byDay[$0]! }
    }
}
