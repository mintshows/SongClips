import Foundation
import Observation

/// State of the Find screen: search, song choice and audio source choice.
@Observable @MainActor
final class FindModel {
    var query = ""
    var songs: [SearchSong] = []
    var selectedSongID: SearchSong.ID?
    var sources: [SourceResult] = []
    var selectedSourceID: SourceResult.ID?
    var isSearching = false
    var isLoadingSources = false
    var errorMessage: String?
    /// True after the first search, so the screen can show "No results".
    var hasSearched = false
    /// The text of the last search, trimmed. Nil before the first search.
    private(set) var searchedQuery: String?

    private var searchTask: Task<Void, Never>?
    private var sourcesToken = UUID()

    var selectedSong: SearchSong? { songs.first { $0.id == selectedSongID } }
    var selectedSource: SourceResult? { sources.first { $0.id == selectedSourceID } }

    /// Starts a search, or a link lookup when the text is a URL.
    func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchedQuery = text
        searchTask?.cancel()
        searchTask = Task {
            if text.lowercased().hasPrefix("http") {
                await lookUp(link: text)
            } else {
                await search(text)
            }
        }
    }

    private func reset() {
        errorMessage = nil
        songs = []
        sources = []
        selectedSongID = nil
        selectedSourceID = nil
    }

    private func search(_ text: String) async {
        reset()
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            let found = try await EngineAPI.searchSongs(text)
            guard !Task.isCancelled else { return }
            songs = found
            selectedSongID = found.first?.id
            hasSearched = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func lookUp(link: String) async {
        reset()
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            let (song, source) = try await EngineAPI.lookUp(link: link).asSongAndSource
            guard !Task.isCancelled else { return }
            songs = [song]
            sources = [source]
            selectedSongID = song.id
            selectedSourceID = source.id
            hasSearched = true
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Loads the YouTube sources for the selected song. The view calls this when the selection changes.
    func loadSources() async {
        guard let song = selectedSong, !song.fromLink else { return }
        let token = UUID()
        sourcesToken = token
        sources = []
        selectedSourceID = nil
        isLoadingSources = true
        defer { if sourcesToken == token { isLoadingSources = false } }
        do {
            let found = try await EngineAPI.sources(for: song)
            guard sourcesToken == token, !Task.isCancelled else { return }
            sources = found
            selectedSourceID = (found.first(where: \.best) ?? found.first)?.id
        } catch is CancellationError {
        } catch {
            if sourcesToken == token { errorMessage = error.localizedDescription }
        }
    }
}
