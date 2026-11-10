import Foundation

enum CloudDownloadState: String, Sendable, Equatable {
    case local
    case current
    case downloaded
    case notDownloaded
    case downloading

    var badgeSystemImage: String? {
        switch self {
        case .notDownloaded: return "icloud.and.arrow.down"
        case .downloading: return "arrow.triangle.2.circlepath.icloud"
        case .local, .current, .downloaded: return nil
        }
    }

    var statusPhrase: String? {
        switch self {
        case .notDownloaded: return "not downloaded"
        case .downloading: return "downloading"
        case .local, .current, .downloaded: return nil
        }
    }

    var needsDownload: Bool {
        self == .notDownloaded
    }
}

struct FileNode: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
    let isHidden: Bool
    let isSymbolicLink: Bool
    /// Resolved symlink target path when available.
    let symbolicLinkDestination: String?
    /// Finder-like localized kind string (Folder, PDF Document, …).
    let kind: String
    let isUbiquitous: Bool
    let cloudDownloadState: CloudDownloadState

    var accessibilityLabel: String {
        var parts = [name, kind]
        if let size {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        } else if isDirectory {
            parts.append("folder")
        }
        if let modified {
            parts.append(Self.accessibilityDateFormatter.string(from: modified))
        }
        if let cloud = cloudDownloadState.statusPhrase {
            parts.append(cloud)
        }
        if isSymbolicLink, let destination = symbolicLinkDestination, !destination.isEmpty {
            parts.append("symlink to \(destination)")
        }
        return parts.joined(separator: ", ")
    }

    private static let accessibilityDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    static func from(url: URL, resourceValues: URLResourceValues) -> FileNode {
        let name = url.lastPathComponent
        let isDirectory = resourceValues.isDirectory == true
        let isHiddenFlag = resourceValues.isHidden == true
        let isDotfile = name.hasPrefix(".")
        let isLink = resourceValues.isSymbolicLink == true
        var destination: String?
        if isLink {
            destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
        }

        let kind = Self.kindString(
            url: url,
            isDirectory: isDirectory,
            isSymbolicLink: isLink,
            localizedTypeDescription: resourceValues.localizedTypeDescription
        )

        let isUbiquitous = resourceValues.isUbiquitousItem == true
        let cloudState = Self.cloudState(
            isUbiquitous: isUbiquitous,
            isDownloading: resourceValues.ubiquitousItemIsDownloading == true,
            status: resourceValues.ubiquitousItemDownloadingStatus
        )

        return FileNode(
            url: url,
            name: name,
            isDirectory: isDirectory,
            size: isDirectory ? nil : (resourceValues.fileSize.map { Int64($0) }),
            modified: resourceValues.contentModificationDate,
            isHidden: isHiddenFlag || isDotfile,
            isSymbolicLink: isLink,
            symbolicLinkDestination: destination,
            kind: kind,
            isUbiquitous: isUbiquitous,
            cloudDownloadState: cloudState
        )
    }

    static func kindString(
        url: URL,
        isDirectory: Bool,
        isSymbolicLink: Bool,
        localizedTypeDescription: String?
    ) -> String {
        let base: String
        if let desc = localizedTypeDescription, !desc.isEmpty {
            base = desc
        } else if isDirectory {
            base = "Folder"
        } else if url.pathExtension.isEmpty {
            base = "Document"
        } else {
            base = url.pathExtension.uppercased() + " file"
        }
        return isSymbolicLink ? "\(base) (symlink)" : base
    }

    private static func cloudState(
        isUbiquitous: Bool,
        isDownloading: Bool,
        status: URLUbiquitousItemDownloadingStatus?
    ) -> CloudDownloadState {
        guard isUbiquitous else { return .local }
        if isDownloading { return .downloading }
        switch status {
        case .notDownloaded?:
            return .notDownloaded
        case .downloaded?:
            return .downloaded
        case .current?:
            return .current
        default:
            // Unknown / missing status — treat as available when ubiquitous.
            return .current
        }
    }
}
