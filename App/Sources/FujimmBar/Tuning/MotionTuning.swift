import AppKit
import GlassMenuKit
import Observation
import SwiftUI

/// `swift run FujimmBar --tune`: the real panel on demo data, held open while
/// two volumes go back and forth, and beside it a small window with the
/// numbers that make the movement. What a slider changes shows on the next
/// trip, a second later.
///
/// It exists because nothing else can show this. How two surfaces flow
/// together is drawn by the window server, so neither a snapshot nor the
/// simulated glass has it, and a spring is judged by watching it. Nothing is
/// saved: the values that win are written in `PanelMotion`, by hand.
@MainActor
@Observable
final class MotionTuning {
    /// Reads as a demo of its own: `BarStore.makeDefault` never gives it real
    /// volumes, since it unmounts them by itself.
    nonisolated static var isRequested: Bool { CommandLine.arguments.contains("--tune") }

    /// The demo volumes that travel, in turn: a disk, whose tile is one row in
    /// both zones, and a card, which unfolds when it arrives.
    private static let travellers = ["Samsung T7", "NO NAME"]

    var motion = GlassMenuTheme.fujimm.motion
    var isMoving = true
    /// Four times slower, to look at the glass rather than at the movement.
    var isSlow = false

    @ObservationIgnored private var window: NSPanel?
    @ObservationIgnored private var closing: (any NSObjectProtocol)?
    @ObservationIgnored private var trips = 0

    /// What the panel is drawn with.
    var theme: GlassMenuTheme {
        var theme = GlassMenuTheme.fujimm
        theme.motion = motion
        if isSlow { theme.motion.travelDuration *= 4 }
        return theme
    }

    /// The values as `PanelMotion` writes them, slow motion or not.
    var summary: String {
        String(
            format: "travelDuration = %.2f, travelBounce = %.2f, fusion = %.0f",
            motion.travelDuration, motion.travelBounce, motion.fusion
        )
    }

    func reset() {
        motion = GlassMenuTheme.fujimm.motion
    }

    func start(_ store: BarStore, in menuBar: MenuBarPanel) {
        precondition(!store.isLive, "tuning moves volumes by itself: demo data only")
        menuBar.staysOpen = true
        // The slowest trip the sliders allow, in slow motion.
        menuBar.settlingTime = .seconds(8)
        Task {
            // The menu bar takes a moment to give the item its place.
            while !menuBar.isOpen {
                try? await Task.sleep(for: .milliseconds(500))
                menuBar.open()
            }
            showWindow(beside: menuBar.windowFrame)
            while true {
                try? await Task.sleep(for: .seconds(0.9 + 2 * theme.motion.travelDuration))
                if isMoving, menuBar.isOpen { moveNext(in: store) }
            }
        }
    }

    /// Sends the next volume to the zone it is not in.
    func moveNext(in store: BarStore) {
        let name = Self.travellers[trips % Self.travellers.count]
        guard let device = store.panelDevices.first(where: { $0.name == name }), !store.isBusy(device, for: .unmount) else { return }
        trips += 1
        if device.isMounted { store.unmount(device) } else { store.mount(device) }
    }

    // MARK: Window

    private func showWindow(beside panel: NSRect?) {
        let hosting = NSHostingController(rootView: MotionTuningView(tuning: self))
        // Non-activating, like the panel: a slider moves without either of
        // them losing its place.
        let window = NSPanel(
            contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        window.title = "Panel motion"
        window.contentViewController = hosting
        window.setContentSize(hosting.sizeThatFits(in: CGSize(width: 380, height: 1000)))
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        if let panel {
            // On the panel's left, its top on the same line.
            window.setFrameOrigin(NSPoint(x: panel.minX - window.frame.width, y: panel.maxY - window.frame.height))
        }
        window.orderFrontRegardless()
        self.window = window
        closing = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }
}

/// The panel, drawn with the values of the moment.
struct TunedPanel: View {
    let store: BarStore
    let tuning: MotionTuning

    var body: some View {
        FujimmPanel(store: store, theme: tuning.theme)
    }
}

private struct MotionTuningView: View {
    @Bindable var tuning: MotionTuning

    var body: some View {
        Form {
            Section("From one zone to the other") {
                ValueSlider(title: "Duration", value: $tuning.motion.travelDuration, range: 0.2...1.2, format: "%.2f s")
                ValueSlider(title: "Bounce", value: $tuning.motion.travelBounce, range: 0...0.6, format: "%.2f")
                ValueSlider(title: "Glass fusion", value: $tuning.motion.fusion, range: 0...44, format: "%.0f pt")
            }
            Section("Playback") {
                Toggle("Keep moving", isOn: $tuning.isMoving)
                Toggle("Slow motion", isOn: $tuning.isSlow)
            }
            Section("To keep") {
                Text(tuning.summary)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(tuning.summary, forType: .string)
                    }
                    Button("Reset") { tuning.reset() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize()
    }
}

private struct ValueSlider<Value: BinaryFloatingPoint & CVarArg>: View where Value.Stride: BinaryFloatingPoint {
    let title: String
    @Binding var value: Value
    let range: ClosedRange<Value>
    let format: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Slider(value: $value, in: range) { Text(title) }
                    .labelsHidden()
                Text(String(format: format, value))
                    .monospacedDigit()
                    .frame(width: 48, alignment: .trailing)
            }
        }
    }
}
