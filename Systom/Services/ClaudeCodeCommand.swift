import Foundation

/// Builds Claude Code CLI invocations for multi-directory launches.
enum ClaudeCodeCommand {
    static let additionalClaudeMDEnvKey = "CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD"

    /// Shell command fragment: `claude` plus optional `--add-dir` for non-primary directories.
    /// - Parameters:
    ///   - directories: Ordered directory paths; first is primary `cwd` and omitted from `--add-dir`.
    ///   - loadClaudeMDFromAddedDirectories: When true, prefix env assignment for Claude MD loading.
    static func shellCommand(
        directories: [String],
        loadClaudeMDFromAddedDirectories: Bool
    ) -> String {
        let addDirs = Array(directories.dropFirst())
        var parts: [String] = []
        if loadClaudeMDFromAddedDirectories {
            parts.append("\(additionalClaudeMDEnvKey)=1")
        }
        parts.append("claude")
        if !addDirs.isEmpty {
            parts.append("--add-dir")
            parts.append(ShellEscape.singleQuotedArguments(addDirs))
        }
        return parts.joined(separator: " ")
    }

    /// Environment dictionary for process launches (nil values omitted).
    static func environment(
        loadClaudeMDFromAddedDirectories: Bool,
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        if loadClaudeMDFromAddedDirectories {
            env[additionalClaudeMDEnvKey] = "1"
        } else {
            env.removeValue(forKey: additionalClaudeMDEnvKey)
        }
        return env
    }
}
