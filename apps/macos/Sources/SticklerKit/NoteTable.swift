import AppKit

/// Inline formatting within one cell's text: for each kind of formatting, by its saved name
/// ("bold", "italic"), the ranges of the text (in UTF-16) it covers. Saved as a JSON object,
/// `{"bold": [[0, 3]]}`. Kinds this version doesn't know are kept as they are.
public struct CellFormatting: Codable, Equatable {
    public private(set) var spans: [String: [Span]]

    public init(_ spans: [String: [Span]] = [:]) {
        self.spans = spans.filter { !$0.value.isEmpty }
    }

    public var isEmpty: Bool { spans.isEmpty }

    public subscript(name: String) -> [Span] {
        get { spans[name] ?? [] }
        set { spans[name] = newValue.isEmpty ? nil : newValue }
    }

    public init(from decoder: Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([String: [Span]].self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(spans)
    }

    /// One kind of formatting: the name it's saved under, and the attribute that carries it in
    /// attributed text. `value` nil means the attribute is a flag (`true`); a kind that comes in
    /// several varieties (a highlight color, say) registers one kind per value, each with its own
    /// name ("highlight-yellow") and the attribute's value for it ("yellow").
    public struct Kind {
        public let name: String
        public let key: NSAttributedString.Key
        public let value: String?

        public init(name: String, key: NSAttributedString.Key, value: String? = nil) {
            self.name = name
            self.key = key
            self.value = value
        }

        var attributeValue: Any { value ?? true }

        func matches(_ attribute: Any?) -> Bool {
            guard let attribute else { return false }
            if let value { return (attribute as? String) == value }
            return true
        }
    }

    /// Every kind of formatting a cell can hold. Add a kind here to have cells keep it: the cell
    /// editor, copy and paste, saving and undo all carry every kind listed.
    static let kinds: [Kind] = [
        Kind(name: "bold", key: .stBold),
        Kind(name: "italic", key: .stItalic),
        Kind(name: "strikethrough", key: .stStrikethrough),
    ] + HighlightColor.allCases.map { Kind(name: "highlight-\($0.rawValue)", key: .stHighlight, value: $0.rawValue) }

    /// The attributes that carry formatting, each once.
    static var keys: [NSAttributedString.Key] {
        var seen = Set<NSAttributedString.Key>()
        return kinds.map(\.key).filter { seen.insert($0).inserted }
    }

    /// The formatting of attributed text, read from its attributes.
    public init(of s: NSAttributedString) {
        var spans: [String: [Span]] = [:]
        let all = NSRange(location: 0, length: s.length)
        for kind in Self.kinds {
            var found: [Span] = []
            s.enumerateAttribute(kind.key, in: all, options: []) { value, range, _ in
                guard kind.matches(value) else { return }
                if let last = found.last, last.location + last.length == range.location {
                    found[found.count - 1].length += range.length
                } else {
                    found.append(Span(range))
                }
            }
            if !found.isEmpty { spans[kind.name] = found }
        }
        self.init(spans)
    }

    /// Puts the formatting on `s` as attributes. Kinds this version doesn't know are left off.
    public func apply(to s: NSMutableAttributedString) {
        for kind in Self.kinds {
            for span in self[kind.name] {
                let start = max(0, min(span.location, s.length))
                let end = max(start, min(span.location + span.length, s.length))
                if end > start { s.addAttribute(kind.key, value: kind.attributeValue, range: NSRange(location: start, length: end - start)) }
            }
        }
    }

    /// The formatting with every range cut down to fit text `length` long.
    func clamped(toLength length: Int) -> CellFormatting {
        guard !isEmpty else { return self }
        var out: [String: [Span]] = [:]
        for (name, list) in spans {
            out[name] = list.compactMap { span in
                let start = max(0, min(span.location, length))
                let end = max(start, min(span.location + span.length, length))
                return end > start ? Span(start, end - start) : nil
            }
        }
        return CellFormatting(out)
    }
}

/// What a table holds: its cells, row by row, and how it's set out.
public struct TableContent: Codable, Equatable {
    /// The most rows, and the most columns, that can be frozen.
    public static let maxFrozen = 3

    /// The cells' text, row by row. Always rectangular, with at least one cell.
    public var cells: [[String]]
    /// The image each cell holds instead of text, if any, row by row; the same shape as `cells`.
    public var images: [[TableImage?]]
    /// Each cell's bold, italic and so on, in the same shape as `cells`. Set a cell's text with
    /// `setText` to keep the two in step.
    public var formatting: [[CellFormatting]]
    /// The link chips in each cell, the same shape as `cells`. Each is a U+FFFC in its cell's
    /// text, at its `location` there.
    public var links: [[[NoteLink]]]
    /// The `:paste` widgets in each cell, the same shape as `cells`, each a U+FFFC in its
    /// cell's text, at its `location` there, as links are.
    public var widgets: [[[NoteWidget]]]
    /// The date stamps in each cell, the same shape as `cells`, likewise.
    public var stamps: [[[NoteStamp]]]
    /// The widest each column is drawn, in points. Nil: the default maximum. A column is only
    /// as wide as its widest cell needs, up to this.
    public var columnWidths: [Double?]
    /// The tallest each row is drawn, in points. Nil: as tall as its cells need.
    public var rowHeights: [Double?]
    /// How many rows, from the top, stay in view while the rest scrolls under them.
    public var frozenRows: Int
    /// How many columns, from the left, stay in view while the rest scrolls under them.
    public var frozenColumns: Int

    public init(cells: [[String]] = [[""]], formatting: [[CellFormatting]]? = nil, images: [[TableImage?]]? = nil,
                links: [[[NoteLink]]]? = nil, widgets: [[[NoteWidget]]]? = nil, stamps: [[[NoteStamp]]]? = nil,
                columnWidths: [Double?]? = nil, rowHeights: [Double?]? = nil,
                frozenRows: Int = 0, frozenColumns: Int = 0) {
        self.cells = cells
        self.formatting = formatting ?? []
        self.images = images ?? []
        self.links = links ?? []
        self.widgets = widgets ?? []
        self.stamps = stamps ?? []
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
        // Formatting takes the cells' shape, and covers no more than each cell's text.
        formatting = cells.indices.map { r in
            let row = r < formatting.count ? formatting[r] : []
            return (0..<columns).map { c in
                c < row.count ? row[c].clamped(toLength: (cells[r][c] as NSString).length) : CellFormatting()
            }
        }
        images = cells.indices.map { r in
            let row = r < images.count ? Array(images[r].prefix(columns)) : []
            return row + Array(repeating: nil, count: columns - row.count)
        }
        normalizeObjects()
        columnWidths = Array((columnWidths + Array(repeating: nil, count: max(0, columns - columnWidths.count))).prefix(columns))
        rowHeights = Array((rowHeights + Array(repeating: nil, count: max(0, cells.count - rowHeights.count))).prefix(cells.count))
        frozenRows = min(max(0, frozenRows), Self.maxFrozen, cells.count)
        frozenColumns = min(max(0, frozenColumns), Self.maxFrozen, columns)
    }

    public mutating func insertRow(at index: Int) {
        let i = min(max(0, index), rowCount)
        cells.insert(Array(repeating: "", count: columnCount), at: i)
        links.insert(Array(repeating: [], count: columnCount), at: i)
        widgets.insert(Array(repeating: [], count: columnCount), at: i)
        stamps.insert(Array(repeating: [], count: columnCount), at: i)
        formatting.insert(Array(repeating: CellFormatting(), count: columnCount), at: i)
        images.insert(Array(repeating: nil, count: columnCount), at: i)
        rowHeights.insert(nil, at: i)
        if i < frozenRows { frozenRows = min(frozenRows + 1, Self.maxFrozen) }
        normalize()
    }

    public mutating func insertColumn(at index: Int) {
        let i = min(max(0, index), columnCount)
        for r in cells.indices {
            cells[r].insert("", at: i)
            formatting[r].insert(CellFormatting(), at: i)
        }
        for r in images.indices { images[r].insert(nil, at: i) }
        for r in links.indices { links[r].insert([], at: i) }
        for r in widgets.indices { widgets[r].insert([], at: i) }
        for r in stamps.indices { stamps[r].insert([], at: i) }
        columnWidths.insert(nil, at: i)
        if i < frozenColumns { frozenColumns = min(frozenColumns + 1, Self.maxFrozen) }
        normalize()
    }

    /// Removes a row, unless it's the only one.
    public mutating func removeRow(at index: Int) {
        guard rowCount > 1, cells.indices.contains(index) else { return }
        cells.remove(at: index)
        links.remove(at: index)
        widgets.remove(at: index)
        stamps.remove(at: index)
        formatting.remove(at: index)
        images.remove(at: index)
        rowHeights.remove(at: index)
        if index < frozenRows { frozenRows -= 1 }
        normalize()
    }

    /// Removes a column, unless it's the only one.
    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, (0..<columnCount).contains(index) else { return }
        for r in cells.indices {
            cells[r].remove(at: index)
            formatting[r].remove(at: index)
        }
        for r in images.indices { images[r].remove(at: index) }
        for r in links.indices { links[r].remove(at: index) }
        for r in widgets.indices { widgets[r].remove(at: index) }
        for r in stamps.indices { stamps[r].remove(at: index) }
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
        widgets.insert(widgets.remove(at: from), at: to)
        stamps.insert(stamps.remove(at: from), at: to)
        formatting.insert(formatting.remove(at: from), at: to)
        images.insert(images.remove(at: from), at: to)
        rowHeights.insert(rowHeights.remove(at: from), at: to)
    }

    public mutating func moveColumn(_ from: Int, to: Int) {
        let columns = 0..<columnCount
        guard columns.contains(from), columns.contains(to), from != to else { return }
        for r in cells.indices {
            cells[r].insert(cells[r].remove(at: from), at: to)
            formatting[r].insert(formatting[r].remove(at: from), at: to)
        }
        for r in images.indices { images[r].insert(images[r].remove(at: from), at: to) }
        for r in links.indices { links[r].insert(links[r].remove(at: from), at: to) }
        for r in widgets.indices { widgets[r].insert(widgets[r].remove(at: from), at: to) }
        for r in stamps.indices { stamps[r].insert(stamps[r].remove(at: from), at: to) }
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
        if image != nil {
            cells[row][column] = ""
            formatting[row][column] = CellFormatting()
            links[row][column] = []
            widgets[row][column] = []
            stamps[row][column] = []
        }
    }

    /// Every image in the table, row by row.
    public var allImages: [TableImage] { images.flatMap { $0.compactMap { $0 } } }


    /// Whether any cell has bold, italic or the like.
    public var hasFormatting: Bool { formatting.contains { $0.contains { !$0.isEmpty } } }

    /// A cell's text, with its formatting as attributes (`.stBold`, `.stItalic`…) and each link
    /// chip as a fresh `LinkChipAttachment`.
    public func attributedText(row: Int, column: Int) -> NSAttributedString {
        let s = attributedCell(row: row, column: column)
        formatting[row][column].apply(to: s)
        return s
    }

    /// Sets a cell's text and formatting, taking out any image it held.
    public mutating func setText(_ text: String, formatting cellFormatting: CellFormatting = CellFormatting(),
                                 row: Int, column: Int) {
        cells[row][column] = text
        formatting[row][column] = cellFormatting.clamped(toLength: (text as NSString).length)
        // Text takes the place of an image, and has no chips unless set from attributed text.
        if row < images.count, column < images[row].count { images[row][column] = nil }
        if row < links.count, column < links[row].count { links[row][column] = [] }
        if row < widgets.count, column < widgets[row].count { widgets[row][column] = [] }
        if row < stamps.count, column < stamps[row].count { stamps[row][column] = [] }
    }

    /// Sets a cell's text, formatting, link chips, widgets and stamps from attributed text
    /// (chips being `LinkChipAttachment`s, and so on).
    public mutating func setText(_ s: NSAttributedString, row: Int, column: Int) {
        setText(s.string, formatting: CellFormatting(of: s), row: row, column: column)
        links[row][column] = NoteDocument.links(in: s)
        widgets[row][column] = NoteDocument.widgets(in: s).filter { Self.cellWidgetKinds.contains($0.kind) }
        stamps[row][column] = NoteDocument.stamps(in: s)
    }

    /// The table as a Markdown table, for other apps. Bold and italic are written as `**` and `*`,
    /// and link chips as `[title](address)`. (Images are left out, as they are from the rest of
    /// the note.)
    public var markdown: String {
        func line(_ row: Int) -> String {
            "| " + (0..<columnCount).map {
                markdownCell(row: row, column: $0)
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

    enum CodingKeys: String, CodingKey { case location, cells, formatting, images, links, widgets, stamps, columnWidths, rowHeights, frozenRows, frozenColumns }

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
        content = TableContent(cells: cells,
                               formatting: try? c.decodeIfPresent([[CellFormatting]].self, forKey: .formatting),
                               images: images,
                               links: CellLink.grid((try? c.decodeIfPresent([CellLink].self, forKey: .links)) ?? [], shape: cells),
                               widgets: CellObject.grid((try? c.decodeIfPresent([CellObject<NoteWidget>].self, forKey: .widgets)) ?? [],
                                                        shape: cells),
                               stamps: CellObject.grid((try? c.decodeIfPresent([CellObject<NoteStamp>].self, forKey: .stamps)) ?? [],
                                                       shape: cells),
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
        let widgets = CellObject.list(content.widgets)
        if !widgets.isEmpty { try c.encode(widgets, forKey: .widgets) }
        let stamps = CellObject.list(content.stamps)
        if !stamps.isEmpty { try c.encode(stamps, forKey: .stamps) }
        var placed: [PlacedImage] = []
        for (r, row) in content.images.enumerated() {
            for (column, image) in row.enumerated() {
                if let image { placed.append(PlacedImage(row: r, column: column, image: image)) }
            }
        }
        if !placed.isEmpty { try c.encode(placed, forKey: .images) }
        // Only tables with formatting have it, so tables without stay as they always were.
        if content.hasFormatting { try c.encode(content.formatting, forKey: .formatting) }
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

    /// Where everything goes, for cells set in `fonts`.
    func layout(fonts: CellFonts) -> TableLayout {
        if let cached = cachedLayout, cached.metrics.fonts == fonts { return cached }
        let layout = TableLayout(content: content, metrics: TableMetrics(fonts: fonts))
        cachedLayout = layout
        return layout
    }

    func layout(font: NSFont) -> TableLayout { layout(fonts: CellFonts(font)) }
}

/// The faces a table's cells are set in: the note's text face, its bold and italic, and the
/// monospaced face of code.
struct CellFonts: Equatable {
    let regular: NSFont
    let bold: NSFont
    let italic: NSFont
    let boldItalic: NSFont
    let mono: NSFont

    init(_ style: NoteStyle) {
        regular = style.regular
        bold = style.bold
        italic = style.italic
        boldItalic = style.boldItalic
        mono = style.monoFont(bold: false, italic: false)
    }

    /// Faces derived from `font`, for a table outside a note.
    init(_ font: NSFont) {
        let manager = NSFontManager.shared
        regular = font
        bold = manager.convert(font, toHaveTrait: .boldFontMask)
        italic = manager.convert(font, toHaveTrait: .italicFontMask)
        boldItalic = manager.convert(bold, toHaveTrait: .italicFontMask)
        mono = .monospacedSystemFont(ofSize: (font.pointSize * 0.9).rounded(), weight: .regular)
    }

    func font(bold isBold: Bool, italic isItalic: Bool) -> NSFont {
        switch (isBold, isItalic) {
        case (true, true): return boldItalic
        case (true, false): return bold
        case (false, true): return italic
        case (false, false): return regular
        }
    }
}

/// Sizes that depend on the cells' font.
struct TableMetrics {
    let fonts: CellFonts
    var font: NSFont { fonts.regular }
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

    init(fonts: CellFonts) {
        self.fonts = fonts
        let size = fonts.regular.pointSize
        padX = (size * 0.45).rounded()
        padY = max(2, (size * 0.2).rounded())
        lineHeight = CellText.lineHeight(fonts.regular)
        minColumnWidth = (size * 3).rounded()
        defaultMaxColumnWidth = (size * 16).rounded()
    }

    init(font: NSFont) { self.init(fonts: CellFonts(font)) }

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
    /// Each cell's text, set in its fonts and colors, row by row.
    let styledCells: [[NSAttributedString]]

    init(content: TableContent, metrics m: TableMetrics) {
        metrics = m
        let styled = (0..<content.rowCount).map { r in
            (0..<content.columnCount).map { c in
                CellText.styled(content.attributedText(row: r, column: c), fonts: m.fonts)
            }
        }
        var widths: [CGFloat] = []
        for c in 0..<content.columnCount {
            let limit = content.columnWidths[c].map { CGFloat($0) } ?? m.defaultMaxColumnWidth
            // An image fills its column, and has no width of its own: a column with one in it
            // is as wide as its maximum.
            let holdsImage = content.images.contains { c < $0.count && $0[c] != nil }
            let widest = holdsImage ? .greatestFiniteMagnitude
                : styled.map { CellText.size($0[c], width: nil).width }.max() ?? 0
            widths.append(max(m.minColumnWidth, min(ceil(widest) + 2 * m.padX, max(limit, m.minColumnWidth))).rounded())
        }
        var heights: [CGFloat] = []
        for r in 0..<content.rowCount {
            var natural = m.minRowHeight
            for c in 0..<content.columnCount {
                if let image = content.image(row: r, column: c) {
                    // An image fills its cell, up to the grid line along its top.
                    natural = max(natural, ceil(Self.imageSize(image, columnWidth: widths[c], metrics: m).height) + Self.border)
                } else if !content.cells[r][c].isEmpty {
                    natural = max(natural, ceil(CellText.size(styled[r][c], width: widths[c] - 2 * m.padX).height) + 2 * m.padY)
                }
            }
            let limit = content.rowHeights[r].map { max(CGFloat($0), m.minRowHeight) } ?? .greatestFiniteMagnitude
            heights.append(min(natural, limit).rounded())
        }
        styledCells = styled
        columnWidths = widths
        rowHeights = heights
        columnX = widths.reduce(into: [0]) { $0.append($0.last! + $1) }
        rowY = heights.reduce(into: [0]) { $0.append($0.last! + $1) }
        gridOrigin = NSPoint(x: m.handle + m.handleGap, y: m.topPad + m.handle + m.handleGap)
    }

    /// How thick the grid's lines are. Each cell's are along its top and left edges.
    static let border: CGFloat = 1

    /// How big an image is drawn in a column `columnWidth` wide: filling the cell, inside its
    /// grid lines, with no padding, and as tall as that makes it.
    static func imageSize(_ image: TableImage, columnWidth: CGFloat, metrics m: TableMetrics) -> NSSize {
        let width = max(1, columnWidth - border)
        return NSSize(width: width, height: (width * image.aspect).rounded())
    }

    /// Where a cell's image is drawn, in a cell drawn at `cell`.
    func imageRect(_ image: TableImage, inCell cell: NSRect) -> NSRect {
        let size = Self.imageSize(image, columnWidth: cell.width, metrics: metrics)
        return NSRect(x: cell.minX + Self.border, y: cell.minY + Self.border, width: size.width, height: size.height)
    }

    var gridSize: NSSize { NSSize(width: columnX.last ?? 0, height: rowY.last ?? 0) }

    /// The whole table, handles included, plus a little room below it. (One more point
    /// across, for the grid's right-hand line.)
    var size: NSSize {
        NSSize(width: gridOrigin.x + gridSize.width + 1, height: gridOrigin.y + gridSize.height + 1 + metrics.bottomPad)
    }

    /// The natural height of a cell's styled text (without padding), wrapped at its column's width.
    func contentHeight(_ text: NSAttributedString, column: Int) -> CGFloat {
        guard text.length > 0 else { return metrics.lineHeight }
        return ceil(CellText.size(text, width: columnWidths[column] - 2 * metrics.padX).height)
    }
}

/// Measures, styles and draws a cell's text exactly the way the cell editor lays it out.
enum CellText {
    /// A line break within a cell (Shift-Return): the Unicode line separator, so the cell
    /// stays one paragraph. In Markdown tables it's written as `<br>`.
    static let softBreak = "\u{2028}"

    nonisolated(unsafe) private static let storage = NSTextStorage()
    nonisolated(unsafe) private static let layoutManager: CellLayoutManager = {
        let layout = CellLayoutManager()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        return layout
    }()
    nonisolated(unsafe) private static let container: NSTextContainer = {
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        return container
    }()

    /// How struck-through text is drawn: lined through, and a little quieter, as in a note.
    static let struckAttributes: [NSAttributedString.Key: Any] = [
        .strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: Theme.struckText,
    ]

    static func attributes(_ font: NSFont, color: NSColor = Theme.text) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color, .paragraphStyle: paragraphStyle(font)]
    }

    /// A cell's text (with its formatting flags) set in its fonts and colors.
    static func styled(_ text: NSAttributedString, fonts: CellFonts) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: text)
        restyle(out, fonts: fonts)
        return out
    }

    nonisolated(unsafe) private static var paragraphStyles: [NSFont: NSParagraphStyle] = [:]

    /// Every line at least as tall as a line of the regular face, so a line of nothing but
    /// (smaller) code doesn't come out shorter.
    private static func paragraphStyle(_ font: NSFont) -> NSParagraphStyle {
        if let cached = paragraphStyles[font] { return cached }
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight(font)
        paragraphStyles[font] = style
        return style
    }

    /// Derives the fonts and colors of a cell's text from its bold, italic and strikethrough flags
    /// and the inline code in it, as a note's text does: struck-through text is lined through and
    /// quieter, and code is monospaced, never bold, italic or struck through, with its backticks
    /// dimmed. The flags themselves are left alone.
    static func restyle(_ s: NSMutableAttributedString, fonts: CellFonts) {
        let all = NSRange(location: 0, length: s.length)
        guard all.length > 0 else { return }
        var runs: [(NSRange, NSFont, Bool)] = []
        s.enumerateAttributes(in: all, options: []) { attrs, range, _ in
            runs.append((range, fonts.font(bold: attrs[.stBold] != nil, italic: attrs[.stItalic] != nil), attrs[.stStrikethrough] != nil))
        }
        s.beginEditing()
        s.removeAttribute(.stInlineCode, range: all)
        s.removeAttribute(.strikethroughStyle, range: all)
        s.addAttributes([.foregroundColor: Theme.text, .paragraphStyle: paragraphStyle(fonts.regular)], range: all)
        for (range, font, struck) in runs {
            s.addAttribute(.font, value: font, range: range)
            if struck { s.addAttributes(struckAttributes, range: range) }
        }
        let ns = s.string as NSString
        for span in CodeParser.inlineSpans(ns, in: all) {
            s.removeAttribute(.strikethroughStyle, range: span)
            s.addAttributes([.stInlineCode: true, .font: fonts.mono, .foregroundColor: Theme.text], range: span)
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            s.addAttribute(.foregroundColor, value: Theme.codeDelimiter, range: NSRange(location: span.location, length: ticks))
            s.addAttribute(.foregroundColor, value: Theme.codeDelimiter,
                           range: NSRange(location: NSMaxRange(span) - ticks, length: ticks))
        }
        s.endEditing()
    }

    private static func set(_ text: NSAttributedString, width: CGFloat?) -> NSRange {
        _ = layoutManager
        container.size = NSSize(width: width.map { max($0, 1) } ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        storage.setAttributedString(text)
        layoutManager.ensureLayout(for: container)
        return layoutManager.glyphRange(for: container)
    }

    /// The size of styled `text`, wrapped at `width` (nil: on one line).
    static func size(_ text: NSAttributedString, width: CGFloat?) -> NSSize {
        _ = set(text, width: width)
        let used = layoutManager.usedRect(for: container)
        let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        return NSSize(width: used.width, height: max(used.height, font.map(lineHeight) ?? 0))
    }

    /// The size of plain `text` set in `font`, wrapped at `width` (nil: on one line).
    static func size(_ text: String, font: NSFont, width: CGFloat?) -> NSSize {
        let size = size(NSAttributedString(string: text, attributes: attributes(font)), width: width)
        return NSSize(width: size.width, height: max(size.height, lineHeight(font)))
    }

    /// Draws styled `text`, with a panel of `codeBackground` behind any code.
    static func draw(_ text: NSAttributedString, width: CGFloat, at point: NSPoint, codeBackground: NSColor?) {
        guard text.length > 0 else { return }
        let glyphs = set(text, width: width)
        layoutManager.codeBackground = codeBackground
        layoutManager.drawBackground(forGlyphRange: glyphs, at: point)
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

    /// The character of `text`, wrapped at `width`, drawn under `point` (relative to where the
    /// text starts), or the nearest one.
    static func characterIndex(in text: NSAttributedString, width: CGFloat, at point: NSPoint) -> Int {
        guard text.length > 0 else { return 0 }
        _ = set(text, width: width)
        let glyph = layoutManager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        return min(layoutManager.characterIndexForGlyph(at: glyph), text.length - 1)
    }

    /// Where a caret goes for a click at `point` (relative to where the text starts) in
    /// `text`, wrapped at `width`.
    static func insertionIndex(in text: NSAttributedString, width: CGFloat, at point: NSPoint) -> Int {
        guard text.length > 0 else { return 0 }
        _ = set(text, width: width)
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        var index = layoutManager.characterIndexForGlyph(at: glyph)
        guard index < text.length else { return text.length }
        // Past the middle of a character, the caret goes after it; but not past a line's break.
        let isBreak = (text.string as NSString).character(at: index) == 0x2028
        if fraction > 0.5, !isBreak { index = NSMaxRange((text.string as NSString).rangeOfComposedCharacterSequence(at: index)) }
        return min(index, text.length)
    }

    /// Where the cell editor would draw a caret at `index` in `text` (wrapped at `width`),
    /// relative to where the text starts, with no width. An empty cell's caret is a line of
    /// `font` tall.
    static func caretRect(in text: NSAttributedString, width: CGFloat, at index: Int, font: NSFont) -> NSRect {
        guard text.length > 0 else { return NSRect(x: 0, y: 0, width: 0, height: lineHeight(font)) }
        _ = set(text, width: width)
        let caret = NSRange(location: min(max(index, 0), text.length), length: 0)
        var count = 0
        guard let rects = layoutManager.rectArray(forCharacterRange: caret, withinSelectedCharacterRange: caret,
                                                  in: container, rectCount: &count), count > 0 else {
            return NSRect(x: 0, y: 0, width: 0, height: lineHeight(font))
        }
        return rects[0]
    }

    /// The rectangles a selection of `range` in `text` (wrapped at `width`) covers, relative
    /// to where the text starts.
    static func selectionRects(in text: NSAttributedString, width: CGFloat, range: NSRange) -> [NSRect] {
        guard text.length > 0, range.length > 0, NSMaxRange(range) <= text.length else { return [] }
        _ = set(text, width: width)
        var count = 0
        guard let rects = layoutManager.rectArray(forCharacterRange: range, withinSelectedCharacterRange: range,
                                                  in: container, rectCount: &count) else { return [] }
        return (0..<count).map { rects[$0] }
    }

    nonisolated(unsafe) private static var lineHeights: [NSFont: CGFloat] = [:]

    static func lineHeight(_ font: NSFont) -> CGFloat {
        if let cached = lineHeights[font] { return cached }
        let height = ceil(layoutManager.defaultLineHeight(for: font))
        lineHeights[font] = height
        return height
    }
}

/// Lays out a cell's text, drawing the rounded panel behind inline code that a note's text has.
final class CellLayoutManager: NSLayoutManager {
    var codeBackground: NSColor?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        if let storage = textStorage, let codeBackground, let container = textContainers.first {
            let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
            codeBackground.setFill()
            storage.enumerateAttribute(.stInlineCode, in: charRange, options: []) { value, range, _ in
                guard value != nil else { return }
                let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                        in: container) { rect, _ in
                    let box = rect.insetBy(dx: -2, dy: 0).offsetBy(dx: origin.x, dy: origin.y)
                    NSBezierPath(roundedRect: box, xRadius: 3.5, yRadius: 3.5).fill()
                }
            }
        }
        drawHighlights(forGlyphRange: glyphsToShow, at: origin)
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    /// Highlighted text gets the highlighter-pen stroke it has in a note's text: one per line,
    /// ending at the last word on it, and never over code. Link chips are highlighted too.
    private func drawHighlights(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        let ns = storage.string as NSString
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        var pieces: [(NSRange, HighlightColor)] = []
        storage.enumerateAttributes(in: charRange, options: []) { attrs, range, _ in
            guard attrs[.stInlineCode] == nil, let raw = attrs[.stHighlight] as? String,
                  let color = HighlightColor(rawValue: raw) else { return }
            if let last = pieces.last, last.1 == color, NSMaxRange(last.0) == range.location {
                pieces[pieces.count - 1].0.length += range.length
            } else {
                pieces.append((range, color))
            }
        }
        for (piece, color) in pieces {
            color.fill.setFill()
            let glyphs = glyphRange(forCharacterRange: piece, actualCharacterRange: nil)
            enumerateLineFragments(forGlyphRange: glyphs) { lineRect, _, _, lineGlyphs, _ in
                let onLine = NSIntersectionRange(lineGlyphs, glyphs)
                let chars = self.characterRange(forGlyphRange: onLine, actualGlyphRange: nil)
                var length = chars.length
                while length > 0, let scalar = UnicodeScalar(ns.character(at: chars.location + length - 1)),
                      CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar.value == 0x2028 { length -= 1 }
                guard length > 0 else { return }
                let trimmed = self.glyphRange(forCharacterRange: NSRange(location: chars.location, length: length), actualCharacterRange: nil)
                var box = self.boundingRect(forGlyphRange: trimmed, in: container)
                let font = storage.attribute(.font, at: chars.location, effectiveRange: nil) as? NSFont
                if let font {
                    // From ascender to descender around the baseline, as in a note.
                    let baseline = lineRect.minY + self.location(forGlyphAt: trimmed.location).y
                    box.origin.y = baseline - font.ascender
                    box.size.height = font.ascender - font.descender
                }
                let rect = box.insetBy(dx: -1.5, dy: 0).offsetBy(dx: origin.x, dy: origin.y)
                NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).fill()
            }
        }
    }
}

// MARK: - Attachment

/// The attachment behind each table character. Its cell only takes up the room: the table
/// itself is a `TableView` laid over it.
final class TableAttachment: NSTextAttachment, BlockAttachment {
    let block: TableBlock

    init(_ block: TableBlock) {
        self.block = block
        super.init(data: nil, ofType: nil)
        attachmentCell = TableAttachmentCell(block: block)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

final class TableAttachmentCell: NSTextAttachmentCell {
    let block: TableBlock

    init(block: TableBlock) {
        self.block = block
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func fonts(in layoutManager: NSLayoutManager?) -> CellFonts {
        guard let style = (layoutManager as? NoteLayoutManager)?.style else { return CellFonts(.systemFont(ofSize: NSFont.systemFontSize)) }
        return CellFonts(style)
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
        let size = block.layout(fonts: Self.fonts(in: layoutManager)).size
        return NSRect(x: 0, y: descender.rounded(), width: max(40, available), height: size.height)
    }

    override func cellSize() -> NSSize { block.layout(fonts: Self.fonts(in: nil)).size }
    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    // The table view draws the table.
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {}
    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {}
}
