import Foundation
import SwiftUI

struct TrashedItem: Equatable {
    let originalURL: URL
    let trashURL: URL
}

struct MovedItem: Equatable {
    let from: URL
    let to: URL
}

/// Multi-level Undo/Redo for trash, moves, and preview writes.
@MainActor
final class FileUndoStack: ObservableObject {
    static let shared = FileUndoStack()
    private static let maxDepth = 30

    enum Action: Equatable {
        case trash([TrashedItem])
        case move([MovedItem])
        case previewWrite(url: URL, previous: String, current: String)
    }

    struct Entry: Equatable {
        var action: Action
        var undoTitle: String
        var redoTitle: String
    }

    struct ApplyResult {
        var refreshedParents: Set<URL> = []
        var select: [URL] = []
    }

    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var undoMenuTitle = "Undo"
    @Published private(set) var redoMenuTitle = "Redo"

    private var undoStack: [Entry] = []
    private var redoStack: [Entry] = []

    func recordTrash(_ items: [TrashedItem]) {
        guard !items.isEmpty else { return }
        let name = items[0].originalURL.lastPathComponent
        push(
            Entry(
                action: .trash(items),
                undoTitle: items.count == 1 ? "Put Back “\(name)”" : "Put Back \(items.count) Items",
                redoTitle: items.count == 1 ? "Move to Trash “\(name)”" : "Move to Trash \(items.count) Items"
            )
        )
    }

    func recordMove(_ items: [MovedItem]) {
        guard !items.isEmpty else { return }
        let name = items[0].from.lastPathComponent
        push(
            Entry(
                action: .move(items),
                undoTitle: items.count == 1 ? "Undo Move “\(name)”" : "Undo Move \(items.count) Items",
                redoTitle: items.count == 1 ? "Redo Move “\(name)”" : "Redo Move \(items.count) Items"
            )
        )
    }

    func recordPreviewWrite(url: URL, previous: String, current: String) {
        guard previous != current else { return }
        let name = url.lastPathComponent
        push(
            Entry(
                action: .previewWrite(url: url.standardizedFileURL, previous: previous, current: current),
                undoTitle: "Undo Save “\(name)”",
                redoTitle: "Redo Save “\(name)”"
            )
        )
    }

    func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
        publish()
    }

    @discardableResult
    func undo() throws -> ApplyResult {
        guard var entry = undoStack.popLast() else { return ApplyResult() }
        let (result, rewritten) = try applyUndo(entry.action)
        if let rewritten {
            entry.action = rewritten
        }
        redoStack.append(entry)
        trim()
        publish()
        return result
    }

    @discardableResult
    func redo() throws -> ApplyResult {
        guard var entry = redoStack.popLast() else { return ApplyResult() }
        let (result, rewritten) = try applyRedo(entry.action)
        if let rewritten {
            entry.action = rewritten
        }
        undoStack.append(entry)
        trim()
        publish()
        return result
    }

    private func push(_ entry: Entry) {
        undoStack.append(entry)
        redoStack.removeAll()
        trim()
        publish()
    }

    private func trim() {
        if undoStack.count > Self.maxDepth {
            undoStack.removeFirst(undoStack.count - Self.maxDepth)
        }
        if redoStack.count > Self.maxDepth {
            redoStack.removeFirst(redoStack.count - Self.maxDepth)
        }
    }

    private func publish() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
        undoMenuTitle = undoStack.last?.undoTitle ?? "Undo"
        redoMenuTitle = redoStack.last?.redoTitle ?? "Redo"
    }

    private func applyUndo(_ action: Action) throws -> (ApplyResult, Action?) {
        switch action {
        case .trash(let items):
            let restored = try FileOps.putBack(items)
            let forRedo = zip(restored, items).map { restoredURL, old in
                TrashedItem(originalURL: restoredURL, trashURL: old.trashURL)
            }
            return (
                ApplyResult(
                    refreshedParents: Set(restored.map { $0.deletingLastPathComponent().standardizedFileURL }),
                    select: restored
                ),
                .trash(forRedo)
            )
        case .move(let items):
            var restored: [URL] = []
            var parents: Set<URL> = []
            var forRedo: [MovedItem] = []
            for item in items.reversed() {
                let back = try FileOps.moveItemUndoing(from: item.to, original: item.from)
                restored.append(back)
                parents.insert(item.to.deletingLastPathComponent().standardizedFileURL)
                parents.insert(back.deletingLastPathComponent().standardizedFileURL)
                // Redo should move `back` toward the previous destination folder.
                forRedo.insert(
                    MovedItem(from: back, to: item.to),
                    at: 0
                )
            }
            return (ApplyResult(refreshedParents: parents, select: restored), .move(forRedo))
        case .previewWrite(let url, let previous, _):
            try previous.write(to: url, atomically: true, encoding: .utf8)
            return (
                ApplyResult(
                    refreshedParents: [url.deletingLastPathComponent().standardizedFileURL],
                    select: [url]
                ),
                nil
            )
        }
    }

    private func applyRedo(_ action: Action) throws -> (ApplyResult, Action?) {
        switch action {
        case .trash(let items):
            let sources = items.map(\.originalURL)
            let trashed = try FileOps.moveToTrash(sources)
            return (
                ApplyResult(
                    refreshedParents: Set(sources.map { $0.deletingLastPathComponent().standardizedFileURL }),
                    select: []
                ),
                .trash(trashed)
            )
        case .move(let items):
            var moved: [URL] = []
            var parents: Set<URL> = []
            var rewritten: [MovedItem] = []
            for item in items {
                let destDir = item.to.deletingLastPathComponent().standardizedFileURL
                let results = try FileOps.moveItems([item.from], to: destDir)
                guard let pair = results.first else { continue }
                moved.append(pair.to)
                rewritten.append(pair)
                parents.insert(item.from.deletingLastPathComponent().standardizedFileURL)
                parents.insert(destDir)
            }
            return (ApplyResult(refreshedParents: parents, select: moved), .move(rewritten))
        case .previewWrite(let url, _, let current):
            try current.write(to: url, atomically: true, encoding: .utf8)
            return (
                ApplyResult(
                    refreshedParents: [url.deletingLastPathComponent().standardizedFileURL],
                    select: [url]
                ),
                nil
            )
        }
    }
}
