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
            symbolicLinkDestination: nil
        )
        let file = FileNode(
            url: URL(fileURLWithPath: "/tmp/a.txt"),
            name: "a.txt",
            isDirectory: false,
            size: 1,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil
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
            symbolicLinkDestination: nil
        )
        let b = FileNode(
            url: URL(fileURLWithPath: "/tmp/a"),
            name: "a",
            isDirectory: false,
            size: 1,
            modified: nil,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil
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
}
