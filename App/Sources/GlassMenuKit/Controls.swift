import SwiftUI

/// A circular gauge with free content in the middle (a percentage, a word).
public struct RingGauge<Center: View>: View {
    private let value: Double
    private let gradient: Gradient
    private let lineWidth: CGFloat
    private let size: CGFloat
    private let center: Center

    public init(
        value: Double,
        gradient: Gradient,
        lineWidth: CGFloat = 10,
        size: CGFloat = 128,
        @ViewBuilder center: () -> Center
    ) {
        self.value = value
        self.gradient = gradient
        self.lineWidth = lineWidth
        self.size = size
        self.center = center()
    }

    private var clamped: Double { min(max(value, 0), 1) }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(clamped, 0.001))
                .stroke(
                    AngularGradient(
                        gradient: gradient,
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * max(clamped, 0.001))
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            center
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .animation(.smooth, value: clamped)
    }
}

/// A tinted status capsule: icon and a few words.
public struct StatusChip: View {
    private let icon: PanelIcon
    private let title: String
    private let tint: Color

    public init(_ title: String, icon: PanelIcon = .none, tint: Color = .secondary) {
        self.title = title
        self.icon = icon
        self.tint = tint
    }

    public var body: some View {
        HStack(spacing: 4) {
            PanelIconView(icon, size: 10)
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Capsule().fill(tint.opacity(0.18)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.5))
    }
}

/// A one-line header for layouts that need the space for something else:
/// title and subtitle on the left, a value and a chip on the right.
public struct CompactHeader: View {
    @Environment(\.glassMenuTheme) private var theme
    private let title: String
    private let titleAccessory: PanelIcon
    private let subtitle: String?
    private let value: String?
    private let chip: StatusChip?

    public init(
        title: String,
        titleAccessory: PanelIcon = .none,
        subtitle: String? = nil,
        value: String? = nil,
        chip: StatusChip? = nil
    ) {
        self.title = title
        self.titleAccessory = titleAccessory
        self.subtitle = subtitle
        self.value = value
        self.chip = chip
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(theme.fonts.title)
                        .lineLimit(1)
                    PanelIconView(titleAccessory, size: 9)
                }
                if let subtitle {
                    Text(subtitle)
                        .font(theme.fonts.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                if let value {
                    Text(value)
                        .font(.system(size: 20, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                if let chip { chip }
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 2)
    }
}

/// How far something has got: a thin bar in the colour of its state. VoiceOver
/// does not stop on it, since the figure beside it says the same thing.
public struct PanelProgressBar: View {
    private let value: Double
    private let tint: Color
    private let height: CGFloat = 6

    public init(value: Double, tint: Color) {
        self.value = value
        self.tint = tint
    }

    public var body: some View {
        Capsule()
            .fill(FillShapeStyle().secondary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(tint)
                        .frame(width: proxy.size.width * min(max(value, 0), 1))
                }
            }
            .clipShape(Capsule())
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// The system's small spinner. `ImageRenderer` cannot draw it: a snapshot
/// shows a still symbol in its place.
public struct PanelSpinner: View {
    @Environment(\.isPanelSnapshot) private var isSnapshot

    public init() {}

    public var body: some View {
        if isSnapshot {
            PanelIconView(.symbol("progress.indicator"), size: 14)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}
