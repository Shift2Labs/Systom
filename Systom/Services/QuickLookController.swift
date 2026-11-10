import AppKit
import Quartz
import QuickLookUI

/// Shared Quick Look host for Spacebar preview of the current file selection.
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookController()

    private var urls: [URL] = []

    var isVisible: Bool {
        QLPreviewPanel.shared()?.isVisible == true
    }

    func setURLs(_ urls: [URL]) {
        self.urls = urls.map { $0.standardizedFileURL }
        if let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.reloadData()
        }
    }

    func toggle(urls: [URL]) {
        let cleaned = urls.map { $0.standardizedFileURL }
        guard !cleaned.isEmpty else {
            close()
            return
        }
        self.urls = cleaned
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        panel.dataSource = self
        panel.delegate = self
        panel.makeKeyAndOrderFront(nil)
        panel.reloadData()
    }

    func close() {
        QLPreviewPanel.shared()?.orderOut(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        urls.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
}
