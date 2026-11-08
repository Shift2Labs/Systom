import Foundation

struct Launcher: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// Shell command. `{path}` is replaced with the target file or folder path.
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
        command
            .replacingOccurrences(of: "{path}", with: path)
            .replacingOccurrences(of: "{file}", with: path)
    }
}
