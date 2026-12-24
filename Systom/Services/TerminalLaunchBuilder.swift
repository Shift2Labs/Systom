import Foundation

/// Generates terminal-specific launch scripts for Claude Code (Terminal).
enum TerminalLaunchBuilder {
    /// Interactive shell line run inside the terminal: `cd <primary> && <claude command>`.
    static func interactiveShellLine(
        primaryDirectory: String,
        claudeCommand: String
    ) -> String {
        "cd \(ShellEscape.singleQuoted(primaryDirectory)) && \(claudeCommand)"
    }

    /// AppleScript / shell driver used to open a terminal and run `interactiveLine`.
    static func launchScript(app: TerminalApp, interactiveLine: String) -> String {
        let escapedLine = appleScriptEscaped(interactiveLine)
        switch app {
        case .iterm2:
            // Cold launch: iTerm opens an empty window on activate — reuse it.
            // Already running: always create a fresh window for the command.
            return """
            set wasRunning to application "iTerm" is running
            tell application "iTerm"
              activate
              if (not wasRunning) and ((count of windows) > 0) then
                -- reuse the window iTerm created on launch
              else
                create window with default profile
              end if
              tell current session of current window
                write text "\(escapedLine)"
              end tell
            end tell
            """
        case .terminal:
            // Cold launch: activate first, then run in the front window so we
            // don't get an extra empty window from `do script` alone.
            // Already running: `do script` opens one new window, then activate.
            return """
            set wasRunning to application "Terminal" is running
            tell application "Terminal"
              if not wasRunning then
                activate
                if (count of windows) = 0 then
                  do script "\(escapedLine)"
                else
                  do script "\(escapedLine)" in front window
                end if
              else
                do script "\(escapedLine)"
                activate
              end if
            end tell
            """
        case .ghostty:
            // Ghostty accepts -e to run a command; wrap in zsh -lc for cd + claude.
            let zshCommand = "zsh -lc \(ShellEscape.singleQuoted(interactiveLine))"
            return "open -na Ghostty --args -e \(zshCommand)"
        case .warp:
            // Warp: open app then send text via AppleScript when available; fallback open + pbcopy hint.
            return """
            tell application "Warp"
              activate
            end tell
            delay 0.4
            tell application "System Events"
              keystroke "\(escapedLine)"
              key code 36
            end tell
            """
        }
    }

    /// Whether the launch script should be run via `osascript` (AppleScript) vs `/bin/zsh -lc`.
    static func usesAppleScript(_ app: TerminalApp) -> Bool {
        switch app {
        case .iterm2, .terminal, .warp: return true
        case .ghostty: return false
        }
    }

    static func appleScriptEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Detect which supported terminals appear installed under /Applications (or user Applications).
    static func detectInstalled(fileManager: FileManager = .default) -> [TerminalApp] {
        TerminalApp.allCases.filter { isInstalled($0, fileManager: fileManager) }
    }

    static func isInstalled(_ app: TerminalApp, fileManager: FileManager = .default) -> Bool {
        let names: [String]
        switch app {
        case .iterm2:
            names = ["iTerm.app", "iTerm2.app"]
        case .terminal:
            names = ["Terminal.app"]
        case .ghostty:
            names = ["Ghostty.app"]
        case .warp:
            names = ["Warp.app"]
        }
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications").path,
        ]
        for root in searchRoots {
            for name in names {
                let path = (root as NSString).appendingPathComponent(name)
                if fileManager.fileExists(atPath: path) {
                    return true
                }
            }
        }
        // Terminal.app is always present on macOS.
        if app == .terminal { return true }
        return false
    }

    /// Prefer iTerm2 when installed, otherwise first installed, else Terminal.
    static func preferredDefault(fileManager: FileManager = .default) -> TerminalApp {
        let installed = detectInstalled(fileManager: fileManager)
        if installed.contains(.iterm2) { return .iterm2 }
        if let first = installed.first { return first }
        return .terminal
    }
}
