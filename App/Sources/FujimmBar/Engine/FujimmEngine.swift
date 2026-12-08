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

    /// Import the card. Cancelling the consuming task interrupts the run the
    /// way Ctrl-C does: the partial file is removed and a re-run resumes.
    func importCard(_ card: CardInfo, destination: URL, options: ImportOptions)
        -> AsyncThrowingStream<ImportEvent, Error>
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

    var id: String { identifier }
    var isMounted: Bool { mountPoint != nil }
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
