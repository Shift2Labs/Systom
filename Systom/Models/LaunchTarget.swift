import Foundation

/// Snapshot of a custom Open Here launcher for history relaunch without depending on the live store.
struct CustomLauncherSnapshot: Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var command: String
    var appliesTo: LauncherAppliesTo

    init(id: UUID = UUID(), title: String, command: String, appliesTo: LauncherAppliesTo) {
        self.id = id
        self.title = title
        self.command = command
        self.appliesTo = appliesTo
    }

    init(_ launcher: Launcher) {
        id = launcher.id
        title = launcher.title
        command = launcher.command
        appliesTo = launcher.appliesTo
    }

    var asLauncher: Launcher {
        Launcher(id: id, title: title, command: command, appliesTo: appliesTo)
    }
}

/// Unified Open With target: user launchers or built-in AI harness presets.
enum LaunchTarget: Codable, Hashable, Sendable, Identifiable {
    case custom(CustomLauncherSnapshot)
    case harness(HarnessPresetID)

    var id: String {
        switch self {
        case .custom(let snapshot):
            return "custom:\(snapshot.id.uuidString)"
        case .harness(let preset):
            return "harness:\(preset.rawValue)"
        }
    }

    var displayName: String {
        switch self {
        case .custom(let snapshot):
            return snapshot.title
        case .harness(let preset):
            return preset.title
        }
    }

    static func custom(_ launcher: Launcher) -> LaunchTarget {
        .custom(CustomLauncherSnapshot(launcher))
    }
}

/// Menu row for Open With (custom launcher or harness).
enum OpenWithMenuItem: Identifiable, Hashable {
    case launcher(Launcher)
    case harness(HarnessPresetID)

    var id: String {
        switch self {
        case .launcher(let launcher):
            return "launcher:\(launcher.id.uuidString)"
        case .harness(let preset):
            return "harness:\(preset.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .launcher(let launcher):
            return launcher.title
        case .harness(let preset):
            return preset.title
        }
    }

    var target: LaunchTarget {
        switch self {
        case .launcher(let launcher):
            return .custom(launcher)
        case .harness(let preset):
            return .harness(preset)
        }
    }

    /// Build Open With rows for a file or folder context.
    static func menuItems(
        launchers: [Launcher],
        isDirectory: Bool,
        includeHarnesses: Bool = true
    ) -> [OpenWithMenuItem] {
        var items: [OpenWithMenuItem] = launchers
            .matching(isDirectory: isDirectory)
            .map { .launcher($0) }
        if includeHarnesses, isDirectory {
            for preset in HarnessPresetID.allCases {
                items.append(.harness(preset))
            }
        }
        return items
    }
}
