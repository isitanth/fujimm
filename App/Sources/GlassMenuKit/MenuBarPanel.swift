import AppKit
import Observation
import SwiftUI

/// A menu bar item that opens a SwiftUI view under it, in a window with no
/// look of its own: what shows is the content's glass and nothing else.
///
/// Why not `MenuBarExtra(...).menuBarExtraStyle(.window)`: that window paints
/// a glass of its own, in a corner radius macOS fixes (about 7 pt on 27.2.1,
/// measured off a capture of the open panel), and no public API changes
/// either: `containerBackground(_:for: .window)` and `presentationCornerRadius`
/// are both ignored there. Surfaces drawn inside it would be glass on glass,
/// and there could never be two of them side by side.
///
/// The menu bar runs the show. A press on the item begins an expanded
/// interface session (`NSStatusItemExpandedInterfaceDelegate`, macOS 27): the
/// menu bar lights the item, tells the delegate, and ends the session when
/// another item is pressed, as it does for a menu. What it leaves to the app
/// is everything outside the menu bar: a press in another window, another app
/// coming forward, Escape. Those close the panel here, and closing ends the
/// session, or the item would stay lit.
///
/// `open()` shows the panel without a press (from a notification), and so
/// without a session: only the menu bar can begin one. The item is then not
/// lit; everything else is the same.
///
/// `GLASSMENU_OPEN_PANEL=1` opens it as soon as the item is in the menu bar,
/// so the real window can be captured with `screencapture -l` and no hand on
/// the mouse.
@MainActor
public final class MenuBarPanel: NSObject {
    private let title: String
    private let content: AnyView
    private let onOpen: () -> Void
    private var statusItem: NSStatusItem?
    private var panel: PanelWindow?
    private var hosting: NSHostingController<AnyView>?
    /// The menu bar's session behind the open panel; nil when it was opened
    /// without a press.
    private var session: NSStatusItemExpandedInterfaceSession?
    /// Counts the times the panel was shown, so that work left for later (the
    /// end of a fade) can tell whether it still concerns what is on screen.
    private var presentation = 0
    /// Since when a press can close the panel: the one that opened it may
    /// still be on its way here. On the system's uptime clock, as events are.
    private var openedAt: TimeInterval = 0
    /// When a press on the item closed the panel. The menu bar may take that
    /// same press for a new session.
    private var closingPress: TimeInterval?
    private var shrinking: Task<Void, Never>?
    private var monitors: [Any] = []
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private var glyph = Glyph.symbol("circle")
    private var glyphDescription = ""
    /// The label and tooltip set on the button for an image glyph; nil
    /// while a symbol describes itself.
    private var buttonLabel: String?
    private let presence = PanelPresence()
    /// Whether the panel is open: true from the moment it is shown until it
    /// starts to fade out. What it shows is in front of the user right now.
    /// The content reads the same thing as `EnvironmentValues.isPanelOpen`.
    public private(set) var isOpen: Bool {
        get { presence.isOpen }
        set { presence.isOpen = newValue }
    }
    private var screensAsleep = false
    private var sessionActive = true
    private var itemWindowVisible = true
    private var visibilityObservers: [NSObjectProtocol] = []

    /// Whether the item can be seen at all: false while the displays sleep,
    /// while the user's session is switched out, or while the item's window
    /// is occluded (the menu bar hidden, in a full-screen space for
    /// instance). An animated glyph should stop and show its still while it
    /// is false: nobody sees the frames, and each one wakes the main thread.
    public private(set) var isItemVisible = true
    /// Called on the main actor each time `isItemVisible` changes.
    public var onItemVisibilityChange: ((Bool) -> Void)?

    /// Keeps the panel open whatever else is pressed or comes forward, for
    /// adjusting what it shows from another window. A press on the item and
    /// Escape still close it.
    public var staysOpen = false
    /// How long the window waits before it follows its content to a smaller
    /// size. Longer than any movement in there, or it cuts what is still on
    /// its way.
    public var settlingTime = PanelPlacement.settlingTime
    /// Where the open panel is on screen, the transparent room around its
    /// glass included.
    public var windowFrame: NSRect? { isOpen ? panel?.frame : nil }

    /// - Parameters:
    ///   - title: what VoiceOver calls the panel. Not shown.
    ///   - onOpen: runs each time the panel opens (refresh what it shows).
    ///   - content: draws its own surfaces (`GlassPanel`, `ZoneBoard`) at the
    ///     size it wants; the window follows.
    public init<Content: View>(
        title: String,
        onOpen: @escaping () -> Void = {},
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.onOpen = onOpen
        self.content = AnyView(content())
        super.init()
        // The status bar is there once the app is running; the first turn of
        // the main actor comes after that.
        Task { @MainActor in self.installStatusItem() }
    }

    /// The menu bar glyph, an SF Symbol drawn as a template image.
    public func setSymbol(_ name: String, accessibilityDescription: String) {
        glyph = .symbol(name)
        glyphDescription = accessibilityDescription
        applyGlyph()
    }

    /// The menu bar glyph, an image of 18 x 18 pt or less. Pass a template
    /// image (`isTemplate`, black on transparent): the system then draws it
    /// in the bar's own ink, light or dark, highlighted or not. The image is
    /// not modified, so one image can serve as a frame many times.
    ///
    /// The description goes on the button, not the image, as its
    /// accessibility label and its tooltip, and only when it changes: a
    /// frame-by-frame caller (`StatusItemPlayer`) repeats the same
    /// description, and VoiceOver hears one label per state, not per frame.
    public func setImage(_ image: NSImage, accessibilityDescription: String) {
        glyph = .image(image)
        glyphDescription = accessibilityDescription
        applyGlyph()
    }

    // MARK: Opening and closing

    public func toggle() {
        isOpen ? close() : open()
    }

    public func open() {
        guard !isOpen, let anchor = statusItem?.button?.window else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Measured while it still counts as closed: what changed since the
        // last time is how the panel opens, not something to animate.
        panel.setFrame(frame(under: anchor), display: false)
        isOpen = true
        presentation += 1
        openedAt = ProcessInfo.processInfo.systemUptime
        onOpen()

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        watchForDismissal(of: panel)
        // The first layout and drawing take long enough to eat a short fade
        // whole. They are done here, while nothing shows, and the fade starts
        // on the next turn.
        panel.displayIfNeeded()
        let shown = presentation
        Task { @MainActor in
            guard self.isOpen, self.presentation == shown else { return }
            Self.fade(panel, to: 1)
        }
    }

    public func close() {
        let session = self.session
        self.session = nil
        dismiss()
        // After the panel: the end it reports back then finds nothing to do.
        session?.cancel()
    }

    /// Takes the panel away and leaves the session alone.
    private func dismiss() {
        guard isOpen, let panel else { return }
        isOpen = false
        shrinking?.cancel()
        shrinking = nil
        stopWatchingForDismissal()
        Self.fade(panel, to: 0)
        let shown = presentation
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.fadeDuration + 0.01))
            // Reopened during the fade: leave it up.
            guard self.presentation == shown else { return }
            panel.orderOut(nil)
        }
    }

    private static let fadeDuration: TimeInterval = 0.12

    /// The window's opacity, not the content's: glass inside a layer that is
    /// itself fading has nothing behind it to refract.
    private static func fade(_ panel: NSPanel, to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            panel.animator().alphaValue = alpha
        }
    }

    // MARK: Size and place

    private func frame(under anchor: NSWindow) -> NSRect {
        // Offered nothing, PanelHanging answers with what the content needs.
        let size = hosting?.sizeThatFits(in: .zero) ?? .zero
        let room = PanelRoom.standard
        return PanelPlacement.window(
            glass: CGSize(width: size.width - 2 * room.sides, height: size.height - room.top - room.bottom),
            under: anchor.frame,
            on: (anchor.screen ?? NSScreen.main)?.visibleFrame ?? anchor.frame,
            room: room
        )
    }

    /// The content took another size, its window shadow's room included.
    private func contentDidResize(to size: CGSize) {
        guard isOpen, let panel else { return }
        let height = PanelPlacement.height(from: panel.frame.height, to: size.height)
        shrinking?.cancel()
        shrinking = nil
        setHeight(height.now)
        guard let later = height.later else { return }
        shrinking = Task { @MainActor [weak self] in
            guard let settlingTime = self?.settlingTime else { return }
            try? await Task.sleep(for: settlingTime)
            guard !Task.isCancelled else { return }
            self?.setHeight(later)
        }
    }

    /// The top edge stays where it is: the panel hangs from the menu bar.
    private func setHeight(_ height: CGFloat) {
        guard let panel, panel.frame.height != height else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
    }

    // MARK: Setup

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // A press begins a session. The action is for what does not: a right
        // click, and VoiceOver's or Full Keyboard Access's press.
        item.expandedInterfaceDelegate = self
        item.button?.target = self
        item.button?.action = #selector(itemAction)
        item.button?.sendAction(on: .rightMouseDown)
        statusItem = item
        applyGlyph()
        watchVisibility()

        if ProcessInfo.processInfo.environment["GLASSMENU_OPEN_PANEL"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self.open()
            }
        }
    }

    @objc private func itemAction() {
        guard !isPressThatClosed() else { return }
        toggle()
    }

    /// Whether the press being handled is the one that has just closed the
    /// panel: it asked for that, not for the panel to open again.
    private func isPressThatClosed() -> Bool {
        guard let closingPress else { return false }
        self.closingPress = nil
        return ProcessInfo.processInfo.systemUptime - closingPress < 0.3
    }

    private func applyGlyph() {
        guard let button = statusItem?.button else { return }
        switch glyph {
        case .symbol(let name):
            let image = NSImage(systemSymbolName: name, accessibilityDescription: glyphDescription)
            image?.isTemplate = true
            button.image = image
            // A symbol carries its own description; a label left by an
            // image would hide it.
            if buttonLabel != nil {
                button.setAccessibilityLabel(nil)
                button.toolTip = nil
                buttonLabel = nil
            }
        case .image(let image):
            if button.image !== image { button.image = image }
            if buttonLabel != glyphDescription {
                button.setAccessibilityLabel(glyphDescription)
                button.toolTip = glyphDescription
                buttonLabel = glyphDescription
            }
        }
    }

    // MARK: Visibility

    private enum VisibilitySignal: Sendable {
        case screensSlept, screensWoke, sessionResigned, sessionBecameActive
    }

    private func watchVisibility() {
        let workspace = NSWorkspace.shared.notificationCenter
        let signals: [(NSNotification.Name, VisibilitySignal)] = [
            (NSWorkspace.screensDidSleepNotification, .screensSlept),
            (NSWorkspace.screensDidWakeNotification, .screensWoke),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionResigned),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive),
        ]
        for (name, signal) in signals {
            visibilityObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.receive(signal) }
            })
        }
        // Any window, then filtered: the system may give the item a new
        // window when the menu bar is rebuilt. The item's window counts as
        // visible until it says otherwise, so a window server that never
        // reports occlusion for it leaves the glyph animating rather than
        // frozen.
        visibilityObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] note in
            let sender = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let window = self.statusItem?.button?.window,
                      sender == ObjectIdentifier(window) else { return }
                self.itemWindowVisible = window.occlusionState.contains(.visible)
                self.updateVisibility()
            }
        })
    }

    private func receive(_ signal: VisibilitySignal) {
        switch signal {
        case .screensSlept: screensAsleep = true
        case .screensWoke: screensAsleep = false
        case .sessionResigned: sessionActive = false
        case .sessionBecameActive: sessionActive = true
        }
        updateVisibility()
    }

    private func updateVisibility() {
        let visible = !screensAsleep && sessionActive && itemWindowVisible
        guard visible != isItemVisible else { return }
        isItemVisible = visible
        onItemVisibilityChange?(visible)
    }

    private func makePanel() -> PanelWindow {
        let hosting = NSHostingController(rootView: AnyView(
            PanelRoot(presence: presence, content: content) { [weak self] size in
                // Not from inside SwiftUI's own update.
                Task { @MainActor in self?.contentDidResize(to: size) }
            }
        ))
        // This class sizes the window.
        hosting.sizingOptions = []
        self.hosting = hosting

        let panel = PanelWindow(
            contentRect: .zero,
            // Non-activating: the panel takes the keyboard (its ⌘ shortcuts
            // work) without pulling the user out of the app they are in.
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.contentViewController = hosting
        panel.title = title
        // No surface of the window's own: the content's glass is the panel.
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // Said, though it is the default: a window that has never been told
        // lets a press on its transparent pixels through to what is behind,
        // and there may be nothing but glass between two buttons.
        panel.ignoresMouseEvents = false
        // No window shadow: the window server shapes it from the window's
        // rectangle, not the glass, and outlines that rectangle. The glass
        // casts its own, in the room left around it.
        panel.hasShadow = false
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

    /// What closes the panel besides the menu bar ending its session.
    private func watchForDismissal(of panel: PanelWindow) {
        let presses: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // A press outside this app, the menu bar included: on macOS 27 it
        // draws the item, and a second press on it reaches the app this way
        // only.
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: presses,
            handler: { [weak self] event in
                let time = event.timestamp
                MainActor.assumeIsolated { self?.pressed(at: NSEvent.mouseLocation, time: time) }
            }
        ) {
            monitors.append(global)
        }
        // A press in this app. The item's own window is left to its action.
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: presses,
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if event.window === self.panel {
                        // On the transparent room around the glass: outside,
                        // for whoever pressed there.
                        if !PanelPlacement.isOnGlass(event.locationInWindow, of: panel.frame.size) { self.leave() }
                    } else if event.window !== self.statusItem?.button?.window {
                        self.leave()
                    }
                }
                return event
            }
        ) {
            monitors.append(local)
        }
        // Another window took the keyboard: Settings, an alert, Spotlight.
        observe(NSWindow.didResignKeyNotification, of: panel) { menuBar, _ in menuBar.resignedKey() }
        // The place under the item is not where it was.
        observe(NSApplication.didChangeScreenParametersNotification) { menuBar, _ in menuBar.close() }
        // Another app came forward without a press (⌘-Tab). Not this one: a
        // click on a notification activates it, and may be what opened the
        // panel.
        observe(NSWorkspace.didActivateApplicationNotification, from: NSWorkspace.shared.notificationCenter) { menuBar, app in
            if app != ProcessInfo.processInfo.processIdentifier { menuBar.leave() }
        }
    }

    /// - Parameter action: gets the process a workspace notification is about,
    ///   nil for the others.
    private func observe(
        _ name: Notification.Name, of object: Any? = nil, from center: NotificationCenter = .default,
        _ action: @escaping @MainActor @Sendable (MenuBarPanel, pid_t?) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let process = app?.processIdentifier
            MainActor.assumeIsolated {
                if let self { action(self, process) }
            }
        }
        observers.append((center, token))
    }

    private func stopWatchingForDismissal() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers.removeAll()
    }

    private func target(of point: CGPoint) -> PanelPlacement.PressTarget {
        PanelPlacement.target(
            of: point,
            window: panel?.frame ?? .zero,
            item: statusItem?.button?.window?.frame ?? .zero,
            screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) }
        )
    }

    /// The user turned to something else.
    private func leave() {
        if !staysOpen { close() }
    }

    private func resignedKey() {
        // Because of a press in the menu bar, which `pressed` handles.
        if NSEvent.pressedMouseButtons != 0, target(of: NSEvent.mouseLocation) != .elsewhere { return }
        leave()
    }

    /// A press outside this app, at `point` on screen.
    private func pressed(at point: CGPoint, time: TimeInterval) {
        guard time > openedAt else { return }
        switch target(of: point) {
        case .panel:
            break
        case .item:
            closingPress = time
            close()
        case .menuBar:
            // The menu bar's to handle: another item, or this one on another
            // screen's bar. It ends the session itself, and a session ended
            // here while it does would have it begin a new one for the same
            // press. What it leaves open closes a moment later.
            let shown = presentation
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard self.presentation == shown else { return }
                self.leave()
            }
        case .elsewhere:
            leave()
        }
    }
}

// MARK: - The menu bar's session

extension MenuBarPanel: @MainActor NSStatusItemExpandedInterfaceDelegate {
    public func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // Closed by this same press, or open without a session: either way
        // the press asks for the panel to be closed, as on a menu.
        if isPressThatClosed() || isOpen {
            session.cancel()
            close()
            return
        }
        self.session = session
        open()
        if !isOpen { close() }
    }

    public func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        session = nil
        dismiss()
    }
}

// MARK: - What the content is told

@MainActor
@Observable
final class PanelPresence {
    var isOpen = false
}

/// Hangs the panel's content from the top of its window.
///
/// The two are not always the same height. The window is taller while the
/// content is on its way to a smaller size (`PanelPlacement.height`). The
/// content is taller for the instant between its growing and the window's, and
/// a hosting view centres what is larger than itself: the whole panel would
/// jump, and glide back. So this takes the window's size, never more, and the
/// content runs past the bottom for that instant.
struct PanelHanging: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        // Offered nothing, it is being measured (`MenuBarPanel.frame(under:)`).
        return proposal == .zero ? ideal : proposal.replacingUnspecifiedDimensions(by: ideal)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.midX, y: bounds.minY), anchor: .top, proposal: .unspecified
        )
    }
}

/// All that the panel's window holds: the content, the room around its glass,
/// and what hangs the two from the top.
struct PanelRoot: View {
    let presence: PanelPresence
    let content: AnyView
    /// The content took another size, the room around it included.
    let onResize: (CGSize) -> Void

    var body: some View {
        let room = PanelRoom.standard
        PanelHanging {
            content
                .environment(\.isPanelOpen, presence.isOpen)
                // Only what changes in front of the user moves.
                .transaction { transaction in
                    guard !presence.isOpen else { return }
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .padding(EdgeInsets(top: room.top, leading: room.sides, bottom: room.bottom, trailing: room.sides))
                .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
        }
    }
}

private struct PanelOpenKey: EnvironmentKey {
    static let defaultValue = true
}

public extension EnvironmentValues {
    /// Whether the panel this view is in is open. Always true outside a
    /// `MenuBarPanel`, which keeps its content alive while it is closed.
    internal(set) var isPanelOpen: Bool {
        get { self[PanelOpenKey.self] }
        set { self[PanelOpenKey.self] = newValue }
    }
}

/// What the menu bar item shows.
private enum Glyph {
    case symbol(String)
    case image(NSImage)
}

/// The panel's window: borderless, so it must be told it may take the
/// keyboard.
private final class PanelWindow: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
