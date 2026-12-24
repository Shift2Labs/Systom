import Foundation

/// Shell-safe quoting for zsh/bash single-argument paths and command fragments.
enum ShellEscape {
    /// Wrap `value` in single quotes, escaping any embedded single quotes for POSIX shells.
    static func singleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Join arguments with spaces after single-quoting each one.
    static func singleQuotedArguments(_ values: [String]) -> String {
        values.map(singleQuoted).joined(separator: " ")
    }
}
