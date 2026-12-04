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

/// A full-width capsule button for the one action that matters right now.
/// Tinted Liquid Glass on macOS 26 and later, a solid capsule before.
public struct PrimaryActionButton: View {
    public enum Prominence: Sendable {
        case primary
        case secondary
    }

    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isPanelSnapshot) private var isSnapshot
    @State private var isHovering = false
    private let title: String
    private let icon: PanelIcon
    private let tint: Color
    private let prominence: Prominence
    private let insetsHorizontally: Bool
    private let action: () -> Void

    /// `insetsHorizontally: false` when placing several buttons in an HStack
    /// that already has the panel margins.
    public init(
        _ title: String,
        icon: PanelIcon = .none,
        tint: Color = .accentColor,
        prominence: Prominence = .primary,
        insetsHorizontally: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.prominence = prominence
        self.insetsHorizontally = insetsHorizontally
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                PanelIconView(icon, size: 13)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(prominence == .primary ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background { background }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .opacity(isEnabled ? 1 : 0.45)
        .padding(.horizontal, insetsHorizontally ? theme.horizontalPadding : 0)
    }

    @ViewBuilder
    private var background: some View {
        let fill = prominence == .primary
            ? tint.opacity(isHovering ? 1 : 0.88)
            : Color.primary.opacity(isHovering ? 0.18 : 0.11)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !isSnapshot, theme.usesLiquidGlass, prominence == .primary {
            Capsule()
                .fill(Color.clear)
                .glassEffect(.regular.tint(tint).interactive(), in: Capsule())
        } else {
            Capsule().fill(fill)
        }
        #else
        Capsule().fill(fill)
        #endif
    }
}

/// A small capsule button that fits inside a row: "Mount", "Back up".
public struct PillButton: View {
    @Environment(\.glassMenuTheme) private var theme
    @Environment(\.isPanelSnapshot) private var isSnapshot
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false
    private let title: String
    private let icon: PanelIcon
    private let tint: Color?
    private let action: () -> Void

    public init(_ title: String, icon: PanelIcon = .none, tint: Color? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                PanelIconView(icon, size: 10)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .foregroundStyle(tint == nil ? Color.primary : Color.white)
            .background { background }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .opacity(isEnabled ? 1 : 0.4)
    }

    /// Interactive Liquid Glass on macOS 26+ (tinted when `tint` is set), a
    /// plain capsule before and in snapshots.
    @ViewBuilder
    private var background: some View {
        let fill = tint.map { $0.opacity(isHovering ? 1 : 0.85) } ?? Color.primary.opacity(isHovering ? 0.22 : 0.12)
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), theme.usesLiquidGlass, !isSnapshot {
            if let tint {
                Capsule().fill(Color.clear).glassEffect(.regular.tint(tint).interactive(), in: Capsule())
            } else {
                Capsule().fill(Color.clear).glassEffect(.regular.interactive(), in: Capsule())
            }
        } else {
            Capsule().fill(fill)
        }
        #else
        Capsule().fill(fill)
        #endif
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
