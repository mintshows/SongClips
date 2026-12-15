#if DEBUG
import SwiftUI

/// A test hook for the Simulator (#207). It drives the New Clip screens with no taps, and prints
/// each step, so a script can test the app and take pictures.
///
///   -SCAutoSearch "artist song"   searches, opens the best audio source and the clip editor.
///   -SCAutoMake YES               then also taps Make Clip and waits for the clip.
///   -SCAutoLook YES               opens the look of the clip, in place of Make Clip.
@MainActor
enum PhoneAutoTest {
    static func run(find: FindModel, choose: (SearchSong, SourceResult) -> Void, path: Binding<[FindScreen.Route]>,
                    session: () -> EditorSession?, queue: RenderQueue) async {
        let defaults = UserDefaults.standard
        guard let text = defaults.string(forKey: "SCAutoSearch"), !text.isEmpty else { return }
        find.query = text
        find.submit()
        guard await wait({ !find.isSearching && find.hasSearched }) else { return print("AUTOTEST error: no search") }
        guard let song = find.songs.first else { return print("AUTOTEST error: no songs \(find.errorMessage ?? "")") }
        print("AUTOTEST song: \(song.song) · \(song.details)")
        find.selectedSongID = song.id
        path.wrappedValue = [.sources]
        guard await wait({ !find.sources.isEmpty }) else { return print("AUTOTEST error: no sources \(find.errorMessage ?? "")") }
        guard let source = find.sources.first(where: \.best) ?? find.sources.first else { return }
        print("AUTOTEST source: \(source.displayTitle)")
        choose(song, source)
        guard let session = session(), await wait({ session.isReady }, seconds: 180) else {
            return print("AUTOTEST error: the audio is not ready: \(session()?.clip.phase as Any)")
        }
        print("AUTOTEST ready: \(formatTime(session.clip.start))–\(formatTime(session.clip.end)) of \(formatDuration(session.clip.duration))")
        print("AUTOTEST lyrics: \(session.lyrics.summary)")
        if defaults.bool(forKey: "SCAutoLook") {
            path.wrappedValue.append(.look(.init(session: session)))
            print("AUTOTEST look shown")
            return
        }
        guard defaults.bool(forKey: "SCAutoMake") else { return print("AUTOTEST editor shown") }
        let job = session.make(in: queue)
        print("AUTOTEST make started")
        guard await wait({ !job.isActive }, seconds: 300) else { return print("AUTOTEST error: the render did not end") }
        if let id = job.clipId {
            print("AUTOTEST clip made: \(id)")
        } else {
            print("AUTOTEST error: \(job.errorMessage ?? job.stateText)")
        }
    }

    /// Waits until the condition is true. Returns false after the time limit.
    private static func wait(_ condition: () -> Bool, seconds: Double = 60) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return true
    }
}
#endif
