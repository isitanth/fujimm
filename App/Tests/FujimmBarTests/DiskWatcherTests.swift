import DiskArbitration
import XCTest
@testable import FujimmBar

/// The pure parts of DiskWatcher: reading a DiskArbitration description, the
/// test that decides whether a callback is worth a refresh, and the debouncer
/// that turns a burst of callbacks into one refresh. The session itself needs
/// real disks and is checked live (docs/menubar-app.md, "Status").
final class DiskWatcherTests: XCTestCase {

    private func description(
        removable: Bool? = nil,
        ejectable: Bool? = nil,
        internal: Bool? = nil,
        uuid: String? = nil,
        path: String? = nil,
        name: String? = nil,
        deviceProtocol: String? = nil
    ) -> [String: Any] {
        var d: [String: Any] = [:]
        if let removable { d[kDADiskDescriptionMediaRemovableKey as String] = removable }
        if let ejectable { d[kDADiskDescriptionMediaEjectableKey as String] = ejectable }
        if let `internal` { d[kDADiskDescriptionDeviceInternalKey as String] = `internal` }
        if let uuid { d[kDADiskDescriptionVolumeUUIDKey as String] = CFUUIDCreateFromString(nil, uuid as CFString) as Any }
        if let path { d[kDADiskDescriptionVolumePathKey as String] = URL(fileURLWithPath: path, isDirectory: true) }
        if let name { d[kDADiskDescriptionVolumeNameKey as String] = name }
        if let deviceProtocol { d[kDADiskDescriptionDeviceProtocolKey as String] = deviceProtocol }
        return d
    }

    // MARK: Reading a description

    func testReadsTheVolumeUUIDPathAndName() {
        let uuid = "6A3B1F7E-2C4D-4E5F-8A9B-0C1D2E3F4A5B"
        let snapshot = DiskSnapshot(bsdName: "disk6s1", description: description(
            removable: true, internal: true, uuid: uuid, path: "/Volumes/Untitled", name: "Untitled",
            deviceProtocol: "Secure Digital"
        ))

        XCTAssertEqual(snapshot.bsdName, "disk6s1")
        XCTAssertEqual(snapshot.volumeUUID, uuid)
        XCTAssertEqual(snapshot.volumePath, "/Volumes/Untitled")
        XCTAssertEqual(snapshot.volumeName, "Untitled")
        XCTAssertEqual(snapshot.deviceProtocol, "Secure Digital")
    }

    /// Some descriptions carry the UUID as a string rather than a CFUUID.
    func testReadsAVolumeUUIDGivenAsAString() {
        let uuid = "6A3B1F7E-2C4D-4E5F-8A9B-0C1D2E3F4A5B"
        let snapshot = DiskSnapshot(bsdName: "disk6s1", description: [kDADiskDescriptionVolumeUUIDKey as String: uuid])
        XCTAssertEqual(snapshot.volumeUUID, uuid)
    }

    /// An unmounted volume has no path; a whole disk has no volume UUID.
    func testMissingKeysStayNil() {
        let snapshot = DiskSnapshot(bsdName: "disk6", description: description(removable: true))

        XCTAssertNil(snapshot.volumeUUID)
        XCTAssertNil(snapshot.volumePath)
        XCTAssertNil(snapshot.volumeName)
    }

    // MARK: Worth a refresh

    /// The built-in SD slot reports internal: removable is what catches it.
    func testTheBuiltInSDSlotIsRelevant() {
        let snapshot = DiskSnapshot(bsdName: "disk6s1", description: description(removable: true, internal: true))
        XCTAssertTrue(snapshot.isRelevant)
    }

    func testAnExternalDiskIsRelevant() {
        let snapshot = DiskSnapshot(bsdName: "disk8s2", description: description(removable: false, internal: false))
        XCTAssertTrue(snapshot.isRelevant)
    }

    func testAnEjectableDiskIsRelevant() {
        let snapshot = DiskSnapshot(bsdName: "disk9", description: description(ejectable: true, internal: true))
        XCTAssertTrue(snapshot.isRelevant)
    }

    /// The internal SSD and its APFS volumes: fixed, internal, never on the
    /// panel, so they cost no refresh.
    func testAnInternalFixedDiskIsIgnored() {
        let snapshot = DiskSnapshot(bsdName: "disk3s1", description: description(
            removable: false, ejectable: false, internal: true
        ))
        XCTAssertFalse(snapshot.isRelevant)
    }

    /// When DiskArbitration says nothing, assume it matters: an extra refresh
    /// is cheap, a missed card is not.
    func testNoDescriptionIsRelevant() {
        XCTAssertTrue(DiskSnapshot(bsdName: "disk7", description: nil).isRelevant)
        XCTAssertTrue(DiskSnapshot(bsdName: "disk7", description: [:]).isRelevant)
    }

    /// autofs and network volumes have no BSD name: not a block device, so
    /// never a card, whatever else the description lacks.
    func testAVolumeWithoutABSDNameIsIgnored() {
        XCTAssertFalse(DiskSnapshot(bsdName: nil, description: nil).isRelevant)
        XCTAssertFalse(DiskSnapshot(bsdName: nil, description: description(removable: true)).isRelevant)
    }

    func testTraitsForTheLog() {
        let sd = DiskSnapshot(bsdName: "disk6s1", description: description(
            removable: true, ejectable: true, internal: true, deviceProtocol: "Secure Digital"
        ))
        XCTAssertEqual(sd.traits, "removable ejectable internal Secure Digital")
        XCTAssertEqual(DiskSnapshot(bsdName: "disk7", description: nil).traits, "no-device-keys")
    }

    // MARK: The disks attached now

    /// macOS gives a name again once it is free: what tells a card from the
    /// next one is that the first has left.
    func testADiskThatTakesANameAgainIsAnotherArrival() throws {
        let card = DiskSnapshot(bsdName: "disk6s1", description: description(uuid: "6A3B1F7E-2C4D-4E5F-8A9B-0C1D2E3F4A5B"))
        var disks = AttachedDisks()
        XCTAssertNil(disks.arrival(of: "disk6s1"))

        disks.update(.appeared, card)
        let first = try XCTUnwrap(disks.arrival(of: "disk6s1"))
        disks.update(.changed, card) // mounted, unmounted, renamed
        XCTAssertEqual(disks.arrival(of: "disk6s1"), first)

        disks.update(.disappeared, card)
        XCTAssertNil(disks.arrival(of: "disk6s1"))
        XCTAssertTrue(disks.snapshots.isEmpty)

        disks.update(.appeared, card)
        XCTAssertNotEqual(disks.arrival(of: "disk6s1"), first)
        XCTAssertEqual(disks.snapshots["disk6s1"], card)
        XCTAssertNil(disks.arrival(of: "disk7s1"), "names are counted apart")
    }

    // MARK: Debouncer

    /// A burst — the replay at launch, or the whole disk, its partition and
    /// the mount of one insertion — is one call, after the burst.
    @MainActor
    func testABurstIsOneCall() async throws {
        var calls = 0
        let debouncer = Debouncer(quiet: .milliseconds(40)) { calls += 1 }

        for _ in 0..<5 {
            debouncer.poke()
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(calls, 0, "nothing before the burst is over")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(calls, 1)

        debouncer.poke()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(calls, 2, "a later poke is a new call")
    }

    @MainActor
    func testCancelDropsAPendingCall() async throws {
        var calls = 0
        let debouncer = Debouncer(quiet: .milliseconds(40)) { calls += 1 }

        debouncer.poke()
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(calls, 0)
    }
}
