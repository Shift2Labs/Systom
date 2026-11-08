import AppKit
import PDFKit
import SwiftUI

/// Native PDFKit preview with scrolling, zoom, and page navigation.
struct PreviewPDFView: NSViewRepresentable {
    var url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .textBackgroundColor
        context.coordinator.pdfView = view
        context.coordinator.load(url)
        return view
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.pdfView = pdfView
        if context.coordinator.loadedURL != url {
            context.coordinator.load(url)
        }
    }

    final class Coordinator {
        weak var pdfView: PDFView?
        var loadedURL: URL?

        func load(_ url: URL) {
            loadedURL = url
            guard let pdfView else { return }
            if let document = PDFDocument(url: url) {
                pdfView.document = document
                pdfView.goToFirstPage(nil)
            } else {
                pdfView.document = nil
            }
        }
    }
}
