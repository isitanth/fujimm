import AppKit
import GlassMenuKit
import SwiftUI

// Entry point.
//
//   swift run FujimmBar                    demo data, no card needed
//   swift run FujimmBar --live             the fujimm binary + diskutil
//   swift run FujimmBar --tune             the real panel in motion on demo data, with
//                                          its spring and its glass on sliders
//   swift run FujimmBar --snapshot <dir>   every panel state as PNG, on simulated glass,
//                                          light and dark
//   swift run FujimmBar --window-snapshot <dir>   the same through a real AppKit window
//   swift run FujimmBar --glyph-snapshot <dir>    the shipped menu bar glyph frames as PNG
//   swift run FujimmBar --glyph-demo       the glyph plays the brief's storyboards
//                                          (FUJIMM_GLYPH_DEMO=1 for the bundled app)
//   swift run FujimmBar --probe [--live]   print what the engine sees, exit

@main
enum FujimmBarMain {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            exit(Snapshots.write(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
        }
        if let i = args.firstIndex(of: "--window-snapshot"), i + 1 < args.count {
            exit(Snapshots.writeHosted(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
        }
        if let i = args.firstIndex(of: "--glyph-snapshot"), i + 1 < args.count {
            exit(GlyphSnapshots.write(to: URL(fileURLWithPath: args[i + 1], isDirectory: true)))
        }
        if args.contains("--probe") {
            Task {
                exit(await Probe.run())
            }
            dispatchMain()
        }
        FujimmBarApp.main()
    }
}

/// Headless check of the engine and disk layer: the same calls the panel
/// makes, printed instead of drawn.
@MainActor
enum Probe {
    static func run() async -> Int32 {
        let store = BarStore.makeDefault()
        print("engine   \(store.engineDescription)")
        print("dest     \(store.destination.path)")
        await store.refresh(.launch)
        if let error = store.lastError {
            print("error    \(error)")
            return 1
        }
        if store.cards.isEmpty { print("cards    none") }
        for card in store.cards {
            print("card     \(card.info.name)  \(card.info.path)  fujifilm=\(card.info.fujifilm)  disk=\(card.device?.identifier ?? "?")")
            print("         \(card.state.title)  \(card.savedPercent.map(Fmt.percent) ?? "…")"
                  + "  \(card.caption(BackupPlace(store.destination)) ?? "")")
            if let warning = card.warning { print("         \(warning)") }
            // One line per day, with its state: that state comes from the
            // summary's `byDay`, so this is also how to see from a terminal
            // whether the fujimm on PATH is new enough to report it. Against
            // 1.1.1 every day reads "Not checked".
            for day in card.days {
                print("         \(day.day)  \(day.state.title)"
                      + "  \(day.photos)P \(day.videos)V"
                      + (day.bytes.map { "  \(Fmt.bytes($0))" } ?? ""))
            }
        }
        for device in store.otherDevices {
            print("device   \(device.name)  \(device.identifier)  \(device.mountPoint ?? "not mounted")  \(Fmt.bytes(device.totalSize))  \(device.busProtocol ?? "")")
        }
        // What the menu bar glyph would show, and say, for this state.
        let glyph = store.glyphSummary
        print("glyph    \(glyph.state.key)  \"\(glyph.accessibilityDescription)\"")
        return 0
    }
}

struct FujimmBarApp: App {
    @State private var store: BarStore
    /// The menu bar item and its panel. Not a `MenuBarExtra`, whose window
    /// draws one glass of its own: the panel is two, and they are the only
    /// surfaces (GlassMenuKit, `MenuBarPanel`).
    @State private var menuBar: MenuBarPanel
    /// The animated glyph in that item, following the store.
    @State private var glyph: MenuBarGlyph

    init() {
        // No Dock icon, no main menu: a menu bar app. The bundle's Info.plist
        // sets LSUIElement, which is the proper way and applies before launch;
        // this call is for `swift run`, where there is no Info.plist at all and
        // without it the mockup takes a Dock icon and a menu bar.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
        let store = BarStore.makeDefault()
        let tuning = MotionTuning.isRequested ? MotionTuning() : nil
        let menuBar = MenuBarPanel(title: "fujimm", onOpen: { store.panelDidAppear() }) {
            if let tuning {
                TunedPanel(store: store, tuning: tuning)
            } else {
                FujimmPanel(store: store)
            }
        }
        // Here, before launch finishes, as Apple wants the notification
        // center's delegate set; and here, because this is where both the
        // store and the panel are. Without an app bundle there is no center
        // to touch (swift run, --probe): the notifier is a NullNotifier.
        let notifier = Notifiers.makeForCurrentProcess()
        if let user = notifier as? UserNotifier {
            user.onOpen = { [weak menuBar] in menuBar?.open() }
            user.onBackUp = { [weak store] uuid in store?.backUp(volumeUUID: uuid) }
        }
        store.notifier = notifier
        store.showPanel = { [weak menuBar] in menuBar?.open() }
        store.isPanelOpen = { [weak menuBar] in menuBar?.isOpen ?? false }
        store.start()
        let glyph = MenuBarGlyph(menuBar: menuBar)
        if MenuBarGlyph.isDemoRequested {
            glyph.playDemo()
        } else {
            glyph.follow(store)
        }
        tuning?.start(store, in: menuBar)
        _store = State(initialValue: store)
        _menuBar = State(initialValue: menuBar)
        _glyph = State(initialValue: glyph)
    }

    var body: some Scene {
        // Never inserted, so it shows nothing: it is here so Settings is not
        // the app's only scene, which SwiftUI opens at launch. The menu bar
        // item is MenuBarPanel's. `defaultLaunchBehavior(.suppressed)` on
        // Settings would say this directly; it has not been tried at login.
        MenuBarExtra("fujimm", systemImage: "sdcard", isInserted: .constant(false)) {
            EmptyView()
        }

        Settings {
            SettingsView(store: store)
        }
    }
}

@MainActor
enum Snapshots {
    private static let schemes: [ColorScheme] = [.dark, .light]

    /// Every state on simulated glass, one PNG each per appearance, plus
    /// final.png with the main ones side by side. Real Liquid Glass is drawn
    /// by the window server and never reaches ImageRenderer; `.simulatedGlass`
    /// approximates it (wallpaper blurred and tinted). That shows the layout,
    /// the words and the colours, and nothing of what the real glass does to
    /// them: content drawn under it looks right here.
    static func write(to directory: URL) -> Int32 {
        _ = NSApplication.shared
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scenario in PreviewScenario.allCases {
                for scheme in schemes {
                    let view = GlassPreviewStage {
                        FujimmPanel(store: .preview(scenario), background: .simulatedGlass)
                    }
                    let name = "fujimmbar-\(scenario.rawValue)-\(scheme == .dark ? "dark" : "light").png"
                    try PanelSnapshot.write(view, to: directory.appendingPathComponent(name), colorScheme: scheme)
                    print("wrote \(name)")
                }
            }

            let shown: [PreviewScenario] = [.partial, .importing, .leftovers, .nothingMounted]
            let sheet = GlassPreviewStage(padding: 40) {
                VStack(alignment: .leading, spacing: 40) {
                    ForEach(schemes, id: \.self) { scheme in
                        HStack(alignment: .top, spacing: 30) {
                            ForEach(shown, id: \.self) { scenario in
                                VStack(spacing: 14) {
                                    Text(scenario.label)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.4), radius: 6)
                                    FujimmPanel(store: .preview(scenario), background: .simulatedGlass)
                                }
                            }
                        }
                        .environment(\.colorScheme, scheme)
                    }
                }
            }
            try PanelSnapshot.write(sheet, to: directory.appendingPathComponent("final.png"), scale: 1.5)
            print("wrote final.png")
            return 0
        } catch {
            FileHandle.standardError.write("snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }

    /// Renders each state through a real NSHostingView in an off-screen
    /// window, so the scroll-view pager and the menu draw as they do in the
    /// app. A layout check, not a look check: glass layers defeat
    /// `cacheDisplay`, so this runs on a flat surface.
    static func writeHosted(to directory: URL) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for scenario in PreviewScenario.allCases {
                for scheme in schemes {
                    let isDark = scheme == .dark
                    let root = FujimmPanel(
                        store: .preview(scenario),
                        background: .flat(Color(white: isDark ? 0.2 : 0.96, opacity: 0.95))
                    )
                    .padding(20)
                    .background(SnapshotBackdrop())
                    let host = NSHostingView(rootView: root)
                    host.frame.size = host.fittingSize
                    let window = NSWindow(
                        contentRect: host.frame, styleMask: .borderless,
                        backing: .buffered, defer: false
                    )
                    window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                    window.isOpaque = false
                    window.backgroundColor = .clear
                    window.contentView = host
                    window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
                    window.orderFrontRegardless()
                    // Lazy stacks and scroll positions settle over a few run-loop turns.
                    for _ in 0..<15 { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
                    host.layoutSubtreeIfNeeded()
                    host.display()

                    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 1 }
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let name = "hosted-\(scenario.rawValue)-\(isDark ? "dark" : "light").png"
                    try rep.representation(using: .png, properties: [:])?
                        .write(to: directory.appendingPathComponent(name))
                    window.orderOut(nil)
                    print("wrote \(name)  \(Int(host.bounds.width))x\(Int(host.bounds.height))")
                }
            }
            return 0
        } catch {
            FileHandle.standardError.write("hosted snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }
}

/// The menu bar glyph as the app ships it, for a reviewer to hold against the
/// motion bench (`bench/` of the variant): every still at 1x and 2x on a
/// light and a dark bar, a strip per event and origin, one contact sheet,
/// and the brief's storyboards as the director plays them (`storyboards/`,
/// GlyphRecording), with and without Reduce Motion.
///
/// Each frame is the bitmap the status item would get from `GlyphLibrary`,
/// drawn the way the system draws a template image: its alpha, in the bar's
/// ink (`labelColor` of the aqua and dark aqua appearances). The bars are
/// flat colours, with no wallpaper and no vibrancy: this checks the frames,
/// not the bar. 1x rows in strips and the sheet are magnified 2x, nearest
/// neighbour, so each 1x pixel shows. No status item is created.
@MainActor
enum GlyphSnapshots {
    struct Bar {
        let name: String
        let background: CGColor
        let ink: CGColor
    }

    static func write(to directory: URL) -> Int32 {
        _ = NSApplication.shared
        let library = GlyphLibrary.shared
        let bars = [
            Bar(name: "dark", background: CGColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1), ink: ink(.darkAqua)),
            Bar(name: "light", background: CGColor(srgbRed: 0.92, green: 0.92, blue: 0.93, alpha: 1), ink: ink(.aqua)),
        ]
        do {
            let fm = FileManager.default
            for sub in ["stills", "strips"] {
                try fm.createDirectory(at: directory.appendingPathComponent(sub), withIntermediateDirectories: true)
            }

            // Every still, as one item of a 24 pt bar, 6 pt of bar either side.
            for key in library.stillKeys {
                for scale in [1, 2] {
                    for bar in bars {
                        let canvas = Canvas(width: 30 * scale, height: 24 * scale, background: bar.background)
                        canvas.glyph(library.still(key), scale: scale, bar: bar, x: 6 * scale, y: 3 * scale)
                        try canvas.write(to: directory.appendingPathComponent("stills/\(key)-\(scale)x-\(bar.name).png"))
                    }
                }
            }
            print("wrote stills/: \(library.stillKeys.count) stills at 1x and 2x on a light and a dark bar")

            let strips = library.events.flatMap { event in
                library.origins(of: event).map { Strip(library: library, event: event, origin: $0) }
            }
            for strip in strips {
                let canvas = Canvas(width: strip.width, height: strip.height, background: sheetBackground)
                strip.draw(on: canvas, top: 0, bars: bars)
                try canvas.write(to: directory.appendingPathComponent("strips/\(strip.fileName).png"))
            }
            print("wrote strips/: \(strips.count) strips, one per event and origin")

            // The fallback when an origin has no frames: a crossfade drawn by
            // the player, shown once so its look can be judged too. Error
            // from copied is one the contract leaves undrawn (a backed-up
            // card whose next dry run fails).
            let fallback = Strip(fallbackFrom: "copied", to: "error", library: library)
            try contactSheet(library: library, bars: bars, strips: strips + [fallback])
                .write(to: directory.appendingPathComponent("contact-sheet.png"))
            print("wrote contact-sheet.png (\(library.variant))")

            let boards = try writeStoryboards(to: directory.appendingPathComponent("storyboards"), library: library, bar: bars[0])
            print("wrote storyboards/: \(boards.joined(separator: ", "))")
            return 0
        } catch {
            FileHandle.standardError.write("glyph snapshot failed: \(error)\n".data(using: .utf8)!)
            return 1
        }
    }

    static let sheetBackground = CGColor(srgbRed: 0.97, green: 0.97, blue: 0.97, alpha: 1)
    static let textColor = NSColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1)
    /// A bar item at the sheet's 2x: 22 x 24 pt.
    static let tileWidth = 44, tileHeight = 48
    static let labelWidth = 130

    private static func ink(_ name: NSAppearance.Name) -> CGColor {
        var color = CGColor(gray: 0, alpha: 1)
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            color = NSColor.labelColor.usingColorSpace(.sRGB)?.cgColor ?? color
        }
        return color
    }

    private static func contactSheet(library: GlyphLibrary, bars: [Bar], strips: [Strip]) -> Canvas {
        let stillColumn = 72
        let stillsWidth = labelWidth + library.stillKeys.count * stillColumn
        let width = max(stillsWidth, strips.map(\.width).max() ?? 0) + 20
        let stillsHeight = 30 + 18 + 4 * tileHeight
        let height = 40 + stillsHeight + strips.reduce(0) { $0 + $1.height + 14 } + 10
        let canvas = Canvas(width: width, height: height, background: sheetBackground)
        canvas.text("Menu bar glyph as shipped: \(library.variant), \(library.fps) fps. "
                    + "Bars are flat; ink is labelColor. 1x rows are magnified 2x.",
                    x: 10, y: 10, size: 15, bold: true)

        var top = 40
        canvas.text("Stills (copying is also each 10 % step)", x: 10, y: top, size: 13, bold: true)
        top += 30
        for (i, key) in library.stillKeys.enumerated() {
            let label = key.hasPrefix("copying@") ? String(key.dropFirst("copying@".count)) : key
            canvas.text(label, x: labelWidth + i * stillColumn, y: top, size: 10)
        }
        top += 18
        for (row, (scale, bar)) in rows(bars).enumerated() {
            let y = top + row * tileHeight
            canvas.text("\(bar.name) \(scale)x" + (scale == 1 ? " (x2)" : ""), x: 10, y: y + 16, size: 11)
            canvas.fill(x: labelWidth, y: y, width: library.stillKeys.count * stillColumn, height: tileHeight, bar.background)
            for (i, key) in library.stillKeys.enumerated() {
                canvas.glyph(library.still(key), scale: scale, bar: bar,
                             x: labelWidth + i * stillColumn + (stillColumn - 36) / 2, y: y + 6, magnify: 2 / scale)
            }
        }
        top += 4 * tileHeight + 10
        for strip in strips {
            strip.draw(on: canvas, top: top, bars: bars)
            top += strip.height + 14
        }
        return canvas
    }

    /// Dark 2x, light 2x, dark 1x, light 1x.
    static func rows(_ bars: [Bar]) -> [(Int, Bar)] {
        [2, 1].flatMap { scale in bars.map { (scale, $0) } }
    }

    /// One event from one origin: the origin still, every frame, the target
    /// still; or, for the fallback, the crossfade steps the player draws.
    @MainActor
    struct Strip {
        let title: String
        let fileName: String
        let images: [(label: String, image: NSImage)]

        init(library: GlyphLibrary, event: String, origin: String) {
            let target = library.target(of: event)
            var images: [(String, NSImage)] = []
            if library.isLoop(event) {
                images = library.loop(event).enumerated().map { (String(format: "f%02d", $0.offset), $0.element) }
                title = "\(event): loop on \(target), \(images.count) frames, period "
                    + String(format: "%.2f s", Double(images.count) / Double(library.fps))
                    + ", Reduce Motion: \(library.reduceMotion(event).rawValue)"
            } else {
                let frames = library.animation(event, from: origin) ?? []
                images = [("from", library.still(origin))]
                    + frames.enumerated().map { (String(format: "f%02d", $0.offset), $0.element) }
                    + [("to", library.still(target))]
                let isDefault = origin == library.origin(of: event)
                title = "\(event) from \(origin)\(isDefault ? " (default)" : "") to \(target): \(frames.count) frames, "
                    + String(format: "%.2f s", Double(frames.count) / Double(library.fps))
                    + ", Reduce Motion: \(library.reduceMotion(event).rawValue)"
            }
            self.images = images
            fileName = "\(event)--\(origin)"
        }

        init(fallbackFrom origin: String, to target: String, library: GlyphLibrary) {
            let from = library.still(origin), to = library.still(target)
            let steps = Int((GlyphLibrary.crossfadeDuration * Double(library.fps)).rounded())
            images = [("from", from)]
                + (1..<steps).map { step in
                    (String(format: "t%.1f", Double(step) / Double(steps)),
                     StatusItemPlayer.crossfadeFrame(from: from, to: to, progress: Double(step) / Double(steps)))
                }
                + [("to", to)]
            title = "Fallback, an origin with no frames: crossfade from \(origin) to \(target) over "
                + String(format: "%.1f s", GlyphLibrary.crossfadeDuration) + " (StatusItemPlayer)"
            fileName = "fallback--\(origin)--\(target)"
        }

        var width: Int { GlyphSnapshots.labelWidth + images.count * GlyphSnapshots.tileWidth + 10 }
        var height: Int { 22 + 16 + 4 * GlyphSnapshots.tileHeight }

        func draw(on canvas: Canvas, top: Int, bars: [Bar]) {
            canvas.text(title, x: 10, y: top + 2, size: 12, bold: true)
            for (i, item) in images.enumerated() {
                canvas.text(item.label, x: GlyphSnapshots.labelWidth + i * GlyphSnapshots.tileWidth + 4, y: top + 22, size: 9)
            }
            for (row, (scale, bar)) in GlyphSnapshots.rows(bars).enumerated() {
                let y = top + 38 + row * GlyphSnapshots.tileHeight
                canvas.text("\(bar.name) \(scale)x" + (scale == 1 ? " (x2)" : ""), x: 10, y: y + 16, size: 11)
                canvas.fill(x: GlyphSnapshots.labelWidth, y: y, width: images.count * GlyphSnapshots.tileWidth,
                            height: GlyphSnapshots.tileHeight, bar.background)
                for (i, item) in images.enumerated() {
                    canvas.glyph(item.image, scale: scale, bar: bar,
                                 x: GlyphSnapshots.labelWidth + i * GlyphSnapshots.tileWidth + 4, y: y + 6, magnify: 2 / scale)
                }
            }
        }
    }

    /// A bitmap addressed from the top left, in pixels.
    @MainActor
    final class Canvas {
        let ctx: CGContext
        let width: Int, height: Int

        init(width: Int, height: Int, background: CGColor) {
            self.width = width
            self.height = height
            ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(background)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }

        func fill(x: Int, y: Int, width w: Int, height h: Int, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x, y: height - y - h, width: w, height: h))
        }

        /// The image as the bar draws a template: its pixels for `scale`
        /// (a bitmap of the frame for 1x or 2x, or for a drawn image, a
        /// render at that scale), alpha only, in the bar's ink.
        func glyph(_ image: NSImage, scale: Int, bar: Bar, x: Int, y: Int, magnify: Int = 1) {
            let px = 18 * scale
            let mask = Canvas.pixels(of: image, px: px)
            let tinted = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let full = CGRect(x: 0, y: 0, width: px, height: px)
            tinted.draw(mask, in: full)
            tinted.setBlendMode(.sourceIn)
            tinted.setFillColor(bar.ink)
            tinted.fill(full)
            let side = px * magnify
            ctx.interpolationQuality = .none
            ctx.draw(tinted.makeImage()!, in: CGRect(x: x, y: height - y - side, width: side, height: side))
        }

        /// The frame's own bitmap at that size when it has one; otherwise the
        /// image drawn into a bitmap of that size, as AppKit would for a
        /// drawn image (a crossfade step).
        static func pixels(of image: NSImage, px: Int) -> CGImage {
            if let rep = image.representations.first(where: { $0.pixelsWide == px }) as? NSBitmapImageRep,
               let cg = rep.cgImage {
                return cg
            }
            let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            // Points to pixels, so the image is asked for its px-sized look.
            ctx.scaleBy(x: CGFloat(px) / image.size.width, y: CGFloat(px) / image.size.height)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            return ctx.makeImage()!
        }

        func text(_ string: String, x: Int, y: Int, size: CGFloat, bold: Bool = false) {
            let font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
            let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: GlyphSnapshots.textColor])
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            text.draw(at: NSPoint(x: CGFloat(x), y: CGFloat(height - y) - ceil(font.ascender - font.descender)))
            NSGraphicsContext.restoreGraphicsState()
        }

        func write(to url: URL) throws {
            guard let data = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:]) else {
                throw PanelSnapshot.Failure.encodeFailed
            }
            try data.write(to: url)
        }
    }
}
