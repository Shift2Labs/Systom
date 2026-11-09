import AppKit
import SwiftUI

/// Selectable text preview backed by NSTextView so ⌘C works.
/// Optionally editable for save-back-to-disk workflows.
struct PreviewTextView: NSViewRepresentable {
    var text: String
    var isMonospaced: Bool
    /// Optional rich text (syntax highlight). Ignored while `isEditable` is true.
    var attributed: NSAttributedString?
    /// Changes when theme / highlight should refresh even if the plain string matches.
    var revision: String = ""
    var isEditable: Bool = false
    var onTextChange: ((String) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(onTextChange: onTextChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let textView = NSTextView()
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = !isEditable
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
        textView.delegate = context.coordinator

        scroll.documentView = textView
        context.coordinator.textView = textView
        apply(to: textView)
        context.coordinator.lastRevision = contentKey
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.onTextChange = onTextChange
        textView.isEditable = isEditable
        textView.isRichText = !isEditable
        textView.allowsUndo = isEditable

        let key = contentKey
        // While the user is typing, don't reset contents from parent state.
        if textView.window?.firstResponder == textView, isEditable {
            context.coordinator.lastRevision = key
            return
        }
        guard context.coordinator.lastRevision != key else { return }
        context.coordinator.lastRevision = key
        let selected = textView.selectedRanges
        apply(to: textView)
        if selected.count > 0 {
            textView.selectedRanges = selected
        }
    }

    private var contentKey: String {
        "\(revision)|\(isEditable)|\(attributed?.length ?? -1)|\(text.hashValue)"
    }

    private func apply(to textView: NSTextView) {
        if !isEditable, let attributed {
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

    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: NSTextView?
        var lastRevision: String?
        var onTextChange: ((String) -> Void)?

        init(onTextChange: ((String) -> Void)?) {
            self.onTextChange = onTextChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            onTextChange?(textView.string)
        }
    }
}
