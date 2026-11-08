import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    @ObservedObject var navigation: NavigationState
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var moveCoordinator: FileMoveCoordinator
    var onPerformMove: ([URL], URL) -> Void

    @State private var dropTarget: URL?

    private var favorites: [(String, URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            ("Home", home),
            ("Desktop", home.appendingPathComponent("Desktop")),
            ("Documents", home.appendingPathComponent("Documents")),
            ("Downloads", home.appendingPathComponent("Downloads")),
            ("Applications", URL(fileURLWithPath: "/Applications")),
            ("Root /", URL(fileURLWithPath: "/")),
        ]
    }

    var body: some View {
        List {
            Section("Favorites") {
                ForEach(favorites, id: \.1) { item in
                    Button {
                        navigation.navigate(to: item.1)
                    } label: {
                        Label(item.0, systemImage: icon(for: item.0))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(rowBackground(for: item.1))
                    .onDrop(
                        of: [.fileURL],
                        isTargeted: Binding(
                            get: { dropTarget?.standardizedFileURL == item.1.standardizedFileURL },
                            set: { hovering in
                                dropTarget = hovering ? item.1 : (
                                    dropTarget?.standardizedFileURL == item.1.standardizedFileURL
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
                                to: item.1,
                                confirmBeforeMove: preferences.confirmBeforeMove,
                                perform: onPerformMove
                            )
                        }
                        return true
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func rowBackground(for url: URL) -> Color {
        if dropTarget?.standardizedFileURL == url.standardizedFileURL {
            return Color.accentColor.opacity(0.28)
        }
        if navigation.currentURL.standardizedFileURL == url.standardizedFileURL {
            return Color.accentColor.opacity(0.15)
        }
        return Color.clear
    }

    private func icon(for name: String) -> String {
        switch name {
        case "Home": return "house"
        case "Desktop": return "desktopcomputer"
        case "Documents": return "doc"
        case "Downloads": return "arrow.down.circle"
        case "Applications": return "square.grid.2x2"
        default: return "internaldrive"
        }
    }
}
