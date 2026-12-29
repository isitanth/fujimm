import AppKit

/// What the status item would receive while the director plays a list of
/// states: the real director, renderer, player and frames, on a simulated
/// clock stepped at the frame rate. No status item, no Timer, no waiting:
/// `--glyph-snapshot` draws it as film strips, and the tests read it.
@MainActor
enum GlyphRecording {
    struct Frame {
        /// Seconds from the first step.
        let time: TimeInterval
        let image: NSImage
    }

    /// Each image as it reached the item, and each description, apart: a
    /// new description goes out with the image already there.
    struct Result {
        var frames: [Frame] = []
        var descriptions: [(time: TimeInterval, text: String)] = []
    }

    /// - Parameters:
    ///   - steps: the states, as the demo plays them (GlyphDemo.timeline).
    ///   - reduceMotion: the system setting to play them under.
    ///   - visibleUntil: the item stops being visible at that time, if set.
    static func record(
        _ steps: [GlyphDemo.Step],
        library: GlyphLibrary = .shared,
        reduceMotion: Bool = false,
        visibleUntil: TimeInterval? = nil
    ) -> Result {
        var t: TimeInterval = 0
        var result = Result()
        let renderer = GlyphRenderer(library: library, now: { t }) { image, text in
            if image !== result.frames.last?.image { result.frames.append(Frame(time: t, image: image)) }
            if text != result.descriptions.last?.text { result.descriptions.append((t, text)) }
        }
        let director = GlyphDirector(output: renderer, catalog: library, now: { t }, usesTimer: false)
        director.setReduceMotion(reduceMotion)
        let pass = GlyphDemo.timeline(steps, after: nil) {
            GlyphDemo.lead(from: $0, to: $1, library: library, reduceMotion: reduceMotion)
        }
        guard let first = pass.entries.first else { return result }
        director.show(first.step.summary)

        let dt = 1 / Double(library.fps)
        var next = 1
        var tick = 0
        while t < pass.end {
            tick += 1
            t = Double(tick) * dt
            if let hidden = visibleUntil, t >= hidden, !director.isPaused { director.setVisible(false) }
            while next < pass.entries.count, pass.entries[next].at <= t + 1e-9 {
                director.update(pass.entries[next].step.summary)
                next += 1
            }
            // Each wake applies what is due and asks for the next deadline,
            // so this ends; the bound only guards against a regression.
            var wakes = 0
            while let deadline = director.wakeDeadline, deadline <= t + 1e-9, wakes < 10 {
                director.wake()
                wakes += 1
            }
            renderer.tick()
        }
        return result
    }
}

extension GlyphSnapshots {
    /// The storyboards as the app plays them: every image the status item
    /// receives, in order, with the time it arrives. A dot marks the first
    /// image at or after a new description; the descriptions are listed
    /// under the strip with their own times.
    static func writeStoryboards(to directory: URL, library: GlyphLibrary, bar: Bar) throws -> [String] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let boards: [(String, String, [GlyphDemo.Step])] = [
            ("happy-path", "Storyboard 1, happy path", GlyphDemo.happyPath),
            ("trouble", "Storyboard 2, trouble", GlyphDemo.trouble),
        ]
        var written: [String] = []
        for (file, title, steps) in boards {
            for reduceMotion in [false, true] {
                let recording = GlyphRecording.record(steps, library: library, reduceMotion: reduceMotion)
                let name = file + (reduceMotion ? "-reduce-motion" : "") + ".png"
                let heading = "\(title)\(reduceMotion ? ", Reduce Motion on" : ""): "
                    + "\(recording.frames.count) images sent to the item over "
                    + String(format: "%.1f s", recording.frames.last?.time ?? 0)
                    + " (GlyphDirector through StatusItemPlayer, simulated clock, \(library.fps) fps)"
                try storyboardSheet(heading: heading, recording: recording, bar: bar)
                    .write(to: directory.appendingPathComponent(name))
                written.append(name)
            }
        }
        return written
    }

    private static func storyboardSheet(heading: String, recording: GlyphRecording.Result, bar: Bar) -> Canvas {
        let frames = recording.frames
        let notes = recording.descriptions
        let perRow = 25
        let cell = tileWidth + 2
        let rowHeight = tileHeight + 16
        let rows = max(1, (frames.count + perRow - 1) / perRow)
        let width = 20 + perRow * cell
        let height = 36 + rows * rowHeight + 10 + notes.count * 15 + 10
        let canvas = Canvas(width: width, height: height, background: sheetBackground)
        canvas.text(heading, x: 10, y: 10, size: 13, bold: true)

        var described = Set(notes.map { ($0.time * 1000).rounded() })
        for (i, frame) in frames.enumerated() {
            let x = 10 + (i % perRow) * cell
            let y = 36 + (i / perRow) * rowHeight
            canvas.fill(x: x, y: y, width: tileWidth, height: tileHeight, bar.background)
            canvas.glyph(frame.image, scale: 2, bar: bar, x: x + 4, y: y + 6)
            // The first frame at or after a new description carries its dot.
            let due = described.filter { $0 <= (frame.time * 1000).rounded() }
            described.subtract(due)
            canvas.text((due.isEmpty ? "" : "• ") + String(format: "%.2f", frame.time), x: x + 2, y: y + tileHeight + 1, size: 9)
        }
        var y = 36 + rows * rowHeight + 10
        for (time, text) in notes {
            canvas.text(String(format: "• %.2f s  ", time) + text, x: 10, y: y, size: 11)
            y += 15
        }
        return canvas
    }
}
