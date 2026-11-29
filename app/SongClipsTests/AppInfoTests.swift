import Foundation
import Testing
@testable import SongClips

/// The app name, the version and the About window (issue #153).
@Suite("App info")
struct AppInfoTests {
    @Test func versionTextHasTheStageAndTheBuild() {
        #expect(AppInfo.versionText(version: "1.0", build: "1", stage: "beta") == "Version 1.0 beta (1)")
        #expect(AppInfo.versionText(version: "1.0", build: "1", stage: nil) == "Version 1.0 (1)")
        #expect(AppInfo.versionText(version: "1.0", build: "1", stage: "  ") == "Version 1.0 (1)")
        #expect(AppInfo.versionText(version: "2.1.3", build: "42", stage: "RC 2") == "Version 2.1.3 RC 2 (42)")
        #expect(AppInfo.versionText(version: "1.0", build: "", stage: "beta") == "Version 1.0 beta")
    }

    @Test func releaseStageReadsTextOnly() {
        #expect(AppInfo.releaseStage(from: "beta") == "beta")
        #expect(AppInfo.releaseStage(from: " beta\n") == "beta")
        #expect(AppInfo.releaseStage(from: "") == nil)
        #expect(AppInfo.releaseStage(from: nil) == nil)
        #expect(AppInfo.releaseStage(from: 1) == nil)
    }

    /// #185: the MIT license of GRDB needs its notice in each copy of the app.
    @Test func theAppBundleHasTheGRDBLicense() throws {
        let url = try #require(Bundle.main.url(forResource: "GRDB-LICENSE", withExtension: "txt"))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("Gwendal Roué"))
        #expect(text.contains("Permission is hereby granted, free of charge"))
    }

    /// The test host is the app, so these read the built Info.plist.
    @Test func theAppBundleHasTheNameAndAVersionMadeOfNumbers() {
        #expect(AppInfo.name == "Song Clips")
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == "Song Clips")
        #expect(Bundle.main.bundleIdentifier == "io.github.mintshows.SongClips", "Keeps the library, settings and keychain")
        // macOS and the App Store need numbers only; the stage goes in SCReleaseStage.
        #expect(AppInfo.version.wholeMatch(of: /\d+(\.\d+){0,2}/) != nil, "\(AppInfo.version)")
        #expect(AppInfo.build.wholeMatch(of: /\d+(\.\d+){0,2}/) != nil, "\(AppInfo.build)")
        #expect(AppInfo.versionText.hasPrefix("Version \(AppInfo.version)"))
        #expect(AppInfo.copyright.contains("Mint Shows"))
    }

    @Test func theWindowsHaveTheirOwnIDs() {
        let ids = [AppInfo.mainWindowID, AppInfo.clipWindowID, AppInfo.editorWindowID, AppInfo.aboutWindowID]
        #expect(Set(ids).count == ids.count)
    }

    @Test func theAboutWindowLinksToTheWebsite() {
        #expect(AppInfo.websiteURL.absoluteString == "https://mintshows.com")
    }
}
