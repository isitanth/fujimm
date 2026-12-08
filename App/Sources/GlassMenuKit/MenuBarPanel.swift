import AppKit
import SwiftUI

/// A menu bar item that opens a SwiftUI view in a borderless Liquid Glass
/// panel: built the way the Weather panel looks, not the way `MenuBarExtra`
/// builds its window.
///
/// Why not `MenuBarExtra(...).menuBarExtraStyle(.window)`: that window paints
/// a glass of its own, in a corner radius macOS fixes (about 7 pt on 27.2.1,
/// measured off a capture of the open panel), and no public API changes
/// either: `containerBackground(_:for: .window)` and `presentationCornerRadius`
/// are both ignored there. A panel that draws its own glass inside that window
/// is two surfaces, and one with the window's corners is tighter than the
/// Weather panel's (about 18 pt, measured the same way).
///
/// Here the window is transparent and has no shape of its own. The content's
/// `glassEffect` is the only surface, so the panel is exactly as clear as
/// system glass, with its rim, in the shape `cornerRadius` gives it. That
/// shape is also set as the container shape, so a `ConcentricRectangle`
/// inside the content nests against it, as Apple's concentricity guidance
/// asks, instead of coming out square in a window with no corners.
///
/// The panel behaves like a menu bar extra: the item toggles it, it opens
/// under the item without taking activation from the frontmost app, and it
/// closes on Escape, on a click anywhere else, or when another window takes
/// the keyboard (Settings, an alert).
///
/// `GLASSMENU_OPEN_PANEL=1` opens it as soon as the item is in the menu bar.
/// A `MenuBarExtra` cannot be opened from a script, so its real window could
/// never be checked except by hand; this one can be captured with
/// `screencapture -l`.
@MainActor
public final class MenuBarPanel: NSObject {
    private let cornerRadius: CGFloat
    private let appearance: NSAppearance?
    private let onOpen: () -> Void
    private let hosting: NSHostingController<AnyView>
    private var statusItem: NSStatusItem?
    private var panel: GlassPanelWindow?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var symbol = (name: "circle", description: "")
    private var isOpen = false

    /// Transparent room around the glass for its own shadow. A window
    /// exactly the glass's size cuts that shadow off at its edges, which
    /// shows as a faint square around each rounded corner. Only the gap to
    /// the menu bar above, so the window never reaches over other items.
    static let shadowRoom = NSEdgeInsets(top: 6, left: 24, bottom: 24, right: 24)

    /// - Parameters:
    ///   - cornerRadius: the panel's corners. 18 pt is concentric with a
    ///     12 pt platter 6 pt in from the edge, the kit's default anatomy.
    ///   - appearance: the panel's appearance, whatever the system's; nil
    ///     follows the system.
    ///   - onOpen: runs each time the panel opens (refresh what it shows).
    public init<Content: View>(
        cornerRadius: CGFloat = 18,
        appearance: NSAppearance? = nil,
        onOpen: @escaping () -> Void = {},
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.appearance = appearance
        self.onOpen = onOpen
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let room = Self.shadowRoom
        hosting = NSHostingController(rootView: AnyView(
            content()
                .containerShape(shape)
                .padding(EdgeInsets(top: room.top, leading: room.left, bottom: room.bottom, trailing: room.right))
        ))
        // The window follows the content's size, so a section that folds
        // shrinks the panel instead of leaving glass behind.
        hosting.sizingOptions = .preferredContentSize
        super.init()
        // The status bar is there once the app is running; the first turn of
        // the main actor comes after that.
        Task { @MainActor in self.installStatusItem() }
    }

    /// The menu bar glyph, an SF Symbol drawn as a template image.
    public func setSymbol(_ name: String, accessibilityDescription: String) {
        symbol = (name, accessibilityDescription)
        applySymbol()
    }

    @objc public func toggle() {
        isOpen ? close() : open()
    }

    public func open() {
        guard !isOpen, let button = statusItem?.button, let anchor = button.window else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        isOpen = true
        onOpen()

        // The glass under the item, left edges aligned as a menu bar extra's
        // are, and kept on the item's screen; the window is larger by the
        // shadow's room on each side.
        let room = Self.shadowRoom
        let size = hosting.view.fittingSize
        let glassWidth = size.width - room.left - room.right
        let visible = (anchor.screen ?? NSScreen.main)?.visibleFrame ?? anchor.frame
        let glassX = min(max(anchor.frame.minX, visible.minX + 8), visible.maxX - glassWidth - 8)
        // The glass sits 6 pt under the menu bar, which is the top room.
        let top = anchor.frame.minY - 6 + room.top
        panel.anchorTop = top
        panel.setFrame(
            NSRect(x: glassX - room.left, y: top - size.height, width: size.width, height: size.height),
            display: true
        )

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        button.highlight(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        startWatchingForDismissal()
    }

    public func close() {
        guard isOpen, let panel else { return }
        isOpen = false
        stopWatchingForDismissal()
        statusItem?.button?.highlight(false)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(130))
            // Reopened during the fade: leave it up.
            guard let self, !self.isOpen else { return }
            panel.orderOut(nil)
        }
    }

    // MARK: Setup

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // On the press, as a menu does, not on the release.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        statusItem = item
        applySymbol()

        if ProcessInfo.processInfo.environment["GLASSMENU_OPEN_PANEL"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self.open()
            }
        }
    }

    private func applySymbol() {
        guard let button = statusItem?.button else { return }
        let image = NSImage(systemSymbolName: symbol.name, accessibilityDescription: symbol.description)
        image?.isTemplate = true
        button.image = image
    }

    private func makePanel() -> GlassPanelWindow {
        let panel = GlassPanelWindow(
            contentRect: .zero,
            // Non-activating: the panel takes the keyboard (its ⌘ shortcuts
            // work) without pulling the user out of the app they are in.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.contentViewController = hosting
        // No surface of the window's own: the content's glass is the panel.
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // No window shadow: the window server shapes it from the window's
        // rectangle, not the glass, and outlines that rectangle. The glass
        // casts its own, in the room left around it.
        panel.hasShadow = false
        panel.appearance = appearance
        // In this order: isFloatingPanel resets the level to .floating.
        // Status bar level keeps it above other apps' floating panels and
        // below menus, so its own context menus open over it.
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }

    // MARK: Dismissal

    private func startWatchingForDismissal() {
        // A click in another app.
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
        ) {
            monitors.append(global)
        }
        // A click in one of this app's other windows. The item's own window
        // is left to `toggle`, or the click would close and reopen.
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if event.window !== self.panel, event.window !== self.statusItem?.button?.window {
                        self.close()
                    }
                }
                return event
            }
        ) {
            monitors.append(local)
        }
        // Another window took the keyboard: Settings, an alert, a sheet.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } })
        // Another app came forward without a click (⌘-Tab).
        workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } })
    }

    private func stopWatchingForDismissal() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
    }
}

/// The panel's window: borderless, so it must be told it may take the
/// keyboard, and pinned by its top edge, so it grows and shrinks downward
/// from the menu bar as its content changes height.
private final class GlassPanelWindow: NSPanel {
    var anchorTop: CGFloat?
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(pinned(frameRect), display: flag)
    }

    override func setFrame(_ frameRect: NSRect, display displayFlag: Bool, animate animateFlag: Bool) {
        super.setFrame(pinned(frameRect), display: displayFlag, animate: animateFlag)
    }

    override func setContentSize(_ size: NSSize) {
        let frame = frameRect(forContentRect: NSRect(origin: self.frame.origin, size: size))
        setFrame(frame, display: true)
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    private func pinned(_ rect: NSRect) -> NSRect {
        guard let top = anchorTop else { return rect }
        var rect = rect
        rect.origin.y = top - rect.height
        return rect
    }
}
