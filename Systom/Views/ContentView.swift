import SwiftUI

struct ContentView: View {
    @StateObject private var navigation = NavigationState()
    @StateObject private var store = DirectoryStore()
    @StateObject private var launchers = LauncherStore()

    @State private var showNewFolder = false
    @State private var showLauncherSettings = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    private var treeRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(navigation: navigation)
                .navigationSplitViewColumnWidth(min: 140, ideal: 180, max: 260)
        } content: {
            DirectoryTreeView(store: store, navigation: navigation, rootURL: treeRoot)
                .navigationSplitViewColumnWidth(min: 160, ideal: 220, max: 360)
        } detail: {
            VStack(spacing: 0) {
                LocationBar(navigation: navigation) {
                    store.loadChildren(of: navigation.currentURL)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                FileListView(store: store, navigation: navigation)
            }
            .background(Color(nsColor: .windowBackgroundColor))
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

                Menu {
                    ForEach(launchers.launchers) { launcher in
                        Button(launcher.title) {
                            launchers.run(launcher, at: navigation.targetDirectoryForActions)
                        }
                    }
                    Divider()
                    Button("Edit Launchers…") {
                        showLauncherSettings = true
                    }
                } label: {
                    Label("Open Here", systemImage: "hammer")
                }
                .help("Open Here")
            }
        }
        .safeAreaInset(edge: .bottom) {
            statusBar
        }
        .sheet(isPresented: $showNewFolder) {
            NewFolderSheet(navigation: navigation, store: store, isPresented: $showNewFolder)
        }
        .sheet(isPresented: $showLauncherSettings) {
            LauncherSettingsView(store: launchers)
        }
        .alert(
            "Launcher error",
            isPresented: Binding(
                get: { launchers.lastError != nil },
                set: { if !$0 { launchers.lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { launchers.lastError = nil }
        } message: {
            Text(launchers.lastError ?? "")
        }
        .onAppear {
            store.loadChildren(of: navigation.currentURL)
            store.loadChildren(of: treeRoot)
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomGoUp)) { _ in
            navigation.goUp()
        }
        .onReceive(NotificationCenter.default.publisher(for: .systomToggleHidden)) { _ in
            navigation.hideHidden.toggle()
        }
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
            Spacer()
            if store.isLoading(navigation.currentURL) {
                ProgressView()
                    .controlSize(.small)
            }
            Text(navigation.currentURL.path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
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
