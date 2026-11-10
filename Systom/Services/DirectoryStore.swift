import Foundation

@MainActor
final class DirectoryStore: ObservableObject {
    @Published private(set) var childrenByParent: [URL: [FileNode]] = [:]
    @Published private(set) var loadingURLs: Set<URL> = []
    @Published private(set) var errorsByURL: [URL: String] = [:]
    /// Persisted tree expansion — survives cache updates so deletes don’t collapse the home tree.
    @Published var expandedURLs: Set<URL> = []

    private var inFlight: [URL: Task<Void, Never>] = [:]
    private let keys: [URLResourceKey] = [
        .isDirectoryKey,
        .isHiddenKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .isSymbolicLinkKey,
        .localizedTypeDescriptionKey,
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsDownloadingKey,
    ]

    /// Folder shown in the detail list — always watched for external I/O.
    private var primaryWatchedURL: URL?
    private let watcher = DirectoryWatcher()

    init() {
        watcher.onChange = { [weak self] url in
            self?.handleWatchedChange(url)
        }
    }

    func children(of url: URL, hideHidden: Bool) -> [FileNode] {
        let all = childrenByParent[standardized(url)] ?? []
        if hideHidden {
            return all.filter { !$0.isHidden }
        }
        return all
    }

    func isLoading(_ url: URL) -> Bool {
        loadingURLs.contains(standardized(url))
    }

    func isExpanded(_ url: URL) -> Bool {
        expandedURLs.contains(standardized(url))
    }

    func setExpanded(_ url: URL, _ expanded: Bool) {
        let key = standardized(url)
        if expanded {
            let inserted = expandedURLs.insert(key).inserted
            if inserted {
                loadChildren(of: key)
            }
        } else {
            expandedURLs.remove(key)
        }
        syncWatches()
    }

    /// Keep the detail list’s folder (and expanded tree folders) live-watched.
    func setPrimaryWatchedURL(_ url: URL?) {
        primaryWatchedURL = url.map { standardized($0) }
        if let primaryWatchedURL {
            loadChildren(of: primaryWatchedURL)
        }
        syncWatches()
    }

    func invalidate(_ url: URL) {
        let key = standardized(url)
        childrenByParent[key] = nil
        errorsByURL[key] = nil
    }

    func invalidateAll() {
        childrenByParent.removeAll()
        errorsByURL.removeAll()
    }

    /// Remove items from cached parent listings without wiping the whole tree cache.
    func removeNodes(_ urls: [URL]) {
        let targets = Set(urls.map { standardized($0) })
        guard !targets.isEmpty else { return }

        var parents = Set<URL>()
        for url in targets {
            parents.insert(standardized(url.deletingLastPathComponent()))
            childrenByParent[url] = nil
            errorsByURL[url] = nil
            expandedURLs.remove(url)
        }

        for parent in parents {
            guard var kids = childrenByParent[parent] else { continue }
            kids.removeAll { targets.contains(standardized($0.url)) }
            childrenByParent[parent] = kids
        }
    }

    /// Update caches after a same-folder rename without wiping the whole tree.
    func noteRenamed(from oldURL: URL, to newURL: URL) {
        let old = standardized(oldURL)
        let new = standardized(newURL)
        let parent = standardized(old.deletingLastPathComponent())

        if expandedURLs.contains(old) {
            expandedURLs.remove(old)
            expandedURLs.insert(new)
        }
        if let nested = childrenByParent.removeValue(forKey: old) {
            childrenByParent[new] = nested
        }
        errorsByURL[old] = nil

        if var kids = childrenByParent[parent] {
            if let index = kids.firstIndex(where: { standardized($0.url) == old }) {
                if let values = try? new.resourceValues(forKeys: Set(keys)) {
                    kids[index] = FileNode.from(url: new, resourceValues: values)
                } else {
                    kids.remove(at: index)
                }
                childrenByParent[parent] = kids
            }
        }
        // Soft refresh parent for truth (watcher may also fire).
        refresh(parent)
    }

    /// After a move: drop sources from old parents and refresh destination if cached.
    func noteMoved(sources: [URL], to destination: URL, alsoRefresh currentURL: URL? = nil) {
        removeNodes(sources)
        let dest = standardized(destination)
        let current = currentURL.map { standardized($0) }
        if childrenByParent[dest] != nil {
            refresh(dest)
        }
        if let current, current != dest, childrenByParent[current] != nil {
            // Sources already removed; soft refresh keeps disk truth without nuking other folders.
            refresh(current)
        }
        for source in sources {
            let parent = standardized(source.deletingLastPathComponent())
            if parent != dest, parent != current, childrenByParent[parent] != nil {
                refresh(parent)
            }
        }
    }

    func loadChildren(of url: URL, force: Bool = false) {
        let key = standardized(url)
        if !force, childrenByParent[key] != nil { return }
        if inFlight[key] != nil, !force { return }

        inFlight[key]?.cancel()
        loadingURLs.insert(key)
        errorsByURL[key] = nil

        let keys = self.keys
        inFlight[key] = Task { [weak self] in
            let result: Result<[FileNode], Error> = await Task.detached(priority: .userInitiated) {
                Result { try Self.enumerate(url: key, keys: keys) }
            }.value

            guard let self else { return }
            self.loadingURLs.remove(key)
            self.inFlight[key] = nil
            switch result {
            case .success(let nodes):
                self.childrenByParent[key] = nodes
                self.errorsByURL[key] = nil
            case .failure(let error):
                self.childrenByParent[key] = []
                self.errorsByURL[key] = AccessError.message(for: error)
            }
        }
    }

    func refresh(_ url: URL) {
        loadChildren(of: url, force: true)
    }

    private func syncWatches() {
        var urls = expandedURLs
        if let primaryWatchedURL {
            urls.insert(primaryWatchedURL)
        }
        // Only watch paths that still exist as directories.
        let existing = Set(urls.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        })
        watcher.setWatchedURLs(existing)
    }

    private func handleWatchedChange(_ url: URL) {
        let key = standardized(url)
        // Soft-refresh if we care about this folder (cached, expanded, or primary).
        if key == primaryWatchedURL
            || expandedURLs.contains(key)
            || childrenByParent[key] != nil {
            refresh(key)
        }
        // Directory may have been deleted/renamed — rebuild watch set.
        syncWatches()
    }

    private func standardized(_ url: URL) -> URL {
        url.standardizedFileURL
    }

    nonisolated private static func enumerate(url: URL, keys: [URLResourceKey]) throws -> [FileNode] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            throw CocoaError(.fileReadNoSuchFile)
        }

        let contents = try fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants]
        )

        var nodes: [FileNode] = []
        nodes.reserveCapacity(contents.count)
        for item in contents {
            let values = try item.resourceValues(forKeys: Set(keys))
            nodes.append(FileNode.from(url: item.standardizedFileURL, resourceValues: values))
        }

        nodes.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return nodes
    }
}
