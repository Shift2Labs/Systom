import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Icon-grid alternate to the detail list. Shares selection + context actions with `FileTableView`.
struct FileIconView: View {
    var nodes: [FileNode]
    @Binding var selection: Set<URL>
    var onActivate: (URL) -> Void
    var onMoveRequest: ([URL], URL) -> Void
    var contextActions: FileContextActions

    @State private var renamingURL: URL?
    @State private var renameText: String = ""
    @State private var pendingRenameURL: URL?
    @State private var pendingRenameWorkItem: DispatchWorkItem?
    @FocusState private var renameFieldFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 88, maximum: 120), spacing: 12, alignment: .top)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(nodes) { node in
                    iconCell(node)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                guard !urls.isEmpty else { return }
                onMoveRequest(urls, contextActions.currentDirectory)
            }
            return true
        }
        .contextMenu {
            emptyBackgroundMenu
        }
        .onChange(of: selection) { _, newSelection in
            if let renamingURL, !newSelection.contains(renamingURL) || newSelection.count != 1 {
                commitRename(save: false)
            }
            if let pending = pendingRenameURL, !newSelection.contains(pending) {
                cancelPendingRename()
            }
        }
    }

    @ViewBuilder
    private var emptyBackgroundMenu: some View {
        Button("New File") { contextActions.onNewFile() }
        Button("New Folder") { contextActions.onNewFolder() }
        Divider()
        Button("Paste") { contextActions.onPaste() }
            .disabled(!contextActions.canPaste)
        let folderLaunchers = contextActions.launchers.matching(isDirectory: true)
        if !folderLaunchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(folderLaunchers) { launcher in
                    Button(launcher.title) {
                        contextActions.onRunLauncher(launcher, contextActions.currentDirectory)
                    }
                }
            }
        }
    }

    private func iconCell(_ node: FileNode) -> some View {
        let isSelected = selection.contains(node.url)
        let isCut = contextActions.cutURLs.contains(node.url)
        let isRenaming = renamingURL == node.url

        return VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbolName(for: node))
                    .font(.system(size: 36))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isCut ? .tertiary : .secondary)
                    .frame(width: 64, height: 52)

                if let badge = node.cloudDownloadState.badgeSystemImage {
                    Image(systemName: badge)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(2)
                }
            }

            if isRenaming {
                TextField("", text: $renameText)
                    .font(.system(size: 11))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .focused($renameFieldFocused)
                    .frame(maxWidth: 88)
                    .onSubmit { commitRename(save: true) }
                    .onExitCommand { commitRename(save: false) }
            } else {
                Text(node.name)
                    .font(.system(size: 11))
                    .foregroundStyle(
                        isCut ? Color.secondary.opacity(0.55)
                            : (node.isHidden ? Color.secondary : Color.primary)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 88)
            }
        }
        .padding(6)
        .frame(width: 96, height: 100)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
        )
        .contentShape(Rectangle())
        .opacity(isCut ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(node.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
        .onTapGesture(count: 2) {
            cancelPendingRename()
            if renamingURL != nil { commitRename(save: false) }
            selection = [node.url]
            onActivate(node.url)
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                handleSingleTap(on: node)
            }
        )
        .onDrag {
            cancelPendingRename()
            if renamingURL != nil { commitRename(save: false) }
            let urls = selection.contains(node.url) ? Array(selection) : [node.url]
            if !selection.contains(node.url) {
                selection = [node.url]
            }
            return FileDragProvider.itemProvider(for: urls)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard node.isDirectory else { return false }
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                guard !urls.isEmpty else { return }
                onMoveRequest(urls, node.url)
            }
            return true
        }
        .contextMenu {
            itemMenu(for: node)
        }
    }

    private func handleSingleTap(on node: FileNode) {
        if renamingURL != nil, renamingURL != node.url {
            commitRename(save: true)
        }

        let modifiers = NSEvent.modifierFlags
        let alreadySoleSelection =
            selection.count == 1
            && selection.contains(node.url)
            && renamingURL == nil

        if modifiers.contains(.command) {
            cancelPendingRename()
            if selection.contains(node.url) {
                selection.remove(node.url)
            } else {
                selection.insert(node.url)
            }
            return
        }

        if modifiers.contains(.shift), let anchor = selection.first {
            cancelPendingRename()
            if let a = nodes.firstIndex(where: { $0.url == anchor }),
               let b = nodes.firstIndex(where: { $0.url == node.url }) {
                let range = nodes[min(a, b)...max(a, b)].map(\.url)
                selection = Set(range)
            } else {
                selection = [node.url]
            }
            return
        }

        if alreadySoleSelection {
            scheduleRename(for: node)
        } else {
            cancelPendingRename()
            selection = [node.url]
        }
    }

    private func scheduleRename(for node: FileNode) {
        cancelPendingRename()
        pendingRenameURL = node.url
        let work = DispatchWorkItem {
            pendingRenameWorkItem = nil
            pendingRenameURL = nil
            guard selection.count == 1, selection.contains(node.url), renamingURL == nil else { return }
            beginRename(node)
        }
        pendingRenameWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + NSEvent.doubleClickInterval + 0.05,
            execute: work
        )
    }

    private func cancelPendingRename() {
        pendingRenameWorkItem?.cancel()
        pendingRenameWorkItem = nil
        pendingRenameURL = nil
    }

    private func beginRename(_ node: FileNode) {
        renamingURL = node.url
        renameText = node.name
        selection = [node.url]
        // Defer focus so context-menu dismissal doesn't steal it.
        DispatchQueue.main.async {
            renameFieldFocused = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if renamingURL == node.url {
                renameFieldFocused = true
            }
        }
    }

    private func beginRenameFromMenu(for node: FileNode) {
        cancelPendingRename()
        selection = [node.url]
        beginRename(node)
    }

    private func commitRename(save: Bool) {
        guard let url = renamingURL else { return }
        let original = nodes.first(where: { $0.url == url })?.name ?? renameText
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renamingURL = nil
        renameFieldFocused = false

        guard save, !trimmed.isEmpty, trimmed != original else {
            renameText = original
            return
        }
        contextActions.onRename(url, trimmed)
    }

    @ViewBuilder
    private func itemMenu(for node: FileNode) -> some View {
        let targets: [URL] = {
            if selection.contains(node.url) {
                return selection.sorted { $0.path < $1.path }
            }
            return [node.url]
        }()

        Button("Open") {
            selection = [node.url]
            contextActions.onOpen(node.url)
        }
        Button("Rename") {
            beginRenameFromMenu(for: node)
        }
        .disabled(selection.contains(node.url) && selection.count != 1)
        Button("Duplicate") { contextActions.onDuplicate(targets) }
        Button("Get Info") { contextActions.onGetInfo(targets) }

        Menu("Compress") {
            ForEach(ArchiveOps.Format.allCases, id: \.rawValue) { format in
                Button(format.title) {
                    contextActions.onCompress(targets, format)
                }
                .disabled(format == .gzip && targets.count != 1)
            }
        }

        let extractable = targets.filter { ArchiveOps.isArchive($0) }
        Button("Extract Here") { contextActions.onExtract(extractable) }
            .disabled(extractable.isEmpty)

        Divider()
        Button("New File") { contextActions.onNewFile() }
        Button("New Folder") { contextActions.onNewFolder() }
        Divider()
        Button("Cut") { contextActions.onCut(targets) }
        Button("Copy") { contextActions.onCopy(targets) }
        Button("Paste") { contextActions.onPaste() }
            .disabled(!contextActions.canPaste)
        Button("Delete", role: .destructive) { contextActions.onDelete(targets) }
        Divider()
        Button("Copy Path") { contextActions.onCopyPath(targets) }

        let itemLaunchers = contextActions.launchers.matching(isDirectory: node.isDirectory)
        if !itemLaunchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(itemLaunchers) { launcher in
                    Button(launcher.title) {
                        contextActions.onRunLauncher(launcher, targets.first ?? contextActions.currentDirectory)
                    }
                }
            }
        }
    }

    private func symbolName(for node: FileNode) -> String {
        if node.isSymbolicLink { return "link" }
        if node.isDirectory { return "folder.fill" }
        return "doc.fill"
    }
}

enum FileDragProvider {
    static func itemProvider(for urls: [URL]) -> NSItemProvider {
        let provider = NSItemProvider()
        // Prefer the first URL for the primary drag representation.
        if let first = urls.first {
            provider.registerObject(first as NSURL, visibility: .all)
        }
        return provider
    }
}
