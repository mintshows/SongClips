import SwiftUI
import WebKit

/// Screen 5: post in a built-in browser tab for X, Threads, Instagram and Facebook. Issue #16.
struct BrowserView: View {
    @Bindable var model: BrowserModel
    /// The library clips, newest first, for the clip menu.
    var summaries: [ClipSummary]

    var body: some View {
        let tab = model.tab(for: model.selectedSite)
        VStack(spacing: 0) {
            // Two groups: the app controls (the clip and the site), then the browser controls.
            ClipBar(model: model, summaries: summaries)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            SiteTabs(model: model)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            if model.clip != nil {
                // What to do on the site, so the video gets into the post (#168).
                PostSteps(model: model)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            Divider()
            AddressBar(tab: tab)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            Divider()
            WebViewHost(webView: tab.webView)
                .overlay(alignment: .bottomTrailing) { NoticeView(tab: tab).padding(16) }
        }
        .navigationTitle("Post in Browser")
        .navigationSubtitle(BrowserModel.subtitle(for: model.clip))
        .onAppear {
            model.update(summaries: summaries)
            model.loadFirstPage(on: model.selectedSite)
        }
        .onChange(of: model.selectedSite) { model.loadFirstPage(on: model.selectedSite) }
        .onChange(of: summaries) { model.update(summaries: summaries) }
    }
}

/// The clip to post: its cover (drag it into the page) and the clip menu.
private struct ClipBar: View {
    @Bindable var model: BrowserModel
    var summaries: [ClipSummary]

    var body: some View {
        HStack(spacing: 12) {
            if let clip = model.clip {
                ClipCover(summary: clip)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "film").font(.caption2).padding(2)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 3))
                    }
                    .onDrag {
                        model.videoURL.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider()
                    }
                    .help("Drag the video into the page")
                    .accessibilityLabel("Clip video. Drag it into the page.")
                VStack(alignment: .leading, spacing: 2) {
                    clipPicker
                    Text("Do the 3 steps below to post this clip on \(model.selectedSite.name).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Image(systemName: "film").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    clipPicker
                    // What to do now, so it is primary.
                    Text(BrowserModel.noClipHint)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// A standard popup button with the clips. With no clip, it reads "Choose a Clip…".
    private var clipPicker: some View {
        Picker("Clip:", selection: Binding(get: { model.clipId },
                                           set: { model.choose(clipId: $0, in: summaries) })) {
            Text(BrowserModel.noClipTitle).tag(Int64?.none)
            Divider()
            ForEach(model.menuClips(from: summaries), id: \.clip.id) { summary in
                Text(BrowserModel.menuTitle(of: summary)).tag(summary.clip.id)
            }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .disabled(summaries.isEmpty)
        .help("Choose the clip to post")
    }
}

/// The 3 steps to post the clip on the selected site (#168), as one checklist strip (#181):
/// copy the text, add the video, mark the post. A thin rule joins the steps. Only the button of the
/// next step has the accent color, a done step has a green checkmark and dims, and one line under
/// the strip says what to do next.
private struct PostSteps: View {
    @Bindable var model: BrowserModel
    @State private var showsMarkSheet = false
    @State private var postURL = ""
    @State private var copied = false

    var body: some View {
        let site = model.selectedSite
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StepItem(number: 1, title: site.fillsInText ? "Start the post with the text" : "Copy the text",
                         state: state(.pasteText)) {
                    if site.fillsInText && !model.isSkipped(.pasteText) { newPostButton } else { copyButton }
                }
                StepRule()
                StepItem(number: 2, title: "Add the video", state: state(.addVideo)) {
                    dragChip
                }
                StepRule()
                StepItem(number: 3, title: "Mark as posted", state: state(.markPosted)) {
                    markButton
                }
                Spacer(minLength: 0)
            }
            hint(on: site)
        }
        .sheet(isPresented: $showsMarkSheet) {
            MarkPostedSheet(site: model.selectedSite, url: $postURL) {
                model.markPosted(on: model.selectedSite, url: postURL)
                showsMarkSheet = false
            } onCancel: {
                showsMarkSheet = false
            }
        }
    }

    private func state(_ step: BrowserModel.PostStep) -> StepState {
        let site = model.selectedSite
        if model.isSkipped(step) { return .skipped }
        if model.isDone(step, on: site) { return .done }
        return model.currentStep(on: site) == step ? .next : .waiting
    }

    /// One line, so the site page keeps its height. "Next:" is bold until the clip is posted.
    private func hint(on site: SocialSite) -> some View {
        let posted = model.currentStep(on: site) == nil
        let label = Text(posted ? "" : "Next: ").fontWeight(.semibold).foregroundStyle(.primary)
        let detail = Text(model.stepHint(on: site)).foregroundStyle(posted ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
        return Text("\(label)\(detail)")
            .font(.callout)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(model.stepHint(on: site))
    }

    /// On X and Threads: opens a new post with the text in it (#180). Its menu also has Copy Text,
    /// for a post that the user starts on the page.
    private var newPostButton: some View {
        let site = model.selectedSite
        let filled = model.hasFilledText(on: site)
        return Menu {
            Button("Copy Text") {
                model.copyText()
                copied = true
            }
        } label: {
            Label(copied ? "Copied" : filled ? "Text in Post" : "New Post with Text",
                  systemImage: copied || filled ? "checkmark" : "square.and.pencil")
        } primaryAction: {
            model.startPost(on: site)
        }
        .menuStyle(.button)
        .stepButtonStyle(prominent: state(.pasteText) == .next)
        .fixedSize()
        .help(filled ? "Open a new post with the text again" : "Open a new post on \(site.name) with the caption and the links in it")
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(3))
            copied = false
        }
    }

    private var copyButton: some View {
        let skipped = model.isSkipped(.pasteText)
        let isNext = state(.pasteText) == .next
        return Button {
            model.copyText()
            copied = true
        } label: {
            if skipped {
                // The badge already shows a dash, so the button has no icon.
                Text("Nothing to Paste")
            } else {
                Label(copied ? "Copied" : "Copy Text", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
        }
        .stepButtonStyle(prominent: isNext)
        .disabled(skipped)
        .help(skipped ? "This clip has no caption or links" : model.postText)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(3))
            copied = false
        }
    }

    @ViewBuilder private var dragChip: some View {
        if let url = model.videoURL {
            let done = state(.addVideo) == .done
            Label(done ? "Video Added" : "Drag the Video", systemImage: done ? "checkmark" : "film")
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .fixedSize()
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                .help("Drag this into the post on the page to attach the video")
                .accessibilityLabel("Video of the clip. Drag it into the post.")
        }
    }

    @ViewBuilder private var markButton: some View {
        let site = model.selectedSite
        if model.isPosted(on: site) {
            Menu {
                if let link = model.post(on: site)?.url.flatMap(URL.init(string:)) {
                    Link("View Post", destination: link)
                }
                if model.post(on: site)?.status == .marked {
                    Button("Mark as Not Posted") { model.unmarkPosted(on: site) }
                }
            } label: {
                Label("Posted on \(site.name)", systemImage: "checkmark.circle.fill")
            }
            .fixedSize()
        } else {
            Button {
                postURL = model.suggestedPostURL(for: site)
                showsMarkSheet = true
            } label: {
                Label("Mark as Posted", systemImage: "checkmark.circle")
            }
            .stepButtonStyle(prominent: state(.markPosted) == .next)
            .help("Record that the clip is posted on \(site.name)")
        }
    }
}

private enum StepState {
    case waiting, next, done, skipped
}

/// One step of the strip: a number (a checkmark when done, a dash when skipped) and its control.
private struct StepItem<Control: View>: View {
    var number: Int
    var title: String
    var state: StepState
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().fill(badgeColor)
                switch state {
                case .done: Image(systemName: "checkmark").font(.caption2.weight(.bold))
                case .skipped: Image(systemName: "minus").font(.caption2.weight(.bold))
                case .next, .waiting: Text("\(number)").font(.caption.weight(.bold))
                }
            }
            .foregroundStyle(state == .waiting || state == .skipped ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
            control
        }
        .fixedSize()
        .opacity(state == .done || state == .skipped ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(number), \(title)\(stateLabel)")
    }

    private var stateLabel: String {
        switch state {
        case .done: ", done"
        case .skipped: ", nothing to do"
        case .next: ", next"
        case .waiting: ""
        }
    }

    private var badgeColor: Color {
        switch state {
        case .done: .green
        case .next: .accentColor
        case .waiting, .skipped: Color.secondary.opacity(0.2)
        }
    }
}

/// The thin rule between two steps. It grows with the window, up to 160 points, so the steps
/// stay together on a wide window.
private struct StepRule: View {
    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.25))
            .frame(minWidth: 12, maxWidth: 160)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

private extension View {
    /// The button of the next step has the accent color. The other buttons are plain.
    @ViewBuilder func stepButtonStyle(prominent: Bool) -> some View {
        if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }
}

/// Asks for the address of the post. It is optional.
private struct MarkPostedSheet: View {
    var site: SocialSite
    @Binding var url: String
    var onMark: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mark as posted on \(site.name)").font(.headline)
            TextField("Address of the post (optional)", text: $url, prompt: Text("https://…"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 420)
            Text("With the address, the Library can open the post. Open the post in the tab first, and the address fills in.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 420, alignment: .leading)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button("Mark as Posted", action: onMark).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

/// The site tabs, with the post status of the clip on each site.
private struct SiteTabs: View {
    @Bindable var model: BrowserModel
    @State private var showsLoginHelp = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SocialSite.builtInBrowserSites) { site in
                let selected = model.selectedSite == site
                Button {
                    model.selectedSite = site
                } label: {
                    HStack(spacing: 6) {
                        SiteIcon(site: site, size: 15)
                        Text(site.name)
                        if model.clip != nil {
                            if model.isPosted(on: site) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    .accessibilityLabel("Posted")
                            } else {
                                Circle().fill(.orange).frame(width: 7, height: 7)
                                    .accessibilityLabel("Not posted")
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(selected ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                                in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilityLabel(for: site))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            HelpLink { showsLoginHelp = true }
                .controlSize(.small)
                .help("About the logins")
                .popover(isPresented: $showsLoginHelp, arrowEdge: .bottom) {
                    Text("You stay logged in to each site between launches.")
                        .padding()
                }
                .padding(.leading, 6)
            Spacer()
        }
    }

    /// The name of the site, and the post status when a clip is chosen.
    private func accessibilityLabel(for site: SocialSite) -> String {
        guard model.clip != nil else { return site.name }
        return "\(site.name), \(model.isPosted(on: site) ? "posted" : "not posted")"
    }
}

/// Back, forward, reload, the page address, and Open in Safari.
private struct AddressBar: View {
    var tab: BrowserTab

    var body: some View {
        HStack(spacing: 8) {
            Button { tab.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                .disabled(!tab.canGoBack)
                .help("Back")
                .accessibilityLabel("Back")
            Button { tab.webView.goForward() } label: { Image(systemName: "chevron.forward") }
                .disabled(!tab.canGoForward)
                .help("Forward")
                .accessibilityLabel("Forward")
            Button {
                if tab.isLoading { tab.webView.stopLoading() } else if tab.hasPage { tab.webView.reload() } else { tab.loadHomeIfEmpty() }
            } label: {
                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
            }
            .help(tab.isLoading ? "Stop" : "Reload")
            .accessibilityLabel(tab.isLoading ? "Stop" : "Reload")
            Button {
                if let home = tab.site.homeURL { tab.load(home) }
            } label: { Image(systemName: "house") }
                .help("Go to the \(tab.site.name) home page")
                .accessibilityLabel("Home")

            Text(tab.url?.absoluteString ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))

            if tab.isLoading { ProgressView().controlSize(.small) }
            Button {
                if let url = tab.url { NSWorkspace.shared.open(url) }
            } label: {
                Image(systemName: "safari")
            }
            .disabled(tab.url == nil)
            .help("Open this page in your default browser")
            .accessibilityLabel("Open in default browser")
        }
        .buttonStyle(.borderless)
    }
}

/// A message from the tab, for example after the site asked for a file.
private struct NoticeView: View {
    var tab: BrowserTab

    var body: some View {
        if let text = tab.errorMessage ?? tab.notice {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: tab.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(tab.errorMessage == nil ? .green : .orange)
                Text(text).fixedSize(horizontal: false, vertical: true)
                Button {
                    tab.notice = nil
                    tab.errorMessage = nil
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Close the message")
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: 380, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .shadow(radius: 8)
            .task(id: text) {
                // The message about the file goes away after a while; an error stays.
                guard tab.errorMessage == nil else { return }
                try? await Task.sleep(for: .seconds(8))
                tab.notice = nil
            }
        }
    }
}

/// Shows a web view that a tab keeps, so the page stays when the view goes away.
private struct WebViewHost: NSViewRepresentable {
    var webView: WKWebView

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(to: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        if webView.superview !== container { attach(to: container) }
    }

    private func attach(to container: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)
    }
}
