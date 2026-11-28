import AppIntents
import AppKit

// Shortcuts actions (issue #73). They also work with Siri and in Spotlight. The intents run in the
// app, so they use the same library and render queue as the windows.

/// A clip of the library, for Shortcuts.
struct ClipEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Song Clip"
    static let defaultQuery = ClipQuery()

    /// The clip ID as text.
    let id: String
    let title: String
    let artist: String
    let createdAt: Date

    init(_ summary: ClipSummary) {
        id = String(summary.clip.id ?? 0)
        title = summary.song.title
        artist = summary.song.artist
        createdAt = summary.clip.createdAt
    }

    var clipID: Int64? { Int64(id) }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)",
                              subtitle: "\(artist) · \(createdAt.formatted(date: .abbreviated, time: .omitted))")
    }
}

/// Finds clips by ID, by text, or the newest ones.
struct ClipQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ClipEntity] {
        let summaries = try await ClipIntentSupport.summaries()
        return identifiers.compactMap { id in summaries.first { String($0.clip.id ?? 0) == id }.map(ClipEntity.init) }
    }

    func entities(matching string: String) async throws -> [ClipEntity] {
        try await ClipIntentSupport.summaries().filter { $0.matches(search: string) }.map(ClipEntity.init)
    }

    func suggestedEntities() async throws -> [ClipEntity] {
        try await ClipIntentSupport.summaries().prefix(20).map(ClipEntity.init)
    }
}

extension ClipFormat: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Video Format"
    static let caseDisplayRepresentations: [ClipFormat: DisplayRepresentation] = [
        .vertical: "Vertical 9:16",
        .portrait: "Portrait 4:5",
        .square: "Square 1:1",
        .landscape: "Wide 16:9",
    ]
}

/// The library for the intents.
enum ClipIntentSupport {
    struct NoLibrary: LocalizedError {
        var errorDescription: String? { "The library of Song Clips cannot open." }
    }

    struct NoClip: LocalizedError {
        var errorDescription: String? { "The clip is not in the library." }
    }

    /// The clips, newest first.
    static func summaries() async throws -> [ClipSummary] {
        let database = await MainActor.run { AppServices.shared.database }
        guard let database else { throw NoLibrary() }
        return try database.clipSummaries()
    }

    static func summary(for entity: ClipEntity) async throws -> ClipSummary {
        guard let summary = try await summaries().first(where: { String($0.clip.id ?? 0) == entity.id }) else {
            throw NoClip()
        }
        return summary
    }
}

/// "Make a clip": opens New Clip with a search for the song.
struct NewClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Make a Song Clip"
    static let description = IntentDescription("Opens Song Clips with a search for the song, or with a YouTube or Apple Music link.")
    static let openAppWhenRun = true

    @Parameter(title: "Song or Link", requestValueDialog: "Which song?")
    var song: String

    static var parameterSummary: some ParameterSummary {
        Summary("Make a clip of \(\.$song)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let text = SongClipsServices.searchText(from: song) {
            AppServices.shared.startNewClip(search: text)
        }
        return .result()
    }
}

/// "Open the newest clip", or a clip that you choose.
struct OpenClipIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Song Clip"
    static let description = IntentDescription("Shows a clip in the Song Clips library. With no clip, the newest clip.")
    static let openAppWhenRun = true

    @Parameter(title: "Clip")
    var clip: ClipEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$clip)")
    }

    func perform() async throws -> some IntentResult {
        let id: Int64?
        if let clip {
            id = clip.clipID
        } else {
            id = try await ClipIntentSupport.summaries().first?.clip.id
        }
        guard let id else { throw ClipIntentSupport.NoClip() }
        await MainActor.run { AppServices.shared.showClip(id) }
        return .result()
    }
}

/// "Copy the links post" of a clip, to paste it in a post.
struct CopyLinksPostIntent: AppIntent {
    static let title: LocalizedStringResource = "Copy the Links Post"
    static let description = IntentDescription("Copies the links post of a clip: the song, the artist and the streaming links.")

    @Parameter(title: "Clip")
    var clip: ClipEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Copy the links post of \(\.$clip)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let summary = try await ClipIntentSupport.summary(for: clip)
        guard let caption = summary.clip.caption, !caption.isEmpty else {
            return .result(value: "", dialog: "This clip has no links post yet.")
        }
        await MainActor.run {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(caption, forType: .string)
        }
        return .result(value: caption, dialog: "The links post is copied.")
    }
}

/// "Make Again in a format": a copy of a clip in another video format, made in the background.
struct MakeAgainIntent: AppIntent {
    static let title: LocalizedStringResource = "Make a Clip Again"
    static let description = IntentDescription("Makes a copy of a clip in another video format. The clip renders in the background, and a notification tells you when it is done.")

    @Parameter(title: "Clip")
    var clip: ClipEntity

    @Parameter(title: "Format", default: .square)
    var format: ClipFormat

    static var parameterSummary: some ParameterSummary {
        Summary("Make \(\.$clip) again in \(\.$format)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = try await ClipIntentSupport.summary(for: clip)
        let started = await MainActor.run {
            let services = AppServices.shared
            guard ClipDraft(remaking: summary) != nil, services.renders != nil else { return false }
            _ = LibrarySheet.makeAgain(summary, in: format, queue: services.renders, database: services.database)
            return true
        }
        guard started else { throw ClipIntentSupport.NoClip() }
        return .result(dialog: "The \(format.label) copy of \(summary.song.title) renders now.")
    }
}

/// The phrases for Siri and Spotlight. Each phrase has the app name.
struct SongClipsShortcuts: AppShortcutsProvider {
    // AppIntents.AppShortcut: the app has its own AppShortcut for the keyboard shortcuts.
    static var appShortcuts: [AppIntents.AppShortcut] {
        AppIntents.AppShortcut(intent: NewClipIntent(), phrases: [
            "Make a clip with \(.applicationName)",
            "Make a song clip with \(.applicationName)",
        ], shortTitle: "Make a Clip", systemImageName: "plus")
        AppIntents.AppShortcut(intent: OpenClipIntent(), phrases: [
            "Open the newest clip in \(.applicationName)",
            "Show my newest \(.applicationName) clip",
        ], shortTitle: "Open the Newest Clip", systemImageName: "film")
        AppIntents.AppShortcut(intent: CopyLinksPostIntent(), phrases: [
            "Copy the links post in \(.applicationName)",
        ], shortTitle: "Copy the Links Post", systemImageName: "link")
        AppIntents.AppShortcut(intent: MakeAgainIntent(), phrases: [
            "Make a clip again in \(.applicationName)",
            "Make a \(\.$format) copy in \(.applicationName)",
        ], shortTitle: "Make Again", systemImageName: "arrow.triangle.2.circlepath")
    }
}
