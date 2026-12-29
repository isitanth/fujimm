import DiskArbitration
import Foundation

/// Follows the disk layer through DiskArbitration, so the panel learns that a
/// disk appeared, changed or went away when it happens.
///
/// NSWorkspace already reports mounts and unmounts, and BarStore keeps those
/// observers. What only DiskArbitration sees is media that is not mounted: a
/// card the user unmounted and then pulls out of the reader raises no
/// NSWorkspace notification at all. Until phase 2 a 20 s poll caught that;
/// this replaces it.
///
/// No match dictionary: every disk is reported, and the description decides
/// whether it is worth a refresh (`DiskSnapshot.isRelevant`). Matching on
/// "not internal" would miss the built-in SD slot, which reports internal
/// (docs/menubar-app.md, "Status").
///
/// Lifetime. The callbacks are C function pointers: they reach the watcher
/// through the context pointer, which holds a retain taken in `start()`. The
/// session is scheduled on the main queue, so the callbacks run there and
/// `MainActor.assumeIsolated` holds. `stop()` unschedules the session, then
/// unregisters the callbacks, then releases the session, and only on a later
/// turn of the main queue lets the context go, after any callback that was
/// already queued has run (and found the watcher stopped). No callback can
/// reach a freed watcher.
@MainActor
final class DiskWatcher {
    private let debouncer: Debouncer
    private var session: DASession?
    private var context: Unmanaged<DiskWatcher>?
    private var disks = AttachedDisks()
    /// Called at once, not after the coalescing, with the volume UUID of a
    /// disk that went away: a card pulled out and put back within one burst
    /// is still two events.
    var onVolumeGone: (String) -> Void = { _ in }

    /// - Parameters:
    ///   - quiet: how long after the last relevant callback to call `onChange`.
    ///     Registering replays every disk already attached, and one insertion
    ///     raises several callbacks (whole disk, partition, then the mount's
    ///     description change); one refresh covers each burst.
    ///   - onChange: called once per burst, on the main actor.
    init(quiet: Duration = .milliseconds(300), onChange: @escaping @MainActor () -> Void) {
        debouncer = Debouncer(quiet: quiet, action: onChange)
    }

    var isRunning: Bool { session != nil }

    /// Starts watching. The appeared callback is replayed at once for every
    /// disk already attached. Returns false when no session could be made.
    @discardableResult
    func start() -> Bool {
        guard session == nil else { return true }
        guard let session = DASessionCreate(kCFAllocatorDefault) else {
            Log.disks.error("DASessionCreate failed: no DiskArbitration callbacks")
            return false
        }
        let context = Unmanaged.passRetained(self)
        let pointer = context.toOpaque()
        self.session = session
        self.context = context
        DARegisterDiskAppearedCallback(session, nil, Self.appeared, pointer)
        DARegisterDiskDisappearedCallback(session, nil, Self.disappeared, pointer)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, Self.changed, pointer)
        DASessionSetDispatchQueue(session, DispatchQueue.main)
        Log.disks.notice("DiskArbitration session started")
        // The replay is the launch refresh, even when nothing in it is
        // relevant: with no removable disk attached nothing else would poke,
        // the first refresh would be the next insertion's, and as the seed
        // of InsertionTracker it would announce nothing.
        debouncer.poke()
        return true
    }

    func stop() {
        guard let session, let context else { return }
        // Unscheduled first: from here no new callback is queued.
        DASessionSetDispatchQueue(session, nil)
        let pointer = context.toOpaque()
        DAUnregisterCallback(session, unsafeBitCast(Self.appeared, to: UnsafeMutableRawPointer.self), pointer)
        DAUnregisterCallback(session, unsafeBitCast(Self.disappeared, to: UnsafeMutableRawPointer.self), pointer)
        DAUnregisterCallback(session, unsafeBitCast(Self.changed, to: UnsafeMutableRawPointer.self), pointer)
        self.session = nil
        self.context = nil
        debouncer.cancel()
        // A callback queued before the unschedule may still be waiting on the
        // main queue behind this call. It runs first, finds `session` nil and
        // returns; the retain it relies on is let go only after it.
        DispatchQueue.main.async { context.release() }
        Log.disks.notice("DiskArbitration session stopped")
    }

    /// The volume UUID DiskArbitration reported for a BSD name ("disk6s1").
    func volumeUUID(forBSDName name: String) -> String? {
        disks.snapshots[name]?.volumeUUID
    }

    /// Which of the disks that have had that BSD name is attached now.
    func arrival(ofBSDName name: String) -> Int? {
        disks.arrival(of: name)
    }

    /// Every volume UUID attached right now, mounted or not.
    var attachedVolumeUUIDs: Set<String> {
        Set(disks.snapshots.values.compactMap(\.volumeUUID))
    }

    // MARK: Callbacks

    enum Event: String {
        case appeared, disappeared, changed
    }

    private func handle(_ event: Event, _ snapshot: DiskSnapshot) {
        // A callback that was queued before stop().
        guard session != nil else { return }
        disks.update(event, snapshot)
        if event == .disappeared, let uuid = snapshot.volumeUUID {
            onVolumeGone(uuid)
        }
        let relevant = snapshot.isRelevant
        Log.disks.notice("""
            \(event.rawValue, privacy: .public) \(snapshot.bsdName ?? "-", privacy: .public) \
            path=\(snapshot.volumePath ?? "-", privacy: .public) \
            uuid=\(snapshot.volumeUUID ?? "-", privacy: .public) \
            \(snapshot.traits, privacy: .public) \
            → \(relevant ? "refresh" : "ignored", privacy: .public)
            """)
        if relevant { debouncer.poke() }
    }

    // C function pointers: they capture nothing, and find the watcher through
    // the context. Kept as constants so `stop()` unregisters the very same
    // pointers it registered.

    private static let appeared: DADiskAppearedCallback = { disk, context in
        dispatch(.appeared, disk, context)
    }

    private static let disappeared: DADiskDisappearedCallback = { disk, context in
        dispatch(.disappeared, disk, context)
    }

    private static let changed: DADiskDescriptionChangedCallback = { disk, _, context in
        dispatch(.changed, disk, context)
    }

    private nonisolated static func dispatch(_ event: Event, _ disk: DADisk, _ context: UnsafeMutableRawPointer?) {
        // The pointer itself is a plain address; what it points to is touched
        // only on the main actor, inside assumeIsolated.
        guard let context else { return }
        nonisolated(unsafe) let pointer = context
        let snapshot = DiskSnapshot(disk: disk)
        MainActor.assumeIsolated {
            Unmanaged<DiskWatcher>.fromOpaque(pointer).takeUnretainedValue().handle(event, snapshot)
        }
    }
}

/// The disks attached now, by BSD name, as the callbacks report them.
struct AttachedDisks {
    /// What was last said about each. The volume UUIDs come from here.
    private(set) var snapshots: [String: DiskSnapshot] = [:]
    /// How many disks have had each name, the ones that left included.
    private var arrivals: [String: Int] = [:]

    mutating func update(_ event: DiskWatcher.Event, _ snapshot: DiskSnapshot) {
        guard let name = snapshot.bsdName else { return }
        if event == .appeared { arrivals[name, default: 0] += 1 }
        snapshots[name] = event == .disappeared ? nil : snapshot
    }

    /// Nil while no disk has that name.
    func arrival(of name: String) -> Int? {
        snapshots[name] == nil ? nil : arrivals[name]
    }
}

/// The part of a DiskArbitration description the app uses, read once in the
/// callback so nothing CoreFoundation crosses into the main actor's code.
struct DiskSnapshot: Hashable, Sendable {
    /// Nil for a volume with no block device (autofs, a network share): never
    /// a card, and never on the panel.
    var bsdName: String?
    var volumePath: String?
    var volumeUUID: String?
    var volumeName: String?
    var removable: Bool?
    var ejectable: Bool?
    var `internal`: Bool?
    var deviceProtocol: String?

    /// Worth a refresh: anything the panel could list. The same test as
    /// DiskutilService (removable media, or external), plus ejectable, and
    /// when the description says nothing, assume it matters. A disk image is
    /// relevant here and filtered out later by DiskutilService, which keeps
    /// it off the panel.
    var isRelevant: Bool {
        guard bsdName != nil else { return false }
        if removable == true || ejectable == true { return true }
        return `internal` != true
    }

    /// One short word list for the log: "removable ejectable internal SD".
    var traits: String {
        var words: [String] = []
        if removable == true { words.append("removable") }
        if ejectable == true { words.append("ejectable") }
        if let `internal` { words.append(`internal` ? "internal" : "external") }
        if let deviceProtocol { words.append(deviceProtocol) }
        return words.isEmpty ? "no-device-keys" : words.joined(separator: " ")
    }

    init(bsdName: String?, description: [String: Any]?) {
        self.bsdName = bsdName
        guard let d = description else { return }
        volumePath = (d[kDADiskDescriptionVolumePathKey as String] as? URL)?.path
        volumeName = d[kDADiskDescriptionVolumeNameKey as String] as? String
        removable = d[kDADiskDescriptionMediaRemovableKey as String] as? Bool
        ejectable = d[kDADiskDescriptionMediaEjectableKey as String] as? Bool
        `internal` = d[kDADiskDescriptionDeviceInternalKey as String] as? Bool
        deviceProtocol = d[kDADiskDescriptionDeviceProtocolKey as String] as? String
        if let raw = d[kDADiskDescriptionVolumeUUIDKey as String] {
            let value = raw as CFTypeRef
            if CFGetTypeID(value) == CFUUIDGetTypeID() {
                volumeUUID = CFUUIDCreateString(kCFAllocatorDefault, (value as! CFUUID)) as String?
            } else if let string = raw as? String {
                volumeUUID = string
            }
        }
    }

    nonisolated init(disk: DADisk) {
        let name = DADiskGetBSDName(disk).map { String(cString: $0) }
        self.init(bsdName: name, description: DADiskCopyDescription(disk) as? [String: Any])
    }
}

/// Runs `action` once, `quiet` after the last `poke()`: a burst of pokes is
/// one call.
@MainActor
final class Debouncer {
    private let quiet: Duration
    private let action: @MainActor () -> Void
    private var pending: Task<Void, Never>?

    init(quiet: Duration, action: @escaping @MainActor () -> Void) {
        self.quiet = quiet
        self.action = action
    }

    func poke() {
        pending?.cancel()
        let quiet = self.quiet
        pending = Task { [weak self] in
            try? await Task.sleep(for: quiet)
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            self.action()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}
