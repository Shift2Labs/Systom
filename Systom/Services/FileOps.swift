import Foundation

enum FileOpsError: LocalizedError {
    case emptyName
    case alreadyExists(String)
    case nothingToPaste
    case underlying(Error)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "Name cannot be empty."
        case .alreadyExists(let name):
            return "“\(name)” already exists."
        case .nothingToPaste:
            return "Nothing to paste."
        case .underlying(let error):
            return error.localizedDescription
        }
    }
}

enum FileOps {
    static func uniqueName(base: String, in directory: URL) -> String {
        let fm = FileManager.default
        var candidate = base
        var index = 2
        while fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            if let dot = base.lastIndex(of: "."), dot != base.startIndex {
                let stem = String(base[..<dot])
                let ext = String(base[dot...])
                candidate = "\(stem) \(index)\(ext)"
            } else {
                candidate = "\(base) \(index)"
            }
            index += 1
        }
        return candidate
    }

    static func uniqueUntitledFolderName(in directory: URL) -> String {
        uniqueName(base: "Untitled Folder", in: directory)
    }

    static func uniqueUntitledFileName(in directory: URL) -> String {
        uniqueName(base: "Untitled.txt", in: directory)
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

    @discardableResult
    static func createFile(named name: String, in directory: URL) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FileOpsError.emptyName }

        let destination = directory.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: destination.path) {
            throw FileOpsError.alreadyExists(trimmed)
        }

        let created = FileManager.default.createFile(atPath: destination.path, contents: Data(), attributes: nil)
        guard created else {
            throw FileOpsError.underlying(
                NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES), userInfo: [
                    NSLocalizedDescriptionKey: "Could not create file."
                ])
            )
        }
        return destination.standardizedFileURL
    }

    /// Copy sources into `directory`, uniquifying names on collision. Returns created URLs.
    @discardableResult
    static func copyItems(_ sources: [URL], to directory: URL) throws -> [URL] {
        var created: [URL] = []
        let fm = FileManager.default
        for source in sources {
            let name = uniqueName(base: source.lastPathComponent, in: directory)
            let destination = directory.appendingPathComponent(name)
            do {
                try fm.copyItem(at: source, to: destination)
                created.append(destination.standardizedFileURL)
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return created
    }

    /// Duplicate items as uniquified siblings (Finder-style “copy”).
    @discardableResult
    static func duplicateItems(_ sources: [URL]) throws -> [URL] {
        var created: [URL] = []
        let fm = FileManager.default
        for source in sources {
            let src = source.standardizedFileURL
            let parent = src.deletingLastPathComponent()
            let base = src.lastPathComponent
            let copyBase: String
            if let dot = base.lastIndex(of: "."), dot != base.startIndex {
                copyBase = "\(base[..<dot]) copy\(base[dot...])"
            } else {
                copyBase = "\(base) copy"
            }
            let name = uniqueName(base: copyBase, in: parent)
            let destination = parent.appendingPathComponent(name)
            do {
                try fm.copyItem(at: src, to: destination)
                created.append(destination.standardizedFileURL)
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return created
    }

    /// Cut paste: copy into `directory`, then delete originals.
    @discardableResult
    static func cutPasteItems(_ sources: [URL], to directory: URL) throws -> [URL] {
        let created = try copyItems(sources, to: directory)
        let fm = FileManager.default
        for source in sources {
            // Skip deleting if paste landed on the same path (edge case).
            let destPaths = Set(created.map(\.path))
            if destPaths.contains(source.standardizedFileURL.path) { continue }
            do {
                try fm.removeItem(at: source)
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return created
    }

    /// Rename a file or folder within its parent directory. Returns the new URL.
    @discardableResult
    static func renameItem(at url: URL, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FileOpsError.emptyName }
        if trimmed.contains("/") || trimmed == "." || trimmed == ".." {
            throw FileOpsError.underlying(
                NSError(domain: NSPOSIXErrorDomain, code: Int(EINVAL), userInfo: [
                    NSLocalizedDescriptionKey: "Invalid name."
                ])
            )
        }

        let source = url.standardizedFileURL
        let destination = source.deletingLastPathComponent().appendingPathComponent(trimmed).standardizedFileURL
        if destination.path == source.path {
            return source
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            throw FileOpsError.alreadyExists(trimmed)
        }
        do {
            try FileManager.default.moveItem(at: source, to: destination)
            return destination
        } catch {
            throw FileOpsError.underlying(error)
        }
    }

    /// Move items to the Trash (Finder-style Delete). Returns trash locations for Put Back.
    @discardableResult
    static func moveToTrash(_ sources: [URL]) throws -> [TrashedItem] {
        let fm = FileManager.default
        var trashed: [TrashedItem] = []
        for source in sources {
            do {
                var resulting: NSURL?
                try fm.trashItem(at: source, resultingItemURL: &resulting)
                if let trashURL = resulting as URL? {
                    trashed.append(
                        TrashedItem(
                            originalURL: source.standardizedFileURL,
                            trashURL: trashURL.standardizedFileURL
                        )
                    )
                }
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return trashed
    }

    /// Restore trashed items to their original folders (unique name if taken).
    @discardableResult
    static func putBack(_ items: [TrashedItem]) throws -> [URL] {
        let fm = FileManager.default
        var restored: [URL] = []
        for item in items {
            let parent = item.originalURL.deletingLastPathComponent()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
                throw FileOpsError.underlying(
                    NSError(
                        domain: NSCocoaErrorDomain,
                        code: NSFileNoSuchFileError,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "Can’t put back “\(item.originalURL.lastPathComponent)” — original folder is gone."
                        ]
                    )
                )
            }
            guard fm.fileExists(atPath: item.trashURL.path) else {
                throw FileOpsError.underlying(
                    NSError(
                        domain: NSCocoaErrorDomain,
                        code: NSFileNoSuchFileError,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "Can’t put back “\(item.originalURL.lastPathComponent)” — it’s no longer in Trash."
                        ]
                    )
                )
            }
            let name = uniqueName(base: item.originalURL.lastPathComponent, in: parent)
            let destination = parent.appendingPathComponent(name)
            do {
                try fm.moveItem(at: item.trashURL, to: destination)
                restored.append(destination.standardizedFileURL)
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return restored
    }

    /// Move a single item back toward its pre-move path (undo helper).
    @discardableResult
    static func moveItemUndoing(from current: URL, original: URL) throws -> URL {
        let fm = FileManager.default
        let src = current.standardizedFileURL
        let intended = original.standardizedFileURL
        let parent = intended.deletingLastPathComponent()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: parent.path, isDirectory: &isDir), isDir.boolValue else {
            throw FileOpsError.underlying(
                NSError(
                    domain: NSCocoaErrorDomain,
                    code: NSFileNoSuchFileError,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Can’t undo move of “\(intended.lastPathComponent)” — original folder is gone."
                    ]
                )
            )
        }
        if src == intended { return src }
        let destination: URL
        if !fm.fileExists(atPath: intended.path) {
            destination = intended
        } else {
            let name = uniqueName(base: intended.lastPathComponent, in: parent)
            destination = parent.appendingPathComponent(name)
        }
        do {
            try fm.moveItem(at: src, to: destination)
            return destination.standardizedFileURL
        } catch {
            throw FileOpsError.underlying(error)
        }
    }

    /// Move sources into `directory` (same-volume rename when possible).
    @discardableResult
    static func moveItems(_ sources: [URL], to directory: URL) throws -> [MovedItem] {
        var moved: [MovedItem] = []
        let fm = FileManager.default
        let destDir = directory.standardizedFileURL
        for source in sources {
            let src = source.standardizedFileURL
            // Don't move a folder into itself / descendant.
            if src.path == destDir.path || destDir.path.hasPrefix(src.path + "/") {
                continue
            }
            if src.deletingLastPathComponent().standardizedFileURL == destDir {
                continue
            }
            let name = uniqueName(base: src.lastPathComponent, in: destDir)
            let destination = destDir.appendingPathComponent(name)
            do {
                try fm.moveItem(at: src, to: destination)
                moved.append(MovedItem(from: src, to: destination.standardizedFileURL))
            } catch {
                throw FileOpsError.underlying(error)
            }
        }
        return moved
    }
}
