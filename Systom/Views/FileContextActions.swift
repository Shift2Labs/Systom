import SwiftUI

/// Callback bag shared by the directory listing (list + icons) and the directory tree.
struct FileContextActions {
    var currentDirectory: URL
    var launchers: [Launcher]
    var canPaste: Bool
    var cutURLs: Set<URL>
    /// Folders that disable Rename / Cut / Delete / Duplicate (e.g. `/`, tree root).
    var protectedURLs: Set<URL> = []
    /// Create a new file inside the given directory.
    var onNewFile: (URL) -> Void
    /// Create a new folder inside the given directory.
    var onNewFolder: (URL) -> Void
    var onCut: ([URL]) -> Void
    var onCopy: ([URL]) -> Void
    /// Paste clipboard items into the given directory.
    var onPaste: (URL) -> Void
    var onDelete: ([URL]) -> Void
    var onDuplicate: ([URL]) -> Void
    var onGetInfo: ([URL]) -> Void
    var onCompress: ([URL], ArchiveOps.Format) -> Void
    var onExtract: ([URL]) -> Void
    var onRename: (URL, String) -> Void
    var onOpen: (URL) -> Void
    var onCopyPath: ([URL]) -> Void
    var onRunLauncher: (Launcher, URL) -> Void
}

/// Clicked item(s) for a shared file context menu.
struct FileContextMenuSelection {
    var targets: [URL]
    var openURL: URL
    var isDirectory: Bool
    /// Directory that receives New File / New Folder / Paste.
    var containerDirectory: URL
}

/// Shared SwiftUI context menu used by the icon grid and directory tree.
enum FileItemContextMenu {
    @ViewBuilder
    static func itemMenu(
        selection: FileContextMenuSelection,
        actions: FileContextActions,
        onRequestRename: (() -> Void)?
    ) -> some View {
        let targets = selection.targets
        let protected = actions.protectedURLs
        let canRename = FileContextPolicy.canRename(targets, protected: protected)
            && onRequestRename != nil
        let canMutate = FileContextPolicy.canMutate(targets, protected: protected)
        let extractable = targets.filter { ArchiveOps.isArchive($0) }

        Button("Open") {
            actions.onOpen(selection.openURL)
        }

        Button("Rename") {
            onRequestRename?()
        }
        .disabled(!canRename)

        Button("Duplicate") { actions.onDuplicate(targets) }
            .disabled(!canMutate)

        Button("Get Info") { actions.onGetInfo(targets) }
            .disabled(targets.isEmpty)

        Menu("Compress") {
            ForEach(ArchiveOps.Format.allCases, id: \.rawValue) { format in
                Button(format.title) {
                    actions.onCompress(targets, format)
                }
                .disabled(format == .gzip && targets.count != 1)
            }
        }
        .disabled(!canMutate)

        Button("Extract Here") { actions.onExtract(extractable) }
            .disabled(extractable.isEmpty)

        Divider()
        Button("New File") { actions.onNewFile(selection.containerDirectory) }
        Button("New Folder") { actions.onNewFolder(selection.containerDirectory) }
        Divider()
        Button("Cut") { actions.onCut(targets) }
            .disabled(!canMutate)
        Button("Copy") { actions.onCopy(targets) }
            .disabled(targets.isEmpty)
        Button("Paste") { actions.onPaste(selection.containerDirectory) }
            .disabled(!actions.canPaste)
        Button("Delete", role: .destructive) { actions.onDelete(targets) }
            .disabled(!canMutate)
        Divider()
        Button("Copy Path") { actions.onCopyPath(targets) }
            .disabled(targets.isEmpty)

        let itemLaunchers = actions.launchers.matching(isDirectory: selection.isDirectory)
        if !itemLaunchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(itemLaunchers) { launcher in
                    Button(launcher.title) {
                        actions.onRunLauncher(launcher, selection.openURL)
                    }
                }
            }
        }
    }

    @ViewBuilder
    static func emptyBackgroundMenu(actions: FileContextActions) -> some View {
        Button("New File") { actions.onNewFile(actions.currentDirectory) }
        Button("New Folder") { actions.onNewFolder(actions.currentDirectory) }
        Divider()
        Button("Paste") { actions.onPaste(actions.currentDirectory) }
            .disabled(!actions.canPaste)
        let folderLaunchers = actions.launchers.matching(isDirectory: true)
        if !folderLaunchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(folderLaunchers) { launcher in
                    Button(launcher.title) {
                        actions.onRunLauncher(launcher, actions.currentDirectory)
                    }
                }
            }
        }
    }
}
