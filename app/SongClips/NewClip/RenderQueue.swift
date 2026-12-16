import Foundation
import Observation

// Clips render in the background (issue #69). Make adds a job to the one queue of the app and
// goes back at once, so the user can start the next clip. The jobs run one after the other.

/// One clip that the app makes.
@Observable @MainActor
final class RenderJob: Identifiable {
    enum State: Equatable {
        /// Another job runs first.
        case waiting
        case running
        /// The clip is in the library, with this ID.
        case done(Int64)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let draft: ClipDraft
    let style: ClipStyle
    let lyrics: [TimedLyric]
    /// The iTunes artwork of the song, for the job list and the Library card.
    let artworkURL: URL?
    let startedAt = Date()

    fileprivate(set) var state: State = .waiting
    /// The step that runs now. Nil before the first step.
    fileprivate(set) var step: MakeStep?
    /// The last message from the engine, for example "Rendering the video… 42 %".
    fileprivate(set) var message = ""
    fileprivate var task: Task<Void, Never>?

    init(draft: ClipDraft, style: ClipStyle, lyrics: [TimedLyric], artworkURL: URL?) {
        self.draft = draft
        self.style = style
        self.lyrics = lyrics
        self.artworkURL = artworkURL
    }

    var title: String { draft.title }
    var artist: String { draft.artist }

    /// True while the job waits or runs.
    var isActive: Bool { state == .waiting || state == .running }

    var clipId: Int64? {
        if case .done(let id) = state { return id }
        return nil
    }

    var errorMessage: String? {
        if case .failed(let message) = state { return message }
        return nil
    }

    /// The share of the work that is done, from 0 to 1. The render step counts its own percent.
    var progress: Double {
        switch state {
        case .waiting, .cancelled, .failed: return 0
        case .done: return 1
        case .running: break
        }
        guard let step else { return 0 }
        let stepShare = 1 / Double(MakeStep.allCases.count - 1)
        if step == .render, let percent = Self.percent(in: message) {
            return step.fraction + stepShare * percent
        }
        return step.fraction
    }

    /// A short state for the job list, for example "Render the video" or "Waiting".
    var stateText: String {
        switch state {
        case .waiting: "Waiting"
        case .running: step?.label ?? "Starting"
        case .done: "Done"
        case .failed: "Not made"
        case .cancelled: "Cancelled"
        }
    }

    /// The text under the progress bar. While the job runs, it is the step and the share of the
    /// whole job, the same value as the bar: "Rendering the video · 68 %". Else it is `stateText`.
    var progressText: String {
        guard state == .running, let step else { return stateText }
        return Self.progressText(step: step, progress: progress)
    }

    /// "Rendering the video · 68 %" for the render step at 0.68.
    static func progressText(step: MakeStep, progress: Double) -> String {
        "\(step.runningLabel) · \(Int((min(1, max(0, progress)) * 100).rounded())) %"
    }

    /// 0.42 for "Rendering the video… 42 %".
    static func percent(in message: String) -> Double? {
        guard let match = message.firstMatch(of: #/(\d{1,3}) %$/#), let value = Double(match.1) else { return nil }
        return min(1, value / 100)
    }

    fileprivate func apply(step newStep: MakeStep?, message text: String) {
        guard state == .running else { return }
        if let newStep { step = newStep }
        let text = text.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { message = text }
    }
}

extension MakeStep {
    /// The step while it runs, for the job list and the Library card.
    var runningLabel: String {
        switch self {
        case .lookup: "Looking up the album"
        case .download: "Cutting the audio"
        case .artwork: "Getting the artwork"
        case .render: "Rendering the video"
        case .links: "Finding streaming links"
        case .done: "Done"
        }
    }
}

/// The render jobs of the app. There is one queue for all windows.
@Observable @MainActor
final class RenderQueue {
    /// Makes the clip of the job and saves it in the library. `update` gives the engine steps.
    typealias Runner = @MainActor (RenderJob, _ update: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> ClipSummary

    private(set) var jobs: [RenderJob] = []
    private let runner: Runner
    /// Shows the progress of all active jobs, for example on the Dock icon. Nil: no job runs.
    private let showProgress: (Double?) -> Void
    /// Called when a job is done or failed, for example to send a notification.
    private let finished: (RenderJob) -> Void

    init(runner: @escaping Runner,
         showProgress: @escaping (Double?) -> Void = { _ in },
         finished: @escaping (RenderJob) -> Void = { _ in }) {
        self.runner = runner
        self.showProgress = showProgress
        self.finished = finished
    }

    /// The queue of the app: the engine makes the clips, the Dock shows the progress, and a
    /// notification tells when a clip is done.
    static func app(database: AppDatabase) -> RenderQueue {
        #if os(macOS)
        RenderQueue(runner: { job, update in try await engineRun(job, database: database, update: update) },
                    showProgress: DockProgress.show,
                    finished: RenderNotifications.send)
        #else
        // The iPhone keeps a clip that renders going for a short time after you leave the app.
        RenderQueue(runner: { job, update in
                        try await BackgroundRender.keepRunning(job.title) {
                            try await engineRun(job, database: database, update: update)
                        }
                    },
                    finished: RenderNotifications.send)
        #endif
    }

    var activeJobs: [RenderJob] { jobs.filter(\.isActive) }

    /// The newest job that is done. Its Show in Library button gets the focus when the job
    /// list opens. Nil when no job is done: then no button gets the focus.
    var newestDoneJob: RenderJob? { jobs.last { $0.clipId != nil } }

    /// The mean progress of the active jobs. Nil when no job waits or runs.
    var overallProgress: Double? {
        let active = activeJobs
        guard !active.isEmpty else { return nil }
        return active.map(\.progress).reduce(0, +) / Double(active.count)
    }

    /// Adds a job. It starts when the jobs before it are done.
    @discardableResult
    func start(draft: ClipDraft, style: ClipStyle, lyrics: [TimedLyric], artworkURL: URL?) -> RenderJob {
        let job = RenderJob(draft: draft, style: style, lyrics: lyrics, artworkURL: artworkURL)
        jobs.append(job)
        pump()
        return job
    }

    func cancel(_ job: RenderJob) {
        guard job.isActive else { return }
        job.task?.cancel()
        job.task = nil
        job.state = .cancelled
        pump()
    }

    /// Starts a failed or cancelled job again, at the end of the queue.
    func tryAgain(_ job: RenderJob) {
        guard !job.isActive, job.clipId == nil else { return }
        job.state = .waiting
        job.step = nil
        job.message = ""
        jobs.removeAll { $0 === job }
        jobs.append(job)
        pump()
    }

    /// Removes the jobs that are done, failed or cancelled from the list.
    func clearFinished() {
        jobs.removeAll { !$0.isActive }
        report()
    }

    func remove(_ job: RenderJob) {
        guard !job.isActive else { return }
        jobs.removeAll { $0 === job }
        report()
    }

    /// Starts the first waiting job when no job runs.
    private func pump() {
        defer { report() }
        guard !jobs.contains(where: { $0.state == .running }),
              let job = jobs.first(where: { $0.state == .waiting }) else { return }
        job.state = .running
        job.task = Task { [weak self, weak job] in
            guard let self, let job else { return }
            await self.run(job)
        }
    }

    private func run(_ job: RenderJob) async {
        do {
            let summary = try await runner(job) { step, message in
                Task { @MainActor [weak self, weak job] in
                    job?.apply(step: step, message: message)
                    self?.report()
                }
            }
            try Task.checkCancellation()
            guard job.state == .running, let id = summary.clip.id else { return }
            job.state = .done(id)
            job.step = .done
            finished(job)
        } catch {
            guard job.state == .running else { return }
            if error is CancellationError || Task.isCancelled {
                job.state = .cancelled
            } else {
                job.state = .failed(error.localizedDescription)
                finished(job)
            }
        }
        job.task = nil
        pump()
    }

    private func report() {
        showProgress(overallProgress)
    }

    // MARK: The engine

    /// Makes the clip with the engine, saves it in the library, and adds it to Photos when the
    /// setting is on. The files of a job that fails or stops are deleted.
    static func engineRun(_ job: RenderJob, database: AppDatabase,
                          update: @escaping @Sendable (MakeStep?, String) -> Void) async throws -> ClipSummary {
        let draft = job.draft
        let uuid = UUID().uuidString
        let folder = AppInfo.clipsFolder.appending(path: uuid, directoryHint: .isDirectory)
        do {
            guard let song = try database.song(id: draft.songId),
                  let source = try database.source(id: draft.sourceId) else {
                throw EngineError(message: "The song is no longer in the library.")
            }
            let audio = source.audioPath
                .map(AppInfo.fileURL(forLibraryPath:))
                .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            let request = MakeClipRequest(
                song: song, source: source,
                startSeconds: draft.startSeconds, lengthSeconds: draft.lengthSeconds,
                fadeIn: draft.fadeIn, fadeOut: draft.fadeOut, style: job.style, lyrics: job.lyrics,
                audioFile: audio, outputFolder: folder)

            let result = try await EngineAPI.makeClip(request, onStep: update)
            try Task.checkCancellation()

            let records = MadeClip.records(for: request, clipUUID: uuid, result: result)
            let saved = try database.insertClip(records.clip, renders: records.renders)
            let summary = ClipSummary(clip: saved.clip, song: song, source: source, renders: saved.renders, posts: [])
            if PhotosSettings.isEnabled, let video = summary.render(.video) {
                update(nil, (try? await PhotosSaver.save(video: AppInfo.fileURL(forLibraryPath: video.path)).message) ?? "")
            }
            return summary
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
