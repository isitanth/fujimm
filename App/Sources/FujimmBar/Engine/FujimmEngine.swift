import Foundation

/// Everything the app needs from fujimm. Two implementations: `CLIEngine`
/// (the real binary) and `MockWorld` (demo data, no card needed).
protocol FujimmEngine: Sendable {
    /// Cards fujimm can see right now (`fujimm --list --json`).
    func listCards() async throws -> [CardInfo]

    /// How much of `card` is already at `destination`, without copying
    /// anything (`fujimm --dry-run --json`). `deep` adds `--verify`: every file
    /// on both sides is hashed, so it reads the whole card.
    func report(for card: CardInfo, destination: URL, deep: Bool) async throws -> RunSummary

    /// Import the card. Cancelling the task that reads its events interrupts
    /// the run the way Ctrl-C does: the partial file is removed and a re-run
    /// resumes.
    func importCard(_ card: CardInfo, destination: URL, options: ImportOptions) -> ImportRun
}

/// An import that has been started.
struct ImportRun: Sendable {
    /// They end with the run, or at once when the task reading them is
    /// cancelled, which interrupts it.
    let events: AsyncThrowingStream<ImportEvent, Error>
    /// Over when fujimm has exited, and with it all use of the two volumes.
    /// Interrupted, it still finishes the file it was verifying.
    let process: Task<Void, Never>

    /// - Parameter body: the run, from launch to exit, reporting its events.
    init(_ body: @escaping @Sendable (_ report: @escaping @Sendable (ImportEvent) -> Void) async throws -> Void) {
        let (events, continuation) = AsyncThrowingStream.makeStream(of: ImportEvent.self)
        let process = Task {
            do {
                try await body { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in process.cancel() }
        self.events = events
        self.process = process
    }
}

/// Mount, unmount and eject, for cards and any other removable volume.
protocol DiskControlling: Sendable {
    /// Removable or external volumes, mounted or not.
    func removableVolumes() async throws -> [RemovableDevice]
    func mount(_ target: String) async throws
    func unmount(_ target: String) async throws
    func eject(_ target: String) async throws
}

struct RemovableDevice: Identifiable, Hashable, Sendable {
    /// BSD identifier, e.g. disk4s1.
    var identifier: String
    var name: String
    var mountPoint: String?
    var totalSize: Int64
    var busProtocol: String?
    /// Known for mounted volumes only.
    var freeSpace: Int64? = nil
    /// From DiskArbitration's description, filled in by BarStore in live
    /// mode; nil in demo mode and for volumes without one.
    var volumeUUID: String? = nil
    /// Which of the disks that have had this identifier it is, counted by
    /// DiskWatcher and filled in by BarStore in live mode: macOS gives an
    /// identifier again once it is free, and a card keeps its UUID through a
    /// stay in the camera.
    var arrival: Int? = nil
    /// The disk under it when its identifier does not say: an APFS volume is
    /// on a disk macOS makes up for its container.
    var physicalDisk: String? = nil

    var id: String { identifier }
    var isMounted: Bool { mountPoint != nil }
    /// The disk it is on, which is what Eject takes away: disk4 for disk4s1.
    var disk: String { physicalDisk ?? Self.wholeDisk(of: identifier) }

    /// Whether it is the disk seen `before`, which has not left since. What is
    /// known of a card holds for that long only: the next one can have its
    /// name, its path and its identifier, and the same one comes back from the
    /// camera with other files.
    func isStill(_ before: RemovableDevice) -> Bool {
        guard identifier == before.identifier else { return false }
        // Not every listing has the UUID, and the first can come before
        // DiskArbitration has said anything. Once it has, a disk without an
        // arrival is one that has just left.
        if let known = before.volumeUUID, let volumeUUID, volumeUUID != known { return false }
        return before.arrival == nil || arrival == before.arrival
    }

    static func wholeDisk(of identifier: String) -> String {
        identifier.prefixMatch(of: /disk\d+/).map { String($0.output) } ?? identifier
    }
}

enum EngineError: LocalizedError {
    case cliNotFound
    case cli(status: Int32, message: String)
    case diskutil(String)
    case unreadableOutput(String)

    var errorDescription: String? {
        switch self {
        case .cliNotFound:
            "The fujimm binary was not found. Set FUJIMM_PATH or install it with ./install.sh."
        case .cli(let status, let message):
            message.isEmpty ? "fujimm exited with status \(status)." : message
        case .diskutil(let message):
            message.isEmpty ? "diskutil failed." : message
        case .unreadableOutput(let what):
            "Could not read \(what)."
        }
    }
}
