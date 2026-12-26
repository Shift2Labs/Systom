import AppKit
import Foundation
#if canImport(SystomSyntax)
import SystomSyntax
#endif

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
        testFormatterSyntaxKindDecodeCompatibility()
        testPreviewClassification()
        testPreviewFormatting()
        testArchiveDetection()
        testArchiveRoundTrip()
        testMarkdownHTML()
        testSyntaxPaletteAndHighlighting()
        testSystomSyntaxLanguageDetection()
        testSystomSyntaxMultiLanguageHighlighting()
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
        testHarnessLauncherVSCodeBundleID()
        testVSCodeWorkspaceJSON()
        testOpenWithHistoryLogic()
        testOpenWithHistoryStore()
        testOpenWithHistoryMissingPaths()
        testLaunchTargetMenuItems()
        testLocationsProviderTitles()
        testLocationsAccountSuffix()
        testLocationsDisambiguatedTitles()
        testLocationsHiddenPathFiltering()
        testLocationsResolvedPathDedup()
        testLocationsLegacyHintNonEmptyDirectory()
        testLocationsCloudStorageNameMatchesProvider()
        testPaneZoomClampAndDefaults()
        testPaneZoomKeyboardStepping()
        testPaneZoomSmoothAndMagnify()
        testPaneZoomPercentageFormatting()
        testPaneZoomPersistence()
        testPaneZoomMetricsScale()
        testAppPreferencesZoomAPI()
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
            language: .json,
            theme: theme
        )
        expect(json.length > 0, "JSON highlight produces attributes")

        let yaml = PreviewSyntaxHighlighting.highlight(
            "enabled: true\n# comment\n",
            language: .yaml,
            theme: theme
        )
        expect(yaml.length > 0, "YAML highlight produces attributes")

        let xml = PreviewSyntaxHighlighting.highlight(
            #"<root attr="1"/>"#,
            language: .xml,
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
}
