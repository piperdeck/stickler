import AppKit

/// What a table holds: its cells, row by row, and how it's set out.
public struct TableContent: Codable, Equatable {
    /// The most rows, and the most columns, that can be frozen.
    public static let maxFrozen = 3

    /// The cells' text, row by row. Always rectangular, with at least one cell.
    public var cells: [[String]]
    /// The image each cell holds instead of text, if any, row by row; the same shape as `cells`.
    public var images: [[TableImage?]]
    /// The widest each column is drawn, in points. Nil: the default maximum. A column is only
    /// as wide as its widest cell needs, up to this.
    public var columnWidths: [Double?]
    /// The tallest each row is drawn, in points. Nil: as tall as its cells need.
    public var rowHeights: [Double?]
    /// How many rows, from the top, stay in view while the rest scrolls under them.
    public var frozenRows: Int
    /// How many columns, from the left, stay in view while the rest scrolls under them.
    public var frozenColumns: Int

    public init(cells: [[String]] = [[""]], images: [[TableImage?]]? = nil, columnWidths: [Double?]? = nil,
                rowHeights: [Double?]? = nil, frozenRows: Int = 0, frozenColumns: Int = 0) {
        self.cells = cells
        self.images = images ?? []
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
        images = cells.indices.map { r in
            let row = r < images.count ? Array(images[r].prefix(columns)) : []
            return row + Array(repeating: nil, count: columns - row.count)
        }
        columnWidths = Array((columnWidths + Array(repeating: nil, count: max(0, columns - columnWidths.count))).prefix(columns))
        rowHeights = Array((rowHeights + Array(repeating: nil, count: max(0, cells.count - rowHeights.count))).prefix(cells.count))
        frozenRows = min(max(0, frozenRows), Self.maxFrozen, cells.count)
        frozenColumns = min(max(0, frozenColumns), Self.maxFrozen, columns)
    }

    public mutating func insertRow(at index: Int) {
        let i = min(max(0, index), rowCount)
        cells.insert(Array(repeating: "", count: columnCount), at: i)
        images.insert(Array(repeating: nil, count: columnCount), at: i)
        rowHeights.insert(nil, at: i)
        if i < frozenRows { frozenRows = min(frozenRows + 1, Self.maxFrozen) }
        normalize()
    }

    public mutating func insertColumn(at index: Int) {
        let i = min(max(0, index), columnCount)
        for r in cells.indices { cells[r].insert("", at: i) }
        for r in images.indices { images[r].insert(nil, at: i) }
        columnWidths.insert(nil, at: i)
        if i < frozenColumns { frozenColumns = min(frozenColumns + 1, Self.maxFrozen) }
        normalize()
    }

    /// Removes a row, unless it's the only one.
    public mutating func removeRow(at index: Int) {
        guard rowCount > 1, cells.indices.contains(index) else { return }
        cells.remove(at: index)
        images.remove(at: index)
        rowHeights.remove(at: index)
        if index < frozenRows { frozenRows -= 1 }
        normalize()
    }

    /// Removes a column, unless it's the only one.
    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, (0..<columnCount).contains(index) else { return }
        for r in cells.indices { cells[r].remove(at: index) }
        for r in images.indices { images[r].remove(at: index) }
        columnWidths.remove(at: index)
        if index < frozenColumns { frozenColumns -= 1 }
        normalize()
    }

    /// Moves the row at `from` so it ends up at index `to`. Freezing stays with the
    /// positions, not the rows.
    public mutating func moveRow(_ from: Int, to: Int) {
        guard cells.indices.contains(from), cells.indices.contains(to), from != to else { return }
        cells.insert(cells.remove(at: from), at: to)
        images.insert(images.remove(at: from), at: to)
        rowHeights.insert(rowHeights.remove(at: from), at: to)
    }

    public mutating func moveColumn(_ from: Int, to: Int) {
        let columns = 0..<columnCount
        guard columns.contains(from), columns.contains(to), from != to else { return }
        for r in cells.indices { cells[r].insert(cells[r].remove(at: from), at: to) }
        for r in images.indices { images[r].insert(images[r].remove(at: from), at: to) }
        columnWidths.insert(columnWidths.remove(at: from), at: to)
    }

    /// Removes empty columns from the right and empty rows from the bottom, stopping at the
    /// first that has text, or that holds the cell being edited (`keeping`). Returns whether
    /// anything was removed.
    @discardableResult
    public mutating func pruneEmptyEdges(keepingRow: Int? = nil, keepingColumn: Int? = nil) -> Bool {
        var pruned = false
        while columnCount > 1, columnCount - 1 > (keepingColumn ?? -1),
              cells.indices.allSatisfy({ isEmpty(row: $0, column: columnCount - 1) }) {
            removeColumn(at: columnCount - 1)
            pruned = true
        }
        while rowCount > 1, rowCount - 1 > (keepingRow ?? -1),
              (0..<columnCount).allSatisfy({ isEmpty(row: rowCount - 1, column: $0) }) {
            removeRow(at: rowCount - 1)
            pruned = true
        }
        return pruned
    }

    /// Whether a cell holds neither text nor an image.
    public func isEmpty(row: Int, column: Int) -> Bool {
        cells[row][column].isEmpty && image(row: row, column: column) == nil
    }

    /// The image the cell holds, if any.
    public func image(row: Int, column: Int) -> TableImage? {
        row < images.count && column < images[row].count ? images[row][column] : nil
    }

    /// Puts `image` in the cell in place of its text (or, given nil, takes the image out).
    public mutating func setImage(_ image: TableImage?, row: Int, column: Int) {
        normalize()
        images[row][column] = image
        if image != nil { cells[row][column] = "" }
    }

    /// Every image in the table, row by row.
    public var allImages: [TableImage] { images.flatMap { $0.compactMap { $0 } } }

    /// The table as a Markdown table, for other apps. (Images are left out, as they are from
    /// the rest of the note.)
    public var markdown: String {
        func line(_ row: [String]) -> String {
            "| " + row.map {
                $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: CellText.softBreak, with: "<br>")
            }.joined(separator: " | ") + " |"
        }
        var lines = [line(cells[0]), "|" + Array(repeating: " --- |", count: columnCount).joined()]
        lines += cells.dropFirst().map(line)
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
        return TableContent(cells: rows)
    }
}

/// An image in a table cell. The file is in the `ImageStore`, as for images in the note's text.
/// It has no width of its own: it always fills its column, whose maximum width sets how big it is.
public struct TableImage: Codable, Hashable {
    /// The image's file name in the `ImageStore`.
    public var file: String
    public var background: NoteImage.Background?
    /// Nil: the whole image is shown.
    public var crop: NoteImage.Crop?

    public init(file: String, background: NoteImage.Background? = nil, crop: NoteImage.Crop? = nil) {
        self.file = file
        self.background = background
        self.crop = crop
    }

    enum CodingKeys: String, CodingKey { case file, background, crop }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        file = try c.decode(String.self, forKey: .file)
        background = try? c.decodeIfPresent(NoteImage.Background.self, forKey: .background)
        crop = (try? c.decodeIfPresent(NoteImage.Crop.self, forKey: .crop))?.flatMap { $0.rect.flatMap(ImageBlock.normalized).map(NoteImage.Crop.init) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(file, forKey: .file)
        try c.encodeIfPresent(background, forKey: .background)
        try c.encodeIfPresent(crop, forKey: .crop)
    }

    /// The image as one in a note's text would be, for drawing, copying and saving it.
    var block: ImageBlock { ImageBlock(file: file, background: background, crop: crop?.rect) }

    /// Its height for each point of width, as it's shown (cropped, if it is).
    var aspect: CGFloat {
        let size = block.naturalSize
        return size.height / max(1, size.width)
    }

    init(_ block: ImageBlock) {
        self.init(file: block.file, background: block.background, crop: block.crop.map(NoteImage.Crop.init))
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

    enum CodingKeys: String, CodingKey { case location, cells, images, columnWidths, rowHeights, frozenRows, frozenColumns }

    /// An image saved with its cell's position.
    private struct PlacedImage: Codable {
        var row: Int
        var column: Int
        var image: TableImage

        enum CodingKeys: String, CodingKey { case row, column }

        init(row: Int, column: Int, image: TableImage) {
            self.row = row
            self.column = column
            self.image = image
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            row = try c.decode(Int.self, forKey: .row)
            column = try c.decode(Int.self, forKey: .column)
            image = try TableImage(from: decoder)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(row, forKey: .row)
            try c.encode(column, forKey: .column)
            try image.encode(to: encoder)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        location = try c.decode(Int.self, forKey: .location)
        let cells = (try? c.decodeIfPresent([[String]].self, forKey: .cells)) ?? [[""]]
        var images: [[TableImage?]] = cells.map { Array(repeating: nil, count: $0.count) }
        for placed in (try? c.decodeIfPresent([PlacedImage].self, forKey: .images)) ?? []
        where images.indices.contains(placed.row) && images[placed.row].indices.contains(placed.column) {
            images[placed.row][placed.column] = placed.image
        }
        content = TableContent(cells: cells, images: images,
                               columnWidths: try? c.decodeIfPresent([Double?].self, forKey: .columnWidths),
                               rowHeights: try? c.decodeIfPresent([Double?].self, forKey: .rowHeights),
                               frozenRows: (try? c.decodeIfPresent(Int.self, forKey: .frozenRows)) ?? 0,
                               frozenColumns: (try? c.decodeIfPresent(Int.self, forKey: .frozenColumns)) ?? 0)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(location, forKey: .location)
        try c.encode(content.cells, forKey: .cells)
        var placed: [PlacedImage] = []
        for (r, row) in content.images.enumerated() {
            for (column, image) in row.enumerated() {
                if let image { placed.append(PlacedImage(row: r, column: column, image: image)) }
            }
        }
        if !placed.isEmpty { try c.encode(placed, forKey: .images) }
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

    init(_ content: TableContent = TableContent()) {
        self.content = content
    }

    convenience init(_ table: NoteTable) { self.init(table.content) }

    func noteTable(at location: Int) -> NoteTable { NoteTable(location: location, content: content) }

    func duplicate() -> TableBlock { TableBlock(content) }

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
            // An image fills its column, and has no width of its own: a column with one in it
            // is as wide as its maximum.
            let holdsImage = content.images.contains { c < $0.count && $0[c] != nil }
            let widest = holdsImage ? .greatestFiniteMagnitude
                : content.cells.map { CellText.size($0[c], font: m.font, width: nil).width }.max() ?? 0
            widths.append(max(m.minColumnWidth, min(ceil(widest) + 2 * m.padX, max(limit, m.minColumnWidth))).rounded())
        }
        var heights: [CGFloat] = []
        for r in 0..<content.rowCount {
            var tallest = m.lineHeight
            for c in 0..<content.columnCount {
                if let image = content.image(row: r, column: c) {
                    tallest = max(tallest, Self.imageSize(image, columnWidth: widths[c], metrics: m).height)
                } else if !content.cells[r][c].isEmpty {
                    tallest = max(tallest, CellText.size(content.cells[r][c], font: m.font, width: widths[c] - 2 * m.padX).height)
                }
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

    /// How big an image is drawn in a column `columnWidth` wide: as wide as the column's text
    /// would be, and as tall as that makes it.
    static func imageSize(_ image: TableImage, columnWidth: CGFloat, metrics m: TableMetrics) -> NSSize {
        let width = max(1, columnWidth - 2 * m.padX)
        return NSSize(width: width, height: (width * image.aspect).rounded())
    }

    /// Where a cell's image is drawn, in a cell drawn at `cell`.
    func imageRect(_ image: TableImage, inCell cell: NSRect) -> NSRect {
        let size = Self.imageSize(image, columnWidth: cell.width, metrics: metrics)
        return NSRect(x: cell.minX + metrics.padX, y: cell.minY + metrics.padY, width: size.width, height: size.height)
    }

    var gridSize: NSSize { NSSize(width: columnX.last ?? 0, height: rowY.last ?? 0) }

    /// The whole table, handles included, plus a little room below it. (One more point
    /// across, for the grid's right-hand line.)
    var size: NSSize {
        NSSize(width: gridOrigin.x + gridSize.width + 1, height: gridOrigin.y + gridSize.height + 1 + metrics.bottomPad)
    }

    /// The natural height of a cell's text (without padding), wrapped at its column's width.
    func contentHeight(_ text: String, column: Int) -> CGFloat {
        guard !text.isEmpty else { return metrics.lineHeight }
        return ceil(CellText.size(text, font: metrics.font, width: columnWidths[column] - 2 * metrics.padX).height)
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

    private static func set(_ text: String, font: NSFont, width: CGFloat?, color: NSColor = Theme.text) -> NSRange {
        _ = layoutManager
        container.size = NSSize(width: width.map { max($0, 1) } ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        storage.setAttributedString(NSAttributedString(string: text, attributes: attributes(font, color: color)))
        layoutManager.ensureLayout(for: container)
        return layoutManager.glyphRange(for: container)
    }

    /// The size of `text` set in `font`, wrapped at `width` (nil: on one line).
    static func size(_ text: String, font: NSFont, width: CGFloat?) -> NSSize {
        _ = set(text, font: font, width: width)
        let used = layoutManager.usedRect(for: container)
        return NSSize(width: used.width, height: max(used.height, lineHeight(font)))
    }

    static func draw(_ text: String, font: NSFont, color: NSColor, width: CGFloat, at point: NSPoint) {
        guard !text.isEmpty else { return }
        let glyphs = set(text, font: font, width: width, color: color)
        layoutManager.drawGlyphs(forGlyphRange: glyphs, at: point)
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
