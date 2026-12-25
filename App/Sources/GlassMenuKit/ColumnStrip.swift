import SwiftUI

/// One column of a `ColumnStrip`.
public struct StripItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var label: String
    public var icon: PanelIcon
    /// Optional small line under the icon ("10 %" in Weather).
    public var caption: String?
    public var value: String
    /// The column in words, for VoiceOver and as its tooltip: an icon says
    /// nothing to one and little to the other.
    public var summary: String?

    public init(
        id: String, label: String, icon: PanelIcon, caption: String? = nil, value: String, summary: String? = nil
    ) {
        self.id = id
        self.label = label
        self.icon = icon
        self.caption = caption
        self.value = value
        self.summary = summary
    }
}

/// Evenly spaced columns of label / icon (+ caption) / value: Weather's hourly
/// forecast. Values stay on one baseline whether or not a column has a caption.
/// Five or six columns fit the default 300 pt width.
public struct ColumnStrip<Menu: View>: View {
    @Environment(\.glassMenuTheme) private var theme
    private let items: [StripItem]
    private let minimumColumns: Int
    private let hasMenu: Bool
    private let menu: (StripItem) -> Menu

    /// `minimumColumns` keeps column widths equal on a short page (the last
    /// page of a `SwipePager`) by padding with empty columns. `menu` is the
    /// right-click menu of one column.
    public init(
        items: [StripItem],
        minimumColumns: Int = 0,
        @ViewBuilder menu: @escaping (StripItem) -> Menu
    ) {
        self.items = items
        self.minimumColumns = minimumColumns
        self.hasMenu = true
        self.menu = menu
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(items) { item in
                if hasMenu {
                    column(item)
                        .contentShape(Rectangle())
                        .contextMenu { menu(item) }
                } else {
                    column(item)
                }
            }
            ForEach(items.count..<max(items.count, minimumColumns), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
        .padding(.horizontal, theme.horizontalPadding - 8)
        .padding(.vertical, 2)
    }

    private func column(_ item: StripItem) -> some View {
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
            .frame(height: items.contains { $0.caption != nil } ? 34 : 20)
            Text(item.value)
                .font(theme.fonts.stripValue)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .modifier(Spoken(summary: item.summary))
    }

    private struct Spoken: ViewModifier {
        let summary: String?

        @ViewBuilder
        func body(content: Content) -> some View {
            if let summary {
                content
                    .help(summary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(summary)
            } else {
                content.accessibilityElement(children: .combine)
            }
        }
    }
}

public extension ColumnStrip where Menu == EmptyView {
    init(items: [StripItem], minimumColumns: Int = 0) {
        self.items = items
        self.minimumColumns = minimumColumns
        self.hasMenu = false
        self.menu = { _ in EmptyView() }
    }
}
