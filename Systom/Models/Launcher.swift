import Foundation

struct Launcher: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// Shell command. Use `{path}` as a placeholder for the target directory.
    var command: String

    init(id: UUID = UUID(), title: String, command: String) {
        self.id = id
        self.title = title
        self.command = command
    }

    static let defaults: [Launcher] = [
        Launcher(
            title: "Terminal Here",
            command: "open -a Terminal \"{path}\""
        ),
        Launcher(
            title: "VS Code Here",
            command: "open -a \"Visual Studio Code\" \"{path}\""
        ),
    ]

    func resolvedCommand(for path: String) -> String {
        command.replacingOccurrences(of: "{path}", with: path)
    }
}
