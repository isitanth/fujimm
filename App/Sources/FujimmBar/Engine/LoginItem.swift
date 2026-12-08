import Foundation
import ServiceManagement

/// Whether FujimmBar opens at login, in the system's own terms
/// (`SMAppService.Status`), so the mapping to what Settings shows can be
/// tested without the system.
enum LoginItemStatus: Hashable, Sendable {
    case enabled
    case notRegistered
    /// For `mainApp`, not an error: a build the system has not seen yet
    /// reports it, and an ad-hoc signed build is a new one after every rebuild.
    case notFound
    /// Registered, but the user has to allow it in System Settings.
    case requiresApproval

    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .notRegistered: self = .notRegistered
        case .requiresApproval: self = .requiresApproval
        case .notFound: self = .notFound
        @unknown default: self = .notFound
        }
    }
}

/// Where the running copy of the app lives. Registering a login item from
/// anywhere but /Applications breaks as soon as the bundle moves (App/build is
/// rebuilt from scratch, Downloads gets emptied), so only that copy may.
enum AppPlacement: Hashable, Sendable {
    case applications
    /// An app bundle, somewhere other than /Applications.
    case elsewhere
    /// No bundle at all: `swift run`.
    case noBundle

    init(bundleURL: URL) {
        guard bundleURL.pathExtension == "app" else {
            self = .noBundle
            return
        }
        let path = bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        self = path.hasPrefix("/Applications/") ? .applications : .elsewhere
    }

    static var current: AppPlacement { AppPlacement(bundleURL: Bundle.main.bundleURL) }
}

/// `SMAppService.mainApp`, the app itself as its own login item: no helper,
/// no LaunchAgent plist (decision 2 in docs/menubar-app.md).
@MainActor
enum LoginItem {
    /// The registration state, read from the system every time: a stored
    /// Bool would go stale the moment the user changes it in System Settings.
    /// Nil when this copy cannot register, so nothing asks the system about a
    /// bundle that is not the one that would open at login.
    static func currentStatus() -> LoginItemStatus? {
        guard AppPlacement.current == .applications else { return nil }
        let status = LoginItemStatus(SMAppService.mainApp.status)
        Log.login.notice("status \(String(describing: status), privacy: .public)")
        return status
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard AppPlacement.current == .applications else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            Log.login.notice("\(enabled ? "register" : "unregister", privacy: .public): ok")
        } catch {
            Log.login.error("\(enabled ? "register" : "unregister", privacy: .public) failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
