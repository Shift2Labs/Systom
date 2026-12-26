import AppKit
import SwiftUI

struct FileListView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    @ObservedObject var selectionStore: SelectionStore
    @ObservedObject private var undoStack = FileUndoStack.shared
    @ObservedObject private var openWith = OpenWithCoordinator.shared

    var onNewFile: () -> Void
    var onNewFolder: () -> Void
    var onError: (String) -> Void
    var onPerformMove: ([URL], URL) -> Void

    @State private var selection: Set<URL> = []
    @State private var pendingDelete: [URL]?
    @State private var nameFilter = ""
    @State private var infoURLs: [URL]?
    @FocusState private var filterFieldFocused: Bool

    private var nodes: [FileNode] {
        let raw = store.children(of: navigation.currentURL, hideHidden: navigation.hideHidden)
        let sorted = FileSort.sorted(raw, by: preferences.sortColumn, ascending: preferences.sortAscending)
        let trimmed = nameFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    private var previewURL: URL? {
        guard selection.count == 1, let url = selection.first else { return nil }
        return url
    }

    private var editBridge: EditCommandBridge { .shared }

    var body: some View {
        Group {
            if store.isLoading(navigation.currentURL), nodes.isEmpty {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.errorsByURL[navigation.currentURL.standardizedFileURL] {
                let isPermission = error.localizedCaseInsensitiveContains("Full Disk Access")
                    || error.localizedCaseInsensitiveContains("Permission denied")
                    || error.localizedCaseInsensitiveContains("blocked Systom")
                ContentUnavailableView {
                    Label(
                        isPermission ? "Permission denied" : "Cannot read folder",
                        systemImage: isPermission ? "lock.shield" : "exclamationmark.triangle"
                    )
                } description: {
                    Text(error)
                } actions: {
                    if isPermission {
                        Button("Open Full Disk Access Settings") {
                            AccessError.openFullDiskAccessSettings()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Try Again") {
                            store.refresh(navigation.currentURL)
                        }
                    } else {
                        Button("Try Again") {
                            store.refresh(navigation.currentURL)
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    if preferences.showViewFilterBar {
                        filterBar
                        Divider()
                    }
                    HSplitView {
                        Group {
                            switch preferences.fileViewMode {
                            case .list:
                                tablePane
                            case .icons:
                                iconPane
                            }
                        }
                        .frame(minWidth: 320)
                        .zoomPane(.list)

                        if preferences.showPreviewPanel {
                            PreviewPanel(url: previewURL)
                                .frame(minWidth: 220, idealWidth: 320)
                                .zoomPane(.preview)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .onAppear {
            store.setPrimaryWatchedURL(navigation.currentURL)
            selection = navigation.selectedURLs
            wireEditCommands()
            refreshEditCommandState()
        }
        .onChange(of: selection) { _, newValue in
            if navigation.selectedURLs != newValue {
                navigation.selectedURLs = newValue
            }
            refreshEditCommandState()
        }
        .onChange(of: navigation.selectedURLs) { _, newValue in
            if selection != newValue {
                selection = newValue
            }
            refreshEditCommandState()
        }
        .onChange(of: clipboard.urls) { _, _ in refreshEditCommandState() }
        .onChange(of: clipboard.mode) { _, _ in refreshEditCommandState() }
        .onChange(of: navigation.currentURL) { _, newValue in
            selection = []
            navigation.selectedURLs = []
            nameFilter = ""
            store.setPrimaryWatchedURL(newValue)
            refreshEditCommandState()
        }
        .onChange(of: navigation.hideHidden) { _, _ in
            let visible = Set(nodes.map(\.url))
            selection = selection.intersection(visible)
            refreshEditCommandState()
        }
        .onChange(of: nodes.map(\.url)) { _, _ in
            refreshEditCommandState()
        }
        .background(
            FileListKeyMonitor(
                onCopy: {
                    let urls = Array(selection)
                    guard !urls.isEmpty else { return }
                    clipboard.copy(urls)
                },
                onCut: {
                    let urls = Array(selection)
                    guard !urls.isEmpty else { return }
                    clipboard.cut(urls)
                },
                onPaste: { paste(into: navigation.currentURL) },
                onDelete: { requestDelete(Array(selection)) },
                onSelectAll: selectAll
            )
        )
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
        .onChange(of: undoStack.canUndo) { _, _ in
            refreshEditCommandState()
        }
        .onChange(of: undoStack.canRedo) { _, _ in
            refreshEditCommandState()
        }
        .onChange(of: undoStack.undoMenuTitle) { _, _ in
            refreshEditCommandState()
        }
        .onChange(of: undoStack.redoMenuTitle) { _, _ in
            refreshEditCommandState()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomDuplicate)) { _ in
            duplicate(Array(selection))
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomGetInfo)) { _ in
            let urls = Array(selection)
            guard !urls.isEmpty else { return }
            infoURLs = urls
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomFocusFilter)) { _ in
            preferences.showViewFilterBar = true
            DispatchQueue.main.async {
                filterFieldFocused = true
            }
        }
        .onChange(of: preferences.showViewFilterBar) { _, visible in
            if !visible {
                nameFilter = ""
                filterFieldFocused = false
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Picker("View", selection: $preferences.fileViewMode) {
                ForEach(AppPreferences.FileViewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 160)
            .labelsHidden()
            .accessibilityLabel("View mode")

            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundStyle(.secondary)
            TextField("Filter by name", text: $nameFilter)
                .textFieldStyle(.roundedBorder)
                .focused($filterFieldFocused)
                .onExitCommand {
                    if nameFilter.isEmpty {
                        preferences.showViewFilterBar = false
                    } else {
                        nameFilter = ""
                    }
                }
            if !nameFilter.isEmpty {
                Text("\(nodes.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button {
                    nameFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear filter")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var sharedContextActions: FileContextActions {
        FileContextActions(
            currentDirectory: navigation.currentURL,
            launchers: launchers.launchers,
            canPaste: !clipboard.isEmpty,
            cutURLs: clipboard.cutURLs,
            protectedURLs: [URL(fileURLWithPath: "/")],
            onNewFile: { destination in
                ensureCurrentDirectory(destination)
                onNewFile()
            },
            onNewFolder: { destination in
                ensureCurrentDirectory(destination)
                onNewFolder()
            },
            onCut: { urls in clipboard.cut(urls) },
            onCopy: { urls in clipboard.copy(urls) },
            onPaste: { destination in paste(into: destination) },
            onDelete: requestDelete,
            onDuplicate: duplicate,
            onGetInfo: { urls in infoURLs = urls },
            onCompress: compress,
            onExtract: extractArchives,
            onRename: rename,
            onOpen: { url in
                selection = [url]
                navigation.selectedURLs = selection
                navigation.openSelectionOrURL(url)
            },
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

    private func ensureCurrentDirectory(_ url: URL) {
        let destination = url.standardizedFileURL
        if navigation.currentURL.standardizedFileURL != destination {
            navigation.navigate(to: destination)
        }
    }

    private var tablePane: some View {
        FileTableView(
            nodes: nodes,
            selection: $selection,
            sortColumn: preferences.sortColumn,
            sortAscending: preferences.sortAscending,
            listZoom: preferences.listZoom,
            onActivate: { url in
                navigation.openSelectionOrURL(url)
            },
            onSort: { column in
                preferences.toggleSort(column: column)
            },
            onMoveRequest: requestMove,
            contextActions: sharedContextActions
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iconPane: some View {
        FileIconView(
            nodes: nodes,
            selection: $selection,
            listZoom: preferences.listZoom,
            onActivate: { url in
                navigation.openSelectionOrURL(url)
            },
            onMoveRequest: requestMove,
            contextActions: sharedContextActions
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func requestMove(_ sources: [URL], _ destination: URL) {
        moveCoordinator.requestMove(
            sources,
            to: destination,
            confirmBeforeMove: preferences.confirmBeforeMove,
            perform: onPerformMove
        )
    }

    private func wireEditCommands() {
        editBridge.onCut = {
            let urls = Array(selection)
            guard !urls.isEmpty else { return }
            clipboard.cut(urls)
        }
        editBridge.onCopy = {
            let urls = Array(selection)
            guard !urls.isEmpty else { return }
            clipboard.copy(urls)
        }
        editBridge.onPaste = { paste(into: navigation.currentURL) }
        editBridge.onDelete = { requestDelete(Array(selection)) }
        editBridge.onSelectAll = selectAll
        editBridge.onUndo = { applyUndoRedo(undo: true) }
        editBridge.onRedo = { applyUndoRedo(undo: false) }
    }

    private func refreshEditCommandState() {
        let hasSelection = !selection.isEmpty
        editBridge.update(
            canCut: hasSelection,
            canCopy: hasSelection,
            canPaste: !clipboard.isEmpty,
            canDelete: hasSelection,
            canSelectAll: !nodes.isEmpty,
            canUndoFile: undoStack.canUndo,
            canRedoFile: undoStack.canRedo,
            undoTitle: undoStack.undoMenuTitle,
            redoTitle: undoStack.redoMenuTitle
        )
        wireEditCommands()
    }

    private func selectAll() {
        selection = Set(nodes.map(\.url))
        navigation.selectedURLs = selection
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
            selection = Set(created)
            navigation.selectedURLs = Set(created)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func requestDelete(_ urls: [URL]) {
        let targets = urls.isEmpty ? Array(selection) : urls
        guard !targets.isEmpty else { return }
        guard FileContextPolicy.canMutate(targets, protected: [URL(fileURLWithPath: "/")]) else { return }
        if preferences.confirmBeforeDelete {
            pendingDelete = targets
        } else {
            performDelete(targets)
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
        let targets = urls
        guard !targets.isEmpty else { return }
        guard FileContextPolicy.canMutate(targets, protected: [URL(fileURLWithPath: "/")]) else { return }
        let safeLocation = FileContextPolicy.safeNavigationURL(
            current: navigation.currentURL,
            deleting: targets
        )
        do {
            let trashed = try FileOps.moveToTrash(targets)
            undoStack.recordTrash(trashed)
            if clipboard.mode == .cut {
                clipboard.remove(urls: targets)
            }
            let gone = Set(targets.map { $0.standardizedFileURL })
            selection = Set(selection.filter { !gone.contains($0.standardizedFileURL) })
            navigation.selectedURLs = selection
            store.removeNodes(targets)
            if let safeLocation {
                navigation.replaceLocation(with: safeLocation)
            }
            refreshEditCommandState()
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func applyUndoRedo(undo: Bool) {
        do {
            let result = try (undo ? undoStack.undo() : undoStack.redo())
            for parent in result.refreshedParents {
                store.refresh(parent)
            }
            for url in result.select {
                NotificationCenter.default.post(
                    name: .systomPreviewFileDidChangeOnDisk,
                    object: url
                )
            }
            let current = navigation.currentURL.standardizedFileURL
            let here = result.select.filter {
                $0.deletingLastPathComponent().standardizedFileURL == current
            }
            if !here.isEmpty {
                selection = Set(here)
            } else {
                selection = selection.filter { FileManager.default.fileExists(atPath: $0.path) }
            }
            navigation.selectedURLs = selection
            refreshEditCommandState()
        } catch {
            onError(error.localizedDescription)
            undoStack.clear()
            refreshEditCommandState()
        }
    }

    private func duplicate(_ urls: [URL]) {
        let targets = urls.isEmpty ? Array(selection) : urls
        guard !targets.isEmpty else { return }
        guard FileContextPolicy.canMutate(targets, protected: [URL(fileURLWithPath: "/")]) else { return }
        do {
            let created = try FileOps.duplicateItems(targets)
            store.refresh(navigation.currentURL)
            selection = Set(created)
            navigation.selectedURLs = selection
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func compress(_ urls: [URL], format: ArchiveOps.Format) {
        let targets = urls.isEmpty ? Array(selection) : urls
        guard !targets.isEmpty else { return }
        let directory = navigation.currentURL
        Task { @MainActor in
            do {
                let created = try await ArchiveOps.compress(targets, format: format, in: directory)
                store.refresh(directory)
                selection = [created]
                navigation.selectedURLs = selection
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    private func extractArchives(_ urls: [URL]) {
        let archives = (urls.isEmpty ? Array(selection) : urls).filter { ArchiveOps.isArchive($0) }
        guard !archives.isEmpty else { return }
        let directory = navigation.currentURL
        Task { @MainActor in
            do {
                for archive in archives {
                    try await ArchiveOps.extract(archive, to: directory)
                }
                store.refresh(directory)
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    private func rename(_ url: URL, to newName: String) {
        guard FileContextPolicy.canRename([url], protected: [URL(fileURLWithPath: "/")]) else { return }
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
            selection = [newURL]
            navigation.selectedURLs = selection
            if clipboard.cutURLs.contains(url.standardizedFileURL) {
                clipboard.remove(urls: [url])
            }
        } catch {
            onError(error.localizedDescription)
            store.refresh(navigation.currentURL)
        }
    }
}

private struct FileListKeyMonitor: NSViewRepresentable {
    var onCopy: () -> Void
    var onCut: () -> Void
    var onPaste: () -> Void
    var onDelete: () -> Void
    var onSelectAll: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = KeyHookView()
        view.onCopy = onCopy
        view.onCut = onCut
        view.onPaste = onPaste
        view.onDelete = onDelete
        view.onSelectAll = onSelectAll
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? KeyHookView else { return }
        view.onCopy = onCopy
        view.onCut = onCut
        view.onPaste = onPaste
        view.onDelete = onDelete
        view.onSelectAll = onSelectAll
    }

    final class KeyHookView: NSView {
        var onCopy: (() -> Void)?
        var onCut: (() -> Void)?
        var onPaste: (() -> Void)?
        var onDelete: (() -> Void)?
        var onSelectAll: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.window?.isKeyWindow == true else { return event }
                // Let location bar / preview / any text first-responder handle clipboard keys.
                // (Menu shortcuts also route through EditCommandBridge for the same case.)
                if EditCommandBridge.isTextInput(self.window?.firstResponder) {
                    return event
                }

                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods.contains(.command),
                   event.keyCode == 51 || event.keyCode == 117 {
                    self.onDelete?()
                    return nil
                }
                if mods.isEmpty || mods == [.function],
                   event.keyCode == 51 || event.keyCode == 117 {
                    self.onDelete?()
                    return nil
                }

                // Clipboard shortcuts (⌘C/X/V/A) are owned by Edit menu → EditCommandBridge.
                return event
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
