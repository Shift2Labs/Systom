import Foundation
import AppKit

enum ClipboardMode: Equatable {
    case copy
    case cut
}

@MainActor
final class ClipboardStore: ObservableObject {
    @Published private(set) var urls: [URL] = []
    @Published private(set) var mode: ClipboardMode?

    var isEmpty: Bool { urls.isEmpty || mode == nil }

    var cutURLs: Set<URL> {
        mode == .cut ? Set(urls) : []
    }

    func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        self.urls = urls.map { $0.standardizedFileURL }
        mode = .copy
        writeSystemPasteboard(urls)
    }

    func cut(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        self.urls = urls.map { $0.standardizedFileURL }
        mode = .cut
        writeSystemPasteboard(urls)
    }

    func clear() {
        urls = []
        mode = nil
    }

    /// Drop trashed/moved URLs from the clipboard selection.
    func remove(urls removed: [URL]) {
        let gone = Set(removed.map { $0.standardizedFileURL })
        urls = urls.filter { !gone.contains($0.standardizedFileURL) }
        if urls.isEmpty {
            mode = nil
        }
    }

    private func writeSystemPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }
}
