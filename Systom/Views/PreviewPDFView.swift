import AppKit
import PDFKit
import SwiftUI

/// Native PDFKit preview with scrolling, zoom, and page navigation.
/// Pinch uses PDFView's built-in magnification; keyboard / ⌘-scroll drive `zoom`
/// via `scaleFactor` relative to fit-to-window.
struct PreviewPDFView: NSViewRepresentable {
    var url: URL
    var zoom: Double = ZoomLogic.default

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .textBackgroundColor
        view.identifier = NSUserInterfaceItemIdentifier(ZoomPaneTag.nativeMediaPreview)
        context.coordinator.pdfView = view
        context.coordinator.load(url, zoom: zoom)
        return view
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        context.coordinator.pdfView = pdfView
        pdfView.identifier = NSUserInterfaceItemIdentifier(ZoomPaneTag.nativeMediaPreview)
        if context.coordinator.loadedURL != url {
            context.coordinator.load(url, zoom: zoom)
        } else {
            context.coordinator.applyZoom(zoom)
        }
    }

    final class Coordinator {
        weak var pdfView: PDFView?
        var loadedURL: URL?
        private var appliedZoom: Double = ZoomLogic.default
        private var fitScale: CGFloat = 1

        func load(_ url: URL, zoom: Double) {
            loadedURL = url
            guard let pdfView else { return }
            if let document = PDFDocument(url: url) {
                pdfView.document = document
                pdfView.goToFirstPage(nil)
                pdfView.autoScales = true
                // Defer fit-scale capture until layout settles.
                DispatchQueue.main.async { [weak self] in
                    self?.captureFitScale()
                    self?.applyZoom(zoom, force: true)
                }
            } else {
                pdfView.document = nil
            }
        }

        func applyZoom(_ zoom: Double, force: Bool = false) {
            guard let pdfView else { return }
            let clamped = ZoomLogic.clamp(zoom)
            guard force || abs(clamped - appliedZoom) > 0.000_1 else { return }
            appliedZoom = clamped

            if abs(clamped - ZoomLogic.default) < 0.000_1 {
                pdfView.autoScales = true
                captureFitScale()
                return
            }

            if fitScale <= 0 || pdfView.autoScales {
                pdfView.autoScales = true
                captureFitScale()
            }
            pdfView.autoScales = false
            let base = fitScale > 0 ? fitScale : pdfView.scaleFactorForSizeToFit
            pdfView.scaleFactor = base * CGFloat(clamped)
        }

        private func captureFitScale() {
            guard let pdfView else { return }
            let fit = pdfView.scaleFactorForSizeToFit
            if fit > 0 {
                fitScale = fit
            }
        }
    }
}
