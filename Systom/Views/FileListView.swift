import SwiftUI

struct FileListView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState

    private var nodes: [FileNode] {
        store.children(of: navigation.currentURL, hideHidden: navigation.hideHidden)
    }

    var body: some View {
        VStack(spacing: 0) {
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
                Table(nodes, selection: $navigation.selectedURLs) {
                    TableColumn("Name") { node in
                        HStack(spacing: 6) {
                            Image(systemName: node.isDirectory ? "folder.fill" : "doc")
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            Text(node.name)
                                .foregroundStyle(node.isHidden ? .secondary : .primary)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            navigation.openSelectionOrURL(node.url)
                        }
                    }
                    .width(min: 180, ideal: 320)

                    TableColumn("Size") { node in
                        Text(sizeString(node))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 70, ideal: 90)

                    TableColumn("Modified") { node in
                        Text(dateString(node.modified))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 140, ideal: 160)
                }
                .onKeyPress(.return) {
                    openPrimarySelection()
                    return .handled
                }
            }
        }
        .onAppear {
            store.loadChildren(of: navigation.currentURL)
        }
        .onChange(of: navigation.currentURL) { _, newValue in
            store.loadChildren(of: newValue)
        }
        .onChange(of: navigation.hideHidden) { _, _ in
            // Display filter only; cache already has hidden entries.
        }
    }

    private func openPrimarySelection() {
        guard let url = navigation.selectedURLs.first else { return }
        navigation.openSelectionOrURL(url)
    }

    private func sizeString(_ node: FileNode) -> String {
        guard let size = node.size else { return node.isDirectory ? "—" : "" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private func dateString(_ date: Date?) -> String {
        guard let date else { return "" }
        return Self.dateFormatter.string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}
