import Foundation

@MainActor
final class DirectoryStore: ObservableObject {
    @Published private(set) var childrenByParent: [URL: [FileNode]] = [:]
    @Published private(set) var loadingURLs: Set<URL> = []
    @Published private(set) var errorsByURL: [URL: String] = [:]

    private var inFlight: [URL: Task<Void, Never>] = [:]
    private let keys: [URLResourceKey] = [
        .isDirectoryKey,
        .isHiddenKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .isSymbolicLinkKey,
    ]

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

    func invalidate(_ url: URL) {
        let key = standardized(url)
        childrenByParent[key] = nil
        errorsByURL[key] = nil
    }

    func invalidateAll() {
        childrenByParent.removeAll()
        errorsByURL.removeAll()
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
                self.errorsByURL[key] = error.localizedDescription
            }
        }
    }

    func refresh(_ url: URL) {
        loadChildren(of: url, force: true)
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
