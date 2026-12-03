import SwiftUI

/// A menu-like command row at the bottom of the panel: Weather's "Open Weather".
/// Shows its keyboard shortcut on the right and binds it.
public struct FooterRow: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    private let title: String
    private let icon: PanelIcon
    private let shortcut: KeyboardShortcut?
    private let action: () -> Void

    public init(
        _ title: String,
        icon: PanelIcon = .none,
        shortcut: KeyboardShortcut? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.shortcut = shortcut
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if icon != .none {
                    PanelIconView(icon, size: 13)
                        .frame(width: 16)
                }
                Text(title)
                    .font(theme.fonts.footer)
                    .lineLimit(1)
                Spacer()
                if let shortcut {
                    Text(shortcut.displayString)
                        .font(theme.fonts.secondary)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, theme.horizontalPadding - theme.rowHighlightInset)
            .frame(height: 26)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: theme.rowCornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(isHovering && isEnabled ? theme.highlightOpacity : 0))
            )
            .padding(.horizontal, theme.rowHighlightInset)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut)
        .onHover { isHovering = $0 }
        .opacity(isEnabled ? 1 : 0.45)
    }
}
