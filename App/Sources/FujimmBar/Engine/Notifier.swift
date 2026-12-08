import Foundation
import UserNotifications

/// Sends the app's notifications. BarStore posts Notice values here and never
/// touches UserNotifications itself.
@MainActor
protocol Notifying: AnyObject {
    func post(_ notice: Notice)
}

/// For a process with no app bundle (swift run, --probe, the test runner),
/// and for previews: sends nothing.
@MainActor
final class NullNotifier: Notifying {
    func post(_ notice: Notice) {}
}

/// The notifier this process can have.
@MainActor
enum Notifiers {
    /// A UserNotifier only inside an app bundle with a bundle identifier.
    /// Anywhere else `UNUserNotificationCenter.current()` raises
    /// NSInternalInconsistencyException ("bundleProxyForCurrentProcess is
    /// nil") and kills the process, so it must not even be called.
    static func makeForCurrentProcess() -> any Notifying {
        guard canNotify(bundleURL: Bundle.main.bundleURL, bundleIdentifier: Bundle.main.bundleIdentifier) else {
            return NullNotifier()
        }
        return UserNotifier()
    }

    nonisolated static func canNotify(bundleURL: URL, bundleIdentifier: String?) -> Bool {
        bundleURL.pathExtension == "app" && bundleIdentifier?.isEmpty == false
    }
}

/// UserNotifications, for the bundled app.
///
/// Swift 6: the framework's completion handlers run on a background queue,
/// and a completion closure written in a main-actor type traps at run time
/// (the compiler does not catch it). So only the async forms are used, the
/// delegate methods are nonisolated, and they hop to the main actor before
/// touching anything of the app's.
///
/// Authorization is asked the first time a notification would be sent, not
/// at launch. A refusal sends nothing, and the system asks nothing more. An
/// error from the authorization request is not a refusal and is logged as
/// an error (an ad-hoc signature can cause one).
@MainActor
final class UserNotifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
    /// A click on a notification.
    var onOpen: () -> Void = {}
    /// "Back up" on an insertion notification, with the card's volume UUID.
    var onBackUp: (String) -> Void = { _ in }

    /// Deliveries run one after another, so two notices at once (two cards)
    /// cannot both put the authorization question.
    private var queue: Task<Void, Never>?

    override init() {
        super.init()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // Registering categories asks nothing of the user.
        let backUp = UNNotificationAction(
            identifier: Notice.backUpAction, title: Notice.backUpActionTitle, options: []
        )
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Notice.backUpCategory, actions: [backUp], intentIdentifiers: []),
        ])
    }

    func post(_ notice: Notice) {
        let previous = queue
        queue = Task {
            await previous?.value
            await deliver(notice)
        }
    }

    private func deliver(_ notice: Notice) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            Log.notifications.notice("asking for authorization")
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                guard granted else {
                    Log.notifications.notice("authorization refused: nothing will be sent")
                    return
                }
                Log.notifications.notice("authorization granted")
            } catch {
                let ns = error as NSError
                Log.notifications.error("authorization failed (not a refusal): \(ns.domain, privacy: .public) \(ns.code) \(ns.localizedDescription, privacy: .public)")
                return
            }
        case .denied:
            Log.notifications.notice("not sent, notifications are off for FujimmBar: \(notice.title, privacy: .public)")
            return
        default:
            break
        }

        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        if let uuid = notice.backUpVolumeUUID {
            content.categoryIdentifier = Notice.backUpCategory
            content.userInfo = [Notice.volumeUUIDKey: uuid]
        }
        let request = UNNotificationRequest(identifier: notice.id, content: content, trigger: nil)
        do {
            try await center.add(request)
            Log.notifications.notice("sent \(notice.id, privacy: .public): \(notice.title, privacy: .public) · \(notice.body, privacy: .public)")
        } catch {
            let ns = error as NSError
            Log.notifications.error("could not send \(notice.id, privacy: .public): \(ns.domain, privacy: .public) \(ns.code) \(ns.localizedDescription, privacy: .public)")
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Banners even while the app is active: a menu bar app is "active"
    /// whenever its panel or Settings is in front.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        // Read here, as plain values, before leaving the delegate's queue.
        let action = response.actionIdentifier
        let uuid = response.notification.request.content.userInfo[Notice.volumeUUIDKey] as? String
        await MainActor.run {
            Log.notifications.notice("clicked: \(action, privacy: .public) \(uuid ?? "-", privacy: .public)")
            switch action {
            case Notice.backUpAction:
                if let uuid { onBackUp(uuid) }
            case UNNotificationDefaultActionIdentifier:
                onOpen()
            default:
                break
            }
        }
    }
}
