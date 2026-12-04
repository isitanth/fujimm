import Foundation

/// Machine-readable progress, for a caller that cannot see the human one.
///
/// `Term.status` writes to a tty only — deliberately, so piping to a file stays
/// clean — and `--json` suppresses it besides. A program driving fujimm
/// therefore saw nothing at all until the summary appeared, which for a full
/// card is several minutes of a progress bar that cannot move.
///
/// The line shape is contract (docs/menubar-app.md, "CLI contract"):
///
///     {"event":"progress","index":60,"total":144,
///      "file":"2026-08-05/Photos/DSCF6892.RAF",
///      "bytesDone":3420000000,"bytesTotal":12600000000,
///      "rate":123700000,"eta":124}
///
/// `rate` and `eta` are optional and omitted while there is nothing to divide
/// by; a consumer that requires them would otherwise be fed a zero or an
/// infinity on the first line.
final class ProgressReporter {
    private let total: Int
    private let totalBytes: Int64
    private let start: Date

    /// Inside one file the line repeats at most this often. A 4 MB chunk off a
    /// fast reader arrives every few milliseconds; a progress bar cannot use
    /// more than ten updates a second, and a caller parsing JSON per chunk
    /// would spend more time on that than on the copy.
    private let minimumInterval: TimeInterval = 0.1
    private var lastTick: Date

    init(total: Int, totalBytes: Int64, start: Date = Date()) {
        self.total = total
        self.totalBytes = totalBytes
        self.start = start
        self.lastTick = start
    }

    /// A file boundary: always emitted, whatever the throttle says, because it
    /// is the line that changes `file` and `index`.
    func file(index: Int, path: String, bytesDone: Int64) {
        emit(index: index, path: path, bytesDone: bytesDone)
    }

    /// Progress inside the file that is currently being copied. Dropped unless
    /// `minimumInterval` has passed since the last line of any kind.
    func tick(index: Int, path: String, bytesDone: Int64) {
        guard Date().timeIntervalSince(lastTick) >= minimumInterval else { return }
        emit(index: index, path: path, bytesDone: bytesDone)
    }

    private func emit(index: Int, path: String, bytesDone: Int64) {
        let now = Date()
        lastTick = now

        var line = """
        {"event":"progress","index":\(index),"total":\(total),\
        "file":\(jsonString(path)),"bytesDone":\(bytesDone),\
        "bytesTotal":\(totalBytes)
        """

        let elapsed = now.timeIntervalSince(start)
        if elapsed > 0.001, bytesDone > 0 {
            let rate = Double(bytesDone) / elapsed
            line += ",\"rate\":\(Int64(rate))"
            if totalBytes > bytesDone {
                line += ",\"eta\":\(Int((Double(totalBytes - bytesDone) / rate).rounded()))"
            } else {
                line += ",\"eta\":0"
            }
        }

        print(line + "}")
        // stdout is block-buffered when it is a pipe, which is exactly the case
        // these lines exist for: without this they would arrive in 4 KB bursts,
        // or all at once at exit.
        fflush(stdout)
    }
}
