import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case newClip = "New clip"
    case library = "Library"
    case browser = "Post in browser"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .newClip: "plus"
        case .library: "square.grid.2x2"
        case .browser: "globe"
        }
    }
}

struct ContentView: View {
    var database: AppDatabase

    @State private var selection: SidebarItem? = .newClip
    // Kept here, so the search stays when you visit another sidebar item.
    @State private var findModel = FindModel()
    @State private var newClipPath: [NewClipRoute] = []
    @State private var library: LibraryModel
    @Environment(\.openSettings) private var openSettings

    init(database: AppDatabase) {
        self.database = database
        _library = State(initialValue: LibraryModel(database: database))
    }

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.symbol)
                    .badge(item == .library ? library.summaries.count : 0)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            switch selection ?? .newClip {
            case .newClip:
                NewClipFlow(model: findModel, path: $newClipPath)
            case .library:
                LibraryView(model: library) {
                    newClipPath.removeAll()
                    selection = .newClip
                }
            case .browser:
                ContentUnavailableView("Post in browser", systemImage: "globe",
                                       description: Text("Browser tabs for X, Facebook, Instagram and Threads. Coming in M2."))
            }
        }
        .navigationTitle(AppInfo.name)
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
            if library.notice != nil { selection = .library }
        }
        #if DEBUG
        .onAppear {
            // Test hook: -SCOpenLibrary YES opens the Library and selects the newest clip.
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary") { selection = .library }
            DebugSnapshot.scheduleIfRequested()
            // Test hook: -SCOpenSettings YES opens the Settings window.
            if UserDefaults.standard.bool(forKey: "SCOpenSettings") { openSettings() }
        }
        .onChange(of: library.summaries.first?.clip.id) { _, id in
            if UserDefaults.standard.bool(forKey: "SCOpenLibrary"), library.selectedClipID == nil {
                library.selectedClipID = id
            }
            if let first = library.summaries.first { debugSnapshotDetail(first) }
        }
        #endif
    }
}

#Preview {
    if let database = try? AppDatabase.inMemory() {
        ContentView(database: database)
    }
}
