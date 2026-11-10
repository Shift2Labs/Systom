import Foundation

enum ArchiveOpsError: LocalizedError {
    case emptySelection
    case unsupported
    case processFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptySelection: return "Nothing to compress."
        case .unsupported: return "Unsupported archive type."
        case .processFailed(let message): return message
        }
    }
}

enum ArchiveOps {
    static func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ["zip", "tar", "gz", "tgz"].contains(ext) { return true }
        let name = url.lastPathComponent.lowercased()
        return name.hasSuffix(".tar.gz") || name.hasSuffix(".tar.bz2")
    }

    /// Compress sources into a new archive next to them (or in `directory`).
    static func compress(
        _ sources: [URL],
        format: Format = .zip,
        in directory: URL
    ) async throws -> URL {
        let cleaned = sources.map { $0.standardizedFileURL }
        guard !cleaned.isEmpty else { throw ArchiveOpsError.emptySelection }

        let baseName: String
        if cleaned.count == 1 {
            baseName = cleaned[0].deletingPathExtension().lastPathComponent
        } else {
            baseName = "Archive"
        }

        let parent = cleaned[0].deletingLastPathComponent().standardizedFileURL
        let names = cleaned.map(\.lastPathComponent)
        // Relative names only work when everything shares one parent.
        let sameParent = cleaned.allSatisfy {
            $0.deletingLastPathComponent().standardizedFileURL == parent
        }
        let cwd = sameParent ? parent : directory.standardizedFileURL
        let entries = sameParent ? names : cleaned.map(\.path)

        switch format {
        case .zip:
            let dest = uniqueURL(base: "\(baseName).zip", in: directory)
            try await run(
                "/usr/bin/zip",
                arguments: ["-r", "-q", dest.path] + entries,
                currentDirectory: cwd.path
            )
            return dest

        case .tar:
            let dest = uniqueURL(base: "\(baseName).tar", in: directory)
            try await run(
                "/usr/bin/tar",
                arguments: ["-cf", dest.path] + entries,
                currentDirectory: cwd.path
            )
            return dest

        case .tarGzip:
            let dest = uniqueURL(base: "\(baseName).tar.gz", in: directory)
            try await run(
                "/usr/bin/tar",
                arguments: ["-czf", dest.path] + entries,
                currentDirectory: cwd.path
            )
            return dest

        case .gzip:
            guard cleaned.count == 1, !cleaned[0].hasDirectoryPath else {
                throw ArchiveOpsError.processFailed("gzip works on a single file.")
            }
            let source = cleaned[0]
            let dest = uniqueURL(base: source.lastPathComponent + ".gz", in: directory)
            try await runShell(
                "/usr/bin/gzip -c \(shellEscape(source.path)) > \(shellEscape(dest.path))"
            )
            return dest
        }
    }

    /// Extract archive into `directory` (usually the archive’s parent).
    @discardableResult
    static func extract(_ archive: URL, to directory: URL) async throws -> URL {
        let src = archive.standardizedFileURL
        let destDir = directory.standardizedFileURL
        let name = src.lastPathComponent.lowercased()
        let ext = src.pathExtension.lowercased()

        if ext == "zip" {
            try await run(
                "/usr/bin/unzip",
                arguments: ["-q", "-o", src.path, "-d", destDir.path],
                currentDirectory: destDir.path
            )
            return destDir
        }

        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tgz") || (ext == "gz" && name.contains(".tar.")) {
            try await run(
                "/usr/bin/tar",
                arguments: ["-xzf", src.path, "-C", destDir.path],
                currentDirectory: destDir.path
            )
            return destDir
        }

        if ext == "tar" {
            try await run(
                "/usr/bin/tar",
                arguments: ["-xf", src.path, "-C", destDir.path],
                currentDirectory: destDir.path
            )
            return destDir
        }

        if ext == "gz" {
            let outName = String(src.lastPathComponent.dropLast(3)) // strip .gz
            let dest = uniqueURL(base: outName, in: destDir)
            try await runShell(
                "/usr/bin/gzip -dc \(shellEscape(src.path)) > \(shellEscape(dest.path))"
            )
            return dest
        }

        throw ArchiveOpsError.unsupported
    }

    enum Format: String, CaseIterable, Identifiable {
        case zip
        case tar
        case tarGzip
        case gzip

        var id: String { rawValue }

        var title: String {
            switch self {
            case .zip: return "ZIP Archive"
            case .tar: return "TAR Archive"
            case .tarGzip: return "TAR.GZ Archive"
            case .gzip: return "Gzip File"
            }
        }
    }

    private static func uniqueURL(base: String, in directory: URL) -> URL {
        let name = FileOps.uniqueName(base: base, in: directory)
        return directory.appendingPathComponent(name)
    }

    private static func run(
        _ launchPath: String,
        arguments: [String],
        currentDirectory: String
    ) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: launchPath)
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: currentDirectory)
            let err = Pipe()
            process.standardError = err
            process.standardOutput = Pipe()
            do {
                try process.run()
                process.terminationHandler = { proc in
                    if proc.terminationStatus == 0 {
                        cont.resume()
                    } else {
                        let data = err.fileHandleForReading.readDataToEndOfFile()
                        let message = String(data: data, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        cont.resume(
                            throwing: ArchiveOpsError.processFailed(
                                message?.isEmpty == false
                                    ? message!
                                    : "\(launchPath) failed (\(proc.terminationStatus))"
                            )
                        )
                    }
                }
            } catch {
                cont.resume(throwing: ArchiveOpsError.processFailed(error.localizedDescription))
            }
        }
    }

    private static func runShell(_ command: String) async throws {
        try await run("/bin/zsh", arguments: ["-c", command], currentDirectory: "/")
    }

    private static func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private extension URL {
    var hasDirectoryPath: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
}
