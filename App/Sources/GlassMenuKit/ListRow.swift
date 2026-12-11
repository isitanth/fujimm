import SwiftUI

/// A list line: title (+ optional subtitle) on the left, an icon column and a
/// right-aligned value on the right, a rounded highlight on hover or selection.
/// Weather's city list ("Mumbai  ☾  24°").
///
/// Pass `action` to make the row clickable. The `accessory` slot sits between
/// the title and the icon column, for a `RowActionButton` or a badge. Attach
/// `.contextMenu` from outside for secondary actions.
public struct ListRow<Accessory: View>: View {
    @Environment(\.glassMenuTheme) private var theme
    @State private var isHovering = false

    private let title: String
    private let subtitle: String?
    private let icon: PanelIcon
    private let value: String?
    private let isSelected: Bool
    private let action: (() -> Void)?
    private let accessory: Accessory

    public init(
        _ title: String,
        subtitle: String? = nil,
        icon: PanelIcon = .none,
        value: String? = nil,
        isSelected: Bool = false,
        action: (() -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.value = value
        self.isSelected = isSelected
        self.action = action
        self.accessory = accessory()
    }

    public var body: some View {
        Group {
            if let action {
                Button(action: action) { row }
                    .buttonStyle(.plain)
            } else {
                row
            }
        }
        .onHover { isHovering = $0 }
    }

    private var isHighlighted: Bool {
        isSelected || (isHovering && action != nil)
    }

    private var row: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(theme.fonts.rowTitle)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(theme.fonts.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            accessory
            if icon != .none {
                PanelIconView(icon, size: 15)
                    .frame(width: theme.trailingIconWidth)
            }
            if let value {
                Text(value)
                    .font(theme.fonts.rowValue)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(width: theme.trailingValueWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, theme.horizontalPadding - theme.rowHighlightInset)
        .frame(minHeight: theme.rowHeight)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: theme.rowCornerRadius, style: .continuous)
                .fill(Color.primary.opacity(isHighlighted ? theme.highlightOpacity : 0))
        )
        .padding(.horizontal, theme.rowHighlightInset)
    }
}

public extension ListRow where Accessory == EmptyView {
    init(
        _ title: String,
        subtitle: String? = nil,
        icon: PanelIcon = .none,
        value: String? = nil,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title, subtitle: subtitle, icon: icon, value: value,
            isSelected: isSelected, action: action,
            accessory: { EmptyView() }
        )
    }
}
