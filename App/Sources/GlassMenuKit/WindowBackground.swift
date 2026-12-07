import AppKit
import SwiftUI

extension View {

    /// Clear the background AppKit draws behind a menu bar panel, so the
    /// panel's own card is the only surface in the window.
    ///
    /// `MenuBarExtra(...).menuBarExtraStyle(.window)` hosts the content in a
    /// window that paints its own material and lays the content out inside a
    /// margin of its own. A `GlassPanel` then draws a glass card, and that
    /// margin shows around it as a lighter band — two stacked translucent
    /// surfaces, which is both a visual defect and the thing Liquid Glass asks
    /// you not to do.
    ///
    /// SwiftUI has an API that should do this and does not. The SDK declares
    /// `containerBackground(_:for:)` from macOS 14 and
    /// `ContainerBackgroundPlacement.window` from macOS 15, macOS-only, but
    /// applying `.containerBackground(.clear, for: .window)` to the content of
    /// a `MenuBarExtra` has no effect on 27.2.1: the band is unchanged. Nor
    /// does closing the card's own inset help, because the margin belongs to
    /// the window and not to the panel.
    ///
    /// So this reaches the `NSWindow`. It is the one layer that can answer for
    /// what the window paints, it is reversible, and it touches nothing else.
    public func clearsPanelWindowBackground() -> some View {
        background(PanelWindowCleaner())
    }
}

/// Finds the window the panel was put in and stops it painting.
///
/// A zero-sized view in the background rather than anything that affects
/// layout: it is here to reach `NSView.window`, which is the documented way up
/// from a view to its window, and for nothing else.
private struct PanelWindowCleaner: NSViewRepresentable {

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        // The view has no window until it is in the hierarchy, which is after
        // this returns.
        DispatchQueue.main.async { clear(from: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        // The panel's window is rebuilt as it opens and closes, so re-apply
        // rather than assuming the first pass held.
        DispatchQueue.main.async { clear(from: view) }
    }

    private func clear(from view: NSView) {
        guard let window = view.window else { return }
        window.backgroundColor = .clear
        window.isOpaque = false

        // Clearing backgroundColor is not enough on its own: the material is
        // drawn by an NSVisualEffectView the framework installs behind the
        // content, which keeps painting regardless. Where it sits in the tree
        // is not contractual, so walk it rather than assume a depth.
        guard let contentView = window.contentView else { return }
        hideBackdrops(in: contentView, below: view)

        if ProcessInfo.processInfo.environment["GLASSMENU_DUMP_WINDOW"] == "1" {
            dump(contentView, depth: 0)
        }
    }

    /// Hide every visual effect view that sits *behind* the panel, and none
    /// that belongs to it: the panel's own glass is drawn by SwiftUI inside
    /// `marker`'s ancestors, and hiding that would take the card with it.
    private func hideBackdrops(in view: NSView, below marker: NSView) {
        if let effect = view as? NSVisualEffectView, !marker.isDescendant(of: effect) {
            effect.isHidden = true
            return
        }
        for subview in view.subviews {
            hideBackdrops(in: subview, below: marker)
        }
    }

    /// `GLASSMENU_DUMP_WINDOW=1` prints the panel window's view tree to
    /// stderr. A menu bar panel cannot be opened from a script — its status
    /// item is not in the accessibility tree — so when it looks wrong this is
    /// the way to see what is actually drawing.
    private func dump(_ view: NSView, depth: Int) {
        let pad = String(repeating: "  ", count: depth)
        let hidden = view.isHidden ? " HIDDEN" : ""
        FileHandle.standardError.write(
            Data("\(pad)\(type(of: view)) \(view.frame)\(hidden)\n".utf8))
        for subview in view.subviews { dump(subview, depth: depth + 1) }
    }
}
