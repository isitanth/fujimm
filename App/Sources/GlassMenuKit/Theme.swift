import SwiftUI

/// Every measurement and font the panel uses, in one place.
///
/// The defaults were measured on the macOS Tahoe Weather menu bar panel: a
/// 300 pt inner card, 14 pt side margins, 30 pt list rows, a highlight inset
/// 6 pt from the card edge. Change a value here and every component follows;
/// inject a modified copy with `.glassMenuTheme(_:)` for one panel only.
public struct GlassMenuTheme: Sendable {
    /// Width of the inner card.
    public var panelWidth: CGFloat = 300
    /// The card's corner radius where it has no window to be concentric with:
    /// before macOS 26, and in previews and snapshots. In a real window on
    /// macOS 26 and later the card takes the window's own corners instead.
    public var cardCornerRadius: CGFloat = 16
    /// Gap between the menu bar window edge and the inner card.
    public var cardInset: CGFloat = 6
    /// Left/right margin of all text inside the card.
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
    public var strokeOpacity: Double = 0.18
    /// Liquid Glass for the card and primary buttons on macOS 26+. Off gives
    /// the pre-26 material look everywhere (and lets AppKit's
    /// `cacheDisplay` capture the panel, which glass layers defeat).
    public var usesLiquidGlass = true
    /// Tint laid over the card's glass. `Color.black.opacity(0.3)` gives a
    /// darker, more blurred-looking glass that keeps white text readable on
    /// any wallpaper. nil is the system's plain glass.
    public var glassTint: Color?

    /// Section header tint ("Other Places" in Weather).
    public var accent: Color = Color(red: 1.0, green: 0.56, blue: 0.47)
    /// Small captions in the column strip ("10 %" under a rain icon).
    public var captionAccent: Color = Color(red: 0.62, green: 0.82, blue: 1.0)

    public var fonts = Fonts()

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
