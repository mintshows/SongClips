import SwiftUI
import UIKit
import UserNotifications

/// Tells you that a clip is done or failed when the app is not in front (#213), as on the Mac
/// (issue #69). A tap on the notification opens the clip in the Library.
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
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    static func send(_ job: RenderJob) {
        guard !isTesting, UIApplication.shared.applicationState != .active else { return }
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

/// Asks iOS for time to finish a clip after you leave the app. iOS gives a short time only, so
/// a long clip can still stop: then the job fails and you can make it again.
@MainActor
enum BackgroundRender {
    static func keepRunning<T>(_ name: String, _ work: () async throws -> T) async throws -> T {
        let task = UIApplication.shared.beginBackgroundTask(withName: "Make clip: \(name)")
        defer { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
        return try await work()
    }
}

/// Receives the taps on the notifications, and shows the notifications while the app is in front.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo[RenderNotifications.clipIdKey] as? Int64
        await MainActor.run {
            if let id { NotificationCenter.default.post(name: .showClipInLibrary, object: id) }
        }
    }
}
