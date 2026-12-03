import SwiftUI

/// A titled row with a gradient bar: Weather's "Air Quality" block.
///
/// `.marker` draws the whole gradient and a knob at `value` (a position on a
/// scale). `.fill` draws the gradient up to `value` on a faint track (progress).
public struct GaugeRow: View {
    public enum Style: Sendable {
        case marker
        case fill
    }

    @Environment(\.glassMenuTheme) private var theme
    private let icon: PanelIcon
    private let title: String
    private let subtitle: String?
    private let trailing: String?
    private let value: Double
    private let gradient: Gradient
    private let style: Style

    public init(
        icon: PanelIcon = .none,
        title: String,
        subtitle: String? = nil,
        trailing: String? = nil,
        value: Double,
        gradient: Gradient,
        style: Style = .marker
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.value = value
        self.gradient = gradient
        self.style = style
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                PanelIconView(icon, size: 14)
                Text(title)
                    .font(theme.fonts.title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(theme.fonts.detail)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(theme.fonts.secondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            GradientBar(value: value, gradient: gradient, style: style)
                .padding(.top, 6)
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 2)
    }
}

/// The bar on its own, for use outside a `GaugeRow`.
public struct GradientBar: View {
    private let value: Double
    private let gradient: Gradient
    private let style: GaugeRow.Style
    private let barHeight: CGFloat = 5
    private let knob: CGFloat = 9

    public init(value: Double, gradient: Gradient, style: GaugeRow.Style = .marker) {
        self.value = value
        self.gradient = gradient
        self.style = style
    }

    private var clamped: Double { min(max(value, 0), 1) }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let x = width * clamped
            let paint = LinearGradient(gradient: gradient, startPoint: .leading, endPoint: .trailing)

            ZStack(alignment: .leading) {
                switch style {
                case .marker:
                    Capsule()
                        .fill(paint)
                        .frame(height: barHeight)
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5))
                        .frame(width: knob, height: knob)
                        .offset(x: min(max(x - knob / 2, 0), width - knob))
                case .fill:
                    Capsule()
                        .fill(Color.primary.opacity(0.15))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(paint)
                        .frame(height: barHeight)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: x)
                        }
                }
            }
            .frame(width: width, height: proxy.size.height)
        }
        .frame(height: knob)
        .animation(.smooth, value: clamped)
    }
}
