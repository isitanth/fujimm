import Foundation

/// Transparent room kept around the glass, for the shadow it casts. A window
/// exactly the glass's size cuts that shadow off at its edges, which shows as
/// a faint square around each rounded corner.
struct PanelRoom: Equatable, Sendable {
    var top: CGFloat
    var sides: CGFloat
    var bottom: CGFloat

    /// Only the gap to the menu bar above, so the window never reaches over
    /// other items.
    static let standard = PanelRoom(top: PanelPlacement.gap, sides: 24, bottom: 24)
}

/// Where the panel's window goes: under the item, inside its screen.
/// Arithmetic only, in AppKit's coordinates (y grows upward).
enum PanelPlacement {
    /// Between the menu bar and the glass.
    static let gap: CGFloat = 6
    /// Between the glass and the screen's edges.
    static let margin: CGFloat = 8

    /// - Parameters:
    ///   - glass: the size of what is drawn, without the room.
    ///   - item: the status item, on screen.
    ///   - screen: the visible frame of the item's screen.
    /// - Returns: the window's frame. The glass's left edge follows the item's,
    ///   as a menu's does, and moves only to stay on the screen.
    static func window(glass: CGSize, under item: CGRect, on screen: CGRect, room: PanelRoom = .standard) -> CGRect {
        let rightmost = screen.maxX - margin - glass.width
        let x = max(min(item.minX, rightmost), screen.minX + margin)
        let top = item.minY - gap
        return CGRect(
            x: x - room.sides,
            y: top - glass.height - room.bottom,
            width: glass.width + 2 * room.sides,
            height: glass.height + room.top + room.bottom
        )
    }

    /// The height the window takes when its content's height changes.
    ///
    /// It grows at once and shrinks only when the movement is over: the layout
    /// is already at its new, shorter height while the surfaces are still on
    /// their way there, and a window that followed would cut them.
    /// - Returns: the height to take now, and the one to take afterwards, nil
    ///   when there is nothing left to do.
    static func height(from current: CGFloat, to target: CGFloat) -> (now: CGFloat, later: CGFloat?) {
        target >= current ? (target, nil) : (current, target)
    }

    /// How long after the content took a smaller size the window follows.
    /// Longer than any movement in the kit (`PanelMotion.travelTime`).
    static let settlingTime: Duration = .seconds(1)

    // MARK: Presses

    /// What a press on the screen lands on, as far as an open panel cares.
    enum PressTarget: Equatable, Sendable {
        case panel
        /// The status item the panel hangs from.
        case item
        /// Somewhere else in a menu bar.
        case menuBar
        case elsewhere
    }

    /// - Parameters:
    ///   - window: the panel's window, on screen.
    ///   - item: the status item, on screen.
    ///   - screens: each screen's frame and the part of it apps can use.
    static func target(
        of point: CGPoint, window: CGRect, item: CGRect, screens: [(frame: CGRect, visible: CGRect)]
    ) -> PressTarget {
        if isInside(point, item) { return .item }
        if isOnGlass(CGPoint(x: point.x - window.minX, y: point.y - window.minY), of: window.size) { return .panel }
        guard let screen = screens.first(where: { isInside(point, $0.frame) }) else { return .elsewhere }
        return point.y > screen.visible.maxY ? .menuBar : .elsewhere
    }

    /// Whether a point of the window, from its bottom left corner, is on what
    /// the panel draws and not in the room around it. The gap between two
    /// zones counts as on it.
    static func isOnGlass(_ point: CGPoint, of window: CGSize, room: PanelRoom = .standard) -> Bool {
        let glass = CGRect(
            x: room.sides, y: room.bottom,
            width: window.width - 2 * room.sides, height: window.height - room.top - room.bottom
        )
        return isInside(point, glass)
    }

    /// Edges included, unlike `CGRect.contains`: the pointer pushed against
    /// the top of the screen reports the screen's very edge, and that is the
    /// quickest way to a menu bar item.
    private static func isInside(_ point: CGPoint, _ rect: CGRect) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }
}
