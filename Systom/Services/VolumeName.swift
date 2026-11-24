import Foundation

enum VolumeRenameError: LocalizedError, Equatable {
    case emptyName
    case invalidName
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .emptyName: return "The name can’t be empty."
        case .invalidName: return "Volume names can’t contain “:” or “/”."
        case .failed(let message): return message
        }
    }
}

/// Pure helpers for renaming mounted volumes (kept free of AppKit for tests).
enum VolumeName {
    /// Trims whitespace and rejects names macOS can't use as a volume name.
    static func validated(_ proposed: String) throws -> String {
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw VolumeRenameError.emptyName }
        guard !trimmed.contains(":"), !trimmed.contains("/") else {
            throw VolumeRenameError.invalidName
        }
        return trimmed
    }

    /// Maps `path` from inside a volume's old mount point to the same place
    /// under its new mount point. Returns nil when `path` isn't on that volume.
    static func remap(path: String, fromRoot oldRoot: String, toRoot newRoot: String) -> String? {
        if path == oldRoot { return newRoot }
        guard path.hasPrefix(oldRoot + "/") else { return nil }
        return newRoot + path.dropFirst(oldRoot.count)
    }
}
