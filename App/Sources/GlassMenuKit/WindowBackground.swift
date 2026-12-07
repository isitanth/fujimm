import SwiftUI

extension View {

    /// Clear the background macOS draws behind a menu bar window, so the
    /// panel's own card is the only surface in it.
    ///
    /// `MenuBarExtra(...).menuBarExtraStyle(.window)` puts the content in a
    /// window that already draws a background of its own. A `GlassPanel` draws
    /// a glass card and insets it by `GlassMenuTheme.cardInset`, so that
    /// window background shows all the way around the card as a lighter frame —
    /// two stacked translucent surfaces, which is both a visual defect and the
    /// thing Liquid Glass asks you not to do.
    ///
    /// `containerBackground(_:for: .window)` is the API for it:
    /// `containerBackground(_:for:)` is macOS 14, and the `.window` placement
    /// is macOS 15 and macOS-only, hence the availability check. Below that the
    /// panel keeps the system background and the frame with it, which is the
    /// pre-Tahoe look anyway.
    public func clearWindowBackground() -> some View {
        modifier(ClearWindowBackground())
    }
}

private struct ClearWindowBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.containerBackground(.clear, for: .window)
        } else {
            content
        }
    }
}
