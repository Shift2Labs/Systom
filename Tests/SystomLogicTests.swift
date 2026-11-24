import Foundation

/// Lightweight assertion runner (no XCTest dependency) for CI/`scripts/test.sh`.
@main
enum SystomLogicTests {
    static var failures = 0

    static func main() {
        testUniqueName()
        testFileSortDirectoriesFirst()
        testFileSortByName()
        testPreviewRuleMatching()
        testAccessErrorPermission()
        testFileNodeKindAndAccessibility()
        testVersionCompare()
        testFormatterSyntaxBinding()
        testVolumeNameValidation()
        testVolumePathRemap()
        if failures == 0 {
            print("All tests passed.")
        } else {
            fputs("\(failures) test(s) failed.\n", stderr)
            exit(1)
        }
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            fputs("FAIL: \(message)\n", stderr)
        }
    }

    static func testUniqueName() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("systom-test-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file.txt", "free name unchanged")
        try! "a".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file 2.txt", "collision → file 2.txt")
        try! "b".write(to: dir.appendingPathComponent("file 2.txt"), atomically: true, encoding: .utf8)
        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file 3.txt", "second collision → file 3.txt")
    }

    static func testFileSortDirectoriesFirst() {
        let dir = FileNode(
            url: URL(fileURLWithPath: "/tmp/d"),
            name: "d",
            isDirectory: true,
            size: nil,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: "Folder",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
        let file = FileNode(
            url: URL(fileURLWithPath: "/tmp/a.txt"),
            name: "a.txt",
            isDirectory: false,
            size: 1,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: "Text",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
        let sorted = FileSort.sorted([file, dir], by: FileSort.Column.name, ascending: true)
        expect(sorted.first?.isDirectory == true, "directories sort before files")
    }

    static func testFileSortByName() {
        let a = FileNode(
            url: URL(fileURLWithPath: "/tmp/b"),
            name: "b",
            isDirectory: false,
            size: 1,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: "Document",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
        let b = FileNode(
            url: URL(fileURLWithPath: "/tmp/a"),
            name: "a",
            isDirectory: false,
            size: 1,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: "Document",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
        let asc = FileSort.sorted([a, b], by: .name, ascending: true)
        expect(asc.map(\.name) == ["a", "b"], "name ascending")
        let desc = FileSort.sorted([a, b], by: .name, ascending: false)
        expect(desc.map(\.name) == ["b", "a"], "name descending")
    }

    static func testPreviewRuleMatching() {
        let rule = PreviewFileRule(
            pattern: #"(?i)\.toml$"#,
            treatment: .text,
            formatterID: nil,
            enabled: true
        )
        expect(rule.matches(URL(fileURLWithPath: "/tmp/Cargo.toml")), "toml matches")
        expect(!rule.matches(URL(fileURLWithPath: "/tmp/Cargo.json")), "json does not match toml rule")

        let disabled = PreviewFileRule(
            pattern: #"(?i)\.toml$"#,
            treatment: .text,
            formatterID: nil,
            enabled: false
        )
        expect(!disabled.matches(URL(fileURLWithPath: "/tmp/Cargo.toml")), "disabled rule never matches")
    }

    static func testAccessErrorPermission() {
        let err = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileReadNoPermissionError,
            userInfo: [NSLocalizedDescriptionKey: "nop"]
        )
        expect(AccessError.kind(for: err) == .permission, "cocoa no-permission → permission")
        let message = AccessError.message(for: err)
        expect(message.contains("Full Disk Access"), "permission message mentions FDA")
    }

    static func testFileNodeKindAndAccessibility() {
        let kind = FileNode.kindString(
            url: URL(fileURLWithPath: "/tmp/a.pdf"),
            isDirectory: false,
            isSymbolicLink: true,
            localizedTypeDescription: "PDF Document"
        )
        expect(kind == "PDF Document (symlink)", "kind includes symlink suffix")

        let node = FileNode(
            url: URL(fileURLWithPath: "/tmp/Notes.txt"),
            name: "Notes.txt",
            isDirectory: false,
            size: 2048,
            modified: Date(timeIntervalSince1970: 0),
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: "Plain Text",
            isUbiquitous: true,
            cloudDownloadState: .notDownloaded
        )
        let label = node.accessibilityLabel
        expect(label.contains("Notes.txt"), "a11y includes name")
        expect(label.contains("Plain Text"), "a11y includes kind")
        expect(label.contains("not downloaded"), "a11y includes cloud status")
    }

    static func testVersionCompare() {
        expect(UpdateChecker.compareVersions("1.2.0", "1.2.0") == .orderedSame, "equal versions")
        expect(UpdateChecker.compareVersions("1.10.0", "1.2.0") == .orderedDescending, "1.10 > 1.2")
        expect(UpdateChecker.compareVersions("1.2.0", "1.2.1") == .orderedAscending, "1.2.0 < 1.2.1")
    }

    static func testFormatterSyntaxBinding() {
        expect(ContentFormatter.builtins[0].syntax == .json, "JSON builtin has json syntax")
        expect(ContentFormatter.builtins[1].syntax == .yaml, "YAML builtin has yaml syntax")
        expect(ContentFormatter.builtins[2].syntax == .xml, "XML builtin has xml syntax")
        expect(
            ContentFormatter.builtins[0].matches(URL(fileURLWithPath: "/tmp/lambda.json")),
            "JSON matcher hits .json"
        )
        expect(
            ContentFormatter.builtins[1].matches(URL(fileURLWithPath: "/tmp/config.yaml")),
            "YAML matcher hits .yaml"
        )
        expect(
            ContentFormatter.builtins[1].matches(URL(fileURLWithPath: "/tmp/config.yml")),
            "YAML matcher hits .yml"
        )

        let classified = PreviewClassification.classify(
            url: URL(fileURLWithPath: "/tmp/config.yaml"),
            rules: [],
            formatters: ContentFormatter.builtins
        )
        expect(classified.activeFormatter?.syntax == .yaml, "YAML file classifies with yaml syntax")
    }

    static func testVolumeNameValidation() {
        expect((try? VolumeName.validated("  USB Stick  ")) == "USB Stick", "trims whitespace")
        expect((try? VolumeName.validated("Backup-2026")) == "Backup-2026", "plain name accepted")

        func error(for name: String) -> VolumeRenameError? {
            do { _ = try VolumeName.validated(name); return nil } catch {
                return error as? VolumeRenameError
            }
        }
        expect(error(for: "") == .emptyName, "empty name rejected")
        expect(error(for: "   \n") == .emptyName, "whitespace-only name rejected")
        expect(error(for: "a:b") == .invalidName, "colon rejected")
        expect(error(for: "a/b") == .invalidName, "slash rejected")
    }

    static func testVolumePathRemap() {
        let old = "/Volumes/UNTITLED"
        let new = "/Volumes/Photos"
        expect(VolumeName.remap(path: old, fromRoot: old, toRoot: new) == new, "root maps to new root")
        expect(
            VolumeName.remap(path: old + "/DCIM/100", fromRoot: old, toRoot: new) == new + "/DCIM/100",
            "nested path keeps suffix"
        )
        expect(
            VolumeName.remap(path: "/Volumes/UNTITLED 1/x", fromRoot: old, toRoot: new) == nil,
            "sibling volume with shared prefix not remapped"
        )
        expect(VolumeName.remap(path: "/Users/me", fromRoot: old, toRoot: new) == nil, "unrelated path ignored")
    }
}
