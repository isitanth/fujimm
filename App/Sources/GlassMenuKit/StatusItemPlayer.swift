import AppKit

/// Plays template-image frames on a menu bar item: a still, a one-shot that
/// rests on a still, a loop, or a crossfade between two images.
///
/// It owns no status item. Each image it wants on screen goes to `display`
/// (for example `MenuBarPanel.setImage`), so the system keeps drawing the
/// glyph as a template: light and dark bars, the highlighted item, inactive
/// displays. Frames are plain `NSImage`s; what they mean is the caller's.
///
/// One clock at most, and only while something moves: a repeating Timer at
/// the frame rate, with a tolerance of a tenth of a frame, in the common run
/// loop modes so it keeps running while a menu tracks. It is invalidated the
/// moment a one-shot or a crossfade ends, or a still is shown. Frames are
/// chosen from the time since the start, not counted per tick, so a late
/// tick skips a frame instead of stretching the animation.
///
/// A new command cuts the one running at once, and the cut command's
/// completion is dropped: it runs only when its animation reaches its end,
/// or when `finish()` jumps there.
@MainActor
public final class StatusItemPlayer {
    public let framesPerSecond: Double
    /// The image last sent to `display`.
    public private(set) var current: NSImage?
    /// True while a one-shot, a loop or a crossfade runs (the clock is on).
    public var isAnimating: Bool { run != nil }
    /// True while a loop runs.
    public var isLooping: Bool {
        if case .loop = run?.kind { return true }
        return false
    }

    private let display: (NSImage) -> Void
    private var run: Run?
    private var timer: Timer?
    /// The step last shown, so two ticks on one step draw once.
    private var lastStep = 0
    /// The clock the frames follow, in seconds. A test, or an offline
    /// render of what the item would receive, sets its own and calls
    /// `tick()` itself.
    public var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private struct Run {
        enum Kind {
            case oneShot(frames: [NSImage], rest: NSImage?)
            case loop(frames: [NSImage])
            case crossfade(from: NSImage, to: NSImage, steps: Int)
        }
        let kind: Kind
        let start: TimeInterval
        let completion: (() -> Void)?
    }

    /// - Parameters:
    ///   - framesPerSecond: the frames' rate, also the clock's.
    ///   - display: puts an image on the menu bar item.
    public init(framesPerSecond: Double = 25, display: @escaping (NSImage) -> Void) {
        precondition(framesPerSecond > 0, "StatusItemPlayer: framesPerSecond must be positive")
        self.framesPerSecond = framesPerSecond
        self.display = display
    }

    // MARK: Commands

    /// Shows one image and stops whatever was running.
    public func show(_ image: NSImage) {
        stopClock()
        put(image)
    }

    /// Plays the frames once, from the first one now, then shows `rest` (the
    /// last frame stays when it is nil), stops the clock and calls
    /// `completion`. With no frames, it goes straight to the end.
    public func play(_ frames: [NSImage], restingOn rest: NSImage? = nil, completion: (() -> Void)? = nil) {
        stopClock()
        guard let first = frames.first else {
            if let rest { put(rest) }
            completion?()
            return
        }
        put(first)
        startClock(Run(kind: .oneShot(frames: frames, rest: rest), start: now(), completion: completion))
    }

    /// Plays the frames in a loop, from the first one now, until another
    /// command or `finish()`.
    public func loop(_ frames: [NSImage]) {
        stopClock()
        guard let first = frames.first else { return }
        put(first)
        if frames.count > 1 {
            startClock(Run(kind: .loop(frames: frames), start: now(), completion: nil))
        }
    }

    /// Fades from the image on screen to `image` over `duration`, then calls
    /// `completion`. Each step is drawn at the scale of the context it lands
    /// in, from both images' own bitmaps for that scale, never by resampling
    /// a picture of the first; the two coverages add up (plus-lighter), so
    /// ink the images share holds its weight through the fade.
    public func crossfade(to image: NSImage, duration: TimeInterval, completion: (() -> Void)? = nil) {
        stopClock()
        let steps = Int((duration * framesPerSecond).rounded())
        guard let from = current, from !== image, steps > 0 else {
            put(image)
            completion?()
            return
        }
        startClock(Run(kind: .crossfade(from: from, to: image, steps: steps), start: now(), completion: completion))
    }

    /// Jumps to where the running animation rests: a one-shot's rest image
    /// (or last frame), a crossfade's destination, a loop's first frame.
    /// Stops the clock and runs the pending completion. For Reduce Motion
    /// turning on mid-animation, or the screens going to sleep.
    public func finish() {
        guard let run else { return }
        stopClock()
        switch run.kind {
        case .oneShot(let frames, let rest):
            if let image = rest ?? frames.last { put(image) }
        case .loop(let frames):
            if let first = frames.first { put(first) }
        case .crossfade(_, let to, _):
            put(to)
        }
        run.completion?()
    }

    // MARK: Clock

    private func startClock(_ run: Run) {
        self.run = run
        lastStep = 0
        let interval = 1 / framesPerSecond
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            // Scheduled on the main run loop just below.
            MainActor.assumeIsolated { self.tick() }
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
        run = nil
    }

    /// Shows the frame due now. The Timer calls it; a caller with its own
    /// clock (`now`) calls it instead of waiting on the Timer.
    public func tick() {
        guard let run else { return stopClock() }
        // The nearest frame boundary, so a tick a few milliseconds early or
        // late still lands on its own frame.
        let step = max(0, Int(((now() - run.start) * framesPerSecond).rounded()))
        // Step 0 went up when the command ran.
        guard step != lastStep else { return }
        lastStep = step
        switch run.kind {
        case .oneShot(let frames, let rest):
            if step < frames.count {
                put(frames[step])
            } else {
                stopClock()
                if let rest { put(rest) }
                run.completion?()
            }
        case .loop(let frames):
            put(frames[step % frames.count])
        case .crossfade(let from, let to, let steps):
            if step < steps {
                put(Self.crossfadeFrame(from: from, to: to, progress: Double(step) / Double(steps)))
            } else {
                stopClock()
                put(to)
                run.completion?()
            }
        }
    }

    private func put(_ image: NSImage) {
        guard image !== current else { return }
        current = image
        display(image)
    }

    /// One step of a crossfade: `from` at 1 - progress and `to` at progress,
    /// added, so the result is a linear mix of the two. A drawing handler, so
    /// AppKit renders it at the scale of wherever it lands and each image
    /// draws its own bitmap for that scale; nothing is resampled. Template
    /// when `to` is.
    ///
    /// Nonisolated: NSImage may run the handler on whatever thread draws the
    /// image, and a handler made in a main-actor method would inherit that
    /// isolation and trap when drawn off the main thread under Swift 6.
    nonisolated public static func crossfadeFrame(from: NSImage, to: NSImage, progress: Double) -> NSImage {
        let t = min(max(progress, 0), 1)
        let image = NSImage(size: to.size, flipped: false) { rect in
            from.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1 - t)
            to.draw(in: rect, from: .zero, operation: .plusLighter, fraction: t)
            return true
        }
        image.isTemplate = to.isTemplate
        return image
    }
}
