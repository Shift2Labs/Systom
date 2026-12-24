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

    var openURLs: @Sendable ([URL]) -> Bool = { urls in
        guard !urls.isEmpty else { return false }
        return urls.allSatisfy { NSWorkspace.shared.open($0) }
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
        let workspace = try VSCodeWorkspaceBuilder.writeWorkspaceFile(
            directories: directories,
            loadClaudeMDFromAddedDirectories: settings.loadClaudeMDFromAddedDirectories
        )
        // Prefer `code` CLI when on PATH; fall back to NSWorkspace / open -a.
        if whichCode() != nil {
            try runProcess(
                URL(fileURLWithPath: "/bin/zsh"),
                ["-lc", "code \(ShellEscape.singleQuoted(workspace.path))"],
                nil,
                nil
            )
            return
        }
        let opened = openURLs([workspace])
        if !opened {
            try runProcess(
                URL(fileURLWithPath: "/usr/bin/open"),
                ["-a", "Visual Studio Code", workspace.path],
                nil,
                nil
            )
        }
    }

    private func whichCode() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = ["code"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let path = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (path?.isEmpty == false) ? path : nil
        } catch {
            return nil
        }
    }
}
