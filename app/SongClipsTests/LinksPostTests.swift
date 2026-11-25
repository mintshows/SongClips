import AppKit
import Testing
@testable import SongClips

@Suite("Links post")
struct LinksPostTests {
    let links = ClipLinks(urls: [
        .songlink: "https://song.link/i/1",
        .spotify: "https://open.spotify.com/track/A",
        .appleMusic: "https://music.apple.com/us/song/1",
        .youtube: "https://www.youtube.com/watch?v=X",
        .bandcamp: "https://artist.bandcamp.com/track/song",
    ])

    @Test func makeUsesTheServiceOrder() {
        let text = LinksPost.make(artist: "Radiohead", title: "Reckoner", links: links,
                                  selected: [.bandcamp, .spotify, .songlink, .tidal])
        #expect(text == """
            🎵 Radiohead — Reckoner

            https://song.link/i/1
            Spotify: https://open.spotify.com/track/A
            Bandcamp: https://artist.bandcamp.com/track/song
            """)
    }

    @Test func checkingAddsTheLineInServiceOrder() {
        var text = LinksPost.make(artist: "A", title: "S", links: links, selected: [.spotify, .bandcamp])
        text = LinksPost.set(.appleMusic, on: true, in: text, links: links)
        #expect(text.components(separatedBy: "\n").dropFirst(2) == [
            "Spotify: https://open.spotify.com/track/A",
            "Apple Music: https://music.apple.com/us/song/1",
            "Bandcamp: https://artist.bandcamp.com/track/song",
        ])
        // The first service goes before the others.
        text = LinksPost.set(.songlink, on: true, in: text, links: links)
        #expect(text.components(separatedBy: "\n")[2] == "https://song.link/i/1")
        // Checking again does not add a second line.
        #expect(LinksPost.set(.spotify, on: true, in: text, links: links) == text)
    }

    @Test func checkingWithNoOtherLinksAddsTheLineAfterABlankLine() {
        let text = LinksPost.set(.youtube, on: true, in: "🎵 A — S\n\n", links: links)
        #expect(text == "🎵 A — S\n\nYouTube: https://www.youtube.com/watch?v=X")
    }

    @Test func uncheckingRemovesOnlyThatLine() {
        let edited = "🎵 A — S\n\nListen now!\nSpotify: https://open.spotify.com/track/A\nYouTube: https://www.youtube.com/watch?v=X\n"
        let text = LinksPost.set(.youtube, on: false, in: edited, links: links)
        #expect(text == "🎵 A — S\n\nListen now!\nSpotify: https://open.spotify.com/track/A")
        #expect(!LinksPost.contains(text, service: .youtube, links: links))
        #expect(LinksPost.contains(text, service: .spotify, links: links))
    }

    @Test func aServiceWithoutALinkCannotBeChecked() {
        let text = "🎵 A — S"
        #expect(LinksPost.set(.tidal, on: true, in: text, links: links) == text)
        #expect(!LinksPost.contains(text, service: .tidal, links: links))
    }

    @Test func engineLinksLeaveOutSearchLinks() {
        let engine = EngineLinks(links: ["spotify": "https://open.spotify.com/track/A",
                                         "youtube": "https://www.youtube.com/results?search_query=x",
                                         "unknownSite": "https://example.com"],
                                 searchFallbacks: ["youtube"], songlink: "https://song.link/i/1")
        let links = ClipLinks(engineLinks: engine)
        #expect(links.urls == [.spotify: "https://open.spotify.com/track/A", .songlink: "https://song.link/i/1"])
    }

    @Test func engineResultDecodesTheLinks() throws {
        let json = #"""
            {"output": "/a.mp4", "share_text": "x",
             "links": {"links": {"bandcamp": "https://b.bandcamp.com/track/s"}, "search_fallbacks": [],
                       "songlink": null, "artist": "A"}}
            """#
        let result = try JSONDecoder().decode(MakeClipResult.self, from: Data(json.utf8))
        #expect(result.links?.links["bandcamp"] == "https://b.bandcamp.com/track/s")
        #expect(result.links?.songlink == nil)
    }

    @Test func parsingReadsTheLinesOfOldPosts() {
        let old = """
            🎵 Oasis — Slide Away
            https://song.link/s/1
            Spotify: https://open.spotify.com/track/B
            Apple Music (search): https://music.apple.com/search?term=x
            YouTube Music: https://music.youtube.com/watch?v=Y
            YouTube: https://www.youtube.com/watch?v=Y
            """
        let links = ClipLinks(parsing: old)
        #expect(links.urls == [.songlink: "https://song.link/s/1",
                               .spotify: "https://open.spotify.com/track/B",
                               .youtubeMusic: "https://music.youtube.com/watch?v=Y",
                               .youtube: "https://www.youtube.com/watch?v=Y"])
    }

    @Test func jsonRoundTrip() throws {
        let json = try #require(links.json)
        #expect(!json.contains(#"\/"#))
        #expect(ClipLinks(json: json) == links)
        #expect(ClipLinks(json: nil) == nil)
        #expect(ClipLinks(json: "not json") == nil)
    }

    @Test func defaultsKeepTheLastCheckedServices() throws {
        let name = "LinksPostTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(LinksPostDefaults.selection(in: defaults) == Set(LinkService.defaultSelection))
        LinksPostDefaults.set(.bandcamp, on: true, in: defaults)
        LinksPostDefaults.set(.youtube, on: false, in: defaults)
        #expect(LinksPostDefaults.selection(in: defaults) == [.spotify, .appleMusic, .bandcamp])
        LinksPostDefaults.set(.spotify, on: false, in: defaults)
        LinksPostDefaults.set(.appleMusic, on: false, in: defaults)
        LinksPostDefaults.set(.bandcamp, on: false, in: defaults)
        // No services is a valid choice. It does not go back to the default.
        #expect(LinksPostDefaults.selection(in: defaults).isEmpty)
    }

    @Test func recordsBuildThePostFromTheSelection() throws {
        let support = FileManager.default.temporaryDirectory.appending(path: "links-\(UUID().uuidString)")
        let folder = support.appending(path: "clips/ABC")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: support) }
        let video = folder.appending(path: "a.mp4")
        try Data(count: 10).write(to: video)
        try "old text\n".write(to: folder.appending(path: "a.txt"), atomically: true, encoding: .utf8)

        let song = Song(id: 7, artist: "Khruangbin", title: "Maria También")
        let source = Source(id: 3, songId: 7, youtubeId: "X", url: "https://youtu.be/X", title: "t")
        let request = MakeClipRequest(song: song, source: source, startSeconds: 0, lengthSeconds: 30,
                                      fadeIn: 0, fadeOut: 0, style: ClipStyle(), audioFile: nil,
                                      outputFolder: folder)
        let engine = EngineLinks(links: ["spotify": "https://open.spotify.com/track/M",
                                         "bandcamp": "https://khruangbin.bandcamp.com/track/maria"])
        var result = MakeClipResult(output: video.path, shareText: "old text")
        result.links = engine
        let made = MadeClip.records(for: request, clipUUID: "ABC", result: result,
                                    selection: [.bandcamp], supportFolder: support)

        let expected = "🎵 Khruangbin — Maria También\n\nBandcamp: https://khruangbin.bandcamp.com/track/maria"
        #expect(made.clip.caption == expected)
        #expect(ClipLinks(json: made.clip.links) == ClipLinks(engineLinks: engine))
        #expect(made.renders.map(\.kind) == [.video, .links])
        #expect(try String(contentsOf: folder.appending(path: "a.txt"), encoding: .utf8) == expected + "\n")
    }

    @Test func updateCaptionSavesTheEditedText() throws {
        let db = try AppDatabase.inMemory()
        let song = try db.saveSong(Song(artist: "A", title: "S"))
        var clip = Clip(songId: song.id!, startSeconds: 0, lengthSeconds: 30, caption: "before")
        clip.links = links.json
        let saved = try db.insertClip(clip)
        try db.updateCaption(clipId: saved.id!, caption: "after")
        let summary = try #require(try db.clipSummaries().first)
        #expect(summary.clip.caption == "after")
        #expect(summary.clipLinks == links)
    }

    @Test func oldClipsWithoutStoredLinksUseTheCaption() {
        let clip = Clip(id: 1, songId: 1, startSeconds: 0, lengthSeconds: 30,
                        caption: "🎵 A — S\n\nSpotify: https://open.spotify.com/track/A")
        let summary = ClipSummary(clip: clip, song: Song(id: 1, artist: "A", title: "S"),
                                  source: nil, renders: [], posts: [])
        #expect(summary.clipLinks.urls == [.spotify: "https://open.spotify.com/track/A"])
    }
}

@Suite("Service icons")
struct ServiceIconTests {
    @Test func everyBrandIconIsInTheAssetCatalog() {
        for service in LinkService.allCases {
            if let name = service.iconAssetName {
                #expect(NSImage(named: name) != nil, "No asset \(name)")
            } else {
                #expect(NSImage(systemSymbolName: service.fallbackSymbol, accessibilityDescription: nil) != nil)
            }
        }
    }

    @Test func onlyServicesWithABrandIconHaveABrandColor() {
        for service in LinkService.allCases where service.iconAssetName == nil {
            #expect(service.brandColor == nil)
        }
    }
}
