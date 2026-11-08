import Foundation
import SwiftUI

/// Shared bridge so the macOS Edit menu can drive file-list actions and
/// enable/disable Cut/Copy/Paste/Delete based on current selection/clipboard.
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

    func cut() { if canCut { onCut?() } }
    func copy() { if canCopy { onCopy?() } }
    func paste() { if canPaste { onPaste?() } }
    func delete() { if canDelete { onDelete?() } }
    func selectAll() { if canSelectAll { onSelectAll?() } }
}
