import Foundation

/// Demo data for the whole app: a card reader, two cards, an external SSD.
/// It plays both roles (engine and disks) so that mounting the second card
/// makes it show up as a card, the way the real pair behaves.
///
/// The first card is the README's example card: six days, 245 files, 20.7 GB.
actor MockWorld: FujimmEngine, DiskControlling {
    struct Volume: Sendable {
        var device: RemovableDevice
        /// nil for a volume without DCIM (not a camera card).
        var card: CardInfo?
        var days: [DayEntry]
        /// Files already at the destination, per day.
        var imported: [String: Int]
        /// Files fujimm does not copy, per extension.
        var notCopied: [String: Int] = [:]
    }

    private var volumes: [Volume]

    init(volumes: [Volume] = MockWorld.sample) {
        self.volumes = volumes
    }

    // MARK: FujimmEngine

    func listCards() async throws -> [CardInfo] {
        volumes.filter(\.device.isMounted).compactMap(\.card)
    }

    func report(for card: CardInfo, destination: URL, deep: Bool) async throws -> RunSummary {
        try await Task.sleep(for: .milliseconds(deep ? 1800 : 400))
        guard let volume = volumes.first(where: { $0.card?.path == card.path }) else {
            throw EngineError.cli(status: 2, message: "not a readable folder: \(card.path)")
        }
        return Self.summary(for: volume, destination: destination)
    }

    nonisolated func importCard(
        _ card: CardInfo,
        destination: URL,
        options: ImportOptions
    ) -> AsyncThrowingStream<ImportEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let plan = await self.remaining(for: card.path, day: options.day)
                let steps = 48
                var finishedCleanly = true
                for step in 1...steps {
                    try? await Task.sleep(for: .milliseconds(140))
                    if Task.isCancelled { finishedCleanly = false; break }
                    let fraction = Double(step) / Double(steps)
                    let index = max(1, Int(Double(plan.files) * fraction))
                    continuation.yield(.progress(ImportProgress(
                        index: index,
                        total: plan.files,
                        file: "\(plan.day(at: fraction))/Photos/DSCF\(6800 + index).RAF",
                        bytesDone: Int64(Double(plan.bytes) * fraction),
                        bytesTotal: plan.bytes,
                        bytesPerSecond: 123_700_000,
                        eta: Double(steps - step) * 0.14
                    )))
                }
                if finishedCleanly {
                    await self.markImported(card.path, day: options.day)
                }
                continuation.yield(.finished(RunSummary(
                    schemaVersion: 1,
                    status: finishedCleanly ? "ok" : "interrupted",
                    destination: destination.path,
                    copied: finishedCleanly ? plan.files : 0,
                    bytes: finishedCleanly ? plan.bytes : 0,
                    unknownExtensions: plan.notCopied
                )))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: DiskControlling

    func removableVolumes() async throws -> [RemovableDevice] {
        volumes.map(\.device)
    }

    func mount(_ target: String) async throws {
        try await Task.sleep(for: .milliseconds(300))
        guard let i = index(of: target) else { throw EngineError.diskutil("Unable to find disk \(target)") }
        let point = "/Volumes/\(volumes[i].device.name)"
        volumes[i].device.mountPoint = point
        volumes[i].device.freeSpace = volumes[i].card?.free
        volumes[i].card?.path = point
    }

    func unmount(_ target: String) async throws {
        try await Task.sleep(for: .milliseconds(300))
        guard let i = index(of: target) else { throw EngineError.diskutil("Unable to find disk \(target)") }
        volumes[i].device.mountPoint = nil
        volumes[i].device.freeSpace = nil
    }

    func eject(_ target: String) async throws {
        try await Task.sleep(for: .milliseconds(300))
        guard let i = index(of: target) else { throw EngineError.diskutil("Unable to find disk \(target)") }
        volumes.remove(at: i)
    }

    // MARK: Internals

    private func index(of target: String) -> Int? {
        volumes.firstIndex { $0.device.identifier == target || $0.device.mountPoint == target }
    }

    private struct Plan: Sendable {
        var files: Int
        var bytes: Int64
        var days: [String]
        var notCopied: [String: Int]
        func day(at fraction: Double) -> String {
            guard !days.isEmpty else { return "—" }
            return days[min(days.count - 1, Int(fraction * Double(days.count)))]
        }
    }

    private func remaining(for path: String, day: String?) -> Plan {
        guard let v = volumes.first(where: { $0.card?.path == path }) else {
            return Plan(files: 0, bytes: 0, days: [], notCopied: [:])
        }
        var plan = Plan(files: 0, bytes: 0, days: [], notCopied: v.notCopied)
        for d in v.days where day == nil || d.day == day {
            let n = d.photos + d.videos
            let left = n - (v.imported[d.day] ?? 0)
            guard left > 0, n > 0 else { continue }
            plan.files += left
            plan.bytes += d.bytes * Int64(left) / Int64(n)
            plan.days.append(d.day)
        }
        return plan
    }

    private func markImported(_ path: String, day: String?) {
        guard let i = volumes.firstIndex(where: { $0.card?.path == path }) else { return }
        for d in volumes[i].days where day == nil || d.day == day {
            volumes[i].imported[d.day] = d.photos + d.videos
        }
    }

    /// What `fujimm --dry-run --json` would print for this volume, including
    /// the proposed `byDay` field.
    static func summary(for volume: Volume, destination: URL) -> RunSummary {
        var byDay: [DayEntry] = []
        var scanned = 0, skipped = 0, planned = 0
        var plannedBytes: Int64 = 0
        for d in volume.days {
            let n = d.photos + d.videos
            let done = min(n, volume.imported[d.day] ?? 0)
            var entry = d
            entry.skipped = done
            entry.planned = n - done
            byDay.append(entry)
            scanned += n
            skipped += done
            planned += n - done
            if n > 0 { plannedBytes += d.bytes * Int64(n - done) / Int64(n) }
        }
        return RunSummary(
            schemaVersion: 1,
            status: scanned == 0 ? "nothing-to-import" : "ok",
            dryRun: true,
            destination: destination.path,
            days: volume.days.map(\.day),
            byDay: byDay,
            scanned: scanned, copied: 0, renamed: 0, skipped: skipped,
            planned: planned, failed: 0, bytes: 0, plannedBytes: plannedBytes,
            failures: [], unreadable: [], unknownExtensions: volume.notCopied, seconds: 0.4
        )
    }

    static let sample: [Volume] = [
        Volume(
            device: RemovableDevice(
                identifier: "disk4s1", name: "Untitled", mountPoint: "/Volumes/Untitled",
                totalSize: 127_865_454_592, busProtocol: "Secure Digital",
                freeSpace: 105_640_000_000
            ),
            card: CardInfo(
                path: "/Volumes/Untitled", name: "Untitled", fujifilm: true,
                dcim: "/Volumes/Untitled/DCIM", capacity: 127_865_454_592, free: 105_640_000_000
            ),
            days: [
                DayEntry(day: "2026-06-15", photos: 8, videos: 4, bytes: 1_610_000_000),
                DayEntry(day: "2026-07-19", photos: 18, videos: 14, bytes: 3_110_000_000),
                DayEntry(day: "2026-07-27", photos: 0, videos: 1, bytes: 141_800_000),
                DayEntry(day: "2026-08-03", photos: 35, videos: 0, bytes: 3_010_000_000),
                DayEntry(day: "2026-08-04", photos: 31, videos: 0, bytes: 2_680_000_000),
                DayEntry(day: "2026-08-05", photos: 131, videos: 3, bytes: 11_700_000_000),
            ],
            imported: ["2026-06-15": 12, "2026-07-19": 32, "2026-07-27": 1, "2026-08-03": 35, "2026-08-04": 21]
        ),
        Volume(
            device: RemovableDevice(
                identifier: "disk6s1", name: "Samsung T7", mountPoint: "/Volumes/Samsung T7",
                totalSize: 1_000_202_043_392, busProtocol: "USB",
                freeSpace: 612_400_000_000
            ),
            card: nil, days: [], imported: [:]
        ),
        Volume(
            device: RemovableDevice(
                identifier: "disk5s1", name: "NO NAME", mountPoint: nil,
                totalSize: 63_864_569_856, busProtocol: "USB"
            ),
            card: CardInfo(
                path: "/Volumes/NO NAME", name: "NO NAME", fujifilm: true,
                dcim: "/Volumes/NO NAME/DCIM", capacity: 63_864_569_856, free: 53_100_000_000
            ),
            days: [
                DayEntry(day: "2026-11-21", photos: 42, videos: 0, bytes: 3_300_000_000),
                DayEntry(day: "2026-11-22", photos: 57, videos: 6, bytes: 6_900_000_000),
                DayEntry(day: "2026-11-23", photos: 12, videos: 0, bytes: 960_000_000),
            ],
            imported: [:],
            // Once everything else is saved, the demo ends on the state that
            // must not look finished.
            notCopied: ["CR3": 3]
        ),
    ]
}
