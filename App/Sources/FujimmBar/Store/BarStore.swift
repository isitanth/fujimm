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
    /// Why the volumes could not be listed, while they cannot.
    private(set) var lastError: String?
    /// What was asked of a volume and has not shown yet, by `PanelDevice.id`:
    /// its tile says so, and moves only once macOS lists the change.
    private(set) var pending: [String: DiskOperation] = [:]
    /// Why the last thing asked of a volume did not work, by
    /// `PanelDevice.id`. Kept until something else is asked of it, or until it
    /// changes zone or leaves.
    private(set) var problems: [String: String] = [:]
    /// How the last import on each card ended, as the menu bar glyph keeps
    /// it (GlyphOutcomes).
    private(set) var glyphOutcomes = GlyphOutcomes()
    /// Which volumes fujimm listed as cards when they were last mounted:
    /// what the panel and the glyph call a card waiting to be mounted.
    private(set) var knownVolumes = KnownVolumes()
    /// The first successful refresh is done: until then the cards are not
    /// known, and the glyph does not take the first list for an insertion.
    private(set) var hasRefreshed = false

    /// The backup folder. When it changes, what was said of the cards is about
    /// the former one, also of a card that is not mounted and cannot be compared
    /// with the new one.
    var destination: URL {
        didSet {
            guard destination != oldValue else { return }
            for i in cards.indices where !cards[i].state.isImporting { cards[i] = cards[i].unchecked }
            knownVolumes.forgetComparisons()
        }
    }
    var verify: Bool
    var ejectAfterImport: Bool
    /// The volume the backup folder lives on, and its free space; nil when
    /// that volume is not mounted.
    private(set) var destinationInfo: DestinationInfo?

    /// The running import, as it was started: Settings can change the backup
    /// folder meanwhile, and a listing can miss the card.
    private var importRoute: ImportRoute?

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
    /// Opens the panel; set by the app. For what was asked outside it and
    /// cannot be done, a notification's "Back up" or an answer to the question
    /// before Eject: the panel shows what is going on.
    @ObservationIgnored var showPanel: () -> Void = {}
    /// Whether the panel is open right now; set by the app. An import that
    /// ends while it is open has been seen as it ended (GlyphOutcomes).
    @ObservationIgnored var isPanelOpen: () -> Bool = { false }
    /// Reads the volume the backup folder is on, nil while it is not mounted.
    /// The tests set their own: they have no disk to take away.
    @ObservationIgnored var readDestination: (URL) -> DestinationInfo? = { DestinationInfo(for: $0) }
    /// Whether a card fujimm has just read is still there. Demo data and the
    /// tests have no disk to look at: theirs stay.
    @ObservationIgnored var isStillMounted: (CardInfo) -> Bool
    /// A notification's "Back up" that arrived before the first refresh had
    /// listed any card: the click that launched the app.
    @ObservationIgnored private var pendingBackUp: String?
    /// How many operations each volume was asked for, by `PanelDevice.id`:
    /// what tells one from the next of the same kind. Kept when the volume
    /// goes, since the answer can come later still.
    @ObservationIgnored private var requests: [String: Int] = [:]
    /// What to do with a card once it is mounted, by `PanelDevice.id`.
    @ObservationIgnored private var afterMount: [String: @MainActor (CardItem) -> Void] = [:]
    /// Held while an import runs, so App Nap does not throttle the run or
    /// the glyph's clock (research/motion.md, MR16).
    @ObservationIgnored private var importActivity: NSObjectProtocol?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var refreshQueued = false
    /// The cards whose dry run ended after something else had moved, by
    /// `CardItem.id`: it reads whatever is at the path by then, which can be
    /// the next card.
    @ObservationIgnored private var inDoubt: Set<CardItem.ID> = []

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
        isStillMounted = isLive ? { $0.isMounted } : { _ in true }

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
        // A bundled app is always live. Nobody double-clicking Fujimm.app
        // passes --live, and the bundle ships its own fujimm in Contents/MacOS
        // for exactly this purpose — without the check, the installed app would
        // open on demo data and show cards that are not in the reader.
        //
        // `swift run FujimmBar` keeps demo data unless asked, which is what the
        // mockup workflow and the snapshot renderer rely on.
        let isAppBundle = Bundle.main.bundleURL.pathExtension == "app"
        // Never with --tune, which unmounts volumes by itself.
        let wantsLive = !MotionTuning.isRequested && (isAppBundle
            || CommandLine.arguments.contains("--live")
            || ProcessInfo.processInfo.environment["FUJIMM_BAR_LIVE"] == "1")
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

    /// Every removable volume, as the panel shows it: camera cards first in
    /// each zone, then the others, in the order the system lists them.
    var panelDevices: [PanelDevice] {
        let others = otherDevices.map {
            PanelDevice(volume: $0, role: role(of: $0), lastCard: knownVolumes.lastCard(on: $0))
        }
        var devices = cards.map(PanelDevice.init(card:)) + others.filter(\.isCard) + others.filter { !$0.isCard }
        for i in devices.indices {
            devices[i].pending = pending[devices[i].id]
            devices[i].problem = problems[devices[i].id]
        }
        return devices
    }

    var isImporting: Bool { importRoute != nil }

    /// Whether "Back up" can be pressed for that card now.
    func canBackUp(_ card: CardItem) -> Bool {
        card.state.canImport && canStartImport(card)
    }

    /// Whether an import of that card may start now. What its last check said
    /// is not asked: "Back Up First" is also for a card still being checked.
    func canStartImport(_ card: CardItem) -> Bool {
        route(for: card) != nil
    }

    /// What that import would use; nil while it may not start.
    private func route(for card: CardItem) -> ImportRoute? {
        guard !isImporting, destinationInfo != nil else { return nil }
        let route = ImportRoute(from: card, to: destination, among: panelDevices)
        return pending.contains { id, operation in isCut(route, by: operation, on: id) } ? nil : route
    }

    /// Whether that has to wait for the running import, which reads or writes
    /// a volume it would take away.
    func isBusy(_ device: PanelDevice, for operation: DiskOperation) -> Bool {
        guard let importRoute else { return false }
        return isCut(importRoute, by: operation, on: device.id)
    }

    /// The rule between an import and the volumes at its two ends, the same
    /// whichever comes first: it does not start while one is on its way out,
    /// and none leaves while it runs.
    ///
    /// By id, on the volumes as they are now: the question before Eject still
    /// holds the tile it was asked about, however long the answer takes.
    private func isCut(_ route: ImportRoute, by operation: DiskOperation, on id: PanelDevice.ID) -> Bool {
        let devices = panelDevices
        guard let device = devices.first(where: { $0.id == id }) else { return false }
        return devices.contains { route.needs($0) && operation.takesAway($0, askedOf: device) }
    }

    /// What the menu bar glyph stands for: the most urgent card, a card
    /// waiting to be mounted counting as one, with the kept import outcomes.
    var glyphSummary: GlyphSummary {
        GlyphSummary(cards: cards, devices: otherDevices, outcomes: glyphOutcomes, volumes: knownVolumes)
    }

    /// What a volume is: the panel calls a card exactly the ones the glyph
    /// counts as cards.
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

    /// Returns once a refresh that started after this call is over. One that
    /// was already running may have listed the volumes too early to show what
    /// the caller has just done, so it is run again, once for everyone who
    /// asked in the meantime.
    func refresh(_ trigger: Trigger) async {
        Log.refresh.notice("refresh: \(trigger.rawValue, privacy: .public)\(self.refreshing != nil ? " (queued)" : "", privacy: .public)")
        if let refreshing {
            refreshQueued = true
            await refreshing.value
            return
        }
        // Its own task, so that a caller being cancelled does not cut it short.
        let task = Task {
            repeat {
                refreshQueued = false
                await refreshOnce()
            } while refreshQueued
            // Here and not after the wait below: nothing can ask in between.
            refreshing = nil
        }
        refreshing = task
        await task.value
    }

    private func refreshOnce() async {
        let engine = self.engine
        let disks = self.disks
        do {
            async let devicesResult = disks.removableVolumes()
            async let cardsResult = engine.listCards()
            var devices = try await devicesResult
            var infos = try await cardsResult
            // Which disk it is comes from DiskArbitration, not from the CLI: it
            // is what tells a re-inserted card from one that never left.
            if let watcher = diskWatcher {
                for i in devices.indices {
                    devices[i].volumeUUID = watcher.volumeUUID(forBSDName: devices[i].identifier)
                    devices[i].arrival = watcher.arrival(ofBSDName: devices[i].identifier)
                }
            }

            // The two answers are not from the same instant: a volume on its
            // way in or out can be mounted for one and not for the other, and
            // would be in both zones at once. diskutil is believed, and the
            // change itself brings another refresh.
            infos.removeAll { info in
                guard !devices.contains(where: { $0.mountPoint == info.path }) else { return false }
                let before = cards.first { $0.id == info.id }?.device?.identifier
                return devices.contains { device in
                    guard !device.isMounted else { return false }
                    return device.identifier == before
                        || (pending[device.identifier] == .mount && device.name == info.name)
                }
            }

            let stayed = panelDevices.filter { before in
                guard let volume = before.volume else { return true }
                return devices.contains { $0.isStill(volume) }
            }
            let zones = Dictionary(stayed.map { ($0.id, $0.zone) }, uniquingKeysWith: { first, _ in first })
            knownVolumes.remember(cards, inDoubt: inDoubt)
            inDoubt = []
            let previous = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            cards = infos.map { info in
                let device = devices.first { $0.mountPoint == info.path }
                var item = previous[info.id].flatMap { $0.isStill(on: device) ? $0 : nil }
                    ?? CardItem(info: info, device: nil, state: .checking, days: [])
                if item.figures == nil, let last = device.flatMap(knownVolumes.lastCard(on:)) {
                    // Mounted again: what was known of it shows while it is checked.
                    item.figures = last.figures
                    item.days = last.days
                }
                item.info = info
                item.device = device
                return item
            }
            otherDevices = devices.filter { device in !infos.contains { $0.path == device.mountPoint } }
            knownVolumes.update(cards: cards, devices: devices)
            glyphOutcomes.keep(only: Set(cards.map(\.glyphKey)), attached: diskWatcher?.attachedVolumeUUIDs)
            settleOperations(from: zones)
            lastError = nil
            destinationInfo = readDestination(destination)
        } catch {
            lastError = error.localizedDescription
            return
        }

        let destination = self.destination
        guard destinationInfo != nil else {
            // Compared with a folder that is not there, every card would read
            // as not backed up. What was known of them stands; a card nothing
            // is known of says why it cannot be checked.
            for i in cards.indices where cards[i].state == .checking {
                cards[i].state = cards[i].figures.map(BackupState.init(figures:))
                    ?? .failed(DestinationInfo.missing(destination))
                glyphOutcomes.cardSettled(cards[i].glyphKey)
            }
            didRefresh()
            return
        }
        let targets = cards.filter { !$0.state.isImporting }
        // One after another, not in a task group. There are one or two cards
        // and each report is a subprocess that answers in tens of milliseconds,
        // so running them at once wins nothing measurable — and the group cost
        // a bug that appeared only in release builds: the child task's result
        // never reached the `for await`, so nothing was ever applied and the
        // panel sat on "Checking…" with an empty day strip. Debug builds were
        // fine, which is the worst way for a defect to behave, and adding a
        // print to find it made it go away.
        for card in targets {
            let result: Result<RunSummary, Error>
            do {
                result = .success(try await engine.report(for: card.info, destination: destination, deep: false))
            } catch {
                result = .failure(error)
            }
            // Compared with a folder that has gone away meanwhile, every file
            // reads as missing, and with one that is no longer the backup
            // folder the answer is about something else. What is known stands;
            // either change brings another refresh.
            guard destination == self.destination, readDestination(destination) != nil else { return }
            apply(result, to: card.id)
            // Good enough to show until the listing that is about to come. A
            // card on its way out has been read whole if it is still there.
            if refreshQueued || !isStillMounted(card.info) { inDoubt.insert(card.id) }
        }
        didRefresh()
    }

    private func apply(_ result: Result<RunSummary, Error>, to id: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }), !cards[i].state.isImporting else { return }
        switch result {
        case .success(let report):
            cards[i].state = BackupState(report: report)
            cards[i].figures = CardFigures(report: report)
            cards[i].days = Self.days(from: report)
        case .failure(let error):
            cards[i].state = .failed(error.localizedDescription)
        }
        cards[i].lastImport = nil
        glyphOutcomes.cardSettled(cards[i].glyphKey)
    }

    /// After a successful refresh, every card's dry run applied.
    private func didRefresh() {
        // Set once: an @Observable property reports every assignment.
        if !hasRefreshed { hasRefreshed = true }
        announceInsertions()
        if let uuid = pendingBackUp {
            pendingBackUp = nil
            backUp(volumeUUID: uuid)
        }
        for card in cards {
            afterMount.removeValue(forKey: card.diskTarget)?(card)
        }
    }

    /// Drops what has been answered: an operation once the listing shows its
    /// result, and the word on one that failed once its volume has moved on.
    /// Nothing outlives its volume: the next one may take its identifier.
    /// - Parameter zones: where each volume that is still there was before
    ///   this listing.
    private func settleOperations(from zones: [String: PanelZone]) {
        let now = Dictionary(panelDevices.map { ($0.id, $0.zone) }, uniquingKeysWith: { first, _ in first })
        pending = pending.filter { id, operation in
            switch operation {
            case .mount: now[id] == .unmounted
            case .unmount: now[id] == .mounted
            case .eject: now[id] != nil
            }
        }
        problems = problems.filter { id, _ in now[id] != nil && now[id] == zones[id] }
        afterMount = afterMount.filter { id, _ in now[id] != nil && zones[id] != nil }
    }

    /// A card DiskArbitration has not reported before is an insertion
    /// (InsertionTracker says exactly when). Live mode only, since the volume
    /// UUIDs come from the watcher.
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

    /// Import the whole card, or one shooting day of it (`--since D --until D`).
    /// A single day never asks for --eject: the CLI would refuse anyway,
    /// since the other days are still on the card.
    func startImport(_ id: String, day: String? = nil) {
        guard let card = cards.first(where: { $0.id == id }), let route = route(for: card) else {
            return showPanel()
        }
        importRoute = route
        let run = engine.importCard(
            card.info,
            destination: route.destination,
            options: ImportOptions(verify: verify, ejectWhenDone: ejectAfterImport && day == nil, day: day)
        )
        glyphOutcomes.importStarted(card: card.glyphKey)
        setState(.importing(.starting), for: id)
        problems[card.diskTarget] = nil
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
                for try await event in run.events {
                    switch event {
                    case .progress(let progress):
                        setState(.importing(card.figures.map(progress.limited(to:)) ?? progress), for: id)
                    case .finished(let last):
                        summary = last
                    }
                }
            } catch {
                failure = error
            }
            let outcome = ImportOutcome(summary: summary, error: failure, stopRequested: stopRequested)
            // Before the card goes to checking, in the same turn: the glyph
            // follows the exit code and never shows the dry run that follows.
            glyphOutcomes.importEnded(
                outcome, card: cards.first { $0.id == id }?.glyphKey ?? startKey, seen: isPanelOpen()
            )
            compareAgain(id, afterImportTo: route.destination)
            problems[card.diskTarget] = outcome.problem
            if let notice = Notice(.importEnded(card: name, day: day, outcome: outcome)) {
                notifier.post(notice)
            }
            // Stop ends the loop above at once, and fujimm a moment later.
            // Until then it uses both volumes, and another run would meet it.
            // The card is compared meanwhile, as it says.
            if stopRequested { Task { await refresh(.importEnded) } }
            await run.process.value
            importTask = nil
            importRoute = nil
            if let activity = importActivity {
                ProcessInfo.processInfo.endActivity(activity)
                importActivity = nil
            }
            await refresh(.importEnded)
        }
    }

    /// Until the dry run that follows has answered, the card is as far as the
    /// import got.
    private func compareAgain(_ id: String, afterImportTo folder: URL) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        guard folder == destination else {
            cards[i] = cards[i].unchecked
            return
        }
        if case .importing(let progress) = cards[i].state { cards[i].lastImport = progress }
        cards[i].state = .checking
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
    /// silently lost: it shows the card backed up, gone, already importing, or
    /// a volume on its way out.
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
        guard canBackUp(card) else {
            Log.notifications.notice("back up: \(card.info.name, privacy: .public) is \(card.state.title, privacy: .public), not started")
            showPanel()
            return
        }
        startImport(card.id)
    }

    /// Dry run with --verify: hashes both sides, so it reads the whole card.
    func deepCheck(_ id: String) {
        guard destinationInfo != nil, let card = cards.first(where: { $0.id == id }), !card.state.isImporting else { return }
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

    // MARK: Volume actions

    /// - Parameter then: runs once fujimm lists the card on that volume and
    ///   has checked it.
    func mount(_ device: PanelDevice, then: (@MainActor (CardItem) -> Void)? = nil) {
        guard !isReplaced(device) else { return showPanel() }
        afterMount[device.id] = then
        perform(.mount, on: device)
    }

    func unmount(_ device: PanelDevice) {
        perform(.unmount, on: device)
    }

    func eject(_ device: PanelDevice) {
        perform(.eject, on: device)
    }

    /// Whether another volume has its identifier by now: the question before
    /// Eject and an open menu keep the tile they were asked about.
    private func isReplaced(_ device: PanelDevice) -> Bool {
        guard let before = device.volume, let now = panelDevices.first(where: { $0.id == device.id })?.volume
        else { return false }
        return !now.isStill(before)
    }

    private func perform(_ operation: DiskOperation, on device: PanelDevice) {
        guard !isReplaced(device) else { return showPanel() }
        guard pending[device.id] == nil else { return }
        // Its button is off. The question before Eject and an open menu keep
        // theirs when a copy starts behind them: the panel shows that copy.
        guard !isBusy(device, for: operation) else { return showPanel() }
        pending[device.id] = operation
        problems[device.id] = nil
        requests[device.id, default: 0] += 1
        let request = requests[device.id]
        let disks = self.disks
        Task {
            do {
                // The id is what diskutil takes: a BSD identifier or a path.
                switch operation {
                case .mount: try await disks.mount(device.id)
                case .unmount: try await disks.unmount(device.id)
                case .eject: try await disks.eject(device.id)
                }
            } catch {
                guard requests[device.id] == request else { return }
                pending[device.id] = nil
                afterMount[device.id] = nil
                problems[device.id] = operation.problem(error.localizedDescription)
            }
            await refresh(.action)
            // Normally gone since the listing that showed the result. Not when
            // diskutil answered that all went well and the volume is where it
            // was, because something mounted it again at once. By request: a
            // refresh lasts as long as its dry runs, and the same thing may
            // have been asked of the volume again meanwhile.
            if requests[device.id] == request { pending[device.id] = nil }
        }
    }

    // MARK: Finder

    func openDestination() {
        let fm = FileManager.default
        let target = fm.fileExists(atPath: destination.path) ? destination : destination.deletingLastPathComponent()
        NSWorkspace.shared.open(target)
    }

    /// A card opens on its DCIM folder, any other volume on its first level.
    func showInFinder(_ device: PanelDevice) {
        if let card = device.card {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: card.info.dcim)])
        } else if let mountPoint = device.volume?.mountPoint {
            NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
        }
    }

    /// Whether the backup folder is on that volume. One that is not mounted is
    /// known by the name the folder's path has for it.
    func isDestination(_ device: RemovableDevice) -> Bool {
        if let mount = device.mountPoint { return destination.isOnVolume(mountedAt: mount) }
        return DestinationInfo.externalVolumeName(of: destination) == device.name
    }

    /// The day's folder in the backup, when it exists (default --date-format).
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
        destinationInfo = readDestination(destination)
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
}

// MARK: - Previews and snapshots

enum PreviewScenario: String, CaseIterable {
    case partial, importing, backedUp = "backed-up", leftovers, twoCards = "two-cards"
    case unmounting, inUse = "in-use", noCard = "no-card", nothingMounted = "nothing-mounted"

    var label: String {
        switch self {
        case .partial: "Partly backed up"
        case .importing: "Importing"
        case .backedUp: "Backed up"
        case .leftovers: "Files left out"
        case .twoCards: "Two cards"
        case .unmounting: "Unmounting"
        case .inUse: "Unmount failed"
        case .noCard: "No card"
        case .nothingMounted: "Nothing mounted"
        }
    }
}

extension BarStore {
    /// A store frozen in one state, for #Preview and --snapshot: the demo's
    /// card, backup disk and second card, as the scenario leaves them.
    static func preview(_ scenario: PreviewScenario) -> BarStore {
        let world = MockWorld()
        let store = BarStore(
            engine: world, disks: world, isLive: false,
            engineDescription: "Preview", isPreview: true
        )
        // Fixed, so that snapshots do not depend on this Mac's disk.
        store.destination = URL(fileURLWithPath: "/Volumes/Samsung T7/Fujifilm")
        store.destinationInfo = DestinationInfo(volumeName: "Samsung T7", freeSpace: 612_400_000_000)

        var volumes = MockWorld.sample
        let first = 0
        let second = volumes.firstIndex { $0.device.name == "NO NAME" }!
        switch scenario {
        case .backedUp, .leftovers:
            for day in volumes[first].days { volumes[first].imported[day.day] = day.photos + day.videos }
            if scenario == .leftovers { volumes[first].notCopied = ["CR3": 3] }
        case .twoCards:
            volumes[second].device.mountPoint = "/Volumes/NO NAME"
            volumes[second].device.freeSpace = volumes[second].card?.free
        case .noCard:
            volumes.remove(at: first)
        case .partial, .importing, .unmounting, .inUse, .nothingMounted:
            break
        }

        store.show(volumes)
        switch scenario {
        case .importing:
            store.cards[0].state = .importing(ImportProgress(
                index: 60, total: 144, file: "2026-08-05/Photos/DSCF6892.RAF",
                bytesDone: 3_420_000_000, bytesTotal: 12_600_000_000,
                bytesPerSecond: 123_700_000, eta: 124
            ))
            store.importRoute = store.route(for: store.cards[0])
        case .unmounting:
            store.pending[store.cards[0].diskTarget] = .unmount
        case .inUse:
            store.problems[store.cards[0].diskTarget] = DiskOperation.unmount.problem(
                "Volume Untitled on disk4s1 failed to unmount: dissented by PID 437 (/System/Applications/Photos.app/Contents/MacOS/Photos)"
            )
        case .nothingMounted:
            for i in volumes.indices {
                volumes[i].device.mountPoint = nil
                volumes[i].device.freeSpace = nil
            }
            store.show(volumes)
        case .partial, .backedUp, .leftovers, .twoCards, .noCard:
            break
        }
        return store
    }

    /// What a refresh would leave in the store for these volumes.
    private func show(_ volumes: [MockWorld.Volume]) {
        knownVolumes.remember(cards)
        cards = volumes.filter(\.device.isMounted).compactMap { volume in
            guard let card = volume.card else { return nil }
            let report = MockWorld.summary(for: volume, destination: destination)
            return CardItem(
                info: card, device: volume.device, state: BackupState(report: report),
                days: Self.days(from: report), figures: CardFigures(report: report)
            )
        }
        let listed = Set(cards.compactMap { $0.device?.identifier })
        otherDevices = volumes.map(\.device).filter { !listed.contains($0.identifier) }
        knownVolumes.update(cards: cards, devices: volumes.map(\.device))
    }
}

extension CardInfo {
    /// Whether a volume is mounted at its path right now. That something is
    /// there would not do: a folder can stay behind in /Volumes.
    var isMounted: Bool {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeURLKey])
        return values?.volume?.path == path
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

    /// Reads the volume holding `url` (or its nearest existing parent). Nil
    /// for a folder on a volume that is not mounted: its nearest existing
    /// parent is `/Volumes`, on the startup disk, which is not where the
    /// backup goes.
    init?(for url: URL) {
        if let name = Self.externalVolumeName(of: url),
           !FileManager.default.fileExists(atPath: "/Volumes/\(name)") { return nil }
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

    /// "Samsung T7" for "/Volumes/Samsung T7/Fujifilm", nil for a folder on
    /// the startup disk.
    static func externalVolumeName(of url: URL) -> String? {
        let parts = url.standardizedFileURL.pathComponents
        return parts.count > 2 && parts[1] == "Volumes" ? parts[2] : nil
    }

    /// Why there is nowhere to back up to.
    static func missing(_ url: URL) -> String {
        externalVolumeName(of: url).map { "\($0) is not mounted" } ?? "The backup folder cannot be reached"
    }
}
