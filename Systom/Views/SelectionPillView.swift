import SwiftUI
import UniformTypeIdentifiers

/// Bottom-right floating selection pill for multi-path staging.
struct SelectionPillView: View {
    @ObservedObject var selection: SelectionStore
    @ObservedObject var launchers: LauncherStore
    @ObservedObject var preferences: AppPreferences
    var openWith: OpenWithCoordinator
    var onError: (String) -> Void

    @State private var isExpanded = false
    @State private var isDropTargeted = false

    var body: some View {
        if !selection.isEmpty {
            VStack(alignment: .trailing, spacing: 0) {
                if isExpanded {
                    expandedCard
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                pillButton
            }
            .padding(.trailing, 16)
            .padding(.bottom, 16)
            .animation(.easeOut(duration: 0.18), value: isExpanded)
            .animation(.easeOut(duration: 0.15), value: selection.count)
        }
    }

    private var pillButton: some View {
        Button {
            withAnimation { isExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "tray.full")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(selection.count) staged")
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                Capsule(style: .continuous)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.35) : Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            }
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help("Staged selection — click to manage")
        .onHover { hovering in
            if hovering { isExpanded = true }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                selection.add(urls)
                if !urls.isEmpty { isExpanded = true }
            }
            return true
        }
    }

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Selection")
                    .font(.headline)
                Spacer()
                Button("Clear All") {
                    selection.clear()
                    isExpanded = false
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(selection.staged.enumerated()), id: \.element) { index, url in
                        stagedRow(url: url, index: index)
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 220)

            Divider()

            openWithBar
                .padding(10)
        }
        .frame(width: 340)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
        .padding(.bottom, 8)
    }

    private func stagedRow(url: URL, index: Int) -> some View {
        let isPrimary = selection.isPrimaryDirectory(url)
        return HStack(spacing: 6) {
            Image(systemName: isDirectory(url) ? "folder" : "doc")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(url.lastPathComponent)
                        .lineLimit(1)
                    if isPrimary {
                        Text("Primary cwd")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                    }
                }
                Text(url.path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Button {
                selection.moveUp(at: index)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .help("Move up")

            Button {
                selection.moveDown(at: index)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .disabled(index >= selection.count - 1)
            .help("Move down")

            Button {
                selection.remove(at: index)
                if selection.isEmpty { isExpanded = false }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Remove")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var openWithBar: some View {
        HStack {
            Menu {
                let items = OpenWithMenuItem.menuItems(
                    launchers: launchers.launchers,
                    isDirectory: true,
                    includeHarnesses: true
                )
                ForEach(items) { item in
                    Button(item.title) {
                        runOpenWith(item.target)
                    }
                }
            } label: {
                Label("Open With", systemImage: "hammer")
            }
            .menuStyle(.borderlessButton)
            Spacer()
        }
    }

    private func runOpenWith(_ target: LaunchTarget) {
        do {
            let urls = selection.directoryURLs.isEmpty ? selection.staged : selection.directoryURLs
            _ = try openWith.launch(
                target: target,
                urls: urls,
                preferences: preferences,
                launcherStore: launchers
            )
            selection.clear()
            isExpanded = false
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
