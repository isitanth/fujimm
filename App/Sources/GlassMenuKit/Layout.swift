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
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(isHovering ? 0.22 : 0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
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
