import AppKit
import UserNotifications

extension Notification.Name {
    /// Opens a clip in the Library. The object is the clip ID (Int64).
    static let showClipInLibrary = Notification.Name("SongClips.showClipInLibrary")
}

/// Tells the user that a clip is done or failed when the app is not in front (issue #69).
/// A click on the notification opens the clip in the Library.
@MainActor
enum RenderNotifications {
    nonisolated static let clipIdKey = "clipId"

    /// True in unit test runs: the tests must not ask for notifications.
    private static var isTesting: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Asks for the permission one time, when the first clip starts.
    static func requestPermission() {
        guard !isTesting else { return }
        // The handler runs on a background queue, so it is @Sendable (not on the main actor).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    static func send(_ job: RenderJob) {
        guard !isTesting, !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        if let id = job.clipId {
            content.title = "The clip is ready"
            content.body = "\(job.artist) – \(job.title)"
            content.userInfo = [clipIdKey: id]
            content.sound = .default
        } else {
            content.title = "The clip was not made"
            content.body = "\(job.artist) – \(job.title): \(job.errorMessage ?? "")"
        }
        let request = UNNotificationRequest(identifier: job.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Receives the clicks on the notifications.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The handler of the Services menu item. NSApp keeps only a weak reference.
    private let services = SongClipsServices()

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
        #if DEBUG
        // Test hook: -SCAppearance dark|light shows the app in that mode (issue #74).
        switch UserDefaults.standard.string(forKey: "SCAppearance") {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        #endif
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo[RenderNotifications.clipIdKey] as? Int64
        await MainActor.run {
            NSApp.activate()
            if let id { NotificationCenter.default.post(name: .showClipInLibrary, object: id) }
        }
    }
}
