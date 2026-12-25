import AppKit
import SwiftUI
#if canImport(SystomSyntax)
import SystomSyntax
#endif

/// Selectable text preview backed by NSTextView so ⌘C works.
/// Optionally editable for save-back-to-disk workflows.
struct PreviewTextView: NSViewRepresentable {
    var text: String
    var isMonospaced: Bool
    /// Optional rich text (syntax highlight). Applied for both read-only and editable previews.
    var attributed: NSAttributedString?
    /// Changes when theme / highlight should refresh even if the plain string matches.
    var revision: String = ""
    var isEditable: Bool = false
    /// When set with `syntaxTheme`, live-edits recolor in place without wiping undo.
    var syntaxLanguage: SyntaxLanguage? = nil
    var syntaxTheme: AppTheme? = nil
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
        textView.isSelectable = true
        textView.allowsUndo = true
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
        configure(textView)
        apply(to: textView)
        syncHighlightConfig(to: context.coordinator)
        context.coordinator.lastRevision = contentKey
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.onTextChange = onTextChange
        syncHighlightConfig(to: context.coordinator)
        configure(textView)

        let key = contentKey
        // While the user is typing, don't reset contents from parent state.
        // Live recolor happens in textDidChange instead.
        if textView.window?.firstResponder == textView, isEditable {
            context.coordinator.lastRevision = key
            return
        }
        guard context.coordinator.lastRevision != key else { return }
        context.coordinator.lastRevision = key
        let selected = textView.selectedRanges
        apply(to: textView)
        if !selected.isEmpty {
            textView.selectedRanges = selected
        }
    }

    private var contentKey: String {
        "\(revision)|\(isEditable)|\(attributed?.length ?? -1)|\(text.hashValue)"
    }

    private var usesSyntaxHighlighting: Bool {
        attributed != nil || syntaxLanguage != nil
    }

    private func syncHighlightConfig(to coordinator: Coordinator) {
        coordinator.syntaxLanguage = syntaxLanguage
        coordinator.syntaxTheme = syntaxTheme
    }

    private func configure(_ textView: NSTextView) {
        textView.isEditable = isEditable
        textView.allowsUndo = isEditable
        // Rich text is required for multi-color attributed strings to stick.
        textView.isRichText = usesSyntaxHighlighting
    }

    private func apply(to textView: NSTextView) {
        if let attributed {
            textView.textStorage?.setAttributedString(attributed)
            // Do NOT set textView.textColor / textView.font here — those APIs
            // recolor/re-font the entire document and wipe syntax attributes.
            textView.typingAttributes = baseTypingAttributes(from: attributed)
        } else {
            textView.string = text
            let attrs = plainTypingAttributes
            textView.typingAttributes = attrs
            if let storage = textView.textStorage, storage.length > 0 {
                storage.addAttributes(attrs, range: NSRange(location: 0, length: storage.length))
            }
        }
    }

    private func baseTypingAttributes(from attributed: NSAttributedString) -> [NSAttributedString.Key: Any] {
        let font: NSFont
        let color: NSColor
        if attributed.length > 0 {
            font = (attributed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
                ?? .monospacedSystemFont(ofSize: 12, weight: .regular)
            color = (attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
                ?? syntaxTheme?.syntax.textColor
                ?? .labelColor
        } else {
            font = isMonospaced
                ? .monospacedSystemFont(ofSize: 12, weight: .regular)
                : .systemFont(ofSize: 13)
            color = syntaxTheme?.syntax.textColor ?? .labelColor
        }
        return [
            .font: font,
            .foregroundColor: color,
        ]
    }

    private var plainTypingAttributes: [NSAttributedString.Key: Any] {
        let font: NSFont = isMonospaced
            ? .monospacedSystemFont(ofSize: 12, weight: .regular)
            : .systemFont(ofSize: 13)
        return [
            .font: font,
            .foregroundColor: NSColor.labelColor,
        ]
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: NSTextView?
        var lastRevision: String?
        var onTextChange: ((String) -> Void)?
        var syntaxLanguage: SyntaxLanguage?
        var syntaxTheme: AppTheme?

        init(onTextChange: ((String) -> Void)?) {
            self.onTextChange = onTextChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            if let language = syntaxLanguage,
               let theme = syntaxTheme,
               let storage = textView.textStorage {
                PreviewSyntaxHighlighting.recolor(storage, language: language, theme: theme)
            }
            onTextChange?(textView.string)
        }
    }
}
