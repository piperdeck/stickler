import AppKit

/// What a table holds: its cells, row by row, and how it's set out.
public struct TableContent: Codable, Equatable {
    /// The most rows, and the most columns, that can be frozen.
    public static let maxFrozen = 3

    /// The cells' text, row by row. Always rectangular, with at least one cell.
    public var cells: [[String]]
    /// The link chips in each cell, the same shape as `cells`. Each is a U+FFFC in its cell's
    /// text, at its `location` there.
    public var links: [[[NoteLink]]]
    /// The widest each column is drawn, in points. Nil: the default maximum. A column is only
    /// as wide as its widest cell needs, up to this.
    public var columnWidths: [Double?]
    /// The tallest each row is drawn, in points. Nil: as tall as its cells need.
    public var rowHeights: [Double?]
    /// How many rows, from the top, stay in view while the rest scrolls under them.
    public var frozenRows: Int
    /// How many columns, from the left, stay in view while the rest scrolls under them.
    public var frozenColumns: Int

    public init(cells: [[String]] = [[""]], links: [[[NoteLink]]]? = nil, columnWidths: [Double?]? = nil,
                rowHeights: [Double?]? = nil, frozenRows: Int = 0, frozenColumns: Int = 0) {
        self.cells = cells
        self.links = links ?? []
        self.columnWidths = columnWidths ?? []
        self.rowHeights = rowHeights ?? []
        self.frozenRows = frozenRows
        self.frozenColumns = frozenColumns
        normalize()
    }

    public var rowCount: Int { cells.count }
    public var columnCount: Int { cells.first?.count ?? 0 }

    /// Makes the table rectangular, at least 1×1, with a size setting for every row and
    /// column, and no more frozen than there is or than is allowed.
    public mutating func normalize() {
        if cells.isEmpty { cells = [[""]] }
        let columns = max(1, cells.map(\.count).max() ?? 1)
        cells = cells.map { $0 + Array(repeating: "", count: columns - $0.count) }
        normalizeLinks()
        columnWidths = Array((columnWidths + Array(repeating: nil, count: max(0, columns - columnWidths.count))).prefix(columns))
        rowHeights = Array((rowHeights + Array(repeating: nil, count: max(0, cells.count - rowHeights.count))).prefix(cells.count))
        frozenRows = min(max(0, frozenRows), Self.maxFrozen, cells.count)
        frozenColumns = min(max(0, frozenColumns), Self.maxFrozen, columns)
    }

    public mutating func insertRow(at index: Int) {
        let i = min(max(0, index), rowCount)
        cells.insert(Array(repeating: "", count: columnCount), at: i)
        links.insert(Array(repeating: [], count: columnCount), at: i)
        rowHeights.insert(nil, at: i)
        if i < frozenRows { frozenRows = min(frozenRows + 1, Self.maxFrozen) }
        normalize()
    }

    public mutating func insertColumn(at index: Int) {
        let i = min(max(0, index), columnCount)
        for r in cells.indices { cells[r].insert("", at: i) }
        for r in links.indices { links[r].insert([], at: i) }
        columnWidths.insert(nil, at: i)
        if i < frozenColumns { frozenColumns = min(frozenColumns + 1, Self.maxFrozen) }
        normalize()
    }

    /// Removes a row, unless it's the only one.
    public mutating func removeRow(at index: Int) {
        guard rowCount > 1, cells.indices.contains(index) else { return }
        cells.remove(at: index)
        links.remove(at: index)
        rowHeights.remove(at: index)
        if index < frozenRows { frozenRows -= 1 }
        normalize()
    }

    /// Removes a column, unless it's the only one.
    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, (0..<columnCount).contains(index) else { return }
        for r in cells.indices { cells[r].remove(at: index) }
        for r in links.indices { links[r].remove(at: index) }
        columnWidths.remove(at: index)
        if index < frozenColumns { frozenColumns -= 1 }
        normalize()
    }

    /// Moves the row at `from` so it ends up at index `to`. Freezing stays with the
    /// positions, not the rows.
    public mutating func moveRow(_ from: Int, to: Int) {
        guard cells.indices.contains(from), cells.indices.contains(to), from != to else { return }
        cells.insert(cells.remove(at: from), at: to)
        links.insert(links.remove(at: from), at: to)
        rowHeights.insert(rowHeights.remove(at: from), at: to)
    }

    public mutating func moveColumn(_ from: Int, to: Int) {
        let columns = 0..<columnCount
        guard columns.contains(from), columns.contains(to), from != to else { return }
        for r in cells.indices { cells[r].insert(cells[r].remove(at: from), at: to) }
        for r in links.indices { links[r].insert(links[r].remove(at: from), at: to) }
        columnWidths.insert(columnWidths.remove(at: from), at: to)
    }

    /// Removes empty columns from the right and empty rows from the bottom, stopping at the
    /// first that has text, or that holds the cell being edited (`keeping`). Returns whether
    /// anything was removed.
    @discardableResult
    public mutating func pruneEmptyEdges(keepingRow: Int? = nil, keepingColumn: Int? = nil) -> Bool {
        var pruned = false
        while columnCount > 1, columnCount - 1 > (keepingColumn ?? -1), cells.allSatisfy({ $0[columnCount - 1].isEmpty }) {
            removeColumn(at: columnCount - 1)
            pruned = true
        }
        while rowCount > 1, rowCount - 1 > (keepingRow ?? -1), cells[rowCount - 1].allSatisfy(\.isEmpty) {
            removeRow(at: rowCount - 1)
            pruned = true
        }
        return pruned
    }

    /// The table as a Markdown table, for other apps. Link chips are written `[title](address)`.
    public var markdown: String {
        func line(_ row: Int) -> String {
            "| " + (0..<columnCount).map {
                markdownText(row: row, column: $0)
                    .replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: CellText.softBreak, with: "<br>")
            }.joined(separator: " | ") + " |"
        }
        var lines = [line(0), "|" + Array(repeating: " --- |", count: columnCount).joined()]
        lines += (1..<rowCount).map(line)
        return lines.joined(separator: "\n")
    }

    /// Reads a Markdown table (a header row, a `---` row, then the other rows) back in.
    public static func parseMarkdown(_ lines: [String]) -> TableContent? {
        func cells(_ line: String) -> [String]? {
            var s = line.trimmingCharacters(in: .whitespaces)
            guard s.hasPrefix("|"), s.hasSuffix("|"), s.count >= 2 else { return nil }
            s = String(s.dropFirst().dropLast())
            var out: [String] = []
            var current = ""
            var escaped = false
            for ch in s {
                if escaped {
                    current.append(ch == "|" ? "|" : "\\\(ch)")
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "|" {
                    out.append(current.trimmingCharacters(in: .whitespaces))
                    current = ""
                } else {
                    current.append(ch)
                }
            }
            if escaped { current.append("\\") }
            out.append(current.trimmingCharacters(in: .whitespaces))
            return out.map {
                $0.replacingOccurrences(of: #"<br\s*/?>"#, with: CellText.softBreak, options: [.regularExpression, .caseInsensitive])
            }
        }
        guard lines.count >= 2, let header = cells(lines[0]), let rule = cells(lines[1]), rule.count == header.count,
              rule.allSatisfy({ !$0.isEmpty && $0.allSatisfy { ":-".contains($0) } && $0.contains("-") }) else { return nil }
        var rows = [header]
        for line in lines.dropFirst(2) {
            guard let row = cells(line) else { return nil }
            rows.append(row)
        }
        return TableContent(markdownCells: rows)
    }
}

/// A table saved in a note. In the text it is a single attachment character (U+FFFC) at
/// `location`, on a line of its own.
public struct NoteTable: Codable, Equatable {
    public var location: Int
    public var content: TableContent

    public init(location: Int, content: TableContent) {
        self.location = location
        self.content = content
    }

    enum CodingKeys: String, CodingKey { case location, cells, links, columnWidths, rowHeights, frozenRows, frozenColumns }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        location = try c.decode(Int.self, forKey: .location)
        let cells = (try? c.decodeIfPresent([[String]].self, forKey: .cells)) ?? [[""]]
        content = TableContent(cells: cells,
                               links: CellLink.grid((try? c.decodeIfPresent([CellLink].self, forKey: .links)) ?? [], shape: cells),
                               columnWidths: try? c.decodeIfPresent([Double?].self, forKey: .columnWidths),
                               rowHeights: try? c.decodeIfPresent([Double?].self, forKey: .rowHeights),
                               frozenRows: (try? c.decodeIfPresent(Int.self, forKey: .frozenRows)) ?? 0,
                               frozenColumns: (try? c.decodeIfPresent(Int.self, forKey: .frozenColumns)) ?? 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(location, forKey: .location)
        try c.encode(content.cells, forKey: .cells)
        let links = CellLink.list(content.links)
        if !links.isEmpty { try c.encode(links, forKey: .links) }
        if content.columnWidths.contains(where: { $0 != nil }) { try c.encode(content.columnWidths, forKey: .columnWidths) }
        if content.rowHeights.contains(where: { $0 != nil }) { try c.encode(content.rowHeights, forKey: .rowHeights) }
        if content.frozenRows > 0 { try c.encode(content.frozenRows, forKey: .frozenRows) }
        if content.frozenColumns > 0 { try c.encode(content.frozenColumns, forKey: .frozenColumns) }
    }
}

// MARK: - Live table state

/// The live state of one table in the editor. Edits change it in place; the note's undo
/// manager keeps the earlier contents.
final class TableBlock: NSObject {
    var content: TableContent {
        didSet { cachedLayout = nil }
    }
    /// Set for a table made from pasted Markdown, whose chips' pages are still to be looked up.
    var needsLookUp = false

    init(_ content: TableContent = TableContent()) {
        self.content = content
    }

    convenience init(_ table: NoteTable) { self.init(table.content) }

    func noteTable(at location: Int) -> NoteTable { NoteTable(location: location, content: content) }

    func duplicate() -> TableBlock {
        let copy = TableBlock(content)
        copy.needsLookUp = needsLookUp
        return copy
    }

    private var cachedLayout: TableLayout?

    /// Where everything goes, for cells set in `font`.
    func layout(font: NSFont) -> TableLayout {
        if let cached = cachedLayout, cached.metrics.font == font { return cached }
        let layout = TableLayout(content: content, metrics: TableMetrics(font: font))
        cachedLayout = layout
        return layout
    }
}

/// Sizes that depend on the cells' font.
struct TableMetrics {
    let font: NSFont
    let padX: CGFloat
    let padY: CGFloat
    let lineHeight: CGFloat
    /// How thick the grab handles above the columns and beside the rows are.
    let handle: CGFloat = 8
    /// The space between the handles and the cells.
    let handleGap: CGFloat = 3
    let topPad: CGFloat = 4
    let bottomPad: CGFloat = 6
    let minColumnWidth: CGFloat
    let defaultMaxColumnWidth: CGFloat
    var minRowHeight: CGFloat { lineHeight + 2 * padY }

    init(font: NSFont) {
        self.font = font
        let size = font.pointSize
        padX = (size * 0.45).rounded()
        padY = max(2, (size * 0.2).rounded())
        lineHeight = CellText.lineHeight(font)
        minColumnWidth = (size * 3).rounded()
        defaultMaxColumnWidth = (size * 16).rounded()
    }

    /// The widest a column can be set to.
    static let maxColumnWidth: CGFloat = 2000
    static let maxRowHeight: CGFloat = 2000
}

/// Where a table's handles and cells go, relative to the table's top-left corner, before
/// any scrolling or freezing.
struct TableLayout {
    let metrics: TableMetrics
    /// How wide each column is drawn, and how tall each row.
    let columnWidths: [CGFloat]
    let rowHeights: [CGFloat]
    /// Where each column and row starts, relative to the first; one more than there are
    /// columns or rows, the last being where the grid ends.
    let columnX: [CGFloat]
    let rowY: [CGFloat]
    /// Where the first cell's top-left corner is.
    let gridOrigin: NSPoint

    init(content: TableContent, metrics m: TableMetrics) {
        metrics = m
        var widths: [CGFloat] = []
        for c in 0..<content.columnCount {
            let limit = content.columnWidths[c].map { CGFloat($0) } ?? m.defaultMaxColumnWidth
            let widest = (0..<content.rowCount).map { CellText.size(content, row: $0, column: c, font: m.font, width: nil).width }.max() ?? 0
            widths.append(max(m.minColumnWidth, min(ceil(widest) + 2 * m.padX, max(limit, m.minColumnWidth))).rounded())
        }
        var heights: [CGFloat] = []
        for r in 0..<content.rowCount {
            var tallest = m.lineHeight
            for c in 0..<content.columnCount where !content.cells[r][c].isEmpty {
                tallest = max(tallest, CellText.size(content, row: r, column: c, font: m.font, width: widths[c] - 2 * m.padX).height)
            }
            let natural = ceil(tallest) + 2 * m.padY
            let limit = content.rowHeights[r].map { max(CGFloat($0), m.minRowHeight) } ?? .greatestFiniteMagnitude
            heights.append(min(natural, limit).rounded())
        }
        columnWidths = widths
        rowHeights = heights
        columnX = widths.reduce(into: [0]) { $0.append($0.last! + $1) }
        rowY = heights.reduce(into: [0]) { $0.append($0.last! + $1) }
        gridOrigin = NSPoint(x: m.handle + m.handleGap, y: m.topPad + m.handle + m.handleGap)
    }

    var gridSize: NSSize { NSSize(width: columnX.last ?? 0, height: rowY.last ?? 0) }

    /// The whole table, handles included, plus a little room below it. (One more point
    /// across, for the grid's right-hand line.)
    var size: NSSize {
        NSSize(width: gridOrigin.x + gridSize.width + 1, height: gridOrigin.y + gridSize.height + 1 + metrics.bottomPad)
    }

    /// The natural height of a cell's text (without padding), wrapped at its column's width.
    func contentHeight(_ text: NSAttributedString, column: Int) -> CGFloat {
        guard text.length > 0 else { return metrics.lineHeight }
        return ceil(CellText.size(text, width: columnWidths[column] - 2 * metrics.padX, font: metrics.font).height)
    }
}

/// Measures and draws a cell's text exactly the way the cell editor lays it out.
enum CellText {
    /// A line break within a cell (Shift-Return): the Unicode line separator, so the cell
    /// stays one paragraph. In Markdown tables it's written as `<br>`.
    static let softBreak = "\u{2028}"

    nonisolated(unsafe) private static let storage = NSTextStorage()
    nonisolated(unsafe) private static let layoutManager: NSLayoutManager = {
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        return layout
    }()
    nonisolated(unsafe) private static let container: NSTextContainer = {
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        return container
    }()

    static func attributes(_ font: NSFont, color: NSColor = Theme.text) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color]
    }

    private static func set(_ text: NSAttributedString, width: CGFloat?) -> NSRange {
        _ = layoutManager
        container.size = NSSize(width: width.map { max($0, 1) } ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        storage.setAttributedString(text)
        layoutManager.ensureLayout(for: container)
        return layoutManager.glyphRange(for: container)
    }

    /// The size of `text` set in `font`, wrapped at `width` (nil: on one line).
    static func size(_ text: String, font: NSFont, width: CGFloat?) -> NSSize {
        size(NSAttributedString(string: text, attributes: attributes(font)), width: width, font: font)
    }

    /// The size of `text` (already set in its fonts), wrapped at `width` (nil: on one line).
    static func size(_ text: NSAttributedString, width: CGFloat?, font: NSFont) -> NSSize {
        _ = set(text, width: width)
        let used = layoutManager.usedRect(for: container)
        return NSSize(width: used.width, height: max(used.height, lineHeight(font)))
    }

    /// The size of a cell's text, link chips and all.
    static func size(_ content: TableContent, row: Int, column: Int, font: NSFont, width: CGFloat?) -> NSSize {
        guard content.hasLinks(row: row, column: column) else { return size(content.cells[row][column], font: font, width: width) }
        return size(content.displayText(row: row, column: column, font: font), width: width, font: font)
    }

    static func draw(_ text: String, font: NSFont, color: NSColor, width: CGFloat, at point: NSPoint) {
        guard !text.isEmpty else { return }
        draw(NSAttributedString(string: text, attributes: attributes(font, color: color)), width: width, at: point)
    }

    /// Draws `text` (already set in its fonts), link chips and all.
    static func draw(_ text: NSAttributedString, width: CGFloat, at point: NSPoint) {
        guard text.length > 0 else { return }
        let glyphs = set(text, width: width)
        layoutManager.drawGlyphs(forGlyphRange: glyphs, at: point)
    }

    /// The character of `text`, wrapped at `width`, drawn under `point` (relative to where the
    /// text starts), if it's an attachment such as a link chip, with where it's drawn.
    static func attachment(in text: NSAttributedString, width: CGFloat, at point: NSPoint) -> (index: Int, rect: NSRect)? {
        guard text.length > 0 else { return nil }
        let glyphs = set(text, width: width)
        guard glyphs.length > 0 else { return nil }
        let glyph = layoutManager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < NSMaxRange(glyphs) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < text.length, text.attribute(.attachment, at: index, effectiveRange: nil) != nil else { return nil }
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        return rect.contains(point) ? (index, rect) : nil
    }

    nonisolated(unsafe) private static var lineHeights: [NSFont: CGFloat] = [:]

    static func lineHeight(_ font: NSFont) -> CGFloat {
        if let cached = lineHeights[font] { return cached }
        let height = ceil(layoutManager.defaultLineHeight(for: font))
        lineHeights[font] = height
        return height
    }
}

// MARK: - Attachment

/// The attachment behind each table character. Its cell only takes up the room: the table
/// itself is a `TableView` laid over it.
final class TableAttachment: NSTextAttachment {
    let block: TableBlock

    init(_ block: TableBlock) {
        self.block = block
        super.init(data: nil, ofType: nil)
        attachmentCell = TableAttachmentCell(block: block)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func string(for block: TableBlock, attributes: [NSAttributedString.Key: Any] = [:]) -> NSMutableAttributedString {
        let s = NSMutableAttributedString(attachment: TableAttachment(block))
        if !attributes.isEmpty {
            var attrs = attributes
            attrs[.attachment] = s.attribute(.attachment, at: 0, effectiveRange: nil)
            s.setAttributes(attrs, range: NSRange(location: 0, length: s.length))
        }
        return s
    }
}

final class TableAttachmentCell: NSTextAttachmentCell {
    let block: TableBlock

    init(block: TableBlock) {
        self.block = block
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func font(in layoutManager: NSLayoutManager?) -> NSFont {
        (layoutManager as? NoteLayoutManager)?.style.regular ?? .systemFont(ofSize: NSFont.systemFontSize)
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        // As wide as a line of its paragraph, so nothing fits beside it. A wider table runs on
        // under the note's edge.
        var available = lineFrag.width
        var descender: CGFloat = 0
        let layoutManager = textContainer.layoutManager
        if let storage = layoutManager?.textStorage, charIndex < storage.length {
            if let paragraph = storage.attribute(.paragraphStyle, at: charIndex, effectiveRange: nil) as? NSParagraphStyle {
                available -= max(paragraph.headIndent, paragraph.firstLineHeadIndent)
                if paragraph.tailIndent < 0 { available += paragraph.tailIndent }
            }
            if let font = storage.attribute(.font, at: charIndex, effectiveRange: nil) as? NSFont { descender = font.descender }
        }
        let size = block.layout(font: Self.font(in: layoutManager)).size
        return NSRect(x: 0, y: descender.rounded(), width: max(40, available), height: size.height)
    }

    override func cellSize() -> NSSize { block.layout(font: Self.font(in: nil)).size }
    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    // The table view draws the table.
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {}
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {}
}
