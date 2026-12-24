import Combine
import Foundation

/// Multi-path staging for non-sibling Open With / harness launches.
/// First directory in `staged` is the primary working directory (`cwd`).
@MainActor
final class SelectionStore: ObservableObject {
    @Published private(set) var staged: [URL] = []

    var count: Int { staged.count }
    var isEmpty: Bool { staged.isEmpty }

    /// First directory among staged items — primary `cwd` for multi-folder launches.
    var primaryDirectory: URL? {
        staged.first { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                && isDir.boolValue
        }
    }

    /// Directory URLs only, preserving order (primary first).
    var directoryURLs: [URL] {
        staged.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                && isDir.boolValue
        }
    }

    /// Add paths, deduplicating while preserving existing order then appending new ones.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var added = 0
        for url in urls {
            let standardized = url.standardizedFileURL
            guard FileManager.default.fileExists(atPath: standardized.path) else { continue }
            guard !staged.contains(where: { $0.standardizedFileURL == standardized }) else { continue }
            staged.append(standardized)
            added += 1
        }
        return added
    }

    func remove(_ url: URL) {
        let standardized = url.standardizedFileURL
        staged.removeAll { $0.standardizedFileURL == standardized }
    }

    func remove(at index: Int) {
        guard staged.indices.contains(index) else { return }
        staged.remove(at: index)
    }

    func clear() {
        staged.removeAll()
    }

    /// Replace the entire staged list (e.g. Load into Selection from history).
    func replace(with urls: [URL]) {
        var seen = Set<String>()
        var next: [URL] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            let key = standardized.path
            guard !seen.contains(key) else { continue }
            guard FileManager.default.fileExists(atPath: key) else { continue }
            seen.insert(key)
            next.append(standardized)
        }
        staged = next
    }

    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        staged.move(fromOffsets: offsets, toOffset: destination)
    }

    func moveUp(at index: Int) {
        guard index > 0, staged.indices.contains(index) else { return }
        staged.swapAt(index, index - 1)
    }

    func moveDown(at index: Int) {
        guard staged.indices.contains(index), index < staged.count - 1 else { return }
        staged.swapAt(index, index + 1)
    }

    func isPrimaryDirectory(_ url: URL) -> Bool {
        guard let primary = primaryDirectory else { return false }
        return primary.standardizedFileURL == url.standardizedFileURL
    }
}

/// Pure staging helpers for unit tests (no MainActor / FileManager existence checks beyond paths).
enum SelectionStagingLogic {
    /// Deduping append: keep existing order, skip paths already present.
    static func add(existing: [String], newPaths: [String]) -> [String] {
        var result = existing
        var seen = Set(existing)
        for path in newPaths {
            guard !seen.contains(path) else { continue }
            seen.insert(path)
            result.append(path)
        }
        return result
    }

    static func remove(existing: [String], path: String) -> [String] {
        existing.filter { $0 != path }
    }

    static func moveUp(existing: [String], index: Int) -> [String] {
        guard index > 0, existing.indices.contains(index) else { return existing }
        var result = existing
        result.swapAt(index, index - 1)
        return result
    }

    static func moveDown(existing: [String], index: Int) -> [String] {
        guard existing.indices.contains(index), index < existing.count - 1 else { return existing }
        var result = existing
        result.swapAt(index, index + 1)
        return result
    }

    static func move(existing: [String], fromOffsets: IndexSet, toOffset: Int) -> [String] {
        var result = existing
        result.move(fromOffsets: fromOffsets, toOffset: toOffset)
        return result
    }

    /// First path that is a directory according to `isDirectory`.
    static func primaryDirectory(paths: [String], isDirectory: (String) -> Bool) -> String? {
        paths.first(where: isDirectory)
    }
}
