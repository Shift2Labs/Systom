import SwiftUI

struct DirectoryTreeView: View {
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    let rootURL: URL

    var body: some View {
        List {
            TreeNodeRow(
                url: rootURL,
                name: rootLabel(rootURL),
                store: store,
                navigation: navigation,
                depth: 0
            )
        }
        .listStyle(.sidebar)
        .onAppear {
            store.loadChildren(of: rootURL)
        }
        .onChange(of: navigation.currentURL) { _, newValue in
            store.loadChildren(of: newValue)
            expandToward(newValue)
        }
    }

    private func rootLabel(_ url: URL) -> String {
        if url.path == "/" { return "/" }
        return url.lastPathComponent
    }

    private func expandToward(_ url: URL) {
        var partial = URL(fileURLWithPath: "/")
        let components = url.pathComponents.filter { $0 != "/" }
        for component in components {
            partial = partial.appendingPathComponent(component)
            store.loadChildren(of: partial)
        }
    }
}

private struct TreeNodeRow: View {
    let url: URL
    let name: String
    @ObservedObject var store: DirectoryStore
    @ObservedObject var navigation: NavigationState
    let depth: Int

    @State private var isExpanded: Bool = false

    private var isHidden: Bool {
        name.hasPrefix(".")
    }

    private var isCurrent: Bool {
        navigation.currentURL.standardizedFileURL == url.standardizedFileURL
    }

    private var children: [FileNode] {
        store.children(of: url, hideHidden: navigation.hideHidden).filter(\.isDirectory)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(children) { child in
                TreeNodeRow(
                    url: child.url,
                    name: child.name,
                    store: store,
                    navigation: navigation,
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
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isCurrent ? Color.accentColor.opacity(0.18) : Color.clear)
            )
        }
        .onChange(of: isExpanded) { _, expanded in
            if expanded {
                store.loadChildren(of: url)
            }
        }
        .onAppear {
            if depth == 0 {
                isExpanded = true
                store.loadChildren(of: url)
            } else if url.path != "/",
                      navigation.currentURL.path.hasPrefix(url.path),
                      navigation.currentURL != url {
                isExpanded = true
                store.loadChildren(of: url)
            }
        }
    }
}
