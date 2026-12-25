import Foundation

/// The two halves of the panel, top to bottom. Every volume is in the one its
/// own state puts it in, whatever kind of volume it is.
enum PanelZone: Hashable, Sendable, CaseIterable {
    case mounted, unmounted
}

/// One removable volume in the panel: a camera card or not, mounted or not.
///
/// It keeps its id through a mount and an unmount. That is what lets its tile
/// travel from one zone to the other instead of vanishing here and appearing
/// there. And it holds everything its tile shows, so that any change of the
/// tile's size is a change of the item, which the board can see and animate.
struct PanelDevice: Identifiable, Hashable, Sendable {
    /// The BSD identifier; the mount path for a card on a volume diskutil does
    /// not list as removable.
    let id: String
    var name: String
    var zone: PanelZone
    var role: VolumeRole
    /// What fujimm says of a camera card. For one that is not mounted, what it
    /// said last.
    var card: CardItem?
    /// What diskutil says of the volume, when it lists it.
    var volume: RemovableDevice?
    /// What was asked of it and has not shown yet.
    var pending: DiskOperation?
    /// Why the last thing asked of it did not work.
    var problem: String?

    /// A card fujimm lists, so a mounted one.
    init(card: CardItem) {
        id = card.diskTarget
        name = card.info.name
        zone = .mounted
        role = .card
        self.card = card
        volume = card.device
    }

    /// Any other volume.
    /// - Parameter lastCard: what fujimm said of it when it was last mounted,
    ///   which counts only while it is a card waiting to be mounted.
    init(volume: RemovableDevice, role: VolumeRole, lastCard: CardItem? = nil) {
        id = volume.identifier
        name = volume.name
        zone = volume.isMounted ? .mounted : .unmounted
        self.role = role
        card = role == .card && !volume.isMounted ? lastCard : nil
        self.volume = volume
    }

    var isMounted: Bool { zone == .mounted }
    var isCard: Bool { role == .card }
}

/// What the panel asks of macOS for one volume.
enum DiskOperation: Hashable, Sendable {
    case mount, unmount, eject
}
