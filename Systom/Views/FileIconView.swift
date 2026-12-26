import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Icon-grid alternate to the detail list. Shares selection + context actions with `FileTableView`.
struct FileIconView: View {
    var nodes: [FileNode]
    @Binding var selection: Set<URL>
    var listZoom: Double = ZoomLogic.default
    var onActivate: (URL) -> Void
    var onMoveRequest: ([URL], URL) -> Void
    var contextActions: FileContextActions

    @State private var renamingURL: URL?
    @State private var renameText: String = ""
    @State private var pendingRenameURL: URL?
    @State private var pendingRenameWorkItem: DispatchWorkItem?
    @FocusState private var renameFieldFocused: Bool

    private var metrics: ZoomLogic.IconMetrics {
        ZoomLogic.IconMetrics.at(listZoom)
    }

    private var columns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: metrics.columnMin, maximum: metrics.columnMax),
                spacing: metrics.gridSpacing,
                alignment: .top
            ),
        ]
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: metrics.gridSpacing) {
                ForEach(nodes) { node in
                    iconCell(node)
                }
            }
            .padding(metrics.gridSpacing)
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
            FileItemContextMenu.emptyBackgroundMenu(actions: contextActions)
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

    private func iconCell(_ node: FileNode) -> some View {
        let isSelected = selection.contains(node.url)
        let isCut = contextActions.cutURLs.contains(node.url)
        let isRenaming = renamingURL == node.url

        let metrics = self.metrics
        return VStack(spacing: metrics.stackSpacing) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: symbolName(for: node))
                    .font(.system(size: metrics.symbolSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isCut ? .tertiary : .secondary)
                    .frame(width: metrics.symbolFrameWidth, height: metrics.symbolFrameHeight)

                if let badge = node.cloudDownloadState.badgeSystemImage {
                    Image(systemName: badge)
                        .font(.system(size: metrics.badgeSize, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(2)
                }
            }

            if isRenaming {
                TextField("", text: $renameText)
                    .font(.system(size: metrics.labelSize))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .focused($renameFieldFocused)
                    .frame(maxWidth: metrics.labelMaxWidth)
                    .onSubmit { commitRename(save: true) }
                    .onExitCommand { commitRename(save: false) }
            } else {
                Text(node.name)
                    .font(.system(size: metrics.labelSize))
                    .foregroundStyle(
                        isCut ? Color.secondary.opacity(0.55)
                            : (node.isHidden ? Color.secondary : Color.primary)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: metrics.labelMaxWidth)
            }
        }
        .padding(metrics.cellPadding)
        .frame(width: metrics.cellWidth, height: metrics.cellHeight)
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
            let targets: [URL] = {
                if selection.contains(node.url) {
                    return selection.sorted { $0.path < $1.path }
                }
                return [node.url]
            }()
            FileItemContextMenu.itemMenu(
                selection: FileContextMenuSelection(
                    targets: targets,
                    openURL: node.url,
                    isDirectory: node.isDirectory,
                    containerDirectory: contextActions.currentDirectory
                ),
                actions: contextActions,
                onRequestRename: {
                    beginRenameFromMenu(for: node)
                }
            )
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
