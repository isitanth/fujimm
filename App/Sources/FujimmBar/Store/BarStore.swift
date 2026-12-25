import AppKit
import Foundation
import Observation

/// The panel's single source of state.
///
/// Refreshes on every mount, unmount and rename NSWorkspace reports, on every
/// disk DiskArbitration reports appearing, changing or going away (live mode:
/// that is what sees media that is not mounted), when the panel opens, and
/// after each of its actions. Each card gets a dry-run report, which is how
/// the panel knows whether it is backed up, partly, or not at all.
@Observable
@MainActor
final class BarStore {
    private(set) var cards: [CardItem] = []
    private(set) var otherDevices: [RemovableDevice] = []
    var selectedID: String?
    private(set) var lastError: String?
    private(set) var lastImport: RunSummary?
    /// How the last import on each card ended, as the menu bar glyph keeps
    /// it (GlyphOutcomes).
    private(set) var glyphOutcomes = GlyphOutcomes()
    /// Which volumes fujimm listed as cards when they were last mounted:
    /// what "Other volumes" and the glyph call a card waiting to be mounted.
    private(set) var knownVolumes = KnownVolumes()
    /// The first successful refresh is done: until then the cards are not
    /// known, and the glyph does not take the first list for an insertion.
    private(set) var hasRefreshed = false

    var destination: URL
    var verify: Bool
    var ejectAfterImport: Bool
    /// The volume the backup folder lives on, and its free space.
    private(set) var destinationInfo: DestinationInfo?

    let isLive: Bool
    let engineDescription: String

    @ObservationIgnored private let engine: any FujimmEngine
    @ObservationIgnored private let disks: any DiskControlling
    @ObservationIgnored private let isPreview: Bool
    @ObservationIgnored private var importTask: Task<Void, Never>?
    /// Live mode only: demo data has no disks to watch.
    @ObservationIgnored private var diskWatcher: DiskWatcher?
    /// Where notices go. A NullNotifier unless the app set a real one: there
    /// is none without an app bundle (Notifiers.makeForCurrentProcess).
    @ObservationIgnored var notifier: any Notifying = NullNotifier()
    @ObservationIgnored private var insertions = InsertionTracker()
    /// Set by Stop, so the end of that run is not reported as a failure.
    @ObservationIgnored private var stopRequested = false
    /// Opens the panel; set by the app. For a notification's "Back up" that
    /// cannot start: the panel shows why.
    @ObservationIgnored var showPanel: () -> Void = {}
    /// Whether the panel is open right now; set by the app. An import that
    /// ends while it is open has been seen as it ended (GlyphOutcomes).
    @ObservationIgnored var isPanelOpen: () -> Bool = { false }
    /// A notification's "Back up" that arrived before the first refresh had
    /// listed any card: the click that launched the app.
    @ObservationIgnored private var pendingBackUp: String?
    /// Held while an import runs, so App Nap does not throttle the run or
    /// the glyph's clock (research/motion.md, MR16).
    @ObservationIgnored private var importActivity: NSObjectProtocol?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshQueued = false

    init(
        engine: any FujimmEngine,
        disks: any DiskControlling,
        isLive: Bool,
        engineDescription: String,
        isPreview: Bool = false
    ) {
        self.engine = engine
        self.disks = disks
        self.isLive = isLive
        self.engineDescription = engineDescription
        self.isPreview = isPreview

        let defaults = UserDefaults.standard
        let fallback = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Fujifilm")
        destination = defaults.string(forKey: Keys.destination).map { URL(fileURLWithPath: $0) } ?? fallback
        verify = defaults.bool(forKey: Keys.verify)
        ejectAfterImport = defaults.bool(forKey: Keys.ejectAfterImport)
        destinationInfo = DestinationInfo(for: destination)
    }

    /// Live (the fujimm binary and diskutil) with `--live` or
    /// FUJIMM_BAR_LIVE=1, demo data otherwise.
    static func makeDefault() -> BarStore {
        // A bundled app is always live. Nobody double-clicking FujimmBar.app
        // passes --live, and the bundle ships its own fujimm in Contents/MacOS
        // for exactly this purpose — without the check, the installed app would
        // open on demo data and show cards that are not in the reader.
        //
        // `swift run FujimmBar` keeps demo data unless asked, which is what the
        // mockup workflow and the snapshot renderer rely on.
        let isAppBundle = Bundle.main.bundleURL.pathExtension == "app"
        let wantsLive = isAppBundle
            || CommandLine.arguments.contains("--live")
            || ProcessInfo.processInfo.environment["FUJIMM_BAR_LIVE"] == "1"
        if wantsLive, let binary = CLIEngine.locate() {
            return BarStore(
                engine: CLIEngine(executable: binary),
                disks: DiskutilService(),
                isLive: true,
                engineDescription: "fujimm at \(binary.path)"
            )
        }
        let world = MockWorld()
        return BarStore(
            engine: world,
            disks: world,
            isLive: false,
            engineDescription: wantsLive
                ? (isAppBundle
                    ? "Demo data: no fujimm in the bundle — rebuild with scripts/bundle-app.sh"
                    : "Demo data: fujimm not found (set FUJIMM_PATH)")
                : "Demo data (launch with --live to use fujimm)"
        )
    }

    // MARK: Derived

    var selectedCard: CardItem? {
        cards.first { $0.id == selectedID } ?? cards.first
    }

    var isImporting: Bool {
        importTask != nil || cards.contains { $0.state.isImporting }
    }

    /// What the menu bar glyph stands for: the most urgent card, a card
    /// waiting to be mounted counting as one, with the kept import outcomes.
    var glyphSummary: GlyphSummary {
        GlyphSummary(cards: cards, devices: otherDevices, outcomes: glyphOutcomes, volumes: knownVolumes)
    }

    /// What a volume in "Other volumes" is: the panel says "Card not
    /// mounted" for exactly the ones the glyph counts as cards.
    func role(of device: RemovableDevice) -> VolumeRole {
        knownVolumes.role(of: device)
    }

    // MARK: Lifecycle

    func start() {
        guard !isPreview else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let path = (note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path ?? "-"
                Log.refresh.notice("NSWorkspace \(note.name.rawValue, privacy: .public) \(path, privacy: .public)")
                guard let self else { return }
                Task { @MainActor in await self.refresh(.workspace) }
            })
        }
        // Registering replays every disk already attached, so in live mode
        // the watcher's first burst is the launch refresh. Without a session
        // (DASessionCreate failed, which it should not), refresh once anyway:
        // NSWorkspace still reports mounts, only unmounted media goes unseen.
        if isLive {
            let watcher = DiskWatcher { [weak self] in
                guard let self else { return }
                Task { await self.refresh(.diskWatcher) }
            }
            watcher.onVolumeGone = { [weak self] uuid in self?.volumeGone(uuid) }
            diskWatcher = watcher
            if watcher.start() { return }
        }
        Task { await refresh(.launch) }
    }

    /// DiskArbitration reports a volume gone, at once and before the
    /// refresh that drops it from the list.
    func volumeGone(_ uuid: String) {
        insertions.forget(uuid)
        glyphOutcomes.cardLeft(uuid)
    }

    func panelDidAppear() {
        guard !isPreview else { return }
        // The user has seen an incomplete or failed import: the glyph gives
        // it up at the card's next dry run, the one this refresh runs.
        glyphOutcomes.panelOpened()
        Task { await refresh(.panel) }
    }

    // MARK: Refresh

    /// What asked for a refresh, for the log: proving that DiskArbitration
    /// sees what NSWorkspace cannot means reading which one fired.
    enum Trigger: String, Sendable {
        case diskWatcher = "DiskWatcher"
        case workspace = "NSWorkspace"
        case panel = "panel opened"
        case action = "panel action"
        case importEnded = "import ended"
        case settings = "settings"
        case launch = "launch"
    }

    func refresh(_ trigger: Trigger) async {
        Log.refresh.notice("refresh: \(trigger.rawValue, privacy: .public)\(self.isRefreshing ? " (queued)" : "", privacy: .public)")
        if isRefreshing {
            refreshQueued = true
            return
        }
        isRefreshing = true
        repeat {
            refreshQueued = false
            await refreshOnce()
        } while refreshQueued
        isRefreshing = false
    }

    private func refreshOnce() async {
        let engine = self.engine
        let disks = self.disks
        do {
            async let devicesResult = disks.removableVolumes()
            async let cardsResult = engine.listCards()
            var devices = try await devicesResult
            let infos = try await cardsResult
            // The volume UUID is DiskArbitration's, not the CLI's: it is what
            // tells a re-inserted card from one that never left.
            if let watcher = diskWatcher {
                for i in devices.indices {
                    devices[i].volumeUUID = watcher.volumeUUID(forBSDName: devices[i].identifier)
                }
            }

            let previous = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            cards = infos.map { info in
                var item = previous[info.id] ?? CardItem(info: info, device: nil, state: .checking, days: [])
                item.info = info
                item.device = devices.first { $0.mountPoint == info.path }
                return item
            }
            otherDevices = devices.filter { device in !infos.contains { $0.path == device.mountPoint } }
            knownVolumes.update(cards: cards, devices: devices)
            glyphOutcomes.keep(only: Set(cards.map(\.glyphKey)), attached: diskWatcher?.attachedVolumeUUIDs)
            if selectedID == nil || !cards.contains(where: { $0.id == selectedID }) {
                selectedID = cards.first?.id
            }
            lastError = nil
            destinationInfo = DestinationInfo(for: destination)
        } catch {
            lastError = error.localizedDescription
            return
        }

        defer { didRefresh() }
        let destination = self.destination
        let targets = cards.filter { !$0.state.isImporting }.map(\.info)
        // One after another, not in a task group. There are one or two cards
        // and each report is a subprocess that answers in tens of milliseconds,
        // so running them at once wins nothing measurable — and the group cost
        // a bug that appeared only in release builds: the child task's result
        // never reached the `for await`, so nothing was ever applied and the
        // panel sat on "Checking…" with an empty day strip. Debug builds were
        // fine, which is the worst way for a defect to behave, and adding a
        // print to find it made it go away.
        for info in targets {
            do {
                let report = try await engine.report(for: info, destination: destination, deep: false)
                apply(.success(report), to: info.id)
            } catch {
                apply(.failure(error), to: info.id)
            }
        }
    }

    private func apply(_ result: Result<RunSummary, Error>, to id: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }), !cards[i].state.isImporting else { return }
        switch result {
        case .success(let report):
            cards[i].state = BackupState(report: report)
            cards[i].days = Self.days(from: report)
        case .failure(let error):
            cards[i].state = .failed(error.localizedDescription)
        }
        glyphOutcomes.cardSettled(cards[i].glyphKey)
    }

    /// After a successful refresh, with every card's dry run applied: a
    /// card DiskArbitration has not reported before is an insertion
    /// (InsertionTracker says exactly when). Live mode only, since the
    /// volume UUIDs come from the watcher.
    /// After a successful refresh, every card's dry run applied.
    private func didRefresh() {
        // Set once: an @Observable property reports every assignment.
        if !hasRefreshed { hasRefreshed = true }
        announceInsertions()
        if let uuid = pendingBackUp {
            pendingBackUp = nil
            backUp(volumeUUID: uuid)
        }
    }

    private func announceInsertions() {
        guard let watcher = diskWatcher else { return }
        for card in insertions.update(cards: cards, attached: watcher.attachedVolumeUUIDs) {
            guard let uuid = card.device?.volumeUUID,
                  let notice = Notice(.cardInserted(name: card.info.name, volumeUUID: uuid, state: card.state))
            else { continue }
            Log.notifications.notice("inserted: \(card.info.name, privacy: .public) \(uuid, privacy: .public)")
            notifier.post(notice)
        }
    }

    static func days(from report: RunSummary) -> [DayBucket] {
        if let byDay = report.byDay {
            return byDay.map(DayBucket.init(entry:))
        }
        // fujimm 1.1.1: day names only, no per-day state.
        return (report.days ?? []).map { DayBucket(day: $0) }
    }

    // MARK: Card actions

    func select(_ id: String) {
        selectedID = id
    }

    /// Import the whole card, or one shooting day of it (`--since D --until D`).
    /// A single day never asks for --eject: the CLI would refuse anyway,
    /// since the other days are still on the card.
    func startImport(_ id: String, day: String? = nil) {
        guard importTask == nil, let card = cards.first(where: { $0.id == id }) else { return }
        let stream = engine.importCard(
            card.info,
            destination: destination,
            options: ImportOptions(verify: verify, ejectWhenDone: ejectAfterImport && day == nil, day: day)
        )
        glyphOutcomes.importStarted(card: card.glyphKey)
        setState(.importing(.starting), for: id)
        stopRequested = false
        let name = card.info.name
        let startKey = card.glyphKey
        importActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiated, reason: "Importing a card with fujimm"
        )
        importTask = Task {
            var summary: RunSummary?
            var failure: Error?
            do {
                for try await event in stream {
                    switch event {
                    case .progress(let progress):
                        setState(.importing(progress), for: id)
                    case .finished(let last):
                        lastImport = last
                        summary = last
                    }
                }
            } catch {
                lastError = error.localizedDescription
                failure = error
            }
            importTask = nil
            if let activity = importActivity {
                ProcessInfo.processInfo.endActivity(activity)
                importActivity = nil
            }
            let outcome = ImportOutcome(summary: summary, error: failure, stopRequested: stopRequested)
            // Before the card goes to checking, in the same turn: the glyph
            // follows the exit code and never shows the dry run that follows.
            glyphOutcomes.importEnded(
                outcome, card: cards.first { $0.id == id }?.glyphKey ?? startKey, seen: isPanelOpen()
            )
            setState(.checking, for: id)
            if let notice = Notice(.importEnded(card: name, day: day, outcome: outcome)) {
                notifier.post(notice)
            }
            // Not in this task: Stop cancelled it, and in a cancelled task
            // the refresh's dry runs would fail (MockWorld's sleep throws at
            // once; ProcessRunner only works by the order of its checks).
            Task { await self.refresh(.importEnded) }
        }
    }

    func cancelImport() {
        guard importTask != nil else { return }
        stopRequested = true
        importTask?.cancel()
    }

    /// "Back up" on an insertion notification: the same import the panel's
    /// button starts, under the same conditions, or nothing. The card is
    /// found by volume UUID, since it may have been renamed or remounted
    /// since the notification went out.
    /// When it cannot start, the panel opens instead, so the click is not
    /// silently lost: it shows the card backed up, gone, or already importing.
    func backUp(volumeUUID: String) {
        guard let card = cards.first(where: { $0.device?.volumeUUID == volumeUUID }) else {
            if !hasRefreshed {
                // The click launched the app: no card is listed yet. The end
                // of the first refresh tries again (didRefresh).
                Log.notifications.notice("back up: waiting for the first refresh, volume \(volumeUUID, privacy: .public)")
                pendingBackUp = volumeUUID
                return
            }
            Log.notifications.notice("back up: no card with volume \(volumeUUID, privacy: .public) any more")
            showPanel()
            return
        }
        guard card.state.canImport, !isImporting else {
            Log.notifications.notice("back up: \(card.info.name, privacy: .public) is \(card.state.title, privacy: .public), not started")
            showPanel()
            return
        }
        startImport(card.id)
    }

    /// Dry run with --verify: hashes both sides, so it reads the whole card.
    func deepCheck(_ id: String) {
        guard let card = cards.first(where: { $0.id == id }), !card.state.isImporting else { return }
        setState(.checking, for: id)
        let engine = self.engine
        let destination = self.destination
        Task {
            do {
                let report = try await engine.report(for: card.info, destination: destination, deep: true)
                apply(.success(report), to: id)
            } catch {
                apply(.failure(error), to: id)
            }
        }
    }

    func eject(_ card: CardItem) {
        perform { try await $0.eject(card.diskTarget) }
    }

    func unmount(_ card: CardItem) {
        perform { try await $0.unmount(card.diskTarget) }
    }

    // MARK: Device actions

    func mount(_ device: RemovableDevice) {
        perform { try await $0.mount(device.identifier) }
    }

    func unmount(_ device: RemovableDevice) {
        perform { try await $0.unmount(device.identifier) }
    }

    func eject(_ device: RemovableDevice) {
        perform { try await $0.eject(device.identifier) }
    }

    // MARK: Finder

    func openDestination() {
        let fm = FileManager.default
        let target = fm.fileExists(atPath: destination.path) ? destination : destination.deletingLastPathComponent()
        NSWorkspace.shared.open(target)
    }

    func reveal(_ card: CardItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: card.info.dcim)])
    }

    /// The day's folder in the backup, when it exists (default --date-format).
    /// Whether `device` holds the backup folder (its eject is disabled
    /// during an import).
    func isDestination(_ device: RemovableDevice) -> Bool {
        if let mount = device.mountPoint, destination.path.hasPrefix(mount + "/") { return true }
        return destinationInfo?.volumeName == device.name
    }

    func revealBackup(day: String) {
        let folder = destination.appendingPathComponent(day)
        if FileManager.default.fileExists(atPath: folder.path) {
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        } else {
            openDestination()
        }
    }

    // MARK: Preferences

    func savePreferences() {
        let defaults = UserDefaults.standard
        defaults.set(destination.path, forKey: Keys.destination)
        defaults.set(verify, forKey: Keys.verify)
        defaults.set(ejectAfterImport, forKey: Keys.ejectAfterImport)
        destinationInfo = DestinationInfo(for: destination)
        Task { await refresh(.settings) }
    }

    private enum Keys {
        static let destination = "destinationPath"
        static let verify = "verify"
        static let ejectAfterImport = "ejectAfterImport"
    }

    // MARK: Helpers

    private func setState(_ state: BackupState, for id: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].state = state
    }

    private func perform(_ operation: @escaping @Sendable (any DiskControlling) async throws -> Void) {
        let disks = self.disks
        Task {
            do {
                try await operation(disks)
            } catch {
                lastError = error.localizedDescription
            }
            await refresh(.action)
        }
    }
}

// MARK: - Previews and snapshots

enum PreviewScenario: String, CaseIterable {
    case partial, importing, backedUp = "backed-up", twoCards = "two-cards", noCard = "no-card"

    var label: String {
        switch self {
        case .partial: "Partly backed up"
        case .importing: "Importing"
        case .backedUp: "Backed up"
        case .twoCards: "Two cards"
        case .noCard: "No card"
        }
    }
}

extension BarStore {
    /// A store frozen in one state, for #Preview and --snapshot.
    static func preview(_ scenario: PreviewScenario) -> BarStore {
        let world = MockWorld()
        let store = BarStore(
            engine: world, disks: world, isLive: false,
            engineDescription: "Preview", isPreview: true
        )
        // A fixed destination, so snapshots do not depend on this Mac's disk.
        store.destinationInfo = DestinationInfo(volumeName: "Samsung T7", freeSpace: 612_400_000_000)
        let destination = store.destination
        var sample = MockWorld.sample
        if scenario == .twoCards, let i = sample.firstIndex(where: { $0.device.name == "NO NAME" }) {
            sample[i].device.mountPoint = "/Volumes/NO NAME"
            sample[i].device.freeSpace = sample[i].card?.free
        }
        let mountedCards = sample.filter { $0.device.isMounted && $0.card != nil }

        func item(_ volume: MockWorld.Volume) -> CardItem {
            let report = MockWorld.summary(for: volume, destination: destination)
            return CardItem(
                info: volume.card!, device: volume.device,
                state: BackupState(report: report), days: days(from: report)
            )
        }

        switch scenario {
        case .partial, .twoCards:
            store.cards = mountedCards.map(item)
        case .importing:
            store.cards = mountedCards.map(item)
            store.cards[0].state = .importing(ImportProgress(
                index: 60, total: 144, file: "2026-08-05/Photos/DSCF6892.RAF",
                bytesDone: 3_420_000_000, bytesTotal: 12_600_000_000,
                bytesPerSecond: 123_700_000, eta: 124
            ))
        case .backedUp:
            var volume = mountedCards[0]
            for d in volume.days { volume.imported[d.day] = d.photos + d.videos }
            store.cards = [item(volume)]
        case .noCard:
            store.cards = []
        }
        // Mounted camera cards are cards, not "other volumes", whether or not
        // this scenario shows them.
        store.otherDevices = sample.map(\.device).filter { device in
            !mountedCards.contains { $0.device.identifier == device.identifier }
        }
        store.selectedID = store.cards.first?.id
        return store
    }
}

/// Where the backup goes, as the panel shows it.
struct DestinationInfo: Hashable, Sendable {
    var volumeName: String
    var freeSpace: Int64

    init(volumeName: String, freeSpace: Int64) {
        self.volumeName = volumeName
        self.freeSpace = freeSpace
    }

    /// Reads the volume holding `url` (or its nearest existing parent).
    init?(for url: URL) {
        var probe = url
        let fm = FileManager.default
        while !fm.fileExists(atPath: probe.path) && probe.pathComponents.count > 1 {
            probe.deleteLastPathComponent()
        }
        let keys: Set<URLResourceKey> = [
            .volumeLocalizedNameKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? probe.resourceValues(forKeys: keys) else { return nil }
        // Same fallback as the CLI: the "important usage" figure reads 0 on exFAT.
        let important = values.volumeAvailableCapacityForImportantUsage ?? 0
        let plain = Int64(values.volumeAvailableCapacity ?? 0)
        self.init(
            volumeName: values.volumeLocalizedName ?? "Destination",
            freeSpace: important > 0 ? important : plain
        )
    }
}
