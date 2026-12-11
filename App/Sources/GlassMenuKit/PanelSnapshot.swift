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

// MARK: - Glass preview

enum GlassPreviewStageSpace {
    static let name = "GlassMenuKit.glassPreviewStage"
}

/// A wallpaper with something on it (colour fields and a few bright
/// diagonal bars, like the steel frame behind the reference capture), so the
/// blur of `.simulatedGlass` reads as blur. Fixed size, drawn from the top
/// left, so the stage and every glass card sample the same pixels.
public struct SnapshotWallpaper: View {
    public static let size = CGSize(width: 1800, height: 1200)

    public init() {}

    public var body: some View {
        ZStack(alignment: .topLeading) {
            SnapshotBackdrop()
            blob(Color(red: 0.95, green: 0.42, blue: 0.18), 520, at: CGPoint(x: 260, y: 420))
            blob(Color(red: 0.75, green: 0.20, blue: 0.55), 460, at: CGPoint(x: 820, y: 180))
            blob(Color(red: 0.20, green: 0.55, blue: 0.85), 560, at: CGPoint(x: 1380, y: 760))
            blob(Color(red: 0.95, green: 0.62, blue: 0.25), 300, at: CGPoint(x: 1120, y: 1040))
            ForEach(0..<9, id: \.self) { i in
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(red: 0.98, green: 0.45, blue: 0.20).opacity(0.75))
                    .frame(width: 24, height: 1500)
                    .rotationEffect(.degrees(i.isMultiple(of: 2) ? 32 : -28))
                    .position(x: 120 + CGFloat(i) * 210, y: 600)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .clipped()
    }

    private func blob(_ color: Color, _ diameter: CGFloat, at point: CGPoint) -> some View {
        Circle()
            .fill(color.opacity(0.7))
            .frame(width: diameter, height: diameter)
            .blur(radius: 90)
            .position(point)
    }
}

/// Puts panels on `SnapshotWallpaper` and lets `.simulatedGlass` cards blur
/// what is behind them. For snapshots and #Preview only: the real app uses
/// `.glassCard`, which the window server draws.
public struct GlassPreviewStage<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = 36, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .background(alignment: .topLeading) { SnapshotWallpaper() }
            .clipped()
            .coordinateSpace(.named(GlassPreviewStageSpace.name))
    }
}
