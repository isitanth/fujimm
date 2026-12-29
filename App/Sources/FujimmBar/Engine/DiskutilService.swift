import Foundation

/// Mount, unmount and eject through `diskutil`, the same tool fujimm's own
/// --eject uses.
///
/// Why not only NSWorkspace: its notifications and `mountedVolumeURLs` see
/// mounted volumes only. A card the user unmounted is still in the reader and
/// should be offered a "Mount" button, which means asking the disk layer.
/// When to ask is DiskWatcher's call: its DiskArbitration callbacks report a
/// disk appearing, changing or going away, mounted or not, which is what the
/// 20 s poll of this service used to approximate.
struct DiskutilService: DiskControlling {
    private let diskutil = URL(fileURLWithPath: "/usr/sbin/diskutil")

    func removableVolumes() async throws -> [RemovableDevice] {
        let list = try await plist(["list", "-plist"])
        guard let disks = list["AllDisksAndPartitions"] as? [[String: Any]] else { return [] }

        var devices: [RemovableDevice] = []
        for disk in disks {
            guard let whole = disk["DeviceIdentifier"] as? String,
                  let info = try? await plist(["info", "-plist", whole]) else { continue }

            // A MacBook's built-in SD slot reports Internal = true, so the test is
            // removable media or external, never "not internal" (see Volumes.swift).
            let removable = (info["RemovableMedia"] as? Bool ?? false)
                || (info["RemovableMediaOrExternalDevice"] as? Bool ?? false)
            guard removable, info["BusProtocol"] as? String != "Disk Image" else { continue }
            let bus = info["BusProtocol"] as? String
            let store = (disk["APFSPhysicalStores"] as? [[String: Any]])?.first?["DeviceIdentifier"] as? String

            let children = (disk["Partitions"] as? [[String: Any]] ?? [])
                + (disk["APFSVolumes"] as? [[String: Any]] ?? [])
            // An unpartitioned card (a "superfloppy") is its own volume.
            let volumes = children.isEmpty ? [disk] : children

            for volume in volumes {
                guard let id = volume["DeviceIdentifier"] as? String else { continue }
                let content = volume["Content"] as? String ?? ""
                if Self.hiddenContent.contains(content) { continue }
                let mountPoint = (volume["MountPoint"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                devices.append(RemovableDevice(
                    identifier: id,
                    name: (volume["VolumeName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? (info["MediaName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        ?? id,
                    mountPoint: mountPoint,
                    totalSize: (volume["Size"] as? NSNumber)?.int64Value ?? 0,
                    busProtocol: bus,
                    freeSpace: mountPoint.flatMap(Self.freeSpace(at:)),
                    physicalDisk: store.map(RemovableDevice.wholeDisk(of:))
                ))
            }
        }
        return devices
    }

    func mount(_ target: String) async throws { try await run(["mount", target]) }
    func unmount(_ target: String) async throws { try await run(["unmount", target]) }
    func eject(_ target: String) async throws { try await run(["eject", target]) }

    private static func freeSpace(at path: String) -> Int64? {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    /// Partition types that are plumbing, not something a person would mount.
    private static let hiddenContent: Set<String> = [
        "EFI", "Apple_Boot", "Apple_APFS", "Apple_APFS_ISC", "Apple_APFS_Recovery",
    ]

    private func run(_ args: [String]) async throws {
        let result = try await ProcessRunner.run(diskutil, args)
        guard result.status == 0 else {
            let message = result.stderrText.isEmpty ? result.stdoutText : result.stderrText
            throw EngineError.diskutil(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func plist(_ args: [String]) async throws -> [String: Any] {
        let result = try await ProcessRunner.run(diskutil, args)
        guard result.status == 0,
              let object = try PropertyListSerialization.propertyList(from: result.stdout, format: nil)
                as? [String: Any]
        else {
            throw EngineError.unreadableOutput("diskutil \(args.joined(separator: " "))")
        }
        return object
    }
}
