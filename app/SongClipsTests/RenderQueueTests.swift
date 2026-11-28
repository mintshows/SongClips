import Foundation
import Testing
@testable import SongClips

/// An engine for the tests. Each job waits until the test finishes or fails it. No test runs
/// the real engine.
@MainActor
final class FakeRenderEngine {
    private var waiting: [UUID: CheckedContinuation<ClipSummary, Error>] = [:]
    private(set) var started: [String] = []

    func run(_ job: RenderJob, update: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> ClipSummary {
        started.append(job.title)
        update(.render, "Rendering the video… 50 %")
        let id = job.id
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting[id] = $0 }
        } onCancel: {
            Task { @MainActor in self.waiting.removeValue(forKey: id)?.resume(throwing: CancellationError()) }
        }
    }

    var isWaiting: Int { waiting.count }

    func finish(_ job: RenderJob, with summary: ClipSummary) {
        waiting.removeValue(forKey: job.id)?.resume(returning: summary)
    }

    func fail(_ job: RenderJob, _ message: String) {
        waiting.removeValue(forKey: job.id)?.resume(throwing: EngineError(message: message))
    }
}

/// Background renders (issue #69).
@Suite("Render queue") @MainActor
struct RenderQueueTests {
    private func draft(_ title: String) -> ClipDraft {
        ClipDraft(songId: 1, sourceId: 1, title: title, artist: "Artist", startSeconds: 0, lengthSeconds: 15, fadeIn: 0, fadeOut: 0)
    }

    private func summary(id: Int64) -> ClipSummary {
        var clip = Clip(songId: 1, startSeconds: 0, lengthSeconds: 15)
        clip.id = id
        return ClipSummary(clip: clip, song: Song(artist: "Artist", title: "Song"), source: nil, renders: [], posts: [])
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
    }

    @Test func newestDoneJobGetsTheFirstFocus() async throws {
        let engine = FakeRenderEngine()
        let queue = RenderQueue(runner: engine.run, showProgress: { _ in }, finished: { _ in })
        #expect(queue.newestDoneJob == nil)

        let first = queue.start(draft: draft("One"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        let second = queue.start(draft: draft("Two"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        #expect(queue.newestDoneJob == nil, "A running job has no Show in Library button")

        engine.finish(first, with: summary(id: 41))
        await settle()
        #expect(queue.newestDoneJob === first, "The done job, while the next one runs")

        engine.finish(second, with: summary(id: 42))
        await settle()
        #expect(queue.newestDoneJob === second, "The newest done job, at the top of the list")

        let third = queue.start(draft: draft("Three"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        engine.fail(third, "No audio")
        await settle()
        #expect(queue.newestDoneJob === second, "A failed job has no Show in Library button")

        queue.clearFinished()
        #expect(queue.newestDoneJob == nil)
    }

    @Test func jobsRunOneAfterTheOther() async throws {
        let engine = FakeRenderEngine()
        var progress: [Double?] = []
        var finished: [String] = []
        let queue = RenderQueue(runner: engine.run, showProgress: { progress.append($0) }, finished: { finished.append($0.title) })

        let first = queue.start(draft: draft("One"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        let second = queue.start(draft: draft("Two"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        #expect(first.state == .running)
        #expect(second.state == .waiting)
        #expect(engine.started == ["One"])
        #expect(abs(first.progress - 0.7) < 0.001, "Render step at 50 %: 0.6 + 0.2 × 0.5")
        #expect(first.progressText == "Rendering the video · 70 %", "The text shows the same value as the bar")
        #expect(second.progressText == "Waiting")
        #expect(queue.overallProgress != nil)

        engine.finish(first, with: summary(id: 41))
        await settle()
        #expect(first.state == .done(41))
        #expect(first.clipId == 41)
        #expect(second.state == .running)
        #expect(finished == ["One"])

        engine.finish(second, with: summary(id: 42))
        await settle()
        #expect(queue.activeJobs.isEmpty)
        #expect(queue.overallProgress == nil)
        #expect(progress.last == .some(nil), "The Dock shows the plain icon again")
        #expect(finished == ["One", "Two"])
    }

    @Test func aFailedJobShowsItsErrorAndCanRunAgain() async throws {
        let engine = FakeRenderEngine()
        var finished = 0
        let queue = RenderQueue(runner: engine.run, finished: { _ in finished += 1 })
        let job = queue.start(draft: draft("One"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        engine.fail(job, "No audio")
        await settle()
        #expect(job.errorMessage == "No audio")
        #expect(job.stateText == "Not made")
        #expect(job.progressText == "Not made")
        #expect(finished == 1, "A failed job also sends a notification")

        queue.tryAgain(job)
        await settle()
        #expect(job.state == .running)
        #expect(engine.started == ["One", "One"])
        engine.finish(job, with: summary(id: 7))
        await settle()
        #expect(job.clipId == 7)
    }

    @Test func cancelStopsTheJobAndStartsTheNext() async throws {
        let engine = FakeRenderEngine()
        var finished = 0
        let queue = RenderQueue(runner: engine.run, finished: { _ in finished += 1 })
        let first = queue.start(draft: draft("One"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        let second = queue.start(draft: draft("Two"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        queue.cancel(first)
        await settle()
        #expect(first.state == .cancelled)
        #expect(second.state == .running)
        #expect(finished == 0, "No notification for a job the user stopped")
        queue.cancel(second)
        await settle()
        #expect(engine.isWaiting == 0)

        queue.clearFinished()
        #expect(queue.jobs.isEmpty)
    }

    @Test func aWaitingJobCanBeCancelled() async throws {
        let engine = FakeRenderEngine()
        let queue = RenderQueue(runner: engine.run)
        let first = queue.start(draft: draft("One"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        let second = queue.start(draft: draft("Two"), style: ClipStyle(), lyrics: [], artworkURL: nil)
        await settle()
        queue.cancel(second)
        engine.finish(first, with: summary(id: 1))
        await settle()
        #expect(engine.started == ["One"], "The cancelled job never starts")
        queue.cancel(first)
        #expect(first.state == .done(1), "A done job does not change")
    }

    @Test func theProgressTextShowsTheStepAndTheWholeJob() {
        #expect(RenderJob.progressText(step: .render, progress: 0.68) == "Rendering the video · 68 %")
        #expect(RenderJob.progressText(step: .lookup, progress: 0) == "Looking up the album · 0 %")
        #expect(RenderJob.progressText(step: .links, progress: 0.8049) == "Finding streaming links · 80 %")
        #expect(RenderJob.progressText(step: .render, progress: 1.2) == "Rendering the video · 100 %")
    }

    @Test func theRenderPercentComesFromTheMessage() {
        #expect(RenderJob.percent(in: "Rendering the video… 42 %") == 0.42)
        #expect(RenderJob.percent(in: "Rendering the video…") == nil)
        #expect(RenderJob.percent(in: "Rendering the video… 100 %") == 1)
    }

    @Test func makeAddsTheStyleAndLyricsToTheQueue() throws {
        let database = try AppDatabase.inMemory()
        let song = try database.saveSong(Song(artist: "A", title: "S", artworkURL: "https://example.com/a.jpg"))
        let source = try database.saveSource(Source(songId: song.id!, youtubeId: "v", url: "https://youtu.be/v", title: "V"))
        try database.saveLyrics(SongLyrics(songId: song.id!, editedText: "[00:02.00]One"))
        let draft = ClipDraft(songId: song.id!, sourceId: source.id!, title: "S", artist: "A",
                              startSeconds: 0, lengthSeconds: 15, fadeIn: 0, fadeOut: 0)
        let model = MakeModel(draft: draft, database: database, style: ClipStyle(layout: .vinyl, lyrics: .karaoke))
        let engine = FakeRenderEngine()
        let queue = RenderQueue(runner: engine.run)
        let job = model.make(in: queue)
        #expect(queue.jobs.count == 1)
        #expect(job.style.layout == .vinyl)
        #expect(job.lyrics.map(\.text) == ["One"])
        #expect(job.artworkURL?.absoluteString == "https://example.com/a.jpg")
        queue.cancel(job)
    }
}
