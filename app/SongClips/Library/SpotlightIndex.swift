import CoreSpotlight
import UniformTypeIdentifiers

/// Puts the clips in Spotlight (issue #73): the song, the artist, the album, the links post and
/// the date. A click on a result opens the clip in the Library. The index stays on this Mac.
@MainActor
final class SpotlightIndex {
    static let shared = SpotlightIndex()
    static let domain = "io.github.mintshows.SongClips.clips"
    private static let prefix = "clip-"

    /// The clips in the index now, with the text that was indexed, so only changes go out.
    private var indexed: [String: String] = [:]
    private var didClearOldItems = false

    /// False in tests and with a test library: they must not change the Spotlight index of the Mac.
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
            && UserDefaults.standard.string(forKey: "SCLibraryRoot") == nil
    }

    static func identifier(for clipId: Int64) -> String { prefix + String(clipId) }

    /// The clip ID of a Spotlight result, or nil when the result is not a clip.
    static func clipID(from identifier: String) -> Int64? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return Int64(identifier.dropFirst(prefix.count))
    }

    /// The searchable item of a clip.
    static func item(for summary: ClipSummary) -> CSSearchableItem? {
        guard let id = summary.clip.id else { return nil }
        let attributes = CSSearchableItemAttributeSet(contentType: .movie)
        attributes.title = summary.song.title
        attributes.artist = summary.song.artist
        attributes.album = summary.song.album
        attributes.contentDescription = [summary.song.artist, summary.song.album, summary.style.format.label]
            .compactMap { $0 }.joined(separator: " · ")
        attributes.keywords = ["song clip", summary.song.artist, summary.song.title]
        if let caption = summary.clip.caption, !caption.isEmpty {
            attributes.comment = caption
        }
        attributes.contentCreationDate = summary.clip.createdAt
        attributes.duration = NSNumber(value: summary.clip.lengthSeconds)
        if let cover = summary.render(.cover) {
            attributes.thumbnailURL = AppInfo.fileURL(forLibraryPath: cover.path)
        }
        let item = CSSearchableItem(uniqueIdentifier: identifier(for: id), domainIdentifier: domain,
                                    attributeSet: attributes)
        item.expirationDate = .distantFuture
        return item
    }

    /// Updates the index after a change in the library: new and changed clips go in, deleted
    /// clips go out.
    func update(with summaries: [ClipSummary]) {
        guard Self.isEnabled else { return }
        let index = CSSearchableIndex.default()
        if !didClearOldItems {
            // The first update of a run starts clean, so clips deleted in an earlier run go away.
            didClearOldItems = true
            index.deleteSearchableItems(withDomainIdentifiers: [Self.domain]) { _ in }
        }
        var current: [String: String] = [:]
        var changed: [CSSearchableItem] = []
        for summary in summaries {
            guard let id = summary.clip.id else { continue }
            let key = Self.identifier(for: id)
            let text = [summary.song.title, summary.song.artist, summary.song.album ?? "",
                        summary.clip.caption ?? "", summary.style.format.rawValue].joined(separator: "|")
            current[key] = text
            if indexed[key] != text, let item = Self.item(for: summary) { changed.append(item) }
        }
        let removed = Set(indexed.keys).subtracting(current.keys)
        indexed = current
        if !changed.isEmpty { index.indexSearchableItems(changed) { _ in } }
        if !removed.isEmpty { index.deleteSearchableItems(withIdentifiers: Array(removed)) { _ in } }
    }
}
