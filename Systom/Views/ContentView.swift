import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var navigation = NavigationState()
    @StateObject private var store = DirectoryStore()
    @StateObject private var launchers = LauncherStore()
    @StateObject private var clipboard = ClipboardStore()
    @StateObject private var preferences = AppPreferences.shared
    @StateObject private var moveCoordinator = FileMoveCoordinator()
    @StateObject private var selectionStore = SelectionStore()
    @ObservedObject private var openWithHistory = OpenWithHistoryStore.shared
    @ObservedObject private var openWith = OpenWithCoordinator.shared

    @State private var showNewFolder = false
    @State private var showNewFile = false
    @State private var showSettings = false
    @State private var settingsInitialTab: SettingsTab = .openWith
    @State private var fileOpError: String?
    @State private var pathCopiedFlash = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    /// Tree re-roots under Home when browsing there; otherwise under `/` so
    /// Favorites like Applications / Root stay expandable.
    private var treeRoot: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let current = navigation.currentURL.standardizedFileURL
        if current.path == home.path || current.path.hasPrefix(home.path + "/") {
            return home
        }
        return URL(fileURLWithPath: "/")
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                navigation: navigation,
                preferences: preferences,
                moveCoordinator: moveCoordinator,
                onPerformMove: performMove
            )
            .zoomPane(.tree)
            .navigationSplitViewColumnWidth(min: 140, ideal: 180, max: 260)
        } content: {
            DirectoryTreeView(
                store: store,
                navigation: navigation,
                preferences: preferences,
                moveCoordinator: moveCoordinator,
                clipboard: clipboard,
                launchers: launchers,
                selectionStore: selectionStore,
                rootURL: treeRoot,
                onNewFile: { showNewFile = true },
                onNewFolder: { showNewFolder = true },
                onError: { fileOpError = $0 },
                onPerformMove: performMove
            )
            .id(treeRoot.path)
            .zoomPane(.tree)
            .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            // Status bar lives in this VStack (not safeAreaInset) so the AppKit
            // file table is laid out above it and can scroll the last rows into view.
            VStack(spacing: 0) {
                LocationBar(navigation: navigation) {
                    store.refresh(navigation.currentURL)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                FileListView(
                    store: store,
                    navigation: navigation,
                    clipboard: clipboard,
                    launchers: launchers,
                    preferences: preferences,
                    moveCoordinator: moveCoordinator,
                    selectionStore: selectionStore,
                    onNewFile: { showNewFile = true },
                    onNewFolder: { showNewFolder = true },
                    onError: { fileOpError = $0 },
                    onPerformMove: performMove
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                statusBar
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottomTrailing) {
                SelectionPillView(
                    selection: selectionStore,
                    launchers: launchers,
                    preferences: preferences,
                    openWith: openWith,
                    onError: { fileOpError = $0 }
                )
            }
        }
        .background(ZoomGestureMonitor())
        .overlay(alignment: .center) {
            ZoomHUDView()
                .allowsHitTesting(false)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    navigation.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!navigation.canGoBack)
                .help("Back")

                Button {
                    navigation.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!navigation.canGoForward)
                .help("Forward")

                Button {
                    navigation.goUp()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .help("Enclosing folder")
                .keyboardShortcut(.upArrow, modifiers: .command)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    showNewFile = true
                } label: {
                    Label("New File", systemImage: "doc.badge.plus")
                }
                .help("New File")
                .keyboardShortcut("n", modifiers: [.command])

                Button {
                    showNewFolder = true
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                .help("New Folder")
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button {
                    store.refresh(navigation.currentURL)
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh")

                Toggle(isOn: $navigation.hideHidden) {
                    Label(
                        navigation.hideHidden ? "Show Hidden" : "Hide Hidden",
                        systemImage: navigation.hideHidden ? "eye.slash" : "eye"
                    )
                }
                .toggleStyle(.button)
                .help(navigation.hideHidden ? "Show hidden files" : "Hide hidden files")

                Toggle(isOn: $preferences.showPreviewPanel) {
                    Label("Preview", systemImage: "sidebar.right")
                }
                .toggleStyle(.button)
                .help("Show or hide the preview panel")

                Toggle(isOn: $preferences.showViewFilterBar) {
                    Label("View & Filter", systemImage: "line.3.horizontal.decrease.circle")
                }
                .toggleStyle(.button)
                .help("Show or hide the List/Icons and filter bar")

                Menu {
                    ForEach(
                        OpenWithMenuItem.menuItems(
                            launchers: launchers.launchers,
                            isDirectory: true,
                            includeHarnesses: true
                        )
                    ) { item in
                        Button(item.title) {
                            runOpenWith(item.target, urls: [navigation.targetDirectoryForActions])
                        }
                    }
                    Divider()
                    Button("Edit Launchers…") {
                        settingsInitialTab = .openWith
                        showSettings = true
                    }
                } label: {
                    Label("Open Here", systemImage: "hammer")
                }
                .help("Open Here (directory)")

                OpenWithHistoryToolbarButton(
                    history: openWithHistory,
                    launchers: launchers,
                    preferences: preferences,
                    selection: selectionStore,
                    openWith: openWith,
                    onError: { fileOpError = $0 }
                )

                Button {
                    settingsInitialTab = .openWith
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings")
            }
        }
        .sheet(isPresented: $showNewFolder) {
            NewFolderSheet(navigation: navigation, store: store, isPresented: $showNewFolder)
        }
        .sheet(isPresented: $showNewFile) {
            NewFileSheet(navigation: navigation, store: store, isPresented: $showNewFile)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(
                preferences: preferences,
                launchers: launchers,
                initialTab: settingsInitialTab
            )
        }
        .alert(
            "Launcher error",
            isPresented: Binding(
                get: { launchers.lastError != nil || openWith.lastError != nil },
                set: {
                    if !$0 {
                        launchers.lastError = nil
                        openWith.lastError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                launchers.lastError = nil
                openWith.lastError = nil
            }
        } message: {
            Text(launchers.lastError ?? openWith.lastError ?? "")
        }
        .alert(
            "File operation failed",
            isPresented: Binding(
                get: { fileOpError != nil },
                set: { if !$0 { fileOpError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { fileOpError = nil }
        } message: {
            Text(fileOpError ?? "")
        }
        .alert(
            "Move items?",
            isPresented: Binding(
                get: { moveCoordinator.pending != nil },
                set: { if !$0 { moveCoordinator.pending = nil } }
            )
        ) {
            Button("Move", role: .none) {
                if let pending = moveCoordinator.pending {
                    performMove(pending.sources, to: pending.destination)
                }
                moveCoordinator.pending = nil
            }
            Button("Move and Don’t Ask") {
                preferences.confirmBeforeMove = false
                if let pending = moveCoordinator.pending {
                    performMove(pending.sources, to: pending.destination)
                }
                moveCoordinator.pending = nil
            }
            Button("Cancel", role: .cancel) {
                moveCoordinator.pending = nil
            }
        } message: {
            Text(moveCoordinator.confirmMessage())
        }
        .onAppear {
            store.setPrimaryWatchedURL(navigation.currentURL)
            store.loadChildren(of: treeRoot)
            openWithHistory.retentionDays = preferences.openWithHistoryRetentionDays
            openWithHistory.maxUnpinnedEntries = preferences.openWithHistoryMaxUnpinned
        }
        .onChange(of: navigation.currentURL) { _, newValue in
            store.setPrimaryWatchedURL(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomGoUp)) { _ in
            navigation.goUp()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomGoBack)) { _ in
            navigation.goBack()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomGoForward)) { _ in
            navigation.goForward()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomToggleHidden)) { _ in
            navigation.hideHidden.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomTogglePreview)) { _ in
            preferences.showPreviewPanel.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomToggleViewFilterBar)) { _ in
            preferences.showViewFilterBar.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomOpenSettings)) { _ in
            settingsInitialTab = .openWith
            showSettings = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomAddToSelection)) { _ in
            addCurrentSelectionToStaging()
        }
    }

    private func runOpenWith(_ target: LaunchTarget, urls: [URL]) {
        do {
            _ = try openWith.launch(
                target: target,
                urls: urls,
                preferences: preferences,
                launcherStore: launchers
            )
        } catch {
            fileOpError = error.localizedDescription
        }
    }

    private func addCurrentSelectionToStaging() {
        let urls: [URL]
        if navigation.selectedURLs.isEmpty {
            urls = [navigation.currentURL]
        } else {
            urls = Array(navigation.selectedURLs).sorted { $0.path < $1.path }
        }
        selectionStore.add(urls)
    }

    private func performMove(_ sources: [URL], to destination: URL) {
        do {
            let moved = try FileOps.moveItems(sources, to: destination)
            FileUndoStack.shared.recordMove(moved)
            store.noteMoved(
                sources: sources,
                to: destination,
                alsoRefresh: navigation.currentURL
            )
            let current = navigation.currentURL.standardizedFileURL
            navigation.selectedURLs = Set(
                moved
                    .map(\.to)
                    .filter { $0.deletingLastPathComponent().standardizedFileURL == current }
            )
        } catch {
            fileOpError = error.localizedDescription
        }
    }

    private var statusPath: String {
        if navigation.selectedURLs.count == 1, let url = navigation.selectedURLs.first {
            if let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) {
                return "\(url.path) → \(dest)"
            }
            return url.path
        }
        if navigation.selectedURLs.count > 1 {
            // Prefer a stable representative path when multi-selecting.
            return navigation.selectedURLs.sorted { $0.path < $1.path }.first?.path
                ?? navigation.currentURL.path
        }
        return navigation.currentURL.path
    }

    private var statusBar: some View {
        let nodes = store.children(of: navigation.currentURL, hideHidden: navigation.hideHidden)
        let dirs = nodes.filter(\.isDirectory).count
        let files = nodes.count - dirs
        return HStack(spacing: 12) {
            Text("\(nodes.count) items")
            Text("·")
            Text("\(dirs) folders, \(files) files")
            if !navigation.selectedURLs.isEmpty {
                Text("·")
                Text("\(navigation.selectedURLs.count) selected")
            }
            if clipboard.mode == .cut, !clipboard.urls.isEmpty {
                Text("·")
                Text("Cut \(clipboard.urls.count)")
                    .foregroundStyle(.orange)
            } else if clipboard.mode == .copy, !clipboard.urls.isEmpty {
                Text("·")
                Text("Copied \(clipboard.urls.count)")
                    .foregroundStyle(.secondary)
            }
            if pathCopiedFlash {
                Text("·")
                Text("Path copied")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if store.isLoading(navigation.currentURL) {
                ProgressView()
                    .controlSize(.small)
            }
            Button {
                let path = statusPath
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
                pathCopiedFlash = true
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    pathCopiedFlash = false
                }
            } label: {
                Text(statusPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy path")
        }
        .font(.system(size: 11))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

#Preview {
    ContentView()
        .frame(width: 1100, height: 700)
}
