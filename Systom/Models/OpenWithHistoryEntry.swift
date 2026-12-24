import Foundation

struct OpenWithHistoryEntry: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var customName: String?
    var target: LaunchTarget
    var paths: [String]
    var lastUsedAt: Date
    var isPinned: Bool

    init(
        id: UUID = UUID(),
        customName: String? = nil,
        target: LaunchTarget,
        paths: [String],
        lastUsedAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.customName = customName
        self.target = target
        self.paths = paths
        self.lastUsedAt = lastUsedAt
        self.isPinned = isPinned
    }

    var urls: [URL] {
        paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    var displayTitle: String {
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customName
        }
        if paths.count == 1 {
            return URL(fileURLWithPath: paths[0]).lastPathComponent
        }
        if let first = paths.first {
            let name = URL(fileURLWithPath: first).lastPathComponent
            return "\(name) +\(paths.count - 1)"
        }
        return target.displayName
    }

    /// Paths that no longer exist on disk (order preserved).
    func missingPaths(fileManager: FileManager = .default) -> [String] {
        paths.filter { !fileManager.fileExists(atPath: $0) }
    }

    var hasMissingPaths: Bool {
        !missingPaths().isEmpty
    }

    /// Existing paths only, preserving order.
    func existingURLs(fileManager: FileManager = .default) -> [URL] {
        urls.filter { fileManager.fileExists(atPath: $0.path) }
    }
}
