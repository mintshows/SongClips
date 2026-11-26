import SwiftUI

// Undo and redo (issue #67). Each model registers its undo actions in the undo manager of its
// window, so Edit › Undo and ⌘Z work, and a test can check the actions without a view.

/// A model that registers undo actions.
@MainActor
protocol UndoRegistering: AnyObject {
    /// The undo manager of the window. Nil until the screen shows, and in most tests.
    var undoManager: UndoManager? { get set }
    /// Removes the undo actions of the model, when its screen goes away.
    func removeUndoActions()
}

extension UndoRegistering {
    func removeUndoActions() { undoManager?.removeAllActions(withTarget: self) }
}

extension UndoManager {
    /// Registers an undo that sets the value back to `old`. The undo registers a redo that sets
    /// `new` again, and so on. Nothing is registered when the two values are the same.
    func registerChange<Target: AnyObject, Value: Equatable>(
        _ name: String, on target: Target, from old: Value, to new: Value,
        apply: @escaping @MainActor (Target, Value) -> Void
    ) {
        guard old != new else { return }
        registerUndo(withTarget: target) { [weak self] target in
            apply(target, old)
            self?.registerChange(name, on: target, from: new, to: old, apply: apply)
        }
        setActionName(name)
    }
}

extension View {
    /// Gives the undo manager of the window to the models. When the view goes away, the undo
    /// actions of the models are removed, so Undo never changes a screen that you cannot see.
    func registersUndo(in models: [any UndoRegistering]) -> some View {
        modifier(UndoLink(models: models))
    }
}

private struct UndoLink: ViewModifier {
    var models: [any UndoRegistering]
    @Environment(\.undoManager) private var undoManager

    func body(content: Content) -> some View {
        content
            .onAppear { link() }
            .onChange(of: undoManager.map(ObjectIdentifier.init)) { link() }
            .onDisappear {
                for model in models {
                    model.removeUndoActions()
                    model.undoManager = nil
                }
            }
    }

    private func link() {
        for model in models { model.undoManager = undoManager }
    }
}
