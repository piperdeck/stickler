import AppKit
import UniformTypeIdentifiers

/// The popover for editing a chip's icon, title and address. Return or clicking away keeps
/// the changes; Escape throws them away.
final class LinkChipEditor: NSViewController, NSTextFieldDelegate, NSPopoverDelegate, NSTableViewDataSource, NSTableViewDelegate {
    struct Result {
        var url: String
        var title: String
        var icon: NSImage?
        /// The icon was changed by hand (chosen, dropped, pasted or cleared).
        var iconEdited: Bool
    }

    /// Makes the menu of notes and headings to link to; picking one passes its address and
    /// the title a chip with no title of its own would show.
    typealias TargetMenu = (@escaping (String, String) -> Void) -> NSMenu

    /// A note or heading the Link field offers as its address is typed.
    struct Suggestion {
        var note: String
        /// Nil for the whole note.
        var heading: String?
        /// What a chip linking here shows with no title of its own.
        var title: String
        var isArchived: Bool
        /// The link's address and title, once picked (giving a heading its anchor).
        var choose: () -> (address: String, title: String)?
    }

    /// The suggestions matching `query`: those whose title holds every word of it. Nothing for
    /// a query that looks like a web address.
    static func filter(_ suggestions: [Suggestion], by query: String) -> [Suggestion] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !looksLikeAddress(query) else { return [] }
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let matches = suggestions.filter { s in words.allSatisfy { s.title.range(of: $0, options: options) != nil } }
        // Those where the heading, or the note, starts with what was typed come first.
        func startsWithQuery(_ s: Suggestion) -> Bool {
            [s.heading, s.note].contains { $0?.range(of: query, options: options.union(.anchored)) != nil }
        }
        return Array((matches.filter(startsWithQuery) + matches.filter { !startsWithQuery($0) }).prefix(50))
    }

    private static func looksLikeAddress(_ text: String) -> Bool {
        if text.contains("://") || text.lowercased().hasPrefix("www.") || text.lowercased().hasPrefix("mailto:") { return true }
        return text.range(of: #"^\S+\.[A-Za-z]{2,}(/\S*)?$"#, options: .regularExpression) != nil
    }

    private let chip: LinkChip
    private let isNew: Bool
    private let targetMenu: TargetMenu?
    private let suggestions: (() -> [Suggestion])?
    private lazy var allSuggestions: [Suggestion] = suggestions?() ?? []
    /// What the list under the Link field shows.
    private(set) var shownSuggestions: [Suggestion] = []
    private let openAddress: ((String) -> Void)?
    private let onFinish: (Result?) -> Void
    private var cancelled = false
    private var finished = false
    private var iconEdited = false

    private let iconWell = NSImageView()
    private let titleField = NSTextField()
    private let urlField = NSTextField()
    private let headingButton = NSButton()
    private let suggestionTable = NSTableView()
    private let suggestionScroll = NSScrollView()
    private var suggestionHeight: NSLayoutConstraint!
    private var grid: NSGridView!
    private static let suggestionRowHeight: CGFloat = 22

    init(chip: LinkChip, isNew: Bool, targetMenu: TargetMenu? = nil, suggestions: (() -> [Suggestion])? = nil,
         openAddress: ((String) -> Void)? = nil, onFinish: @escaping (Result?) -> Void) {
        self.chip = chip
        self.isNew = isNew
        self.targetMenu = targetMenu
        self.suggestions = suggestions
        self.openAddress = openAddress
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        iconWell.isEditable = true
        iconWell.imageFrameStyle = .grayBezel
        iconWell.imageScaling = .scaleProportionallyUpOrDown
        iconWell.image = chip.icon
        iconWell.target = self
        iconWell.action = #selector(iconDropped(_:))
        iconWell.toolTip = "Drop or paste an image to use as the icon"
        iconWell.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([iconWell.widthAnchor.constraint(equalToConstant: 52),
                                     iconWell.heightAnchor.constraint(equalToConstant: 52)])

        titleField.stringValue = chip.title
        titleField.placeholderString = chip.isNoteLink ? chip.displayTitle : "Title (from the page)"
        urlField.stringValue = chip.url
        urlField.placeholderString = "https://"
        for field in [titleField, urlField] {
            field.delegate = self
            field.lineBreakMode = .byTruncatingTail
            field.cell?.usesSingleLineMode = true
            field.translatesAutoresizingMaskIntoConstraints = false
        }
        titleField.widthAnchor.constraint(equalToConstant: 260).isActive = true

        // Picks a heading in this note or another, or another note, to link to.
        headingButton.bezelStyle = .rounded
        headingButton.controlSize = .small
        headingButton.image = NSImage(systemSymbolName: "number", accessibilityDescription: "Link to a Heading")
        headingButton.imagePosition = .imageOnly
        headingButton.target = self
        headingButton.action = #selector(showTargets(_:))
        headingButton.toolTip = "Link to a heading in this note, or to another note or a heading in it"
        headingButton.isHidden = targetMenu == nil
        headingButton.setContentHuggingPriority(.required, for: .horizontal)
        let linkRow = NSStackView(views: [urlField, headingButton])
        linkRow.spacing = 4
        linkRow.translatesAutoresizingMaskIntoConstraints = false
        linkRow.widthAnchor.constraint(equalToConstant: 260).isActive = true

        // The notes and headings matching what's typed in the Link field.
        let column = NSTableColumn(identifier: .init("suggestion"))
        suggestionTable.addTableColumn(column)
        suggestionTable.headerView = nil
        suggestionTable.rowHeight = Self.suggestionRowHeight
        suggestionTable.intercellSpacing = NSSize(width: 0, height: 0)
        suggestionTable.style = .plain
        suggestionTable.refusesFirstResponder = true
        suggestionTable.dataSource = self
        suggestionTable.delegate = self
        suggestionTable.target = self
        suggestionTable.action = #selector(suggestionClicked(_:))
        suggestionScroll.documentView = suggestionTable
        suggestionScroll.hasVerticalScroller = true
        suggestionScroll.autohidesScrollers = true
        suggestionScroll.borderType = .bezelBorder
        suggestionScroll.translatesAutoresizingMaskIntoConstraints = false
        suggestionScroll.widthAnchor.constraint(equalToConstant: 260).isActive = true
        suggestionHeight = suggestionScroll.heightAnchor.constraint(equalToConstant: Self.suggestionRowHeight)
        suggestionHeight.isActive = true

        grid = NSGridView(views: [
            [label("Title"), titleField],
            [label("Link"), linkRow],
            [NSGridCell.emptyContentView, suggestionScroll],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.row(at: 2).isHidden = true

        let top = NSStackView(views: [iconWell, grid])
        top.alignment = .centerY
        top.spacing = 12

        let choose = NSButton(title: "Choose Icon…", target: self, action: #selector(chooseIcon(_:)))
        let reset = NSButton(title: "Use Page Icon", target: self, action: #selector(resetIcon(_:)))
        reset.toolTip = "Look up the page's own icon again"
        let open = NSButton(title: "Open", target: self, action: #selector(openLink(_:)))
        let done = NSButton(title: "Done", target: self, action: #selector(done(_:)))
        done.keyEquivalent = "\r"
        for button in [choose, reset, open, done] { button.controlSize = .small; button.font = .systemFont(ofSize: NSFont.smallSystemFontSize) }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [choose, reset, spacer, open, done])
        buttons.spacing = 6

        let stack = NSStackView(views: [top, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: top.widthAnchor).isActive = true
        view = stack
        let size = stack.fittingSize
        stack.frame.size = size
        preferredContentSize = size
    }

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Without an address there's nothing to look up, so that comes first.
        view.window?.makeFirstResponder(chip.url.isEmpty ? urlField : titleField)
    }

    // MARK: Actions

    @objc private func iconDropped(_ sender: Any?) { iconEdited = true }

    @objc private func chooseIcon(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an image for the link's icon"
        guard let window = view.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
            self?.iconWell.image = image
            self?.iconEdited = true
        }
    }

    @objc private func resetIcon(_ sender: Any?) {
        iconWell.image = nil
        iconEdited = true
    }

    @objc private func openLink(_ sender: Any?) {
        let address = LinkChip.normalized(urlField.stringValue)
        if let openAddress, NoteLinkTarget(address) != nil { return openAddress(address) }
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    @objc private func showTargets(_ sender: Any?) {
        guard let targetMenu else { return }
        let menu = targetMenu { [weak self] address, title in self?.choose(address, title: title) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: headingButton.bounds.maxY + 4), in: headingButton)
    }

    /// Links to a note or heading picked from the menu. Unless a title was typed, the chip
    /// shows what it links to, and follows it when it changes.
    func choose(_ address: String, title: String) {
        let typed = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = LinkChip.normalized(urlField.stringValue)
        // A title that came along with the old link (the page's, or the heading's) goes.
        if typed == chip.title, !current.isEmpty, current == chip.url { titleField.stringValue = "" }
        urlField.stringValue = address
        titleField.placeholderString = title
        if iconWell.image != nil, !iconEdited, NoteLinkTarget(chip.url) == nil {
            iconWell.image = nil
            iconEdited = true
        }
        view.window?.makeFirstResponder(titleField)
    }

    @objc private func done(_ sender: Any?) { close(cancelling: false) }

    // MARK: Suggestions

    var isShowingSuggestions: Bool { !grid.row(at: 2).isHidden }

    /// Filters the list by what's in the Link field, showing it when anything matches.
    func updateSuggestions() {
        shownSuggestions = suggestions == nil ? [] : Self.filter(allSuggestions, by: urlField.stringValue)
        suggestionTable.reloadData()
        if shownSuggestions.isEmpty { return hideSuggestions() }
        suggestionHeight.constant = CGFloat(min(shownSuggestions.count, 8)) * Self.suggestionRowHeight + 2
        suggestionTable.selectRowIndexes([0], byExtendingSelection: false)
        suggestionTable.scrollRowToVisible(0)
        setSuggestionsShown(true)
    }

    private func hideSuggestions() {
        shownSuggestions = []
        suggestionTable.reloadData()
        setSuggestionsShown(false)
    }

    private func setSuggestionsShown(_ shown: Bool) {
        guard isShowingSuggestions != shown || shown else { return }
        grid.row(at: 2).isHidden = !shown
        view.layoutSubtreeIfNeeded()
        preferredContentSize = view.fittingSize
    }

    private func moveSuggestion(by delta: Int) {
        let count = shownSuggestions.count
        guard count > 0 else { return }
        let current = suggestionTable.selectedRow
        let next = current < 0 ? (delta > 0 ? 0 : count - 1) : min(max(current + delta, 0), count - 1)
        suggestionTable.selectRowIndexes([next], byExtendingSelection: false)
        suggestionTable.scrollRowToVisible(next)
    }

    /// Links to the suggestion in that row.
    func pickSuggestion(at row: Int) {
        guard shownSuggestions.indices.contains(row) else { return }
        let suggestion = shownSuggestions[row]
        hideSuggestions()
        guard let link = suggestion.choose() else { return NSSound.beep() }
        choose(link.address, title: link.title)
    }

    @objc private func suggestionClicked(_ sender: Any?) {
        if suggestionTable.clickedRow >= 0 { pickSuggestion(at: suggestionTable.clickedRow) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shownSuggestions.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SuggestionRowView() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let suggestion = shownSuggestions[row]
        let cell = tableView.makeView(withIdentifier: .init("suggestionCell"), owner: self) as? NSTableCellView ?? {
            let cell = NSTableCellView()
            cell.identifier = .init("suggestionCell")
            let image = NSImageView()
            let text = NSTextField(labelWithString: "")
            text.lineBreakMode = .byTruncatingMiddle
            text.cell?.truncatesLastVisibleLine = true
            for v in [image, text] as [NSView] {
                v.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(v)
            }
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 5),
                text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -6),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            cell.imageView = image
            cell.textField = text
            return cell
        }()
        let symbol = suggestion.heading != nil ? "number" : suggestion.isArchived ? "archivebox" : "doc.text"
        cell.imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        cell.imageView?.contentTintColor = .secondaryLabelColor
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let text = NSMutableAttributedString()
        if let heading = suggestion.heading, suggestion.title != heading {
            text.append(NSAttributedString(string: suggestion.note + " | ", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            text.append(NSAttributedString(string: heading, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
        } else {
            text.append(NSAttributedString(string: suggestion.title, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
        }
        cell.textField?.attributedStringValue = text
        cell.toolTip = suggestion.title
        return cell
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === urlField { updateSuggestions() }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if (obj.object as? NSTextField) === urlField, isShowingSuggestions { hideSuggestions() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let listing = control === urlField && isShowingSuggestions
        switch selector {
        case #selector(NSResponder.moveDown(_:)) where listing:
            moveSuggestion(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)) where listing:
            moveSuggestion(by: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)) where listing && suggestionTable.selectedRow >= 0:
            pickSuggestion(at: suggestionTable.selectedRow)
            return true
        case #selector(NSResponder.cancelOperation(_:)) where listing:
            hideSuggestions()
            return true
        case #selector(NSResponder.insertNewline(_:)):
            close(cancelling: false)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            close(cancelling: true)
            return true
        default:
            return false
        }
    }

    override func cancelOperation(_ sender: Any?) { close(cancelling: true) }

    private func close(cancelling: Bool) {
        cancelled = cancelling
        if let popover = presentingPopover, popover.isShown {
            popover.performClose(nil)
        } else {
            finish()
        }
    }

    weak var presentingPopover: NSPopover?

    // MARK: NSPopoverDelegate

    func popoverDidClose(_ notification: Notification) { finish() }

    private func finish() {
        guard !finished else { return }
        finished = true
        if cancelled { return onFinish(nil) }
        onFinish(Result(url: LinkChip.normalized(urlField.stringValue),
                        title: titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                        icon: iconWell.image, iconEdited: iconEdited))
    }

    /// Shows the editor for the chip drawn at `rect` in `view`.
    @discardableResult
    static func show(for chip: LinkChip, isNew: Bool, relativeTo rect: NSRect, of view: NSView,
                     targetMenu: TargetMenu? = nil, suggestions: (() -> [Suggestion])? = nil,
                     openAddress: ((String) -> Void)? = nil,
                     onFinish: @escaping (Result?) -> Void) -> NSPopover {
        let editor = LinkChipEditor(chip: chip, isNew: isNew, targetMenu: targetMenu, suggestions: suggestions,
                                    openAddress: openAddress, onFinish: onFinish)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        editor.presentingPopover = popover
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        return popover
    }
}

/// Draws the selected suggestion in the accent color even though the Link field, not the
/// list, has the keyboard.
private final class SuggestionRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
