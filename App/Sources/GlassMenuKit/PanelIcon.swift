import SwiftUI

/// What sits in an icon slot.
///
/// Icons are data, not views, so a model can carry them and any component can
/// render them: swap the enum value to swap the glyph, without touching a view.
public enum PanelIcon: Hashable, Sendable {
    /// SF Symbol, hierarchical rendering, current foreground style.
    case symbol(String)
    /// SF Symbol in its own colours.
    case multicolor(String)
    /// SF Symbol in a single colour.
    case tinted(String, Color)
    /// SF Symbol with one colour per layer: `.palette("checkmark.circle.fill",
    /// .white, .green)` is a white tick on a green disc.
    case palette(String, Color, Color)
    /// SF Symbol with a repeating pulse, for work in progress.
    case pulsing(String, Color? = nil)
    /// Image from the app's asset catalog (custom glyphs, brand marks).
    case asset(String)
    /// Nothing. Components drop the slot entirely.
    case none
}

/// Renders a `PanelIcon` at a given point size.
public struct PanelIconView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let icon: PanelIcon
    private let size: CGFloat

    public init(_ icon: PanelIcon, size: CGFloat = 15) {
        self.icon = icon
        self.size = size
    }

    public var body: some View {
        switch icon {
        case .symbol(let name):
            symbol(name)
                .symbolRenderingMode(.hierarchical)
        case .multicolor(let name):
            symbol(name)
                .symbolRenderingMode(.multicolor)
        case .tinted(let name, let color):
            symbol(name)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
        case .palette(let name, let primary, let secondary):
            symbol(name)
                .symbolRenderingMode(.palette)
                .foregroundStyle(primary, secondary)
        case .pulsing(let name, let color):
            symbol(name)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color ?? Color.primary)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
        case .asset(let name):
            Image(name)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        case .none:
            EmptyView()
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .medium))
    }
}
