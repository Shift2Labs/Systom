import Foundation

#if canImport(Darwin)
import Darwin
#endif

/// Pure helpers for sidebar Locations discovery (provider titles, mount checks, hide filtering).
enum LocationsDiscoveryLogic {
    struct CloudCandidate: Equatable {
        let url: URL
        let folderName: String
        let baseTitle: String
        let systemImage: String
    }

    // MARK: - Provider titles

    /// Maps a `~/Library/CloudStorage` folder name to a display title + SF Symbol.
    static func providerInfo(forCloudStorageName name: String) -> (title: String, systemImage: String) {
        if name.localizedCaseInsensitiveContains("GoogleDrive") {
            return ("Google Drive", "externaldrive.badge.icloud")
        }
        if name.localizedCaseInsensitiveContains("OneDrive") {
            return ("OneDrive", "externaldrive.badge.icloud")
        }
        if name.localizedCaseInsensitiveContains("Dropbox") {
            return ("Dropbox", "externaldrive.badge.icloud")
        }
        return (name, "externaldrive.badge.icloud")
    }

    /// Account / domain suffix after the first `-` in File Provider folder names
    /// (e.g. `GoogleDrive-kelly@gmail.com` → `kelly@gmail.com`).
    static func accountSuffix(fromCloudStorageName name: String) -> String? {
        guard let dash = name.firstIndex(of: "-") else { return nil }
        let suffix = String(name[name.index(after: dash)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return suffix.isEmpty ? nil : suffix
    }

    /// When multiple active mounts share a base title, append `(account)` suffixes.
    static func disambiguatedTitles(for candidates: [CloudCandidate]) -> [String] {
        var counts: [String: Int] = [:]
        for candidate in candidates {
            counts[candidate.baseTitle, default: 0] += 1
        }
        return candidates.map { candidate in
            guard counts[candidate.baseTitle, default: 0] > 1,
                  let suffix = accountSuffix(fromCloudStorageName: candidate.folderName) else {
                return candidate.baseTitle
            }
            return "\(candidate.baseTitle) (\(suffix))"
        }
    }

    // MARK: - Path identity / hiding

    /// Symlink-resolved, standardized path for deduplication keys.
    static func resolvedPath(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Standardized path used for UserDefaults hide persistence.
    static func standardizedPath(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    /// True when either the standardized or symlink-resolved path is in `hidden`.
    static func isHidden(_ url: URL, hidden: Set<String>) -> Bool {
        guard !hidden.isEmpty else { return false }
        let standardized = standardizedPath(for: url)
        if hidden.contains(standardized) { return true }
        let resolved = resolvedPath(for: url)
        return resolved != standardized && hidden.contains(resolved)
    }

    static func filterVisible<T>(_ items: [T], hidden: Set<String>, url: (T) -> URL) -> [T] {
        items.filter { !isHidden(url($0), hidden: hidden) }
    }

    // MARK: - Mount / readability

    /// Whether `url` is a distinct mount from `parent` (device ID differs) or reports as its own volume.
    static func isDistinctMount(from parent: URL, url: URL) -> Bool {
        #if canImport(Darwin)
        var childStat = stat()
        var parentStat = stat()
        if stat(url.path, &childStat) == 0, stat(parent.path, &parentStat) == 0,
           childStat.st_dev != parentStat.st_dev {
            return true
        }
        #endif

        let childKeys: Set<URLResourceKey> = [.isVolumeKey, .volumeURLKey, .isUbiquitousItemKey]
        let parentKeys: Set<URLResourceKey> = [.volumeURLKey]
        let childValues = try? url.resourceValues(forKeys: childKeys)
        let parentValues = try? parent.resourceValues(forKeys: parentKeys)

        if childValues?.isVolume == true { return true }
        if childValues?.isUbiquitousItem == true { return true }
        if let childVolume = childValues?.volume,
           let parentVolume = parentValues?.volume,
           childVolume.standardizedFileURL.path != parentVolume.standardizedFileURL.path {
            return true
        }
        return false
    }

    /// Directory exists, is readable, and is an active File Provider / volume mount under CloudStorage.
    static func isActiveCloudStorageEntry(_ url: URL, cloudStorageRoot: URL) -> Bool {
        guard isReadableDirectory(url) else { return false }
        return isDistinctMount(from: cloudStorageRoot, url: url)
    }

    static func isReadableDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              isDir.boolValue else { return false }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    /// Legacy hint path: active mount, or non-empty readable directory (not a symlink into already-seen CloudStorage).
    static func shouldIncludeLegacyCloudHint(
        _ url: URL,
        seenResolvedPaths: Set<String>,
        providerAlreadyPresent: Bool
    ) -> Bool {
        guard !providerAlreadyPresent else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else { return false }

        let resolved = resolvedPath(for: url)
        if seenResolvedPaths.contains(resolved) { return false }

        // Symlink into an already-listed CloudStorage path → skip.
        if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
            let destURL = URL(fileURLWithPath: dest, relativeTo: url.deletingLastPathComponent())
                .resolvingSymlinksInPath()
                .standardizedFileURL
            if seenResolvedPaths.contains(destURL.path) { return false }
        }

        let parent = url.deletingLastPathComponent()
        if isDistinctMount(from: parent, url: url) { return true }

        guard isReadableDirectory(url) else { return false }
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path) {
            return !contents.isEmpty
        }
        return false
    }

    /// Matches CloudStorage folder names that belong to a known provider title.
    static func cloudStorageNameMatchesProvider(_ folderName: String, title: String) -> Bool {
        let info = providerInfo(forCloudStorageName: folderName)
        return info.title == title
    }
}
