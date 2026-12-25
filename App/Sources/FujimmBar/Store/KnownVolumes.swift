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
/// mounted, so that a card the user unmounts from the panel is still a card
/// in "Other volumes", and an unmounted backup disk is still not one.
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
/// Recorded under the volume's UUID from DiskArbitration (live mode) and
/// under its BSD identifier, and looked up by the UUID when the device has
/// one, by the identifier otherwise: a disk given an identifier another one
/// had carries its own UUID and starts unknown, and a volume whose UUID is
/// not reported while it is unmounted (demo mode has none at all) is still
/// found. Only volumes still attached are kept, so a disk that comes back
/// starts unknown too.
struct KnownVolumes: Hashable, Sendable {
    /// Volume key to whether fujimm listed it when it was last mounted.
    private(set) var listedAsCard: [String: Bool] = [:]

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
    }

    func role(of device: RemovableDevice) -> VolumeRole {
        let key = device.volumeUUID.map { "uuid:" + $0 } ?? "bsd:" + device.identifier
        if let listed = listedAsCard[key] { return listed ? .card : .notACard }
        if device.isInSDSlot { return .card }
        return device.isMounted ? .notACard : .unknown
    }

    private static func keys(of device: RemovableDevice) -> [String] {
        ["bsd:" + device.identifier] + (device.volumeUUID.map { ["uuid:" + $0] } ?? [])
    }
}

extension RemovableDevice {
    /// The built-in SD reader, and readers that report the same bus.
    var isInSDSlot: Bool { busProtocol == "Secure Digital" }
}
