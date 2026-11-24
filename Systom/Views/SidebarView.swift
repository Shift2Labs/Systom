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
    @State private var renamingVolume: LocationItem?
    @State private var volumeNameDraft = ""
    @State private var renameError: String?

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
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if !locationsStore.locations.isEmpty {
                Section("Locations") {
                    ForEach(locationsStore.locations) { item in
                        locationRow(item)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .contextMenu {
            Button("Add Current Folder to Favorites") {
                favoritesStore.add(navigation.currentURL)
            }
            Button("Refresh Locations") {
                locationsStore.refresh()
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
        .alert(
            "Rename Volume",
            isPresented: Binding(
                get: { renamingVolume != nil },
                set: { if !$0 { renamingVolume = nil } }
            )
        ) {
            TextField("Name", text: $volumeNameDraft)
            Button("Rename") {
                if let item = renamingVolume {
                    commitVolumeRename(item, to: volumeNameDraft)
                }
                renamingVolume = nil
            }
            Button("Cancel", role: .cancel) {
                renamingVolume = nil
            }
        } message: {
            if let item = renamingVolume {
                Text("Enter a new name for “\(item.title)”.")
            }
        }
        .alert(
            "Couldn’t Rename Volume",
            isPresented: Binding(
                get: { renameError != nil },
                set: { if !$0 { renameError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { renameError = nil }
        } message: {
            Text(renameError ?? "")
        }
    }

    private func beginVolumeRename(_ item: LocationItem) {
        volumeNameDraft = item.title
        renamingVolume = item
    }

    private func commitVolumeRename(_ item: LocationItem, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != item.title else { return }
        let oldRoot = item.url.standardizedFileURL.path
        Task { @MainActor in
            do {
                let newURL = try await locationsStore.renameVolume(item.url, to: trimmed)
                // Keep the browser pointed at the drive if we were inside it.
                if let newURL,
                   let remapped = VolumeName.remap(
                       path: navigation.currentURL.standardizedFileURL.path,
                       fromRoot: oldRoot,
                       toRoot: newURL.standardizedFileURL.path
                   ) {
                    navigation.navigate(to: URL(fileURLWithPath: remapped), recordHistory: false)
                }
            } catch {
                renameError = error.localizedDescription
            }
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
            Button("Reveal in Systom") {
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
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Eject")
            }
        }
        .listRowBackground(rowBackground(for: item.url, pinning: false))
        .contextMenu {
            Button("Open") {
                navigation.navigate(to: item.url)
            }
            if item.isVolume {
                Button("Rename…") {
                    beginVolumeRename(item)
                }
            }
            if item.isEjectable {
                Divider()
                Button("Eject") {
                    locationsStore.eject(item.url)
                }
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
