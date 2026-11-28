import Foundation
import Testing
@testable import SongClips

/// The login page callback. `ASWebAuthenticationSession` calls its completion handler on a
/// background queue. Before the fix, the handler was isolated to the main actor, and the app
/// stopped with a crash at the end of a Mastodon login.
@Suite("Web login callback")
struct WebAuthenticatorTests {
    @Test func theCallbackGivesTheURLOnABackgroundQueue() async throws {
        let url = try #require(URL(string: "songclips://oauth?code=abc"))
        let result = try await withCheckedThrowingContinuation { continuation in
            let handler = WebAuthenticator.completion(resuming: continuation)
            DispatchQueue.global().async { handler(url, nil) }
        }
        #expect(result == url)
    }

    @Test func theCallbackGivesTheErrorOnABackgroundQueue() async {
        await #expect(throws: CancellationError.self) {
            _ = try await withCheckedThrowingContinuation { continuation in
                let handler = WebAuthenticator.completion(resuming: continuation)
                DispatchQueue.global().async { handler(nil, nil) }
            }
        }
    }
}
