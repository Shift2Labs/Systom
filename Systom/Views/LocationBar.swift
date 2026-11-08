import SwiftUI
import AppKit

/// Browser-like path field: edit + Enter commits, double-click selects all.
struct LocationBar: View {
    @ObservedObject var navigation: NavigationState
    var onCommit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder")
                .foregroundStyle(.secondary)
            PathTextField(
                text: $navigation.pathText,
                isInvalid: navigation.pathInvalid,
                onSubmit: {
                    navigation.commitPathText()
                    onCommit()
                },
                onEscape: {
                    navigation.resetPathText()
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 24)

            Button {
                navigation.copyCurrentPath()
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("Copy path")
        }
    }
}

struct PathTextField: NSViewRepresentable {
    @Binding var text: String
    var isInvalid: Bool
    var onSubmit: () -> Void
    var onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = "/path/to/folder"
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.isEditable = true
        field.isSelectable = true
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.focusRingType = .default
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit(_:))
        field.cell?.sendsActionOnEndEditing = false

        let monitor = DoubleClickSelectAllMonitor(field: field)
        context.coordinator.monitor = monitor
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text, nsView.currentEditor() == nil {
            nsView.stringValue = text
        }
        nsView.textColor = isInvalid ? .systemRed : .labelColor
        if isInvalid {
            nsView.layer?.borderColor = NSColor.systemRed.cgColor
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: PathTextField
        var monitor: DoubleClickSelectAllMonitor?

        init(parent: PathTextField) {
            self.parent = parent
        }

        @objc func submit(_ sender: NSTextField) {
            parent.text = sender.stringValue
            parent.onSubmit()
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onEscape()
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.text = (control as? NSTextField)?.stringValue ?? parent.text
                parent.onSubmit()
                return true
            }
            return false
        }
    }
}

/// Selects the entire path on double-click inside the field.
final class DoubleClickSelectAllMonitor: NSObject {
    private weak var field: NSTextField?
    private var localMonitor: Any?

    init(field: NSTextField) {
        self.field = field
        super.init()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let field = self.field else { return event }
            let locationInWindow = event.locationInWindow
            let locationInField = field.convert(locationInWindow, from: nil)
            guard field.bounds.contains(locationInField) else { return event }
            if event.clickCount == 2 {
                DispatchQueue.main.async {
                    field.currentEditor()?.selectAll(nil)
                    if field.currentEditor() == nil {
                        field.selectText(nil)
                    }
                }
            }
            return event
        }
    }

    deinit {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
    }
}
