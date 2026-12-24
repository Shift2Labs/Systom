import Foundation

/// Built-in AI harness launch presets (not user-authored shell launchers).
enum HarnessPresetID: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case claudeCodeTerminal = "claude-code-terminal"
    case claudeCodeVSCode = "claude-code-vscode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claudeCodeTerminal: return "Claude Code (Terminal)"
        case .claudeCodeVSCode: return "Claude Code (VS Code)"
        }
    }

    /// Harness presets apply to directories only.
    var appliesToDirectories: Bool { true }
}

/// Preferred terminal for Claude Code (Terminal) launches.
enum TerminalApp: String, Codable, CaseIterable, Identifiable, Sendable, Hashable {
    case iterm2
    case terminal
    case ghostty
    case warp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iterm2: return "iTerm2"
        case .terminal: return "Terminal"
        case .ghostty: return "Ghostty"
        case .warp: return "Warp"
        }
    }

    /// `NSWorkspace` / `open -a` application name.
    var applicationName: String {
        switch self {
        case .iterm2: return "iTerm"
        case .terminal: return "Terminal"
        case .ghostty: return "Ghostty"
        case .warp: return "Warp"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .iterm2: return "com.googlecode.iterm2"
        case .terminal: return "com.apple.Terminal"
        case .ghostty: return "com.mitchellh.ghostty"
        case .warp: return "dev.warp.Warp-Stable"
        }
    }
}
