// menubar-glyph-atlas.swift: the renderer behind scripts/menubar-glyph.mjs.
// System frameworks only; the node script compiles it into a temporary folder.
//
//   menubar-glyph-atlas <list file> <out file>
//
// <list file> holds one absolute SVG path per line. For each one, in order,
// <out file> receives 18 x 18 bytes and then 36 x 36 bytes: the coverage
// (alpha) of the glyph at 1x and 2x, rows from the top. Nothing else is
// written: a template image carries its meaning in alpha only, and this
// program refuses any ink that is not black, so alpha loses nothing.
//
// The engine is the one the motion bench and svg2png use (CoreSVG, reached
// through NSImage), with the same context and drawing call as
// design/icon/research/tools/svg2png.swift, so a shipped frame is the frame
// the bench judged, pixel for pixel.
//
// Exit status: 0 written, 2 usage or input error, 3 render error.

import AppKit

func fail(_ message: String, _ status: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data(("menubar-glyph-atlas: " + message + "\n").utf8))
    exit(status)
}

let args = CommandLine.arguments
guard args.count == 3 else { fail("usage: menubar-glyph-atlas <list file> <out file>") }
guard let list = try? String(contentsOfFile: args[1], encoding: .utf8) else { fail("cannot read \(args[1])") }
let paths = list.split(separator: "\n").map(String.init).filter { !$0.isEmpty }

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// svg2png's renderCoreSVG, keeping the alpha plane instead of writing a PNG.
func coverage(_ image: NSImage, px: Int, path: String) -> [UInt8] {
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
                              space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fail("cannot allocate a \(px)x\(px) bitmap", 3)
    }
    ctx.clear(CGRect(x: 0, y: 0, width: px, height: px))
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    // Aspect-fit and centred, as svg2png does; a contract SVG is square, so
    // this is the whole bitmap.
    let scale = min(Double(px) / image.size.width, Double(px) / image.size.height)
    let w = image.size.width * scale, h = image.size.height * scale
    let rect = CGRect(x: (Double(px) - w) / 2, y: (Double(px) - h) / 2, width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    image.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0,
               respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    NSGraphicsContext.restoreGraphicsState()
    guard let data = ctx.data else { fail("render produced no pixels: \(path)", 3) }
    let bytes = data.bindMemory(to: UInt8.self, capacity: px * px * 4)
    var alpha = [UInt8](repeating: 0, count: px * px)
    for i in 0..<(px * px) {
        // Premultiplied: black ink at any opacity is 0, 0, 0, a.
        if bytes[i * 4] != 0 || bytes[i * 4 + 1] != 0 || bytes[i * 4 + 2] != 0 {
            fail("ink other than black at \(px) px (pixel \(i % px), \(i / px)): \(path)")
        }
        alpha[i] = bytes[i * 4 + 3]
    }
    return alpha
}

var out = Data()
for path in paths {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else {
        fail("CoreSVG cannot read this SVG: \(path)")
    }
    out.append(contentsOf: coverage(image, px: 18, path: path))
    out.append(contentsOf: coverage(image, px: 36, path: path))
}
guard FileManager.default.createFile(atPath: args[2], contents: out) else { fail("cannot write \(args[2])", 3) }
