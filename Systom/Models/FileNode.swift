import Foundation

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
        return FileNode(
            url: url,
            name: name,
            isDirectory: isDirectory,
            size: isDirectory ? nil : (resourceValues.fileSize.map { Int64($0) }),
            modified: resourceValues.contentModificationDate,
            isHidden: isHiddenFlag || isDotfile,
            isSymbolicLink: isLink,
            symbolicLinkDestination: destination
        )
    }
}
