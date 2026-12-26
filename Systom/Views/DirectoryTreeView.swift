import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct DirectoryTreeView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var selectionStore: SelectionStore
    let rootURL: URL
    var onNewFile: () -> Void
    var onNewFolder: () -> Void
    var onError: (String) -> Void
    var onPerformMove: ([URL], URL) -> Void

    @State private var pendingDelete: [URL]?
    @State private var infoURLs: [URL]?
    @ObservedObject private var undoStack = FileUndoStack.shared
    @ObservedObject private var openWith = OpenWithCoordinator.shared

    var body: some View {
        List {
            TreeNodeRow(
                url: rootURL,
                name: rootLabel(rootURL),
                store: store,
                navigation: navigation,
                preferences: preferences,
                moveCoordinator: moveCoordinator,
                contextActions: treeContextActions,
                onPerformMove: onPerformMove,
                depth: 0
            )
        }
        .listStyle(.sidebar)
        .onAppear {
            store.loadChildren(of: rootURL)
            store.setExpanded(rootURL, true)
            expandToward(navigation.currentURL)
        }
        .onChange(of: navigation.currentURL) { _, newValue in
            store.loadChildren(of: newValue)
            expandToward(newValue)
        }
        .onChange(of: rootURL) { _, newRoot in
            store.loadChildren(of: newRoot)
            store.setExpanded(newRoot, true)
            expandToward(navigation.currentURL)
        }
        .sheet(isPresented: Binding(
            get: { infoURLs != nil },
            set: { if !$0 { infoURLs = nil } }
        )) {
            if let infoURLs {
                GetInfoSheet(urls: infoURLs) {
                    self.infoURLs = nil
                }
            }
        }
        .alert(
            "Move to Trash?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("Move to Trash", role: .destructive) {
                if let targets = pendingDelete {
                    performDelete(targets)
                }
                pendingDelete = nil
            }
            Button("Trash and Don’t Ask") {
                preferences.confirmBeforeDelete = false
                if let targets = pendingDelete {
                    performDelete(targets)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: {
            Text(deleteConfirmMessage())
        }
    }

    private var protectedFolders: Set<URL> {
        Set([URL(fileURLWithPath: "/"), rootURL.standardizedFileURL])
    }

    private var treeContextActions: FileContextActions {
        FileContextActions(
            currentDirectory: navigation.currentURL,
            launchers: launchers.launchers,
            canPaste: !clipboard.isEmpty,
            cutURLs: clipboard.cutURLs,
            protectedURLs: protectedFolders,
            onNewFile: { destination in
                ensureCurrentDirectory(destination)
                onNewFile()
            },
            onNewFolder: { destination in
                ensureCurrentDirectory(destination)
                onNewFolder()
            },
            onCut: { urls in
                guard FileContextPolicy.canMutate(urls, protected: protectedFolders) else { return }
                clipboard.cut(urls)
            },
            onCopy: { urls in clipboard.copy(urls) },
            onPaste: { destination in paste(into: destination) },
            onDelete: requestDelete,
            onDuplicate: duplicate,
            onGetInfo: { urls in infoURLs = urls },
            onCompress: compress,
            onExtract: extractArchives,
            onRename: rename,
            onOpen: { url in navigation.navigate(to: url) },
            onCopyPath: { urls in
                let text = urls.map(\.path).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            },
            onAddToSelection: { urls in
                selectionStore.add(urls)
            },
            onOpenWith: { target, urls in
                do {
                    _ = try openWith.launch(
                        target: target,
                        urls: urls,
                        preferences: preferences,
                        launcherStore: launchers
                    )
                } catch {
                    onError(error.localizedDescription)
                }
            }
        )
    }

    private func rootLabel(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        if url.standardizedFileURL == home { return "Home" }
        if url.path == "/" { return "Macintosh HD" }
        return url.lastPathComponent
    }

    private func expandToward(_ url: URL) {
        var partial = rootURL
        store.setExpanded(partial, true)
        store.loadChildren(of: partial)

        let rootPath = rootURL.standardizedFileURL.path
        let targetPath = url.standardizedFileURL.path
        guard targetPath.hasPrefix(rootPath) else { return }

        let relative = String(targetPath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !relative.isEmpty else { return }

        for component in relative.split(separator: "/") {
            partial = partial.appendingPathComponent(String(component))
            store.setExpanded(partial, true)
            store.loadChildren(of: partial)
        }
    }

    private func ensureCurrentDirectory(_ url: URL) {
        let destination = url.standardizedFileURL
        if navigation.currentURL.standardizedFileURL != destination {
            navigation.navigate(to: destination)
        }
    }

    private func paste(into directory: URL) {
        guard let mode = clipboard.mode, !clipboard.urls.isEmpty else { return }
        let destination = directory.standardizedFileURL
        ensureCurrentDirectory(destination)
        do {
            let created: [URL]
            switch mode {
            case .copy:
                created = try FileOps.copyItems(clipboard.urls, to: destination)
                store.refresh(destination)
            case .cut:
                let sources = clipboard.urls
                created = try FileOps.cutPasteItems(sources, to: destination)
                clipboard.clear()
                store.noteMoved(
                    sources: sources,
                    to: destination,
                    alsoRefresh: navigation.currentURL
                )
            }
            navigation.selectedURLs = Set(created)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func requestDelete(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard FileContextPolicy.canMutate(urls, protected: protectedFolders) else { return }
        if preferences.confirmBeforeDelete {
            pendingDelete = urls
        } else {
            performDelete(urls)
        }
    }

    private func deleteConfirmMessage() -> String {
        guard let pendingDelete else { return "" }
        let count = pendingDelete.count
        let names = pendingDelete.prefix(3).map(\.lastPathComponent).joined(separator: ", ")
        let more = count > 3 ? " and \(count - 3) more" : ""
        if count == 1 {
            return "Move “\(names)” to the Trash? You can Put Back with ⌘Z."
        }
        return "Move \(names)\(more) to the Trash? You can Put Back with ⌘Z."
    }

    private func performDelete(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard FileContextPolicy.canMutate(urls, protected: protectedFolders) else { return }
        let safeLocation = FileContextPolicy.safeNavigationURL(
            current: navigation.currentURL,
            deleting: urls
        )
        do {
            let trashed = try FileOps.moveToTrash(urls)
            undoStack.recordTrash(trashed)
            if clipboard.mode == .cut {
                clipboard.remove(urls: urls)
            }
            store.removeNodes(urls)
            if let safeLocation {
                navigation.replaceLocation(with: safeLocation)
            }
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func duplicate(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard FileContextPolicy.canMutate(urls, protected: protectedFolders) else { return }
        do {
            let created = try FileOps.duplicateItems(urls)
            let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL })
            for parent in parents {
                store.refresh(parent)
            }
            store.refresh(navigation.currentURL)
            navigation.selectedURLs = Set(created)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func compress(_ urls: [URL], format: ArchiveOps.Format) {
        guard !urls.isEmpty else { return }
        guard FileContextPolicy.canMutate(urls, protected: protectedFolders) else { return }
        let directory = urls[0].deletingLastPathComponent().standardizedFileURL
        Task { @MainActor in
            do {
                let created = try await ArchiveOps.compress(urls, format: format, in: directory)
                store.refresh(directory)
                if navigation.currentURL.standardizedFileURL != directory {
                    store.refresh(navigation.currentURL)
                }
                navigation.selectedURLs = [created]
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    private func extractArchives(_ urls: [URL]) {
        let archives = urls.filter { ArchiveOps.isArchive($0) }
        guard !archives.isEmpty else { return }
        let directory = archives[0].deletingLastPathComponent().standardizedFileURL
        Task { @MainActor in
            do {
                for archive in archives {
                    try await ArchiveOps.extract(archive, to: directory)
                }
                store.refresh(directory)
                if navigation.currentURL.standardizedFileURL != directory {
                    store.refresh(navigation.currentURL)
                }
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    private func rename(_ url: URL, to newName: String) {
        guard FileContextPolicy.canRename([url], protected: protectedFolders) else { return }
        do {
            let newURL = try FileOps.renameItem(at: url, to: newName)
            store.noteRenamed(from: url, to: newURL)
            if let rewritten = FileContextPolicy.rewrittenNavigationURL(
                current: navigation.currentURL,
                from: url,
                to: newURL
            ) {
                navigation.replaceLocation(with: rewritten)
            }
            if clipboard.cutURLs.contains(url.standardizedFileURL) {
                clipboard.remove(urls: [url])
            }
        } catch {
            onError(error.localizedDescription)
            store.refresh(url.deletingLastPathComponent())
        }
    }
}

private struct TreeNodeRow: View {
    let url: URL
    let name: String
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    var contextActions: FileContextActions
    var onPerformMove: ([URL], URL) -> Void
    let depth: Int

    @State private var isDropTargeted = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @FocusState private var renameFieldFocused: Bool

    private var isHidden: Bool {
        name.hasPrefix(".")
    }

    private var isCurrent: Bool {
        navigation.currentURL.standardizedFileURL == url.standardizedFileURL
    }

    private var isCut: Bool {
        contextActions.cutURLs.contains(url.standardizedFileURL)
    }

    private var children: [FileNode] {
        store.children(of: url, hideHidden: navigation.hideHidden).filter(\.isDirectory)
    }

    private var isExpanded: Binding<Bool> {
        Binding(
            get: { store.isExpanded(url) },
            set: { store.setExpanded(url, $0) }
        )
    }

    var body: some View {
        DisclosureGroup(isExpanded: isExpanded) {
            ForEach(children) { child in
                TreeNodeRow(
                    url: child.url,
                    name: child.name,
                    store: store,
                    navigation: navigation,
                    preferences: preferences,
                    moveCoordinator: moveCoordinator,
                    contextActions: contextActions,
                    onPerformMove: onPerformMove,
                    depth: depth + 1
                )
            }
        } label: {
            let metrics = ZoomLogic.TreeMetrics.at(preferences.treeZoom)
            labelContent
                .contentShape(Rectangle())
                .padding(.vertical, metrics.rowVerticalPadding)
                .padding(.horizontal, metrics.rowHorizontalPadding)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            isDropTargeted
                                ? Color.accentColor.opacity(0.28)
                                : (isCurrent ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                )
                .opacity(isCut ? 0.55 : 1)
                .onTapGesture {
                    if isRenaming { return }
                    navigation.navigate(to: url)
                }
                .contextMenu {
                    FileItemContextMenu.itemMenu(
                        selection: FileContextMenuSelection(
                            targets: [url],
                            openURL: url,
                            isDirectory: true,
                            containerDirectory: url
                        ),
                        actions: contextActions,
                        onRequestRename: {
                            beginRename()
                        }
                    )
                }
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    Task { @MainActor in
                        let urls = await FileDrop.loadURLs(from: providers)
                        guard !urls.isEmpty else { return }
                        moveCoordinator.requestMove(
                            urls,
                            to: url,
                            confirmBeforeMove: preferences.confirmBeforeMove,
                            perform: onPerformMove
                        )
                    }
                    return true
                }
                .accessibilityLabel(name)
                .accessibilityValue(isCurrent ? "selected" : "")
                .accessibilityHint("Go to folder")
                .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : .isButton)
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            if depth == 0 {
                store.setExpanded(url, true)
            } else if url.path != "/",
                      navigation.currentURL.path.hasPrefix(url.path),
                      navigation.currentURL != url {
                store.setExpanded(url, true)
            }
        }
        .onChange(of: url) { _, _ in
            if isRenaming {
                commitRename(save: false)
            }
        }
    }

    @ViewBuilder
    private var labelContent: some View {
        let metrics = ZoomLogic.TreeMetrics.at(preferences.treeZoom)
        HStack(spacing: metrics.labelSpacing) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)
                .font(.system(size: metrics.iconSize))
                .accessibilityHidden(true)
            if isRenaming {
                TextField("", text: $renameText)
                    .font(.system(size: metrics.nameSize))
                    .textFieldStyle(.roundedBorder)
                    .focused($renameFieldFocused)
                    .onSubmit { commitRename(save: true) }
                    .onExitCommand { commitRename(save: false) }
            } else {
                Text(name)
                    .font(.system(size: metrics.nameSize))
                    .foregroundStyle(isHidden ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    private func beginRename() {
        guard FileContextPolicy.canRename([url], protected: contextActions.protectedURLs) else {
            return
        }
        renameText = name
        isRenaming = true
        DispatchQueue.main.async {
            renameFieldFocused = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if isRenaming {
                renameFieldFocused = true
            }
        }
    }

    private func commitRename(save: Bool) {
        guard isRenaming else { return }
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        isRenaming = false
        renameFieldFocused = false
        guard save, !trimmed.isEmpty, trimmed != name else { return }
        contextActions.onRename(url, trimmed)
    }
}
