import Foundation
import SwiftUI

@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    @Published var showPreviewPanel: Bool {
        didSet { defaults.set(showPreviewPanel, forKey: Keys.showPreview) }
    }

    @Published var confirmBeforeMove: Bool {
        didSet { defaults.set(confirmBeforeMove, forKey: Keys.confirmMove) }
    }

    @Published var sortColumn: SortColumn {
        didSet { defaults.set(sortColumn.rawValue, forKey: Keys.sortColumn) }
    }

    @Published var sortAscending: Bool {
        didSet { defaults.set(sortAscending, forKey: Keys.sortAscending) }
    }

    @Published var appearanceMode: AppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            AppearanceApplier.apply(appearanceMode)
        }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let showPreview = "systom.showPreviewPanel"
        static let confirmMove = "systom.confirmBeforeMove"
        static let sortColumn = "systom.sortColumn"
        static let sortAscending = "systom.sortAscending"
        static let appearanceMode = "systom.appearanceMode"
    }

    enum SortColumn: String, CaseIterable, Identifiable {
        case name
        case size
        case modified

        var id: String { rawValue }

        var title: String {
            switch self {
            case .name: return "Name"
            case .size: return "Size"
            case .modified: return "Modified"
            }
        }
    }

    init() {
        showPreviewPanel = defaults.object(forKey: Keys.showPreview) as? Bool ?? false
        confirmBeforeMove = defaults.object(forKey: Keys.confirmMove) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.sortColumn),
           let column = SortColumn(rawValue: raw) {
            sortColumn = column
        } else {
            sortColumn = .name
        }
        sortAscending = defaults.object(forKey: Keys.sortAscending) as? Bool ?? true
        if let raw = defaults.string(forKey: Keys.appearanceMode),
           let mode = AppearanceMode(rawValue: raw) {
            appearanceMode = mode
        } else {
            appearanceMode = .system
        }
        AppearanceApplier.apply(appearanceMode)
    }

    func toggleSort(column: SortColumn) {
        if sortColumn == column {
            sortAscending.toggle()
        } else {
            sortColumn = column
            sortAscending = true
        }
    }
}

enum FileSort {
    static func sorted(
        _ nodes: [FileNode],
        by column: AppPreferences.SortColumn,
        ascending: Bool
    ) -> [FileNode] {
        let sorted = nodes.sorted { lhs, rhs in
            // Directories first, always.
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            let result: ComparisonResult
            switch column {
            case .name:
                result = lhs.name.localizedStandardCompare(rhs.name)
            case .size:
                let l = lhs.size ?? (lhs.isDirectory ? -1 : 0)
                let r = rhs.size ?? (rhs.isDirectory ? -1 : 0)
                result = l == r ? .orderedSame : (l < r ? .orderedAscending : .orderedDescending)
            case .modified:
                let l = lhs.modified ?? .distantPast
                let r = rhs.modified ?? .distantPast
                result = l == r ? .orderedSame : (l < r ? .orderedAscending : .orderedDescending)
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
        return sorted
    }
}
