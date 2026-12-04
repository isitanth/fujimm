import AppKit
import GlassMenuKit
import SwiftUI

// Pieces every layout shares: card rows, other devices, errors, the footer,
// the eject confirmation, the day detail and the "no card" header.

/// One row per card, click to select, right-click for actions.
struct CardList: View {
    let store: BarStore

    var body: some View {
        ForEach(store.cards) { card in
            ListRow(
                card.info.name,
                icon: card.state.icon,
                value: card.state.shortValue,
                isSelected: card.id == store.selectedCard?.id,
                action: { store.select(card.id) }
            )
            .contextMenu { CardMenu(store: store, card: card) }
        }
    }
}

struct CardMenu: View {
    let store: BarStore
    let card: CardItem

    var body: some View {
        Button("Back up now") { store.startImport(card.id) }
            .disabled(!card.state.canImport || store.isImporting)
        Button("Deep check (SHA-256)") { store.deepCheck(card.id) }
            .disabled(card.state.isImporting)
        Divider()
        Button("Show in Finder") { store.reveal(card) }
        Button("Unmount") { store.unmount(card) }
            .disabled(card.state.isImporting)
        Button("Eject") { EjectFlow.request(card, store: store) }
            .disabled(card.state.isImporting)
    }
}

/// "Other devices ˅": removable volumes that are not camera cards.
struct DevicesSection: View {
    let store: BarStore
    @State private var isExpanded: Bool

    init(store: BarStore, initiallyExpanded: Bool = true) {
        self.store = store
        self._isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        if !store.otherDevices.isEmpty {
            PanelDivider()
            DisclosureSection("Other devices", isExpanded: $isExpanded) {
                ForEach(store.otherDevices) { device in
                    DeviceRow(store: store, device: device)
                }
            }
        }
    }
}

struct DeviceRow: View {
    let store: BarStore
    let device: RemovableDevice

    var body: some View {
        ListRow(
            device.name,
            subtitle: device.isMounted ? nil : "Not mounted",
            icon: .symbol(device.isMounted ? "externaldrive.fill" : "externaldrive"),
            value: Fmt.bytes(device.totalSize)
        ) {
            if device.isMounted {
                RowActionButton(.symbol("eject.fill"), help: "Eject \(device.name)") {
                    store.eject(device)
                }
            } else {
                RowActionButton(.symbol("arrow.up.circle"), help: "Mount \(device.name)") {
                    store.mount(device)
                }
            }
        }
        .contextMenu { DeviceMenu(store: store, device: device) }
    }
}

struct DeviceMenu: View {
    let store: BarStore
    let device: RemovableDevice

    var body: some View {
        if device.isMounted {
            Button("Unmount") { store.unmount(device) }
        } else {
            Button("Mount") { store.mount(device) }
        }
        Button("Eject") { store.eject(device) }
    }
}

struct ErrorSection: View {
    let store: BarStore

    var body: some View {
        if let error = store.lastError {
            PanelDivider()
            PanelSection {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(3)
            }
        }
    }
}

/// Command rows at the bottom. `cardActions: false` for layouts that put
/// the card's actions elsewhere.
struct PanelFooter: View {
    let store: BarStore
    var cardActions = true
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if cardActions, let card = store.selectedCard {
            if card.state.isImporting {
                FooterRow("Stop import", shortcut: KeyboardShortcut(".")) {
                    store.cancelImport()
                }
            } else {
                FooterRow("Back up \(card.info.name)", shortcut: KeyboardShortcut("i")) {
                    store.startImport(card.id)
                }
                .disabled(!card.state.canImport || store.isImporting)

                FooterRow("Deep check (SHA-256)") {
                    store.deepCheck(card.id)
                }

                FooterRow("Eject \(card.info.name)", shortcut: KeyboardShortcut("e")) {
                    EjectFlow.request(card, store: store)
                }
            }
        }
        FooterRow("Open backup folder", shortcut: KeyboardShortcut("o")) {
            store.openDestination()
        }
        FooterRow("Layout: \(store.layout.label)", shortcut: KeyboardShortcut("l")) {
            withAnimation(.snappy) { store.cycleLayout() }
        }
        FooterRow("Settings…", shortcut: KeyboardShortcut(",")) {
            NSApp.activate()
            openSettings()
        }
        FooterRow("Quit", shortcut: KeyboardShortcut("q")) {
            NSApp.terminate(nil)
        }
    }
}

/// Ejecting is the step before formatting in camera, so a card that is not
/// fully backed up asks first. Same rule as the CLI's eject gate.
@MainActor
enum EjectFlow {
    static func request(_ card: CardItem, store: BarStore) {
        guard !card.state.isFullyBackedUp else {
            store.eject(card)
            return
        }
        let alert = NSAlert()
        alert.messageText = "\(card.info.name) holds files that are not backed up."
        alert.informativeText = "Ejecting does not delete anything, but it usually comes right before formatting the card in camera."
        alert.addButton(withTitle: "Back Up First")
        alert.addButton(withTitle: "Eject Anyway")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: store.startImport(card.id)
        case .alertSecondButtonReturn: store.eject(card)
        default: break
        }
    }
}

/// Header shown when no card is mounted.
struct NoCardHeader: View {
    var body: some View {
        HeaderSummary(
            title: "No card",
            value: "—",
            statusIcon: .symbol("sdcard"),
            statusTitle: "Waiting for a card",
            statusDetail: "Insert one, or mount it below"
        )
    }
}

/// Header for layouts that give the space to something else (B, C).
struct CardCompactHeader: View {
    let card: CardItem

    var body: some View {
        CompactHeader(
            title: card.info.name,
            titleAccessory: .symbol(card.info.fujifilm ? "camera.fill" : "sdcard.fill"),
            subtitle: card.contentsLine,
            value: card.state.heroValue,
            chip: StatusChip(card.state.title, icon: card.state.icon, tint: card.state.tint)
        )
    }
}

/// One shooting day: what it holds, whether it is safe, and its two actions.
struct DayDetail: View {
    let store: BarStore
    let card: CardItem
    let day: DayBucket
    @Environment(\.glassMenuTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.longDay(day.day))
                        .font(.system(size: 13, weight: .semibold))
                    Text(day.contentsLine)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                StatusChip(day.state.title, icon: day.state.icon, tint: day.state.tint)
            }
            DayActions(store: store, card: card, day: day)
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.vertical, 2)
    }
}

/// "Back up this day" (fujimm --since D --until D) and "Show in backup".
struct DayActions: View {
    let store: BarStore
    let card: CardItem
    let day: DayBucket

    var body: some View {
        HStack(spacing: 8) {
            if day.state.needsBackup {
                PrimaryActionButton(
                    "Back up this day", icon: .symbol("arrow.down.circle.fill"),
                    insetsHorizontally: false
                ) {
                    store.startImport(card.id, day: day.day)
                }
                .disabled(store.isImporting)
            }
            PrimaryActionButton(
                "Show in backup", icon: .symbol("folder"),
                prominence: .secondary, insetsHorizontally: false
            ) {
                store.revealBackup(day: day.day)
            }
        }
    }
}

/// Stand-in for a photo thumbnail until the app reads them (phase 3:
/// ImageIO pulls the JPEG embedded in each RAF without decoding the raw).
struct ThumbnailTile: View {
    let seed: String
    let index: Int
    var isVideo = false

    var body: some View {
        let hue = Self.hue(seed, index)
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(
                colors: [
                    Color(hue: hue, saturation: 0.42, brightness: 0.66),
                    Color(hue: (hue + 0.07).truncatingRemainder(dividingBy: 1), saturation: 0.55, brightness: 0.30),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
            .overlay {
                if isVideo {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
    }

    /// FNV-1a, so the same day always gets the same colours (Swift's hashValue
    /// is randomised per launch).
    private static func hue(_ seed: String, _ index: Int) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in "\(seed)#\(index)".utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100000001b3
        }
        return Double(h % 1000) / 1000
    }
}

/// Splits `items` into pages of `size`, the most recent page full: the last
/// page is the one a pager opens on.
func pagesFromEnd<T>(_ items: [T], size: Int) -> [[T]] {
    var pages: [[T]] = []
    var end = items.count
    while end > 0 {
        let start = max(0, end - size)
        pages.insert(Array(items[start..<end]), at: 0)
        end = start
    }
    return pages
}

extension CardItem {
    /// The day a layout opens on: the most recent day still to back up, or
    /// the most recent day.
    var focusDay: DayBucket? {
        days.last { $0.state.needsBackup } ?? days.last
    }

    var contentsLine: String {
        let files = days.reduce(0) { $0 + $1.photos + $1.videos }
        let bytes = days.compactMap(\.bytes).reduce(0, +)
        if files > 0 {
            return "\(Fmt.files(files)) · \(Fmt.bytes(bytes))"
        }
        let used = info.capacity - info.free
        return "\(Fmt.bytes(used)) of \(Fmt.bytes(info.capacity)) used"
    }
}
