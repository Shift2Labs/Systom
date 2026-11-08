import AppKit
import SwiftUI

/// Scrollable image preview with pinch/trackpad zoom and fit-to-width default.
struct PreviewImageView: NSViewRepresentable {
    var url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.1
        scroll.maxMagnification = 8
        scroll.backgroundColor = .textBackgroundColor
        scroll.drawsBackground = true

        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.animates = true
        scroll.documentView = imageView

        context.coordinator.scrollView = scroll
        context.coordinator.imageView = imageView
        context.coordinator.load(url)
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.scrollView = scrollView
        context.coordinator.imageView = scrollView.documentView as? NSImageView
        if context.coordinator.loadedURL != url {
            context.coordinator.load(url)
        }
    }

    final class Coordinator {
        weak var scrollView: NSScrollView?
        weak var imageView: NSImageView?
        var loadedURL: URL?

        func load(_ url: URL) {
            loadedURL = url
            guard let imageView, let scrollView else { return }

            let image = NSImage(contentsOf: url)
            imageView.image = image

            if let image {
                let size = image.size
                imageView.frame = NSRect(origin: .zero, size: size)
                // Fit width after layout.
                DispatchQueue.main.async { [weak scrollView] in
                    guard let scrollView, size.width > 0 else { return }
                    let visible = scrollView.contentView.bounds.width
                    if visible > 0 {
                        let fit = min(1, visible / size.width)
                        scrollView.magnification = fit
                    }
                }
            } else {
                imageView.frame = .zero
            }
        }
    }
}
