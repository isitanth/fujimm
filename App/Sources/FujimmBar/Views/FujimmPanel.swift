import GlassMenuKit
import SwiftUI

/// The menu bar panel: shows whichever candidate layout is selected
/// (Settings, `--layout`, or ⌘L in the panel).
struct FujimmPanel: View {
    let store: BarStore
    var background: GlassPanelBackground = .glassCard

    var body: some View {
        Group {
            switch store.layout {
            case .weather: WeatherLayout(store: store, background: background)
            case .calendar: CalendarLayout(store: store, background: background)
            case .filmstrip: FilmstripLayout(store: store, background: background)
            case .essential: EssentialLayout(store: store, background: background)
            case .volumes: VolumesLayout(store: store, background: background)
            }
        }
        .onAppear { store.panelDidAppear() }
    }
}

#Preview("A · Weather") {
    FujimmPanel(store: .preview(.partial, layout: .weather)).padding(24).background(SnapshotBackdrop())
}

#Preview("B · Calendar") {
    FujimmPanel(store: .preview(.partial, layout: .calendar)).padding(24).background(SnapshotBackdrop())
}

#Preview("C · Filmstrip") {
    FujimmPanel(store: .preview(.partial, layout: .filmstrip)).padding(24).background(SnapshotBackdrop())
}

#Preview("D · Essential") {
    FujimmPanel(store: .preview(.partial, layout: .essential)).padding(24).background(SnapshotBackdrop())
}

#Preview("E · Volumes") {
    FujimmPanel(store: .preview(.partial, layout: .volumes)).padding(24).background(SnapshotBackdrop())
}
