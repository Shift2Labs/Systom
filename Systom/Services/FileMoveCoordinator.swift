import Foundation
import SwiftUI

struct PendingFileMove: Equatable {
    var sources: [URL]
    var destination: URL
}

/// Shared confirm-and-move pipeline for the file list, favorites, and directory tree.
@MainActor
final class FileMoveCoordinator: ObservableObject {
    @Published var pending: PendingFileMove?

    func requestMove(
        _ sources: [URL],
        to destination: URL,
        confirmBeforeMove: Bool,
        perform: ([URL], URL) -> Void
    ) {
        let dest = destination.standardizedFileURL
        let filtered = sources.filter {
            let src = $0.standardizedFileURL
            return src.deletingLastPathComponent() != dest && src != dest
        }
        guard !filtered.isEmpty else { return }

        if confirmBeforeMove {
            pending = PendingFileMove(sources: filtered, destination: dest)
        } else {
            perform(filtered, dest)
        }
    }

    func confirmMessage() -> String {
        guard let pending else { return "" }
        let count = pending.sources.count
        let names = pending.sources.prefix(3).map(\.lastPathComponent).joined(separator: ", ")
        let more = count > 3 ? " and \(count - 3) more" : ""
        return "Move \(names)\(more) to “\(pending.destination.lastPathComponent)”?"
    }
}
