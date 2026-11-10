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
    }

    @ViewBuilder
    private var emptyBackgroundMenu: some View {
        Button("New File") { contextActions.onNewFile() }
        Button("New Folder") { contextActions.onNewFolder() }
        Divider()
        Button("Paste") { contextActions.onPaste() }
            .disabled(!contextActions.canPaste)
        if !contextActions.launchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(contextActions.launchers) { launcher in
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
            selection = [node.url]
            onActivate(node.url)
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                if NSEvent.modifierFlags.contains(.command) {
                    if selection.contains(node.url) {
                        selection.remove(node.url)
                    } else {
                        selection.insert(node.url)
                    }
                } else if NSEvent.modifierFlags.contains(.shift), let anchor = selection.first {
                    // Simple range select by current sort order indices.
                    if let a = nodes.firstIndex(where: { $0.url == anchor }),
                       let b = nodes.firstIndex(where: { $0.url == node.url }) {
                        let range = nodes[min(a, b)...max(a, b)].map(\.url)
                        selection = Set(range)
                    } else {
                        selection = [node.url]
                    }
                } else {
                    selection = [node.url]
                }
            }
        )
        .onDrag {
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

        if !contextActions.launchers.isEmpty {
            Divider()
            Menu("Open With") {
                ForEach(contextActions.launchers) { launcher in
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
