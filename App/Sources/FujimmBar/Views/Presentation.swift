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

    /// "22 of 128 GB", or "388 GB of 1 TB" when the units differ.
    static func bytes(_ used: Int64, of total: Int64) -> String {
        let used = bytes(used), total = bytes(total)
        guard let space = used.lastIndex(of: " "), total.hasSuffix(used[space...]) else { return "\(used) of \(total)" }
        return "\(used[..<space]) of \(total)"
    }

    /// Whole percents, as the locale writes them: "41%", "41 %".
    static func percent(_ whole: Int) -> String {
        whole.formatted(.percent)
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
    var title: String {
        switch self {
        case .unknown: "Not checked"
        case .checking: "Checking…"
        case .empty: "Empty card"
        case .notBackedUp: "Not backed up"
        case .partial: "Partly backed up"
        case .backedUp: "Backed up"
        case .backedUpExcept(let files, _): files > 0 ? "Backed up, with files left out" : "Nothing to copy"
        case .importing: "Importing…"
        case .failed: "Could not be checked"
        }
    }

    /// The colour of the bar. The words beside it say the same thing: colour
    /// is never the only sign.
    var tint: Color {
        switch self {
        case .backedUp: .green
        case .notBackedUp, .partial, .backedUpExcept: .orange
        case .importing: .accentColor
        case .failed: .red
        case .checking, .empty, .unknown: .secondary
        }
    }
}

extension Leftovers {
    /// Why something stays on the card: "fujimm does not copy these .CR3
    /// files", "1 folder could not be read". Empty when nothing does. "These",
    /// because it does copy an .XMP that sits beside its photo, and counts
    /// here only the ones that do not.
    var explanation: String {
        var reasons: [String] = []
        if unreadableFolders > 0 {
            reasons.append(unreadableFolders == 1
                ? "1 folder could not be read"
                : "\(unreadableFolders) folders could not be read")
        }
        if files > 0 { reasons.append("fujimm does not copy these \(kinds)") }
        return reasons.joined(separator: ", ")
    }

    /// ".CR3 files", ".CR3 and .XMP files", ".CR3, .XMP and other files": the
    /// most numerous first, then by name.
    private var kinds: String {
        let noExtension = "(none)"
        let named = extensions
            .filter { $0.key != noExtension && $0.value > 0 }
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map { "." + $0.key }
        guard !named.isEmpty else { return "files without an extension" }
        let hasOthers = named.count > 2 || extensions[noExtension, default: 0] > 0
        let shown = named.prefix(2) + (hasOthers ? ["other"] : [])
        return shown.dropLast().joined(separator: ", ")
            + (shown.count > 1 ? " and " : "") + shown.last! + " files"
    }
}

/// Where the backup goes, in words: a volume of its own by its name, a folder
/// on the startup disk as what it is.
enum BackupPlace: Hashable, Sendable {
    case volume(String)
    case folder

    init(_ destination: URL) {
        self = DestinationInfo.externalVolumeName(of: destination).map(Self.volume) ?? .folder
    }

    /// "144 files to copy" + this.
    var to: String {
        switch self {
        case .volume(let name): "to \(name)"
        case .folder: "to the backup folder"
        }
    }

    /// "All 245 files are" + this.
    var on: String {
        switch self {
        case .volume(let name): "on \(name)"
        case .folder: "in the backup folder"
        }
    }
}

extension CardItem {
    /// The line under the bar: what there is to do, or why there is nothing.
    /// Nil when `warning` says it all.
    func caption(_ place: BackupPlace) -> String? {
        switch state {
        case .notBackedUp(let files, _):
            files > 0 ? "\(Fmt.files(files)) to copy \(place.to)" : nil
        case .partial(let done, let total, _):
            total > done ? "\(Fmt.files(total - done)) to copy \(place.to)" : nil
        case .backedUp(let files):
            files == 1 ? "The file is \(place.on)" : "All \(Fmt.files(files)) are \(place.on)"
        case .backedUpExcept:
            nil
        case .checking:
            "Comparing the card with the backup…"
        case .importing(let progress):
            progress.statusLine
        case .empty:
            "No photos or videos on this card"
        case .failed(let message):
            message
        case .unknown:
            "Not checked yet"
        }
    }

    /// What stays on the card whatever is copied, and why.
    var warning: String? {
        guard let leftovers = figures?.leftovers, !leftovers.isEmpty else { return nil }
        return leftovers.explanation
    }

    /// Opposite the percentage: "13 GB left", "2m 4s left", "3 files left out".
    var remainder: String? {
        switch state {
        case .notBackedUp(let files, let bytes):
            Self.left(files: files, bytes: bytes)
        case .partial(let done, let total, let bytes):
            Self.left(files: total - done, bytes: bytes)
        case .importing(let progress):
            progress.eta.map { "\(Fmt.duration($0)) left" }
        case .backedUp:
            "Nothing left"
        case .backedUpExcept(_, let leftovers):
            "\(Fmt.files(leftovers.files)) left out"
        case .checking, .empty, .failed, .unknown:
            nil
        }
    }

    private static func left(files: Int, bytes: Int64) -> String? {
        if bytes > 0 { return "\(Fmt.bytes(bytes)) left" }
        return files > 0 ? "\(Fmt.files(files)) left" : nil
    }
}

extension ImportProgress {
    /// "60 of 144 · DSCF6892.RAF · 124 MB/s"
    var statusLine: String {
        var parts: [String] = []
        if total > 0 { parts.append("\(index) of \(total)") }
        parts.append((file as NSString).lastPathComponent)
        if bytesPerSecond > 0 { parts.append(Fmt.rate(bytesPerSecond)) }
        return parts.joined(separator: " · ")
    }
}

extension PanelZone {
    var title: String {
        switch self {
        case .mounted: "Mounted"
        case .unmounted: "Not mounted"
        }
    }

    /// Shown when no volume is in it.
    var placeholder: String {
        switch self {
        case .mounted: "Nothing mounted"
        case .unmounted: "Nothing here"
        }
    }
}

extension PanelDevice {
    /// Filled while mounted, an outline while not: the zone is not the only
    /// sign.
    var symbol: String {
        let name = isCard || volume?.isInSDSlot == true ? "sdcard" : "externaldrive"
        return isMounted ? name + ".fill" : name
    }

    /// The line under the name.
    func subtitle(isBackupDisk: Bool) -> String {
        switch zone {
        case .mounted:
            if let info = card?.info {
                return "\(info.fujifilm ? "Fujifilm" : "Camera") card · "
                    + Fmt.bytes(info.capacity - info.free, of: info.capacity)
            }
            guard let volume else { return "" }
            if isBackupDisk {
                return "Backup disk · " + (volume.freeSpace.map { "\(Fmt.bytes($0)) free" } ?? Fmt.bytes(volume.totalSize))
            }
            let used = volume.freeSpace.map { Fmt.bytes(volume.totalSize - $0, of: volume.totalSize) }
            return "\(volume.busProtocol ?? "External") · " + (used ?? Fmt.bytes(volume.totalSize))
        case .unmounted:
            let size = Fmt.bytes(volume?.totalSize ?? 0)
            if isBackupDisk { return "Backup disk · \(size)" }
            guard isCard else { return "\(volume?.busProtocol ?? "External") · \(size)" }
            return "Card · " + (card?.figures?.savedPercent.map { "\(Fmt.percent($0)) saved" } ?? size)
        }
    }

    /// What VoiceOver says when it has changed zone.
    var arrival: String {
        switch zone {
        case .mounted: "\(name) mounted"
        case .unmounted: "\(name) unmounted"
        }
    }
}

extension DiskOperation {
    /// What VoiceOver says while it runs, before the volume's name.
    var inProgress: String {
        switch self {
        case .mount: "Mounting"
        case .unmount: "Unmounting"
        case .eject: "Ejecting"
        }
    }

    /// Why it did not work, from diskutil's own message: "Not unmounted: in
    /// use by Photos". A volume in use is the usual reason, and diskutil
    /// names the process by its path.
    func problem(_ message: String) -> String {
        let what = switch self {
        case .mount: "Not mounted"
        case .unmount: "Not unmounted"
        case .eject: "Not ejected"
        }
        return "\(what): " + (Self.user(in: message).map { "in use by \($0)" } ?? Notice.reason(message))
    }

    /// "Photos" in "... dissented by PID 437 (/Applications/Photos.app/...)".
    private static func user(in message: String) -> String? {
        guard let match = message.firstMatch(of: /dissented by PID \d+ \((\/.+)\)/) else { return nil }
        let parts = match.1.split(separator: "/")
        let app = parts.first { $0.hasSuffix(".app") }?.dropLast(".app".count)
        return (app ?? parts.last).map(String.init)
    }
}

extension ImportOutcome {
    /// What the card's tile says of an import that did not go to the end; nil
    /// when there is nothing to explain.
    var problem: String? {
        switch self {
        case .finished, .stopped: nil
        case .incomplete(let summary): Notice.problems(summary)
        case .failed(let message): Notice.reason(message)
        case .interrupted: "Interrupted before the end. Back up again to resume."
        }
    }
}

extension DayState {
    var icon: PanelIcon {
        switch self {
        case .backedUp: .palette("checkmark.circle.fill", .white, .green)
        case .partial: .tinted("circle.lefthalf.filled", .orange)
        case .missing: .symbol("circle.dashed")
        case .unknown: .symbol("circle")
        }
    }

    var title: String {
        switch self {
        case .backedUp: "backed up"
        case .partial(let left): "\(Fmt.files(left)) left"
        case .missing: "not backed up"
        case .unknown: "not checked"
        }
    }

    var needsBackup: Bool {
        switch self {
        case .partial, .missing: true
        case .backedUp, .unknown: false
        }
    }
}

// MARK: - Settings: open at login

/// What the "Open at login" row in Settings shows. A value, so every status
/// and placement can be checked without the system (LoginItemTests).
struct LoginItemRow: Hashable, Sendable {
    var isOn: Bool
    /// Whether the toggle can be switched.
    var isEnabled: Bool
    /// One line under the toggle, when there is something to say.
    var note: String?
    var noteIsError: Bool
    /// "Open Login Items…", for a registration the user still has to allow.
    var showsApprovalButton: Bool

    static let approvalButtonTitle = "Open Login Items…"

    /// - Parameters:
    ///   - status: the system's answer, nil when it was not asked (this copy
    ///     cannot register).
    ///   - placement: where this copy of the app runs from.
    ///   - error: what the last register() or unregister() threw, if it did.
    init(status: LoginItemStatus?, placement: AppPlacement, error: String? = nil) {
        guard placement == .applications else {
            // Nothing to switch: registering from App/build or a swift run
            // would leave a login item that breaks when the bundle moves.
            self.init(
                isOn: status == .enabled, isEnabled: false,
                note: "Open at login needs FujimmBar in the Applications folder.",
                noteIsError: false, showsApprovalButton: false
            )
            return
        }
        let approval = status == .requiresApproval
        self.init(
            isOn: status == .enabled,
            isEnabled: status != nil,
            note: error ?? (approval
                ? "Allow FujimmBar in System Settings, under Login Items."
                : nil),
            noteIsError: error != nil,
            showsApprovalButton: approval
        )
    }

    init(isOn: Bool, isEnabled: Bool, note: String?, noteIsError: Bool, showsApprovalButton: Bool) {
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.note = note
        self.noteIsError = noteIsError
        self.showsApprovalButton = showsApprovalButton
    }
}

// MARK: - Notifications

/// One notification, as words and an optional action. Built from a BarEvent
/// by a pure function, so which event says what is tested without the
/// notification center (NotificationTests).
struct Notice: Hashable, Sendable {
    /// A later notice with the same id replaces this one in Notification
    /// Center: one per card for insertions, one for the last import.
    var id: String
    var title: String
    var body: String
    /// The card a "Back up" action applies to, by volume UUID. Nil when the
    /// notice offers no action.
    var backUpVolumeUUID: String?

    static let backUpCategory = "card-inserted"
    static let backUpAction = "back-up"
    static let backUpActionTitle = "Back up"
    static let volumeUUIDKey = "volumeUUID"

    /// Nil when the event is not worth a notification: a Stop the user
    /// pressed is not a failure.
    init?(_ event: BarEvent) {
        switch event {
        case .cardInserted(let name, let uuid, let state):
            self.init(
                id: "inserted-\(uuid)",
                title: "Fujifilm card inserted",
                body: "\(name) · " + Self.insertedDetail(state),
                // The same rule as the panel's button: a notification never
                // offers what the panel would not.
                backUpVolumeUUID: state.canImport ? uuid : nil
            )

        case .importEnded(let card, let day, let outcome):
            let what = day.map { "\(card), \(Fmt.shortDay($0))" } ?? card
            switch outcome {
            case .stopped:
                return nil
            case .finished(let summary):
                self.init(id: "import", title: "Import finished", body: "\(what) · " + Self.figures(summary))
            case .incomplete(let summary):
                self.init(id: "import", title: "Import incomplete", body: "\(what) · " + Self.problems(summary))
            case .failed(let message):
                self.init(id: "import", title: "Import failed", body: "\(what) · " + Self.reason(message))
            case .interrupted:
                self.init(
                    id: "import", title: "Import interrupted",
                    body: "\(what) · Stopped before the end, not from the panel. Back up again to resume."
                )
            }
        }
    }

    init(id: String, title: String, body: String, backUpVolumeUUID: String? = nil) {
        self.id = id
        self.title = title
        self.body = body
        self.backUpVolumeUUID = backUpVolumeUUID
    }

    private static func insertedDetail(_ state: BackupState) -> String {
        switch state {
        case .notBackedUp(let files, let bytes):
            "Not backed up · \(Fmt.files(files)) · \(Fmt.bytes(bytes))"
        case .partial(let done, let total, let remaining):
            "Partly backed up · \(done) of \(total) files saved · \(Fmt.bytes(remaining)) to copy"
        case .backedUp(let files):
            files == 1
                ? "Backed up · the file is in the backup folder"
                : "Backed up · all \(Fmt.files(files)) are in the backup folder"
        case .backedUpExcept(_, let leftovers):
            "\(state.title) · \(leftovers.explanation)"
        case .empty:
            "No photos or videos on this card"
        case .failed(let message):
            "Could not be checked: " + reason(message)
        case .unknown, .checking, .importing:
            state.title
        }
    }

    /// "Copied 8 files · 3.5 GB · 37s", or that nothing was new; and what the
    /// run left on the card, since "finished" reads as safe to format.
    private static func figures(_ summary: RunSummary) -> String {
        let copied = (summary.copied ?? 0) + (summary.renamed ?? 0)
        var parts = [copied > 0 ? "Copied \(Fmt.files(copied))" : "Nothing new to copy"]
        if copied > 0 {
            if let bytes = summary.bytes { parts.append(Fmt.bytes(bytes)) }
            if let seconds = summary.seconds { parts.append(Fmt.duration(seconds.rounded())) }
        }
        let leftOut = Leftovers(report: summary).files
        if leftOut > 0 { parts.append("\(Fmt.files(leftOut)) left out") }
        return parts.joined(separator: " · ")
    }

    /// Exit 3: how many files failed and folders could not be read, and the
    /// first reason, so the notification says what to look at.
    static func problems(_ summary: RunSummary) -> String {
        let failures = summary.failures ?? []
        let unreadable = summary.unreadable ?? []
        var counts: [String] = []
        if !failures.isEmpty {
            counts.append("\(Fmt.files(failures.count)) could not be copied")
        }
        if !unreadable.isEmpty {
            counts.append(unreadable.count == 1
                ? "1 folder could not be read"
                : "\(unreadable.count) folders could not be read")
        }
        guard let first = failures.first ?? unreadable.first else {
            return "Some files could not be copied"
        }
        let name = URL(fileURLWithPath: first.path).lastPathComponent
        return counts.joined(separator: ", ") + ". First: \(name), \(reason(first.reason))"
    }

    /// fujimm's stderr as one line for a notification: the first line without
    /// its "error:" prefix, and the indented detail under it when there is
    /// one. "error: not enough space at /x." over "  need 22 GB, free 12 GB"
    /// reads "Not enough space at /x. Need 22 GB, free 12 GB": the figures
    /// are what says how much room to make.
    static func reason(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard let i = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return text
        }
        var head = lines[i].trimmingCharacters(in: .whitespaces)
        if head.lowercased().hasPrefix("error:") {
            head = String(head.dropFirst("error:".count)).trimmingCharacters(in: .whitespaces)
        }
        if i + 1 < lines.count, let lead = lines[i + 1].first, lead == " " || lead == "\t" {
            let detail = lines[i + 1].trimmingCharacters(in: .whitespaces)
            if !detail.isEmpty { head += " " + capitalizedFirst(detail) }
        }
        return capitalizedFirst(head)
    }

    private static func capitalizedFirst(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }
}

// MARK: - Menu bar glyph

extension GlyphSummary {
    /// The status item's accessibility label and tooltip: one per state,
    /// set when the glyph changes, never per frame (research/motion.md,
    /// MR17). Never "button" or "icon": VoiceOver says what the item is.
    /// "fujimm, no card", "fujimm, importing, 40 percent",
    /// "fujimm, 2 cards, importing, 40 percent".
    var accessibilityDescription: String {
        guard count > 1 else { return "fujimm, " + phrase(withCard: true) }
        return "fujimm, \(count) cards, " + phrase(withCard: false)
    }

    /// What the state says, in the panel's words. With several cards the
    /// count says which cards are meant, so "card" is dropped.
    private func phrase(withCard: Bool) -> String {
        let card = withCard ? "card " : ""
        switch state {
        case .noCard:
            return "no card"
        case .notMounted:
            // The stand-in may not be a card, and the panel does not call it
            // one either.
            return (withCard ? (detail == .standIn ? "volume " : "card ") : "") + "not mounted"
        case .checking:
            return withCard ? "checking card" : "checking"
        case .toBackUp:
            return card + (detail == .partlyBackedUp ? "partly backed up" : "not backed up")
        case .copying(let step):
            return "importing, \(min(max(step, 0), 10) * 10) percent"
        case .copied:
            return card + "backed up"
        case .empty:
            return withCard ? "nothing to import on the card" : "nothing to import"
        case .incomplete:
            return detail == .leftovers
                ? card + "backed up, except files fujimm does not copy"
                : "import incomplete"
        case .error:
            return detail == .checkFailed ? card + "could not be checked" : "import failed"
        }
    }
}
