import AppKit

/// The archive: every closed note, searchable, with a preview. Notes can be put back or deleted.
final class ArchiveWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate,
    NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation, NSToolbarItemValidation, NSMenuDelegate {

    private let store: NoteStore
    private weak var notes: NotesController?
    private var results: [Note] = []
    private var terms: [String] = []
    /// Only notes with a date stamp (`:now`, `:today`) in this span are listed.
    private(set) var dateFilter: StampFilter = .any
    private lazy var dateItem = makeDateItem()

    private let tableView = ArchiveTableView()
    private let preview = NoteTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    private let previewScroll = NSScrollView()
    private let metaLabel = NSTextField(labelWithString: "")
    private let paper = PaperView()
    private let emptyTitle = NSTextField(labelWithString: "")
    private let emptyDetail = NSTextField(labelWithString: "")
    private let searchItem = NSSearchToolbarItem(itemIdentifier: .archiveSearch)

    init(store: NoteStore, notes: NotesController) {
        self.store = store
        self.notes = notes
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.title = "Archive"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 560, height: 320)
        window.toolbarStyle = .unified
        super.init(window: window)
        window.delegate = self

        let split = NSSplitViewController()
        let sidebar = NSSplitViewItem(sidebarWithViewController: makeListController())
        sidebar.minimumThickness = 230
        sidebar.maximumThickness = 420
        sidebar.canCollapse = false
        split.addSplitViewItem(sidebar)
        let detail = NSSplitViewItem(viewController: makeDetailController())
        detail.minimumThickness = 300
        split.addSplitViewItem(detail)
        window.contentViewController = split
        window.setContentSize(NSSize(width: 780, height: 500))

        let toolbar = NSToolbar(identifier: "SticklerArchiveToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        searchItem.searchField.placeholderString = "Search Archive"
        searchItem.searchField.delegate = self
        searchItem.searchField.sendsSearchStringImmediately = true
        searchItem.searchField.target = self
        searchItem.searchField.action = #selector(searchChanged(_:))

        window.center()
        window.setFrameAutosaveName("SticklerArchiveWindow")
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged(_:)),
                                               name: .noteStoreDidChange, object: store)
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Views

    private func makeListController() -> NSViewController {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("note"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.rowHeight = 50
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(restoreSelection(_:))
        tableView.onRestore = { [weak self] in self?.restoreSelection(nil) }
        tableView.onDelete = { [weak self] in self?.deleteSelection(nil) }

        let menu = NSMenu()
        menu.addItem(withTitle: "Put Back on Desktop", action: #selector(restoreSelection(_:)), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Export…", action: #selector(exportNote(_:)), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Delete…", action: #selector(deleteSelection(_:)), keyEquivalent: "").target = self
        tableView.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = true

        let controller = NSViewController()
        controller.view = scroll
        return controller
    }

    private func makeDetailController() -> NSViewController {

        metaLabel.font = .systemFont(ofSize: 11)
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.alignment = .center
        metaLabel.lineBreakMode = .byTruncatingTail

        preview.isEditable = false
        preview.isSelectable = true
        preview.textContainerInset = NSSize(width: 26, height: 12)
        previewScroll.documentView = preview
        previewScroll.drawsBackground = false
        previewScroll.hasVerticalScroller = true
        previewScroll.autohidesScrollers = true
        previewScroll.automaticallyAdjustsContentInsets = false
        // The clip view resizes the text by the change in its own width, so a text view that
        // starts wider than the (still zero-sized) pane stays too wide and lines run off the
        // right edge. Keep the text exactly as wide as the visible pane instead.
        previewScroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(previewClipResized(_:)),
                                               name: NSView.frameDidChangeNotification, object: previewScroll.contentView)

        emptyTitle.font = .systemFont(ofSize: 17, weight: .semibold)
        emptyTitle.textColor = .secondaryLabelColor
        emptyTitle.alignment = .center
        emptyDetail.font = .systemFont(ofSize: 13)
        emptyDetail.textColor = .tertiaryLabelColor
        emptyDetail.alignment = .center
        let emptyStack = NSStackView(views: [emptyTitle, emptyDetail])
        emptyStack.orientation = .vertical
        emptyStack.spacing = 6

        for view in [metaLabel, previewScroll, emptyStack] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            paper.addSubview(view)
        }
        let safe = paper.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            metaLabel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            metaLabel.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: 26),
            metaLabel.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -26),
            previewScroll.topAnchor.constraint(equalTo: metaLabel.bottomAnchor, constant: 4),
            previewScroll.leadingAnchor.constraint(equalTo: paper.leadingAnchor),
            previewScroll.trailingAnchor.constraint(equalTo: paper.trailingAnchor),
            previewScroll.bottomAnchor.constraint(equalTo: paper.bottomAnchor),
            emptyStack.centerXAnchor.constraint(equalTo: paper.centerXAnchor),
            emptyStack.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            emptyStack.leadingAnchor.constraint(greaterThanOrEqualTo: paper.leadingAnchor, constant: 24),
        ])

        let controller = NSViewController()
        controller.view = paper
        return controller
    }

    @objc private func previewClipResized(_ notification: Notification) {
        fitPreviewWidth()
    }

    private func fitPreviewWidth() {
        let width = previewScroll.contentView.bounds.width
        guard preview.frame.width != width else { return }
        preview.setFrameSize(NSSize(width: width, height: preview.frame.height))
    }

    // MARK: Data

    @objc private func storeChanged(_ notification: Notification) {
        guard let id = notification.userInfo?["id"] as? UUID else { return reload() }
        let wasListed = results.contains { $0.id == id }
        let isArchived = store.note(id)?.isArchived ?? false
        if wasListed || isArchived { reload() }
    }

    private func reload() {
        let selected = Set(selectedNotes.map(\.id))
        let all = store.archivedNotes
        let filter = dateFilter
        let now = Date()
        results = terms.isEmpty && filter == .any ? all
            : all.filter { (terms.isEmpty || $0.matches(terms)) && filter.matches($0, now: now) }
        tableView.reloadData()
        let rows = IndexSet(results.indices.filter { selected.contains(results[$0].id) })
        tableView.selectRowIndexes(rows, byExtendingSelection: false)
        if rows.isEmpty, !results.isEmpty, !terms.isEmpty || filter != .any || selected.isEmpty {
            tableView.selectRowIndexes([0], byExtendingSelection: false)
        }
        let total = all.count == 1 ? "1 note" : "\(all.count) notes"
        var subtitle = all.isEmpty ? "" : (terms.isEmpty && filter == .any ? total : "\(results.count) of \(total)")
        if !all.isEmpty, filter != .any { subtitle += "  ·  " + filter.title }
        window?.subtitle = subtitle
        hasArchivedTags = all.contains { !$0.tags.isEmpty }
        dateItem.image = NSImage(systemSymbolName: filter == .any ? "calendar" : "calendar.badge.checkmark",
                                 accessibilityDescription: "Date")
        dateItem.toolTip = filter == .any ? "Show notes with a date stamp in a span of days"
            : "Showing notes with a date stamp: \(filter.title)"
        updatePreview()
    }

    /// Whether any archived note has a tag. The Tags menu is greyed out when none does.
    private(set) var hasArchivedTags = false {
        didSet { tagsItem?.isEnabled = hasArchivedTags }
    }

    /// The Tags menu in the toolbar.
    private weak var tagsItem: NSMenuToolbarItem?

    /// Whether the Tags menu in the toolbar can be opened.
    var isTagsMenuEnabled: Bool { tagsItem?.isEnabled ?? false }

    private var selectedNotes: [Note] {
        tableView.selectedRowIndexes.compactMap { results.indices.contains($0) ? results[$0] : nil }
    }

    /// Notes the current action applies to: the clicked row if it's outside the selection.
    private var targetNotes: [Note] {
        let clicked = tableView.clickedRow
        if clicked >= 0, results.indices.contains(clicked), !tableView.selectedRowIndexes.contains(clicked) {
            return [results[clicked]]
        }
        return selectedNotes
    }

    private func updatePreview() {
        let selection = selectedNotes
        if selection.count == 1, let note = selection.first {
            showEmptyState(nil, nil)
            let when = note.archivedAt ?? note.modifiedAt
            metaLabel.stringValue = "Archived \(when.formatted(date: .long, time: .shortened))"
            // A link to one of its own headings scrolls the preview to it.
            preview.noteID = note.id
            preview.setContent(NoteDocument.attributedString(note),
                               style: NoteStyle(fontSize: CGFloat(note.fontSize), family: note.font))
            preview.palette = NotePalette.of(note.color)
            paper.color = NotePalette.of(note.color).paper
            preview.setSelectedRange(NSRange(location: 0, length: 0))
            fitPreviewWidth()
            highlightMatches()
        } else if selection.count > 1 {
            showEmptyState("\(selection.count) Notes Selected", nil)
        } else if results.isEmpty && dateFilter != .any {
            let which = terms.isEmpty ? "No archived notes" : "No archived notes that match your search"
            showEmptyState("No Results", dateFilter == .stamped ? "\(which) have a date stamp."
                : "\(which) have a date stamp in that span.")
        } else if results.isEmpty && !terms.isEmpty {
            showEmptyState("No Results", "No archived notes match your search.")
        } else if results.isEmpty {
            showEmptyState("No Archived Notes", "Close a note and it will be kept here.")
        } else {
            showEmptyState("No Note Selected", nil)
        }
    }

    private func showEmptyState(_ title: String?, _ detail: String?) {
        let isEmpty = title != nil
        emptyTitle.stringValue = title ?? ""
        emptyDetail.stringValue = detail ?? ""
        emptyDetail.isHidden = detail == nil
        emptyTitle.superview?.isHidden = !isEmpty
        previewScroll.isHidden = isEmpty
        metaLabel.isHidden = isEmpty
    }

    private func highlightMatches() {
        guard let layout = preview.layoutManager else { return }
        let text = preview.string as NSString
        let full = NSRange(location: 0, length: text.length)
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        var first: NSRange?
        for term in terms {
            var search = full
            while search.length > 0 {
                let found = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: search)
                guard found.location != NSNotFound, found.length > 0 else { break }
                layout.addTemporaryAttribute(.backgroundColor, value: NSColor.controlAccentColor.withAlphaComponent(0.28),
                                             forCharacterRange: found)
                if first == nil || found.location < first!.location { first = found }
                search = NSRange(location: NSMaxRange(found), length: text.length - NSMaxRange(found))
            }
        }
        preview.scrollRangeToVisible(first ?? NSRange(location: 0, length: 0))
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("ArchiveCell")
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? ArchiveCellView ?? ArchiveCellView(identifier: id)
        cell.configure(with: results[row])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePreview()
    }

    // MARK: Actions

    @objc func searchChanged(_ sender: NSSearchField) {
        terms = sender.stringValue.split(whereSeparator: \.isWhitespace).map(String.init)
        reload()
    }

    /// The Tags menu lists every tag in the archive, most used first; a tick shows it's
    /// being filtered by.
    private func updateTagMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let tags = TagCount.counting(store.tagLists(archivedOnly: true))
        guard !tags.isEmpty else {
            menu.addItem(withTitle: "No Tags in the Archive", action: nil, keyEquivalent: "").isEnabled = false
            return
        }
        for tag in tags {
            let item = menu.addItem(withTitle: "#" + tag.name, action: #selector(toggleTag(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = tag.name
            item.badge = NSMenuItemBadge(count: tag.count)
            item.state = tagTermIndex(tag.name) != nil ? .on : .off
        }
    }

    private func tagTermIndex(_ name: String) -> Int? {
        terms.firstIndex { $0.hasPrefix("#") && TagParser.key(String($0.dropFirst())) == TagParser.key(name) }
    }

    /// Adds `#tag` to the search, or takes it out again.
    @objc func toggleTag(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        var words = terms
        if let i = tagTermIndex(name) { words.remove(at: i) } else { words.append("#" + name) }
        let field = searchItem.searchField
        field.stringValue = words.joined(separator: " ")
        searchChanged(field)
    }

    /// Down-arrow or Return in the search field moves into the results.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.moveDown(_:)) || selector == #selector(NSResponder.insertNewline(_:)) {
            guard !results.isEmpty else { return true }
            window?.makeFirstResponder(tableView)
            if tableView.selectedRow < 0 { tableView.selectRowIndexes([0], byExtendingSelection: false) }
            return true
        }
        return false
    }

    @objc func restoreSelection(_ sender: Any?) {
        let ids = targetNotes.map(\.id)
        guard !ids.isEmpty else { return }
        notes?.restore(ids)
    }

    @objc func deleteSelection(_ sender: Any?) {
        let targets = targetNotes
        guard !targets.isEmpty, let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        if targets.count == 1 {
            let title = targets[0].title
            alert.messageText = title.isEmpty ? "Delete this note?" : "Delete “\(String(title.prefix(40)))”?"
        } else {
            alert.messageText = "Delete \(targets.count) notes?"
        }
        alert.informativeText = "This can’t be undone."
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        let ids = targets.map(\.id)
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.notes?.deletePermanently(ids) }
        }
    }

    /// ⌘E or the Export button: one note to a file, several into a folder, named by their titles.
    @objc func exportNote(_ sender: Any?) {
        let targets = targetNotes
        guard !targets.isEmpty else { return NSSound.beep() }
        NoteExport.exportMany(targets, from: window)
    }

    /// Edit ▸ Delete.
    @objc func delete(_ sender: Any?) { deleteSelection(sender) }

    /// Edit ▸ Find… focuses the search field.
    @objc override func performTextFinderAction(_ sender: Any?) {
        searchItem.beginSearchInteraction()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(restoreSelection(_:)), #selector(deleteSelection(_:)), #selector(delete(_:)), #selector(exportNote(_:)):
            return !targetNotes.isEmpty
        case #selector(performTextFinderAction(_:)):
            return item.tag == NSTextFinder.Action.showFindInterface.rawValue
        default:
            return true
        }
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        switch item.itemIdentifier {
        case .archiveDateFilter: true
        case .archiveTags: hasArchivedTags
        default: !selectedNotes.isEmpty
        }
    }

    // MARK: Date filter

    private func makeDateItem() -> NSMenuToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: .archiveDateFilter)
        item.label = "Date"
        item.paletteLabel = "Date Filter"
        item.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Date")
        item.showsIndicator = true
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === dateItem.menu else { return updateTagMenu(menu) }
        menu.removeAllItems()
        let header = NSMenuItem(title: "Notes with a Date Stamp In", action: nil, keyEquivalent: "")
        header.isEnabled = false
        for (n, filter) in StampFilter.menu.enumerated() {
            guard let filter else { menu.addItem(.separator()); continue }
            if n == 2 { menu.addItem(header) }
            let item = menu.addItem(withTitle: filter.title, action: #selector(chooseDateFilter(_:)), keyEquivalent: "")
            item.target = self
            item.tag = n
            item.state = filter == dateFilter ? .on : .off
        }
        menu.addItem(.separator())
        var custom = "Custom Range…"
        if case .range = dateFilter { custom = dateFilter.title + "…" }
        let item = menu.addItem(withTitle: custom, action: #selector(chooseDateRange(_:)), keyEquivalent: "")
        item.target = self
        if case .range = dateFilter { item.state = .on }
    }

    @objc private func chooseDateFilter(_ sender: NSMenuItem) {
        guard StampFilter.menu.indices.contains(sender.tag), let filter = StampFilter.menu[sender.tag] else { return }
        setDateFilter(filter)
    }

    func setDateFilter(_ filter: StampFilter) {
        dateFilter = filter
        reload()
    }

    /// Asks for the first and last days of a span.
    @objc private func chooseDateRange(_ sender: Any?) {
        guard let window else { return }
        let today = Calendar.current.startOfDay(for: Date())
        var from = Calendar.current.date(byAdding: .day, value: -7, to: today)!
        var to = today
        if case .range(let a, let b) = dateFilter { (from, to) = (a, b) }
        let pickers = [from, to].map { date -> NSDatePicker in
            let picker = NSDatePicker()
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerElements = .yearMonthDay
            picker.dateValue = date
            return picker
        }
        let grid = NSGridView(views: [[NSTextField(labelWithString: "From:"), pickers[0]],
                                      [NSTextField(labelWithString: "To:"), pickers[1]]])
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.frame.size = grid.fittingSize
        let alert = NSAlert()
        alert.messageText = "Show Notes Stamped Between"
        alert.informativeText = "Notes with a :now or :today stamp on any of these days, both included."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Show")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let (a, b) = (pickers[0].dateValue, pickers[1].dateValue)
            self?.setDateFilter(.range(min(a, b), max(a, b)))
        }
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebarTrackingSeparator, .flexibleSpace, .archiveRestore, .archiveExport, .archiveDelete, .archiveTags, .archiveDateFilter, .archiveSearch]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case .archiveSearch:
            return searchItem
        case .archiveDateFilter:
            return dateItem
        case .archiveRestore:
            return makeItem(identifier, label: "Put Back", symbol: "arrow.uturn.backward",
                            tip: "Put the selected note back on the desktop", action: #selector(restoreSelection(_:)))
        case .archiveExport:
            return makeItem(identifier, label: "Export", symbol: "square.and.arrow.up",
                            tip: "Export the selected notes as Markdown files", action: #selector(exportNote(_:)))
        case .archiveDelete:
            return makeItem(identifier, label: "Delete", symbol: "trash",
                            tip: "Delete the selected note permanently", action: #selector(deleteSelection(_:)))
        case .archiveTags:
            let item = NSMenuToolbarItem(itemIdentifier: identifier)
            item.label = "Tags"
            item.toolTip = "Show only notes with a tag"
            item.image = NSImage(systemSymbolName: "number", accessibilityDescription: "Tags")
            item.showsIndicator = true
            item.menu = tagMenu
            // Enabled by hand, from whether the archive has any tags, rather than by validation.
            item.autovalidates = false
            item.isEnabled = hasArchivedTags
            tagsItem = item
            return item
        default:
            return nil
        }
    }

    private lazy var tagMenu: NSMenu = {
        let menu = NSMenu(title: "Tags")
        menu.delegate = self
        return menu
    }()

    private func makeItem(_ identifier: NSToolbarItem.Identifier, label: String, symbol: String, tip: String,
                          action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.toolTip = tip
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.isBordered = true
        item.target = self
        item.action = action
        return item
    }
}

private extension NSToolbarItem.Identifier {
    static let archiveSearch = NSToolbarItem.Identifier("archiveSearch")
    static let archiveRestore = NSToolbarItem.Identifier("archiveRestore")
    static let archiveExport = NSToolbarItem.Identifier("archiveExport")
    static let archiveDelete = NSToolbarItem.Identifier("archiveDelete")
    static let archiveTags = NSToolbarItem.Identifier("archiveTags")
    static let archiveDateFilter = NSToolbarItem.Identifier("archiveDateFilter")
}

/// The note-colored backdrop of the preview pane.
private final class PaperView: NSView {
    var color = Theme.paper { didSet { needsDisplay = true } }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        dirtyRect.fill()
    }
}

/// Return puts a note back; Delete removes it.
final class ArchiveTableView: NSTableView {
    var onRestore: (() -> Void)?
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: onRestore?()
        case 51, 117: onDelete?()
        default: super.keyDown(with: event)
        }
    }
}

final class ArchiveCellView: NSTableCellView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: 11.5)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingTail
        for label in [titleLabel, detailLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(label)
        }
        textField = titleLabel
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(with note: Note) {
        let title = note.title
        titleLabel.stringValue = title.isEmpty ? "Untitled Note" : title
        let date = Self.shortDate(note.archivedAt ?? note.modifiedAt)
        let snippet = note.snippet
        detailLabel.stringValue = snippet.isEmpty ? date : "\(date)  \(snippet)"
    }

    static func shortDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(date: .numeric, time: .omitted)
    }
}
