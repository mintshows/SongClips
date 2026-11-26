import Foundation

/// The saved templates for the Style screen (issue #22).
@Observable @MainActor
final class TemplateLibrary: UndoRegistering {
    private let database: AppDatabase
    private(set) var templates: [SavedTemplate] = []
    var errorMessage: String?
    @ObservationIgnored weak var undoManager: UndoManager?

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
        write("Save Template") {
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
        write("Rename Template") { try database.renameTemplate(id: id, to: name) }
    }

    func delete(_ template: SavedTemplate) {
        guard let id = template.id else { return }
        write("Delete Template") { try database.deleteTemplate(id: id) }
    }

    /// Makes the template the default for new clips, or removes the default.
    func setDefault(_ template: SavedTemplate?) {
        write(template == nil ? "Remove Default Template" : "Set Default Template") {
            try database.setDefaultTemplate(id: template?.id)
        }
    }

    /// Changes the templates. Undo puts all templates back as they were before the change.
    private func write(_ name: String, _ body: () throws -> Void) {
        let before = templates
        do {
            try body()
        } catch {
            errorMessage = "The template was not saved: \(error.localizedDescription)"
        }
        reload()
        undoManager?.registerChange(name, on: self, from: before, to: templates) { $0.restore($1) }
    }

    private func restore(_ list: [SavedTemplate]) {
        do {
            try database.replaceTemplates(with: list)
        } catch {
            errorMessage = "The template was not saved: \(error.localizedDescription)"
        }
        reload()
    }
}
