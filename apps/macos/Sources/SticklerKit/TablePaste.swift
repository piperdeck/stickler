import AppKit
import SticklerCore

// `:paste` widgets in table cells. One works as it does in a note's text, stepping through
// cells instead of lines, in any of four directions: inserting, it adds a row (or column) for
// each thing copied; overwriting, it writes over the next cell the arrow points at, whatever
// it holds, adding a row or column when it reaches the table's edge. Frozen rows and columns
// count as the edge, unless the widget is in one of them. Something of several lines goes a
// line to a cell, across the widget's way: along the row for a widget pointing up or down,
// down the column for one pointing left or right. Going back and forth, it overwrites across
// the row so many cells, then goes back to the column it started in, a row down.

/// One thing written into a cell by a `:paste`: text (with its formatting, chips and stamps)
/// or an image.
enum CellPastePiece {
    case text(NSAttributedString)
    case image(TableImage)
}

/// What one step of a cell's `:paste` did to its table.
struct CellPasteStep: Equatable {
    /// Where the widget's cell is now.
    var widget: TableView.Cell
    /// A row added, at this index, if one was.
    var insertedRow: Int?
    /// A column added, at this index, if one was.
    var insertedColumn: Int?
}

extension TableContent {
    /// The `:paste` widget at `index` in the cell's text, if there is one there.
    func pasteWidget(row: Int, column: Int, index: Int) -> NoteWidget? {
        guard hasWidgets(row: row, column: column) else { return nil }
        return widgets[row][column].first { $0.location == index && $0.kind == .paste }
    }

    /// Every `:paste` in the table: its cell, and where it is in the cell's text.
    var pasteWidgets: [(cell: TableView.Cell, index: Int)] {
        widgets.enumerated().flatMap { r, row in
            row.enumerated().flatMap { c, cell in
                cell.filter { $0.kind == .paste }.map { (TableView.Cell(row: r, column: c), $0.location) }
            }
        }
    }

    /// Everything a cell holds, to be put in another: its text with its formatting and
    /// objects, and its image.
    private func cellValue(row: Int, column: Int) -> CellPastePiece {
        image(row: row, column: column).map(CellPastePiece.image) ?? .text(attributedText(row: row, column: column))
    }

    private mutating func put(_ piece: CellPastePiece, row: Int, column: Int) {
        switch piece {
        case .text(let s):
            setText(s, row: row, column: column)
        case .image(let image):
            setImage(image, row: row, column: column)
        }
    }

    /// Puts `pieces` in a line of cells from `cell`: along its row when `acrossRow`, otherwise
    /// down its column, adding columns (or rows) at the end of the table as needed.
    private mutating func put(_ pieces: [CellPastePiece], from cell: TableView.Cell, acrossRow: Bool) {
        for (i, piece) in pieces.enumerated() {
            let row = cell.row + (acrossRow ? 0 : i), column = cell.column + (acrossRow ? i : 0)
            while rowCount <= row { insertRow(at: rowCount) }
            while columnCount <= column { insertColumn(at: columnCount) }
            put(piece, row: row, column: column)
        }
    }

    /// Writes `pieces` (the lines of one thing copied, or its images) where the `:paste` at
    /// `index` in `cell` points, and moves the widget on past it. Nil (and nothing changed)
    /// when there's no `:paste` there.
    mutating func pasteStep(_ pieces: [CellPastePiece], widgetIn cell: TableView.Cell, index: Int) -> CellPasteStep? {
        guard !pieces.isEmpty, cell.row < rowCount, cell.column < columnCount,
              let widget = pasteWidget(row: cell.row, column: cell.column, index: index) else { return nil }
        let direction = widget.direction
        let (dr, dc): (Int, Int) = {
            switch direction {
            case .down, .both: return (1, 0)
            case .up: return (-1, 0)
            case .right: return (0, 1)
            case .left: return (0, -1)
            }
        }()
        // Lines go across the widget's way.
        let acrossRow = dc == 0
        var step = CellPasteStep(widget: cell)

        guard widget.paste?.overwrite == true else {
            // Inserting: a new row (or column) on the widget's far side holds what was copied.
            // Leaving the last frozen row (or column) for the rest, the widget doesn't take
            // the frozen ones with it: the new one is frozen in its place.
            let frozenBefore = (rows: frozenRows, columns: frozenColumns)
            switch direction {
            case .down, .both:
                insertRow(at: cell.row)
                if cell.row == frozenBefore.rows - 1 { frozenRows = frozenBefore.rows }
                step.insertedRow = cell.row
                step.widget.row += 1
                put(pieces, from: cell, acrossRow: acrossRow)
            case .up:
                insertRow(at: cell.row + 1)
                step.insertedRow = cell.row + 1
                put(pieces, from: TableView.Cell(row: cell.row + 1, column: cell.column), acrossRow: acrossRow)
            case .right:
                insertColumn(at: cell.column)
                if cell.column == frozenBefore.columns - 1 { frozenColumns = frozenBefore.columns }
                step.insertedColumn = cell.column
                step.widget.column += 1
                put(pieces, from: cell, acrossRow: acrossRow)
            case .left:
                insertColumn(at: cell.column + 1)
                step.insertedColumn = cell.column + 1
                put(pieces, from: TableView.Cell(row: cell.row, column: cell.column + 1), acrossRow: acrossRow)
            }
            return step
        }

        // Going back and forth, the last cell of the row sends the widget back to the column it
        // started in, a row down, adding a row at the bottom when there isn't one.
        if let across = widget.paste?.backAndForth, dr == 0 {
            let crossed = widget.paste?.crossedCount ?? 0
            guard crossed + 1 >= across else {
                let out = overwriteStep(pieces, widgetIn: cell, direction: direction, step: step)
                setCrossed(crossed + 1, widgetIn: out.widget, index: index)
                return out
            }
            let start = min(max(0, cell.column - crossed * dc), columnCount - 1)
            let target = TableView.Cell(row: cell.row + 1, column: start)
            if target.row >= rowCount {
                insertRow(at: rowCount)
                step.insertedRow = target.row
            }
            let moving = cellValue(row: cell.row, column: cell.column)
            put(pieces, from: cell, acrossRow: false)
            put(moving, row: target.row, column: target.column)
            step.widget = target
            setCrossed(0, widgetIn: target, index: index)
            return step
        }
        return overwriteStep(pieces, widgetIn: cell, direction: direction, step: step)
    }

    /// Sets how many cells the back-and-forth `:paste` at `index` in `cell` has written in its row.
    private mutating func setCrossed(_ crossed: Int, widgetIn cell: TableView.Cell, index: Int) {
        guard let i = widgets[cell.row][cell.column].firstIndex(where: { $0.location == index && $0.kind == .paste }),
              var options = widgets[cell.row][cell.column][i].paste else { return }
        options.crossed = crossed == 0 ? nil : crossed
        widgets[cell.row][cell.column][i].paste = options
    }

    /// An overwriting step of the `:paste` in `cell`, pointing `direction`.
    private mutating func overwriteStep(_ pieces: [CellPastePiece], widgetIn cell: TableView.Cell,
                                        direction: NoteWidget.Direction, step: CellPasteStep) -> CellPasteStep {
        var step = step
        let (dr, dc): (Int, Int) = {
            switch direction {
            case .down, .both: return (1, 0)
            case .up: return (-1, 0)
            case .right: return (0, 1)
            case .left: return (0, -1)
            }
        }()
        let acrossRow = dc == 0
        // Overwriting: the next cell the arrow points at, whatever it holds. Frozen rows and
        // columns are the edge, unless the widget is in them already.
        let inFrozenRow = cell.row < frozenRows, inFrozenColumn = cell.column < frozenColumns
        var target = TableView.Cell(row: cell.row + dr, column: cell.column + dc)
        let atEdge = target.row < 0 || target.column < 0 || target.row >= rowCount || target.column >= columnCount
            || (dr < 0 && !inFrozenRow && target.row < frozenRows) || (dc < 0 && !inFrozenColumn && target.column < frozenColumns)
        var own = cell
        if atEdge {
            // At the edge, a row or column is added just inside it, and the widget moves into that.
            switch direction {
            case .down, .both:
                insertRow(at: target.row)
                step.insertedRow = target.row
            case .right:
                insertColumn(at: target.column)
                step.insertedColumn = target.column
            case .up:
                target.row += 1
                insertRow(at: target.row)
                step.insertedRow = target.row
                own.row += 1
            case .left:
                target.column += 1
                insertColumn(at: target.column)
                step.insertedColumn = target.column
                own.column += 1
            }
        }
        // What was copied goes where the widget was, and the widget's cell goes over the target.
        let moving = cellValue(row: own.row, column: own.column)
        put(pieces, from: own, acrossRow: acrossRow)
        put(moving, row: target.row, column: target.column)
        step.widget = target
        return step
    }
}

extension CellPasteStep {
    /// Where a cell is after this step's row or column went in.
    func map(_ cell: TableView.Cell) -> TableView.Cell {
        var out = cell
        if let row = insertedRow, cell.row >= row { out.row += 1 }
        if let column = insertedColumn, cell.column >= column { out.column += 1 }
        return out
    }
}

// MARK: - What goes in a cell

extension TableView {
    /// What's been copied (as `NoteTextView.clipboardEntry` makes it ready for a note), as
    /// what goes into cells: each image, or each line of text without its indentation, in a
    /// cell of its own, chips and date stamps kept, and tables and widgets written out.
    static func pastePieces(from entry: NSAttributedString) -> [CellPastePiece] {
        let images = entry.attachments(ImageAttachment.self).map { CellPastePiece.image(TableImage($0.attachment.block)) }
        if !images.isEmpty { return images }
        let flat = NoteDocument.flatteningTables(NoteDocument.flatteningWidgets(SmartChecklists.flattening(entry)))
        let s = NSMutableAttributedString(attributedString: flat)
        // Only chips and stamps stay as objects; anything else (a numbered list's marker, say) goes.
        let ns = s.string as NSString
        for i in stride(from: ns.length - 1, through: 0, by: -1) where ns.character(at: i) == 0xFFFC {
            let attachment = s.attribute(.attachment, at: i, effectiveRange: nil)
            if !(attachment is LinkChipAttachment || attachment is StampAttachment) {
                s.deleteCharacters(in: NSRange(location: i, length: 1))
            }
        }
        // Each line, without its indentation.
        var lines: [NSAttributedString] = []
        let text = s.string as NSString
        var start = 0
        for i in 0...text.length where i == text.length || LineParser.isNewline(text.character(at: i)) {
            var line = NSRange(location: start, length: i - start)
            while line.length > 0, [0x09, 0x20].contains(text.character(at: line.location)) {
                line.location += 1
                line.length -= 1
            }
            let piece = NSMutableAttributedString(attributedString: s.attributedSubstring(from: line))
            piece.mutableString.replaceOccurrences(of: "\t", with: " ", options: [.literal],
                                                   range: NSRange(location: 0, length: piece.length))
            lines.append(piece)
            start = i + 1
        }
        // Blank lines at either end would only make empty cells.
        let blank = { (line: NSAttributedString) in line.string.trimmingCharacters(in: .whitespaces).isEmpty }
        while let first = lines.first, blank(first) { lines.removeFirst() }
        while let last = lines.last, blank(last) { lines.removeLast() }
        return lines.map { .text($0) }
    }
}

// MARK: - In the note

extension NoteTextView {
    /// Every `:paste` in the note's tables: its table, cell, and where it is in the cell's text.
    var cellPasteWidgets: [(block: TableBlock, cell: TableView.Cell, index: Int)] {
        tableAttachments.flatMap { _, attachment in
            attachment.block.content.pasteWidgets.map { (attachment.block, $0.cell, $0.index) }
        }
    }

    /// Writes `entry` where the `:paste` at `index` in `cell` of the table points, and moves the
    /// widget on past it, as one undoable step. Returns what the step did, or nothing when
    /// nothing was written.
    @discardableResult
    func pasteEntry(_ entry: NSAttributedString, forWidgetIn block: TableBlock, cell: TableView.Cell,
                    index: Int) -> [CellPasteStep] {
        guard isEditable, location(of: block) != nil else { return [] }
        let pieces = TableView.pastePieces(from: entry)
        let old = block.content
        var content = old
        var widget = cell
        var steps: [CellPasteStep] = []
        if let step = content.pasteStep(pieces, widgetIn: widget, index: index) {
            steps.append(step)
            widget = step.widget
        }
        guard !steps.isEmpty else { return [] }
        content.normalize()
        let table = tableView(for: block)
        // The cell being edited stays the same cell, wherever the new rows and columns put it.
        let editing = table?.active.map { active in steps.reduce(active) { $1.map($0) } }
        table?.commitSession()
        registerTableUndo(block, restoring: old, actionName: "Paste Copied Item")
        block.content = content
        if let table, let editing { table.follow(to: editing) }
        tableDidChange(block)
        table?.commitSession()
        table?.lookUpMissing(in: content.allLinks)
        return steps
    }

    /// Writes into every `:paste` in the note's tables, each with an entry of its own from
    /// `entry` (nil: none left), each widget found again after the ones before it in its table
    /// have added rows or columns. Returns whether anything was written.
    func pasteEntryIntoTables(_ entry: () -> NSAttributedString?) -> Bool {
        var wrote = false
        for (_, attachment) in tableAttachments {
            let block = attachment.block
            var remaining = block.content.pasteWidgets
            while !remaining.isEmpty {
                let (cell, index) = remaining.removeFirst()
                guard let text = entry() else { return wrote }
                let steps = pasteEntry(text, forWidgetIn: block, cell: cell, index: index)
                guard !steps.isEmpty else { continue }
                wrote = true
                // Later widgets move along with the rows and columns this one added. One it wrote
                // over is gone (and is found missing); one whose cell it moved into is gone too.
                remaining = remaining.map { (steps.reduce($0.cell) { $1.map($0) }, $0.index) }
                    .filter { $0.cell != steps.last?.widget }
            }
        }
        return wrote
    }
}
