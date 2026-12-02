import AppKit

/// A widget saved in a note: an object on a line of its own that works on the text above or
/// below it. In the text it is a single attachment character (U+FFFC) at `location`.
/// (Not to be confused with the desktop "Sticky Note" widgets.)
public struct NoteWidget: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable {
        /// Adds up the numbers it can see.
        case sum
        /// Counts the words, characters, lines, sentences or regex matches it can see.
        case count
        /// Works out `3 + 4 =` and `carrots = 4` in the lines it can see.
        case math
        /// Stops the sightline of every other widget.
        case end
        /// A horizontal rule, with room above and below it. Other widgets see past it.
        case hr
        /// Writes out whatever is copied to the clipboard, moving on a line each time.
        case paste
        /// An item in a numbered list. Unlike the others it's a list marker, at the start of a
        /// line of text, rather than a line of its own.
        case numlist
        /// A table of contents: the note's headings, each a link to its heading.
        case toc

        /// What the widget is typed as, after the colon.
        public var name: String { rawValue }

        /// Shown beside the name in the list of widgets.
        public var summary: String {
            switch self {
            case .sum: return "Adds up the numbers"
            case .count: return "Counts words, lines, sentences…"
            case .math: return "Works out sums like 3 + 4 ="
            case .end: return "Stops other widgets looking further"
            case .hr: return "A horizontal rule"
            case .paste: return "Writes out what you copy"
            case .numlist: return "An item in a numbered list"
            case .toc: return "A table of contents of the headings"
            }
        }

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            // A count was `:wc` before it could count more than words.
            guard let kind = Kind(rawValue: raw == "wc" ? "count" : raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No widget \(raw)"))
            }
            self = kind
        }

        /// Whether it looks up or down the note.
        public var hasDirection: Bool { ![.end, .hr, .numlist, .toc].contains(self) }

        /// Which way it looks when first typed: both ways, except a `:paste`, which writes downwards.
        public var defaultDirection: Direction { hasDirection && self != .paste ? .both : .down }
    }

    /// Which way a widget looks. In a note's text only up and down (or both, for any widget
    /// but a `:paste`) mean anything; a `:paste` in a table cell can point left or right too,
    /// stepping across the row.
    public enum Direction: String, Codable {
        case down, up, left, right, both

        /// Up or down, for a `:paste` in a note's text: left counts as up, right as down.
        public var vertical: Direction {
            switch self {
            case .down, .right, .both: return .down
            case .up, .left: return .up
            }
        }

        public var flipped: Direction { vertical == .down ? .up : .down }

        /// The next direction clockwise: down, left, up, right, and round again.
        public var clockwise: Direction {
            switch self {
            case .down: return .left
            case .left: return .up
            case .up: return .right
            case .right, .both: return .down
            }
        }

        /// As written after a widget's name for other apps (nothing for its kind's default), and as an arrow.
        public var arrow: String {
            switch self {
            case .down: return "↓"
            case .up: return "↑"
            case .left: return "←"
            case .right: return "→"
            case .both: return "↕"
            }
        }

        public var title: String {
            switch self {
            case .down: return "Down"
            case .up: return "Up"
            case .left: return "Left"
            case .right: return "Right"
            case .both: return "Up & Down"
            }
        }
    }

    /// What a `:count` counts, and what it leaves out. Each mode uses some of the options; the
    /// `ignore…` ones apply to all of them. Widgets, images and links never count.
    public struct CountOptions: Codable, Equatable {
        public enum Mode: String, Codable, CaseIterable {
            case words, characters, lines, sentences, regex
            public var title: String { rawValue.capitalized }
        }

        public var mode: Mode
        /// Counting characters, whether spaces and tabs count. (Line breaks never do.)
        public var whitespace: Bool
        /// Counting characters, whether punctuation and symbols count.
        public var punctuation: Bool
        /// Counting lines, whether empty ones count.
        public var blankLines: Bool
        /// Counting regex matches, the regular expression.
        public var pattern: String
        /// Counting regex matches, whether case is ignored.
        public var ignoreCase: Bool
        /// Headings are left out.
        public var ignoreHeadings: Bool
        /// Text in backticks and code blocks is left out.
        public var ignoreCode: Bool
        /// Text hidden in collapsed sections is left out.
        public var ignoreCollapsed: Bool
        /// Text in tables' cells is left out.
        public var ignoreTables: Bool

        public init(mode: Mode = .words, whitespace: Bool = true, punctuation: Bool = true,
                    blankLines: Bool = false, pattern: String = "", ignoreCase: Bool = false,
                    ignoreHeadings: Bool = false, ignoreCode: Bool = false, ignoreCollapsed: Bool = false,
                    ignoreTables: Bool = false) {
            self.mode = mode
            self.whitespace = whitespace
            self.punctuation = punctuation
            self.blankLines = blankLines
            self.pattern = pattern
            self.ignoreCase = ignoreCase
            self.ignoreHeadings = ignoreHeadings
            self.ignoreCode = ignoreCode
            self.ignoreCollapsed = ignoreCollapsed
            self.ignoreTables = ignoreTables
        }

        public static let words = CountOptions()

        /// What the chip says it counts: the mode, or for a regex, the regex itself.
        public var unit: String { mode == .regex ? (pattern.isEmpty ? "regex" : pattern) : mode.rawValue }

        private enum CodingKeys: String, CodingKey {
            case mode, whitespace, punctuation, blankLines, pattern, ignoreCase, ignoreHeadings, ignoreCode, ignoreCollapsed, ignoreTables
            /// Before modes, counting characters rather than words.
            case characters
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = CountOptions()
            let old: Mode = try c.decodeIfPresent(Bool.self, forKey: .characters) == true ? .characters : .words
            self.init(mode: try c.decodeIfPresent(Mode.self, forKey: .mode) ?? old,
                      whitespace: try c.decodeIfPresent(Bool.self, forKey: .whitespace) ?? d.whitespace,
                      punctuation: try c.decodeIfPresent(Bool.self, forKey: .punctuation) ?? d.punctuation,
                      blankLines: try c.decodeIfPresent(Bool.self, forKey: .blankLines) ?? d.blankLines,
                      pattern: try c.decodeIfPresent(String.self, forKey: .pattern) ?? d.pattern,
                      ignoreCase: try c.decodeIfPresent(Bool.self, forKey: .ignoreCase) ?? d.ignoreCase,
                      ignoreHeadings: try c.decodeIfPresent(Bool.self, forKey: .ignoreHeadings) ?? d.ignoreHeadings,
                      ignoreCode: try c.decodeIfPresent(Bool.self, forKey: .ignoreCode) ?? d.ignoreCode,
                      ignoreCollapsed: try c.decodeIfPresent(Bool.self, forKey: .ignoreCollapsed) ?? d.ignoreCollapsed,
                      ignoreTables: try c.decodeIfPresent(Bool.self, forKey: .ignoreTables) ?? d.ignoreTables)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(mode, forKey: .mode)
            try c.encode(whitespace, forKey: .whitespace)
            try c.encode(punctuation, forKey: .punctuation)
            try c.encode(blankLines, forKey: .blankLines)
            try c.encode(pattern, forKey: .pattern)
            try c.encode(ignoreCase, forKey: .ignoreCase)
            try c.encode(ignoreHeadings, forKey: .ignoreHeadings)
            try c.encode(ignoreCode, forKey: .ignoreCode)
            try c.encode(ignoreCollapsed, forKey: .ignoreCollapsed)
            try c.encode(ignoreTables, forKey: .ignoreTables)
        }
    }

    /// How a `:math` shows its answers, and what it leaves out.
    public struct MathOptions: Codable, Equatable {
        /// Answers that are fractions show as one too, after the decimal: `3.25 (3 + 1/4)`.
        public var fractions: Bool
        /// Fractions show as `13/4` rather than as a mixed number, `3 + 1/4`.
        public var improper: Bool
        /// Lines that are headings aren't worked out.
        public var ignoreHeadings: Bool

        public init(fractions: Bool = false, improper: Bool = false, ignoreHeadings: Bool = true) {
            self.fractions = fractions
            self.improper = improper
            self.ignoreHeadings = ignoreHeadings
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = MathOptions()
            self.init(fractions: try c.decodeIfPresent(Bool.self, forKey: .fractions) ?? d.fractions,
                      improper: try c.decodeIfPresent(Bool.self, forKey: .improper) ?? d.improper,
                      ignoreHeadings: try c.decodeIfPresent(Bool.self, forKey: .ignoreHeadings) ?? d.ignoreHeadings)
        }
    }

    /// What a `:sum` adds up.
    public struct SumOptions: Codable, Equatable {
        /// Only the number that ends each line, rather than every number in it.
        public var endOfLine: Bool
        /// Numbers in tables are left out.
        public var ignoreTables: Bool
        /// Numbers in backticks, inline code or code blocks, are left out.
        public var ignoreCode: Bool
        /// Numbers in double quotation marks are left out.
        public var ignoreQuotes: Bool
        /// Numbers in headings are left out.
        public var ignoreHeadings: Bool
        /// Numbers hidden in collapsed sections are left out.
        public var ignoreCollapsed: Bool

        public init(endOfLine: Bool = false, ignoreTables: Bool = true, ignoreCode: Bool = true, ignoreQuotes: Bool = true,
                    ignoreHeadings: Bool = false, ignoreCollapsed: Bool = false) {
            self.endOfLine = endOfLine
            self.ignoreTables = ignoreTables
            self.ignoreCode = ignoreCode
            self.ignoreQuotes = ignoreQuotes
            self.ignoreHeadings = ignoreHeadings
            self.ignoreCollapsed = ignoreCollapsed
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = SumOptions()
            self.init(endOfLine: try c.decodeIfPresent(Bool.self, forKey: .endOfLine) ?? d.endOfLine,
                      ignoreTables: try c.decodeIfPresent(Bool.self, forKey: .ignoreTables) ?? d.ignoreTables,
                      ignoreCode: try c.decodeIfPresent(Bool.self, forKey: .ignoreCode) ?? d.ignoreCode,
                      ignoreQuotes: try c.decodeIfPresent(Bool.self, forKey: .ignoreQuotes) ?? d.ignoreQuotes,
                      ignoreHeadings: try c.decodeIfPresent(Bool.self, forKey: .ignoreHeadings) ?? d.ignoreHeadings,
                      ignoreCollapsed: try c.decodeIfPresent(Bool.self, forKey: .ignoreCollapsed) ?? d.ignoreCollapsed)
        }
    }

    /// How a `:paste` writes what's copied.
    public struct PasteOptions: Codable, Equatable {
        /// Each copy replaces the next line, rather than going on a new line of its own.
        public var overwrite: Bool
        /// In a table cell, back and forth: overwriting across the row this many cells, then
        /// back to the column it started in, a row down. (Overwriting is on too.) Nil when not.
        public var backAndForth: Int?
        /// Going back and forth, how many cells it has written in this row so far; nil for none.
        public var crossed: Int?

        public init(overwrite: Bool = false, backAndForth: Int? = nil, crossed: Int? = nil) {
            self.overwrite = overwrite || backAndForth != nil
            self.backAndForth = backAndForth.map { max(1, $0) }
            self.crossed = backAndForth == nil || crossed == 0 ? nil : crossed
        }

        /// The cells a back-and-forth widget writes in a row, when the mode is first picked.
        public static let defaultBackAndForth = 3
        /// The most a back-and-forth widget can be set to write in a row.
        public static let maxBackAndForth = 99

        /// Going back and forth, how many cells it has written in this row so far.
        public var crossedCount: Int { crossed ?? 0 }
    }

    public var location: Int
    public var kind: Kind
    public var direction: Direction
    /// What a `:count` counts; nil for words.
    public var count: CountOptions?
    /// How a `:math` shows answers; nil for the defaults.
    public var math: MathOptions?
    /// What a `:sum` adds up; nil for the defaults.
    public var sum: SumOptions?
    /// How a `:paste` writes; nil for the defaults.
    public var paste: PasteOptions?
    /// Where a `:numlist` item's count comes from and how it looks; nil for the defaults.
    public var numlist: NumlistOptions?

    public init(location: Int, kind: Kind, direction: Direction? = nil, count: CountOptions? = nil,
                math: MathOptions? = nil, paste: PasteOptions? = nil, numlist: NumlistOptions? = nil, sum: SumOptions? = nil) {
        self.sum = sum
        self.location = location
        self.kind = kind
        self.direction = direction ?? kind.defaultDirection
        self.count = count
        self.math = math
        self.paste = paste
        self.numlist = numlist
    }

    /// The widget as text, for other apps: `:sum`, or `:sum ↑` when it looks only up. A rule is
    /// Markdown's `---`.
    public var text: String {
        if kind == .hr { return "---" }
        return ":" + kind.name + (kind.hasDirection && direction != kind.defaultDirection ? " " + direction.arrow : "")
    }

    /// Whether `line` is a Markdown horizontal rule: three or more `-`, `*` or `_` and nothing else.
    public static func isMarkdownRule(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 3, let first = trimmed.first, "-*_".contains(first) else { return false }
        return trimmed.allSatisfy { $0 == first }
    }

    /// Reads a line like `:sum`, `:sum ↑` or `:count up` back into a widget, and `---` into a rule.
    public static func parse(_ line: String) -> (Kind, Direction)? {
        if isMarkdownRule(line) { return (.hr, .down) }
        let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", omittingEmptySubsequences: true)
        guard (1...2).contains(parts.count), parts[0].hasPrefix(":"),
              case let typed = String(parts[0].dropFirst()).lowercased(),
              let kind = Kind(rawValue: typed == "wc" ? "count" : typed) ?? Settings.shared.widgetName(forAlias: typed).flatMap(Kind.init(rawValue:))
        else { return nil }
        guard parts.count == 2 else { return (kind, kind.defaultDirection) }
        switch parts[1].lowercased() {
        case "↕", "both": return kind.defaultDirection == .both ? (kind, .both) : nil
        case "↑", "up": return kind.hasDirection ? (kind, .up) : nil
        case "↓", "down": return (kind, .down)
        // Only a `:paste` (in a table cell) looks sideways.
        case "←", "left": return kind == .paste ? (kind, .left) : nil
        case "→", "right": return kind == .paste ? (kind, .right) : nil
        default: return nil
        }
    }
}

/// The colors a numbered list's background can be.
enum WidgetColors {
    static let hues: [(CGFloat, CGFloat, CGFloat)] = [
        (1.00, 0.58, 0.00),  // orange
        (0.10, 0.52, 1.00),  // blue
        (0.20, 0.74, 0.32),  // green
        (0.72, 0.36, 0.92),  // purple
        (1.00, 0.26, 0.42),  // pink
        (0.12, 0.70, 0.76),  // teal
    ]

    static var count: Int { hues.count }

    static func base(_ index: Int) -> NSColor {
        let (r, g, b) = hues[((index % count) + count) % count]
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// Behind the numbers a sum adds up, while the pointer is on the sum: the system's accent color.
    static let sumHighlight = NSColor(name: nil) {
        NSColor.controlAccentColor.withAlphaComponent(Theme.isDark($0) ? 0.42 : 0.30)
    }
}

/// The live state of one widget in the editor. What it shows is worked out after every edit.
final class WidgetBlock: NSObject {
    let kind: NoteWidget.Kind
    var direction: NoteWidget.Direction
    /// What a `:count` counts.
    var count: NoteWidget.CountOptions
    /// How a `:math` shows answers.
    var math: NoteWidget.MathOptions
    /// How a `:paste` writes.
    var paste: NoteWidget.PasteOptions
    /// What a `:sum` adds up.
    var sum: NoteWidget.SumOptions = .init()
    /// What the chip shows: a sum or a word count.
    var value: String = ""
    /// What a `:toc` lists: the note's headings, worked out after every edit.
    var toc: [TOCEntry] = []
    /// Which of `toc` the `:toc` itself is under (the nearest heading above it), if any.
    var tocCurrent: Int?

    /// One line of a `:toc`.
    struct TOCEntry: Equatable {
        var level: Int
        var text: String
        /// Where the heading's paragraph starts.
        var location: Int
    }

    init(kind: NoteWidget.Kind, direction: NoteWidget.Direction? = nil,
         count: NoteWidget.CountOptions = .words, math: NoteWidget.MathOptions = .init(),
         paste: NoteWidget.PasteOptions = .init()) {
        self.kind = kind
        self.direction = direction ?? kind.defaultDirection
        self.count = count
        self.math = math
        self.paste = paste
    }

    convenience init(_ widget: NoteWidget) {
        self.init(kind: widget.kind, direction: widget.direction, count: widget.count ?? .words,
                  math: widget.math ?? .init(), paste: widget.paste ?? .init())
        sum = widget.sum ?? .init()
    }

    func noteWidget(at location: Int) -> NoteWidget {
        NoteWidget(location: location, kind: kind, direction: direction,
                   count: kind == .count && count != .words ? count : nil,
                   math: kind == .math && math != .init() ? math : nil,
                   paste: kind == .paste && paste != .init() ? paste : nil,
                   sum: kind == .sum && sum != .init() ? sum : nil)
    }

    func duplicate() -> WidgetBlock {
        let copy = WidgetBlock(kind: kind, direction: direction, count: count, math: math, paste: paste)
        copy.sum = sum
        copy.value = value
        copy.toc = toc
        copy.tocCurrent = tocCurrent
        return copy
    }
}

// MARK: - Attachment and drawing

/// The attachment behind each widget character. Its cell draws the widget.
final class WidgetAttachment: NSTextAttachment, BlockAttachment {
    let block: WidgetBlock

    init(_ block: WidgetBlock) {
        self.block = block
        super.init(data: nil, ofType: nil)
        attachmentCell = WidgetCell(block: block)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Draws a widget: a chip holding its label, what it has worked out, and an arrow showing
/// which way it looks. An `:end` is a dashed rule across the line instead, and an `:hr` a
/// plain one with room above and below.
final class WidgetCell: NSTextAttachmentCell {
    let block: WidgetBlock

    init(block: WidgetBlock) {
        self.block = block
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    struct Metrics {
        var font: NSFont
        var padX: CGFloat
        var padY: CGFloat
        var gap: CGFloat
        var arrowSide: CGFloat
    }

    static func metrics(for font: NSFont) -> Metrics {
        let size = font.pointSize
        return Metrics(font: font, padX: (size * 0.5).rounded(), padY: max(1, (size * 0.12).rounded()),
                       gap: (size * 0.35).rounded(), arrowSide: (size * 0.85).rounded())
    }

    static func font(at index: Int, in layoutManager: NSLayoutManager?) -> NSFont {
        guard let storage = layoutManager?.textStorage, index < storage.length,
              let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont else {
            return .systemFont(ofSize: NSFont.systemFontSize)
        }
        return font
    }

    /// The chip's label and value, as drawn.
    func label(_ font: NSFont) -> NSAttributedString {
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let strong: [NSAttributedString.Key: Any] = [
            .font: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), .foregroundColor: NSColor.labelColor,
        ]
        let s = NSMutableAttributedString()
        switch block.kind {
        case .sum:
            s.append(NSAttributedString(string: "Σ  ", attributes: dim))
            s.append(NSAttributedString(string: block.value.isEmpty ? "0" : block.value, attributes: strong))
        case .count:
            s.append(NSAttributedString(string: "Count  ", attributes: dim))
            s.append(NSAttributedString(string: block.count.unit + "  ", attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
            s.append(NSAttributedString(string: block.value.isEmpty ? "0" : block.value, attributes: strong))
        case .math:
            s.append(NSAttributedString(string: "Math", attributes: dim))
        case .hr:
            break
        case .paste:
            s.append(NSAttributedString(string: "Paste  ", attributes: dim))
            let mode = block.paste.backAndForth != nil ? "back and forth" : block.paste.overwrite ? "overwrite" : "insert"
            s.append(NSAttributedString(string: block.value.isEmpty ? mode : block.value,
                                        attributes: strong))
        case .numlist, .toc:
            break
        case .end:
            s.append(NSAttributedString(string: "end", attributes: [
                .font: NSFont.systemFont(ofSize: (font.pointSize * 0.75).rounded()), .foregroundColor: NSColor.tertiaryLabelColor,
            ]))
        }
        return s
    }

    /// The width of what's drawn before the label: a `:paste`'s dot and the space after it.
    func leading(_ font: NSFont) -> CGFloat {
        guard block.kind == .paste else { return 0 }
        let m = Self.metrics(for: font)
        return Self.dotSide(for: font) + m.gap * 0.8
    }

    static func dotSide(for font: NSFont) -> CGFloat { (font.pointSize * 0.42).rounded() }

    /// How long one pulse of a `:paste`'s dot takes.
    static let pulsePeriod: TimeInterval = 1.6

    /// The dot's opacity right now, while its note is watching the clipboard. Every dot
    /// pulses together.
    static func pulseAlpha(at time: TimeInterval = CACurrentMediaTime()) -> CGFloat {
        let phase = (time.truncatingRemainder(dividingBy: pulsePeriod)) / pulsePeriod
        return 0.3 + 0.7 * CGFloat(0.5 + 0.5 * cos(phase * 2 * .pi))
    }

    func frame(for font: NSFont, lineWidth: CGFloat) -> NSRect {
        let m = Self.metrics(for: font)
        let height = ceil(font.ascender - font.descender) + m.padY * 2
        let y = (font.descender - m.padY).rounded()
        if block.kind == .end { return NSRect(x: 0, y: y, width: max(40, lineWidth - 1), height: height) }
        if block.kind == .hr {
            // As tall as two lines of text, with the rule through the middle of the text line.
            let lineHeight = ceil(font.ascender - font.descender)
            let ruleHeight = (lineHeight * 2).rounded()
            return NSRect(x: 0, y: (font.descender - (ruleHeight - lineHeight) / 2).rounded(),
                          width: max(40, lineWidth - 1), height: ruleHeight)
        }
        if block.kind == .toc {
            let size = tocSize(font)
            let width = min(size.width, max(40, lineWidth - 1))
            // The bottom row sits on the line's baseline, like a one-line chip; the rest rise above it.
            return NSRect(x: 0, y: y, width: width, height: size.height)
        }
        let labelWidth = ceil(label(font).size().width)
        let width = m.padX + leading(font) + labelWidth + m.gap + m.arrowSide + m.padX
        return NSRect(x: 0, y: y, width: min(width, max(40, lineWidth - 1)), height: height)
    }

    /// Where the direction arrow is, in a cell drawn at `cellFrame`.
    func arrowRect(inCell cellFrame: NSRect, font: NSFont) -> NSRect? {
        guard block.kind.hasDirection else { return nil }
        let m = Self.metrics(for: font)
        return NSRect(x: cellFrame.maxX - m.padX - m.arrowSide, y: cellFrame.midY - m.arrowSide / 2,
                      width: m.arrowSide, height: m.arrowSide)
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let font = Self.font(at: charIndex, in: textContainer.layoutManager)
        var available = lineFrag.width
        if let storage = textContainer.layoutManager?.textStorage, charIndex < storage.length,
           let paragraph = storage.attribute(.paragraphStyle, at: charIndex, effectiveRange: nil) as? NSParagraphStyle {
            available -= max(paragraph.headIndent, paragraph.firstLineHeadIndent)
            if paragraph.tailIndent < 0 { available += paragraph.tailIndent }
        }
        return frame(for: font, lineWidth: available)
    }

    override func cellSize() -> NSSize { frame(for: .systemFont(ofSize: NSFont.systemFontSize), lineWidth: 300).size }

    override func cellBaselineOffset() -> NSPoint {
        NSPoint(x: 0, y: frame(for: .systemFont(ofSize: NSFont.systemFontSize), lineWidth: 300).minY)
    }

    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        draw(cellFrame, font: .systemFont(ofSize: NSFont.systemFontSize), in: controlView)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {
        draw(cellFrame, font: Self.font(at: charIndex, in: layoutManager), in: controlView)
    }

    private func draw(_ rect: NSRect, font: NSFont, in controlView: NSView?) {
        let m = Self.metrics(for: font)
        let text = label(font)
        let textSize = text.size()

        if block.kind == .hr {
            let y = rect.midY.rounded() + 0.5
            let line = NSBezierPath()
            line.move(to: NSPoint(x: rect.minX, y: y))
            line.line(to: NSPoint(x: rect.maxX, y: y))
            line.lineWidth = 1
            NSColor.labelColor.withAlphaComponent(0.25).setStroke()
            line.stroke()
            return
        }

        if block.kind == .end {
            let y = rect.midY.rounded() + 0.5
            let gapHalf = textSize.width / 2 + m.gap
            NSColor.tertiaryLabelColor.setStroke()
            for (from, to) in [(rect.minX, rect.midX - gapHalf), (rect.midX + gapHalf, rect.maxX)] where to > from {
                let line = NSBezierPath()
                line.move(to: NSPoint(x: from, y: y))
                line.line(to: NSPoint(x: to, y: y))
                line.lineWidth = 1
                line.setLineDash([3, 3], count: 2, phase: 0)
                line.stroke()
            }
            text.draw(at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
            return
        }

        let box = rect.insetBy(dx: 0.5, dy: 0.5)
        // As round as a one-line chip, whatever its height.
        let oneLine = ceil(font.ascender - font.descender) + m.padY * 2 - 1
        let radius = min(box.height / 2, oneLine / 2, font.pointSize * 0.45)
        let shape = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        shape.fill()
        NSColor.labelColor.withAlphaComponent(0.16).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        if block.kind == .toc {
            if let controlView { drawnFrame = (rect, ObjectIdentifier(controlView)) }
            drawTOC(in: rect, font: font, flipped: controlView?.isFlipped ?? true)
            return
        }

        if block.kind == .paste {
            // The dot pulses while the note is watching the clipboard, and is still otherwise.
            let side = Self.dotSide(for: font)
            let watching = Self.isWatching(in: controlView)
            let dot = NSRect(x: rect.minX + m.padX, y: rect.midY - side / 2, width: side, height: side)
            NSColor.controlAccentColor.withAlphaComponent(watching ? Self.pulseAlpha() : 1).setFill()
            NSBezierPath(ovalIn: dot).fill()
        }

        let lineHeight = ceil(font.ascender - font.descender)
        let lead = leading(font)
        let textRect = NSRect(x: rect.minX + m.padX + lead, y: rect.minY + (rect.height - lineHeight) / 2,
                              width: max(0, rect.width - m.padX * 2 - lead - m.gap - m.arrowSide), height: lineHeight)
        text.draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])

        if let arrowRect = arrowRect(inCell: rect, font: font) {
            Self.drawArrow(block.direction, in: arrowRect)
        }
    }

    // MARK: Table of contents

    /// Where the cell was last drawn, and in which view: what clicks on its rows go by.
    var drawnFrame: (rect: NSRect, view: ObjectIdentifier)?

    /// How far each heading level is indented past the one above it.
    static func tocIndent(for font: NSFont) -> CGFloat { (font.pointSize * 1.1).rounded() }

    /// The height of one row of a `:toc`.
    static func tocRowHeight(for font: NSFont) -> CGFloat { ceil((font.ascender - font.descender) * 1.25) }

    /// A `:toc` row's text, as drawn: in the note's font, top-level headings bold.
    func tocText(_ entry: WidgetBlock.TOCEntry, font: NSFont) -> NSAttributedString {
        let top = entry.level == tocBaseLevel
        let face = top ? NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) : font
        return NSAttributedString(string: entry.text, attributes: [
            .font: face, .foregroundColor: top ? NSColor.labelColor : NSColor.labelColor.withAlphaComponent(0.8),
        ])
    }

    /// What an empty `:toc` says.
    func tocPlaceholder(_ font: NSFont) -> NSAttributedString {
        NSAttributedString(string: "No headings", attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor])
    }

    /// The shallowest heading level listed, which sits at the left edge.
    private var tocBaseLevel: Int { block.toc.map(\.level).min() ?? 1 }

    private func tocLeading(_ entry: WidgetBlock.TOCEntry, font: NSFont) -> CGFloat {
        CGFloat(entry.level - tocBaseLevel) * Self.tocIndent(for: font)
    }

    /// The whole chip's size, fitting its longest row.
    func tocSize(_ font: NSFont) -> NSSize {
        let m = Self.metrics(for: font)
        let rows = max(1, block.toc.count)
        let widest = block.toc.isEmpty ? ceil(tocPlaceholder(font).size().width)
            : block.toc.map { tocLeading($0, font: font) + ceil(tocText($0, font: font).size().width) }.max() ?? 0
        let height = CGFloat(rows) * Self.tocRowHeight(for: font) + m.padY * 2 + Self.tocRowInset(for: font) * 2
        return NSSize(width: ceil(widest + m.padX * 2), height: ceil(height))
    }

    /// Room above the first row and below the last, besides the chip's own padding.
    static func tocRowInset(for font: NSFont) -> CGFloat { (font.pointSize * 0.25).rounded() }
    /// Room either side of a row's text inside its highlight.
    static func tocRowPad(for font: NSFont) -> CGFloat { (font.pointSize * 0.3).rounded() }

    /// Where row `index` is in a chip drawn at `cellFrame`.
    func tocRowRect(_ index: Int, inCell cellFrame: NSRect, font: NSFont, flipped: Bool) -> NSRect {
        let m = Self.metrics(for: font)
        let height = Self.tocRowHeight(for: font)
        let top = m.padY + Self.tocRowInset(for: font) + CGFloat(index) * height
        let x = cellFrame.minX + m.padX - Self.tocRowPad(for: font)
        let width = cellFrame.width - (m.padX - Self.tocRowPad(for: font)) * 2
        let y = flipped ? cellFrame.minY + top : cellFrame.maxY - top - height
        return NSRect(x: x, y: y, width: width, height: height)
    }

    /// The row of a chip drawn at `cellFrame` that `point` is on.
    func tocRow(at point: NSPoint, inCell cellFrame: NSRect, font: NSFont, flipped: Bool = true) -> Int? {
        block.toc.indices.first { tocRowRect($0, inCell: cellFrame, font: font, flipped: flipped).contains(point) }
    }

    private func drawTOC(in rect: NSRect, font: NSFont, flipped: Bool) {
        let pad = Self.tocRowPad(for: font)
        let lineHeight = ceil(font.ascender - font.descender)
        guard !block.toc.isEmpty else {
            let row = tocRowRect(0, inCell: rect, font: font, flipped: flipped)
            tocPlaceholder(font).draw(at: NSPoint(x: row.minX + pad, y: row.minY + (row.height - lineHeight) / 2))
            return
        }
        for (i, entry) in block.toc.enumerated() {
            let row = tocRowRect(i, inCell: rect, font: font, flipped: flipped)
            if i == block.tocCurrent {
                // The heading this table of contents is under.
                let radius = min(row.height / 2, font.pointSize * 0.35)
                NSColor.labelColor.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: row.insetBy(dx: 0, dy: 0.5), xRadius: radius, yRadius: radius).fill()
            }
            let lead = tocLeading(entry, font: font)
            let textRect = NSRect(x: row.minX + pad + lead, y: row.minY + (row.height - lineHeight) / 2,
                                  width: max(0, row.width - pad * 2 - lead), height: lineHeight)
            tocText(entry, font: font).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    static func drawArrow(_ direction: NoteWidget.Direction, in rect: NSRect) {
        let name = direction == .both ? "arrow.up.and.down" : "arrow." + direction.rawValue
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: direction.title)?
            .withSymbolConfiguration(.init(pointSize: rect.height * 0.8, weight: .semibold)) else { return }
        let tinted = NSImage(size: rect.size, flipped: false) { r in
            let s = symbol.size
            let fit = min(r.width / max(s.width, 1), r.height / max(s.height, 1), 1)
            symbol.draw(in: NSRect(x: (r.width - s.width * fit) / 2, y: (r.height - s.height * fit) / 2,
                                   width: s.width * fit, height: s.height * fit))
            NSColor.secondaryLabelColor.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
