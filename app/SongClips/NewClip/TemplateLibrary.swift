import Foundation

/// The saved templates for the Style screen (issue #22).
@Observable @MainActor
final class TemplateLibrary {
    private let database: AppDatabase
    private(set) var templates: [SavedTemplate] = []
    var errorMessage: String?

    init(database: AppDatabase) {
        self.database = database
        reload()
    }

    /// The style that a new clip starts with: the default template in the format of the last
    /// clip, else the style of the last clip.
    nonisolated static func newClipStyle(database: AppDatabase, defaults: UserDefaults = .standard) -> ClipStyle {
        let last = ClipStyleDefaults.load(from: defaults)
        guard let template = try? database.defaultTemplate() else { return last }
        return template.applied(to: last)
    }

    func reload() {
        do {
            templates = try database.templates()
        } catch {
            errorMessage = "The templates could not be read: \(error.localizedDescription)"
        }
    }

    /// True when a template has this name. Saving with it replaces that template.
    func hasTemplate(named name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return templates.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }

    func save(name: String, style: ClipStyle) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        // The same name with other capitals is the same template.
        let existing = templates.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        write {
            if let existing, existing.name != name, let id = existing.id { try database.renameTemplate(id: id, to: name) }
            try database.saveTemplate(name: name, style: style)
        }
    }

    func rename(_ template: SavedTemplate, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = template.id, !name.isEmpty, name != template.name else { return }
        if templates.contains(where: { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            errorMessage = "A template with the name “\(name)” is already saved."
            return
        }
        write { try database.renameTemplate(id: id, to: name) }
    }

    func delete(_ template: SavedTemplate) {
        guard let id = template.id else { return }
        write { try database.deleteTemplate(id: id) }
    }

    /// Makes the template the default for new clips, or removes the default.
    func setDefault(_ template: SavedTemplate?) {
        write { try database.setDefaultTemplate(id: template?.id) }
    }

    private func write(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            errorMessage = "The template was not saved: \(error.localizedDescription)"
        }
        reload()
    }
}
