import SwiftUI

/// Every measurement and font the panel uses, in one place.
///
/// The defaults were measured on the macOS Weather menu bar panel: a 300 pt
/// surface, 14 pt side margins, 30 pt list rows, a highlight inset 6 pt from
/// the edge. Change a value here and every component follows; inject a
/// modified copy with `.glassMenuTheme(_:)` for one panel only.
public struct GlassMenuTheme: Sendable {
    /// Width of the panel's surfaces.
    public var panelWidth: CGFloat = 300
    /// The corners of a surface. What sits inside at `inset` takes this radius
    /// less the inset, so the two curves share a centre.
    public var surfaceCornerRadius: CGFloat = 18
    /// The gap between two zones of a `ZoneBoard`.
    public var zoneSpacing: CGFloat = 8
    /// How far a zone's tiles sit from its edges.
    public var tileInset: CGFloat = 6
    /// The gap between two tiles of one zone.
    public var tileSpacing: CGFloat = 2
    /// Left/right margin of all text inside a surface.
    public var horizontalPadding: CGFloat = 14
    public var rowHeight: CGFloat = 30
    public var rowCornerRadius: CGFloat = 8
    /// How far the hover highlight sits from the card edge.
    public var rowHighlightInset: CGFloat = 6
    /// Width of the icon column in list rows (keeps icons aligned row to row).
    public var trailingIconWidth: CGFloat = 28
    /// Width of the right-aligned value column in list rows.
    public var trailingValueWidth: CGFloat = 52
    public var dividerOpacity: Double = 0.14
    public var highlightOpacity: Double = 0.14
    /// Tint laid over the glass. nil, the system's plain glass, follows the
    /// appearance and the user's own glass setting; a tint does not.
    public var glassTint: Color?

    /// Section header tint ("Other Places" in Weather).
    public var accent: Color = Color(red: 1.0, green: 0.56, blue: 0.47)
    /// Small captions in the column strip ("10 %" under a rain icon).
    public var captionAccent: Color = Color(red: 0.62, green: 0.82, blue: 1.0)

    public var fonts = Fonts()
    public var motion = PanelMotion()

    public struct Fonts: Sendable {
        public var title: Font = .system(size: 13, weight: .semibold)
        public var heroValue: Font = .system(size: 34, weight: .regular)
        public var detail: Font = .system(size: 11, weight: .semibold)
        public var secondary: Font = .system(size: 11, weight: .regular)
        public var rowTitle: Font = .system(size: 13, weight: .semibold)
        public var rowValue: Font = .system(size: 13, weight: .semibold)
        public var stripLabel: Font = .system(size: 12, weight: .semibold)
        public var stripValue: Font = .system(size: 13, weight: .semibold)
        public var stripCaption: Font = .system(size: 10, weight: .semibold)
        public var sectionHeader: Font = .system(size: 12, weight: .semibold)
        public var footer: Font = .system(size: 13, weight: .regular)

        public init() {}
    }

    public init() {}

    public static let standard = GlassMenuTheme()

    var zoneMetrics: ZoneGeometry.Metrics {
        ZoneGeometry.Metrics(
            width: panelWidth, zoneSpacing: zoneSpacing, tileInset: tileInset, tileSpacing: tileSpacing
        )
    }
}

private struct GlassMenuThemeKey: EnvironmentKey {
    static let defaultValue = GlassMenuTheme.standard
}

public extension EnvironmentValues {
    var glassMenuTheme: GlassMenuTheme {
        get { self[GlassMenuThemeKey.self] }
        set { self[GlassMenuThemeKey.self] = newValue }
    }
}

public extension View {
    /// Override the theme for this view and everything inside it.
    func glassMenuTheme(_ theme: GlassMenuTheme) -> some View {
        environment(\.glassMenuTheme, theme)
    }
}
