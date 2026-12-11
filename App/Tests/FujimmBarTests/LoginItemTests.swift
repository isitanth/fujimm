import ServiceManagement
import XCTest
@testable import FujimmBar

/// What Settings shows for "Open at login", for every SMAppService status and
/// every place the app can run from. The system is never asked here: the
/// mapping is a value (LoginItemRow), so a status that is hard to reach for
/// real (requiresApproval) is checked as surely as the common ones.
final class LoginItemTests: XCTestCase {

    // MARK: From /Applications

    func testEnabledIsOnAndSwitchable() {
        let row = LoginItemRow(status: .enabled, placement: .applications)

        XCTAssertTrue(row.isOn)
        XCTAssertTrue(row.isEnabled)
        XCTAssertNil(row.note)
        XCTAssertFalse(row.showsApprovalButton)
    }

    func testNotRegisteredIsOffAndSwitchable() {
        let row = LoginItemRow(status: .notRegistered, placement: .applications)

        XCTAssertFalse(row.isOn)
        XCTAssertTrue(row.isEnabled)
        XCTAssertNil(row.note)
        XCTAssertFalse(row.showsApprovalButton)
    }

    /// For mainApp, notFound is what a build the system has not seen yet
    /// reports, and an ad-hoc build is a new one after every rebuild. It is
    /// not an error, and turning the toggle on must stay possible.
    func testNotFoundIsOffAndSwitchableWithoutAnError() {
        let row = LoginItemRow(status: .notFound, placement: .applications)

        XCTAssertFalse(row.isOn)
        XCTAssertTrue(row.isEnabled)
        XCTAssertNil(row.note)
        XCTAssertFalse(row.noteIsError)
    }

    func testRequiresApprovalIsOffWithAButtonToSystemSettings() {
        let row = LoginItemRow(status: .requiresApproval, placement: .applications)

        XCTAssertFalse(row.isOn)
        XCTAssertTrue(row.isEnabled)
        XCTAssertTrue(row.showsApprovalButton)
        XCTAssertFalse(row.noteIsError)
        XCTAssertNotNil(row.note)
        XCTAssertTrue(row.note?.contains("Login Items") ?? false)
    }

    /// A failed register() or unregister() reads as one red line, and the
    /// toggle shows the state the system reports, not the one asked for.
    func testAThrownErrorIsOneLineAndTheToggleKeepsTheRealState() {
        let row = LoginItemRow(status: .notRegistered, placement: .applications, error: "Operation not permitted")

        XCTAssertFalse(row.isOn)
        XCTAssertTrue(row.isEnabled)
        XCTAssertEqual(row.note, "Operation not permitted")
        XCTAssertTrue(row.noteIsError)
    }

    func testAnErrorWinsOverTheApprovalNoteButKeepsTheButton() {
        let row = LoginItemRow(status: .requiresApproval, placement: .applications, error: "Failed")

        XCTAssertEqual(row.note, "Failed")
        XCTAssertTrue(row.noteIsError)
        XCTAssertTrue(row.showsApprovalButton)
    }

    /// Not read yet (Settings is drawing for the first time): nothing to
    /// switch until the system has answered.
    func testUnknownStatusIsOffAndNotSwitchable() {
        let row = LoginItemRow(status: nil, placement: .applications)

        XCTAssertFalse(row.isOn)
        XCTAssertFalse(row.isEnabled)
    }

    // MARK: From anywhere else

    func testOutsideApplicationsTheToggleIsDisabledWithOneLineSayingWhy() {
        for status: LoginItemStatus? in [nil, .enabled, .notRegistered, .notFound, .requiresApproval] {
            for placement: AppPlacement in [.elsewhere, .noBundle] {
                let row = LoginItemRow(status: status, placement: placement)

                XCTAssertFalse(row.isEnabled, "\(String(describing: status)) \(placement)")
                XCTAssertFalse(row.showsApprovalButton, "\(String(describing: status)) \(placement)")
                XCTAssertFalse(row.noteIsError, "\(String(describing: status)) \(placement)")
                XCTAssertTrue(row.note?.contains("Applications") ?? false, "\(String(describing: status)) \(placement)")
            }
        }
    }

    // MARK: From the system's status

    /// SMAppService.Status values are plain values: building one asks the
    /// system nothing.
    func testEverySystemStatusMaps() {
        XCTAssertEqual(LoginItemStatus(.enabled), .enabled)
        XCTAssertEqual(LoginItemStatus(.notRegistered), .notRegistered)
        XCTAssertEqual(LoginItemStatus(.notFound), .notFound)
        XCTAssertEqual(LoginItemStatus(.requiresApproval), .requiresApproval)
    }

    /// A status a later macOS adds reads as off and switchable, never as on:
    /// claiming the app opens at login when it may not is the worse mistake.
    func testAnUnknownFutureStatusReadsAsNotFound() throws {
        let future = try XCTUnwrap(SMAppService.Status(rawValue: 99))
        XCTAssertEqual(LoginItemStatus(future), .notFound)
    }

    // MARK: Placement

    func testPlacementFromTheBundlePath() {
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Applications/FujimmBar.app")), .applications)
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Applications/Utilities/FujimmBar.app")), .applications)
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Users/me/Fujimm/App/build/FujimmBar.app")), .elsewhere)
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Users/me/Downloads/FujimmBar.app")), .elsewhere)
        // ~/Applications is not /Applications.
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Users/me/Applications/FujimmBar.app")), .elsewhere)
        // `swift run`: the bundle is the build directory.
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Users/me/Fujimm/App/.build/debug")), .noBundle)
    }

    /// A path that only looks like it is in /Applications.
    func testPlacementIsNotFooledByASimilarPrefix() {
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/ApplicationsOld/FujimmBar.app")), .elsewhere)
        XCTAssertEqual(AppPlacement(bundleURL: URL(fileURLWithPath: "/Applications/../tmp/FujimmBar.app")), .elsewhere)
    }
}
