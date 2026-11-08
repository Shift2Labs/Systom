import Foundation

struct FileNode: Identifiable, Hashable, Sendable {
    var id: URL { url }
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
    let isHidden: Bool

    static func from(url: URL, resourceValues: URLResourceValues) -> FileNode {
        let name = url.lastPathComponent
        let isDirectory = resourceValues.isDirectory == true
        let isHiddenFlag = resourceValues.isHidden == true
        let isDotfile = name.hasPrefix(".")
        return FileNode(
            url: url,
            name: name,
            isDirectory: isDirectory,
            size: isDirectory ? nil : (resourceValues.fileSize.map { Int64($0) }),
            modified: resourceValues.contentModificationDate,
            isHidden: isHiddenFlag || isDotfile
        )
    }
}
