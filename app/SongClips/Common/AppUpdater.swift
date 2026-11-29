import Foundation
import Observation
import Sparkle

/// Updates of the app with Sparkle (#176).
///
/// The app reads the feed of versions (`appcast.xml`) on the GitHub Pages site of the repository.
/// Each version in the feed points to a DMG in GitHub Releases and has an EdDSA signature. The
/// app installs an update only when the signature matches `SUPublicEDKey` in the Info.plist and
/// the new app has the same Developer ID. The private key is in the Keychain of the maintainer
/// and never in the repository. RELEASING.md says how to publish an update.
///
/// The updater runs only in Release builds. A Debug build has an ad hoc signature, so it cannot
/// install an update, and the tests must not use the network.
@MainActor @Observable
final class AppUpdater {
    static let shared = AppUpdater()

    /// The feed. Info.plist has the same address in `SUFeedURL`; a test checks that they agree.
    static let feedURL = URL(string: "https://mintshows.github.io/SocialSongClips/appcast.xml")!

    /// The updater runs in Release builds, and not in tests. A Debug build can turn it on with
    /// `-SCUpdaterEnabled YES` to see the menu and the Settings section.
    static var isEnabledHere: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false }
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "SCUpdaterEnabled")
        #else
        return true
        #endif
    }

    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// False while a check or an update runs, and in builds without the updater.
    private(set) var canCheckForUpdates = false

    /// Sparkle checks the feed once a day. Sparkle asks the user at the second launch, and Settings
    /// can change it.
    var automaticallyChecks = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    /// Sparkle downloads an update in the background and installs it when the app quits.
    var automaticallyDownloads = false {
        didSet { controller?.updater.automaticallyDownloadsUpdates = automaticallyDownloads }
    }

    init(enabled: Bool = AppUpdater.isEnabledHere) {
        guard enabled else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
        automaticallyDownloads = controller.updater.automaticallyDownloadsUpdates
        // Sparkle changes this value on the main thread.
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            MainActor.assumeIsolated { self?.canCheckForUpdates = updater.canCheckForUpdates }
        }
    }

    /// True when this build has the updater (a Release build).
    var isAvailable: Bool { controller != nil }

    /// The last time that Sparkle read the feed, or nil.
    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }

    /// Check for Updates… in the app menu and in Settings. Sparkle shows the result.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// The text for the last check in Settings.
    static func lastCheckText(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "Never" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}
