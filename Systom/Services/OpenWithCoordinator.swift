import Combine
import Foundation

/// Coordinates custom launchers + harnesses and records Open With history.
@MainActor
final class OpenWithCoordinator: ObservableObject {
    static let shared = OpenWithCoordinator()

    var harnessLauncher: HarnessLaunching = HarnessLauncher()
    let history: OpenWithHistoryStore

    @Published var lastError: String?

    init(history: OpenWithHistoryStore? = nil) {
        self.history = history ?? .shared
    }

    func harnessSettings(from preferences: AppPreferences) -> HarnessLaunchSettings {
        HarnessLaunchSettings(
            preferredTerminal: preferences.preferredTerminal,
            loadClaudeMDFromAddedDirectories: preferences.loadClaudeMDFromAddedDirectories
        )
    }

    /// Directory URLs among `urls`, preserving order (for harness / multi-folder launches).
    static func directoryURLs(from urls: [URL]) -> [URL] {
        urls
            .map(\.standardizedFileURL)
            .filter { url in
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                    && isDir.boolValue
            }
    }

    /// Launch `target` with `urls`. Records history on success.
    @discardableResult
    func launch(
        target: LaunchTarget,
        urls: [URL],
        preferences: AppPreferences,
        launcherStore: LauncherStore,
        skipMissing: Bool = true
    ) throws -> [URL] {
        lastError = nil
        let existing = urls
            .map(\.standardizedFileURL)
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let missing = urls
            .map(\.standardizedFileURL.path)
            .filter { !FileManager.default.fileExists(atPath: $0) }

        if existing.isEmpty {
            throw HarnessLaunchError.noDirectories
        }
        if !missing.isEmpty, !skipMissing {
            throw HarnessLaunchError.missingPaths(missing)
        }

        switch target {
        case .custom(let snapshot):
            guard let primary = existing.first else {
                throw HarnessLaunchError.noDirectories
            }
            launcherStore.run(snapshot.asLauncher, at: primary)
            if let error = launcherStore.lastError {
                lastError = error
                throw HarnessLaunchError.processFailed(error)
            }
        case .harness(let preset):
            let directories = Self.directoryURLs(from: existing)
            guard !directories.isEmpty else {
                throw HarnessLaunchError.noDirectories
            }
            try harnessLauncher.launch(
                preset: preset,
                directories: directories,
                settings: harnessSettings(from: preferences)
            )
        }

        history.record(target: target, paths: existing)
        return existing
    }
}
