import SwiftUI

/// How the panel's card is drawn.
public enum GlassPanelBackground: Sendable, Equatable {
    /// No card of our own: content sits directly on the menu bar window,
    /// which already draws the system background.
    case system
    /// An inner card in Liquid Glass on macOS 26 and later (tinted with
    /// `GlassMenuTheme.glassTint` when set), a translucent material before.
    case glassCard
    /// A translucent material, the pre-Tahoe look, on every system.
    case material
    /// A plain translucent fill, for tests and quick snapshots.
    case flat(Color)
    /// Glass imitated in plain SwiftUI: the wallpaper behind the card,
    /// blurred and tinted, with a specular rim. Only inside a
    /// `GlassPreviewStage`, so `ImageRenderer` can show roughly what the real
    /// glass will look like (it cannot draw the real one).
    case simulatedGlass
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
            shape: cardShape,
            strokeOpacity: theme.strokeOpacity,
            tint: theme.glassTint
        ))
        .padding(theme.cardInset)
    }

    /// The card's outline: concentric with its container.
    ///
    /// `ConcentricRectangle` takes its radius from the container shape, so
    /// the card nests inside it at any `cardInset` and is exactly that shape
    /// at inset 0. `MenuBarPanel` sets the container shape to its rounded
    /// panel; in an ordinary titled window SwiftUI sets it to the window's own
    /// corners. A fixed radius only lines up with either by luck, and where
    /// it does not, whatever is behind the card shows in the four corners.
    ///
    /// The fixed `cardCornerRadius` is kept where there is no window to be
    /// concentric with: before macOS 26, and on the snapshot backgrounds, which
    /// `ImageRenderer` draws with no container (a concentric shape there comes
    /// out square).
    private var cardShape: AnyShape {
        let fixed = AnyShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        switch background {
        case .glassCard, .material:
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                return AnyShape(ConcentricRectangle())
            }
            #endif
            return fixed
        case .system, .flat, .simulatedGlass:
            return fixed
        }
    }
}

private struct PanelCardBackground: ViewModifier {
    let style: GlassPanelBackground
    let shape: AnyShape
    let strokeOpacity: Double
    let tint: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch style {
        case .system:
            content
        case .glassCard:
            glass(content, in: shape)
                .overlay(edge(Color.white.opacity(strokeOpacity), width: 0.5))
        case .material:
            materialFallback(content, in: shape)
                .overlay(edge(Color.white.opacity(strokeOpacity), width: 0.5))
        case .flat(let color):
            content
                .background(color, in: shape)
                .overlay(edge(Color.white.opacity(strokeOpacity), width: 0.5))
        case .simulatedGlass:
            content
                .background {
                    GeometryReader { proxy in
                        let origin = proxy.frame(in: .named(GlassPreviewStageSpace.name)).origin
                        SnapshotWallpaper()
                            .blur(radius: 34)
                            .saturation(1.1)
                            .offset(x: -origin.x, y: -origin.y)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                    }
                    .overlay(tint ?? Color.black.opacity(0.2))
                    .overlay(Color.white.opacity(0.03))
                    .clipShape(shape)
                }
                .overlay(
                    edge(
                        LinearGradient(
                            colors: [Color.white.opacity(0.5), Color.white.opacity(0.06), Color.white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        width: 1
                    )
                )
                .shadow(color: Color.black.opacity(0.35), radius: 24, y: 12)
        }
    }

    /// A rim of `width` drawn inside the card's edge. `strokeBorder` would do
    /// this, but it needs an insettable shape and `ConcentricRectangle` is not
    /// one: a centred stroke twice as wide, clipped to the shape, leaves the
    /// same inner half.
    private func edge(_ style: some ShapeStyle, width: CGFloat) -> some View {
        shape.stroke(style, lineWidth: width * 2).clipShape(shape)
    }

    // `glassEffect` exists only in the macOS 26 SDK (Swift 6.2 toolchains). The
    // compiler check keeps the kit building on older Xcodes; the availability
    // check keeps it running on older systems.
    @ViewBuilder
    private func glass(_ content: Content, in shape: AnyShape) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            materialFallback(content, in: shape)
        }
        #else
        materialFallback(content, in: shape)
        #endif
    }

    private func materialFallback(_ content: Content, in shape: AnyShape) -> some View {
        content.background {
            ZStack {
                shape.fill(.ultraThinMaterial)
                if let tint { shape.fill(tint) }
            }
        }
    }
}
