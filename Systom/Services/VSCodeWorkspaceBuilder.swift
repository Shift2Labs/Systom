import Foundation

/// Builds VS Code multi-root `.code-workspace` files for Claude Code (VS Code) launches.
enum VSCodeWorkspaceBuilder {
    struct WorkspaceFolder: Codable, Equatable, Sendable {
        var path: String
    }

    struct WorkspaceSettings: Codable, Equatable, Sendable {
        var hideTerminalOnStartup: String

        enum CodingKeys: String, CodingKey {
            case hideTerminalOnStartup = "terminal.integrated.hideOnStartup"
        }
    }

    struct TaskOptions: Codable, Equatable, Sendable {
        var cwd: String
    }

    struct TaskRunOptions: Codable, Equatable, Sendable {
        var runOn: String
    }

    struct TaskPresentation: Codable, Equatable, Sendable {
        var reveal: String
        var focus: Bool
        var panel: String
    }

    struct WorkspaceTask: Codable, Equatable, Sendable {
        var label: String
        var type: String
        var command: String
        var options: TaskOptions
        var runOptions: TaskRunOptions
        var presentation: TaskPresentation
        var isBackground: Bool
        var problemMatcher: [String]
    }

    struct WorkspaceTasksFile: Codable, Equatable, Sendable {
        var version: String
        var tasks: [WorkspaceTask]
    }

    struct WorkspaceDocument: Codable, Equatable, Sendable {
        var folders: [WorkspaceFolder]
        var settings: WorkspaceSettings
        var tasks: WorkspaceTasksFile

        static func make(
            directories: [String],
            claudeShellCommand: String,
            primaryDirectory: String
        ) -> WorkspaceDocument {
            let task = WorkspaceTask(
                label: "Claude Code",
                type: "shell",
                command: claudeShellCommand,
                options: TaskOptions(cwd: primaryDirectory),
                runOptions: TaskRunOptions(runOn: "folderOpen"),
                presentation: TaskPresentation(reveal: "always", focus: true, panel: "dedicated"),
                isBackground: true,
                problemMatcher: []
            )
            return WorkspaceDocument(
                folders: directories.map { WorkspaceFolder(path: $0) },
                settings: WorkspaceSettings(hideTerminalOnStartup: "always"),
                tasks: WorkspaceTasksFile(version: "2.0.0", tasks: [task])
            )
        }
    }

    /// JSON string for a `.code-workspace` file (pretty-printed, sorted keys where possible).
    static func workspaceJSON(
        directories: [String],
        loadClaudeMDFromAddedDirectories: Bool
    ) throws -> String {
        guard let primary = directories.first else {
            throw WorkspaceError.noDirectories
        }
        let claudeCommand = ClaudeCodeCommand.shellCommand(
            directories: directories,
            loadClaudeMDFromAddedDirectories: false
        )
        var taskCommand = claudeCommand
        if loadClaudeMDFromAddedDirectories {
            taskCommand = "\(ClaudeCodeCommand.additionalClaudeMDEnvKey)=1 \(claudeCommand)"
        }

        let document = WorkspaceDocument.make(
            directories: directories,
            claudeShellCommand: taskCommand,
            primaryDirectory: primary
        )
        return try encodeJSON(document)
    }

    /// Write a workspace under Application Support/Systom/workspaces and return its URL.
    static func writeWorkspaceFile(
        directories: [String],
        loadClaudeMDFromAddedDirectories: Bool,
        id: UUID = UUID(),
        fileManager: FileManager = .default
    ) throws -> URL {
        let support = try applicationSupportSystom(fileManager: fileManager)
        let dir = support.appendingPathComponent("workspaces", isDirectory: true)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(id.uuidString).code-workspace")
        let json = try workspaceJSON(
            directories: directories,
            loadClaudeMDFromAddedDirectories: loadClaudeMDFromAddedDirectories
        )
        try json.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func applicationSupportSystom(fileManager: FileManager = .default) throws -> URL {
        guard let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw WorkspaceError.applicationSupportUnavailable
        }
        let dir = support.appendingPathComponent("Systom", isDirectory: true)
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    enum WorkspaceError: LocalizedError {
        case noDirectories
        case applicationSupportUnavailable
        case encodingFailed

        var errorDescription: String? {
            switch self {
            case .noDirectories:
                return "At least one directory is required for a VS Code workspace."
            case .applicationSupportUnavailable:
                return "Application Support directory is unavailable."
            case .encodingFailed:
                return "Failed to encode .code-workspace JSON."
            }
        }
    }

    private static func encodeJSON(_ document: WorkspaceDocument) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try encoder.encode(document)
            guard let string = String(data: data, encoding: .utf8) else {
                throw WorkspaceError.encodingFailed
            }
            return string
        } catch let error as WorkspaceError {
            throw error
        } catch {
            throw WorkspaceError.encodingFailed
        }
    }
}
