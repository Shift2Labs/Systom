import AppKit
import SwiftUI

/// AppKit-backed file table — selection, sort headers, drag-drop move, context menu.
struct FileTableView: NSViewRepresentable {
    var nodes: [FileNode]
    @Binding var selection: Set<URL>
    var sortColumn: AppPreferences.SortColumn
    var sortAscending: Bool
    var listZoom: Double = ZoomLogic.default
    var onActivate: (URL) -> Void
    var onSort: (AppPreferences.SortColumn) -> Void
    /// Request moving `sources` into `destination` directory (confirm handled upstream).
    var onMoveRequest: ([URL], URL) -> Void
    var contextActions: FileContextActions

    private var listMetrics: ZoomLogic.ListMetrics {
        ZoomLogic.ListMetrics.at(listZoom)
    }

    func makeCoordinator() -> FileTableViewCoordinator {
        FileTableViewCoordinator(self)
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
        let metrics = listMetrics
        table.rowHeight = metrics.rowHeight
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.target = context.coordinator
        table.doubleAction = #selector(FileTableViewCoordinator.doubleClick(_:))
        table.style = .inset
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 0, height: metrics.intercellHeight)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([.move, .copy], forLocal: false)
        table.menuProvider = { [weak coordinator = context.coordinator] row in
            coordinator?.makeContextMenu(clickedRow: row)
        }
        table.onHeaderClick = { [weak coordinator = context.coordinator] columnIndex in
            coordinator?.headerClicked(columnIndex)
        }
        table.onReturnKey = { [weak coordinator = context.coordinator] in
            coordinator?.beginRenameForSelection()
        }
        table.onClickSelectedForRename = { [weak coordinator = context.coordinator] in
            coordinator?.beginRenameForSelection()
        }
        table.onSpaceKey = { [weak coordinator = context.coordinator] in
            coordinator?.toggleQuickLook()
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
        let previousZoom = context.coordinator.parent.listZoom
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
        let zoomChanged = abs(previousZoom - listZoom) > 0.000_1
        let metrics = listMetrics

        if zoomChanged {
            // Preserve scroll position while row heights change with zoom.
            let clip = scrollView.contentView
            let savedOrigin = clip.bounds.origin
            table.rowHeight = metrics.rowHeight
            table.intercellSpacing = NSSize(width: 0, height: metrics.intercellHeight)
            table.reloadData()
            context.coordinator.relayoutDocument(in: scrollView)
            clip.scroll(to: savedOrigin)
            scrollView.reflectScrolledClipView(clip)
        }

        // Don't blow away an in-progress inline rename.
        if context.coordinator.isRenaming {
            if selection != oldSelection {
                context.coordinator.applySelection(selection, to: table)
            }
            return
        }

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
}

/// Table data source / delegate kept outside `FileTableView` so the representable
/// stays under SwiftLint `type_body_length`.
final class FileTableViewCoordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource, NSTextFieldDelegate {
        var parent: FileTableView
        var nodes: [FileNode] = []
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?
        private var applyingSelection = false
        var lastAppliedSelection: Set<URL> = []
        private(set) var isRenaming = false
        /// True while we are forcing first-responder onto the rename field (ignore spurious end-editing).
        private var isActivatingRename = false
        private var renameURL: URL?
        private var renameOriginalName: String?
        private var renameRow: Int = -1
        private weak var renameField: NSTextField?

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
            let metrics = ZoomLogic.ListMetrics.at(parent.listZoom)

            let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView
                ?? makeCell(identifier: id)

            switch id.rawValue {
            case "name":
                let symbol: String
                if node.isSymbolicLink {
                    symbol = "link"
                } else {
                    symbol = node.isDirectory ? "folder.fill" : "doc"
                }
                let iconDescription: String
                if node.isSymbolicLink {
                    iconDescription = "Symbolic link"
                } else if node.isDirectory {
                    iconDescription = "Folder"
                } else {
                    iconDescription = "Document"
                }
                let symbolConfig = NSImage.SymbolConfiguration(pointSize: metrics.iconSize, weight: .regular)
                cell.imageView?.image = NSImage(
                    systemSymbolName: symbol,
                    accessibilityDescription: iconDescription
                )?.withSymbolConfiguration(symbolConfig)
                cell.imageView?.setAccessibilityElement(false)
                applyIconSize(metrics.iconSize, on: cell)
                // Don't clobber the field mid-rename.
                if !(isRenaming && renameURL == node.url) {
                    cell.textField?.stringValue = node.name
                    cell.textField?.isEditable = false
                    cell.textField?.isBordered = false
                    cell.textField?.drawsBackground = false
                }
                cell.textField?.textColor = isCut
                    ? .tertiaryLabelColor
                    : (node.isHidden ? .secondaryLabelColor : .labelColor)
                cell.textField?.font = .monospacedSystemFont(ofSize: metrics.nameFontSize, weight: .regular)
                cell.textField?.delegate = self
                cell.textField?.target = self
                cell.textField?.action = #selector(renameFieldAction(_:))
                cell.textField?.setAccessibilityElement(false)
                configureCloudBadge(on: cell, for: node, size: metrics.badgeSize)
            case "size":
                cell.imageView?.image = nil
                if let size = node.size {
                    cell.textField?.stringValue = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
                } else {
                    cell.textField?.stringValue = node.isDirectory ? "—" : ""
                }
                cell.textField?.textColor = isCut ? .tertiaryLabelColor : .secondaryLabelColor
                cell.textField?.font = .monospacedSystemFont(ofSize: metrics.secondaryFontSize, weight: .regular)
                cell.textField?.alignment = .right
                cell.textField?.setAccessibilityElement(false)
            case "modified":
                cell.imageView?.image = nil
                if let date = node.modified {
                    cell.textField?.stringValue = Self.dateFormatter.string(from: date)
                } else {
                    cell.textField?.stringValue = ""
                }
                cell.textField?.textColor = isCut ? .tertiaryLabelColor : .secondaryLabelColor
                cell.textField?.font = .monospacedSystemFont(ofSize: metrics.secondaryFontSize, weight: .regular)
                cell.textField?.setAccessibilityElement(false)
            default:
                break
            }
            cell.alphaValue = isCut ? 0.55 : 1.0
            // Row-level VoiceOver announcement: name, kind, size, modified (+ cloud).
            cell.setAccessibilityElement(true)
            cell.setAccessibilityRole(.row)
            cell.setAccessibilityLabel(node.accessibilityLabel)
            return cell
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let id = NSUserInterfaceItemIdentifier("systom.row")
            let rowView = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableRowView)
                ?? NSTableRowView()
            rowView.identifier = id
            if row >= 0, row < nodes.count {
                let node = nodes[row]
                rowView.setAccessibilityElement(true)
                rowView.setAccessibilityRole(.row)
                rowView.setAccessibilityLabel(node.accessibilityLabel)
            }
            return rowView
        }

        private func applyIconSize(_ size: CGFloat, on cell: NSTableCellView) {
            guard let imageView = cell.imageView else { return }
            for constraint in imageView.constraints where
                constraint.firstAttribute == .width || constraint.firstAttribute == .height {
                constraint.constant = size
            }
        }

        private func configureCloudBadge(on cell: NSTableCellView, for node: FileNode, size: CGFloat) {
            let tag = 0xC10D
            let existing = cell.viewWithTag(tag) as? NSImageView
            guard let badgeName = node.cloudDownloadState.badgeSystemImage else {
                existing?.isHidden = true
                existing?.image = nil
                return
            }
            let badge = existing ?? {
                let view = NSImageView()
                view.tag = tag
                view.translatesAutoresizingMaskIntoConstraints = false
                view.contentTintColor = .secondaryLabelColor
                cell.addSubview(view)
                NSLayoutConstraint.activate([
                    view.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    view.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    view.widthAnchor.constraint(equalToConstant: size),
                    view.heightAnchor.constraint(equalToConstant: size),
                ])
                return view
            }()
            badge.isHidden = false
            for constraint in badge.constraints where
                constraint.firstAttribute == .width || constraint.firstAttribute == .height {
                constraint.constant = size
            }
            let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            badge.image = NSImage(
                systemSymbolName: badgeName,
                accessibilityDescription: node.cloudDownloadState.statusPhrase
            )?.withSymbolConfiguration(config)
            badge.setAccessibilityElement(false)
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
            if QuickLookController.shared.isVisible {
                QuickLookController.shared.setURLs(Array(urls).sorted { $0.path < $1.path })
            }
        }

        func toggleQuickLook() {
            let urls = parent.selection.sorted { $0.path < $1.path }
            guard !urls.isEmpty else { return }
            QuickLookController.shared.toggle(urls: urls)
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
            draggingSession session: NSDraggingSession,
            willBeginAt screenPoint: NSPoint,
            forRowIndexes rowIndexes: IndexSet
        ) {
            (tableView as? ContextMenuTableView)?.noteDragStarted()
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

            let protected = actions.protectedURLs
            let canRename = FileContextPolicy.canRename(targets, protected: protected)
            let canMutate = FileContextPolicy.canMutate(targets, protected: protected)

            if let first = targets.first {
                menu.addItem(menuItem("Open", action: #selector(ctxOpen(_:)), represented: first))
                let renameItem = menuItem("Rename", action: #selector(ctxRename(_:)), key: "\r")
                renameItem.isEnabled = canRename
                renameItem.keyEquivalentModifierMask = []
                menu.addItem(renameItem)

                let dupItem = menuItem("Duplicate", action: #selector(ctxDuplicate(_:)), key: "d")
                dupItem.isEnabled = canMutate
                menu.addItem(dupItem)

                let infoItem = menuItem("Get Info", action: #selector(ctxGetInfo(_:)), key: "i")
                infoItem.isEnabled = !targets.isEmpty
                menu.addItem(infoItem)

                let compressMenu = NSMenu(title: "Compress")
                for format in ArchiveOps.Format.allCases {
                    let item = NSMenuItem(
                        title: format.title,
                        action: #selector(ctxCompress(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = format.rawValue
                    if format == .gzip {
                        item.isEnabled = targets.count == 1
                    }
                    compressMenu.addItem(item)
                }
                let compress = NSMenuItem(title: "Compress", action: nil, keyEquivalent: "")
                compress.submenu = compressMenu
                compress.isEnabled = canMutate
                menu.addItem(compress)

                let extractable = targets.filter { ArchiveOps.isArchive($0) }
                let extractItem = menuItem("Extract Here", action: #selector(ctxExtract(_:)))
                extractItem.isEnabled = !extractable.isEmpty
                menu.addItem(extractItem)

                menu.addItem(.separator())
            }

            menu.addItem(menuItem("New File", action: #selector(ctxNewFile(_:))))
            menu.addItem(menuItem("New Folder", action: #selector(ctxNewFolder(_:))))
            menu.addItem(.separator())

            let cutItem = menuItem("Cut", action: #selector(ctxCut(_:)), key: "x")
            cutItem.isEnabled = canMutate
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
            deleteItem.isEnabled = canMutate
            menu.addItem(deleteItem)

            if !targets.isEmpty {
                menu.addItem(.separator())
                menu.addItem(menuItem("Copy Path", action: #selector(ctxCopyPath(_:))))
            }

            // Empty background stages the current folder; item click stages the selection.
            menu.addItem(menuItem("Add to Selection", action: #selector(ctxAddToSelection(_:))))

            // Empty background = current folder; item click uses the clicked row's kind.
            let openWithIsDirectory =
                (clickedRow >= 0 && clickedRow < nodes.count)
                ? nodes[clickedRow].isDirectory
                : true
            let openWithItems = OpenWithMenuItem.menuItems(
                launchers: actions.launchers,
                isDirectory: openWithIsDirectory,
                includeHarnesses: openWithIsDirectory
            )
            if !openWithItems.isEmpty {
                menu.addItem(.separator())
                let launchMenu = NSMenu(title: "Open With")
                for option in openWithItems {
                    let item = NSMenuItem(
                        title: option.title,
                        action: #selector(ctxOpenWith(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = option.id
                    launchMenu.addItem(item)
                }
                let openWith = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
                openWith.submenu = launchMenu
                openWith.isEnabled = true
                menu.addItem(openWith)
            }

            // Stash targets for action handlers
            contextTargets = targets
            contextOpenWithIsDirectory = openWithIsDirectory
            return menu
        }

        private var contextTargets: [URL] = []
        private var contextOpenWithIsDirectory: Bool = true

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

        @objc func ctxRename(_ sender: Any?) {
            beginRenameForSelection()
        }

        @objc func ctxNewFile(_ sender: Any?) {
            parent.contextActions.onNewFile(parent.contextActions.currentDirectory)
        }

        @objc func ctxNewFolder(_ sender: Any?) {
            parent.contextActions.onNewFolder(parent.contextActions.currentDirectory)
        }

        func beginRenameForSelection() {
            if isRenaming {
                // Visual rename without a field editor — recover instead of no-oping.
                activateRenameField(retry: 0)
                return
            }
            let url: URL?
            if parent.selection.count == 1 {
                url = parent.selection.first
            } else if contextTargets.count == 1 {
                url = contextTargets.first
            } else {
                url = nil
            }
            guard let url,
                  let row = nodes.firstIndex(where: { $0.url == url }),
                  let table = tableView else { return }

            parent.selection = [url]
            applySelection([url], to: table)

            let nameColumn = table.column(withIdentifier: .init("name"))
            guard nameColumn >= 0 else { return }
            table.scrollRowToVisible(row)
            guard let cell = table.view(atColumn: nameColumn, row: row, makeIfNecessary: true) as? NSTableCellView,
                  let field = cell.textField else { return }

            isRenaming = true
            renameURL = url
            renameOriginalName = nodes[row].name
            renameRow = row
            renameField = field
            prepareRenameField(field, name: nodes[row].name)

            // Context-menu dismissal (and delayed click-to-rename) can steal first responder
            // if we activate synchronously — defer until the run loop is quiet.
            DispatchQueue.main.async { [weak self] in
                self?.activateRenameField(retry: 0)
            }
        }

        private func prepareRenameField(_ field: NSTextField, name: String) {
            field.refusesFirstResponder = false
            field.isEnabled = true
            field.isEditable = true
            field.isSelectable = true
            field.isBordered = true
            field.drawsBackground = true
            field.backgroundColor = .textBackgroundColor
            field.stringValue = name
            // Allow VoiceOver / focus systems to target the field while editing.
            field.setAccessibilityElement(true)
        }

        private func activateRenameField(retry: Int) {
            guard isRenaming,
                  let table = tableView,
                  let field = renameField,
                  renameRow >= 0,
                  renameRow < nodes.count else { return }

            isActivatingRename = true
            table.window?.makeKeyAndOrderFront(nil)
            let accepted = table.window?.makeFirstResponder(field) == true
            if accepted, field.currentEditor() != nil {
                selectRenameText(in: field, row: renameRow)
                DispatchQueue.main.async { [weak self] in
                    self?.isActivatingRename = false
                }
                return
            }

            if retry < 4 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(retry + 1)) { [weak self] in
                    self?.activateRenameField(retry: retry + 1)
                }
                return
            }

            isActivatingRename = false
            // Gave up — don't leave a non-typing "rename mode" shell.
            let original = renameOriginalName ?? field.stringValue
            endRenameUI()
            field.stringValue = original
            table.window?.makeFirstResponder(table)
        }

        private func selectRenameText(in field: NSTextField, row: Int) {
            guard row >= 0, row < nodes.count else {
                field.currentEditor()?.selectAll(nil)
                return
            }
            let name = nodes[row].name
            guard let editor = field.currentEditor() else {
                field.selectText(nil)
                return
            }
            // Select stem for files with extensions; whole name for folders / dotfiles.
            if !nodes[row].isDirectory,
               let dot = name.lastIndex(of: "."),
               dot != name.startIndex {
                let stemEnd = name.distance(from: name.startIndex, to: dot)
                editor.selectedRange = NSRange(location: 0, length: stemEnd)
            } else {
                editor.selectAll(nil)
            }
        }

        @objc func renameFieldAction(_ sender: Any?) {
            commitRename(save: true)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard isRenaming, !isActivatingRename else { return }
            // NSTextMovement from userInfo: Return commits, Escape cancels via cancelOperation.
            let movement = (obj.userInfo?["NSTextMovement"] as? Int) ?? 0
            if movement == NSTextMovement.cancel.rawValue {
                commitRename(save: false)
            } else {
                commitRename(save: true)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                commitRename(save: false)
                return true
            }
            return false
        }

        private func commitRename(save: Bool) {
            guard isRenaming, let url = renameURL, let field = renameField else {
                endRenameUI()
                return
            }
            let newName = field.stringValue
            let original = renameOriginalName ?? ""
            endRenameUI()

            guard save else {
                field.stringValue = original
                tableView?.window?.makeFirstResponder(tableView)
                return
            }
            let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == original {
                field.stringValue = original
                tableView?.window?.makeFirstResponder(tableView)
                return
            }
            parent.contextActions.onRename(url, trimmed)
            tableView?.window?.makeFirstResponder(tableView)
        }

        private func endRenameUI() {
            isActivatingRename = false
            if let field = renameField {
                field.isEditable = false
                field.isBordered = false
                field.drawsBackground = false
                field.setAccessibilityElement(false)
            }
            isRenaming = false
            renameURL = nil
            renameOriginalName = nil
            renameRow = -1
            renameField = nil
        }

        @objc func ctxCut(_ sender: Any?) {
            parent.contextActions.onCut(contextTargets)
        }

        @objc func ctxCopy(_ sender: Any?) {
            parent.contextActions.onCopy(contextTargets)
        }

        @objc func ctxPaste(_ sender: Any?) {
            parent.contextActions.onPaste(parent.contextActions.currentDirectory)
        }

        @objc func ctxDelete(_ sender: Any?) {
            parent.contextActions.onDelete(contextTargets)
        }

        @objc func ctxDuplicate(_ sender: Any?) {
            parent.contextActions.onDuplicate(contextTargets)
        }

        @objc func ctxGetInfo(_ sender: Any?) {
            parent.contextActions.onGetInfo(contextTargets)
        }

        @objc func ctxCompress(_ sender: Any?) {
            guard let raw = (sender as? NSMenuItem)?.representedObject as? String,
                  let format = ArchiveOps.Format(rawValue: raw) else { return }
            parent.contextActions.onCompress(contextTargets, format)
        }

        @objc func ctxExtract(_ sender: Any?) {
            parent.contextActions.onExtract(contextTargets.filter { ArchiveOps.isArchive($0) })
        }

        @objc func ctxCopyPath(_ sender: Any?) {
            parent.contextActions.onCopyPath(contextTargets)
        }

        @objc func ctxAddToSelection(_ sender: Any?) {
            let urls = contextTargets.isEmpty
                ? [parent.contextActions.currentDirectory]
                : contextTargets
            parent.contextActions.onAddToSelection(urls)
        }

        @objc func ctxOpenWith(_ sender: Any?) {
            guard let item = sender as? NSMenuItem,
                  let optionID = item.representedObject as? String else { return }
            let options = OpenWithMenuItem.menuItems(
                launchers: parent.contextActions.launchers,
                isDirectory: contextOpenWithIsDirectory,
                includeHarnesses: contextOpenWithIsDirectory
            )
            guard let option = options.first(where: { $0.id == optionID }) else { return }
            let urls: [URL]
            switch option {
            case .harness:
                let dirs = contextTargets.filter { url in
                    var isDir: ObjCBool = false
                    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                        && isDir.boolValue
                }
                if dirs.isEmpty {
                    urls = [contextTargets.first ?? parent.contextActions.currentDirectory]
                } else {
                    urls = dirs
                }
            case .launcher:
                urls = [contextTargets.first ?? parent.contextActions.currentDirectory]
            }
            parent.contextActions.onOpenWith(option.target, urls)
        }

        private func makeCell(identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = identifier

            let text = NSTextField(string: "")
            text.drawsBackground = false
            text.isBordered = false
            text.isEditable = false
            text.isSelectable = true
            text.focusRingType = .default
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
                    // Leave room for an optional iCloud download badge.
                    text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -20),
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

/// NSTableView with context menu + clickable sort headers.
private final class ContextMenuTableView: NSTableView {
    var menuProvider: ((Int) -> NSMenu?)?
    var onHeaderClick: ((Int) -> Void)?
    var onReturnKey: (() -> Void)?
    var onSpaceKey: (() -> Void)?
    /// Fired after a delayed single-click on an already-selected row (Finder-like rename).
    var onClickSelectedForRename: (() -> Void)?

    private var pendingRenameWorkItem: DispatchWorkItem?
    private var armedRenameRow: Int = -1
    private var mouseDownPoint: NSPoint = .zero
    private var suppressRenameForDrag = false

    private func cancelPendingRename() {
        pendingRenameWorkItem?.cancel()
        pendingRenameWorkItem = nil
        armedRenameRow = -1
        suppressRenameForDrag = false
    }

    func noteDragStarted() {
        suppressRenameForDrag = true
        pendingRenameWorkItem?.cancel()
        pendingRenameWorkItem = nil
        armedRenameRow = -1
    }

    override func keyDown(with event: NSEvent) {
        cancelPendingRename()
        // Return / Enter → rename (Finder-like), when not already editing.
        if event.keyCode == 36 || event.keyCode == 76,
           !(window?.firstResponder is NSText) {
            onReturnKey?()
            return
        }
        // Space → Quick Look (skip while renaming / typing).
        if event.charactersIgnoringModifiers == " ",
           !(window?.firstResponder is NSText) {
            onSpaceKey?()
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        // Double-click (or any new click) cancels a pending slow-click rename.
        cancelPendingRename()

        // While the field editor is active, let AppKit handle clicks normally.
        if window?.firstResponder is NSText {
            super.mouseDown(with: event)
            return
        }

        let point = convert(event.locationInWindow, from: nil)
        mouseDownPoint = point
        let row = self.row(at: point)
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let alreadySoleSelection =
            event.clickCount == 1
            && modifiers.isEmpty
            && row >= 0
            && selectedRowIndexes == IndexSet(integer: row)

        armedRenameRow = alreadySoleSelection ? row : -1
        suppressRenameForDrag = false

        // NSTableView drag-source tracking consumes mouseUp inside mouseDown, so we
        // cannot rely on mouseUp to schedule click-to-rename. Decide after super returns.
        super.mouseDown(with: event)

        guard armedRenameRow >= 0, !suppressRenameForDrag else {
            cancelPendingRename()
            return
        }

        let armed = armedRenameRow
        armedRenameRow = -1

        // Drag moved far enough, or a drag session started.
        let loc = window?.mouseLocationOutsideOfEventStream ?? event.locationInWindow
        let upPoint = convert(loc, from: nil)
        if abs(upPoint.x - mouseDownPoint.x) > 4 || abs(upPoint.y - mouseDownPoint.y) > 4 {
            cancelPendingRename()
            return
        }

        // Still pressing → not a completed click (e.g. stalled tracking).
        guard NSEvent.pressedMouseButtons == 0 else {
            cancelPendingRename()
            return
        }

        guard selectedRowIndexes == IndexSet(integer: armed) else {
            cancelPendingRename()
            return
        }

        // Wait past the double-click interval so a double-click open wins.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRenameWorkItem = nil
            guard self.selectedRowIndexes == IndexSet(integer: armed),
                  !(self.window?.firstResponder is NSText) else { return }
            self.onClickSelectedForRename?()
        }
        pendingRenameWorkItem = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + NSEvent.doubleClickInterval + 0.05,
            execute: work
        )
    }

    override func mouseDragged(with event: NSEvent) {
        if armedRenameRow >= 0 {
            let point = convert(event.locationInWindow, from: nil)
            if abs(point.x - mouseDownPoint.x) > 4 || abs(point.y - mouseDownPoint.y) > 4 {
                suppressRenameForDrag = true
                pendingRenameWorkItem?.cancel()
                pendingRenameWorkItem = nil
            }
        }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount >= 2 {
            cancelPendingRename()
        }
        super.mouseUp(with: event)
    }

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
