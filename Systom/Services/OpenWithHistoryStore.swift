import Combine
import Foundation

/// Persisted Open With history with pin / rename / aging.
@MainActor
final class OpenWithHistoryStore: ObservableObject {
    static let shared = OpenWithHistoryStore()

    @Published private(set) var entries: [OpenWithHistoryEntry] = []

    private let fileURL: URL
    private let fileManager: FileManager

    /// Retention for unpinned entries (days). `0` disables age-based pruning.
    var retentionDays: Int {
        didSet {
            UserDefaults.standard.set(retentionDays, forKey: Keys.retentionDays)
            pruneIfNeeded()
        }
    }

    /// Max unpinned recent entries. Pinned entries never count toward this cap.
    var maxUnpinnedEntries: Int {
        didSet {
            UserDefaults.standard.set(maxUnpinnedEntries, forKey: Keys.maxUnpinned)
            pruneIfNeeded()
        }
    }

    private enum Keys {
        static let retentionDays = "systom.openWithHistory.retentionDays"
        static let maxUnpinned = "systom.openWithHistory.maxUnpinned"
    }

    init(
        fileManager: FileManager = .default,
        fileURL: URL? = nil,
        retentionDays: Int? = nil,
        maxUnpinnedEntries: Int? = nil
    ) {
        self.fileManager = fileManager
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = support.appendingPathComponent("Systom", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("open-with-history.json")
        }

        let defaults = UserDefaults.standard
        self.retentionDays = retentionDays
            ?? (defaults.object(forKey: Keys.retentionDays) as? Int)
            ?? 30
        self.maxUnpinnedEntries = maxUnpinnedEntries
            ?? (defaults.object(forKey: Keys.maxUnpinned) as? Int)
            ?? 40

        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode([OpenWithHistoryEntry].self, from: data) {
            entries = decoded
            pruneIfNeeded()
        } else {
            entries = []
        }
    }

    var pinned: [OpenWithHistoryEntry] {
        entries.filter(\.isPinned).sorted { $0.lastUsedAt > $1.lastUsedAt }
    }

    var recent: [OpenWithHistoryEntry] {
        entries.filter { !$0.isPinned }.sorted { $0.lastUsedAt > $1.lastUsedAt }
    }

    /// Record a launch. Matching target + same path set updates `lastUsedAt` (and keeps pin/name).
    @discardableResult
    func record(target: LaunchTarget, paths: [URL], at date: Date = Date()) -> OpenWithHistoryEntry {
        let normalized = OpenWithHistoryLogic.canonicalPaths(paths)
        if let index = entries.firstIndex(where: { entry in
            OpenWithHistoryLogic.shouldUpdateExisting(
                existing: entry,
                target: target,
                paths: normalized
            )
        }) {
            entries[index].lastUsedAt = date
            let updated = entries[index]
            save()
            pruneIfNeeded()
            return updated
        }
        let entry = OpenWithHistoryEntry(
            target: target,
            paths: normalized,
            lastUsedAt: date,
            isPinned: false
        )
        entries.insert(entry, at: 0)
        save()
        pruneIfNeeded()
        return entry
    }

    func setPinned(id: UUID, pinned: Bool) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned = pinned
        save()
        pruneIfNeeded()
    }

    func rename(id: UUID, customName: String?) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = customName?.trimmingCharacters(in: .whitespacesAndNewlines)
        entries[index].customName = (trimmed?.isEmpty == false) ? trimmed : nil
        save()
    }

    func remove(id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    func clearRecent() {
        entries.removeAll { !$0.isPinned }
        save()
    }

    func pruneIfNeeded(now: Date = Date()) {
        let before = entries
        entries = OpenWithHistoryLogic.prune(
            entries: entries,
            retentionDays: retentionDays,
            maxUnpinned: maxUnpinnedEntries,
            now: now
        )
        if entries != before {
            save()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}

/// Pure pruning / dedupe helpers for unit tests.
enum OpenWithHistoryLogic {
    static func prune(
        entries: [OpenWithHistoryEntry],
        retentionDays: Int,
        maxUnpinned: Int,
        now: Date
    ) -> [OpenWithHistoryEntry] {
        var result = entries
        if retentionDays > 0 {
            let cutoff = now.addingTimeInterval(-TimeInterval(retentionDays) * 86_400)
            result = result.filter { $0.isPinned || $0.lastUsedAt >= cutoff }
        }
        let pinned = result.filter(\.isPinned)
        var unpinned = result.filter { !$0.isPinned }.sorted { $0.lastUsedAt > $1.lastUsedAt }
        if maxUnpinned > 0, unpinned.count > maxUnpinned {
            unpinned = Array(unpinned.prefix(maxUnpinned))
        }
        return pinned + unpinned
    }

    static func shouldUpdateExisting(
        existing: OpenWithHistoryEntry,
        target: LaunchTarget,
        paths: [String]
    ) -> Bool {
        existing.target == target
            && canonicalPaths(existing.paths) == canonicalPaths(paths)
    }

    /// Resolve `/var` vs `/private/var` and `/tmp` vs `/private/tmp` for stable history keys.
    static func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func canonicalPaths(_ paths: [URL]) -> [String] {
        paths.map { canonicalPath($0.path) }
    }

    static func canonicalPaths(_ paths: [String]) -> [String] {
        paths.map(canonicalPath)
    }
}
