import SwiftUI

/// A place in the sidebar (issue #71). On the Mac a sidebar lists places, not actions, so
/// New Clip is a toolbar button and File › New Clip.
enum SidebarItem: Hashable {
    /// The clip that you make now: the Find, Clip and Make steps.
    case newClip
    /// The Library, with one group: all clips, a post state or a format.
    case library(LibraryFilter)
    case browser
}

struct ContentView: View {
    var database: AppDatabase

    @State private var selection: SidebarItem? = .newClip
    // Kept here, so the search stays when you visit another sidebar item.
    @State private var findModel = FindModel()
    @State private var newClipPath: [NewClipRoute] = []
    @State private var library: LibraryModel
    @State private var posting: PostingCenter
    @State private var browser: BrowserModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.renderQueue) private var renders

    init(database: AppDatabase) {
        self.database = database
        let posting = PostingCenter(database: database, accounts: AppAccounts())
        _posting = State(initialValue: posting)
        _library = State(initialValue: LibraryModel(database: database, posting: posting))
        _browser = State(initialValue: BrowserModel(database: database))
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if showsClipInProgress {
                    Label(clipInProgressTitle, systemImage: "waveform")
                        .tag(SidebarItem.newClip)
                        .help("The clip that you make now")
                }
                Section("Library") {
                    ForEach(LibraryFilter.postStates) { filter in
                        sidebarRow(filter)
                    }
                }
                // A format group shows when it has clips, as the media types in Photos.
                if !visibleFormats.isEmpty {
                    Section("Formats") {
                        ForEach(visibleFormats) { filter in
                            sidebarRow(filter)
                        }
                    }
                }
                Section("Post") {
                    Label("Post in Browser", systemImage: "globe")
                        .tag(SidebarItem.browser)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            switch selection ?? .newClip {
            case .newClip:
                NewClipFlow(model: findModel, path: $newClipPath)
            case .library:
                LibraryView(model: library, onNewClip: newClip)
            case .browser:
                BrowserView(model: browser, summaries: library.summaries)
            }
        }
        .environment(\.openBrowserTab, OpenBrowserTabAction { site, url, clipId in
            browser.open(site, url: url, clipId: clipId, summaries: library.summaries)
            selection = .browser
        })
        .environment(\.postingCenter, posting)
        .focusedSceneValue(\.appActions, AppActions(
            newClip: newClip,
            show: { selection = $0 },
            importOldClips: {
                selection = .library(.all)
                Task { await library.importOldClips() }
            },
            isImporting: library.isImporting))
        .navigationTitle(AppInfo.name)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button(action: newClip) {
                    Label("New Clip", systemImage: "plus")
                }
                .help("Make a new clip (⌘N)")
            }
            if let renders, !renders.jobs.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    RenderJobsButton(queue: renders, onShow: showInLibrary)
                }
            }
        }
        .onChange(of: selection) { _, item in
            if case .library(let filter) = item { library.filter = filter }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showClipInLibrary)) { note in
            if let id = note.object as? Int64 { showInLibrary(id) }
        }
        .tint(.orange)
        .task { await library.observe() }
        .task {
            // Issue #9: import the clips from the old scripts once, at first launch.
            let key = "didImportOldClips"
            // Not while unit tests run: the tests start the app, and the import changes the real library.
            guard !UserDefaults.standard.bool(forKey: key),
                  ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            await library.importOldClips(automatic: true)
            UserDefaults.standard.set(true, forKey: key)
            if library.notice != nil { selection = .library(.all) }
        }
        #if DEBUG
        .onAppear {
            // Test hook: -SCOpenLibrary YES opens the Library and selects the newest clip.
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary") { selection = .library(.all) }
            // Test hook: -SCLibraryGroup 9:16 opens the Library group of that format.
            if let format = UserDefaults.standard.string(forKey: "SCLibraryGroup").flatMap(ClipFormat.init(rawValue:)) {
                selection = .library(.format(format))
            }
            // Test hook: -SCOpenBrowser x|threads|instagram|facebook opens Post in Browser on that site.
            if let site = UserDefaults.standard.string(forKey: "SCOpenBrowser").flatMap(SocialSite.init(rawValue:)) {
                browser.selectedSite = site
                selection = .browser
            }
            DebugSnapshot.scheduleIfRequested()
            DebugMenuDump.scheduleIfRequested()
            DebugMenuDump.openMenuIfRequested()
            // Test hook: -SCOpenSettings YES opens the Settings window.
            if UserDefaults.standard.bool(forKey: "SCOpenSettings") { openSettings() }
        }
        .onChange(of: renders?.jobs.count) {
            // Test hook: -SCLibraryAfterMake YES opens the Library when a clip starts to render.
            if UserDefaults.standard.bool(forKey: "SCLibraryAfterMake") { selection = .library(.all) }
        }
        .onChange(of: library.summaries.first?.clip.id) { _, id in
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary"), library.selection.isEmpty {
                library.selectedClipID = id
            }
            if let first = library.summaries.first { debugSnapshotDetail(first) }
        }
        #endif
    }

    /// Starts a new clip at the Find step.
    private func newClip() {
        newClipPath.removeAll()
        selection = .newClip
    }

    /// The sidebar shows the clip in progress while you make it, and when you go to another
    /// place in the middle of the steps, so you can go back to it.
    private var showsClipInProgress: Bool {
        selection == .newClip || !newClipPath.isEmpty
    }

    /// The song of the clip in progress, or "New Clip" at the Find step.
    private var clipInProgressTitle: String {
        for route in newClipPath {
            if case .clip(let target) = route { return target.title }
        }
        return "New Clip"
    }

    /// The format groups with clips. The selected group stays, also when it becomes empty.
    private var visibleFormats: [LibraryFilter] {
        LibraryFilter.formats.filter { library.count(for: $0) > 0 || selection == .library($0) }
    }

    private func sidebarRow(_ filter: LibraryFilter) -> some View {
        Label(filter.title, systemImage: filter.symbol)
            .badge(library.count(for: filter))
            .tag(SidebarItem.library(filter))
    }

    /// Opens the Library and selects the clip, for example after a click on a notification.
    private func showInLibrary(_ id: Int64) {
        selection = .library(.all)
        library.filter = .all
        library.searchText = ""
        library.selectedClipID = id
    }
}

#Preview {
    if let database = try? AppDatabase.inMemory() {
        ContentView(database: database)
    }
}
