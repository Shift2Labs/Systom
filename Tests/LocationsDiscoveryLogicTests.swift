import Foundation

extension SystomLogicTests {
    static func testLocationsProviderTitles() {
        let google = LocationsDiscoveryLogic.providerInfo(forCloudStorageName: "GoogleDrive-kelly@example.com")
        expect(google.title == "Google Drive", "GoogleDrive-* → Google Drive")
        expect(google.systemImage == "externaldrive.badge.icloud", "Google Drive icon")

        let one = LocationsDiscoveryLogic.providerInfo(forCloudStorageName: "OneDrive-Personal")
        expect(one.title == "OneDrive", "OneDrive-* → OneDrive")

        let drop = LocationsDiscoveryLogic.providerInfo(forCloudStorageName: "Dropbox")
        expect(drop.title == "Dropbox", "Dropbox → Dropbox")

        let other = LocationsDiscoveryLogic.providerInfo(forCloudStorageName: "Box-Work")
        expect(other.title == "Box-Work", "unknown provider keeps folder name")
    }

    static func testLocationsAccountSuffix() {
        expect(
            LocationsDiscoveryLogic.accountSuffix(fromCloudStorageName: "GoogleDrive-kelly@x.com")
                == "kelly@x.com",
            "suffix after first hyphen"
        )
        expect(
            LocationsDiscoveryLogic.accountSuffix(fromCloudStorageName: "OneDrive-Personal")
                == "Personal",
            "OneDrive Personal suffix"
        )
        expect(
            LocationsDiscoveryLogic.accountSuffix(fromCloudStorageName: "Dropbox") == nil,
            "no hyphen → nil suffix"
        )
        expect(
            LocationsDiscoveryLogic.accountSuffix(fromCloudStorageName: "GoogleDrive-") == nil,
            "empty suffix → nil"
        )
    }

    static func testLocationsDisambiguatedTitles() {
        let single = [
            LocationsDiscoveryLogic.CloudCandidate(
                url: URL(fileURLWithPath: "/tmp/a"),
                folderName: "GoogleDrive-a@x.com",
                baseTitle: "Google Drive",
                systemImage: "externaldrive.badge.icloud"
            ),
        ]
        expect(
            LocationsDiscoveryLogic.disambiguatedTitles(for: single) == ["Google Drive"],
            "single account keeps base title"
        )

        let multi = [
            LocationsDiscoveryLogic.CloudCandidate(
                url: URL(fileURLWithPath: "/tmp/a"),
                folderName: "GoogleDrive-kelly@x.com",
                baseTitle: "Google Drive",
                systemImage: "externaldrive.badge.icloud"
            ),
            LocationsDiscoveryLogic.CloudCandidate(
                url: URL(fileURLWithPath: "/tmp/b"),
                folderName: "GoogleDrive-work@y.com",
                baseTitle: "Google Drive",
                systemImage: "externaldrive.badge.icloud"
            ),
            LocationsDiscoveryLogic.CloudCandidate(
                url: URL(fileURLWithPath: "/tmp/c"),
                folderName: "Dropbox",
                baseTitle: "Dropbox",
                systemImage: "externaldrive.badge.icloud"
            ),
        ]
        let titles = LocationsDiscoveryLogic.disambiguatedTitles(for: multi)
        expect(
            titles == [
                "Google Drive (kelly@x.com)",
                "Google Drive (work@y.com)",
                "Dropbox",
            ],
            "duplicate providers get account suffixes; unique stays plain"
        )
    }

    static func testLocationsHiddenPathFiltering() {
        let dir = makeTempDirectory(prefix: "systom-loc-hide")
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("DriveA", isDirectory: true)
        let b = dir.appendingPathComponent("DriveB", isDirectory: true)
        try! FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)

        let hidden: Set<String> = [LocationsDiscoveryLogic.standardizedPath(for: a)]
        expect(LocationsDiscoveryLogic.isHidden(a, hidden: hidden), "standardized path is hidden")
        expect(!LocationsDiscoveryLogic.isHidden(b, hidden: hidden), "other path remains visible")

        let visible = LocationsDiscoveryLogic.filterVisible([a, b], hidden: hidden) { $0 }
        expect(visible == [b], "filterVisible drops hidden URLs")

        expect(
            !LocationsDiscoveryLogic.isHidden(a, hidden: []),
            "empty hidden set never hides"
        )
    }

    static func testLocationsResolvedPathDedup() {
        let dir = makeTempDirectory(prefix: "systom-loc-link")
        defer { try? FileManager.default.removeItem(at: dir) }
        let real = dir.appendingPathComponent("CloudReal", isDirectory: true)
        try! FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("CloudLink")
        try! FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real.path)

        let realKey = LocationsDiscoveryLogic.resolvedPath(for: real)
        let linkKey = LocationsDiscoveryLogic.resolvedPath(for: link)
        expect(realKey == linkKey, "symlink resolves to same dedupe key as target")

        var seen: Set<String> = [realKey]
        expect(
            !LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                link,
                seenResolvedPaths: seen,
                providerAlreadyPresent: false
            ),
            "legacy symlink into already-seen CloudStorage path is skipped"
        )

        expect(
            !LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                real,
                seenResolvedPaths: seen,
                providerAlreadyPresent: true
            ),
            "legacy hint skipped when provider already present"
        )
    }

    static func testLocationsLegacyHintNonEmptyDirectory() {
        let dir = makeTempDirectory(prefix: "systom-loc-legacy")
        defer { try? FileManager.default.removeItem(at: dir) }
        let empty = dir.appendingPathComponent("empty", isDirectory: true)
        let filled = dir.appendingPathComponent("filled", isDirectory: true)
        try! FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: filled, withIntermediateDirectories: true)
        try! "x".write(
            to: filled.appendingPathComponent("note.txt"),
            atomically: true,
            encoding: .utf8
        )

        expect(
            !LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                empty,
                seenResolvedPaths: [],
                providerAlreadyPresent: false
            ),
            "empty legacy directory excluded"
        )
        expect(
            LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                filled,
                seenResolvedPaths: [],
                providerAlreadyPresent: false
            ),
            "non-empty readable legacy directory included"
        )
        expect(
            !LocationsDiscoveryLogic.shouldIncludeLegacyCloudHint(
                dir.appendingPathComponent("missing"),
                seenResolvedPaths: [],
                providerAlreadyPresent: false
            ),
            "missing path excluded"
        )
    }

    static func testLocationsCloudStorageNameMatchesProvider() {
        expect(
            LocationsDiscoveryLogic.cloudStorageNameMatchesProvider(
                "GoogleDrive-a@b.com",
                title: "Google Drive"
            ),
            "GoogleDrive matches Google Drive title"
        )
        expect(
            !LocationsDiscoveryLogic.cloudStorageNameMatchesProvider(
                "OneDrive-Personal",
                title: "Google Drive"
            ),
            "OneDrive does not match Google Drive"
        )
    }
}
