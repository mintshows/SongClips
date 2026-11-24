import Foundation
import GRDB

/// The library database. Issue #7 adds the tables (songs, sources, clips, renders, posts).
final class AppDatabase: Sendable {
    let writer: any DatabaseWriter

    init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try migrator.migrate(writer)
    }

    private var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        #if DEBUG
        migrator.eraseDatabaseOnSchemaChange = true
        #endif
        return migrator
    }

    /// Opens (or creates) the database in Application Support.
    static func openShared() throws -> AppDatabase {
        try FileManager.default.createDirectory(at: AppInfo.supportFolder, withIntermediateDirectories: true)
        let queue = try DatabaseQueue(path: AppInfo.databaseURL.path)
        return try AppDatabase(queue)
    }
}
