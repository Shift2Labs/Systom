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

    var onCut: (() -> Void)?
    var onCopy: (() -> Void)?
    var onPaste: (() -> Void)?
    var onDelete: (() -> Void)?
    var onSelectAll: (() -> Void)?

    func update(
        canCut: Bool,
        canCopy: Bool,
        canPaste: Bool,
        canDelete: Bool,
        canSelectAll: Bool
    ) {
        self.canCut = canCut
        self.canCopy = canCopy
        self.canPaste = canPaste
        self.canDelete = canDelete
        self.canSelectAll = canSelectAll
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
        // Don't route Delete to text — preview isn't editable; location bar uses ⌫ normally.
        if canDelete { onDelete?() }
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
