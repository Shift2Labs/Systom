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
        testFileContextPolicyProtectedFolders()
        testFileContextPolicyNavigationAfterDelete()
        testFileContextPolicyNavigationAfterRename()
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

    static func testFileContextPolicyProtectedFolders() {
        let root = URL(fileURLWithPath: "/")
        let home = URL(fileURLWithPath: "/Users/demo")
        let nested = URL(fileURLWithPath: "/Users/demo/.config")
        let protected: Set<URL> = [root, home]

        expect(FileContextPolicy.isProtectedFolder(root, protected: protected), "/ is protected")
        expect(FileContextPolicy.isProtectedFolder(home, protected: protected), "tree root is protected")
        expect(!FileContextPolicy.isProtectedFolder(nested, protected: protected), "child folder is mutable")
        expect(!FileContextPolicy.canRename([root], protected: protected), "cannot rename /")
        expect(!FileContextPolicy.canMutate([home], protected: protected), "cannot delete tree root")
        expect(FileContextPolicy.canRename([nested], protected: protected), "can rename child")
        expect(FileContextPolicy.canMutate([nested], protected: protected), "can delete child")
        expect(!FileContextPolicy.canRename([nested, home], protected: protected), "rename needs single target")
    }

    static func testFileContextPolicyNavigationAfterDelete() {
        let current = URL(fileURLWithPath: "/Users/demo/Projects/app")
        let deleted = URL(fileURLWithPath: "/Users/demo/Projects")
        let sibling = URL(fileURLWithPath: "/Users/demo/Documents")

        let safe = FileContextPolicy.safeNavigationURL(current: current, deleting: [deleted])
        expect(safe?.path == "/Users/demo", "deleting ancestor navigates to its parent")

        let untouched = FileContextPolicy.safeNavigationURL(current: current, deleting: [sibling])
        expect(untouched == nil, "deleting unrelated folder leaves navigation alone")

        let selfDelete = FileContextPolicy.safeNavigationURL(
            current: deleted,
            deleting: [deleted]
        )
        expect(selfDelete?.path == "/Users/demo", "deleting current folder navigates to parent")
    }

    static func testFileContextPolicyNavigationAfterRename() {
        let current = URL(fileURLWithPath: "/Users/demo/Projects/app/src")
        let old = URL(fileURLWithPath: "/Users/demo/Projects")
        let new = URL(fileURLWithPath: "/Users/demo/Work")

        let rewritten = FileContextPolicy.rewrittenNavigationURL(current: current, from: old, to: new)
        expect(
            rewritten?.path == "/Users/demo/Work/app/src",
            "renaming ancestor rewrites the current path"
        )

        let same = FileContextPolicy.rewrittenNavigationURL(current: old, from: old, to: new)
        expect(same?.path == "/Users/demo/Work", "renaming current folder updates current URL")

        let unrelated = FileContextPolicy.rewrittenNavigationURL(
            current: URL(fileURLWithPath: "/tmp"),
            from: old,
            to: new
        )
        expect(unrelated == nil, "unrelated rename leaves navigation alone")
    }
}
