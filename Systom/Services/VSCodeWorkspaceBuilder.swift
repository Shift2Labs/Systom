import Foundation

/// Builds VS Code multi-root `.code-workspace` files for Claude Code (VS Code) launches.
enum VSCodeWorkspaceBuilder {
    struct WorkspaceDocument: Equatable {
        var folders: [[String: String]]
        var settings: [String: String]
        var tasksVersion: String
        var tasks: [[String: Any]]

        static func make(
            directories: [String],
            claudeShellCommand: String,
            primaryDirectory: String
        ) -> WorkspaceDocument {
            let folders = directories.map { ["path": $0] }
            let task: [String: Any] = [
                "label": "Claude Code",
                "type": "shell",
                "command": claudeShellCommand,
                "options": ["cwd": primaryDirectory],
                "runOptions": ["runOn": "folderOpen"],
                "presentation": [
                    "reveal": "always",
                    "focus": true,
                    "panel": "dedicated",
                ],
                "isBackground": true,
                "problemMatcher": [] as [String],
            ]
            return WorkspaceDocument(
                folders: folders,
                settings: ["terminal.integrated.hideOnStartup": "always"],
                tasksVersion: "2.0.0",
                tasks: [task]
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
        // Task command runs with cwd = primary; omit env prefix here and set via options.env when needed.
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

    // MARK: - JSON encoding without Foundation JSONEncoder key-ordering issues for nested Any

    private static func encodeJSON(_ document: WorkspaceDocument) throws -> String {
        let root: [String: Any] = [
            "folders": document.folders,
            "settings": document.settings,
            "tasks": [
                "version": document.tasksVersion,
                "tasks": document.tasks,
            ],
        ]
        guard JSONSerialization.isValidJSONObject(root) else {
            throw WorkspaceError.encodingFailed
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        guard let string = String(data: data, encoding: .utf8) else {
            throw WorkspaceError.encodingFailed
        }
        return string
    }
}
