import AppKit
import SwiftUI

/// Selectable, copyable text preview backed by NSTextView so ⌘C works.
struct PreviewTextView: NSViewRepresentable {
    var text: String
    var isMonospaced: Bool
    /// Optional rich text (syntax highlight). When set, replaces plain `text` rendering.
    var attributed: NSAttributedString?
    /// Changes when theme / highlight should refresh even if the plain string matches.
    var revision: String = ""

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.backgroundColor = .textBackgroundColor
        textView.usesFontPanel = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scroll.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        scroll.documentView = textView
        context.coordinator.textView = textView
        apply(to: textView)
        context.coordinator.lastRevision = contentKey
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        let key = contentKey
        guard context.coordinator.lastRevision != key else { return }
        context.coordinator.lastRevision = key
        let selected = textView.selectedRanges
        apply(to: textView)
        if selected.count > 0 {
            textView.selectedRanges = selected
        }
    }

    private var contentKey: String {
        "\(revision)|\(attributed?.length ?? -1)|\(text.hashValue)"
    }

    private func apply(to textView: NSTextView) {
        if let attributed {
            textView.textStorage?.setAttributedString(attributed)
        } else {
            textView.string = text
            applyFontOnly(to: textView)
        }
    }

    private func applyFontOnly(to textView: NSTextView) {
        let font: NSFont = isMonospaced
            ? .monospacedSystemFont(ofSize: 12, weight: .regular)
            : .systemFont(ofSize: 13)
        textView.font = font
        textView.textColor = .labelColor
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
        ]
    }

    final class Coordinator {
        weak var textView: NSTextView?
        var lastRevision: String?
    }
}
