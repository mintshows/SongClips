import Foundation
import Testing
@testable import SongClips

/// Updates of the app with Sparkle (#176). The tests never start the updater and never use the network.
@MainActor @Suite("App updates")
struct AppUpdaterTests {
    @Test func theUpdaterDoesNotRunInTests() {
        #expect(!AppUpdater.isEnabledHere)
        #expect(!AppUpdater.shared.isAvailable)
        #expect(!AppUpdater.shared.canCheckForUpdates)
        #expect(AppUpdater.shared.lastCheck == nil)
    }

    @Test func aDisabledUpdaterDoesNothing() {
        let updater = AppUpdater(enabled: false)
        updater.checkForUpdates()
        updater.automaticallyChecks = true
        #expect(!updater.isAvailable)
        #expect(!updater.canCheckForUpdates)
    }

    /// The test host is the app, so this reads the built Info.plist.
    @Test func theAppHasTheFeedAndThePublicKey() throws {
        let feed = try #require(Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String)
        #expect(feed == AppUpdater.feedURL.absoluteString)
        #expect(feed.hasPrefix("https://"))
        let key = try #require(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        // An Ed25519 public key is 32 bytes.
        #expect(Data(base64Encoded: key)?.count == 32)
    }

    @Test func lastCheckText() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(AppUpdater.lastCheckText(nil, now: now) == "Never")
        #expect(AppUpdater.lastCheckText(now.addingTimeInterval(-2 * 3600), now: now) == "2 hours ago")
        #expect(AppUpdater.lastCheckText(now.addingTimeInterval(-86_400), now: now) == "yesterday")
    }
}
