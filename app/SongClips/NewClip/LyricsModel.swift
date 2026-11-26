import Foundation
import Observation

/// The lyrics of one song (issue #24). The model reads them from the library. When the library has
/// none, it looks them up on LRCLIB and keeps the result, also when LRCLIB has no lyrics.
@Observable @MainActor
final class LyricsModel: UndoRegistering {
    enum Phase: Equatable {
        case idle
        case searching
        /// The lookup or the save failed. The library does not change.
        case failed(String)
        case done
    }

    let songId: Int64
    private let database: AppDatabase
    private let client: LRCLibClient

    private(set) var phase: Phase = .idle
    /// The stored lyrics. Nil until the first lookup is done.
    private(set) var lyrics: SongLyrics?
    @ObservationIgnored weak var undoManager: UndoManager?

    init(songId: Int64, database: AppDatabase, client: LRCLibClient = .app()) {
        self.songId = songId
        self.database = database
        self.client = client
    }

    var lines: [LyricLine] { lyrics?.lines ?? [] }

    /// A short state for the Clip screen.
    var summary: String {
        switch phase {
        case .idle, .searching: return "Looking for lyrics…"
        case .failed: return "Lyrics not available"
        case .done: break
        }
        guard let lyrics else { return "No lyrics" }
        if lyrics.isSynced {
            let count = lyrics.lines.filter { !$0.text.isEmpty }.count
            return "Synced lyrics · \(count) \(count == 1 ? "line" : "lines")"
        }
        if lyrics.hasText { return "Lyrics without times" }
        if lyrics.isInstrumental { return "Instrumental" }
        return "No lyrics found"
    }

    var errorMessage: String? {
        if case .failed(let message) = phase { return message }
        return nil
    }

    /// Reads the lyrics from the library. When they are not there, looks them up on LRCLIB.
    /// `seconds` is the length of the song, when the song record has none.
    func load(song: Song, seconds: Double? = nil) async {
        guard phase == .idle else { return }
        do {
            if let stored = try database.lyrics(songId: songId) {
                lyrics = stored
                phase = .done
                return
            }
        } catch {
            phase = .failed("The library could not read the lyrics: \(error.localizedDescription)")
            return
        }
        await lookUp(song: song, seconds: seconds, undoable: false)
    }

    /// Looks up the lyrics on LRCLIB and replaces the stored lyrics, also lyrics that the user edited.
    /// Undo puts the earlier lyrics back.
    func lookUp(song: Song, seconds: Double? = nil) async {
        await lookUp(song: song, seconds: seconds, undoable: true)
    }

    private func lookUp(song: Song, seconds: Double?, undoable: Bool) async {
        phase = .searching
        do {
            let track = try await client.lookup(artist: song.artist, title: song.title, album: song.album,
                                                seconds: song.durationSeconds ?? seconds)
            let old = lyrics
            lyrics = try database.saveLyrics(SongLyrics(songId: songId, track: track))
            phase = .done
            if undoable { registerUndo("Look Up Lyrics", from: old) }
        } catch is CancellationError {
            phase = .idle
        } catch let error as URLError where error.code == .cancelled {
            phase = .idle
        } catch {
            phase = .failed("The lyrics lookup on LRCLIB failed: \(error.localizedDescription)")
        }
    }

    /// Saves the text that the user typed. Lines that start with a time, for example "[01:42.50]",
    /// become synced lyrics. Empty text records that the song has no lyrics.
    func save(editedText text: String) {
        do {
            let old = lyrics
            lyrics = try database.saveLyrics(SongLyrics(songId: songId, editedText: text))
            phase = .done
            registerUndo("Edit Lyrics", from: old)
        } catch {
            phase = .failed("The library could not save the lyrics: \(error.localizedDescription)")
        }
    }

    // MARK: Undo

    private func registerUndo(_ name: String, from old: SongLyrics?) {
        undoManager?.registerChange(name, on: self, from: old, to: lyrics) { $0.restore($1) }
    }

    /// Puts the lyrics back as they were. Nil removes the lyrics of the song.
    private func restore(_ value: SongLyrics?) {
        do {
            if let value {
                lyrics = try database.saveLyrics(value)
            } else {
                try database.deleteLyrics(songId: songId)
                lyrics = nil
            }
            phase = .done
        } catch {
            phase = .failed("The library could not save the lyrics: \(error.localizedDescription)")
        }
    }
}
