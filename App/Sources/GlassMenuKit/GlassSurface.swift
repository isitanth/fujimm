import SwiftUI

/// What a panel's surfaces are made of.
public enum GlassPanelBackground: Sendable, Equatable {
    /// Liquid Glass, drawn by the system (tinted with
    /// `GlassMenuTheme.glassTint` when set). What the app uses.
    case glassCard
    /// No surface of our own: content sits directly on a window that draws
    /// its own background, such as a `MenuBarExtra`'s.
    case system
    /// A plain translucent fill, for tests and for `cacheDisplay` captures,
    /// which glass layers defeat.
    case flat(Color)
    /// Glass imitated in plain SwiftUI: the wallpaper behind the surface,
    /// blurred and tinted, with a specular rim. Only inside a
    /// `GlassPreviewStage`, so `ImageRenderer` can show roughly what the real
    /// glass will look like (it cannot draw the real one).
    case simulatedGlass
}

/// One surface of a panel, and the only place in the kit that draws glass.
///
/// The rule it exists to hold: glass is what a panel is made of, and nothing
/// on top of it is glass. Apple asks for fills, transparency and vibrancy
/// there (WWDC25, "Meet Liquid Glass"; HIG, Materials), so the kit's controls
/// use `PanelButtonStyle` and the kit's groups use fills.
///
/// The surface goes behind the content, not around it: `glassEffect` applied
/// to the content recolours everything in it, state colours included.
/// `glassContent(on:)` gives the text its vibrancy back. Surfaces that flow
/// into each other are behind it too, all in one layer: `glassLayer`.
struct GlassSurface: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    let background: GlassPanelBackground
    let shape: RoundedRectangle
    /// False for glass that is not there yet: the same view with no effect,
    /// rather than no view, so that it forms and dissolves with the animation
    /// around it.
    var isFormed = true

    var body: some View {
        switch background {
        case .glassCard:
            Color.clear.glassEffect(isFormed ? .regular.tint(theme.glassTint) : .identity, in: shape)
        case .system:
            Color.clear
        case .flat(let color):
            shape.fill(color).overlay(shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                .opacity(isFormed ? 1 : 0)
        case .simulatedGlass:
            simulated.opacity(isFormed ? 1 : 0)
        }
    }

    private var isDark: Bool { colorScheme == .dark }

    private var simulated: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .named(GlassPreviewStageSpace.name)).origin
            SnapshotWallpaper()
                .blur(radius: 34)
                .saturation(1.1)
                .offset(x: -origin.x, y: -origin.y)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .overlay(theme.glassTint ?? (isDark ? Color.black.opacity(0.42) : Color.white.opacity(0.66)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(
            LinearGradient(
                colors: [.white.opacity(0.5), .white.opacity(0.06), .white.opacity(0.22)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            lineWidth: 1
        ))
        .shadow(color: .black.opacity(isDark ? 0.35 : 0.2), radius: 24, y: 12)
    }
}

extension View {
    /// For whatever sits on a `GlassSurface`: primary and secondary text take
    /// the vibrant rendering that keeps them readable over any wallpaper,
    /// while explicit colours stay exactly what they are.
    func glassContent(on background: GlassPanelBackground) -> some View {
        environment(\.backgroundMaterial, background == .glassCard ? .regular : nil)
    }

    /// Asks for a piece of glass behind this view, exactly as large as it is.
    /// The `glassLayer` around it draws the piece.
    func glassPiece(id: some Hashable, shape: RoundedRectangle, isFormed: Bool = true) -> some View {
        anchorPreference(key: GlassPieces.self, value: .bounds) { bounds in
            [GlassPiece(id: AnyHashable(id), bounds: bounds, shape: shape, isFormed: isFormed)]
        }
    }

    /// Draws every piece asked for inside this view, behind all of it, and
    /// lets those that come within `spacing` of each other flow into one.
    ///
    /// A layer of its own, because a `GlassEffectContainer` draws its glass
    /// over everything else it holds. A view beside the glass in there, rather
    /// than on it, is blurred past reading. So the container holds the glass
    /// and nothing else.
    func glassLayer(_ background: GlassPanelBackground, spacing: CGFloat) -> some View {
        backgroundPreferenceValue(GlassPieces.self) { pieces in
            GeometryReader { proxy in
                ZStack {
                    ForEach(pieces) { piece in
                        let place = proxy[piece.bounds]
                        GlassSurface(background: background, shape: piece.shape, isFormed: piece.isFormed)
                            .frame(width: place.width, height: place.height)
                            .position(x: place.midX, y: place.midY)
                    }
                }
                .glassGroup(background, spacing: spacing)
            }
            .accessibilityHidden(true)
        }
    }

    /// Snapshots have no real glass to combine.
    @ViewBuilder
    private func glassGroup(_ background: GlassPanelBackground, spacing: CGFloat) -> some View {
        if background == .glassCard {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}

/// Glass wanted behind a view, and where that view is.
private struct GlassPiece: Identifiable {
    let id: AnyHashable
    let bounds: Anchor<CGRect>
    let shape: RoundedRectangle
    let isFormed: Bool
}

/// The pieces asked for so far, in the order their views are written.
private struct GlassPieces: PreferenceKey {
    static var defaultValue: [GlassPiece] { [] }

    static func reduce(value: inout [GlassPiece], nextValue: () -> [GlassPiece]) {
        value += nextValue()
    }
}
