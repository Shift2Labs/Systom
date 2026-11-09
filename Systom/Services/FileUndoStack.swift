import Foundation
import SwiftUI

struct TrashedItem: Equatable {
    let originalURL: URL
    let trashURL: URL
}

/// Single-level undo for Move to Trash → Put Back (Finder-style ⌘Z).
@MainActor
final class FileUndoStack: ObservableObject {
    static let shared = FileUndoStack()

    @Published private(set) var canUndoTrash = false
    @Published private(set) var undoMenuTitle = "Undo"

    private var lastTrash: [TrashedItem] = []

    func recordTrash(_ items: [TrashedItem]) {
        lastTrash = items
        canUndoTrash = !items.isEmpty
        if items.count == 1, let only = items.first {
            undoMenuTitle = "Put Back “\(only.originalURL.lastPathComponent)”"
        } else if items.count > 1 {
            undoMenuTitle = "Put Back \(items.count) Items"
        } else {
            undoMenuTitle = "Undo"
        }
    }

    func clear() {
        lastTrash = []
        canUndoTrash = false
        undoMenuTitle = "Undo"
    }

    /// Restores the last trashed batch to their original folders.
    @discardableResult
    func putBack() throws -> [URL] {
        guard !lastTrash.isEmpty else { return [] }
        let items = lastTrash
        let restored = try FileOps.putBack(items)
        clear()
        return restored
    }
}
