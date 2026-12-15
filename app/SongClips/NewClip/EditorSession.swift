import SwiftUI

/// The models of the clip in an editor window: the audio and the clip window, the lyrics, and the look.
@Observable @MainActor
final class EditorSession {
    let clip: ClipModel
    let lyrics: LyricsModel
    let look: MakeModel
    private let database: AppDatabase
    /// The artwork for the preview, from iTunes. The video uses the cover that the engine finds.
    var previewArt: PlatformImage?
    /// The image file of the user in the style, read one time for each file.
    var ownImage: (path: String, image: PlatformImage?)?

    /// `style` is for tests. Nil: the clip starts with the look for new clips.
    init(target: ClipTarget, database: AppDatabase, lyricsClient: LRCLibClient = .app(), style: ClipStyle? = nil) {
        clip = ClipModel(target: target, database: database)
        lyrics = LyricsModel(songId: target.songId, database: database, client: lyricsClient)
        look = MakeModel(draft: clip.draft, database: database, style: style)
        self.database = database
    }

    /// Reads the lyrics from the library, or looks them up on LRCLIB. The song comes from the
    /// library, so the lookup does not wait for the audio.
    func loadLyrics() async {
        guard let song = try? database.song(id: clip.target.songId) else { return }
        let seconds = (try? database.source(id: clip.target.sourceId))?.durationSeconds
        await lyrics.load(song: song, seconds: seconds)
    }

    var isReady: Bool { clip.phase == .ready }

    /// Saves the chosen song and audio source in the library. Returns the clip target for a new session.
    static func saveChoice(song: SearchSong, source: SourceResult, database: AppDatabase) throws -> ClipTarget {
        let savedSong = try database.saveSong(Song(
            artist: song.artist, title: song.song, album: song.album, year: song.year,
            durationSeconds: song.seconds, artworkURL: song.artwork, itunesTrackId: song.trackId))
        let savedSource = try database.saveSource(Source(
            songId: savedSong.id!, youtubeId: source.youtubeId ?? source.url, url: source.url,
            title: source.displayTitle, channel: source.channel, durationSeconds: source.duration,
            isLive: source.isLive))
        return ClipTarget(songId: savedSong.id!, sourceId: savedSource.id!, title: song.song, artist: song.artist)
    }

    /// The synced lyric lines of the song, moved by the lyrics timing. Times are from the start of the song.
    var songLines: [TimedLyric] {
        guard lyrics.lyrics?.isSynced == true else { return [] }
        return lyrics.lines.timed(offset: clip.lyricsOffset, songEnd: clip.duration)
    }

    /// The synced lyric lines in the clip, with times from the start of the clip.
    var clipLines: [TimedLyric] {
        songLines.inClip(start: clip.start, length: clip.end - clip.start)
    }

    /// The text and images of the preview and of the template pictures.
    var content: ClipContent {
        let style = look.style
        return ClipContent(art: previewArt, artist: clip.target.artist, title: clip.target.title,
                           ownImage: ownImage?.path == style.ownImage?.path ? ownImage?.image : nil,
                           lyrics: clipLines)
    }

    /// Adds the clip to the render queue, with the part of the song and the lyrics of the editor.
    @discardableResult
    func make(in queue: RenderQueue) -> RenderJob {
        clip.stop()
        look.draft = clip.draft
        look.lyricLines = clipLines
        return look.make(in: queue)
    }
}
