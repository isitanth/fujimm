import SwiftUI

/// How the panel's card is drawn.
public enum GlassPanelBackground: Sendable, Equatable {
    /// No card of our own: content sits directly on the menu bar window,
    /// which already draws the system background.
    case system
    /// An inner card in Liquid Glass on macOS 26 and later, in a translucent
    /// material before that. This is the look of the Tahoe Weather panel.
    case glassCard
    /// A translucent material, the pre-Tahoe look, on every system.
    case material
    /// A plain translucent fill. Materials and glass do not render in
    /// `ImageRenderer`, so snapshots and tests use this.
    case flat(Color)
}

/// The panel container: a vertical stack of sections on a glass card.
///
/// ```swift
/// MenuBarExtra("Demo", systemImage: "cloud") {
///     GlassPanel {
///         HeaderSummary(...)
///         PanelDivider()
///         ListRow("Paris", icon: .symbol("cloud.fill"), value: "7°")
///     }
/// }
/// .menuBarExtraStyle(.window)
/// ```
public struct GlassPanel<Content: View>: View {
    @Environment(\.glassMenuTheme) private var theme
    private let background: GlassPanelBackground
    private let content: Content

    public init(
        background: GlassPanelBackground = .glassCard,
        @ViewBuilder content: () -> Content
    ) {
        self.background = background
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.vertical, 8)
        .frame(width: theme.panelWidth)
        .modifier(PanelCardBackground(
            style: background == .glassCard && !theme.usesLiquidGlass ? .material : background,
            cornerRadius: theme.cardCornerRadius,
            strokeOpacity: theme.strokeOpacity
        ))
        .padding(theme.cardInset)
    }
}

private struct PanelCardBackground: ViewModifier {
    let style: GlassPanelBackground
    let cornerRadius: CGFloat
    let strokeOpacity: Double

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch style {
        case .system:
            content
        case .glassCard:
            glass(content, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: 0.5))
        case .material:
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: 0.5))
        case .flat(let color):
            content
                .background(color, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(strokeOpacity), lineWidth: 0.5))
        }
    }

    // `glassEffect` exists only in the macOS 26 SDK (Swift 6.2 toolchains). The
    // compiler check keeps the kit building on older Xcodes; the availability
    // check keeps it running on older systems.
    @ViewBuilder
    private func glass(_ content: Content, in shape: RoundedRectangle) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
        #else
        content.background(.ultraThinMaterial, in: shape)
        #endif
    }
}
