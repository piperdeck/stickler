import AppKit

// Bold, italic and code in table cells, and copying and pasting cells with their formatting.
//
// A cell's formatting is kept as flags on its text (`.stBold`, `.stItalic`, any kind listed in
// `CellFormatting.kinds`), exactly as in a note's text; fonts and colors are derived from them.
// Inline code is backticks in the text, as in a note.

// MARK: - Formatting the cell being edited

extension TableCellEditor {
    private var all: NSRange { NSRange(location: 0, length: (string as NSString).length) }

    /// The inline code spans in the cell's text, backticks included.
    var codeSpans: [NSRange] { CodeParser.inlineSpans(string as NSString, in: all) }

    /// The parts of `range` that aren't code.
    func textOutsideCode(_ range: NSRange) -> [NSRange] {
        var pieces: [NSRange] = []
        var loc = range.location
        for code in codeSpans where NSIntersectionRange(code, range).length > 0 {
            if code.location > loc { pieces.append(NSRange(location: loc, length: code.location - loc)) }
            loc = max(loc, NSMaxRange(code))
        }
        if loc < NSMaxRange(range) { pieces.append(NSRange(location: loc, length: NSMaxRange(range) - loc)) }
        return pieces
    }

    /// The code span a caret at `location` would type into.
    private func codeContaining(_ location: Int) -> NSRange? {
        codeSpans.first { location > $0.location && location < NSMaxRange($0) }
    }

    var isCaretInCode: Bool { codeContaining(selectedRange().location) != nil }

    /// Whether the selection (or the caret) is within code.
    var isSelectionCode: Bool {
        let sel = selectedRange()
        guard let code = codeContaining(sel.location) ?? codeContaining(sel.location + 1) else { return false }
        return sel.location >= code.location && NSMaxRange(sel) <= NSMaxRange(code)
    }

    private func isApplied(_ key: NSAttributedString.Key, in ranges: [NSRange]) -> Bool {
        guard let textStorage else { return false }
        var all = true
        for range in ranges {
            textStorage.enumerateAttribute(key, in: range, options: []) { value, _, stop in
                if value == nil { all = false; stop.pointee = true }
            }
        }
        return all
    }

    /// Whether `key` applies to the selected text outside code, or (with nothing selected) to
    /// what's typed next.
    func isFormatActive(_ key: NSAttributedString.Key) -> Bool {
        let sel = selectedRange()
        if sel.length == 0 { return !isCaretInCode && typingAttributes[key] != nil }
        let ranges = textOutsideCode(sel)
        return !ranges.isEmpty && isApplied(key, in: ranges)
    }

    /// Whether bold and italic can apply: some of the selection is outside code.
    var canFormatSelection: Bool {
        let sel = selectedRange()
        return sel.length == 0 ? !isCaretInCode : !textOutsideCode(sel).isEmpty
    }

    /// Turns `key` on or off for the selected text (skipping code, which is never bold or
    /// italic), or for what's typed next.
    func toggleFormat(_ key: NSAttributedString.Key, actionName: String) {
        guard isEditable, let textStorage else { return }
        let sel = selectedRange()
        if sel.length == 0 {
            if isCaretInCode { return NSSound.beep() }
            var attrs = typingAttributes
            attrs[key] = attrs[key] == nil ? true : nil
            typingAttributes = attrs
            return refreshFormattingControls()
        }
        let ranges = textOutsideCode(sel)
        if ranges.isEmpty { return NSSound.beep() }
        let turnOn = !isApplied(key, in: ranges)
        separateEdit(actionName) {
            guard shouldChangeText(in: sel, replacementString: nil) else { return }
            textStorage.beginEditing()
            for range in ranges {
                if turnOn {
                    textStorage.addAttribute(key, value: true, range: range)
                } else {
                    textStorage.removeAttribute(key, range: range)
                }
            }
            textStorage.endEditing()
            didChangeText()
        }
        refreshFormattingControls()
    }

    /// Turns the selection into inline code, or code back into text. With nothing selected, it
    /// starts a pair of backticks to type between.
    func toggleCode() {
        guard isEditable else { return }
        let sel = selectedRange()
        let ns = string as NSString
        if let span = codeSpans.first(where: { sel.location >= $0.location && NSMaxRange(sel) <= NSMaxRange($0)
                                               && (sel.length > 0 || (sel.location > $0.location && sel.location < NSMaxRange($0))) }) {
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            let inner = NSRange(location: span.location + ticks, length: span.length - 2 * ticks)
            replace(span, with: textStorage!.attributedSubstring(from: inner), select: NSRange(location: span.location, length: inner.length))
            return
        }
        if sel.length == 0 {
            replace(sel, with: NSAttributedString(string: "``"), select: NSRange(location: sel.location + 1, length: 0))
            return
        }
        makeSelectionCode()
    }

    /// Wraps the selection in backticks, taking in any code it overlaps so the result is one
    /// span. Code is never bold or italic, so its formatting goes.
    func makeSelectionCode() {
        guard isEditable else { return }
        let sel = selectedRange()
        guard sel.length > 0 else { return }
        let ns = string as NSString
        let spans = codeSpans
        var range = sel
        for span in spans where NSIntersectionRange(span, sel).length > 0 { range = NSUnionRange(range, span) }
        let inner = NSMutableString(string: ns.substring(with: range))
        for span in spans.reversed() where NSIntersectionRange(span, range).length == span.length {
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            let local = span.location - range.location
            inner.deleteCharacters(in: NSRange(location: local + span.length - ticks, length: ticks))
            inner.deleteCharacters(in: NSRange(location: local, length: ticks))
        }
        let fence = (inner as String).contains("`") ? "``" : "`"
        let fenceLength = (fence as NSString).length
        replace(range, with: NSAttributedString(string: fence + (inner as String) + fence),
                select: NSRange(location: range.location + fenceLength, length: inner.length))
    }

    /// Replaces `range` as an undoable step of its own, then selects `select`.
    private func replace(_ range: NSRange, with text: NSAttributedString, select: NSRange) {
        guard let textStorage else { return }
        separateEdit("Code") {
            guard shouldChangeText(in: range, replacementString: text.string) else { return }
            textStorage.replaceCharacters(in: range, with: text)
            didChangeText()
        }
        setSelectedRange(select)
    }

    /// Makes `change` an undoable step of its own, named `actionName`, rather than part of the
    /// cell's typing.
    private func separateEdit(_ actionName: String, _ change: () -> Void) {
        table?.commitSession()
        change()
        table?.textView?.undoManager?.setActionName(actionName)
        table?.commitSession()
    }
}

// MARK: - Formatting a table

extension TableView {
    /// Bold, italic or the like on or off: for the selection in the cell being edited (or what's
    /// typed next), or for all the text of the selected cells.
    func toggleFormat(_ key: NSAttributedString.Key, actionName: String) {
        if active != nil { return editor.toggleFormat(key, actionName: actionName) }
        guard let selection = cellSelection else { return }
        let turnOn = !isFormatActive(key)
        update(actionName) { content in
            for (row, column) in Self.cells(of: selection, in: content) {
                let text = NSMutableAttributedString(attributedString: content.attributedText(row: row, column: column))
                for range in Self.textOutsideCode(text.string) {
                    if turnOn {
                        text.addAttribute(key, value: true, range: range)
                    } else {
                        text.removeAttribute(key, range: range)
                    }
                }
                content.setText(text, row: row, column: column)
            }
        }
        needsDisplay = true
    }

    /// Code on or off: in the cell being edited, as in a note; for selected cells, each cell's
    /// whole text becomes code, or (when all of them already are) stops being code.
    func toggleCode() {
        if active != nil { return editor.toggleCode() }
        guard let selection = cellSelection else { return }
        let allCode = isSelectionCode
        update("Code") { content in
            for (row, column) in Self.cells(of: selection, in: content) {
                let text = content.cells[row][column]
                guard !text.isEmpty else { continue }
                let span = Self.wholeCodeSpan(text)
                if allCode, let span {
                    let ns = text as NSString
                    var ticks = 0
                    while ticks < span.length, ns.character(at: ticks) == 0x60 { ticks += 1 }
                    let inner = NSRange(location: ticks, length: span.length - 2 * ticks)
                    content.setText(content.attributedText(row: row, column: column).attributedSubstring(from: inner),
                                    row: row, column: column)
                } else if !allCode, span == nil {
                    let fence = text.contains("`") ? "``" : "`"
                    content.setText(fence + text + fence, row: row, column: column)
                }
            }
        }
        needsDisplay = true
    }

    func isFormatActive(_ key: NSAttributedString.Key) -> Bool {
        if active != nil { return editor.isFormatActive(key) }
        guard let selection = cellSelection else { return false }
        var sawText = false
        for (row, column) in Self.cells(of: selection, in: content) {
            let text = content.attributedText(row: row, column: column)
            for range in Self.textOutsideCode(text.string) {
                sawText = true
                var all = true
                text.enumerateAttribute(key, in: range, options: []) { value, _, stop in
                    if value == nil { all = false; stop.pointee = true }
                }
                if !all { return false }
            }
        }
        return sawText
    }

    var canFormatSelection: Bool {
        if active != nil { return editor.canFormatSelection }
        guard let selection = cellSelection else { return false }
        return Self.cells(of: selection, in: content).contains { !Self.textOutsideCode(content.cells[$0.0][$0.1]).isEmpty }
    }

    /// Whether the selection in the cell is code, or every selected cell (with text) is all code.
    var isSelectionCode: Bool {
        if active != nil { return editor.isSelectionCode }
        guard let selection = cellSelection else { return false }
        let texts = Self.cells(of: selection, in: content).map { content.cells[$0.0][$0.1] }.filter { !$0.isEmpty }
        return !texts.isEmpty && texts.allSatisfy { Self.wholeCodeSpan($0) != nil }
    }

    /// Validates Bold, Italic and Code for the table; nil for other items.
    func validateFormatItem(_ item: NSValidatedUserInterfaceItem) -> Bool? {
        let editable = textView?.isEditable == true
        switch item.action {
        case #selector(NoteTextView.toggleBold(_:)):
            (item as? NSMenuItem)?.state = isFormatActive(.stBold) ? .on : .off
            return editable && canFormatSelection
        case #selector(NoteTextView.toggleItalic(_:)):
            (item as? NSMenuItem)?.state = isFormatActive(.stItalic) ? .on : .off
            return editable && canFormatSelection
        case #selector(NoteTextView.toggleCode(_:)):
            (item as? NSMenuItem)?.state = isSelectionCode ? .on : .off
            return editable
        default:
            return nil
        }
    }

    private static func cells(of selection: CellRange, in content: TableContent) -> [(Int, Int)] {
        selection.rows.filter { $0 < content.rowCount }.flatMap { row in
            selection.columns.filter { $0 < content.columnCount }.map { (row, $0) }
        }
    }

    /// The parts of a cell's text that aren't code.
    private static func textOutsideCode(_ text: String) -> [NSRange] {
        let ns = text as NSString
        var pieces: [NSRange] = []
        var loc = 0
        for code in CodeParser.inlineSpans(ns, in: NSRange(location: 0, length: ns.length)) {
            if code.location > loc { pieces.append(NSRange(location: loc, length: code.location - loc)) }
            loc = max(loc, NSMaxRange(code))
        }
        if loc < ns.length { pieces.append(NSRange(location: loc, length: ns.length - loc)) }
        return pieces
    }

    /// The code span that is a cell's whole text, if it is one.
    private static func wholeCodeSpan(_ text: String) -> NSRange? {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        return CodeParser.inlineSpans(ns, in: whole).first { $0 == whole }
    }
}

// MARK: - Copy and paste

/// What can be pasted into a table: cells copied from a table, with their formatting, or text
/// (from a note or another app, with its bold and italic).
enum TableClip {
    case cells(TableContent)
    case text(NSAttributedString, plain: Bool)

    /// Cells copied from a table: their text and formatting, as JSON.
    static let type = NSPasteboard.PasteboardType("app.stickler.table-cells")
    static let readableTypes: [NSPasteboard.PasteboardType] = [type] + NoteDocument.readableTypes
    static let writableTypes: [NSPasteboard.PasteboardType] = [type, NoteDocument.noteFragmentType, .rtf, .string]

    static func read(from pboard: NSPasteboard, types: [NSPasteboard.PasteboardType] = readableTypes) -> TableClip? {
        guard let type = pboard.availableType(from: types) else { return nil }
        if type == Self.type {
            guard let data = pboard.data(forType: type), var cells = try? JSONDecoder().decode(TableContent.self, from: data)
            else { return nil }
            cells.normalize()
            return .cells(cells)
        }
        guard let s = NoteDocument.read(from: pboard, type: type) else { return nil }
        // Links become their Markdown, tables theirs and widgets their names; images are left out.
        let text = NSMutableAttributedString(attributedString:
            NoteDocument.markdownExport(NoteDocument.flatteningChips(NoteDocument.forOtherApps(s))))
        text.mutableString.replaceOccurrences(of: "\u{FFFC}", with: "", options: [.literal],
                                              range: NSRange(location: 0, length: text.length))
        return .text(text, plain: type == .string)
    }

    /// Puts `cells` on the pasteboard in every form: for tables, for notes, and for other apps.
    static func write(_ cells: TableContent, to pboard: NSPasteboard, fontSize: CGFloat) {
        pboard.declareTypes(writableTypes, owner: nil)
        for type in writableTypes { _ = write(cells, to: pboard, type: type, fontSize: fontSize) }
    }

    static func write(_ cells: TableContent, to pboard: NSPasteboard, type: NSPasteboard.PasteboardType, fontSize: CGFloat) -> Bool {
        switch type {
        case Self.type:
            guard let data = try? JSONEncoder().encode(cells) else { return false }
            return pboard.setData(data, forType: type)
        case NoteDocument.noteFragmentType:
            // In a note, a line break within a cell is a line break.
            guard let data = NoteDocument.fragmentData(for: text(of: cells, softBreak: "\n")) else { return false }
            return pboard.setData(data, forType: type)
        case .rtf:
            // Other apps get chips as their Markdown (or a lone chip's address).
            let rich = NoteDocument.flatteningChips(text(of: cells, softBreak: "\n"))
            guard let data = NoteDocument.rtfData(for: rich, fontSize: fontSize) else { return false }
            return pboard.setData(data, forType: type)
        case .string:
            return pboard.setString(NoteDocument.flatteningChips(text(of: cells, softBreak: CellText.softBreak)).string, forType: .string)
        default:
            return false
        }
    }

    /// The cells as text, with their formatting: a tab between columns and a line per row.
    static func text(of cells: TableContent, softBreak: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for row in 0..<cells.rowCount {
            if row > 0 { out.append(NSAttributedString(string: "\n")) }
            for column in 0..<cells.columnCount {
                if column > 0 { out.append(NSAttributedString(string: "\t")) }
                out.append(cells.attributedText(row: row, column: column))
            }
        }
        if softBreak != CellText.softBreak {
            out.mutableString.replaceOccurrences(of: CellText.softBreak, with: softBreak, options: [.literal],
                                                 range: NSRange(location: 0, length: out.length))
        }
        return out
    }

    /// The cells' text with formatting, row by row.
    static func grid(of cells: TableContent) -> [[NSAttributedString]] {
        (0..<cells.rowCount).map { row in (0..<cells.columnCount).map { cells.attributedText(row: row, column: $0) } }
    }
}

extension TableView {
    /// Pasted text split into cells, keeping its formatting: a row per line, a column per tab.
    /// Nil when it all fits in one cell. A final line break doesn't make an extra row.
    static func grid(from text: NSAttributedString) -> [[NSAttributedString]]? {
        let s = NSMutableAttributedString(attributedString: text)
        for (target, replacement) in [("\r\n", "\n"), ("\r", "\n")] {
            s.mutableString.replaceOccurrences(of: target, with: replacement, options: [.literal],
                                               range: NSRange(location: 0, length: s.length))
        }
        var lines = split(s, at: 0x0A)
        while lines.count > 1, lines.last?.length == 0 { lines.removeLast() }
        let rows = lines.map { split($0, at: 0x09) }
        guard rows.count > 1 || rows[0].count > 1 else { return nil }
        let width = rows.map(\.count).max() ?? 1
        // Short rows are filled out, so the pasted cells make a rectangle.
        return rows.map { $0 + Array(repeating: NSAttributedString(), count: width - $0.count) }
    }

    private static func split(_ s: NSAttributedString, at separator: unichar) -> [NSAttributedString] {
        let ns = s.string as NSString
        var pieces: [NSAttributedString] = []
        var start = 0
        for i in 0...ns.length where i == ns.length || ns.character(at: i) == separator {
            pieces.append(s.attributedSubstring(from: NSRange(location: start, length: i - start)))
            start = i + 1
        }
        return pieces
    }

    /// The selected cells, with their formatting, chips and images.
    var selectedCells: TableContent? {
        guard let selection = cellSelection else { return nil }
        let rows = selection.rows.filter { $0 < content.rowCount }, columns = selection.columns.filter { $0 < content.columnCount }
        return TableContent(cells: rows.map { r in columns.map { content.cells[r][$0] } },
                            formatting: rows.map { r in columns.map { content.formatting[r][$0] } },
                            images: rows.map { r in columns.map { content.image(row: r, column: $0) } },
                            links: rows.map { r in columns.map { content.hasLinks(row: r, column: $0) ? content.links[r][$0] : [] } })
    }
}
