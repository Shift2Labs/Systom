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
    @Published private(set) var hiddenLocationPaths: Set<String> = []

    private var workspaceObservers: [NSObjectProtocol] = []
    private let defaults = UserDefaults.standard
    private let hiddenKey = "systom.locations.hidden.v1"

    init() {
        hiddenLocationPaths = Self.loadHidden(from: defaults, key: hiddenKey)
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

    func hide(_ url: URL) {
        let path = LocationsDiscoveryLogic.standardizedPath(for: url)
        guard !path.isEmpty else { return }
        hiddenLocationPaths.insert(path)
        saveHidden()
        refresh()
    }

    func unhide(_ path: String) {
        hiddenLocationPaths.remove(path)
        // Also drop resolved/standardized variants that match this entry.
        let url = URL(fileURLWithPath: path)
        hiddenLocationPaths.remove(LocationsDiscoveryLogic.standardizedPath(for: url))
        hiddenLocationPaths.remove(LocationsDiscoveryLogic.resolvedPath(for: url))
        saveHidden()
        refresh()
    }

    func unhideAll() {
        hiddenLocationPaths.removeAll()
        saveHidden()
        refresh()
    }

    func refresh() {
        var items: [LocationItem] = []
        var seen = Set<String>()
        var cloudProviderTitles = Set<String>()

        func append(_ item: LocationItem) {
            let key = LocationsDiscoveryLogic.resolvedPath(for: item.url)
            guard !seen.contains(key) else { return }
            guard !LocationsDiscoveryLogic.isHidden(item.url, hidden: hiddenLocationPaths) else { return }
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

        // Active File Provider / CloudStorage children (GoogleDrive-*, OneDrive-*, etc.)
        let cloudStorage = home.appendingPathComponent("Library/CloudStorage")
        var cloudCandidates: [LocationsDiscoveryLogic.CloudCandidate] = []
        if let children = try? FileManager.default.contentsOfDirectory(
            at: cloudStorage,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children {
                guard LocationsDiscoveryLogic.isActiveCloudStorageEntry(child, cloudStorageRoot: cloudStorage)
                else { continue }
                let name = child.lastPathComponent
                let info = LocationsDiscoveryLogic.providerInfo(forCloudStorageName: name)
                cloudCandidates.append(
                    LocationsDiscoveryLogic.CloudCandidate(
                        url: child,
                        folderName: name,
                        baseTitle: info.title,
                        systemImage: info.systemImage
                    )
                )
            }
        }

        let titles = LocationsDiscoveryLogic.disambiguatedTitles(for: cloudCandidates)
        for (index, candidate) in cloudCandidates.enumerated() {
            cloudProviderTitles.insert(candidate.baseTitle)
            append(
                LocationItem(
                    title: titles[index],
                    url: candidate.url,
                    systemImage: candidate.systemImage,
                    isEjectable: false
                )
            )
        }

        // Legacy cloud paths — only when no active CloudStorage mount for that provider exists.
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

        for (title, icon, urls) in cloudHints {
            let providerPresent = cloudProviderTitles.contains(title)
            if let url = urls.first(where: {
                LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                    $0,
                    seenResolvedPaths: seen,
                    providerAlreadyPresent: providerPresent
                )
            }) {
                append(LocationItem(title: title, url: url, systemImage: icon, isEjectable: false))
            }
        }

        // Visible mounted volumes (skip hidden/system APFS volumes like Recovery).
        let volumeKeys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey,
        ]
        let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: volumeKeys,
            options: [.skipHiddenVolumes]
        ) ?? []

        let cloudStorageResolved = LocationsDiscoveryLogic.resolvedPath(for: cloudStorage)
        let volumes = mounted
            .filter { vol in
                let path = vol.standardizedFileURL.path
                if path == "/" { return false }
                let values = try? vol.resourceValues(forKeys: [.volumeIsBrowsableKey])
                if values?.volumeIsBrowsable == false { return false }
                // CloudStorage File Provider mounts are already listed above.
                let resolved = LocationsDiscoveryLogic.resolvedPath(for: vol)
                if resolved == cloudStorageResolved
                    || resolved.hasPrefix(cloudStorageResolved + "/")
                    || seen.contains(resolved) {
                    return false
                }
                return true
            }
            .sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }

        for vol in volumes {
            let values = try? vol.resourceValues(forKeys: [
                .volumeIsEjectableKey,
                .volumeIsRemovableKey,
                .volumeNameKey,
            ])
            let title = values?.volumeName ?? vol.lastPathComponent
            let ejectable = (values?.volumeIsEjectable == true) || (values?.volumeIsRemovable == true)
            append(
                LocationItem(
                    title: title,
                    url: vol,
                    systemImage: ejectable ? "externaldrive" : "internaldrive",
                    isEjectable: ejectable
                )
            )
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

    private func saveHidden() {
        let sorted = Array(hiddenLocationPaths).sorted()
        defaults.set(sorted, forKey: hiddenKey)
    }

    private static func loadHidden(from defaults: UserDefaults, key: String) -> Set<String> {
        if let strings = defaults.array(forKey: key) as? [String] {
            return Set(strings)
        }
        return []
    }
}
