import Foundation

/// Whether a launcher appears for file or folder context menus.
enum LauncherAppliesTo: String, Codable, CaseIterable, Identifiable, Sendable {
    case file
    case folder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .file: return "File"
        case .folder: return "Folder"
        }
    }
}

struct Launcher: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// Shell command. `{path}` is replaced with the target file or folder path.
    var command: String
    /// Controls Open With visibility: file vs folder context.
    var appliesTo: LauncherAppliesTo

    init(
        id: UUID = UUID(),
        title: String,
        command: String,
        appliesTo: LauncherAppliesTo = .folder
    ) {
        self.id = id
        self.title = title
        self.command = command
        self.appliesTo = appliesTo
    }

    /// Older `launchers.json` entries omit `appliesTo`; treat them as folder launchers.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        command = try container.decode(String.self, forKey: .command)
        appliesTo = try container.decodeIfPresent(LauncherAppliesTo.self, forKey: .appliesTo) ?? .folder
    }

    static let defaults: [Launcher] = [
        Launcher(
            title: "Terminal Here",
            command: "open -a Terminal \"{path}\"",
            appliesTo: .folder
        ),
        Launcher(
            title: "VS Code Here",
            command: "open -a \"Visual Studio Code\" \"{path}\"",
            appliesTo: .folder
        ),
    ]

    func matches(isDirectory: Bool) -> Bool {
        appliesTo == (isDirectory ? .folder : .file)
    }

    func resolvedCommand(for path: String) -> String {
        command
            .replacingOccurrences(of: "{path}", with: path)
            .replacingOccurrences(of: "{file}", with: path)
    }
}

extension Array where Element == Launcher {
    func matching(isDirectory: Bool) -> [Launcher] {
        filter { $0.matches(isDirectory: isDirectory) }
    }
}
