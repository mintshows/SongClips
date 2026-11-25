import Foundation
import Observation

/// Runs the direct posts and deletes of the app, and knows which ones go on now. The Share
/// screen and the Library use the same center, so the app never sends the same post two times
/// at the same time.
@Observable @MainActor
final class PostingCenter {
    struct Key: Hashable, Sendable {
        var clipId: Int64
        var site: SocialSite
    }

    struct Busy: LocalizedError {
        var site: SocialSite
        var errorDescription: String? { "The app is already working on the \(site.name) post of this clip." }
    }

    let database: AppDatabase
    let accounts: any PostingAccounts
    /// What the app does now for each clip and site, for example "Uploading the video…".
    private(set) var working: [Key: String] = [:]

    init(database: AppDatabase, accounts: any PostingAccounts) {
        self.database = database
        self.accounts = accounts
    }

    func step(clipId: Int64, site: SocialSite) -> String? { working[Key(clipId: clipId, site: site)] }

    func isWorking(clipId: Int64) -> Bool { working.keys.contains { $0.clipId == clipId } }

    /// The steps of one clip, by site.
    func steps(clipId: Int64) -> [SocialSite: String] {
        Dictionary(uniqueKeysWithValues: working.compactMap { $0.key.clipId == clipId ? ($0.key.site, $0.value) : nil })
    }

    /// Posts the parts of the thread that are not on the site yet. It reads the records from the
    /// library first, so a post that went out is not sent again.
    func post(_ thread: ClipThread, clipId: Int64, on site: SocialSite) async throws {
        try await run(clipId: clipId, site: site, first: "Starting…") { key in
            let poster = try self.accounts.poster(for: site)
            let existing = try self.database.clipSummary(id: clipId)?.posts(on: site) ?? []
            try await ThreadPosting(database: self.database).post(thread, clipId: clipId, existing: existing, with: poster) {
                [weak self] text in self?.working[key] = text
            }
        }
    }

    /// Deletes the clip thread on the site, then removes its records from the library.
    func delete(clipId: Int64, on site: SocialSite) async throws {
        try await run(clipId: clipId, site: site, first: "Deleting…") { _ in
            let poster = try self.accounts.poster(for: site)
            let existing = try self.database.clipSummary(id: clipId)?.posts(on: site) ?? []
            try await ThreadPosting(database: self.database).delete(clipId: clipId, existing: existing, with: poster)
        }
    }

    private func run(clipId: Int64, site: SocialSite, first: String,
                     _ work: (Key) async throws -> Void) async throws {
        let key = Key(clipId: clipId, site: site)
        guard working[key] == nil else { throw Busy(site: site) }
        working[key] = first
        defer { working[key] = nil }
        try await work(key)
    }
}
