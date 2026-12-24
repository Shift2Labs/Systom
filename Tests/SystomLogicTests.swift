import AppKit
import Foundation

/// Lightweight assertion runner (no XCTest dependency) for CI/`scripts/test.sh`.
@main
enum SystomLogicTests {
    static var failures = 0

    /// Mutable result bag for async tests (CLI process, single waiter).
    final class AsyncResult: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: String] = [:]

        func set(_ key: String, _ value: String) {
            lock.lock()
            values[key] = value
            lock.unlock()
        }

        func get(_ key: String) -> String? {
            lock.lock()
            defer { lock.unlock() }
            return values[key]
        }
    }

    static func main() {
        testUniqueName()
        testUntitledNameHelpers()
        testCreateFolderAndFile()
        testRenameCopyDuplicateMove()
        testFileSortDirectoriesFirst()
        testFileSortByName()
        testFileSortBySizeAndModified()
        testPreviewRuleMatching()
        testPreviewRuleValidationAndLegacyDecode()
        testAccessErrorKinds()
        testFileNodeKindAndAccessibility()
        testVersionCompare()
        testFormatterSyntaxBinding()
        testPreviewClassification()
        testPreviewFormatting()
        testArchiveDetection()
        testArchiveRoundTrip()
        testMarkdownHTML()
        testSyntaxPaletteAndHighlighting()
        testContentFormatterCommandSubstitution()
        testUndoStackRecordAndClear()
        testNavigationHistory()
        testFileContextPolicyProtectedFolders()
        testFileContextPolicyNavigationAfterDelete()
        testFileContextPolicyNavigationAfterRename()
        testShellEscape()
        testSelectionStagingLogic()
        testClaudeCodeCommandBuilding()
        testTerminalLaunchBuilder()
        testVSCodeWorkspaceJSON()
        testOpenWithHistoryLogic()
        testOpenWithHistoryStore()
        testOpenWithHistoryMissingPaths()
        testLaunchTargetMenuItems()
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

    /// Run MainActor work without deadlocking the CLI main thread on `semaphore.wait()`.
    static func onMainActor(_ work: @escaping @MainActor () -> Void) {
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            work()
            done.signal()
        }
        let deadline = Date().addingTimeInterval(10)
        while done.wait(timeout: .now() + 0.05) == .timedOut {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            if Date() > deadline {
                failures += 1
                fputs("FAIL: timed out waiting for MainActor work\n", stderr)
                return
            }
        }
    }

    static func makeTempDirectory(prefix: String = "systom-test") -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func makeNode(
        path: String,
        name: String,
        isDirectory: Bool,
        size: Int64? = 1,
        modified: Date? = nil
    ) -> FileNode {
        FileNode(
            url: URL(fileURLWithPath: path),
            name: name,
            isDirectory: isDirectory,
            size: size,
            modified: modified,
            isHidden: false,
            isSymbolicLink: false,
            symbolicLinkDestination: nil,
            kind: isDirectory ? "Folder" : "Document",
            isUbiquitous: false,
            cloudDownloadState: .local
        )
    }

    // MARK: - FileOps

    static func testUniqueName() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file.txt", "free name unchanged")
        try! "a".write(to: dir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file 2.txt", "collision → file 2.txt")
        try! "b".write(to: dir.appendingPathComponent("file 2.txt"), atomically: true, encoding: .utf8)
        expect(FileOps.uniqueName(base: "file.txt", in: dir) == "file 3.txt", "second collision → file 3.txt")

        expect(
            FileOps.uniqueName(base: "README", in: dir) == "README",
            "extensionless free name unchanged"
        )
        try! "x".write(to: dir.appendingPathComponent("README"), atomically: true, encoding: .utf8)
        expect(
            FileOps.uniqueName(base: "README", in: dir) == "README 2",
            "extensionless collision → README 2"
        )
    }

    static func testUntitledNameHelpers() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        expect(
            FileOps.uniqueUntitledFolderName(in: dir) == "Untitled Folder",
            "default untitled folder"
        )
        expect(
            FileOps.uniqueUntitledFileName(in: dir) == "Untitled.txt",
            "default untitled file"
        )
        try! FileManager.default.createDirectory(
            at: dir.appendingPathComponent("Untitled Folder"),
            withIntermediateDirectories: false
        )
        expect(
            FileOps.uniqueUntitledFolderName(in: dir) == "Untitled Folder 2",
            "untitled folder uniquifies"
        )
    }

    static func testCreateFolderAndFile() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            let folder = try FileOps.createFolder(named: "  Nested  ", in: dir)
            expect(folder.lastPathComponent == "Nested", "createFolder trims name")
            expect(
                FileManager.default.fileExists(atPath: folder.path),
                "createFolder creates directory"
            )

            let file = try FileOps.createFile(named: "notes.txt", in: dir)
            expect(file.lastPathComponent == "notes.txt", "createFile name")
            expect(FileManager.default.fileExists(atPath: file.path), "createFile creates file")

            var threwEmpty = false
            do { _ = try FileOps.createFolder(named: "   ", in: dir) } catch { threwEmpty = true }
            expect(threwEmpty, "empty folder name throws")

            var threwExists = false
            do { _ = try FileOps.createFile(named: "notes.txt", in: dir) } catch {
                if case FileOpsError.alreadyExists = error { threwExists = true }
            }
            expect(threwExists, "duplicate file throws alreadyExists")
        } catch {
            failures += 1
            fputs("FAIL: createFolder/File unexpected error \(error)\n", stderr)
        }
    }

    static func testRenameCopyDuplicateMove() {
        let dir = makeTempDirectory()
        let dest = makeTempDirectory(prefix: "systom-dest")
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: dest)
        }

        do {
            let source = try FileOps.createFile(named: "alpha.txt", in: dir)
            try "hello".write(to: source, atomically: true, encoding: .utf8)

            let renamed = try FileOps.renameItem(at: source, to: "beta.txt")
            expect(renamed.lastPathComponent == "beta.txt", "rename changes last path component")
            expect(!FileManager.default.fileExists(atPath: source.path), "rename removes old path")

            let copied = try FileOps.copyItems([renamed], to: dest)
            expect(copied.count == 1, "copyItems returns one URL")
            expect(
                FileManager.default.fileExists(atPath: renamed.path)
                    && FileManager.default.fileExists(atPath: copied[0].path),
                "copy keeps source and creates destination"
            )

            let duplicates = try FileOps.duplicateItems([renamed])
            expect(duplicates.count == 1, "duplicateItems returns one URL")
            expect(
                duplicates[0].lastPathComponent.contains("copy"),
                "duplicate uses Finder-style copy name"
            )

            let moved = try FileOps.moveItems([duplicates[0]], to: dest)
            expect(moved.count == 1, "moveItems returns one pair")
            expect(
                !FileManager.default.fileExists(atPath: duplicates[0].path),
                "move removes source"
            )
            expect(
                FileManager.default.fileExists(atPath: moved[0].to.path),
                "move creates destination"
            )

            // Same-directory move is a no-op skip.
            let sameDir = try FileOps.moveItems([renamed], to: dir)
            expect(sameDir.isEmpty, "move into own parent is skipped")

            // Self-move into descendant is skipped.
            let nested = try FileOps.createFolder(named: "box", in: dir)
            let intoSelf = try FileOps.moveItems([nested], to: nested)
            expect(intoSelf.isEmpty, "move folder into itself is skipped")
        } catch {
            failures += 1
            fputs("FAIL: rename/copy/duplicate/move unexpected error \(error)\n", stderr)
        }
    }

    // MARK: - FileSort

    static func testFileSortDirectoriesFirst() {
        let dir = makeNode(path: "/tmp/d", name: "d", isDirectory: true, size: nil)
        let file = makeNode(path: "/tmp/a.txt", name: "a.txt", isDirectory: false)
        let sorted = FileSort.sorted([file, dir], by: FileSort.Column.name, ascending: true)
        expect(sorted.first?.isDirectory == true, "directories sort before files")
    }

    static func testFileSortByName() {
        let first = makeNode(path: "/tmp/b", name: "b", isDirectory: false)
        let second = makeNode(path: "/tmp/a", name: "a", isDirectory: false)
        let asc = FileSort.sorted([first, second], by: .name, ascending: true)
        expect(asc.map(\.name) == ["a", "b"], "name ascending")
        let desc = FileSort.sorted([first, second], by: .name, ascending: false)
        expect(desc.map(\.name) == ["b", "a"], "name descending")
    }

    static func testFileSortBySizeAndModified() {
        let small = makeNode(path: "/tmp/s", name: "s", isDirectory: false, size: 10)
        let large = makeNode(path: "/tmp/l", name: "l", isDirectory: false, size: 100)
        let bySize = FileSort.sorted([large, small], by: .size, ascending: true)
        expect(bySize.map(\.name) == ["s", "l"], "size ascending")

        let older = makeNode(
            path: "/tmp/old",
            name: "old",
            isDirectory: false,
            modified: Date(timeIntervalSince1970: 1)
        )
        let newer = makeNode(
            path: "/tmp/new",
            name: "new",
            isDirectory: false,
            modified: Date(timeIntervalSince1970: 100)
        )
        let byDate = FileSort.sorted([newer, older], by: .modified, ascending: true)
        expect(byDate.map(\.name) == ["old", "new"], "modified ascending")
    }

    // MARK: - Preview rules / classification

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

    static func testPreviewRuleValidationAndLegacyDecode() {
        expect(PreviewFileRule(pattern: #"\.md$"#).isValidPattern, "valid regex")
        expect(!PreviewFileRule(pattern: #"(unclosed"#).isValidPattern, "invalid regex")
        expect(!PreviewFileRule(pattern: "   ").isValidPattern, "blank pattern invalid")

        let legacyJSON = """
        {"pattern":"(?i)\\\\.json$","enrollment":"json","enabled":true}
        """
        do {
            let data = Data(legacyJSON.utf8)
            let rule = try JSONDecoder().decode(PreviewFileRule.self, from: data)
            expect(rule.treatment == .formatter, "legacy json enrollment → formatter")
            expect(rule.formatterID == ContentFormatter.jsonID, "legacy json uses builtin id")
        } catch {
            failures += 1
            fputs("FAIL: legacy preview rule decode \(error)\n", stderr)
        }
    }

    static func testAccessErrorKinds() {
        let permission = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileReadNoPermissionError,
            userInfo: [NSLocalizedDescriptionKey: "nop"]
        )
        expect(AccessError.kind(for: permission) == .permission, "cocoa no-permission → permission")
        let message = AccessError.message(for: permission)
        expect(message.contains("Full Disk Access"), "permission message mentions FDA")

        let missing = NSError(
            domain: NSCocoaErrorDomain,
            code: NSFileNoSuchFileError,
            userInfo: [NSLocalizedDescriptionKey: "gone"]
        )
        expect(AccessError.kind(for: missing) == .notFound, "missing file → notFound")
        expect(
            AccessError.message(for: missing).contains("no longer exists"),
            "notFound message"
        )

        let posix = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES), userInfo: nil)
        expect(AccessError.kind(for: posix) == .permission, "POSIX EACCES → permission")
    }

    static func testFileNodeKindAndAccessibility() {
        let kind = FileNode.kindString(
            url: URL(fileURLWithPath: "/tmp/a.pdf"),
            isDirectory: false,
            isSymbolicLink: true,
            localizedTypeDescription: "PDF Document"
        )
        expect(kind == "PDF Document (symlink)", "kind includes symlink suffix")

        let fallback = FileNode.kindString(
            url: URL(fileURLWithPath: "/tmp/notes.swift"),
            isDirectory: false,
            isSymbolicLink: false,
            localizedTypeDescription: nil
        )
        expect(fallback == "SWIFT file", "extension fallback kind")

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
        expect(CloudDownloadState.notDownloaded.needsDownload, "notDownloaded needs download")
        expect(!CloudDownloadState.local.needsDownload, "local does not need download")
    }

    static func testVersionCompare() {
        expect(UpdateChecker.compareVersions("1.2.0", "1.2.0") == .orderedSame, "equal versions")
        expect(UpdateChecker.compareVersions("1.10.0", "1.2.0") == .orderedDescending, "1.10 > 1.2")
        expect(UpdateChecker.compareVersions("1.2.0", "1.2.1") == .orderedAscending, "1.2.0 < 1.2.1")
        expect(UpdateChecker.compareVersions("2", "1.9.9") == .orderedDescending, "major beats minor")
        expect(UpdateChecker.compareVersions("1.0", "1.0.0") == .orderedSame, "trailing zeros equal")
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

    static func testPreviewClassification() {
        expect(PreviewFormatKind.detect(from: URL(fileURLWithPath: "/a.jsonc")) == .json, "jsonc detect")
        expect(PreviewFormatKind.detect(from: URL(fileURLWithPath: "/a.plist")) == .xml, "plist detect")
        expect(PreviewFormatKind.detect(from: URL(fileURLWithPath: "/a.yml")) == .yaml, "yml detect")
        expect(PreviewFormatKind.detect(from: URL(fileURLWithPath: "/a.txt")) == nil, "txt has no format kind")

        expect(PreviewPanelBuiltins.isMarkdown(URL(fileURLWithPath: "/x.md")), "md is markdown")
        expect(PreviewPanelBuiltins.isPDF(URL(fileURLWithPath: "/x.pdf")), "pdf builtin")
        expect(PreviewPanelBuiltins.isImage(URL(fileURLWithPath: "/x.png")), "png is image")
        expect(!PreviewPanelBuiltins.isImage(URL(fileURLWithPath: "/x.svg")), "svg stays text/xml")
        expect(PreviewPanelBuiltins.isPreviewableText(URL(fileURLWithPath: "/Dockerfile")), "named Dockerfile")

        let md = PreviewClassification.classify(
            url: URL(fileURLWithPath: "/tmp/README.md"),
            rules: [],
            formatters: ContentFormatter.builtins
        )
        expect(md.isMarkdown, "README.md → markdown")

        let rule = PreviewFileRule(
            pattern: #"(?i)\.png$"#,
            treatment: .text,
            enabled: true
        )
        let overridden = PreviewClassification.classify(
            url: URL(fileURLWithPath: "/tmp/shot.png"),
            rules: [rule],
            formatters: []
        )
        expect(
            {
                if case .text = overridden { return true }
                return false
            }(),
            "explicit rule overrides image builtin"
        )
    }

    static func testPreviewFormatting() {
        do {
            let json = try PreviewFormatting.format(#"{"b":1,"a":2}"#, as: .json)
            expect(json.contains("\n"), "JSON pretty print has newlines")
            expect(json.contains("\"a\""), "JSON sorted keys include a")

            let xml = try PreviewFormatting.format(#"<root><child/></root>"#, as: .xml)
            expect(xml.contains("root"), "XML format keeps root")

            let yaml = try PreviewFormatting.format("key: value  \n", as: .yaml)
            expect(yaml.hasSuffix("\n"), "YAML format ends with newline")
            expect(!yaml.contains("value  \n"), "YAML strips trailing spaces")

            var threw = false
            do { _ = try PreviewFormatting.format("{not-json", as: .json) } catch { threw = true }
            expect(threw, "invalid JSON throws")
        } catch {
            failures += 1
            fputs("FAIL: preview formatting \(error)\n", stderr)
        }
    }

    // MARK: - Archives

    static func testArchiveDetection() {
        expect(ArchiveOps.isArchive(URL(fileURLWithPath: "/tmp/a.zip")), "zip is archive")
        expect(ArchiveOps.isArchive(URL(fileURLWithPath: "/tmp/a.tar.gz")), "tar.gz is archive")
        expect(ArchiveOps.isArchive(URL(fileURLWithPath: "/tmp/a.tgz")), "tgz is archive")
        expect(!ArchiveOps.isArchive(URL(fileURLWithPath: "/tmp/a.txt")), "txt is not archive")
        expect(ArchiveOps.Format.zip.title.contains("ZIP"), "zip format title")
    }

    static func testArchiveRoundTrip() {
        let dir = makeTempDirectory(prefix: "systom-archive")
        defer { try? FileManager.default.removeItem(at: dir) }

        let source = dir.appendingPathComponent("payload.txt")
        try! "archive-me".write(to: source, atomically: true, encoding: .utf8)

        let result = AsyncResult()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            defer { done.signal() }
            do {
                let zip = try await ArchiveOps.compress([source], format: .zip, in: dir)
                let extractDir = dir.appendingPathComponent("out", isDirectory: true)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
                _ = try await ArchiveOps.extract(zip, to: extractDir)
                let extracted = extractDir.appendingPathComponent("payload.txt")
                let text = try String(contentsOf: extracted, encoding: .utf8)
                result.set("zip", zip.path)
                result.set("body", text)
            } catch {
                result.set("error", String(describing: error))
            }
        }
        let deadline = Date().addingTimeInterval(30)
        while done.wait(timeout: .now() + 0.05) == .timedOut {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
            if Date() > deadline {
                failures += 1
                fputs("FAIL: timed out waiting for archive round trip\n", stderr)
                return
            }
        }
        if let errorMessage = result.get("error") {
            failures += 1
            fputs("FAIL: archive round trip \(errorMessage)\n", stderr)
            return
        }
        let finalZip = result.get("zip")
        expect(finalZip.map { FileManager.default.fileExists(atPath: $0) } == true, "zip created")
        if let finalZip {
            expect(ArchiveOps.isArchive(URL(fileURLWithPath: finalZip)), "created zip detected as archive")
        }
        expect(result.get("body") == "archive-me", "extracted zip content matches")
    }

    // MARK: - Markdown / syntax

    static func testMarkdownHTML() {
        let html = MarkdownHTML.convert(
            """
            # Title
            Paragraph with **bold** and `code`.
            - item one
            - item two
            """
        )
        expect(html.contains("<h1>"), "heading becomes h1")
        expect(html.contains("<strong>bold</strong>"), "bold inline")
        expect(html.contains("<code>code</code>"), "inline code")
        expect(html.contains("<ul>"), "unordered list")
        expect(html.contains("<li>"), "list items")

        let escaped = MarkdownHTML.convert("Use <tag> & \"quotes\"")
        expect(escaped.contains("&lt;tag&gt;"), "HTML escaped")
        expect(escaped.contains("&amp;"), "ampersand escaped")
    }

    static func testSyntaxPaletteAndHighlighting() {
        let color = SyntaxPalette.color(from: "#ff0000")
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.usingColorSpace(.sRGB)?.getRed(&r, green: &g, blue: &b, alpha: &a)
        expect(r > 0.9 && g < 0.1 && b < 0.1, "hex #ff0000 parses as red")

        let bad = SyntaxPalette.color(from: "nope")
        expect(bad == .labelColor, "invalid hex falls back to labelColor")

        let theme = ThemeCatalog.light
        let json = PreviewSyntaxHighlighting.highlight(
            #"{"name": true, "count": 3}"#,
            as: .json,
            theme: theme
        )
        expect(json.length > 0, "JSON highlight produces attributes")

        let yaml = PreviewSyntaxHighlighting.highlight(
            "enabled: true\n# comment\n",
            as: .yaml,
            theme: theme
        )
        expect(yaml.length > 0, "YAML highlight produces attributes")

        let xml = PreviewSyntaxHighlighting.highlight(
            #"<root attr="1"/>"#,
            as: .xml,
            theme: theme
        )
        expect(xml.length > 0, "XML highlight produces attributes")

        expect(
            ThemeCatalog.resolve(mode: .light, systemScheme: .dark).id == "light",
            "forced light ignores system dark"
        )
        expect(
            ThemeCatalog.resolve(mode: .system, systemScheme: .dark).id == "dark",
            "system + dark → dark theme"
        )
    }

    static func testContentFormatterCommandSubstitution() {
        let formatter = ContentFormatter(
            name: "echo",
            kind: .command,
            command: "cat {path} && echo {file}",
            matchPatterns: []
        )
        let resolved = formatter.resolvedCommand(for: "/tmp/x.txt")
        expect(resolved.contains("/tmp/x.txt"), "path substituted")
        expect(!resolved.contains("{path}"), "{path} removed")
        expect(!resolved.contains("{file}"), "{file} removed")
        expect(FormatterKind.builtinJSON.isBuiltinEngine, "builtin engine")
        expect(!FormatterKind.command.isBuiltinEngine, "command is not builtin engine")
    }

    // MARK: - Undo / navigation (MainActor)

    static func testUndoStackRecordAndClear() {
        onMainActor {
            let stack = FileUndoStack()
            stack.clear()
            expect(!stack.canUndo && !stack.canRedo, "fresh stack empty")
            expect(stack.undoMenuTitle == "Undo", "default undo title")

            let item = TrashedItem(
                originalURL: URL(fileURLWithPath: "/tmp/a.txt"),
                trashURL: URL(fileURLWithPath: "/.Trash/a.txt")
            )
            stack.recordTrash([item])
            expect(stack.canUndo, "recordTrash enables undo")
            expect(stack.undoMenuTitle.contains("Put Back"), "trash undo title")
            expect(!stack.canRedo, "new record clears redo")

            stack.recordPreviewWrite(url: URL(fileURLWithPath: "/tmp/a.txt"), previous: "a", current: "a")
            expect(stack.canUndo, "identical preview write ignored; prior trash remains")

            stack.recordPreviewWrite(url: URL(fileURLWithPath: "/tmp/a.txt"), previous: "old", current: "new")
            expect(stack.undoMenuTitle.contains("Undo Save"), "preview write undo title")

            stack.clear()
            expect(!stack.canUndo && !stack.canRedo, "clear empties stacks")
        }
    }

    static func testNavigationHistory() {
        let root = makeTempDirectory(prefix: "systom-nav-root")
        let child = root.appendingPathComponent("child", isDirectory: true)
        try! FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        onMainActor {
            let nav = NavigationState()
            nav.navigate(to: root, recordHistory: false)
            expect(nav.currentURL.standardizedFileURL == root.standardizedFileURL, "navigate to root")
            expect(!nav.canGoBack, "no history yet")

            nav.navigate(to: child)
            expect(nav.canGoBack, "history after navigate")
            expect(nav.currentURL.standardizedFileURL == child.standardizedFileURL, "at child")

            nav.goBack()
            expect(nav.currentURL.standardizedFileURL == root.standardizedFileURL, "back to root")
            expect(nav.canGoForward, "forward available after back")

            nav.goForward()
            expect(nav.currentURL.standardizedFileURL == child.standardizedFileURL, "forward to child")

            nav.goUp()
            expect(nav.currentURL.standardizedFileURL == root.standardizedFileURL, "goUp to parent")

            nav.pathText = child.path
            nav.commitPathText()
            expect(nav.currentURL.standardizedFileURL == child.standardizedFileURL, "commitPathText")
            expect(!nav.pathInvalid, "valid path clears invalid flag")

            nav.pathText = "/this/path/does/not/exist-\(UUID().uuidString)"
            nav.commitPathText()
            expect(nav.pathInvalid, "missing path marks invalid")

            nav.selectedURLs = [child]
            expect(
                nav.targetDirectoryForActions.standardizedFileURL == child.standardizedFileURL,
                "selected directory is action target"
            )
        }
    }

    // MARK: - Selection / Harness / History

    static func testShellEscape() {
        expect(ShellEscape.singleQuoted("plain") == "'plain'", "plain path")
        expect(
            ShellEscape.singleQuoted("has space") == "'has space'",
            "spaces stay inside quotes"
        )
        expect(
            ShellEscape.singleQuoted("it's") == "'it'\\''s'",
            "embedded single quote escaped"
        )
        expect(
            ShellEscape.singleQuotedArguments(["/a b", "/c"]) == "'/a b' '/c'",
            "joined args"
        )
    }

    static func testSelectionStagingLogic() {
        let base = ["/a", "/b"]
        let added = SelectionStagingLogic.add(existing: base, newPaths: ["/b", "/c", "/a"])
        expect(added == ["/a", "/b", "/c"], "dedupe preserves order, appends new")

        let removed = SelectionStagingLogic.remove(existing: added, path: "/b")
        expect(removed == ["/a", "/c"], "remove path")

        let up = SelectionStagingLogic.moveUp(existing: ["/a", "/b", "/c"], index: 2)
        expect(up == ["/a", "/c", "/b"], "move up")

        let down = SelectionStagingLogic.moveDown(existing: ["/a", "/b", "/c"], index: 0)
        expect(down == ["/b", "/a", "/c"], "move down")

        let moved = SelectionStagingLogic.move(
            existing: ["/a", "/b", "/c"],
            fromOffsets: IndexSet(integer: 0),
            toOffset: 3
        )
        expect(moved == ["/b", "/c", "/a"], "reorder via move")

        let primary = SelectionStagingLogic.primaryDirectory(
            paths: ["/file.txt", "/repo", "/other"],
            isDirectory: { $0 == "/repo" || $0 == "/other" }
        )
        expect(primary == "/repo", "first directory is primary cwd")

        onMainActor {
            let store = SelectionStore()
            let dir = makeTempDirectory(prefix: "systom-stage")
            let sibling = dir.appendingPathComponent("sib", isDirectory: true)
            try! FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }

            expect(store.add([dir, sibling, dir]) == 2, "add dedupes existing")
            expect(store.count == 2, "count after add")
            expect(store.primaryDirectory?.standardizedFileURL == dir.standardizedFileURL, "primary cwd")
            store.moveDown(at: 0)
            expect(store.primaryDirectory?.standardizedFileURL == sibling.standardizedFileURL, "primary after reorder")
            store.remove(dir)
            expect(store.count == 1, "remove one")
            store.clear()
            expect(store.isEmpty, "clear all")
        }
    }

    static func testClaudeCodeCommandBuilding() {
        let single = ClaudeCodeCommand.shellCommand(
            directories: ["/Primary Repo"],
            loadClaudeMDFromAddedDirectories: false
        )
        expect(single == "claude", "single dir: no --add-dir")

        let multi = ClaudeCodeCommand.shellCommand(
            directories: ["/Primary Repo", "/Other's Dir", "/third"],
            loadClaudeMDFromAddedDirectories: false
        )
        expect(
            multi == "claude --add-dir '/Other'\\''s Dir' '/third'",
            "multi-dir --add-dir with escaping"
        )

        let withEnv = ClaudeCodeCommand.shellCommand(
            directories: ["/a", "/b"],
            loadClaudeMDFromAddedDirectories: true
        )
        expect(
            withEnv.hasPrefix("\(ClaudeCodeCommand.additionalClaudeMDEnvKey)=1 "),
            "env prefix when toggle on"
        )
        expect(withEnv.contains("claude --add-dir '/b'"), "claude command after env")

        let env = ClaudeCodeCommand.environment(
            loadClaudeMDFromAddedDirectories: true,
            base: [:]
        )
        expect(env[ClaudeCodeCommand.additionalClaudeMDEnvKey] == "1", "env dict sets flag")

        let envOff = ClaudeCodeCommand.environment(
            loadClaudeMDFromAddedDirectories: false,
            base: [ClaudeCodeCommand.additionalClaudeMDEnvKey: "1"]
        )
        expect(envOff[ClaudeCodeCommand.additionalClaudeMDEnvKey] == nil, "env dict clears flag")
    }

    static func testTerminalLaunchBuilder() {
        let line = TerminalLaunchBuilder.interactiveShellLine(
            primaryDirectory: "/My Projects/app",
            claudeCommand: "claude --add-dir '/other'"
        )
        expect(
            line == "cd '/My Projects/app' && claude --add-dir '/other'",
            "interactive cd + command"
        )

        let iterm = TerminalLaunchBuilder.launchScript(app: .iterm2, interactiveLine: line)
        expect(iterm.contains("tell application \"iTerm\""), "iTerm AppleScript")
        expect(iterm.contains("write text"), "iTerm write text")

        let terminal = TerminalLaunchBuilder.launchScript(app: .terminal, interactiveLine: line)
        expect(terminal.contains("tell application \"Terminal\""), "Terminal AppleScript")
        expect(terminal.contains("do script"), "Terminal do script")

        let ghostty = TerminalLaunchBuilder.launchScript(app: .ghostty, interactiveLine: line)
        expect(ghostty.contains("open -na Ghostty"), "Ghostty open")
        expect(!TerminalLaunchBuilder.usesAppleScript(.ghostty), "Ghostty uses shell")
        expect(TerminalLaunchBuilder.usesAppleScript(.iterm2), "iTerm uses AppleScript")

        expect(TerminalLaunchBuilder.isInstalled(.terminal), "Terminal always installed")
    }

    static func testVSCodeWorkspaceJSON() {
        do {
            let single = try VSCodeWorkspaceBuilder.workspaceJSON(
                directories: ["/repo-one"],
                loadClaudeMDFromAddedDirectories: false
            )
            expect(single.contains("\"path\" : \"/repo-one\"") || single.contains("\"path\": \"/repo-one\""), "single folder path")
            expect(single.contains("terminal.integrated.hideOnStartup"), "hideOnStartup setting")
            expect(single.contains("\"runOn\" : \"folderOpen\"") || single.contains("\"runOn\": \"folderOpen\""), "folderOpen task")
            expect(single.contains("\"label\" : \"Claude Code\"") || single.contains("\"label\": \"Claude Code\""), "task label")
            expect(single.contains("\"isBackground\" : true") || single.contains("\"isBackground\": true"), "background task")
            expect(single.contains("\"cwd\" : \"/repo-one\"") || single.contains("\"cwd\": \"/repo-one\""), "cwd primary")
            expect(single.contains("\"command\" : \"claude\"") || single.contains("\"command\": \"claude\""), "single-folder claude command")

            let multi = try VSCodeWorkspaceBuilder.workspaceJSON(
                directories: ["/primary", "/second dir", "/third"],
                loadClaudeMDFromAddedDirectories: true
            )
            expect(multi.contains("/primary") && multi.contains("/second dir"), "multi folders")
            expect(
                multi.contains("\(ClaudeCodeCommand.additionalClaudeMDEnvKey)=1"),
                "CLAUDE.md env in task command"
            )
            expect(multi.contains("--add-dir"), "add-dir in task for extras")

            let dir = makeTempDirectory(prefix: "systom-ws")
            defer { try? FileManager.default.removeItem(at: dir) }
            // writeWorkspaceFile uses Application Support; validate JSON round-trip via Data.
            let data = multi.data(using: .utf8)!
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            expect(obj?["folders"] != nil, "folders key present")
            expect(obj?["tasks"] != nil, "tasks key present")
            expect(obj?["settings"] != nil, "settings key present")
            _ = dir
        } catch {
            failures += 1
            fputs("FAIL: workspace JSON error \(error)\n", stderr)
        }
    }

    static func testOpenWithHistoryLogic() {
        let now = Date()
        let target = LaunchTarget.harness(.claudeCodeTerminal)
        let pinned = OpenWithHistoryEntry(
            target: target,
            paths: ["/old-pinned"],
            lastUsedAt: now.addingTimeInterval(-86_400 * 400),
            isPinned: true
        )
        let recentKeep = OpenWithHistoryEntry(
            id: UUID(),
            target: target,
            paths: ["/recent"],
            lastUsedAt: now.addingTimeInterval(-86_400),
            isPinned: false
        )
        let recentAge = OpenWithHistoryEntry(
            id: UUID(),
            target: target,
            paths: ["/aged"],
            lastUsedAt: now.addingTimeInterval(-86_400 * 60),
            isPinned: false
        )
        let pruned = OpenWithHistoryLogic.prune(
            entries: [pinned, recentKeep, recentAge],
            retentionDays: 30,
            maxUnpinned: 10,
            now: now
        )
        expect(pruned.contains(where: { $0.id == pinned.id }), "pinned survives age")
        expect(pruned.contains(where: { $0.id == recentKeep.id }), "recent kept")
        expect(!pruned.contains(where: { $0.id == recentAge.id }), "aged unpinned removed")

        var many: [OpenWithHistoryEntry] = [pinned]
        for i in 0..<5 {
            many.append(
                OpenWithHistoryEntry(
                    target: target,
                    paths: ["/p\(i)"],
                    lastUsedAt: now.addingTimeInterval(TimeInterval(-i)),
                    isPinned: false
                )
            )
        }
        let capped = OpenWithHistoryLogic.prune(
            entries: many,
            retentionDays: 0,
            maxUnpinned: 3,
            now: now
        )
        expect(capped.filter(\.isPinned).count == 1, "pinned preserved in cap")
        expect(capped.filter { !$0.isPinned }.count == 3, "unpinned capped at 3")

        expect(
            OpenWithHistoryLogic.shouldUpdateExisting(
                existing: recentKeep,
                target: target,
                paths: ["/recent"]
            ),
            "same target+paths matches"
        )
        expect(
            !OpenWithHistoryLogic.shouldUpdateExisting(
                existing: recentKeep,
                target: target,
                paths: ["/other"]
            ),
            "different paths do not match"
        )
    }

    static func testOpenWithHistoryStore() {
        let dir = makeTempDirectory(prefix: "systom-history")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("history.json")

        onMainActor {
            let store = OpenWithHistoryStore(
                fileURL: fileURL,
                retentionDays: 30,
                maxUnpinnedEntries: 40
            )
            let target = LaunchTarget.harness(.claudeCodeVSCode)
            let paths = [
                URL(fileURLWithPath: "/tmp/a-\(UUID().uuidString)"),
                URL(fileURLWithPath: "/tmp/b-\(UUID().uuidString)"),
            ]
            // Create temp dirs so existence checks for other tests remain independent.
            for url in paths {
                try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
            defer {
                for url in paths { try? FileManager.default.removeItem(at: url) }
            }

            let first = store.record(target: target, paths: paths, at: Date(timeIntervalSince1970: 1000))
            expect(store.entries.count == 1, "first record")
            let second = store.record(target: target, paths: paths, at: Date(timeIntervalSince1970: 2000))
            expect(store.entries.count == 1, "dedupe same target+paths")
            expect(second.id == first.id, "same entry updated")
            expect(store.entries[0].lastUsedAt.timeIntervalSince1970 == 2000, "timestamp updated")

            store.setPinned(id: first.id, pinned: true)
            expect(store.pinned.count == 1, "pinned section")
            expect(store.recent.isEmpty, "not in recent when pinned")

            store.rename(id: first.id, customName: "Platform Core")
            expect(store.entries[0].customName == "Platform Core", "rename")
            expect(store.entries[0].displayTitle == "Platform Core", "display title uses custom name")

            let other = store.record(
                target: .harness(.claudeCodeTerminal),
                paths: [paths[0]],
                at: Date()
            )
            expect(store.entries.count == 2, "different target creates new entry")
            store.clearRecent()
            expect(store.entries.count == 1 && store.entries[0].isPinned, "clear recent keeps pinned")
            expect(other.id != first.id, "other was distinct")
        }
    }

    static func testOpenWithHistoryMissingPaths() {
        let missing = OpenWithHistoryEntry(
            target: .harness(.claudeCodeTerminal),
            paths: [
                "/definitely/missing-\(UUID().uuidString)",
                FileManager.default.temporaryDirectory.path,
            ]
        )
        expect(missing.hasMissingPaths, "detects missing path")
        expect(missing.missingPaths().count == 1, "one missing")
        expect(missing.existingURLs().count == 1, "one existing")
    }

    static func testLaunchTargetMenuItems() {
        let launchers = [
            Launcher(title: "Term", command: "open -a Terminal \"{path}\"", appliesTo: .folder),
            Launcher(title: "Edit", command: "open \"{path}\"", appliesTo: .file),
        ]
        let folderItems = OpenWithMenuItem.menuItems(
            launchers: launchers,
            isDirectory: true,
            includeHarnesses: true
        )
        expect(
            folderItems.contains(where: { $0.title == "Term" }),
            "folder launcher present"
        )
        expect(
            !folderItems.contains(where: { $0.title == "Edit" }),
            "file launcher excluded for folder"
        )
        expect(
            folderItems.contains(where: { $0.title == HarnessPresetID.claudeCodeTerminal.title }),
            "Claude Code Terminal preset"
        )
        expect(
            folderItems.contains(where: { $0.title == HarnessPresetID.claudeCodeVSCode.title }),
            "Claude Code VS Code preset"
        )

        let fileItems = OpenWithMenuItem.menuItems(
            launchers: launchers,
            isDirectory: false,
            includeHarnesses: true
        )
        expect(fileItems.count == 1 && fileItems[0].title == "Edit", "file menu is launcher only")
    }
}
