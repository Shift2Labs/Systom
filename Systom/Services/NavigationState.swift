import Foundation
import AppKit

@MainActor
final class NavigationState: ObservableObject {
    @Published var currentURL: URL {
        didSet {
            pathText = displayPath(for: currentURL)
            UserDefaults.standard.set(currentURL.path, forKey: Self.lastPathKey)
        }
    }

    @Published var pathText: String
    @Published var pathInvalid: Bool = false
    @Published var selectedURLs: Set<URL> = []
    @Published var hideHidden: Bool {
        didSet { UserDefaults.standard.set(hideHidden, forKey: Self.hideHiddenKey) }
    }

    @Published private(set) var canGoBack: Bool = false
    @Published private(set) var canGoForward: Bool = false

    private var backStack: [URL] = []
    private var forwardStack: [URL] = []

    private static let lastPathKey = "systom.lastPath"
    private static let hideHiddenKey = "systom.hideHidden"

    init() {
        let hideHidden = UserDefaults.standard.object(forKey: Self.hideHiddenKey) as? Bool ?? false
        self.hideHidden = hideHidden

        let start: URL
        if let saved = UserDefaults.standard.string(forKey: Self.lastPathKey) {
            let url = URL(fileURLWithPath: saved).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                start = url
            } else {
                start = FileManager.default.homeDirectoryForCurrentUser
            }
        } else {
            start = FileManager.default.homeDirectoryForCurrentUser
        }

        self.currentURL = start
        self.pathText = Self.displayPathStatic(for: start)
    }

    var targetDirectoryForActions: URL {
        if selectedURLs.count == 1, let only = selectedURLs.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: only.path, isDirectory: &isDir), isDir.boolValue {
                return only
            }
            return only.deletingLastPathComponent()
        }
        return currentURL
    }

    func navigate(to url: URL, recordHistory: Bool = true) {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir),
              isDir.boolValue else {
            pathInvalid = true
            return
        }

        pathInvalid = false
        if recordHistory, standardized != currentURL {
            backStack.append(currentURL)
            forwardStack.removeAll()
            updateHistoryFlags()
        }
        currentURL = standardized
        selectedURLs = []
    }

    /// Update the current folder in place (no history) — used after rename/delete of the
    /// current path or an ancestor so Back does not return to a missing location.
    func replaceLocation(with url: URL) {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir),
              isDir.boolValue else {
            pathInvalid = true
            return
        }
        pathInvalid = false
        currentURL = standardized
        selectedURLs = []
    }

    func goUp() {
        let parent = currentURL.deletingLastPathComponent()
        if parent.path != currentURL.path {
            navigate(to: parent)
        }
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentURL)
        currentURL = previous
        selectedURLs = []
        pathInvalid = false
        updateHistoryFlags()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        currentURL = next
        selectedURLs = []
        pathInvalid = false
        updateHistoryFlags()
    }

    func commitPathText() {
        let trimmed = pathText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pathInvalid = true
            pathText = displayPath(for: currentURL)
            return
        }

        let expanded: String
        if trimmed == "~" || trimmed.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            expanded = trimmed == "~" ? home : home + String(trimmed.dropFirst())
        } else {
            expanded = trimmed
        }

        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            navigate(to: url)
        } else {
            pathInvalid = true
        }
    }

    func resetPathText() {
        pathText = displayPath(for: currentURL)
        pathInvalid = false
    }

    func openSelectionOrURL(_ url: URL) {
        ensureCloudDownloadedIfNeeded(url)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            navigate(to: url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Kick off an iCloud download for dataless ubiquity items before open/preview.
    @discardableResult
    func ensureCloudDownloadedIfNeeded(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
            .ubiquitousItemIsDownloadingKey,
        ])
        guard values?.isUbiquitousItem == true else { return false }
        if values?.ubiquitousItemIsDownloading == true { return true }
        if values?.ubiquitousItemDownloadingStatus == .notDownloaded {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return true
        }
        return false
    }

    func copyCurrentPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(currentURL.path, forType: .string)
    }

    private func updateHistoryFlags() {
        canGoBack = !backStack.isEmpty
        canGoForward = !forwardStack.isEmpty
    }

    private func displayPath(for url: URL) -> String {
        Self.displayPathStatic(for: url)
    }

    private static func displayPathStatic(for url: URL) -> String {
        url.path
    }
}
