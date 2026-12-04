import AppKit
import SwiftUI

/// Renders a panel to PNG without opening a window, so a layout can be checked
/// (by a person, a test, or an agent) without clicking the menu bar.
///
/// `ImageRenderer` does not draw materials, glass or vibrancy: render with
/// `GlassPanel(background: .flat(...))` on a `SnapshotBackdrop`.
@MainActor
public enum PanelSnapshot {
    public enum Failure: Error {
        case renderFailed
        case encodeFailed
    }

    public static func write<V: View>(
        _ view: V,
        to url: URL,
        scale: CGFloat = 2,
        colorScheme: ColorScheme = .dark
    ) throws {
        let renderer = ImageRenderer(content: view
            .environment(\.colorScheme, colorScheme)
            .environment(\.isPanelSnapshot, true))
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw Failure.renderFailed }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw Failure.encodeFailed
        }
        try data.write(to: url)
    }
}

private struct PanelSnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// True while `PanelSnapshot` renders. `ImageRenderer` does not draw
    /// scroll views, so paging components render their current page flat.
    var isPanelSnapshot: Bool {
        get { self[PanelSnapshotKey.self] }
        set { self[PanelSnapshotKey.self] = newValue }
    }
}

/// A dusk-blue wallpaper stand-in, close to the backdrop of the reference
/// capture, for snapshots and previews.
public struct SnapshotBackdrop: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.10, green: 0.06, blue: 0.22),
                Color(red: 0.16, green: 0.10, blue: 0.36),
                Color(red: 0.36, green: 0.44, blue: 0.78),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
