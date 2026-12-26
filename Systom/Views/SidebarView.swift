import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    @ObservedObject private var favoritesStore = FavoritesStore.shared
    @ObservedObject private var locationsStore = LocationsStore.shared
    var onPerformMove: ([URL], URL) -> Void

    @State private var dropTarget: URL?
    @State private var pinningFavorites = false

    private var treeMetrics: ZoomLogic.TreeMetrics {
        ZoomLogic.TreeMetrics.at(preferences.treeZoom)
    }

    var body: some View {
        List {
            Section {
                ForEach(favoritesStore.favorites) { item in
                    favoriteRow(item)
                }
                .onMove(perform: favoritesStore.move)
            } header: {
                HStack {
                    Text("Favorites")
                        .font(.system(size: treeMetrics.sectionHeaderSize, weight: .semibold))
                    Spacer()
                    Button {
                        favoritesStore.add(navigation.currentURL)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Add current folder to Favorites")
                }
            } footer: {
                Text("Drop a folder on this header area’s + or use Add to Favorites. Drop onto a row to move files.")
                    .font(.system(size: treeMetrics.captionSize))
                    .foregroundStyle(.tertiary)
            }

            if !locationsStore.locations.isEmpty || !locationsStore.hiddenLocationPaths.isEmpty {
                Section {
                    ForEach(locationsStore.locations) { item in
                        locationRow(item)
                    }
                } header: {
                    HStack {
                        Text("Locations")
                            .font(.system(size: treeMetrics.sectionHeaderSize, weight: .semibold))
                        Spacer()
                        if !locationsStore.hiddenLocationPaths.isEmpty {
                            Menu {
                                Button("Restore Hidden Locations") {
                                    locationsStore.unhideAll()
                                }
                            } label: {
                                Image(systemName: "eye.slash")
                                    .font(.system(size: treeMetrics.captionSize))
                            }
                            .menuStyle(.borderlessButton)
                            .help("Show hidden Locations")
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .environment(\.font, .system(size: treeMetrics.nameSize))
        .contextMenu {
            Button("Add Current Folder to Favorites") {
                favoritesStore.add(navigation.currentURL)
            }
            Button("Refresh Locations") {
                locationsStore.refresh()
            }
            if !locationsStore.hiddenLocationPaths.isEmpty {
                Button("Restore Hidden Locations") {
                    locationsStore.unhideAll()
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $pinningFavorites) { providers in
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                for url in urls {
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                       isDir.boolValue {
                        favoritesStore.add(url)
                    } else {
                        favoritesStore.add(url.deletingLastPathComponent())
                    }
                }
            }
            return true
        }
        .onAppear {
            locationsStore.refresh()
        }
    }

    @ViewBuilder
    private func favoriteRow(_ item: FavoriteItem) -> some View {
        Button {
            navigation.navigate(to: item.url)
        } label: {
            Label(item.title, systemImage: FavoritesStore.systemImage(for: item))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(rowBackground(for: item.url, pinning: false))
        .contextMenu {
            Button("Remove from Favorites", role: .destructive) {
                favoritesStore.remove(id: item.id)
            }
            Button("Reveal in Systom.IO") {
                navigation.navigate(to: item.url)
            }
        }
        .onDrop(
            of: [.fileURL],
            isTargeted: Binding(
                get: { dropTarget?.standardizedFileURL == item.url.standardizedFileURL },
                set: { hovering in
                    dropTarget = hovering ? item.url : (
                        dropTarget?.standardizedFileURL == item.url.standardizedFileURL
                            ? nil
                            : dropTarget
                    )
                }
            )
        ) { providers in
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                guard !urls.isEmpty else { return }
                moveCoordinator.requestMove(
                    urls,
                    to: item.url,
                    confirmBeforeMove: preferences.confirmBeforeMove,
                    perform: onPerformMove
                )
            }
            return true
        }
    }

    @ViewBuilder
    private func locationRow(_ item: LocationItem) -> some View {
        HStack(spacing: 4) {
            Button {
                navigation.navigate(to: item.url)
            } label: {
                Label(item.title, systemImage: item.systemImage)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if item.isEjectable {
                Button {
                    locationsStore.eject(item.url)
                } label: {
                    Image(systemName: "eject")
                        .font(.system(size: treeMetrics.captionSize))
                }
                .buttonStyle(.borderless)
                .help("Eject")
            }
        }
        .help(item.url.path)
        .listRowBackground(rowBackground(for: item.url, pinning: false))
        .contextMenu {
            Button("Open") {
                navigation.navigate(to: item.url)
            }
            if item.isEjectable {
                Button("Eject") {
                    locationsStore.eject(item.url)
                }
            }
            Divider()
            Button("Hide from Sidebar") {
                locationsStore.hide(item.url)
            }
        }
        .onDrop(
            of: [.fileURL],
            isTargeted: Binding(
                get: { dropTarget?.standardizedFileURL == item.url.standardizedFileURL },
                set: { hovering in
                    dropTarget = hovering ? item.url : (
                        dropTarget?.standardizedFileURL == item.url.standardizedFileURL
                            ? nil
                            : dropTarget
                    )
                }
            )
        ) { providers in
            Task { @MainActor in
                let urls = await FileDrop.loadURLs(from: providers)
                guard !urls.isEmpty else { return }
                moveCoordinator.requestMove(
                    urls,
                    to: item.url,
                    confirmBeforeMove: preferences.confirmBeforeMove,
                    perform: onPerformMove
                )
            }
            return true
        }
    }

    private func rowBackground(for url: URL, pinning: Bool) -> Color {
        if pinningFavorites {
            return Color.accentColor.opacity(0.12)
        }
        if dropTarget?.standardizedFileURL == url.standardizedFileURL {
            return Color.accentColor.opacity(0.28)
        }
        if navigation.currentURL.standardizedFileURL == url.standardizedFileURL {
            return Color.accentColor.opacity(0.15)
        }
        return Color.clear
    }
}
