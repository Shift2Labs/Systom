import AppKit
import Foundation
import SwiftUI

struct LocationItem: Identifiable, Equatable {
    var id: URL { url }
    let title: String
    let url: URL
    let systemImage: String
    let isEjectable: Bool
}

/// Discovers cloud mounts and volumes for the sidebar Locations section.
@MainActor
final class LocationsStore: ObservableObject {
    static let shared = LocationsStore()

    @Published private(set) var locations: [LocationItem] = []

    private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
            workspaceObservers.append(token)
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            center.removeObserver(token)
        }
    }

    func refresh() {
        var items: [LocationItem] = []
        var seen = Set<String>()

        func append(_ item: LocationItem) {
            let key = item.url.standardizedFileURL.path
            guard !seen.contains(key) else { return }
            guard FileManager.default.fileExists(atPath: item.url.path) else { return }
            seen.insert(key)
            items.append(item)
        }

        let home = FileManager.default.homeDirectoryForCurrentUser

        // iCloud Drive
        let iCloudCandidates = [
            home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"),
            home.appendingPathComponent("iCloud Drive (Archive)"),
        ]
        for url in iCloudCandidates where FileManager.default.fileExists(atPath: url.path) {
            append(LocationItem(title: "iCloud Drive", url: url, systemImage: "icloud", isEjectable: false))
            break
        }

        // Common third-party sync clients (best-effort; paths vary by version).
        let cloudHints: [(String, String, [URL])] = [
            ("Google Drive", "externaldrive.badge.icloud", [
                home.appendingPathComponent("Library/CloudStorage")
                    .appendingPathComponent("GoogleDrive"),
                home.appendingPathComponent("Google Drive"),
                URL(fileURLWithPath: "/Volumes/GoogleDrive"),
            ]),
            ("OneDrive", "externaldrive.badge.icloud", [
                home.appendingPathComponent("Library/CloudStorage")
                    .appendingPathComponent("OneDrive"),
                home.appendingPathComponent("OneDrive"),
                URL(fileURLWithPath: "/Volumes/OneDrive"),
            ]),
            ("Dropbox", "externaldrive.badge.icloud", [
                home.appendingPathComponent("Library/CloudStorage")
                    .appendingPathComponent("Dropbox"),
                home.appendingPathComponent("Dropbox"),
            ]),
        ]

        // File Provider / CloudStorage children (GoogleDrive-*, OneDrive-*, etc.)
        let cloudStorage = home.appendingPathComponent("Library/CloudStorage")
        if let children = try? FileManager.default.contentsOfDirectory(
            at: cloudStorage,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDir),
                      isDir.boolValue else { continue }
                let name = child.lastPathComponent
                let title: String
                let icon: String
                if name.localizedCaseInsensitiveContains("GoogleDrive") {
                    title = "Google Drive"
                    icon = "externaldrive.badge.icloud"
                } else if name.localizedCaseInsensitiveContains("OneDrive") {
                    title = "OneDrive"
                    icon = "externaldrive.badge.icloud"
                } else if name.localizedCaseInsensitiveContains("Dropbox") {
                    title = "Dropbox"
                    icon = "externaldrive.badge.icloud"
                } else {
                    title = name
                    icon = "externaldrive.badge.icloud"
                }
                append(LocationItem(title: title, url: child, systemImage: icon, isEjectable: false))
            }
        }

        for (title, icon, urls) in cloudHints {
            if let url = urls.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                append(LocationItem(title: title, url: url, systemImage: icon, isEjectable: false))
            }
        }

        // Mounted volumes under /Volumes
        let volumesRoot = URL(fileURLWithPath: "/Volumes")
        if let vols = try? FileManager.default.contentsOfDirectory(
            at: volumesRoot,
            includingPropertiesForKeys: [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeNameKey],
            options: [.skipsHiddenFiles]
        ) {
            for vol in vols.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                let values = try? vol.resourceValues(forKeys: [
                    .volumeIsEjectableKey,
                    .volumeIsRemovableKey,
                    .volumeNameKey,
                ])
                let title = values?.volumeName ?? vol.lastPathComponent
                let ejectable = (values?.volumeIsEjectable == true) || (values?.volumeIsRemovable == true)
                // Skip the boot volume symlink (usually Macintosh HD → /)
                if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: vol.path),
                   dest == "/" || URL(fileURLWithPath: dest).standardizedFileURL.path == "/" {
                    continue
                }
                append(
                    LocationItem(
                        title: title,
                        url: vol,
                        systemImage: ejectable ? "externaldrive" : "internaldrive",
                        isEjectable: ejectable
                    )
                )
            }
        }

        locations = items
    }

    @discardableResult
    func eject(_ url: URL) -> Bool {
        let ok = NSWorkspace.shared.unmountAndEjectDevice(atPath: url.path)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refresh()
        }
        return ok
    }
}
