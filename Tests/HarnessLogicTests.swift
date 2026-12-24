import AppKit
import Foundation

/// Selection staging, harness command builders, and Open With history tests.
extension SystomLogicTests {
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
        expect(
            iterm.contains("set wasRunning to application \"iTerm\" is running"),
            "iTerm checks running before activate"
        )
        expect(
            iterm.contains("if (not wasRunning) and ((count of windows) > 0) then"),
            "iTerm reuses cold-launch window"
        )
        expect(
            iterm.contains("create window with default profile"),
            "iTerm creates window when needed"
        )
        // Must not unconditionally create a window in both branches of a windows=0 check.
        let createCount = iterm.components(separatedBy: "create window with default profile").count - 1
        expect(createCount == 1, "iTerm creates at most one window path (no duplicate create)")

        let terminal = TerminalLaunchBuilder.launchScript(app: .terminal, interactiveLine: line)
        expect(terminal.contains("tell application \"Terminal\""), "Terminal AppleScript")
        expect(terminal.contains("do script"), "Terminal do script")
        expect(
            terminal.contains("set wasRunning to application \"Terminal\" is running"),
            "Terminal checks running before activate"
        )
        expect(
            terminal.contains("do script \"\(TerminalLaunchBuilder.appleScriptEscaped(line))\" in front window"),
            "Terminal cold launch uses front window"
        )
        expect(
            terminal.contains("if not wasRunning then"),
            "Terminal branches on cold vs warm launch"
        )

        let ghostty = TerminalLaunchBuilder.launchScript(app: .ghostty, interactiveLine: line)
        expect(ghostty.contains("open -na Ghostty"), "Ghostty open")
        expect(!TerminalLaunchBuilder.usesAppleScript(.ghostty), "Ghostty uses shell")
        expect(TerminalLaunchBuilder.usesAppleScript(.iterm2), "iTerm uses AppleScript")

        expect(TerminalLaunchBuilder.isInstalled(.terminal), "Terminal always installed")
    }

    static func testHarnessLauncherVSCodeBundleID() {
        let workspaceURL = URL(fileURLWithPath: "/tmp/systom-test.code-workspace")
        let dir = makeTempDirectory(prefix: "systom-vscode-launch")
        defer { try? FileManager.default.removeItem(at: dir) }

        testVSCodeLaunchPrefersBundledCLI(directory: dir, workspaceURL: workspaceURL)
        testVSCodeLaunchUsesBundleID(directory: dir, workspaceURL: workspaceURL)
        testVSCodeLaunchFallsBackToAppName(directory: dir, workspaceURL: workspaceURL)
        testVSCodeLaunchFailsWhenMissing(directory: dir, workspaceURL: workspaceURL)
        testDefaultVSCodeCLILookup()
    }

    /// Prefer bundled CLI when resolveVSCodeCLI returns a path.
    private static func testVSCodeLaunchPrefersBundledCLI(directory: URL, workspaceURL: URL) {
        var recorded: [(String, [String])] = []
        var launcher = HarnessLauncher()
        launcher.resolveVSCodeCLI = {
            URL(fileURLWithPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code")
        }
        launcher.writeWorkspace = { _, _ in workspaceURL }
        launcher.runProcess = { exe, args, _, _ in
            recorded.append((exe.path, args))
        }
        do {
            try launcher.launch(
                preset: .claudeCodeVSCode,
                directories: [directory],
                settings: .default
            )
            expect(recorded.count == 1, "CLI path: one process")
            expect(
                recorded.first?.0.hasSuffix("/bin/code") == true,
                "CLI path: invokes code binary"
            )
            expect(recorded.first?.1 == [workspaceURL.path], "CLI path: workspace arg")
            expect(
                recorded.first?.1.contains(where: { $0 == "-b" }) != true,
                "CLI path: no open -b"
            )
        } catch {
            failures += 1
            fputs("FAIL: VS Code CLI launch error \(error)\n", stderr)
        }
    }

    /// No CLI: force Visual Studio Code by bundle ID (never generic URL open).
    private static func testVSCodeLaunchUsesBundleID(directory: URL, workspaceURL: URL) {
        var recorded: [(String, [String])] = []
        var launcher = HarnessLauncher()
        launcher.resolveVSCodeCLI = { nil }
        launcher.writeWorkspace = { _, _ in workspaceURL }
        launcher.runProcess = { exe, args, _, _ in
            recorded.append((exe.path, args))
        }
        do {
            try launcher.launch(
                preset: .claudeCodeVSCode,
                directories: [directory],
                settings: .default
            )
            expect(recorded.count == 1, "bundle ID path: one process")
            expect(recorded.first?.0 == "/usr/bin/open", "bundle ID path: uses open")
            expect(
                recorded.first?.1 == [
                    "-b",
                    HarnessLauncher.vsCodeBundleIdentifier,
                    workspaceURL.path,
                ],
                "bundle ID path: open -b com.microsoft.VSCode"
            )
            expect(
                HarnessLauncher.vsCodeBundleIdentifier == "com.microsoft.VSCode",
                "bundle ID constant"
            )
        } catch {
            failures += 1
            fputs("FAIL: VS Code bundle ID launch error \(error)\n", stderr)
        }
    }

    /// open -b fails → fall back to open -a "Visual Studio Code".
    private static func testVSCodeLaunchFallsBackToAppName(directory: URL, workspaceURL: URL) {
        var recorded: [(String, [String])] = []
        var attempt = 0
        var launcher = HarnessLauncher()
        launcher.resolveVSCodeCLI = { nil }
        launcher.writeWorkspace = { _, _ in workspaceURL }
        launcher.runProcess = { exe, args, _, _ in
            recorded.append((exe.path, args))
            attempt += 1
            if attempt == 1 {
                throw HarnessLaunchError.processFailed("bundle open failed")
            }
        }
        do {
            try launcher.launch(
                preset: .claudeCodeVSCode,
                directories: [directory],
                settings: .default
            )
            expect(recorded.count == 2, "fallback path: two open attempts")
            expect(
                recorded.last?.1 == ["-a", "Visual Studio Code", workspaceURL.path],
                "fallback path: open -a Visual Studio Code"
            )
        } catch {
            failures += 1
            fputs("FAIL: VS Code open -a fallback error \(error)\n", stderr)
        }
    }

    /// Both open attempts fail → vsCodeOpenFailed (never generic NSWorkspace open).
    private static func testVSCodeLaunchFailsWhenMissing(directory: URL, workspaceURL: URL) {
        var launcher = HarnessLauncher()
        launcher.resolveVSCodeCLI = { nil }
        launcher.writeWorkspace = { _, _ in workspaceURL }
        launcher.runProcess = { _, _, _, _ in
            throw HarnessLaunchError.processFailed("not installed")
        }
        do {
            try launcher.launch(
                preset: .claudeCodeVSCode,
                directories: [directory],
                settings: .default
            )
            failures += 1
            fputs("FAIL: expected vsCodeOpenFailed when VS Code missing\n", stderr)
        } catch HarnessLaunchError.vsCodeOpenFailed {
            expect(true, "throws vsCodeOpenFailed when VS Code unavailable")
        } catch {
            failures += 1
            fputs("FAIL: unexpected error \(error)\n", stderr)
        }
    }

    /// defaultVSCodeCLI resolves via bundle URL → Contents/Resources/app/bin/code.
    private static func testDefaultVSCodeCLILookup() {
        let bundleRoot = URL(fileURLWithPath: "/fake/Visual Studio Code.app")
        let expectedCLI = bundleRoot.appendingPathComponent("Contents/Resources/app/bin/code")
        var queriedBundleID: String?
        let resolved = HarnessLauncher.defaultVSCodeCLI(
            applicationURL: { bundleID in
                queriedBundleID = bundleID
                return bundleRoot
            },
            isExecutable: { $0 == expectedCLI.path }
        )
        expect(
            queriedBundleID == HarnessLauncher.vsCodeBundleIdentifier,
            "defaultVSCodeCLI queries com.microsoft.VSCode"
        )
        expect(resolved == expectedCLI, "defaultVSCodeCLI finds bundled code binary")
        expect(
            HarnessLauncher.defaultVSCodeCLI(
                applicationURL: { _ in nil },
                isExecutable: { _ in false }
            ) == nil,
            "defaultVSCodeCLI returns nil when VS Code is absent"
        )
    }

    static func testVSCodeWorkspaceJSON() {
        do {
            let single = try VSCodeWorkspaceBuilder.workspaceJSON(
                directories: ["/repo-one"],
                loadClaudeMDFromAddedDirectories: false
            )
            let singleObject = try JSONSerialization.jsonObject(with: Data(single.utf8)) as? [String: Any]
            let singleFolders = singleObject?["folders"] as? [[String: Any]]
            expect(singleFolders?.first?["path"] as? String == "/repo-one", "single folder path")
            expect(single.contains("terminal.integrated.hideOnStartup"), "hideOnStartup setting")
            expect(single.contains("\"runOn\" : \"folderOpen\"") || single.contains("\"runOn\": \"folderOpen\""), "folderOpen task")
            expect(single.contains("\"label\" : \"Claude Code\"") || single.contains("\"label\": \"Claude Code\""), "task label")
            expect(single.contains("\"isBackground\" : true") || single.contains("\"isBackground\": true"), "background task")
            let singleTasks = (singleObject?["tasks"] as? [String: Any])?["tasks"] as? [[String: Any]]
            let singleOptions = singleTasks?.first?["options"] as? [String: Any]
            expect(singleOptions?["cwd"] as? String == "/repo-one", "cwd primary")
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
            OpenWithHistoryLogic.canonicalPath("/tmp")
                == OpenWithHistoryLogic.canonicalPath("/private/tmp"),
            "tmp symlink canonicalizes"
        )
        expect(
            OpenWithHistoryLogic.canonicalPath("/var")
                == OpenWithHistoryLogic.canonicalPath("/private/var"),
            "var symlink canonicalizes"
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
        let pathA = dir.appendingPathComponent("a", isDirectory: true)
        let pathB = dir.appendingPathComponent("b", isDirectory: true)
        try! FileManager.default.createDirectory(at: pathA, withIntermediateDirectories: true)
        try! FileManager.default.createDirectory(at: pathB, withIntermediateDirectories: true)

        onMainActor {
            let store = OpenWithHistoryStore(
                fileURL: fileURL,
                retentionDays: 30,
                maxUnpinnedEntries: 40
            )
            let target = LaunchTarget.harness(.claudeCodeVSCode)
            let paths = [pathA, pathB]
            let firstUsedAt = Date()
            let secondUsedAt = firstUsedAt.addingTimeInterval(10)

            let first = store.record(target: target, paths: paths, at: firstUsedAt)
            expect(store.entries.count == 1, "first record")
            expect(
                store.entries.first?.paths == OpenWithHistoryLogic.canonicalPaths(paths),
                "recorded paths are canonical"
            )
            let slashAlias = URL(fileURLWithPath: pathA.path + "/")
            let aliased = [slashAlias, pathB]
            let second = store.record(target: target, paths: aliased, at: secondUsedAt)
            expect(store.entries.count == 1, "dedupe same target+paths")
            expect(second.id == first.id, "same entry updated")
            expect(store.entries.first?.lastUsedAt == secondUsedAt, "timestamp updated")

            store.setPinned(id: first.id, pinned: true)
            expect(store.pinned.count == 1, "pinned section")
            expect(store.recent.isEmpty, "not in recent when pinned")

            store.rename(id: first.id, customName: "Platform Core")
            expect(store.entries.first?.customName == "Platform Core", "rename")
            expect(store.entries.first?.displayTitle == "Platform Core", "display title uses custom name")

            let other = store.record(
                target: .harness(.claudeCodeTerminal),
                paths: [pathA],
                at: Date()
            )
            expect(store.entries.count == 2, "different target creates new entry")
            store.clearRecent()
            expect(store.entries.count == 1 && store.entries.first?.isPinned == true, "clear recent keeps pinned")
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
