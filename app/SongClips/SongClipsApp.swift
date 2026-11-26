import SwiftUI

@main
struct SongClipsApp: App {
    /// The library database. Nil when it cannot open; the window then shows the error.
    private let database: Result<AppDatabase, Error> = Result { try AppDatabase.openShared() }
    /// The one render queue of the app, for all windows (issue #69).
    private let renders: RenderQueue?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        renders = (try? database.get()).map(RenderQueue.app(database:))
        // The files of clips deleted in an earlier run go to the Trash. Undo cannot get them back.
        // Not in tests, because a test run must not change the library of the app.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            LibraryModel.emptyHoldingFolder()
        }
    }

    var body: some Scene {
        WindowGroup(id: AppInfo.mainWindowID) {
            Group {
                switch database {
                case .success(let db):
                    ContentView(database: db)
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

        Settings {
            SettingsView()
        }
    }
}

extension EnvironmentValues {
    @Entry var appDatabase: AppDatabase? = nil
    /// The one posting center of the app, so all screens show the posts that go out now.
    @Entry var postingCenter: PostingCenter? = nil
}
