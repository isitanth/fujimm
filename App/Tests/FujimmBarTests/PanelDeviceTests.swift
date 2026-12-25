import XCTest
@testable import FujimmBar

/// What a volume's tile says in each zone, and what is asked before a card is
/// ejected.
final class PanelDeviceTests: XCTestCase {

    private func volume(
        _ name: String = "Untitled", mounted: Bool, bus: String? = "Secure Digital",
        size: Int64 = 128_000_000_000, free: Int64? = nil
    ) -> RemovableDevice {
        RemovableDevice(
            identifier: "disk4s1", name: name, mountPoint: mounted ? "/Volumes/\(name)" : nil,
            totalSize: size, busProtocol: bus, freeSpace: free
        )
    }

    private func card(
        saved: Int = 0, toCopy: Int = 0, leftovers: Leftovers = Leftovers(), state: BackupState? = nil
    ) -> CardItem {
        let figures = CardFigures(saved: saved, toCopy: toCopy, bytesToCopy: 0, leftovers: leftovers)
        return CardItem(
            info: CardInfo(
                path: "/Volumes/Untitled", name: "Untitled", fujifilm: true,
                dcim: "/Volumes/Untitled/DCIM", capacity: 128_000_000_000, free: 106_000_000_000
            ),
            device: volume(mounted: true), state: state ?? BackupState(figures: figures), days: [], figures: figures
        )
    }

    // MARK: Identity and zone

    /// The tile travels because it is the same item before and after.
    func testACardKeepsItsIdentityThroughAnUnmount() {
        let mounted = PanelDevice(card: card(saved: 1))
        let unmounted = PanelDevice(volume: volume(mounted: false), role: .card, lastCard: card(saved: 1))

        XCTAssertEqual(mounted.id, unmounted.id)
        XCTAssertEqual(mounted.zone, .mounted)
        XCTAssertEqual(unmounted.zone, .unmounted)
    }

    /// Whatever kind of volume it is.
    func testAVolumeIsInTheZoneOfItsOwnState() {
        for role: VolumeRole in [.card, .notACard, .unknown] {
            XCTAssertEqual(PanelDevice(volume: volume(mounted: true), role: role).zone, .mounted)
            XCTAssertEqual(PanelDevice(volume: volume(mounted: false), role: role).zone, .unmounted)
        }
    }

    func testOnlyACardWaitingToBeMountedKeepsWhatWasSaidOfIt() {
        let last = card(saved: 101, toCopy: 144)

        XCTAssertNotNil(PanelDevice(volume: volume(mounted: false), role: .card, lastCard: last).card)
        XCTAssertNil(PanelDevice(volume: volume(mounted: false), role: .notACard, lastCard: last).card)
        XCTAssertNil(PanelDevice(volume: volume(mounted: true), role: .notACard, lastCard: last).card)
    }

    // MARK: Words

    func testTheLineUnderAMountedVolume() {
        XCTAssertEqual(PanelDevice(card: card()).subtitle(isBackupDisk: false), "Fujifilm card · 22 of 128 GB")

        let disk = PanelDevice(
            volume: volume("Samsung T7", mounted: true, bus: "USB", size: 1_000_000_000_000, free: 612_000_000_000),
            role: .notACard
        )
        XCTAssertEqual(disk.subtitle(isBackupDisk: true), "Backup disk · 612 GB free")
        XCTAssertEqual(disk.subtitle(isBackupDisk: false), "USB · 388 GB of 1 TB")
    }

    func testTheLineUnderAnUnmountedVolume() {
        let known = PanelDevice(volume: volume(mounted: false), role: .card, lastCard: card(saved: 101, toCopy: 144))
        XCTAssertEqual(known.subtitle(isBackupDisk: false), "Card · \(Fmt.percent(41)) saved")

        let new = PanelDevice(volume: volume(mounted: false), role: .card)
        XCTAssertEqual(new.subtitle(isBackupDisk: false), "Card · 128 GB")

        let disk = PanelDevice(volume: volume("Samsung T7", mounted: false, bus: "USB"), role: .unknown)
        XCTAssertEqual(disk.subtitle(isBackupDisk: true), "Backup disk · 128 GB")
        XCTAssertEqual(disk.subtitle(isBackupDisk: false), "USB · 128 GB")
    }

    /// The zone is not the only sign of a volume's state.
    func testTheSymbolIsFilledOnlyWhileMounted() {
        XCTAssertEqual(PanelDevice(card: card()).symbol, "sdcard.fill")
        XCTAssertEqual(PanelDevice(volume: volume(mounted: false), role: .card).symbol, "sdcard")
        XCTAssertEqual(PanelDevice(volume: volume(mounted: true, bus: "USB"), role: .notACard).symbol, "externaldrive.fill")
        XCTAssertEqual(PanelDevice(volume: volume(mounted: false, bus: "USB"), role: .unknown).symbol, "externaldrive")
    }

    func testAVolumeInUseSaysByWhat() {
        XCTAssertEqual(
            DiskOperation.unmount.problem(
                "Volume Untitled on disk4s1 failed to unmount: dissented by PID 437 (/System/Applications/Photos.app/Contents/MacOS/Photos)\nDissenter parent PPID 1 (/sbin/launchd)"
            ),
            "Not unmounted: in use by Photos"
        )
        XCTAssertEqual(
            DiskOperation.eject.problem("dissented by PID 88 (/usr/bin/rsync)"), "Not ejected: in use by rsync"
        )
        XCTAssertEqual(DiskOperation.mount.problem("Volume on disk4s1 failed to mount"), "Not mounted: Volume on disk4s1 failed to mount")
    }

    // MARK: Ejecting

    func testACardThatIsAllInTheBackupIsEjectedWithoutAQuestion() {
        XCTAssertNil(EjectQuestion(PanelDevice(card: card(saved: 245))))
        XCTAssertNil(EjectQuestion(PanelDevice(card: card())), "an empty card")
        XCTAssertNil(EjectQuestion(PanelDevice(volume: volume(mounted: false), role: .card, lastCard: card(saved: 245))))
    }

    func testAnythingButACardIsEjectedWithoutAQuestion() {
        XCTAssertNil(EjectQuestion(PanelDevice(volume: volume(mounted: true), role: .notACard)))
        XCTAssertNil(EjectQuestion(PanelDevice(volume: volume(mounted: false), role: .unknown)))
    }

    /// Unmounting a card does not make it safe: the question is the same in
    /// both zones.
    func testFilesLeftToCopyAreAskedAboutInBothZones() {
        let item = card(saved: 101, toCopy: 144)
        for device in [
            PanelDevice(card: item),
            PanelDevice(volume: volume(mounted: false), role: .card, lastCard: item),
        ] {
            XCTAssertEqual(EjectQuestion(device)?.title, "“Untitled” holds files that are not backed up.")
            XCTAssertEqual(EjectQuestion(device)?.remedy, .backUp)
        }
    }

    func testFilesFujimmDoesNotCopyAreAskedAboutToo() throws {
        let item = card(saved: 245, leftovers: Leftovers(extensions: ["CR3": 3]))
        let question = try XCTUnwrap(EjectQuestion(PanelDevice(card: item)))

        XCTAssertEqual(question.title, "“Untitled” still holds 3 files.")
        XCTAssertTrue(question.detail.hasPrefix("fujimm does not copy these .CR3 files. "))
        XCTAssertEqual(question.remedy, .showInFinder, "fujimm cannot back them up")
    }

    /// A check in progress does not hide what the last one found.
    func testACardBeingCheckedIsWhatItWasBefore() {
        XCTAssertNil(EjectQuestion(PanelDevice(card: card(saved: 245, state: .checking))))
        XCTAssertNotNil(EjectQuestion(PanelDevice(card: card(saved: 101, toCopy: 144, state: .checking))))

        var never = card(state: .checking)
        never.figures = nil
        XCTAssertEqual(EjectQuestion(PanelDevice(card: never))?.title, "“Untitled” has not been compared with the backup.")
    }
}
