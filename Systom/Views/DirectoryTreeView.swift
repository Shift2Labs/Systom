import SwiftUI
import UniformTypeIdentifiers

struct DirectoryTreeView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    let rootURL: URL
    var onPerformMove: ([URL], URL) -> Void

    var body: some View {
        List {
            TreeNodeRow(
                url: rootURL,
                name: rootLabel(rootURL),
                store: store,
                navigation: navigation,
                preferences: preferences,
                moveCoordinator: moveCoordinator,
                onPerformMove: onPerformMove,
                depth: 0
            )
        }
        .listStyle(.sidebar)
        .onAppear {
            store.loadChildren(of: rootURL)
            store.setExpanded(rootURL, true)
            expandToward(navigation.currentURL)
        }
        .onChange(of: navigation.currentURL) { _, newValue in
            store.loadChildren(of: newValue)
            expandToward(newValue)
        }
        .onChange(of: rootURL) { _, newRoot in
            store.loadChildren(of: newRoot)
            store.setExpanded(newRoot, true)
            expandToward(navigation.currentURL)
        }
    }

    private func rootLabel(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        if url.standardizedFileURL == home { return "Home" }
        if url.path == "/" { return "Macintosh HD" }
        return url.lastPathComponent
    }

    private func expandToward(_ url: URL) {
        var partial = rootURL
        store.setExpanded(partial, true)
        store.loadChildren(of: partial)

        let rootPath = rootURL.standardizedFileURL.path
        let targetPath = url.standardizedFileURL.path
        guard targetPath.hasPrefix(rootPath) else { return }

        let relative = String(targetPath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !relative.isEmpty else { return }

        for component in relative.split(separator: "/") {
            partial = partial.appendingPathComponent(String(component))
            store.setExpanded(partial, true)
            store.loadChildren(of: partial)
        }
    }
}

private struct TreeNodeRow: View {
    let url: URL
    let name: String
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    var onPerformMove: ([URL], URL) -> Void
    let depth: Int

    @State private var isDropTargeted = false

    private var isHidden: Bool {
        name.hasPrefix(".")
    }

    private var isCurrent: Bool {
        navigation.currentURL.standardizedFileURL == url.standardizedFileURL
    }

    private var children: [FileNode] {
        store.children(of: url, hideHidden: navigation.hideHidden).filter(\.isDirectory)
    }

    private var isExpanded: Binding<Bool> {
        Binding(
            get: { store.isExpanded(url) },
            set: { store.setExpanded(url, $0) }
        )
    }

    var body: some View {
        DisclosureGroup(isExpanded: isExpanded) {
            ForEach(children) { child in
                TreeNodeRow(
                    url: child.url,
                    name: child.name,
                    store: store,
                    navigation: navigation,
                    preferences: preferences,
                    moveCoordinator: moveCoordinator,
                    onPerformMove: onPerformMove,
                    depth: depth + 1
                )
            }
        } label: {
            Button {
                navigation.navigate(to: url)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 11))
                        .accessibilityHidden(true)
                    Text(name)
                        .font(.system(size: 12))
                        .foregroundStyle(isHidden ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue(isCurrent ? "selected" : "")
            .accessibilityHint("Go to folder")
            .accessibilityAddTraits(isCurrent ? [.isSelected, .isButton] : .isButton)
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        isDropTargeted
                            ? Color.accentColor.opacity(0.28)
                            : (isCurrent ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                Task { @MainActor in
                    let urls = await FileDrop.loadURLs(from: providers)
                    guard !urls.isEmpty else { return }
                    moveCoordinator.requestMove(
                        urls,
                        to: url,
                        confirmBeforeMove: preferences.confirmBeforeMove,
                        perform: onPerformMove
                    )
                }
                return true
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear {
            if depth == 0 {
                store.setExpanded(url, true)
            } else if url.path != "/",
                      navigation.currentURL.path.hasPrefix(url.path),
                      navigation.currentURL != url {
                store.setExpanded(url, true)
            }
        }
    }
}
