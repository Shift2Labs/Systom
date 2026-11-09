import AppKit
import SwiftUI

/// Scrollable image preview. Images are fit (whole image visible, centered, never
/// upscaled) to the panel and stay fit as the panel resizes; pinch/trackpad zoom
/// magnifies from there.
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
        scroll.minMagnification = 1
        scroll.maxMagnification = 8
        scroll.backgroundColor = .textBackgroundColor
        scroll.drawsBackground = true

        // The image view always matches the visible area at 1x magnification, so
        // NSImageView handles fitting and centering; zoom enlarges it for scrolling.
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyDown
        imageView.imageAlignment = .alignCenter
        imageView.animates = true
        imageView.autoresizingMask = [.width, .height]
        imageView.frame = NSRect(origin: .zero, size: scroll.contentSize)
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

            scrollView.magnification = 1
            imageView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
            imageView.image = NSImage(contentsOf: url)
        }
    }
}
