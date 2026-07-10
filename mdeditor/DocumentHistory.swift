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
    private let persistenceKey: String?

    private struct Snapshot: Codable {
        let undo: [String]
        let redo: [String]
    }

    init(initial: String, persistenceKey: String? = nil) {
        current = initial
        self.persistenceKey = persistenceKey
        if let persistenceKey,
           let data = UserDefaults.standard.data(forKey: "documentHistory.\(persistenceKey)"),
           let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            undoStack = snapshot.undo
            redoStack = snapshot.redo
            updateAvailability()
        }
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
        persist()
    }

    func undo() -> String? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        current = previous
        isRestoring = true
        lastChange = .distantPast
        updateAvailability()
        persist()
        return previous
    }

    func redo() -> String? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        current = next
        isRestoring = true
        lastChange = .distantPast
        updateAvailability()
        persist()
        return next
    }

    private func updateAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func persist() {
        guard let persistenceKey,
              let data = try? JSONEncoder().encode(Snapshot(undo: undoStack, redo: redoStack)) else { return }
        UserDefaults.standard.set(data, forKey: "documentHistory.\(persistenceKey)")
    }
}
