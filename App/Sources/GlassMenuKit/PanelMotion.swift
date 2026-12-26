import SwiftUI

/// How the panel moves: every spring and duration in one place.
///
/// Three rules, from Apple's motion guidance. Movement answers something that
/// really changed (an item moves once the system says so, not when a button
/// is pressed). It is brief, and a spring can be retargeted at any moment, so
/// nobody waits for it. And it is never the only sign: the words and the
/// symbol change too, which is all that is left under Reduce Motion.
public struct PanelMotion: Sendable, Equatable {
    /// An item gliding to another zone, and the surfaces that make room.
    public var travelDuration: TimeInterval = 0.5
    /// 0 stops dead, 1 never settles.
    public var travelBounce: Double = 0.32
    /// How far apart two pieces of glass already flow into one while an item
    /// travels, in points. From the gap between two zones up, the zones join
    /// for the length of the trip.
    public var fusion: CGFloat = 18

    public init() {}

    /// From one zone to the other.
    public var travel: Animation { .spring(duration: travelDuration, bounce: travelBounce) }
    /// Something changing where it stands: a figure, a bar, a caption.
    public var settle: Animation { .smooth(duration: 0.3) }
    /// A short crossfade: hover, the moving tile's own surface, and what
    /// replaces travel under Reduce Motion.
    public var fade: Animation { .easeOut(duration: 0.18) }

    /// When a travelling item can be taken as arrived. A spring's duration is
    /// what it feels like, not when it stops; with a bounce, the tail is
    /// about as long again.
    var travelTime: Duration { .seconds(travelDuration * (1 + travelBounce) + 0.1) }

    /// The spacing of the glass around zones `gap` apart. At rest it stays
    /// under the gap whatever `fusion` says: two zones are two surfaces.
    func glassSpacing(isTravelling: Bool, gap: CGFloat) -> CGFloat {
        isTravelling ? fusion : min(fusion, max(0, gap - 1))
    }
}
