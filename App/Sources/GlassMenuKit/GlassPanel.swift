import SwiftUI

/// The simplest panel: one surface, a vertical stack of sections on it.
/// A panel whose content moves between groups is a `ZoneBoard`.
///
/// ```swift
/// MenuBarPanel(onOpen: refresh) {
///     GlassPanel {
///         HeaderSummary(...)
///         PanelDivider()
///         ListRow("Paris", icon: .symbol("cloud.fill"), value: "7°")
///     }
/// }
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
        .glassContent(on: background)
        .padding(.vertical, 8)
        .frame(width: theme.panelWidth)
        // Set as the container shape too, so a ConcentricRectangle inside
        // nests against these corners, as Apple's concentricity guidance asks.
        .containerShape(shape)
        .background { GlassSurface(background: background, shape: shape) }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: theme.surfaceCornerRadius, style: .continuous)
    }
}
