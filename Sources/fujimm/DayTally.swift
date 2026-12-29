import Foundation

/// What one shooting day holds, and how much of it is already at the
/// destination.
///
/// One definition serves both readers of the per-day figures: the text plan
/// tree and the `--json` summary's `byDay`. They used to be two loops over the
/// same items, and only one of them counted sidecars.
///
/// `skipped` is the summary's own `skipped` key split by day: files already at
/// the destination.
///
/// `planned` is everything of that day the run did *not* put at the
/// destination — so in a dry run it is the top-level `planned` split by day,
/// and a run that completes cleanly reports 0 everywhere. It deliberately is
/// not "the top-level `planned`, split" in every mode: a run that fails or is
/// interrupted leaves files on the card, and reporting 0 for them would tell a
/// consumer the day is safe. `planned == 0` has to mean "nothing of this day is
/// left", whatever ended the run. After a dry run it is `skipped` that says so,
/// once it counts every file of the day: name clashes are in neither (below).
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

        // How many of each day's files the run actually reached. SIGINT breaks
        // the copy loop, so on an interrupted run most days have no record at
        // all, and those files are still only on the card.
        var reached: [String: Int] = [:]

        for record in records {
            let day = record.item.date.day
            guard var e = byDay[day] else { continue }
            reached[day, default: 0] += 1
            switch record.outcome {
            case .wouldCopy:
                e.planned += 1
            case .skippedIdentical:
                e.skipped += 1
            case .failed, .interrupted:
                // Still on the card, so still to do. The top level reports
                // these as `failed` and as nothing at all; here they are what
                // stops the day from reading as safe.
                e.planned += 1
            case .copied, .overwritten, .renamed:
                // At the destination now. A dry run's `.renamed` is the one
                // exception, and it stays out of `planned` on purpose: the
                // top-level `planned` excludes clashes too and counts them in
                // `renamed`, so the dry-run breakdown still sums to it.
                break
            }
            byDay[day] = e
        }

        // Files the run never got to at all.
        for (day, var e) in byDay {
            e.planned += e.files - (reached[day] ?? 0)
            byDay[day] = e
        }

        return byDay.keys.sorted().map { byDay[$0]! }
    }
}
