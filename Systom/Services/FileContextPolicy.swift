import Foundation

/// Shared rules for file context menus (listing + directory tree).
enum FileContextPolicy {
    /// Folders that must not be renamed, deleted, cut, or duplicated (e.g. `/`, tree root).
    static func isProtectedFolder(_ url: URL, protected: Set<URL> = [URL(fileURLWithPath: "/")]) -> Bool {
        let standardized = url.standardizedFileURL
        if standardized.path == "/" { return true }
        let protectedPaths = Set(protected.map { $0.standardizedFileURL.path })
        return protectedPaths.contains(standardized.path)
    }

    static func containsProtected(_ urls: [URL], protected: Set<URL> = [URL(fileURLWithPath: "/")]) -> Bool {
        urls.contains { isProtectedFolder($0, protected: protected) }
    }

    /// Whether Rename is allowed for the current context targets.
    static func canRename(_ urls: [URL], protected: Set<URL> = [URL(fileURLWithPath: "/")]) -> Bool {
        guard urls.count == 1, let only = urls.first else { return false }
        return !isProtectedFolder(only, protected: protected)
    }

    /// Whether Cut / Delete / Duplicate / Compress are allowed for the targets.
    static func canMutate(_ urls: [URL], protected: Set<URL> = [URL(fileURLWithPath: "/")]) -> Bool {
        guard !urls.isEmpty else { return false }
        return !containsProtected(urls, protected: protected)
    }

    /// True when `ancestor` is `url` or a parent directory of `url`.
    static func isEqualOrAncestor(_ ancestor: URL, of url: URL) -> Bool {
        let a = ancestor.standardizedFileURL.path
        let b = url.standardizedFileURL.path
        if a == b { return true }
        if a == "/" { return b.hasPrefix("/") }
        return b.hasPrefix(a + "/")
    }

    /// When deleting folders that contain (or are) the current location, return a safe parent to open.
    /// Returns `nil` when the current location is unaffected.
    static func safeNavigationURL(current: URL, deleting deleted: [URL]) -> URL? {
        let current = current.standardizedFileURL
        let ancestors = deleted
            .map { $0.standardizedFileURL }
            .filter { isEqualOrAncestor($0, of: current) }
        guard let outermost = ancestors.min(by: { $0.path.count < $1.path.count }) else {
            return nil
        }
        return outermost.deletingLastPathComponent().standardizedFileURL
    }

    /// When renaming a folder that contains (or is) the current location, rewrite the current path.
    /// Returns `nil` when the current location is unaffected.
    static func rewrittenNavigationURL(current: URL, from old: URL, to new: URL) -> URL? {
        let current = current.standardizedFileURL
        let old = old.standardizedFileURL
        let new = new.standardizedFileURL
        guard isEqualOrAncestor(old, of: current) else { return nil }
        if current == old { return new }
        let suffix = String(current.path.dropFirst(old.path.count))
        return URL(fileURLWithPath: new.path + suffix).standardizedFileURL
    }
}
