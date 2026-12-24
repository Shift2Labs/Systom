import AppKit
import Foundation

/// Protocol for launching an AI harness against one or more directories.
protocol HarnessLaunching: Sendable {
    func launch(
        preset: HarnessPresetID,
        directories: [URL],
        settings: HarnessLaunchSettings
    ) throws
}

struct HarnessLaunchSettings: Equatable, Sendable {
    var preferredTerminal: TerminalApp
    var loadClaudeMDFromAddedDirectories: Bool

    static let `default` = HarnessLaunchSettings(
        preferredTerminal: .terminal,
        loadClaudeMDFromAddedDirectories: false
    )
}

enum HarnessLaunchError: LocalizedError {
    case noDirectories
    case missingPaths([String])
    case processFailed(String)
    case vsCodeOpenFailed

    var errorDescription: String? {
        switch self {
        case .noDirectories:
            return "Select at least one folder to launch an AI harness."
        case .missingPaths(let paths):
            let listed = paths.prefix(3).joined(separator: ", ")
            let suffix = paths.count > 3 ? "…" : ""
            return "Some paths no longer exist: \(listed)\(suffix)"
        case .processFailed(let message):
            return message
        case .vsCodeOpenFailed:
            return "Could not open Visual Studio Code. Is it installed?"
        }
    }
}

/// Default harness launcher (Claude Code Terminal + VS Code workspace).
struct HarnessLauncher: HarnessLaunching {
    /// Visual Studio Code bundle identifier — never open `.code-workspace` via generic URL handlers.
    static let vsCodeBundleIdentifier = "com.microsoft.VSCode"

    var runProcess: @Sendable (URL, [String], URL?, [String: String]?) throws -> Void = { exe, args, cwd, env in
        let process = Process()
        process.executableURL = exe
        process.arguments = args
        process.currentDirectoryURL = cwd
        if let env { process.environment = env }
        process.standardOutput = FileHandle.nullDevice
        let err = Pipe()
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let data = err.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let message = text.isEmpty
                ? "Process exited with status \(process.terminationStatus)."
                : text
            throw HarnessLaunchError.processFailed(message)
        }
    }

    /// Resolves the VS Code `code` CLI when present and executable.
    var resolveVSCodeCLI: @Sendable () -> URL? = { Self.defaultVSCodeCLI() }

    /// Writes a `.code-workspace` for the given directories (injectable for tests).
    var writeWorkspace: @Sendable ([String], Bool) throws -> URL = { directories, loadClaudeMD in
        try VSCodeWorkspaceBuilder.writeWorkspaceFile(
            directories: directories,
            loadClaudeMDFromAddedDirectories: loadClaudeMD
        )
    }

    func launch(
        preset: HarnessPresetID,
        directories: [URL],
        settings: HarnessLaunchSettings
    ) throws {
        let existing = directories
            .map(\.standardizedFileURL)
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard let primary = existing.first else {
            throw HarnessLaunchError.noDirectories
        }
        let dirPaths = existing.map(\.path)

        switch preset {
        case .claudeCodeTerminal:
            try launchTerminal(
                directories: dirPaths,
                primary: primary,
                settings: settings
            )
        case .claudeCodeVSCode:
            try launchVSCode(
                directories: dirPaths,
                settings: settings
            )
        }
    }

    private func launchTerminal(
        directories: [String],
        primary: URL,
        settings: HarnessLaunchSettings
    ) throws {
        let claude = ClaudeCodeCommand.shellCommand(
            directories: directories,
            loadClaudeMDFromAddedDirectories: settings.loadClaudeMDFromAddedDirectories
        )
        let line = TerminalLaunchBuilder.interactiveShellLine(
            primaryDirectory: primary.path,
            claudeCommand: claude
        )
        let script = TerminalLaunchBuilder.launchScript(
            app: settings.preferredTerminal,
            interactiveLine: line
        )
        if TerminalLaunchBuilder.usesAppleScript(settings.preferredTerminal) {
            try runProcess(
                URL(fileURLWithPath: "/usr/bin/osascript"),
                ["-e", script],
                nil,
                nil
            )
        } else {
            try runProcess(
                URL(fileURLWithPath: "/bin/zsh"),
                ["-lc", script],
                nil,
                nil
            )
        }
    }

    private func launchVSCode(
        directories: [String],
        settings: HarnessLaunchSettings
    ) throws {
        let workspace = try writeWorkspace(
            directories,
            settings.loadClaudeMDFromAddedDirectories
        )

        // Prefer the bundled `code` CLI when we can resolve it directly.
        if let cli = resolveVSCodeCLI() {
            try runProcess(cli, [workspace.path], nil, nil)
            return
        }

        // Force Visual Studio Code by bundle ID — never hand `.code-workspace`
        // to the generic URL handler (which may open Cursor / other editors).
        do {
            try runProcess(
                URL(fileURLWithPath: "/usr/bin/open"),
                ["-b", Self.vsCodeBundleIdentifier, workspace.path],
                nil,
                nil
            )
        } catch {
            do {
                try runProcess(
                    URL(fileURLWithPath: "/usr/bin/open"),
                    ["-a", "Visual Studio Code", workspace.path],
                    nil,
                    nil
                )
            } catch {
                throw HarnessLaunchError.vsCodeOpenFailed
            }
        }
    }

    /// Looks up VS Code's bundled `code` CLI by known install paths / bundle ID.
    static func defaultVSCodeCLI(
        applicationURL: (String) -> URL? = { bundleID in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        },
        isExecutable: (String) -> Bool = { path in
            FileManager.default.isExecutableFile(atPath: path)
        }
    ) -> URL? {
        var candidates: [URL] = []
        if let appURL = applicationURL(vsCodeBundleIdentifier) {
            candidates.append(
                appURL.appendingPathComponent("Contents/Resources/app/bin/code")
            )
        }
        candidates.append(
            URL(fileURLWithPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code")
        )
        for url in candidates where isExecutable(url.path) {
            return url
        }
        return nil
    }
}
