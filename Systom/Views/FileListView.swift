import AppKit
import SwiftUI

struct FileListView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator

    var onNewFile: () -> Void
    var onNewFolder: () -> Void
    var onError: (String) -> Void
    var onPerformMove: ([URL], URL) -> Void

    @State private var selection: Set<URL> = []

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
                onRename: rename,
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
                store.refresh(navigation.currentURL)
            case .cut:
                let sources = clipboard.urls
                created = try FileOps.cutPasteItems(sources, to: navigation.currentURL)
                clipboard.clear()
                store.noteMoved(
                    sources: sources,
                    to: navigation.currentURL,
                    alsoRefresh: navigation.currentURL
                )
            }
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
                clipboard.remove(urls: targets)
            }
            let gone = Set(targets.map { $0.standardizedFileURL })
            selection = Set(selection.filter { !gone.contains($0.standardizedFileURL) })
            navigation.selectedURLs = selection
            store.removeNodes(targets)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func rename(_ url: URL, to newName: String) {
        do {
            let newURL = try FileOps.renameItem(at: url, to: newName)
            store.noteRenamed(from: url, to: newURL)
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
