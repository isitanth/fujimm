import Foundation
import GlassMenuKit
import SwiftUI

// How each state reads in the panel: glyph, words, numbers. Changing what the
// panel says means editing this file, not the views.

enum Fmt {
    /// Short enough for a 60 pt column: "142 MB", "3.1 GB", "64 GB", in the
    /// user's locale. Decimal units, like Finder (fujimm's CLI uses binary
    /// units, so the two can differ by a few percent).
    static func bytes(_ n: Int64) -> String {
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        var value = Double(n)
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = (unit == 0 || value >= 10) ? 0 : 1
        return value.formatted(.number.precision(.fractionLength(0...digits))) + " " + units[unit]
    }

    static func percent(_ x: Double) -> String {
        x.formatted(.percent.precision(.fractionLength(0)))
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        bytes(Int64(bytesPerSecond)) + "/s"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)
        )
    }

    /// "2026-08-05" → "5 Aug" (in the user's locale).
    static func shortDay(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return day }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    static func files(_ n: Int) -> String {
        n == 1 ? "1 file" : "\(n) files"
    }
}

extension BackupState {
    var icon: PanelIcon {
        switch self {
        case .unknown: .symbol("questionmark.circle")
        case .checking: .pulsing("arrow.triangle.2.circlepath")
        case .empty: .symbol("sdcard")
        case .notBackedUp: .tinted("exclamationmark.circle.fill", .orange)
        case .partial: .tinted("circle.lefthalf.filled", .yellow)
        case .backedUp: .palette("checkmark.circle.fill", .white, .green)
        case .importing: .pulsing("arrow.down.circle.fill", .cyan)
        case .failed: .tinted("xmark.octagon.fill", .red)
        }
    }

    var title: String {
        switch self {
        case .unknown: "Not checked"
        case .checking: "Checking…"
        case .empty: "Empty card"
        case .notBackedUp: "Not backed up"
        case .partial: "Partly backed up"
        case .backedUp: "Backed up"
        case .importing: "Importing…"
        case .failed: "Error"
        }
    }

    var detail: String? {
        switch self {
        case .notBackedUp(let files, let bytes):
            "\(Fmt.files(files)) · \(Fmt.bytes(bytes))"
        case .partial(let done, let total, _):
            "✓ \(done)  ↓ \(total - done)"
        case .backedUp(let files):
            Fmt.files(files)
        case .importing(let p):
            p.eta.map { "\(Fmt.rate(p.bytesPerSecond)) · \(Fmt.duration($0))" } ?? Fmt.rate(p.bytesPerSecond)
        default:
            nil
        }
    }

    /// The big number in the header.
    var heroValue: String {
        switch self {
        case .importing(let p): Fmt.percent(p.fraction)
        case .empty: "—"
        case .unknown, .checking, .failed: "…"
        default: coverage.map(Fmt.percent) ?? "…"
        }
    }

    /// The value column of the card's list row.
    var shortValue: String {
        switch self {
        case .empty: "Empty"
        case .failed: "Error"
        default: heroValue
        }
    }
}

extension CardItem {
    var coverageSubtitle: String {
        switch state {
        case .partial(let done, let total, let remaining):
            "\(done) of \(total) files saved · \(Fmt.bytes(remaining)) to copy"
        case .notBackedUp(let files, let bytes):
            "None of \(Fmt.files(files)) saved yet · \(Fmt.bytes(bytes))"
        case .backedUp(let files):
            "All \(Fmt.files(files)) are in the backup folder"
        case .checking:
            "Comparing the card with the backup folder…"
        case .empty:
            "No photos or videos on this card"
        case .failed(let message):
            message
        case .unknown, .importing:
            "Not checked yet"
        }
    }
}

extension DayState {
    var icon: PanelIcon {
        switch self {
        case .backedUp: .palette("checkmark.circle.fill", .white, .green)
        case .partial: .tinted("circle.lefthalf.filled", .yellow)
        case .missing: .symbol("circle.dashed")
        case .unknown: .symbol("circle")
        }
    }

    var caption: String? {
        if case .partial(let left) = self { return "\(left) left" }
        return nil
    }
}

extension Gradient {
    /// Red (nothing saved) to green (everything saved), for the coverage marker.
    static let coverage = Gradient(colors: [
        Color(red: 0.95, green: 0.30, blue: 0.25),
        Color(red: 1.00, green: 0.60, blue: 0.15),
        Color(red: 1.00, green: 0.85, blue: 0.20),
        Color(red: 0.40, green: 0.85, blue: 0.35),
    ])

    static let importProgress = Gradient(colors: [
        Color(red: 0.25, green: 0.55, blue: 1.00),
        Color(red: 0.30, green: 0.85, blue: 0.95),
    ])
}

extension Fmt {
    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// "2026-08-04" → "Tuesday 4 August" (in the user's locale).
    static func longDay(_ day: String) -> String {
        date(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day
    }

    /// "2026-08-04" → "4 Aug 2026".
    static func mediumDay(_ day: String) -> String {
        date(day)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? day
    }

    /// "2026-08-04" → "Tuesday".
    static func weekday(_ day: String) -> String {
        date(day)?.formatted(.dateTime.weekday(.wide)) ?? ""
    }
}

extension BackupState {
    var tint: Color {
        switch self {
        case .backedUp: .green
        case .partial: .yellow
        case .notBackedUp: .orange
        case .importing, .checking: .cyan
        case .failed: .red
        case .empty, .unknown: .secondary
        }
    }

    /// The sentence the Essential layout leads with.
    var verdict: (title: String, detail: String) {
        switch self {
        case .notBackedUp(let files, let bytes):
            ("Nothing on this card is backed up", "\(Fmt.files(files)), \(Fmt.bytes(bytes))")
        case .partial(let done, let total, let remaining):
            ("\(Fmt.files(total - done)) not backed up yet",
             "\(done) of \(total) already in the backup · \(Fmt.bytes(remaining)) to copy")
        case .backedUp(let files):
            ("Everything is backed up",
             "\(Fmt.files(files)), compared by size. Run a deep check before formatting.")
        case .importing(let p):
            ("Backing up…", p.total > 0
                ? "[\(p.index)/\(p.total)] \((p.file as NSString).lastPathComponent) · \(Fmt.rate(p.bytesPerSecond))"
                    + (p.eta.map { " · \(Fmt.duration($0)) left" } ?? "")
                : p.file)
        case .checking:
            ("Checking the card…", "Comparing it with the backup folder")
        case .empty:
            ("This card is empty", "No photos or videos found")
        case .unknown:
            ("Not checked yet", "Open the panel again in a moment")
        case .failed(let message):
            ("Could not check this card", message)
        }
    }
}

extension DayState {
    var title: String {
        switch self {
        case .backedUp: "Backed up"
        case .partial(let left): "\(left) left"
        case .missing: "Not backed up"
        case .unknown: "Not checked"
        }
    }

    var tint: Color {
        switch self {
        case .backedUp: .green
        case .partial: .yellow
        case .missing: .orange
        case .unknown: .secondary
        }
    }

    var needsBackup: Bool {
        switch self {
        case .partial, .missing: true
        case .backedUp, .unknown: false
        }
    }

    var mark: CalendarMark {
        switch self {
        case .backedUp: CalendarMark(tint: .green, style: .filled)
        case .partial: CalendarMark(tint: .yellow, style: .filled)
        case .missing: CalendarMark(tint: .orange, style: .dashed)
        case .unknown: CalendarMark(tint: .secondary, style: .ring)
        }
    }
}

extension DayBucket {
    var contentsLine: String {
        guard let bytes else { return "Per-day detail needs fujimm 1.2 (byDay)" }
        var parts: [String] = []
        if photos > 0 { parts.append(photos == 1 ? "1 photo" : "\(photos) photos") }
        if videos > 0 { parts.append(videos == 1 ? "1 video" : "\(videos) videos") }
        parts.append(Fmt.bytes(bytes))
        return parts.joined(separator: " · ")
    }
}

extension Gradient {
    static let ringCoverage = Gradient(colors: [
        Color(red: 1.00, green: 0.75, blue: 0.20),
        Color(red: 0.45, green: 0.88, blue: 0.40),
    ])

    static let capacity = Gradient(colors: [
        Color(red: 0.55, green: 0.62, blue: 0.80),
        Color(red: 0.70, green: 0.78, blue: 0.95),
    ])
}
