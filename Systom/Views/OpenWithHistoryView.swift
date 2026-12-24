import SwiftUI

/// Toolbar popover for Open With History (pinned + recent).
struct OpenWithHistoryView: View {
    @ObservedObject var history: OpenWithHistoryStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var selection: SelectionStore
    var openWith: OpenWithCoordinator
    var onError: (String) -> Void
    var onDismiss: () -> Void

    @State private var renamingID: UUID?
    @State private var renameText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Open With History")
                    .font(.headline)
                Spacer()
                Button("Clear Recent") {
                    history.clearRecent()
                }
                .disabled(history.recent.isEmpty)
                .buttonStyle(.borderless)
            }
            .padding(12)

            Divider()

            if history.entries.isEmpty {
                Text("No launches yet. Use Open With on a folder or the selection pill.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                List {
                    if !history.pinned.isEmpty {
                        Section("Pinned") {
                            ForEach(history.pinned) { entry in
                                historyRow(entry)
                            }
                        }
                    }
                    if !history.recent.isEmpty {
                        Section("Recent") {
                            ForEach(history.recent) { entry in
                                historyRow(entry)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .frame(minHeight: 200, maxHeight: 360)
            }
        }
        .frame(width: 420)
    }

    @ViewBuilder
    private func historyRow(_ entry: OpenWithHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if entry.hasMissingPaths {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("Some paths are missing")
                }
                if renamingID == entry.id {
                    TextField("Name", text: $renameText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            history.rename(id: entry.id, customName: renameText)
                            renamingID = nil
                        }
                    Button("Save") {
                        history.rename(id: entry.id, customName: renameText)
                        renamingID = nil
                    }
                    .buttonStyle(.borderless)
                    Button("Cancel") { renamingID = nil }
                        .buttonStyle(.borderless)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.displayTitle)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                        Text(entry.target.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(entry.paths.prefix(2).joined(separator: "\n")
                            + (entry.paths.count > 2 ? "\n…" : ""))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 4)
                    Button {
                        relaunch(entry, target: entry.target)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Relaunch")
                    .disabled(entry.existingURLs().isEmpty)

                    Menu {
                        Button(entry.isPinned ? "Unpin" : "Pin") {
                            history.setPinned(id: entry.id, pinned: !entry.isPinned)
                        }
                        Button("Rename…") {
                            renamingID = entry.id
                            renameText = entry.customName ?? entry.displayTitle
                        }
                        Button("Load into Selection") {
                            selection.replace(with: entry.existingURLs())
                            onDismiss()
                        }
                        .disabled(entry.existingURLs().isEmpty)

                        Menu("Open with different target…") {
                            let items = OpenWithMenuItem.menuItems(
                                launchers: launchers.launchers,
                                isDirectory: true,
                                includeHarnesses: true
                            )
                            ForEach(items) { item in
                                Button(item.title) {
                                    relaunch(entry, target: item.target)
                                }
                            }
                        }
                        Divider()
                        Button("Remove", role: .destructive) {
                            history.remove(id: entry.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 24)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func relaunch(_ entry: OpenWithHistoryEntry, target: LaunchTarget) {
        let urls = entry.existingURLs()
        guard !urls.isEmpty else {
            onError("All paths for this history entry are missing.")
            return
        }
        if entry.hasMissingPaths {
            // Soft warn via relaunch with survivors — indicator already shown.
        }
        do {
            _ = try openWith.launch(
                target: target,
                urls: urls,
                preferences: preferences,
                launcherStore: launchers
            )
            onDismiss()
        } catch {
            onError(error.localizedDescription)
        }
    }
}

/// Compact toolbar control that presents `OpenWithHistoryView`.
struct OpenWithHistoryToolbarButton: View {
    @ObservedObject var history: OpenWithHistoryStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var selection: SelectionStore
    var openWith: OpenWithCoordinator
    var onError: (String) -> Void

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("Open With History", systemImage: "clock.arrow.circlepath")
        }
        .help("Open With History")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            OpenWithHistoryView(
                history: history,
                launchers: launchers,
                preferences: preferences,
                selection: selection,
                openWith: openWith,
                onError: onError,
                onDismiss: { isPresented = false }
            )
        }
    }
}
