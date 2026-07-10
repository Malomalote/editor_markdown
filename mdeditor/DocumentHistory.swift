import Combine
import Foundation

@MainActor
final class DocumentHistory: ObservableObject {
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var undoStack: [String] = []
    private var redoStack: [String] = []
    private var current: String
    private var lastChange = Date.distantPast
    private var isRestoring = false

    init(initial: String) {
        current = initial
    }

    func record(_ value: String) {
        if isRestoring {
            current = value
            isRestoring = false
            updateAvailability()
            return
        }
        guard value != current else { return }

        let now = Date()
        if now.timeIntervalSince(lastChange) > 0.7 || undoStack.isEmpty {
            undoStack.append(current)
            if undoStack.count > 200 { undoStack.removeFirst() }
        }
        current = value
        lastChange = now
        redoStack.removeAll()
        updateAvailability()
    }

    func undo() -> String? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        current = previous
        isRestoring = true
        lastChange = .distantPast
        updateAvailability()
        return previous
    }

    func redo() -> String? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        current = next
        isRestoring = true
        lastChange = .distantPast
        updateAvailability()
        return next
    }

    private func updateAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }
}
