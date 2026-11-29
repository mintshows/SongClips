import Foundation

/// Where the app finds yt-dlp and deno (#28).
///
/// The app bundles both tools in Contents/Helpers (tools/fetch-helpers.sh). yt-dlp must update
/// itself often, because YouTube changes often. A signed app cannot change its own files, so
/// the app runs a copy of yt-dlp in Application Support/tools and updates that copy. deno runs
/// from the app. A Debug build without the bundled tools uses the Homebrew tools.
struct HelperTools: Sendable {
    /// Contents/Helpers of the app.
    var bundled: URL?
    /// The version of the bundled yt-dlp, from helper-versions.txt.
    var bundledVersion: String?
    /// Application Support/tools.
    var folder: URL
    /// Folders to search when the app has no bundled tool.
    var fallbackPaths = ProcessRunner.searchPaths

    static var app: HelperTools {
        let versions = Bundle.main.url(forResource: "helper-versions", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return HelperTools(bundled: Bundle.main.bundleURL.appending(path: "Contents/Helpers", directoryHint: .isDirectory),
                           bundledVersion: versions.flatMap { version(of: "yt-dlp", in: $0) },
                           folder: AppInfo.supportFolder.appending(path: "tools", directoryHint: .isDirectory))
    }

    /// The copy that updates itself.
    var updatableYTDLP: URL { folder.appending(path: "yt-dlp") }
    /// The version of the copy in Application Support, written after each copy or update.
    var versionFile: URL { folder.appending(path: "yt-dlp.version") }

    // MARK: Finding the tools

    /// The yt-dlp to run. The bundled one is copied to Application Support first, when that
    /// folder has no copy or an older one.
    func ytDLP() throws -> String {
        if let source = bundledTool("yt-dlp") {
            let installed = try? String(contentsOf: versionFile, encoding: .utf8)
            let copyIsCurrent = FileManager.default.isExecutableFile(atPath: updatableYTDLP.path)
                && !Self.isNewer(bundledVersion, than: installed)
            if !copyIsCurrent { try install(source) }
            return updatableYTDLP.path
        }
        if let path = fallback("yt-dlp") { return path }
        throw EngineError(message: "The app cannot find yt-dlp. Install the app again.")
    }

    /// The JavaScript runtime for yt-dlp, when there is one.
    func deno() -> String? {
        bundledTool("deno")?.path ?? fallback("deno")
    }

    /// yt-dlp and the arguments that come before all others: no config files, and the JavaScript runtime.
    func ytDLPCommand() throws -> (tool: String, arguments: [String]) {
        let tool = try ytDLP()
        return (tool, Self.ytDLPArguments(deno: deno()))
    }

    /// The first arguments of every yt-dlp run (#189). `--ignore-config` stops yt-dlp from reading
    /// the user's yt-dlp config files, which can add `--exec`, read browser cookies or change the
    /// update source.
    static let noConfig = "--ignore-config"

    static func ytDLPArguments(deno: String?) -> [String] {
        [noConfig] + (deno.map { ["--js-runtimes", "deno:\($0)"] } ?? [])
    }

    /// True when the app runs its own copy of yt-dlp, which can update itself.
    var canUpdate: Bool { bundledTool("yt-dlp") != nil }

    private func bundledTool(_ name: String) -> URL? {
        guard let file = bundled?.appending(path: name), FileManager.default.isExecutableFile(atPath: file.path) else { return nil }
        return file
    }

    private func fallback(_ name: String) -> String? {
        fallbackPaths.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Copies the bundled yt-dlp to Application Support. A temporary name and a rename make
    /// sure that a second search at the same time never runs a half-copied file.
    private func install(_ source: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appending(path: "yt-dlp.\(UUID().uuidString)")
        try FileManager.default.copyItem(at: source, to: temporary)
        guard rename(temporary.path, updatableYTDLP.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw EngineError(message: "The app cannot install yt-dlp in \(folder.path).")
        }
        try (bundledVersion ?? "").write(to: versionFile, atomically: true, encoding: .utf8)
    }

    // MARK: Updates

    /// The version of the yt-dlp that the app runs, for example "2026.11.23".
    func ytDLPVersion() async throws -> String {
        let tool = try ytDLP()
        let output = try await ProcessRunner.run(tool, [Self.noConfig, "--version"])
        return String(decoding: output.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs `yt-dlp -U` on the copy in Application Support. Returns the version after the update.
    @discardableResult
    func updateYTDLP() async throws -> String {
        guard canUpdate else {
            throw EngineError(message: "This build uses a yt-dlp from outside the app. Update it there, for example with: brew upgrade yt-dlp")
        }
        let tool = try ytDLP()
        do {
            _ = try await ProcessRunner.run(tool, [Self.noConfig, "-U", "--no-warnings"], mergeOutput: true)
        } catch let failure as ProcessFailure where failure.status == 100 {
            // yt-dlp ends with code 100 after it replaced itself.
        } catch let failure as ProcessFailure {
            throw EngineError(message: "The yt-dlp update failed: \(YTDLPClient.plainError(failure.localizedDescription))")
        }
        let version = try await ytDLPVersion()
        try version.write(to: versionFile, atomically: true, encoding: .utf8)
        return version
    }

    static let lastCheckKey = "helperToolsLastUpdateCheck"

    /// At launch: copies the bundled yt-dlp to Application Support when it is newer than the
    /// copy there, then updates yt-dlp when the last check is a day old. It runs in the
    /// background. Not in tests: a test run must not change the tools or use the network.
    static func prepareAtLaunch(defaults: UserDefaults = .standard, now: Date = .now) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        let update = isDue(last: defaults.object(forKey: lastCheckKey) as? Date, now: now)
        if update { defaults.set(now, forKey: lastCheckKey) }
        let tools = HelperTools.app
        Task.detached(priority: .utility) { await tools.prepare(update: update) }
    }

    /// Copies a newer bundled yt-dlp, then updates it when `update` is true.
    func prepare(update: Bool) async {
        _ = try? ytDLP()
        if update && canUpdate { _ = try? await updateYTDLP() }
    }

    static func isDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= 24 * 60 * 60
    }

    /// The status line in Settings, from the date of the last update check. No network: the
    /// daily check at launch runs `yt-dlp -U`, so a check today or yesterday means up to date.
    static func updateStatus(lastCheck: Date?, now: Date, canUpdate: Bool, calendar: Calendar = .current) -> String {
        guard canUpdate else { return "Updated outside the app" }
        guard let lastCheck else { return "Not checked yet" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastCheck),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "Up to date · checked today"
        case 1: return "Up to date · checked yesterday"
        default: return "Checked \(days) days ago"
        }
    }

    // MARK: Texts in Settings

    /// The Download Tools rows keep the tool names: "yt-dlp 2026.11.23", or "yt-dlp …" while
    /// the version loads.
    static func downloaderText(version: String?) -> String {
        "yt-dlp \(version ?? "…")"
    }

    static func helperText(denoFound: Bool) -> String {
        denoFound ? "deno" : "Not installed"
    }

    /// The line under the YouTube helper row when there is no deno. A build with bundled tools
    /// (`canUpdate`) lost its copy; a build without them looks in the Homebrew folders.
    static func denoMissingText(canUpdate: Bool) -> String {
        "Without deno, some YouTube downloads can fail. "
            + (canUpdate ? "Install the app again to get it back." : "Install it with: brew install deno")
    }

    static func toolsFooter(canUpdate: Bool) -> String {
        canUpdate
            ? "yt-dlp finds and downloads the YouTube audio, and uses deno for some videos. YouTube changes often, so the app updates yt-dlp once a day."
            : "This build uses the yt-dlp of Homebrew, which uses deno for some YouTube downloads. Update it with: brew upgrade yt-dlp"
    }

    // MARK: Versions

    /// "yt-dlp 2026.11.23\ndeno 2.9.8" -> "2026.11.23" for "yt-dlp".
    static func version(of tool: String, in text: String) -> String? {
        text.split(separator: "\n").lazy
            .map { $0.split(separator: " ", maxSplits: 1).map(String.init) }
            .first { $0.count == 2 && $0[0] == tool }?[1]
            .trimmingCharacters(in: .whitespaces)
    }

    /// Compares yt-dlp versions part by part: "2026.11.23" is newer than "2026.9.30", and
    /// "2026.11.23.1" is newer than "2026.11.23". A missing installed version counts as older.
    static func isNewer(_ candidate: String?, than installed: String?) -> Bool {
        guard let candidate else { return false }
        guard let installed, !installed.isEmpty else { return true }
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = installed.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
