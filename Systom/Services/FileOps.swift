import Foundation

enum FileOpsError: LocalizedError {
    case emptyName
    case alreadyExists(String)
    case underlying(Error)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Folder name cannot be empty."
        case .alreadyExists(let name):
            return "“\(name)” already exists."
        case .underlying(let error):
            return error.localizedDescription
        }
    }
}

enum FileOps {
    static func uniqueUntitledName(in directory: URL) -> String {
        let fm = FileManager.default
        let base = "Untitled Folder"
        var candidate = base
        var index = 2
        while fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            candidate = "\(base) \(index)"
            index += 1
        }
        return candidate
    }

    @discardableResult
    static func createFolder(named name: String, in directory: URL) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FileOpsError.emptyName }

        let destination = directory.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: destination.path) {
            throw FileOpsError.alreadyExists(trimmed)
        }

        do {
            try FileManager.default.createDirectory(
                at: destination,
                withIntermediateDirectories: false,
                attributes: nil
            )
            return destination.standardizedFileURL
        } catch {
            throw FileOpsError.underlying(error)
        }
    }
}
