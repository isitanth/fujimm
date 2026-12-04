import SwiftUI

/// The hairline between sections, inset to the text margins.
public struct PanelDivider: View {
    @Environment(\.glassMenuTheme) private var theme

    public init() {}

    public var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(theme.dividerOpacity))
            .frame(height: 1)
            .padding(.horizontal, theme.horizontalPadding)
            .padding(.vertical, 6)
    }
}

/// Free-form section with the panel's margins, for content the kit does not
/// cover (a thumbnail grid, a chart, a text field).
public struct PanelSection<Content: View>: View {
    @Environment(\.glassMenuTheme) private var theme
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, theme.horizontalPadding)
            .padding(.vertical, 2)
    }
}

/// A small round button for the accessory slot of a `ListRow`
/// (eject, mount, stop…).
public struct RowActionButton: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.isPanelSnapshot) private var isSnapshot
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    private let icon: PanelIcon
    private let help: String
    private let action: () -> Void

    public init(_ icon: PanelIcon, help: String, action: @escaping () -> Void) {
        self.icon = icon
        self.help = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            PanelIconView(icon, size: 11)
                .frame(width: 24, height: 24)
                .background { background }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
        .opacity(isEnabled ? 1 : 0.4)
    }

    /// Interactive Liquid Glass on macOS 26+, a soft disc before.
    @ViewBuilder
    private var background: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), theme.usesLiquidGlass, !isSnapshot {
            Circle()
                .fill(Color.clear)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            Circle().fill(Color.primary.opacity(isHovering ? 0.22 : 0.12))
        }
        #else
        Circle().fill(Color.primary.opacity(isHovering ? 0.22 : 0.12))
        #endif
    }
}

public extension View {
    /// Groups related rows on a soft rounded surface inside the panel (the
    /// "module" look of Control Center). Content keeps the panel's margins;
    /// the surface extends past them by the row highlight inset.
    func panelPlatter(isHighlighted: Bool = false) -> some View {
        modifier(PanelPlatter(isHighlighted: isHighlighted))
    }
}

private struct PanelPlatter: ViewModifier {
    @Environment(\.glassMenuTheme) private var theme
    let isHighlighted: Bool

    func body(content: Content) -> some View {
        content
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isHighlighted ? 0.10 : 0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                    )
                    .padding(.horizontal, theme.rowHighlightInset)
            }
    }
}

public extension KeyboardShortcut {
    /// "⌘Q", "⇧⌘I"… for display next to a footer row.
    var displayString: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        return s + String(key.character).uppercased()
    }
}
