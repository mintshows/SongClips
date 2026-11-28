import Foundation
import Testing
@testable import SongClips

/// Lyrics from LRCLIB (issue #24). The tests use a fake HTTP client, so no test sends a request to LRCLIB.
@Suite("Lyrics")
struct LyricsTests {
    // MARK: LRC text

    @Test func lrcLinesAreReadInTimeOrder() {
        let text = """
        [ar:Some Artist]
        [ti:Some Song]
        [00:12.50]First line
        [00:20.05][01:30.00]Chorus
        [00:15.3]  Second   line
        [00:25.00]
        Not a lyric line
        [1:02:03]Three-part time
        """
        let lines = LRC.parse(text)
        #expect(lines.map(\.text) == ["First line", "Second line", "Chorus", "", "Three-part time", "Chorus"])
        #expect(lines.map(\.time) == [12.5, 15.3, 20.05, 25, 62.03, 90])
    }

    @Test func theOffsetTagMovesTheLines() {
        let lines = LRC.parse("[offset:+500]\n[00:10.00]A\n[00:00.20]B")
        #expect(lines == [LyricLine(time: 0, text: "B"), LyricLine(time: 9.5, text: "A")])
    }

    @Test func wordTimesAreRemovedFromTheText() {
        let lines = LRC.parse("[00:01.00]<00:01.00>Hello <00:01.50>world")
        #expect(lines == [LyricLine(time: 1, text: "Hello world")])
    }

    @Test func linesAreWrittenAsLRCText() {
        let lines = [LyricLine(time: 102.5, text: "A"), LyricLine(time: 3.456, text: "B")]
        #expect(LRC.format(lines) == "[01:42.50]A\n[00:03.46]B")
        #expect(LRC.parse(LRC.format(lines)).map(\.text) == ["B", "A"])
        #expect(!LRC.isSynced("Only plain text\nwithout times"))
    }

    // MARK: LRCLIB

    private static func track(id: Int64, album: String? = "Album", duration: Double? = 200, synced: String? = "[00:01.00]Hi",
                              plain: String? = "Hi", instrumental: Bool = false) -> String {
        func json(_ text: String?) -> String {
            guard let text else { return "null" }
            return String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
        }
        return """
        {"id":\(id),"trackName":"Song","artistName":"Artist","albumName":\(json(album)),"duration":\(duration.map { "\($0)" } ?? "null"),\
        "instrumental":\(instrumental),"plainLyrics":\(json(plain)),"syncedLyrics":\(json(synced))}
        """
    }

    private func client(_ replies: [String: [FakeHTTP.Reply]]) -> (LRCLibClient, FakeHTTP) {
        let http = FakeHTTP(replies)
        return (LRCLibClient(http: http), http)
    }

    @Test func theExactMatchIsUsedFirst() async throws {
        let (client, http) = client(["/api/get": [(200, Self.track(id: 7))]])
        let track = try await client.lookup(artist: "Artist", title: "Song", album: "Album", seconds: 200.4)
        #expect(track?.id == 7)
        #expect(http.requests.count == 1)
        let query = URLComponents(url: http.requests[0].url!, resolvingAgainstBaseURL: false)!.queryItems!
        #expect(Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value!) }) ==
                ["artist_name": "Artist", "track_name": "Song", "album_name": "Album", "duration": "200"])
        #expect(http.requests[0].value(forHTTPHeaderField: "User-Agent") == "SongClips/1.0")
    }

    @Test func theSearchFindsSyncedLyricsWhenTheExactMatchHasNone() async throws {
        let (client, http) = client([
            "/api/get": [(200, Self.track(id: 1, synced: nil))],
            "/api/search": [(200, "[\(Self.track(id: 2, duration: 260)),\(Self.track(id: 3, album: "Other", duration: 201)),\(Self.track(id: 4, duration: 202))]")],
        ])
        let track = try await client.lookup(artist: "Artist", title: "Song", album: "Album", seconds: 200)
        #expect(track?.id == 4, "Same album and near the length. 260 s is too far from 200 s.")
        #expect(http.requests(to: "/api/search").count == 1)
    }

    @Test func theExactPlainLyricsAreKeptWhenTheSearchHasNoSyncedLyrics() async throws {
        let (client, _) = client([
            "/api/get": [(200, Self.track(id: 1, synced: nil))],
            "/api/search": [(200, "[\(Self.track(id: 2, synced: nil))]")],
        ])
        let track = try await client.lookup(artist: "Artist", title: "Song", album: "Album", seconds: 200)
        #expect(track?.id == 1)
    }

    @Test func theSearchTriesTheTitleWithoutTheVersion() async throws {
        let (client, http) = client([
            "/api/search": [(200, "[]"), (200, "[\(Self.track(id: 5))]")],
        ])
        let track = try await client.lookup(artist: "Artist", title: "Song (Remastered 2011)", album: nil, seconds: nil)
        #expect(track?.id == 5)
        #expect(http.requests(to: "/api/get").isEmpty, "Without a length, the exact match is not used")
        let titles = http.requests(to: "/api/search").compactMap {
            URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "track_name" }?.value
        }
        #expect(titles == ["Song (Remastered 2011)", "Song"])
    }

    @Test func noTrackGivesNil() async throws {
        let (client, _) = client(["/api/search": [(200, "[]")]])
        #expect(try await client.lookup(artist: "A", title: "B", album: nil, seconds: 180) == nil)
    }

    @Test func aServerErrorThrows() async {
        let (client, _) = client(["/api/get": [(503, "Busy")]])
        await #expect(throws: HTTPError.self) {
            try await client.lookup(artist: "A", title: "B", album: nil, seconds: 180)
        }
    }

    @Test func versionPartsAreRemovedFromTheTitle() {
        #expect(LRCLibClient.cleanTitle("Song (Remastered 2011)") == "Song")
        #expect(LRCLibClient.cleanTitle("Song - Live at Wembley") == "Song")
        #expect(LRCLibClient.cleanTitle("Song [feat. Someone]") == "Song")
        #expect(LRCLibClient.cleanTitle("Song (Part 2)") == "Song (Part 2)")
    }

    // MARK: Library

    private func songId(in database: AppDatabase) throws -> Int64 {
        try database.saveSong(Song(artist: "Artist", title: "Song", album: "Album", durationSeconds: 200)).id!
    }

    @Test func lyricsAreStoredOncePerSong() throws {
        let database = try AppDatabase.inMemory()
        let id = try songId(in: database)
        #expect(try database.lyrics(songId: id) == nil)
        try database.saveLyrics(SongLyrics(songId: id, track: nil))
        try database.saveLyrics(SongLyrics(songId: id, editedText: "[00:01.00]One\n[00:02.00]Two"))
        let stored = try #require(try database.lyrics(songId: id))
        #expect(stored.isEdited && stored.isSynced)
        #expect(stored.plain == "One\nTwo")
        #expect(stored.lines.count == 2)
    }

    @Test func editedTextWithoutTimesIsPlainLyrics() {
        let lyrics = SongLyrics(songId: 1, editedText: "  Line one\nLine two \n")
        #expect(lyrics.synced == nil && lyrics.plain == "Line one\nLine two")
        #expect(lyrics.editableText == "Line one\nLine two")
        #expect(SongLyrics(songId: 1, editedText: " ").hasText == false)
    }

    @Test @MainActor func theModelLooksUpOnceAndKeepsTheResult() async throws {
        let database = try AppDatabase.inMemory()
        let id = try songId(in: database)
        let song = try #require(try database.song(id: id))
        let http = FakeHTTP(["/api/get": [(404, #"{"code":404,"name":"TrackNotFound"}"#)], "/api/search": [(200, "[]")]])

        let first = LyricsModel(songId: id, database: database, client: LRCLibClient(http: http))
        await first.load(song: song)
        #expect(first.phase == .done)
        #expect(first.summary == "No lyrics found")
        let asked = http.requests.count

        let second = LyricsModel(songId: id, database: database, client: LRCLibClient(http: http))
        await second.load(song: song)
        #expect(http.requests.count == asked, "The library keeps the result, also when LRCLIB has no lyrics")

        second.save(editedText: "[00:05.00]Typed line")
        #expect(second.summary == "Synced lyrics · 1 line")
        #expect(try database.lyrics(songId: id)?.isEdited == true)
    }

    @Test @MainActor func aFailedLookupIsNotStored() async throws {
        let database = try AppDatabase.inMemory()
        let id = try songId(in: database)
        let song = try #require(try database.song(id: id))
        let model = LyricsModel(songId: id, database: database,
                                client: LRCLibClient(http: FakeHTTP(["/api/get": [(500, "Down")]])))
        await model.load(song: song)
        #expect(model.errorMessage != nil)
        #expect(try database.lyrics(songId: id) == nil)
    }
}

/// Look Up Lyrics Again replaces the text. It asks first when the text has edits (S10).
@Suite("Look Up Lyrics Again warning")
@MainActor
struct LookUpWarningTests {
    @Test func textWithoutEditsLooksUpAtOnce() {
        var fromLRCLIB = SongLyrics(songId: 1, track: nil)
        fromLRCLIB.plain = "First line\nSecond line"
        #expect(LyricsSheet.lookUpWarning(text: "First line\nSecond line", saved: fromLRCLIB) == nil)
        #expect(LyricsSheet.lookUpWarning(text: "", saved: nil) == nil)
        #expect(LyricsSheet.lookUpWarning(text: "", saved: SongLyrics(songId: 1, track: nil)) == nil)
    }

    @Test func changesThatAreNotSavedAskFirst() {
        var fromLRCLIB = SongLyrics(songId: 1, track: nil)
        fromLRCLIB.plain = "First line"
        #expect(LyricsSheet.lookUpWarning(text: "First line, changed", saved: fromLRCLIB) == .unsavedChanges)
        #expect(LyricsSheet.lookUpWarning(text: "Typed text", saved: nil) == .unsavedChanges)
    }

    @Test func savedEditsAskFirst() {
        let edited = SongLyrics(songId: 1, editedText: "[00:01.00]My line")
        #expect(LyricsSheet.lookUpWarning(text: edited.editableText, saved: edited) == .editedLyrics)
        #expect(LyricsSheet.lookUpWarning(text: "Other text", saved: edited) == .unsavedChanges)
    }
}

/// The help lines above the editor of the Lyrics sheet (round 4, D8).
@Suite("Lyrics sheet help")
struct LyricsSheetHelpTests {
    @Test func linesModeSaysHowToEdit() {
        let lines = LyricsSheet.Mode.lines.helpLines
        #expect(lines.contains("Double-click a time or a line to edit it."))
        #expect(lines.first?.contains("1:42.50") == true)
    }

    @Test func textModeGivesTheTimeFormat() {
        let lines = LyricsSheet.Mode.text.helpLines
        #expect(lines.count == 1)
        #expect(lines.first?.contains("[01:42.50]") == true)
        #expect(!lines.contains { $0.contains("Double-click") })
    }
}
