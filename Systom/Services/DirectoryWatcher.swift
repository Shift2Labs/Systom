import Foundation

/// Watches directories for content changes using `DispatchSource` file-system events.
/// Debounces bursts, then invokes `onChange` on the main actor.
@MainActor
final class DirectoryWatcher {
    var onChange: ((URL) -> Void)?

    private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    private var debounceTasks: [URL: Task<Void, Never>] = [:]
    private let debounceNanoseconds: UInt64 = 200_000_000 // 200ms

    /// Replace the watched set. Unchanged URLs keep their existing sources.
    func setWatchedURLs(_ urls: Set<URL>) {
        let normalized = Set(urls.map { $0.standardizedFileURL })
        let existing = Set(sources.keys)

        for url in existing.subtracting(normalized) {
            stopWatching(url)
        }
        for url in normalized.subtracting(existing) {
            startWatching(url)
        }
    }

    func stopAll() {
        for url in Array(sources.keys) {
            stopWatching(url)
        }
    }

    private func startWatching(_ url: URL) {
        let path = url.path
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .attrib, .link, .revoke],
            queue: DispatchQueue.main
        )

        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.scheduleChange(for: url)
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        sources[url] = source
        source.resume()
    }

    private func stopWatching(_ url: URL) {
        debounceTasks[url]?.cancel()
        debounceTasks[url] = nil
        if let source = sources.removeValue(forKey: url) {
            source.cancel()
        }
    }

    private func scheduleChange(for url: URL) {
        debounceTasks[url]?.cancel()
        debounceTasks[url] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: self?.debounceNanoseconds ?? 200_000_000)
            guard !Task.isCancelled else { return }
            self?.onChange?(url.standardizedFileURL)
        }
    }

}
