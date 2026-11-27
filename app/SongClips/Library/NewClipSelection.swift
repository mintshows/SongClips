import Foundation

/// Decides when the Library selects a clip that is done rendering (issue #89).
///
/// The app selects the new clip, but it does not take away a selection that the user made after
/// Make Clip. So each job keeps the Library selection of the time when it started. When the job
/// is done and the selection did not change, the new clip becomes the selection. When more jobs
/// render one after the other, each new clip is selected in turn.
struct NewClipSelection {
    /// The part of a render job that this type looks at.
    struct Job: Equatable {
        var id: UUID
        var isActive: Bool
        /// The clip in the library, when the job is done.
        var clipId: Int64?
    }

    /// The Library selection when each active job started.
    private var before: [UUID: Set<Int64>] = [:]

    /// The number of jobs that wait for their clip.
    var count: Int { before.count }

    /// Follows the jobs from `old` to `new`. Returns the clip to select, or nil to keep the selection.
    mutating func update(from old: [Job], to new: [Job], selection: Set<Int64>) -> Int64? {
        let previous = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A new job, or a job that starts again after Try Again.
        for job in new where job.isActive && previous[job.id]?.isActive != true {
            before[job.id] = selection
        }
        var current = selection
        var chosen: Int64?
        for job in new {
            guard let clip = job.clipId, previous[job.id]?.clipId == nil,
                  let old = before.removeValue(forKey: job.id), old == current else { continue }
            current = [clip]
            chosen = clip
            // The jobs that started with the same selection follow the new one, so they select their clip too.
            for (id, value) in before where value == old { before[id] = current }
        }
        // A failed, cancelled or removed job selects nothing.
        let active = Set(new.filter(\.isActive).map(\.id))
        before = before.filter { active.contains($0.key) }
        return chosen
    }
}

extension RenderJob {
    var selectionMark: NewClipSelection.Job { .init(id: id, isActive: isActive, clipId: clipId) }
}
