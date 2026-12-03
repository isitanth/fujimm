import SwiftUI

/// One column of a `ColumnStrip`.
public struct StripItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var label: String
    public var icon: PanelIcon
    /// Optional small line under the icon ("10 %" in Weather).
    public var caption: String?
    public var value: String

    public init(id: String, label: String, icon: PanelIcon, caption: String? = nil, value: String) {
        self.id = id
        self.label = label
        self.icon = icon
        self.caption = caption
        self.value = value
    }
}

/// Evenly spaced columns of label / icon (+ caption) / value: Weather's hourly
/// forecast. Values stay on one baseline whether or not a column has a caption.
/// Five or six columns fit the default 300 pt width.
public struct ColumnStrip: View {
    @Environment(\.glassMenuTheme) private var theme
    private let items: [StripItem]

    public init(items: [StripItem]) {
        self.items = items
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(items) { item in
                VStack(spacing: 6) {
                    Text(item.label)
                        .font(theme.fonts.stripLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    VStack(spacing: 1) {
                        PanelIconView(item.icon, size: 17)
                        if let caption = item.caption {
                            Text(caption)
                                .font(theme.fonts.stripCaption)
                                .foregroundStyle(theme.captionAccent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(height: 34)
                    Text(item.value)
                        .font(theme.fonts.stripValue)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, theme.horizontalPadding - 8)
        .padding(.vertical, 2)
    }
}
