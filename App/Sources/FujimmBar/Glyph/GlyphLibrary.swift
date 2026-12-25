import AppKit
import ImageIO

/// What an event does under Reduce Motion: motion.json's `reduceMotion`
/// (design/icon/carte-v2/brief/states.md; research/motion.md, MR14).
enum GlyphReduceMotion: String, Sendable {
    /// Switch to the target still at once.
    case instant
    /// Fade to the target still over `GlyphLibrary.crossfadeDuration`.
    case crossfade
    /// A loop: it does not run, and the state's still shows.
    case none
}

/// The menu bar glyph's stills and animations as template images, from the
/// frames `scripts/menubar-glyph.mjs` rendered at build time
/// (`GlyphFrames.generated.swift`). No SVG is read at run time (MR16).
///
/// Keys mirror the file contract: a state name ("checking", "to-back-up", ...)
/// or, for copying at a progress step, "copying@pNNN" with NNN a multiple of
/// 10 on three digits. Event names are motion.json's ("insert", "check-loop",
/// ...).
///
/// The atlases are decoded on first use; each frame becomes an 18 x 18 pt
/// NSImage with a 1x and a 2x bitmap, built once and kept. Frames that render
/// alike share one image, so the last frame of a one-shot is the very image
/// its target still returns.
@MainActor
final class GlyphLibrary {
    static let shared = GlyphLibrary()

    /// The contract's states, in the order of states.md's table.
    nonisolated static let states = [
        "no-card", "not-mounted", "checking", "to-back-up", "copying",
        "copied", "empty", "incomplete", "error",
    ]
    /// How long the fallback takes from an origin with no frame list (the
    /// contract extension), and a Reduce Motion crossfade (MR5).
    nonisolated static let crossfadeDuration: TimeInterval = 0.2
    nonisolated static let pointSize = NSSize(width: 18, height: 18)

    /// Frames per second of every animation.
    let fps = GlyphFrames.fps
    var frameDuration: TimeInterval { 1 / Double(fps) }
    /// Every still key: the states, then "copying@p000" to "copying@p100".
    let stillKeys = GlyphFrames.stillKeys
    /// Every event, in motion.json's order.
    let events = GlyphFrames.eventNames
    /// The design the frames come from, as the generator named it.
    let variant = GlyphFrames.variant

    private var cache: [Int: NSImage] = [:]
    private lazy var atlases: [Atlas] = [
        Atlas(base64: GlyphFrames.atlas1x, cellPixels: 18),
        Atlas(base64: GlyphFrames.atlas2x, cellPixels: 36),
    ]

    private init() {}

    // MARK: Stills

    /// The still for a state or a copying step. An unknown key is a bug: it
    /// asserts in debug builds and shows `no-card` otherwise.
    func still(_ key: String) -> NSImage {
        guard let cell = GlyphFrames.stills[key] else {
            assertionFailure("GlyphLibrary: no still \"\(key)\"")
            return image(cell: GlyphFrames.stills["no-card"] ?? 0)
        }
        return image(cell: cell)
    }

    func hasStill(_ key: String) -> Bool {
        GlyphFrames.stills[key] != nil
    }

    /// The copying step to show for a fraction from `--progress`: rounded
    /// down to 10 %, so 100 % shows only once everything is copied, and the
    /// glyph changes only when the step does (MR9).
    nonisolated static func copyingKey(progress fraction: Double) -> String {
        GlyphState.copying(fraction: fraction).key
    }

    // MARK: Events

    /// The frames of a one-shot from the still now on screen, or nil when
    /// that origin has no frame list (the caller then crossfades to
    /// `target(of:)` over `crossfadeDuration`, or cuts to it when the event
    /// has no animation at all, `animates(_:)`). The origin still is the
    /// frame before the first; the last frame renders exactly as the target
    /// still.
    func animation(_ event: String, from originKey: String) -> [NSImage]? {
        guard let e = GlyphFrames.events[event], !e.loop,
              let i = e.origins.firstIndex(of: originKey), !e.cells[i].isEmpty else { return nil }
        return e.cells[i].map(image(cell:))
    }

    /// A loop's frames; the first is its state's still.
    func loop(_ event: String) -> [NSImage] {
        guard let e = GlyphFrames.events[event], e.loop, let cells = e.cells.first else {
            assertionFailure("GlyphLibrary: no loop \"\(event)\"")
            return []
        }
        return cells.map(image(cell:))
    }

    func isLoop(_ event: String) -> Bool {
        GlyphFrames.events[event]?.loop ?? false
    }

    /// False for an event motion.json lists with an empty `frames`: "no
    /// animation, switch directly" (states.md). The generator refuses
    /// `origins` beside it, so no origin has frames either.
    func animates(_ event: String) -> Bool {
        GlyphFrames.events[event]?.cells.contains { !$0.isEmpty } ?? false
    }

    func reduceMotion(_ event: String) -> GlyphReduceMotion {
        GlyphFrames.events[event].flatMap { GlyphReduceMotion(rawValue: $0.reduceMotion) } ?? .instant
    }

    /// The still the event's default frames start from: motion.json's
    /// `origin`, or the bench's for a manifest that predates it.
    func origin(of event: String) -> String {
        guard let e = GlyphFrames.events[event] else {
            assertionFailure("GlyphLibrary: no event \"\(event)\"")
            return ""
        }
        return e.origin
    }

    /// Every origin with a frame list, the default first.
    func origins(of event: String) -> [String] {
        GlyphFrames.events[event]?.origins ?? []
    }

    /// The still the event rests on: motion.json's `to`, except that a copy
    /// starts at "copying@p000". For a loop, its state.
    func target(of event: String) -> String {
        guard let e = GlyphFrames.events[event] else {
            assertionFailure("GlyphLibrary: no event \"\(event)\"")
            return "no-card"
        }
        return e.target
    }

    /// How long the event's frames from that origin play, or nil without a
    /// frame list.
    func duration(_ event: String, from originKey: String) -> TimeInterval? {
        guard let e = GlyphFrames.events[event], let i = e.origins.firstIndex(of: originKey),
              !e.cells[i].isEmpty else { return nil }
        return Double(e.cells[i].count) / Double(fps)
    }

    // MARK: Frames

    private func image(cell: Int) -> NSImage {
        if let cached = cache[cell] { return cached }
        let image = NSImage(size: Self.pointSize)
        for atlas in atlases {
            image.addRepresentation(atlas.representation(of: cell, size: Self.pointSize))
        }
        image.isTemplate = true
        cache[cell] = image
        return image
    }
}

/// One decoded atlas: the coverage of every cell at one scale.
private struct Atlas {
    let cellPixels: Int
    let width: Int
    let alpha: [UInt8]

    init(base64: String, cellPixels: Int) {
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            preconditionFailure("GlyphFrames: the \(cellPixels) px atlas does not decode; regenerate it")
        }
        // Drawn 1:1 with .copy into the frames' own pixel format, so alpha is
        // taken as stored whatever layout ImageIO decoded the PNG to. The ink
        // is black, which every colour space maps to 0.
        let ctx = Self.context(width: image.width, height: image.height)
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let count = image.width * image.height
        let bytes = ctx.data!.bindMemory(to: UInt8.self, capacity: count * 4)
        var alpha = [UInt8](repeating: 0, count: count)
        for i in 0..<count { alpha[i] = bytes[i * 4 + 3] }
        self.cellPixels = cellPixels
        self.width = image.width
        self.alpha = alpha
    }

    /// The cell as black on transparent, premultiplied sRGB: the pixels
    /// svg2png and the motion bench render.
    func representation(of cell: Int, size: NSSize) -> NSBitmapImageRep {
        let px = cellPixels
        let x0 = (cell % GlyphFrames.columns) * px
        let y0 = (cell / GlyphFrames.columns) * px
        let ctx = Self.context(width: px, height: px)
        let bytes = ctx.data!.bindMemory(to: UInt8.self, capacity: px * px * 4)
        for y in 0..<px {
            for x in 0..<px {
                bytes[(y * px + x) * 4 + 3] = alpha[(y0 + y) * width + x0 + x]
            }
        }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        rep.size = size
        return rep
    }

    /// Rows from the top in memory, as in the PNG and the generator.
    static func context(width: Int, height: Int) -> CGContext {
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }
}
