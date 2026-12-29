@testable import FujimmBar

/// The store's actions take a tile. A test often holds the card or the volume.
extension BarStore {
    func unmount(_ card: CardItem) { unmount(PanelDevice(card: card)) }
    func eject(_ card: CardItem) { eject(PanelDevice(card: card)) }
    func mount(_ volume: RemovableDevice) { mount(PanelDevice(volume: volume, role: role(of: volume))) }
    func unmount(_ volume: RemovableDevice) { unmount(PanelDevice(volume: volume, role: role(of: volume))) }
    func eject(_ volume: RemovableDevice) { eject(PanelDevice(volume: volume, role: role(of: volume))) }
}
