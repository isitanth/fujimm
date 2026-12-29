import Foundation

/// What a removable volume is to the panel: a camera card, something else,
/// or, for a volume that is not mounted, possibly either.
enum VolumeRole: Hashable, Sendable {
    /// A camera card, mounted or waiting to be mounted.
    case card
    /// Not a camera card: the backup disk, a stick, an SD card without DCIM.
    case notACard
    /// Waiting to be mounted, and nothing says which: a disk on USB the app
    /// has not seen mounted. A card in a USB reader and a backup disk look
    /// alike to diskutil until fujimm can read their folders.
    case unknown
}

/// Which volumes fujimm listed as cards the last time the app saw them
/// mounted, and what it said of them, so that a card the user unmounts from
/// the panel is still a card there, as much backed up as it was, and an
/// unmounted backup disk is still not one.
///
/// A mounted volume is a card when `fujimm --list` lists it. A volume that
/// is not mounted cannot be asked: diskutil knows its bus and its size, and
/// whether there is a DCIM folder is fujimm's to read. So a volume waiting
/// to be mounted is
/// - `.card` when fujimm listed it the last time it was mounted, or when the
///   app has not seen it mounted and it sits in an SD slot (the built-in
///   reader reports the Secure Digital bus; it holds nothing but cards);
/// - `.notACard` when it was mounted and fujimm did not list it;
/// - `.unknown` otherwise.
///
/// That is recorded under the volume's UUID from DiskArbitration (live mode)
/// and under its BSD identifier, and looked up by the UUID when the device has
/// one, by the identifier otherwise: a disk given an identifier another one
/// had carries its own UUID and starts unknown, and a volume whose UUID is
/// not reported while it is unmounted (demo mode has none at all) is still
/// found. Only volumes still attached are kept, so a disk that comes back
/// starts unknown too.
struct KnownVolumes: Hashable, Sendable {
    /// Volume key to whether fujimm listed it when it was last mounted.
    private(set) var listedAsCard: [String: Bool] = [:]
    /// BSD identifier to the card as it was the last time it was seen mounted
    /// there. Not by UUID, which two cards can share.
    private(set) var lastSeen: [String: CardItem] = [:]

    /// After every successful refresh.
    /// - Parameters:
    ///   - cards: the panel's cards, each with the device it was matched to.
    ///   - devices: every removable volume diskutil reports, mounted or not.
    mutating func update(cards: [CardItem], devices: [RemovableDevice]) {
        let cardDevices = Set(cards.compactMap { $0.device?.identifier })
        for device in devices where device.isMounted {
            let listed = cardDevices.contains(device.identifier)
            for key in Self.keys(of: device) { listedAsCard[key] = listed }
        }
        let attached = Set(devices.flatMap(Self.keys(of:)))
        listedAsCard = listedAsCard.filter { attached.contains($0.key) }
        lastSeen = lastSeen.filter { id, _ in devices.contains { $0.identifier == id } }
    }

    /// Before a refresh replaces the panel's cards: the ones it had, with what
    /// their last dry run said.
    /// - Parameter inDoubt: the ones it may not have been about. What was
    ///   known of those stands, or that nothing is.
    mutating func remember(_ cards: [CardItem], inDoubt: Set<CardItem.ID> = []) {
        for var card in cards {
            guard let device = card.device else { continue }
            if inDoubt.contains(card.id) {
                guard lastCard(on: device) == nil else { continue }
                card = card.unchecked
            }
            lastSeen[device.identifier] = card
        }
    }

    /// They were compared with a folder that is no longer the backup folder.
    mutating func forgetComparisons() {
        lastSeen = lastSeen.mapValues(\.unchecked)
    }

    /// The card on that volume as it was the last time fujimm listed it, nil
    /// when it has not since the volume was attached. A disk that left and came
    /// back between two refreshes was never seen missing, so `update` kept it.
    func lastCard(on device: RemovableDevice) -> CardItem? {
        lastSeen[device.identifier].flatMap { $0.isStill(on: device) ? $0 : nil }
    }

    func role(of device: RemovableDevice) -> VolumeRole {
        if let listed = listedAsCard[Self.key(of: device)] { return listed ? .card : .notACard }
        if device.isInSDSlot { return .card }
        return device.isMounted ? .notACard : .unknown
    }

    /// What a volume is looked up under.
    private static func key(of device: RemovableDevice) -> String {
        device.volumeUUID.map { "uuid:" + $0 } ?? "bsd:" + device.identifier
    }

    /// What it is recorded under.
    private static func keys(of device: RemovableDevice) -> [String] {
        ["bsd:" + device.identifier] + (device.volumeUUID.map { ["uuid:" + $0] } ?? [])
    }
}

extension RemovableDevice {
    /// The built-in SD reader, and readers that report the same bus.
    var isInSDSlot: Bool { busProtocol == "Secure Digital" }
}
