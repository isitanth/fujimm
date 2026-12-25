import SwiftUI

/// The panel's buttons: fills on the glass, never glass of their own
/// (`GlassSurface` says why). The fills are the system's, so they follow the
/// appearance, the vibrancy and the contrast setting without a colour here.
///
/// ```swift
/// Button("Back up", action: start).buttonStyle(PanelButtonStyle(.prominent))
/// ```
///
/// Drawn in SwiftUI rather than left to `.bordered`: that one is an AppKit
/// control, which `ImageRenderer` replaces with a placeholder, and the panel
/// is checked through rendered snapshots.
public struct PanelButtonStyle: ButtonStyle {
    public enum Prominence: Sendable {
        /// "Unmount", "Stop": a quiet capsule.
        case standard
        /// The one action that matters right now, in the accent colour. At
        /// most one per item: two side by side say nothing.
        case prominent
        /// A symbol alone. Its surface shows under the pointer only.
        case icon
    }

    private let prominence: Prominence
    private let isFullWidth: Bool

    /// - Parameter isFullWidth: takes the width it is offered instead of its
    ///   title's. Otherwise the title is never cut, whatever it sits beside.
    public init(_ prominence: Prominence = .standard, isFullWidth: Bool = false) {
        self.prominence = prominence
        self.isFullWidth = isFullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        PanelButtonBody(prominence: prominence, isFullWidth: isFullWidth, configuration: configuration)
    }
}

private struct PanelButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.glassMenuTheme) private var theme
    @State private var isHovering = false
    let prominence: PanelButtonStyle.Prominence
    let isFullWidth: Bool
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .font(font)
            .lineLimit(1)
            .fixedSize(horizontal: !isFullWidth, vertical: true)
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: height, maxWidth: isFullWidth ? .infinity : nil)
            .frame(height: height)
            .background(fill, in: Capsule())
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(.primary.opacity(0.5), lineWidth: 1)
                }
            }
            .contentShape([.interaction, .focusEffect], Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isHovering = $0 }
            .animation(theme.motion.fade, value: isHovering)
    }

    private var isActive: Bool { isEnabled && isHovering }

    private var height: CGFloat { prominence == .prominent ? 28 : 24 }

    private var horizontalPadding: CGFloat {
        switch prominence {
        case .standard: 11
        case .prominent: 14
        case .icon: 0
        }
    }

    private var font: Font {
        switch prominence {
        case .standard: .system(size: 12, weight: .medium)
        case .prominent: .system(size: 13, weight: .semibold)
        case .icon: .system(size: 12, weight: .semibold)
        }
    }

    private var foreground: AnyShapeStyle {
        switch prominence {
        case .standard: AnyShapeStyle(.primary)
        case .prominent: AnyShapeStyle(.white)
        case .icon: AnyShapeStyle(isActive ? HierarchicalShapeStyle.primary : .secondary)
        }
    }

    private var fill: AnyShapeStyle {
        switch prominence {
        case .prominent:
            AnyShapeStyle(TintShapeStyle().opacity(configuration.isPressed ? 0.7 : isActive ? 0.88 : 1))
        case .standard:
            configuration.isPressed ? AnyShapeStyle(FillShapeStyle())
                : isActive ? AnyShapeStyle(FillShapeStyle().secondary)
                : AnyShapeStyle(FillShapeStyle().tertiary)
        case .icon:
            configuration.isPressed ? AnyShapeStyle(FillShapeStyle().secondary)
                : isActive ? AnyShapeStyle(FillShapeStyle().tertiary)
                : AnyShapeStyle(.clear)
        }
    }
}

/// A capsule button that fits inside a row: "Mount", "Back up". Prominent when
/// it carries a tint.
public struct PillButton: View {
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
            }
        }
        .buttonStyle(PanelButtonStyle(tint == nil ? .standard : .prominent))
        .tint(tint)
    }
}

/// A full-width button for the one action that matters right now.
public struct PrimaryActionButton: View {
    public enum Prominence: Sendable {
        case primary
        case secondary
    }

    @Environment(\.glassMenuTheme) private var theme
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
            }
        }
        .buttonStyle(PanelButtonStyle(prominence == .primary ? .prominent : .standard, isFullWidth: true))
        .tint(tint)
        .padding(.horizontal, insetsHorizontally ? theme.horizontalPadding : 0)
    }
}

/// A small round button for a row: eject, refresh, stop.
public struct RowActionButton: View {
    private let icon: PanelIcon
    private let help: String
    private let action: () -> Void

    /// - Parameter help: the tooltip, and what VoiceOver reads: a symbol says
    ///   nothing on its own.
    public init(_ icon: PanelIcon, help: String, action: @escaping () -> Void) {
        self.icon = icon
        self.help = help
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            PanelIconView(icon, size: 12)
        }
        .buttonStyle(PanelButtonStyle(.icon))
        .help(help)
        .accessibilityLabel(help)
    }
}
