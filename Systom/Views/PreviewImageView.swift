import AppKit
import SwiftUI

/// Scrollable image preview. Images are fit (whole image visible, centered, never
/// upscaled) to the panel at magnification 1; keyboard / ⌘-scroll zoom uses
/// `zoom`. Native pinch magnification is left to NSScrollView (gesture monitor
/// skips pinch over this view) so the two don't fight.
struct PreviewImageView: NSViewRepresentable {
    var url: URL
    var zoom: Double = ZoomLogic.default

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
        scroll.minMagnification = CGFloat(ZoomLogic.minimum)
        scroll.maxMagnification = max(CGFloat(ZoomLogic.maximum), 8)
        scroll.backgroundColor = .textBackgroundColor
        scroll.drawsBackground = true
        scroll.identifier = NSUserInterfaceItemIdentifier(ZoomPaneTag.nativeMediaPreview)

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
        context.coordinator.load(url, zoom: zoom)
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.scrollView = scrollView
        context.coordinator.imageView = scrollView.documentView as? NSImageView
        scrollView.identifier = NSUserInterfaceItemIdentifier(ZoomPaneTag.nativeMediaPreview)
        if context.coordinator.loadedURL != url {
            context.coordinator.load(url, zoom: zoom)
        } else {
            context.coordinator.applyZoom(zoom)
        }
    }

    final class Coordinator {
        weak var scrollView: NSScrollView?
        weak var imageView: NSImageView?
        var loadedURL: URL?
        private var appliedZoom: Double = ZoomLogic.default

        func load(_ url: URL, zoom: Double) {
            loadedURL = url
            guard let imageView, let scrollView else { return }

            let clamped = ZoomLogic.clamp(zoom)
            appliedZoom = clamped
            scrollView.magnification = CGFloat(clamped)
            imageView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
            imageView.image = NSImage(contentsOf: url)
        }

        func applyZoom(_ zoom: Double) {
            guard let scrollView else { return }
            let clamped = ZoomLogic.clamp(zoom)
            // If the user pinched natively, magnification may diverge from previewZoom.
            // Only push when zoom preference itself changed (keyboard / ⌘-scroll / reset).
            guard abs(clamped - appliedZoom) > 0.000_1 else { return }
            appliedZoom = clamped
            scrollView.magnification = CGFloat(clamped)
        }
    }
}
