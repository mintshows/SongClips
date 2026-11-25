import Foundation

/// Posts a clip thread to one site, and keeps the library records current. A thread that stops
/// halfway finishes later: when post 1 is in the library, only the reply goes out.
@MainActor
struct ThreadPosting {
    let database: AppDatabase
    var now: () -> Date = Date.init

    /// Posts the parts of the thread that are not posted yet. `existing` is the records of the
    /// clip on the site.
    func post(_ thread: ClipThread, clipId: Int64, existing: [Post], with poster: any SitePoster,
              progress: @escaping @MainActor @Sendable (String) -> Void) async throws {
        let platform = poster.site.rawValue
        var first = existing.first { $0.part == 1 && $0.status == .posted }.flatMap(RemotePost.init)

        if first == nil {
            first = try await part(1, clipId: clipId, platform: platform) {
                try await poster.postClip(thread, progress: progress)
            }
        }
        guard let first, thread.reply != nil,
              !existing.contains(where: { $0.part == 2 && $0.status == .posted }) else { return }
        _ = try await part(2, clipId: clipId, platform: platform) {
            try await poster.postReply(thread, to: first, progress: progress)
        }
    }

    /// Records the part as pending, posts it, then records the result.
    private func part(_ number: Int, clipId: Int64, platform: String,
                      send: () async throws -> RemotePost) async throws -> RemotePost {
        try database.savePost(Post(clipId: clipId, platform: platform, part: number, status: .pending))
        do {
            let remote = try await send()
            try database.savePost(Post(clipId: clipId, platform: platform, part: number, status: .posted,
                                       url: remote.url, remoteId: remote.remoteIdJSON, postedAt: now()))
            return remote
        } catch {
            _ = try? database.savePost(Post(clipId: clipId, platform: platform, part: number, status: .failed,
                                            error: error.localizedDescription))
            throw error
        }
    }

    /// Deletes the posts on the site, the reply first, then removes the records. When a delete
    /// fails, the records of the posts that are still on the site stay.
    func delete(clipId: Int64, existing: [Post], with poster: any SitePoster) async throws {
        for post in existing.sorted(by: { $0.part > $1.part }) {
            if post.status == .posted, let remote = RemotePost(post) {
                try await poster.delete(remote)
            }
            if let id = post.id { try database.deletePost(id: id) }
        }
    }
}
