import SwiftUI

extension EnvironmentValues {
    /// The one render queue of the app (issue #69).
    @Entry var renderQueue: RenderQueue? = nil
}

/// The toolbar button for the render jobs, as the downloads button of Safari. It shows when
/// the queue has a job, with a ring for the progress. The popover lists the jobs.
struct RenderJobsButton: View {
    var queue: RenderQueue
    /// Opens a made clip in the Library.
    var onShow: (Int64) -> Void

    @State private var showsList = false
    @State private var lastCount = 0

    var body: some View {
        Button {
            showsList.toggle()
        } label: {
            Label {
                Text("Clips in Progress")
            } icon: {
                if let progress = queue.overallProgress {
                    ProgressRing(progress: progress)
                } else if queue.jobs.contains(where: { $0.errorMessage != nil }) {
                    Image(systemName: "exclamationmark.triangle")
                } else {
                    Image(systemName: "checkmark.circle")
                }
            }
        }
        .help("The clips that the app makes")
        .popover(isPresented: $showsList, arrowEdge: .bottom) {
            RenderJobList(queue: queue) { id in
                showsList = false
                onShow(id)
            }
        }
        // A new job opens the list, so the user sees where the clip went.
        .onChange(of: queue.jobs.count) { old, new in
            if new > old { showsList = true }
        }
        // The button appears with the first job, so onChange does not see that job.
        .task {
            // Wait until the toolbar item is in the window, else the popover does not open.
            try? await Task.sleep(for: .milliseconds(300))
            if let newest = queue.jobs.last, newest.isActive, newest.startedAt.timeIntervalSinceNow > -3 {
                showsList = true
            }
        }
    }
}

/// A small ring that fills with the progress.
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 2.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.03, progress))
                .stroke(.tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: progress)
        }
        .padding(lineWidth / 2)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

/// The list of jobs in the popover.
struct RenderJobList: View {
    var queue: RenderQueue
    var onShow: (Int64) -> Void
    /// The height of the rows, for the height of the list.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Render Jobs").font(.headline)
                Spacer()
                // The plain action. Show in Library in a done row is the stronger one.
                Button("Clear Finished") { queue.clearFinished() }
                    .buttonStyle(.borderless)
                    .disabled(!queue.jobs.contains { !$0.isActive })
                    .help("Remove the finished clips from this list")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            if queue.jobs.isEmpty {
                Text("No clips in progress.")
                    .foregroundStyle(.secondary)
                    .padding(14)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(queue.jobs.reversed()) { job in
                            RenderJobRow(job: job, queue: queue, onShow: onShow)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            Divider()
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                // As high as the jobs, so a short list leaves no empty band. A long list scrolls.
                .frame(height: min(listHeight, 360))
            }
            // The note is only for a job that waits or runs.
            if !queue.activeJobs.isEmpty {
                Text("Clips render one at a time. You can start the next clip now.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }
        }
        .frame(width: 360)
        // A solid background, so bright artwork behind the popover does not show through.
        .background(.background)
    }
}

/// One job: the artwork, the song, the step and the progress, and its buttons.
struct RenderJobRow: View {
    var job: RenderJob
    var queue: RenderQueue
    var onShow: (Int64) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: job.artworkURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 4).fill(.quaternary)
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(job.title).font(.callout.bold()).lineLimit(1)
                Text("\(job.artist) · \(job.style.format.label)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                switch job.state {
                case .waiting, .running:
                    // The bar and the text show one value: the share of the whole job.
                    ProgressView(value: job.progress)
                        .progressViewStyle(.linear)
                    // The status of the job is primary text, not metadata.
                    Text(job.progressText)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                case .done:
                    JobStatusLabel(text: "Saved in the library", systemImage: "checkmark.circle.fill", color: .green)
                case .failed(let message):
                    JobStatusLabel(text: message, systemImage: "xmark.octagon.fill", color: .red)
                        .lineLimit(3)
                        .textSelection(.enabled)
                case .cancelled:
                    Text("Cancelled").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            buttons
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var buttons: some View {
        switch job.state {
        case .waiting, .running:
            Button("Cancel") { queue.cancel(job) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Cancel Render")
                .accessibilityLabel("Cancel Render")
        case .done(let id):
            Button("Show in Library") { onShow(id) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Show the clip in the Library")
        case .failed, .cancelled:
            Button("Try Again") { queue.tryAgain(job) }
        }
    }
}

/// The result of a job: the text in a semantic color, and the color only on the symbol.
private struct JobStatusLabel: View {
    var text: String
    var systemImage: String
    var color: Color

    var body: some View {
        Label {
            Text(text).foregroundStyle(.primary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(color)
        }
        .font(.caption)
    }
}
