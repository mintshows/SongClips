import AVFoundation
import Foundation
import Testing
@testable import SongClips

/// The bundled tools (#28). The tests use small shell scripts in place of yt-dlp and deno, so
/// no test runs the real tools or uses the network.
@Suite("Helper tools")
struct HelperToolsTests {
    struct Folders {
        let root = FileManager.default.temporaryDirectory.appending(path: "HelperToolsTests-\(UUID().uuidString)")
        var bundled: URL { root.appending(path: "App.app/Contents/Helpers") }
        var support: URL { root.appending(path: "support/tools") }
        var homebrew: URL { root.appending(path: "homebrew/bin") }

        init() throws {
            for folder in [bundled, homebrew] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        /// A small script that prints its name.
        func tool(_ name: String, in folder: URL, says text: String = "") throws {
            let file = folder.appending(path: name)
            try "#!/bin/sh\necho \(text.isEmpty ? name : text)\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }

        func tools(bundledVersion: String? = "2026.11.23") -> HelperTools {
            HelperTools(bundled: bundled, bundledVersion: bundledVersion, folder: support, fallbackPaths: [homebrew.path],
                        checksums: ChecksumFile(folder: support))
        }
    }

    @Test func theBundledYTDLPIsCopiedToApplicationSupportOnce() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled, says: "bundled")
        let tools = folders.tools()

        let path = try tools.ytDLP()

        #expect(path == folders.support.appending(path: "yt-dlp").path)
        #expect(FileManager.default.isExecutableFile(atPath: path))
        #expect(try String(contentsOf: tools.versionFile, encoding: .utf8) == "2026.11.23")
        #expect(tools.canUpdate)

        // An update changes the copy and keeps its checksum. The next call keeps the copy.
        try folders.tool("yt-dlp", in: folders.support, says: "updated")
        try "2026.12.24".write(to: tools.versionFile, atomically: true, encoding: .utf8)
        try tools.recordChecksum()
        _ = try tools.ytDLP()
        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("updated"))
    }

    /// #193: another program changes the copy in Application Support. The app does not run it,
    /// and copies the bundled yt-dlp again.
    @Test func aChangedCopyIsReplacedWithTheBundledYTDLP() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled, says: "bundled")
        let tools = folders.tools()
        _ = try tools.ytDLP()
        #expect(tools.copyIsUnchanged)

        try folders.tool("yt-dlp", in: folders.support, says: "changed")
        #expect(!tools.copyIsUnchanged)

        _ = try tools.ytDLP()
        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("bundled"))
        #expect(tools.copyIsUnchanged)
    }

    /// A copy with no checksum (for example from an older version of the app) is replaced one time.
    @Test func aCopyWithoutAChecksumIsReplaced() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled, says: "bundled")
        try FileManager.default.createDirectory(at: folders.support, withIntermediateDirectories: true)
        try folders.tool("yt-dlp", in: folders.support, says: "old")
        let tools = folders.tools()
        try "2026.11.23".write(to: tools.versionFile, atomically: true, encoding: .utf8)

        _ = try tools.ytDLP()

        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("bundled"))
        #expect(tools.copyIsUnchanged)
    }

    /// After `yt-dlp -U` replaces itself, the app keeps the checksum of the new copy and runs it.
    @Test func anUpdateKeepsTheChecksumOfTheNewCopy() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        // A fake yt-dlp: -U writes a new version over itself and ends with code 100.
        let updater = """
        #!/bin/sh
        if [ "$2" = "-U" ]; then
          printf '#!/bin/sh\necho 2026.12.24\n' > "$0.new" && chmod 755 "$0.new" && mv "$0.new" "$0"
          exit 100
        fi
        echo 2026.11.23
        """
        let file = folders.bundled.appending(path: "yt-dlp")
        try updater.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let tools = folders.tools()

        let version = try await tools.updateYTDLP()

        #expect(version == "2026.12.24")
        #expect(tools.copyIsUnchanged)
        _ = try tools.ytDLP()
        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("2026.12.24"), "The update stays")
    }

    @Test func theChecksumIsTheSHA256OfTheFile() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let file = folders.root.appending(path: "abc")
        try Data("abc".utf8).write(to: file)
        #expect(HelperTools.sha256(of: file) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(HelperTools.sha256(of: folders.root.appending(path: "missing")) == nil)
    }

    /// #193: a Debug build adds the Homebrew folders and the PATH of the app. (A Release build
    /// uses only `systemPaths`; the tests run a Debug build.)
    @Test func theToolPathHasTheSystemFolders() {
        let path = ProcessRunner.path(inherited: "/somewhere/bin").split(separator: ":").map(String.init)
        for folder in ["/usr/bin", "/bin"] { #expect(path.contains(folder)) }
        #expect(ProcessRunner.systemPaths == ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])
    }

    @Test func aNewerBundledYTDLPReplacesAnOlderCopy() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled, says: "bundled")
        try FileManager.default.createDirectory(at: folders.support, withIntermediateDirectories: true)
        try folders.tool("yt-dlp", in: folders.support, says: "old")
        let tools = folders.tools(bundledVersion: "2027.1.5")
        try "2026.11.23".write(to: tools.versionFile, atomically: true, encoding: .utf8)

        _ = try tools.ytDLP()

        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("bundled"))
        #expect(try String(contentsOf: tools.versionFile, encoding: .utf8) == "2027.1.5")
    }

    @Test func theLaunchStepCopiesANewerBundledYTDLP() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled, says: "bundled")
        try FileManager.default.createDirectory(at: folders.support, withIntermediateDirectories: true)
        try folders.tool("yt-dlp", in: folders.support, says: "old")
        let tools = folders.tools(bundledVersion: "2026.11.23")
        try "2026.10.26".write(to: tools.versionFile, atomically: true, encoding: .utf8)

        await tools.prepare(update: false)

        #expect(try String(contentsOf: tools.updatableYTDLP, encoding: .utf8).contains("bundled"))
        #expect(try String(contentsOf: tools.versionFile, encoding: .utf8) == "2026.11.23")
    }

    @Test func withoutBundledToolsTheHomebrewToolsAreUsed() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.homebrew)
        try folders.tool("deno", in: folders.homebrew)
        let tools = folders.tools(bundledVersion: nil)

        #expect(try tools.ytDLP() == folders.homebrew.appending(path: "yt-dlp").path)
        #expect(tools.deno() == folders.homebrew.appending(path: "deno").path)
        #expect(!tools.canUpdate)
        #expect(!FileManager.default.fileExists(atPath: folders.support.path), "Nothing is copied")
    }

    @Test func noYTDLPIsAnError() throws {
        let folders = try Folders()
        defer { folders.remove() }
        #expect(throws: EngineError.self) { try folders.tools().ytDLP() }
    }

    @Test func ytDLPGetsTheBundledDeno() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.bundled)
        try folders.tool("deno", in: folders.bundled)
        try folders.tool("deno", in: folders.homebrew)

        let command = try folders.tools().ytDLPCommand()

        #expect(command.arguments == ["--ignore-config", "--js-runtimes", "deno:\(folders.bundled.appending(path: "deno").path)"])
    }

    @Test func noJavaScriptRuntimeGivesOnlyTheConfigArgument() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("yt-dlp", in: folders.homebrew)
        #expect(try folders.tools(bundledVersion: nil).ytDLPCommand().arguments == ["--ignore-config"])
    }

    @Test(arguments: [
        ("2026.11.23", "2026.9.30", true), ("2026.9.30", "2026.11.23", false), ("2026.11.23", "2026.11.23", false),
        ("2026.11.23.1", "2026.11.23", true), ("2026.11.23", nil, true), ("2026.11.23", "", true),
    ] as [(String, String?, Bool)])
    func versionsCompareByNumber(candidate: String, installed: String?, newer: Bool) {
        #expect(HelperTools.isNewer(candidate, than: installed) == newer)
    }

    @Test func versionsComeFromTheVersionsFile() {
        let text = "yt-dlp 2026.11.23\ndeno 2.9.8\n"
        #expect(HelperTools.version(of: "yt-dlp", in: text) == "2026.11.23")
        #expect(HelperTools.version(of: "deno", in: text) == "2.9.8")
        #expect(HelperTools.version(of: "ffmpeg", in: text) == nil)
    }

    @Test func theUpdateCheckIsDueOnceADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(HelperTools.isDue(last: nil, now: now))
        #expect(!HelperTools.isDue(last: now.addingTimeInterval(-3600), now: now))
        #expect(HelperTools.isDue(last: now.addingTimeInterval(-25 * 3600), now: now))
    }

    @Test func theStatusLineComesFromTheLastCheck() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_000_000)   // 12 Jan 1970, 13:46 UTC
        func status(_ last: Date?, canUpdate: Bool = true) -> String {
            HelperTools.updateStatus(lastCheck: last, now: now, canUpdate: canUpdate, calendar: calendar)
        }
        #expect(status(now.addingTimeInterval(-3600)) == "Up to date · checked today")
        #expect(status(now.addingTimeInterval(-20 * 3600)) == "Up to date · checked yesterday", "Before midnight")
        #expect(status(now.addingTimeInterval(-3 * 24 * 3600)) == "Checked 3 days ago")
        #expect(status(nil) == "Not checked yet")
        #expect(status(now, canUpdate: false) == "Updated outside the app", "The Homebrew yt-dlp")
    }

    @Test func theSettingsRowsKeepTheToolNames() {
        #expect(HelperTools.downloaderText(version: "2026.11.23") == "yt-dlp 2026.11.23")
        #expect(HelperTools.downloaderText(version: nil) == "yt-dlp …", "While the version loads")
        #expect(HelperTools.helperText(denoFound: true) == "deno")
        #expect(HelperTools.helperText(denoFound: false) == "Not installed")
        #expect(HelperTools.denoMissingText(canUpdate: false)
                == "Without deno, some YouTube downloads can fail. Install it with: brew install deno", "The Homebrew build")
        #expect(HelperTools.denoMissingText(canUpdate: true)
                == "Without deno, some YouTube downloads can fail. Install the app again to get it back.", "The bundled tools")
        #expect(HelperTools.toolsFooter(canUpdate: true).contains("uses deno for some"))
        #expect(HelperTools.toolsFooter(canUpdate: false).contains("uses deno for some YouTube downloads"))
    }

    @Test func theSongDownloadAsksForAACOnly() {
        let args = AudioCache.downloadArguments(url: "-x", into: URL(filePath: "/w"))
        #expect(args == ["-f", "bestaudio[ext=m4a]", "--no-playlist", "--newline", "--no-warnings",
                         "-o", "/w/audio.%(ext)s", "--", "-x"])
        #expect(AudioCache.downloadError("ERROR: [youtube] v: Requested format is not available. Use --list-formats")
                == "This video has no AAC audio, so the app cannot use it. Choose another audio source.")
        #expect(AudioCache.downloadError("ERROR: HTTP Error 403") == "The audio download failed: HTTP Error 403")
    }

    /// #189: every yt-dlp run starts with --ignore-config, so the user's config files do not apply.
    @Test func ytDLPIgnoresTheConfigFiles() {
        #expect(HelperTools.ytDLPArguments(deno: nil) == ["--ignore-config"])
        #expect(HelperTools.ytDLPArguments(deno: "/app/deno") == ["--ignore-config", "--js-runtimes", "deno:/app/deno"])
    }
}

/// The audio cut with AVFoundation, in place of ffmpeg (#28).
@Suite("Audio clip")
struct AudioClipTests {
    /// The loudness of a part of the file: the root mean square of the samples.
    static func level(of url: URL, from start: Double, to end: Double) throws -> Float {
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        file.framePosition = AVAudioFramePosition(start * rate)
        let frames = AVAudioFrameCount((end - start) * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        try file.read(into: buffer, frameCount: frames)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        return (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
    }

    @Test func theCutHasTheLengthAndTheFades() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "AudioClipTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = folder.appending(path: "song.m4a"), clip = folder.appending(path: "clip.m4a")
        try ClipFilesTests.writeTone(seconds: 10, to: song)

        try AudioClip.cut(song, start: 2, length: 6, fadeIn: 1, fadeOut: 2, to: clip)

        #expect(abs(try await ClipFileMaker.duration(of: clip) - 6) < 0.05)
        let full = try Self.level(of: clip, from: 2.5, to: 3.5)
        #expect(full > 0.05)
        #expect(try Self.level(of: clip, from: 0, to: 0.2) < full * 0.3, "The fade-in starts quiet")
        #expect(try Self.level(of: clip, from: 5.8, to: 5.95) < full * 0.2, "The fade-out ends quiet")
        let tracks = try await AVURLAsset(url: clip).loadTracks(withMediaType: .audio)
        let description = try await tracks.first?.load(.formatDescriptions).first
        #expect(description.map(CMFormatDescriptionGetMediaSubType) == kAudioFormatMPEG4AAC)
    }

    @Test func theCutStopsAtTheEndOfTheSong() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "AudioClipTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = folder.appending(path: "song.m4a"), clip = folder.appending(path: "clip.m4a")
        try ClipFilesTests.writeTone(seconds: 5, to: song)

        try AudioClip.cut(song, start: 3, length: 10, fadeIn: 0, fadeOut: 0, to: clip)

        #expect(abs(try await ClipFileMaker.duration(of: clip) - 2) < 0.05)
    }

    @Test func aFileThatIsNotAudioGivesAClearError() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "AudioClipTests-\(UUID().uuidString).webm")
        try Data("not audio".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect {
            try AudioClip.cut(file, start: 0, length: 5, fadeIn: 0, fadeOut: 0, to: file.appendingPathExtension("m4a"))
        } throws: { error in
            (error as? EngineError)?.message == "The app cannot read the audio of this video. Choose another audio source."
        }
    }

    @Test func theGainIsLinear() {
        #expect(AudioClip.gain(at: 0, end: 100, fadeIn: 10, fadeOut: 20) == 0)
        #expect(AudioClip.gain(at: 5, end: 100, fadeIn: 10, fadeOut: 20) == 0.5)
        #expect(AudioClip.gain(at: 50, end: 100, fadeIn: 10, fadeOut: 20) == 1)
        #expect(AudioClip.gain(at: 90, end: 100, fadeIn: 10, fadeOut: 20) == 0.5)
        #expect(AudioClip.gain(at: 50, end: 100, fadeIn: 0, fadeOut: 0) == 1)
    }
}
