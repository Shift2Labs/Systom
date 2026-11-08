import AppKit
import SwiftUI

struct FileListView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences

    var onNewFile: () -> Void
    var onNewFolder: () -> Void
    var onError: (String) -> Void

    @State private var selection: Set<URL> = []
    @State private var pendingMove: PendingMove?

    private var nodes: [FileNode] {
        let raw = store.children(of: navigation.currentURL, hideHidden: navigation.hideHidden)
        return FileSort.sorted(raw, by: preferences.sortColumn, ascending: preferences.sortAscending)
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
                ContentUnavailableView(
                    "Cannot read folder",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                HSplitView {
                    tablePane
                        .frame(minWidth: 320)

                    if preferences.showPreviewPanel {
                        PreviewPanel(url: previewURL)
                            .frame(minWidth: 220, idealWidth: 320)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            store.loadChildren(of: navigation.currentURL)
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
            store.loadChildren(of: newValue)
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
        .alert(
            "Move items?",
            isPresented: Binding(
                get: { pendingMove != nil },
                set: { if !$0 { pendingMove = nil } }
            )
        ) {
            Button("Move", role: .none) {
                if let pending = pendingMove {
                    performMove(pending.sources, to: pending.destination)
                }
                pendingMove = nil
            }
            Button("Move and Don’t Ask") {
                preferences.confirmBeforeMove = false
                if let pending = pendingMove {
                    performMove(pending.sources, to: pending.destination)
                }
                pendingMove = nil
            }
            Button("Cancel", role: .cancel) {
                pendingMove = nil
            }
        } message: {
            if let pending = pendingMove {
                Text(moveMessage(pending))
            }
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
                onPaste: paste,
                onDelete: { delete(Array(selection)) },
                onSelectAll: selectAll
            )
        )
    }

    private var tablePane: some View {
        FileTableView(
            nodes: nodes,
            selection: $selection,
            sortColumn: preferences.sortColumn,
            sortAscending: preferences.sortAscending,
            onActivate: { url in
                navigation.openSelectionOrURL(url)
            },
            onSort: { column in
                preferences.toggleSort(column: column)
            },
            onMoveRequest: requestMove,
            contextActions: FileContextActions(
                currentDirectory: navigation.currentURL,
                launchers: launchers.launchers,
                canPaste: !clipboard.isEmpty,
                cutURLs: clipboard.cutURLs,
                onNewFile: onNewFile,
                onNewFolder: onNewFolder,
                onCut: { urls in clipboard.cut(urls) },
                onCopy: { urls in clipboard.copy(urls) },
                onPaste: paste,
                onDelete: delete,
                onOpen: { url in navigation.openSelectionOrURL(url) },
                onCopyPath: { urls in
                    let text = urls.map(\.path).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                },
                onRunLauncher: { launcher, target in
                    launchers.run(launcher, at: target)
                }
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct PendingMove {
        var sources: [URL]
        var destination: URL
    }

    private func moveMessage(_ pending: PendingMove) -> String {
        let count = pending.sources.count
        let names = pending.sources.prefix(3).map(\.lastPathComponent).joined(separator: ", ")
        let more = count > 3 ? " and \(count - 3) more" : ""
        return "Move \(names)\(more) to “\(pending.destination.lastPathComponent)”?"
    }

    private func requestMove(_ sources: [URL], _ destination: URL) {
        let filtered = sources.filter {
            $0.standardizedFileURL.deletingLastPathComponent() != destination.standardizedFileURL
                && $0.standardizedFileURL != destination.standardizedFileURL
        }
        guard !filtered.isEmpty else { return }

        if preferences.confirmBeforeMove {
            pendingMove = PendingMove(sources: filtered, destination: destination)
        } else {
            performMove(filtered, to: destination)
        }
    }

    private func performMove(_ sources: [URL], to destination: URL) {
        do {
            let moved = try FileOps.moveItems(sources, to: destination)
            store.invalidate(navigation.currentURL)
            store.invalidate(destination)
            for source in sources {
                store.invalidate(source.deletingLastPathComponent())
            }
            store.refresh(navigation.currentURL)
            store.refresh(destination)
            selection = Set(moved.filter { $0.deletingLastPathComponent() == navigation.currentURL })
            // If moved out of current folder, clear selection of gone items
            selection = selection.intersection(Set(nodes.map(\.url))).union(
                Set(moved.filter { $0.deletingLastPathComponent().standardizedFileURL == navigation.currentURL.standardizedFileURL })
            )
            navigation.selectedURLs = selection
        } catch {
            onError(error.localizedDescription)
        }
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
        editBridge.onPaste = paste
        editBridge.onDelete = { delete(Array(selection)) }
        editBridge.onSelectAll = selectAll
    }

    private func refreshEditCommandState() {
        let hasSelection = !selection.isEmpty
        editBridge.update(
            canCut: hasSelection,
            canCopy: hasSelection,
            canPaste: !clipboard.isEmpty,
            canDelete: hasSelection,
            canSelectAll: !nodes.isEmpty
        )
        wireEditCommands()
    }

    private func selectAll() {
        selection = Set(nodes.map(\.url))
        navigation.selectedURLs = selection
    }

    private func paste() {
        guard let mode = clipboard.mode, !clipboard.urls.isEmpty else { return }
        do {
            let created: [URL]
            switch mode {
            case .copy:
                created = try FileOps.copyItems(clipboard.urls, to: navigation.currentURL)
            case .cut:
                created = try FileOps.cutPasteItems(clipboard.urls, to: navigation.currentURL)
                clipboard.clear()
                store.invalidateAll()
            }
            store.refresh(navigation.currentURL)
            selection = Set(created)
            navigation.selectedURLs = Set(created)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func delete(_ urls: [URL]) {
        let targets = urls.isEmpty ? Array(selection) : urls
        guard !targets.isEmpty else { return }
        do {
            try FileOps.moveToTrash(targets)
            if clipboard.mode == .cut {
                let remaining = clipboard.urls.filter { !targets.contains($0) }
                if remaining.isEmpty { clipboard.clear() }
            }
            selection.subtract(targets)
            navigation.selectedURLs = selection
            store.refresh(navigation.currentURL)
            store.invalidateAll()
            store.refresh(navigation.currentURL)
        } catch {
            onError(error.localizedDescription)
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
                // Let text editing / preview selection handle clipboard shortcuts.
                if self.window?.firstResponder is NSTextView
                    || self.window?.firstResponder is NSTextField
                    || self.window?.firstResponder is NSText {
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

                guard mods.contains(.command) else { return event }
                switch event.charactersIgnoringModifiers {
                case "c":
                    self.onCopy?(); return nil
                case "x":
                    self.onCut?(); return nil
                case "v":
                    self.onPaste?(); return nil
                case "a":
                    self.onSelectAll?(); return nil
                default:
                    return event
                }
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
