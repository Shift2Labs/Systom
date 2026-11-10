import Foundation
import SwiftUI

struct FavoriteItem: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var path: String

    var url: URL { URL(fileURLWithPath: path).standardizedFileURL }

    init(id: UUID = UUID(), title: String, path: String) {
        self.id = id
        self.title = title
        self.path = path
    }

    init(id: UUID = UUID(), title: String, url: URL) {
        self.id = id
        self.title = title
        self.path = url.standardizedFileURL.path
    }
}

@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published var favorites: [FavoriteItem] {
        didSet { save() }
    }

    private let defaults = UserDefaults.standard
    private let key = "systom.favorites.v1"

    init() {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([FavoriteItem].self, from: data),
           !decoded.isEmpty {
            favorites = decoded
        } else {
            favorites = Self.defaultFavorites()
            save()
        }
    }

    func add(_ url: URL) {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir),
              isDir.boolValue else { return }
        guard !favorites.contains(where: { $0.url == standardized }) else { return }
        let title = Self.displayTitle(for: standardized)
        favorites.append(FavoriteItem(title: title, url: standardized))
    }

    func remove(id: UUID) {
        favorites.removeAll { $0.id == id }
    }

    func move(from offsets: IndexSet, to destination: Int) {
        favorites.move(fromOffsets: offsets, toOffset: destination)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        defaults.set(data, forKey: key)
    }

    private static func defaultFavorites() -> [FavoriteItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            FavoriteItem(title: "Home", url: home),
            FavoriteItem(title: "Desktop", url: home.appendingPathComponent("Desktop")),
            FavoriteItem(title: "Documents", url: home.appendingPathComponent("Documents")),
            FavoriteItem(title: "Downloads", url: home.appendingPathComponent("Downloads")),
            FavoriteItem(title: "Applications", url: URL(fileURLWithPath: "/Applications")),
            FavoriteItem(title: "Root /", url: URL(fileURLWithPath: "/")),
        ]
    }

    private static func displayTitle(for url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        if url == home { return "Home" }
        if url.path == "/" { return "Root /" }
        return url.lastPathComponent
    }

    static func systemImage(for item: FavoriteItem) -> String {
        switch item.title {
        case "Home": return "house"
        case "Desktop": return "desktopcomputer"
        case "Documents": return "doc"
        case "Downloads": return "arrow.down.circle"
        case "Applications": return "square.grid.2x2"
        case "Root /": return "internaldrive"
        default: return "folder"
        }
    }
}
