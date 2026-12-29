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

    /// Where it is mounted; nil when it is not.
    var mountPoint: String? { isMounted ? volume?.mountPoint ?? card?.info.path : nil }
    /// The disk it is on.
    var disk: String { volume?.disk ?? id }
}

/// What the panel asks of macOS for one volume.
enum DiskOperation: Hashable, Sendable {
    case mount, unmount, eject

    /// Whether `volume` goes when this is asked of `device`. Unmount is about
    /// one volume; Eject is about the disk, and takes every volume on it.
    func takesAway(_ volume: PanelDevice, askedOf device: PanelDevice) -> Bool {
        switch self {
        case .mount: false
        case .unmount: volume.id == device.id
        case .eject: volume.disk == device.disk
        }
    }
}

/// The two ends of an import, whose volumes have to stay until fujimm has
/// exited.
///
/// Each volume is known by its id and by where it is mounted, because either
/// can change meanwhile: one renamed in Finder is mounted somewhere else, and a
/// card that diskutil misses in a listing goes by its path until the next.
struct ImportRoute: Hashable, Sendable {
    /// The backup folder.
    let destination: URL
    /// Where the card is mounted; nil for one that has to be mounted first.
    /// Another "Untitled" may have its path by now.
    private let source: String?
    private var volumes: Set<PanelDevice.ID>

    init(from card: CardItem, to destination: URL, among devices: [PanelDevice]) {
        self.destination = destination
        source = devices.first { $0.id == card.diskTarget }?.mountPoint
        volumes = [card.diskTarget]
        volumes.formUnion(devices.filter(needs).map(\.id))
        // Mounted a moment ago, the backup disk can be there before a listing
        // says so. It goes by its name meanwhile, as its tile does.
        if !devices.contains(where: holdsDestination) {
            let name = DestinationInfo.externalVolumeName(of: destination)
            volumes.formUnion(devices.filter { !$0.isMounted && $0.name == name }.map(\.id))
        }
    }

    func needs(_ device: PanelDevice) -> Bool {
        if volumes.contains(device.id) || holdsDestination(device) { return true }
        return source != nil && device.mountPoint == source
    }

    private func holdsDestination(_ device: PanelDevice) -> Bool {
        device.mountPoint.map(destination.isOnVolume(mountedAt:)) == true
    }
}

extension URL {
    /// The volume's own top level counts: a whole disk can be the backup folder.
    func isOnVolume(mountedAt mountPoint: String) -> Bool {
        path == mountPoint || path.hasPrefix(mountPoint + "/")
    }
}
