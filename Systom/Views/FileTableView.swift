import AppKit
import SwiftUI

struct FileContextActions {
    var currentDirectory: URL
    var launchers: [Launcher]
    var canPaste: Bool
    var cutURLs: Set<URL>
    var onNewFile: () -> Void
    var onNewFolder: () -> Void
    var onCut: ([URL]) -> Void
    var onCopy: ([URL]) -> Void
    var onPaste: () -> Void
    var onDelete: ([URL]) -> Void
    var onOpen: (URL) -> Void
    var onCopyPath: ([URL]) -> Void
    var onRunLauncher: (Launcher, URL) -> Void
}

/// AppKit-backed file table — selection, sort headers, drag-drop move, context menu.
struct FileTableView: NSViewRepresentable {
    var nodes: [FileNode]
    @Binding var selection: Set<URL>
    var sortColumn: AppPreferences.SortColumn
    var sortAscending: Bool
    var onActivate: (URL) -> Void
    var onSort: (AppPreferences.SortColumn) -> Void
    /// Request moving `sources` into `destination` directory (confirm handled upstream).
    var onMoveRequest: ([URL], URL) -> Void
    var contextActions: FileContextActions

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.autoresizingMask = [.width, .height]
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = .init(top: 0, left: 0, bottom: 0, right: 0)
        scroll.scrollerInsets = .init(top: 0, left: 0, bottom: 0, right: 0)

        let table = ContextMenuTableView()
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsColumnSelection = false
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 22
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClick(_:))
        table.style = .inset
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([.move, .copy], forLocal: false)
        table.menuProvider = { [weak coordinator = context.coordinator] row in
            coordinator?.makeContextMenu(clickedRow: row)
        }
        table.onHeaderClick = { [weak coordinator = context.coordinator] columnIndex in
            coordinator?.headerClicked(columnIndex)
        }

        for column in Self.makeColumns() {
            table.addTableColumn(column)
        }

        scroll.documentView = table
        context.coordinator.tableView = table
        context.coordinator.scrollView = scroll
        context.coordinator.updateHeaderTitles(on: table)
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let previousSort = (context.coordinator.parent.sortColumn, context.coordinator.parent.sortAscending)
        let oldCut = context.coordinator.parent.contextActions.cutURLs
        context.coordinator.parent = self
        guard let table = context.coordinator.tableView else { return }

        let oldIDs = context.coordinator.nodes.map(\.url)
        let newIDs = nodes.map(\.url)
        let oldSelection = context.coordinator.lastAppliedSelection
        context.coordinator.nodes = nodes

        let countChanged = oldIDs.count != newIDs.count
        let idsChanged = oldIDs != newIDs
        let sortChanged = previousSort != (sortColumn, sortAscending)

        if idsChanged || sortChanged {
            table.reloadData()
            context.coordinator.relayoutDocument(in: scrollView)
        } else if oldCut != contextActions.cutURLs {
            table.reloadData(
                forRowIndexes: IndexSet(integersIn: 0..<nodes.count),
                columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns)
            )
        }

        context.coordinator.updateHeaderTitles(on: table)
        context.coordinator.relayoutDocument(in: scrollView)
        context.coordinator.applySelection(selection, to: table)

        if countChanged || selection != oldSelection {
            context.coordinator.scrollSelectionIntoView(selection)
        }
    }

    private static func makeColumns() -> [NSTableColumn] {
        let name = NSTableColumn(identifier: .init("name"))
        name.title = "Name"
        name.width = 320
        name.minWidth = 160

        let size = NSTableColumn(identifier: .init("size"))
        size.title = "Size"
        size.width = 90
        size.minWidth = 70

        let modified = NSTableColumn(identifier: .init("modified"))
        modified.title = "Modified"
        modified.width = 160
        modified.minWidth = 120

        return [name, size, modified]
    }

    final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource {
        var parent: FileTableView
        var nodes: [FileNode] = []
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?
        private var applyingSelection = false
        var lastAppliedSelection: Set<URL> = []

        private static let dateFormatter: DateFormatter = {
            let f = DateFormatter()
            f.dateStyle = .medium
            f.timeStyle = .short
            return f
        }()

        init(_ parent: FileTableView) {
            self.parent = parent
            self.nodes = parent.nodes
        }

        /// NSTableView embedded in SwiftUI often keeps a stale document height after
        /// reloadData — force tile/layout so you can scroll to newly added rows.
        func relayoutDocument(in scroll: NSScrollView) {
            guard let table = tableView else { return }
            table.invalidateIntrinsicContentSize()
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<max(table.numberOfRows, 0)))
            table.tile()
            scroll.tile()
            table.layoutSubtreeIfNeeded()
            scroll.layoutSubtreeIfNeeded()
            scroll.reflectScrolledClipView(scroll.contentView)
        }

        func scrollSelectionIntoView(_ selection: Set<URL>) {
            guard tableView != nil, let first = selection.first,
                  let index = nodes.firstIndex(where: { $0.url == first }) else { return }
            // Defer one turn so layout after reload has settled.
            DispatchQueue.main.async { [weak self] in
                guard let self, let table = self.tableView, let scroll = self.scrollView else { return }
                self.relayoutDocument(in: scroll)
                if index < table.numberOfRows {
                    table.scrollRowToVisible(index)
                }
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            nodes.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0, row < nodes.count, let tableColumn else { return nil }
            let node = nodes[row]
            let id = tableColumn.identifier
            let isCut = parent.contextActions.cutURLs.contains(node.url)

            let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView
                ?? makeCell(identifier: id)

            switch id.rawValue {
            case "name":
                cell.imageView?.image = NSImage(
                    systemSymbolName: node.isDirectory ? "folder.fill" : "doc",
                    accessibilityDescription: nil
                )
                cell.textField?.stringValue = node.name
                cell.textField?.textColor = isCut
                    ? .tertiaryLabelColor
                    : (node.isHidden ? .secondaryLabelColor : .labelColor)
                cell.textField?.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            case "size":
                cell.imageView?.image = nil
                if let size = node.size {
                    cell.textField?.stringValue = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
                } else {
                    cell.textField?.stringValue = node.isDirectory ? "—" : ""
                }
                cell.textField?.textColor = isCut ? .tertiaryLabelColor : .secondaryLabelColor
                cell.textField?.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                cell.textField?.alignment = .right
            case "modified":
                cell.imageView?.image = nil
                if let date = node.modified {
                    cell.textField?.stringValue = Self.dateFormatter.string(from: date)
                } else {
                    cell.textField?.stringValue = ""
                }
                cell.textField?.textColor = isCut ? .tertiaryLabelColor : .secondaryLabelColor
                cell.textField?.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            default:
                break
            }
            cell.alphaValue = isCut ? 0.55 : 1.0
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !applyingSelection, let table = notification.object as? NSTableView else { return }
            var urls = Set<URL>()
            for index in table.selectedRowIndexes {
                if index >= 0, index < nodes.count {
                    urls.insert(nodes[index].url)
                }
            }
            if parent.selection != urls {
                parent.selection = urls
            }
        }

        @objc func doubleClick(_ sender: Any?) {
            guard let table = tableView else { return }
            let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
            guard row >= 0, row < nodes.count else { return }
            let url = nodes[row].url
            parent.selection = [url]
            parent.onActivate(url)
        }

        func headerClicked(_ columnIndex: Int) {
            guard let table = tableView,
                  columnIndex >= 0,
                  columnIndex < table.tableColumns.count else { return }
            let id = table.tableColumns[columnIndex].identifier.rawValue
            let column: AppPreferences.SortColumn
            switch id {
            case "name": column = .name
            case "size": column = .size
            case "modified": column = .modified
            default: return
            }
            parent.onSort(column)
        }

        func updateHeaderTitles(on table: NSTableView) {
            for column in table.tableColumns {
                let base: String
                let sortKey: AppPreferences.SortColumn?
                switch column.identifier.rawValue {
                case "name":
                    base = "Name"; sortKey = .name
                case "size":
                    base = "Size"; sortKey = .size
                case "modified":
                    base = "Modified"; sortKey = .modified
                default:
                    continue
                }
                if let sortKey, parent.sortColumn == sortKey {
                    column.title = base + (parent.sortAscending ? " ▲" : " ▼")
                } else {
                    column.title = base
                }
            }
        }

        // MARK: - Drag & drop

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard row >= 0, row < nodes.count else { return nil }
            return nodes[row].url as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard readFileURLs(from: info.draggingPasteboard) != nil else { return [] }

            if dropOperation == .on, row >= 0, row < nodes.count, nodes[row].isDirectory {
                tableView.setDropRow(row, dropOperation: .on)
                return .move
            }
            // Drop into current directory
            tableView.setDropRow(-1, dropOperation: .on)
            return .move
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: any NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard let sources = readFileURLs(from: info.draggingPasteboard), !sources.isEmpty else {
                return false
            }
            let destination: URL
            if dropOperation == .on, row >= 0, row < nodes.count, nodes[row].isDirectory {
                destination = nodes[row].url
            } else {
                destination = parent.contextActions.currentDirectory
            }
            parent.onMoveRequest(sources, destination)
            return true
        }

        private func readFileURLs(from pasteboard: NSPasteboard) -> [URL]? {
            let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [
                .urlReadingFileURLsOnly: true
            ]) as? [URL]
            let standardized = urls?.map { $0.standardizedFileURL }
            return standardized?.isEmpty == false ? standardized : nil
        }

        func applySelection(_ selection: Set<URL>, to table: NSTableView) {
            var indexes = IndexSet()
            for (idx, node) in nodes.enumerated() where selection.contains(node.url) {
                indexes.insert(idx)
            }
            if table.selectedRowIndexes != indexes {
                applyingSelection = true
                table.selectRowIndexes(indexes, byExtendingSelection: false)
                applyingSelection = false
            }
            lastAppliedSelection = selection
        }

        func makeContextMenu(clickedRow: Int) -> NSMenu {
            let actions = parent.contextActions
            let menu = NSMenu()

            // Finder-like: right-click on unselected row selects it.
            var targets: [URL] = []
            if clickedRow >= 0, clickedRow < nodes.count {
                let clicked = nodes[clickedRow].url
                if !parent.selection.contains(clicked) {
                    parent.selection = [clicked]
                    if let table = tableView {
                        applySelection([clicked], to: table)
                    }
                }
                targets = parent.selection.sorted { $0.path < $1.path }
            } else {
                targets = []
            }

            if let first = targets.first {
                menu.addItem(menuItem("Open", action: #selector(ctxOpen(_:)), represented: first))
                menu.addItem(.separator())
            }

            menu.addItem(menuItem("New File", action: #selector(ctxNewFile(_:))))
            menu.addItem(menuItem("New Folder", action: #selector(ctxNewFolder(_:))))
            menu.addItem(.separator())

            let cutItem = menuItem("Cut", action: #selector(ctxCut(_:)), key: "x")
            cutItem.isEnabled = !targets.isEmpty
            menu.addItem(cutItem)

            let copyItem = menuItem("Copy", action: #selector(ctxCopy(_:)), key: "c")
            copyItem.isEnabled = !targets.isEmpty
            menu.addItem(copyItem)

            let pasteItem = menuItem("Paste", action: #selector(ctxPaste(_:)), key: "v")
            pasteItem.isEnabled = actions.canPaste
            menu.addItem(pasteItem)

            let deleteItem = NSMenuItem(
                title: "Delete",
                action: #selector(ctxDelete(_:)),
                keyEquivalent: "\u{08}" // Backspace → ⌘⌫
            )
            deleteItem.target = self
            deleteItem.keyEquivalentModifierMask = [.command]
            deleteItem.isEnabled = !targets.isEmpty
            menu.addItem(deleteItem)

            if !targets.isEmpty {
                menu.addItem(.separator())
                menu.addItem(menuItem("Copy Path", action: #selector(ctxCopyPath(_:))))
            }

            if !actions.launchers.isEmpty {
                menu.addItem(.separator())
                let launchMenu = NSMenu(title: "Open With")
                for launcher in actions.launchers {
                    let item = NSMenuItem(
                        title: launcher.title,
                        action: #selector(ctxLauncher(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = launcher
                    launchMenu.addItem(item)
                }
                let openWith = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
                openWith.submenu = launchMenu
                // Enable when we have a target (selection or current folder via empty click).
                openWith.isEnabled = true
                menu.addItem(openWith)
            }

            // Stash targets for action handlers
            contextTargets = targets
            return menu
        }

        private var contextTargets: [URL] = []

        private func menuItem(
            _ title: String,
            action: Selector,
            represented: Any? = nil,
            key: String = ""
        ) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = key.isEmpty ? [] : [.command]
            item.target = self
            item.representedObject = represented
            return item
        }

        @objc func ctxOpen(_ sender: Any?) {
            if let url = (sender as? NSMenuItem)?.representedObject as? URL {
                parent.contextActions.onOpen(url)
            } else if let first = contextTargets.first {
                parent.contextActions.onOpen(first)
            }
        }

        @objc func ctxNewFile(_ sender: Any?) { parent.contextActions.onNewFile() }
        @objc func ctxNewFolder(_ sender: Any?) { parent.contextActions.onNewFolder() }

        @objc func ctxCut(_ sender: Any?) {
            parent.contextActions.onCut(contextTargets)
        }

        @objc func ctxCopy(_ sender: Any?) {
            parent.contextActions.onCopy(contextTargets)
        }

        @objc func ctxPaste(_ sender: Any?) {
            parent.contextActions.onPaste()
        }

        @objc func ctxDelete(_ sender: Any?) {
            parent.contextActions.onDelete(contextTargets)
        }

        @objc func ctxCopyPath(_ sender: Any?) {
            parent.contextActions.onCopyPath(contextTargets)
        }

        @objc func ctxLauncher(_ sender: Any?) {
            guard let item = sender as? NSMenuItem,
                  let launcher = item.representedObject as? Launcher else { return }
            let target = contextTargets.first ?? parent.contextActions.currentDirectory
            parent.contextActions.onRunLauncher(launcher, target)
        }

        private func makeCell(identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = identifier

            let text = NSTextField(labelWithString: "")
            text.drawsBackground = false
            text.isBordered = false
            text.lineBreakMode = .byTruncatingMiddle
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(text)
            cell.textField = text

            if identifier.rawValue == "name" {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(image)
                cell.imageView = image
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    image.widthAnchor.constraint(equalToConstant: 14),
                    image.heightAnchor.constraint(equalToConstant: 14),
                    text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                    text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            } else {
                NSLayoutConstraint.activate([
                    text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
            }
            return cell
        }
    }
}

/// NSTableView with context menu + clickable sort headers.
private final class ContextMenuTableView: NSTableView {
    var menuProvider: ((Int) -> NSMenu?)?
    var onHeaderClick: ((Int) -> Void)?

    override var headerView: NSTableHeaderView? {
        get { super.headerView }
        set {
            if let existing = newValue as? SortableHeaderView {
                super.headerView = existing
            } else if let newValue {
                let header = SortableHeaderView(frame: newValue.frame)
                header.onClick = { [weak self] column in
                    self?.onHeaderClick?(column)
                }
                super.headerView = header
            } else {
                super.headerView = nil
            }
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if !(headerView is SortableHeaderView) {
            let header = SortableHeaderView(frame: headerView?.frame ?? .zero)
            header.onClick = { [weak self] column in
                self?.onHeaderClick?(column)
            }
            headerView = header
        } else if let header = headerView as? SortableHeaderView {
            header.onClick = { [weak self] column in
                self?.onHeaderClick?(column)
            }
        }
    }

    override var intrinsicContentSize: NSSize {
        let header = headerView?.frame.height ?? 0
        let count = CGFloat(max(numberOfRows, 0))
        let rows = count * (rowHeight + intercellSpacing.height)
        return NSSize(width: NSView.noIntrinsicMetric, height: header + rows + 8)
    }

    override func reloadData() {
        super.reloadData()
        invalidateIntrinsicContentSize()
        enclosingScrollView?.tile()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        return menuProvider?(row)
    }
}

private final class SortableHeaderView: NSTableHeaderView {
    var onClick: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let column = self.column(at: point)
        if column >= 0 {
            onClick?(column)
        }
        super.mouseDown(with: event)
    }
}
