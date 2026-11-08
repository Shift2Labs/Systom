import SwiftUI

struct SidebarView: View {
    @ObservedObject var navigation: NavigationState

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
                    .listRowBackground(
                        navigation.currentURL.standardizedFileURL == item.1.standardizedFileURL
                            ? Color.accentColor.opacity(0.15)
                            : Color.clear
                    )
                }
            }
        }
        .listStyle(.sidebar)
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
