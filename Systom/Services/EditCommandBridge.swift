import AppKit
import Foundation
import SwiftUI

/// Shared bridge so the macOS Edit menu can drive file-list actions and
/// enable/disable Cut/Copy/Paste/Delete based on current selection/clipboard.
///
/// When a text field / preview text view is first responder, clipboard shortcuts
/// are forwarded to the standard AppKit text actions instead of file ops.
@MainActor
final class EditCommandBridge: ObservableObject {
    static let shared = EditCommandBridge()

    @Published var canCut = false
    @Published var canCopy = false
    @Published var canPaste = false
    @Published var canDelete = false
    @Published var canSelectAll = false
    @Published var canUndoFile = false
    @Published var canRedoFile = false
    @Published var undoTitle = "Undo"
    @Published var redoTitle = "Redo"

    var onCut: (() -> Void)?
    var onCopy: (() -> Void)?
    var onPaste: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSelectAll: (() -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?

    func update(
        canCut: Bool,
        canCopy: Bool,
        canPaste: Bool,
        canDelete: Bool,
        canSelectAll: Bool,
        canUndoFile: Bool = false,
        canRedoFile: Bool = false,
        undoTitle: String = "Undo",
        redoTitle: String = "Redo"
    ) {
        self.canCut = canCut
        self.canCopy = canCopy
        self.canPaste = canPaste
        self.canDelete = canDelete
        self.canSelectAll = canSelectAll
        self.canUndoFile = canUndoFile
        self.canRedoFile = canRedoFile
        self.undoTitle = undoTitle
        self.redoTitle = redoTitle
    }

    var canUndo: Bool {
        if isTextInputActive {
            return NSApp.keyWindow?.firstResponder?.undoManager?.canUndo ?? true
        }
        return canUndoFile
    }

    var canRedo: Bool {
        if isTextInputActive {
            return NSApp.keyWindow?.firstResponder?.undoManager?.canRedo ?? true
        }
        return canRedoFile
    }

    var undoMenuTitle: String {
        if isTextInputActive { return "Undo" }
        return canUndoFile ? undoTitle : "Undo"
    }

    var redoMenuTitle: String {
        if isTextInputActive { return "Redo" }
        return canRedoFile ? redoTitle : "Redo"
    }

    /// Field editor, location bar, preview NSTextView, etc.
    var isTextInputActive: Bool {
        Self.isTextInput(NSApp.keyWindow?.firstResponder)
    }

    func cut() {
        if isTextInputActive {
            NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
            return
        }
        if canCut { onCut?() }
    }

    func copy() {
        if isTextInputActive {
            NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
            return
        }
        if canCopy { onCopy?() }
    }

    func paste() {
        if isTextInputActive {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return
        }
        if canPaste { onPaste?() }
    }

    func delete() {
        // ⌘⌫ is file Delete; don't trash while typing in preview / path / rename.
        if isTextInputActive { return }
        if canDelete { onDelete?() }
    }

    func undo() {
        if isTextInputActive {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
            return
        }
        if canUndoFile { onUndo?() }
    }

    func redo() {
        if isTextInputActive {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            return
        }
        if canRedoFile { onRedo?() }
    }

    func selectAll() {
        if isTextInputActive {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
            return
        }
        if canSelectAll { onSelectAll?() }
    }

    static func isTextInput(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        if responder is NSTextView { return true }
        if responder is NSTextField { return true }
        if responder is NSText { return true }
        // Some AppKit controls report a private field-editor subclass.
        let name = NSStringFromClass(type(of: responder))
        if name.contains("TextView") || name.contains("TextField") { return true }
        return false
    }
}
