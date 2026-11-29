import SwiftUI

@main
struct SongClipsApp: App {
    /// The library database. Nil when it cannot open; the window then shows the error.
    private let database: Result<AppDatabase, Error> = Result { try AppDatabase.openShared() }
    /// The one render queue of the app, for all windows (issue #69).
    private let renders: RenderQueue?
    /// The one posting center of the app, so all windows show the posts that go out now.
    private let posting: PostingCenter?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        renders = (try? database.get()).map(RenderQueue.app(database:))
        posting = (try? database.get()).map { PostingCenter(database: $0, accounts: AppAccounts()) }
        // Shortcuts, Spotlight and the Services menu use the same library and queue (issue #73).
        AppServices.shared.database = try? database.get()
        AppServices.shared.renders = renders
        // The files of clips deleted in an earlier run go to the Trash. Undo cannot get them back.
        // Not in tests, because a test run must not change the library of the app.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            LibraryModel.emptyHoldingFolder()
            ClipSharing.removeOldDragFolders()
        }
        // YouTube changes often: the newest bundled yt-dlp goes to Application Support now,
        // and yt-dlp updates itself once a day (#28).
        HelperTools.prepareAtLaunch()
        // Updates of the app (#176): Sparkle starts now and checks the feed when the user allows it.
        _ = AppUpdater.shared
    }

    var body: some Scene {
        WindowGroup(id: AppInfo.mainWindowID) {
            Group {
                switch database {
                case .success(let db):
                    ContentView(database: db, posting: posting ?? PostingCenter(database: db, accounts: AppAccounts()))
                        .environment(\.appDatabase, db)
                        .environment(\.renderQueue, renders)
                case .failure(let error):
                    ContentUnavailableView("The library cannot open", systemImage: "exclamationmark.triangle",
                                           description: Text(error.localizedDescription))
                }
            }
            .frame(minWidth: 960, minHeight: 640)
        }
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified)
        .commands { AppCommands() }

        // A clip in its own window, opened from the Library (issue #72). The window comes back
        // with the clip when the app opens again.
        WindowGroup("Clip", id: AppInfo.clipWindowID, for: Int64.self) { $clipId in
            if case .success(let db) = database, let posting, let clipId {
                ClipWindowView(clipId: clipId, database: db, posting: posting)
                    .environment(\.appDatabase, db)
                    .environment(\.renderQueue, renders)
                    .environment(\.postingCenter, posting)
            }
        }
        .defaultSize(width: 760, height: 820)
        .windowToolbarStyle(.unified)

        // One new clip in each editor window (issue #70). An editor window does not come back
        // when the app opens again: the clip is not made yet.
        WindowGroup("New Clip", id: AppInfo.editorWindowID, for: EditorRequest.self) { $request in
            if case .success(let db) = database {
                EditorView(request: request, database: db)
                    .environment(\.appDatabase, db)
                    .environment(\.renderQueue, renders)
            }
        } defaultValue: {
            EditorRequest()
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
        }

        // About Song Clips, in place of the standard About panel (issue #153). One window that
        // fits its content, like the panel, and does not come back when the app opens again.
        Window("About \(AppInfo.name)", id: AppInfo.aboutWindowID) {
            AboutView()
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)
        // Not in the Window menu: the app menu opens it.
        .commandsRemoved()
    }
}

extension EnvironmentValues {
    @Entry var appDatabase: AppDatabase? = nil
    /// The one posting center of the app, so all screens show the posts that go out now.
    @Entry var postingCenter: PostingCenter? = nil
}
