import Foundation

enum FileSort {
    enum Column: String, CaseIterable, Identifiable {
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

    static func sorted(
        _ nodes: [FileNode],
        by column: Column,
        ascending: Bool
    ) -> [FileNode] {
        nodes.sorted { lhs, rhs in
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
    }
}
