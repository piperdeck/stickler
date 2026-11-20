import AppKit

/// How a numbered list's items are labelled: the kind of numbering, what goes around it, and
/// whether it sits on a faint rounded background.
public struct NumlistFormat: Codable, Equatable {
    public enum Style: String, Codable, CaseIterable {
        case numbers, upperRoman, lowerRoman, upperLetters, lowerLetters

        /// The first three, as shown in menus.
        public var example: String {
            (1...3).map { NumlistFormat.counter($0, self) }.joined(separator: ", ")
        }
    }

    public enum Punctuation: String, Codable, CaseIterable {
        case period, parenthesis, parentheses, dash, none, circle

        /// How `1` (or `a`, `i`…) looks with it, as shown in menus.
        public func example(_ counter: String) -> String {
            switch self {
            case .circle: return "Circled"
            default: return NumlistFormat.punctuate(counter, self)
            }
        }
    }

    public var style: Style
    public var punctuation: Punctuation
    /// A faint rounded background behind the label.
    public var background: Bool

    public init(style: Style = .numbers, punctuation: Punctuation = .period, background: Bool = true) {
        self.style = style
        self.punctuation = punctuation
        self.background = background
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? c.decodeIfPresent(Style.self, forKey: .style)) ?? .numbers
        punctuation = (try? c.decodeIfPresent(Punctuation.self, forKey: .punctuation)) ?? .period
        background = (try? c.decodeIfPresent(Bool.self, forKey: .background)) ?? true
    }

    /// The default for each of the first three levels of indentation. Deeper levels take
    /// turns with these.
    public static let levelDefaults: [NumlistFormat] = [
        NumlistFormat(style: .numbers), NumlistFormat(style: .lowerLetters), NumlistFormat(style: .lowerRoman),
    ]

    /// The whole label for item `n`: `3.`, `c)`, `(iii)`…
    public func label(_ n: Int) -> String {
        Self.punctuate(Self.counter(n, style), punctuation)
    }

    static func punctuate(_ counter: String, _ punctuation: Punctuation) -> String {
        switch punctuation {
        case .period: return counter + "."
        case .parenthesis: return counter + ")"
        case .parentheses: return "(" + counter + ")"
        case .dash: return counter + "–"
        case .none, .circle: return counter
        }
    }

    /// `n` counted in `style`: 3, iii, C…
    public static func counter(_ n: Int, _ style: Style) -> String {
        switch style {
        case .numbers: return String(n)
        case .upperRoman: return roman(n) ?? String(n)
        case .lowerRoman: return roman(n)?.lowercased() ?? String(n)
        case .upperLetters: return letters(n).uppercased()
        case .lowerLetters: return letters(n)
        }
    }

    /// 1 → a, 26 → z, 27 → aa, 28 → ab… 702 → zz, 703 → aaa.
    static func letters(_ n: Int) -> String {
        guard n > 0 else { return String(n) }
        var n = n
        var out: [Character] = []
        while n > 0 {
            n -= 1
            out.append(Character(Unicode.Scalar(UInt8(97 + n % 26))))
            n /= 26
        }
        return String(out.reversed())
    }

    /// Roman numerals up to 3999; nil beyond.
    static func roman(_ n: Int) -> String? {
        guard (1...3999).contains(n) else { return nil }
        let table: [(Int, String)] = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"),
                                      (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var n = n
        var out = ""
        for (value, numeral) in table {
            while n >= value {
                out += numeral
                n -= value
            }
        }
        return out
    }
}

/// What a numbered item keeps for itself: where its count comes from, and how it looks.
public struct NumlistOptions: Codable, Equatable {
    public enum Start: String, Codable {
        /// Carries on from the item directly above it (at the same indentation, past anything
        /// nested deeper), or starts at 1 when there isn't one.
        case auto
        /// Carries on from the last numbered item above it at the same indentation, wherever it is.
        case resume
        /// Always starts at 1.
        case restart
    }

    public var start: Start
    /// Nil for the default in Settings for the item's indentation.
    public var format: NumlistFormat?

    public init(start: Start = .auto, format: NumlistFormat? = nil) {
        self.start = start
        self.format = format
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = (try? c.decodeIfPresent(Start.self, forKey: .start)) ?? .auto
        format = try? c.decodeIfPresent(NumlistFormat.self, forKey: .format)
    }
}

/// Works out every numbered item's number. Items count on from the item above them at the same
/// indentation; the items counting on from one another form a succession, which shares the
/// look of its first item. Nothing is seen past an `:end`.
enum NumberedLists {
    struct Item: Equatable {
        var location: Int
        var indent: Int
        var number: Int
        /// The location of the first item of its succession.
        var head: Int
        var format: NumlistFormat
        var label: String
        /// Whether there's a numbered item above it at the same indentation (short of an
        /// `:end`) that it could carry on from.
        var canResume: Bool
        /// Whether it carries on from an item above.
        var continues: Bool
    }

    /// `items` are the numbered items' options by the location of their marker; `ends` the
    /// locations of `:end` widgets.
    static func evaluate(_ s: NSString, items: [Int: NumlistOptions], ends: [Int],
                         defaultFormat: (Int) -> NumlistFormat = { Settings.shared.numlistFormat(forIndent: $0) }) -> [Int: Item] {
        guard !items.isEmpty else { return [:] }
        let endLines = Set(ends.filter { $0 >= 0 && $0 < s.length }
            .map { s.paragraphRange(for: NSRange(location: $0, length: 0)).location })
        var results: [Int: Item] = [:]
        // The item each indentation could carry on from directly, with nothing but deeper
        // lines since; and the last item seen at each indentation, for resuming.
        var open: [Int: Item] = [:]
        var last: [Int: Item] = [:]
        var loc = 0
        while loc < s.length {
            let para = s.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(para)
            if endLines.contains(para.location) {
                open.removeAll()
                last.removeAll()
                continue
            }
            let prefix = LineParser.parse(s, paragraphRange: para)
            let indent = prefix.indent
            guard prefix.marker == .numbered, let options = items[prefix.markerLocation] else {
                open = open.filter { $0.key < indent }
                continue
            }
            let previous: Item?
            switch options.start {
            case .auto: previous = open[indent]
            case .resume: previous = last[indent]
            case .restart: previous = nil
            }
            let number = (previous?.number ?? 0) + 1
            let head = previous?.head ?? prefix.markerLocation
            let format = previous?.format ?? options.format ?? defaultFormat(indent)
            let item = Item(location: prefix.markerLocation, indent: indent, number: number, head: head, format: format,
                            label: format.label(number), canResume: last[indent] != nil, continues: previous != nil)
            results[item.location] = item
            open = open.filter { $0.key < indent }
            open[indent] = item
            last[indent] = item
        }
        return results
    }

    /// The members of each succession, by its head, in order.
    static func successions(_ items: [Int: Item]) -> [Int: [Item]] {
        Dictionary(grouping: items.values.sorted { $0.location < $1.location }, by: \.head)
    }

    /// The numbered items in `s` with their options, and the `:end` widgets.
    static func scan(_ s: NSAttributedString) -> (items: [Int: NumlistOptions], blocks: [Int: NumlistBlock], ends: [Int]) {
        var items: [Int: NumlistOptions] = [:]
        var blocks: [Int: NumlistBlock] = [:]
        var ends: [Int] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            if let block = (value as? NumlistAttachment)?.block {
                for i in 0..<range.length {
                    items[range.location + i] = block.options
                    blocks[range.location + i] = block
                }
            } else if let widget = value as? WidgetAttachment, widget.block.kind == .end {
                for i in 0..<range.length { ends.append(range.location + i) }
            }
        }
        return (items, blocks, ends)
    }

    /// Works out the numbers in `s` and keeps them in its items, for writing them out.
    static func stampNumbers(in s: NSAttributedString) {
        let (items, blocks, ends) = scan(s)
        guard !items.isEmpty else { return }
        let results = evaluate(s.string as NSString, items: items, ends: ends)
        for (location, block) in blocks {
            guard let item = results[location] else { continue }
            block.number = item.number
            block.label = item.label
            block.format = item.format
        }
    }

    /// Gives every numbered marker in `s` that lacks one (typed as text, or pasted) an item of
    /// its own, looking like the item directly above it at the same indentation.
    /// Returns whether any were made.
    @discardableResult
    static func attachMissing(in s: NSMutableAttributedString) -> Bool {
        let ns = s.string as NSString
        var made = false
        var open: [Int: NumlistBlock] = [:]
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(para)
            let prefix = LineParser.parse(ns, paragraphRange: para)
            guard prefix.marker == .numbered else {
                open = open.filter { $0.key < prefix.indent }
                continue
            }
            let attachment = s.attribute(.attachment, at: prefix.markerLocation, effectiveRange: nil)
            var block = (attachment as? NumlistAttachment)?.block
            if attachment == nil {
                let fresh = NumlistBlock(options: NumlistOptions(format: open[prefix.indent]?.options.format))
                s.addAttribute(.attachment, value: NumlistAttachment(fresh), range: NSRange(location: prefix.markerLocation, length: 1))
                block = fresh
                made = true
            }
            open = open.filter { $0.key < prefix.indent }
            if let block { open[prefix.indent] = block }
        }
        return made
    }
}

// MARK: - The item in the editor

/// The live state of one numbered item. Its number and look are worked out after every edit.
final class NumlistBlock: NSObject {
    var options: NumlistOptions
    /// Worked out: its number, its label and its succession's look.
    var number = 0
    var label = ""
    var format = NumlistFormat()
    /// How far its item's text starts from the marker: the same for a whole succession, so
    /// its text lines up even when some labels are wider than others.
    var slotWidth: CGFloat = 0

    init(options: NumlistOptions = NumlistOptions()) {
        self.options = options
        self.format = options.format ?? NumlistFormat()
    }

    func duplicate() -> NumlistBlock {
        let copy = NumlistBlock(options: options)
        copy.number = number
        copy.label = label
        copy.format = format
        copy.slotWidth = slotWidth
        return copy
    }

    func noteWidget(at location: Int) -> NoteWidget {
        NoteWidget(location: location, kind: .numlist, numlist: options == NumlistOptions() ? nil : options)
    }
}

/// The attachment behind a numbered item's marker. Its cell draws the label.
final class NumlistAttachment: NSTextAttachment {
    let block: NumlistBlock

    init(_ block: NumlistBlock) {
        self.block = block
        super.init(data: nil, ofType: nil)
        attachmentCell = NumlistCell(block: block)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A whole numbered marker: the item and the space after it.
    static func marker(for block: NumlistBlock, attributes: [NSAttributedString.Key: Any] = [:]) -> NSMutableAttributedString {
        var attrs = attributes
        attrs[.attachment] = nil
        let s = NSMutableAttributedString(string: Marker.numbered.text, attributes: attrs)
        s.addAttribute(.attachment, value: NumlistAttachment(block), range: NSRange(location: 0, length: 1))
        return s
    }
}

/// Draws a numbered item's label, right-aligned in the space before the item's text, so the
/// labels of a list line up on their punctuation.
final class NumlistCell: NSTextAttachmentCell {
    let block: NumlistBlock

    init(block: NumlistBlock) {
        self.block = block
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    struct Metrics {
        var font: NSFont
        var labelFont: NSFont
        /// The height of the background or circle, the same as a checkbox's.
        var boxHeight: CGFloat
        var padX: CGFloat
        /// Between the label and the item's text.
        var gap: CGFloat
        var markerWidth: CGFloat
    }

    static func metrics(font: NSFont, style: NoteStyle?, format: NumlistFormat) -> Metrics {
        let size = font.pointSize
        let boxed = format.background || format.punctuation == .circle
        let labelFont = boxed ? NSFont(descriptor: font.fontDescriptor, size: (size * 0.82).rounded()) ?? font : font
        let boxHeight = style?.checkboxDiameter ?? (font.capHeight * 1.45).rounded()
        return Metrics(font: font, labelFont: Self.tabularDigits(labelFont), boxHeight: boxHeight,
                       padX: boxed ? max(2, (size * 0.22).rounded()) : 0,
                       gap: (size * 0.3).rounded(), markerWidth: style?.markerWidth ?? (boxHeight + size * 0.5).rounded())
    }

    private static func tabularDigits(_ font: NSFont) -> NSFont {
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }

    static func attributes(_ m: Metrics) -> [NSAttributedString.Key: Any] {
        [.font: m.labelFont, .foregroundColor: Theme.text]
    }

    /// The label's box: the text, plus padding when it has a background or circle (never
    /// narrower than tall, so short labels stay round).
    static func boxWidth(_ label: String, _ m: Metrics, format: NumlistFormat) -> CGFloat {
        let text = ceil((label as NSString).size(withAttributes: attributes(m)).width)
        guard m.padX > 0 else { return text }
        return max(m.boxHeight, text + m.padX * 2)
    }

    /// How far the item's text starts from the marker, for the widest label in its succession.
    static func slotWidth(widestBox: CGFloat, _ m: Metrics) -> CGFloat {
        max(m.markerWidth, ceil(widestBox + m.gap))
    }

    private func context(_ charIndex: Int, _ layoutManager: NSLayoutManager?) -> (NSFont, NoteStyle?) {
        (WidgetCell.font(at: charIndex, in: layoutManager), (layoutManager as? NoteLayoutManager)?.style)
    }

    private func width(font: NSFont, style: NoteStyle?) -> CGFloat {
        if block.slotWidth > 0 { return block.slotWidth }
        let m = Self.metrics(font: font, style: style, format: block.format)
        return Self.slotWidth(widestBox: Self.boxWidth(block.label.isEmpty ? "1." : block.label, m, format: block.format), m)
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let (font, style) = context(charIndex, textContainer.layoutManager)
        return NSRect(x: 0, y: font.descender, width: width(font: font, style: style), height: ceil(font.ascender - font.descender))
    }

    override func cellSize() -> NSSize {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        return NSSize(width: width(font: font, style: nil), height: ceil(font.ascender - font.descender))
    }

    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: NSFont.systemFont(ofSize: NSFont.systemFontSize).descender) }

    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        draw(cellFrame, font: .systemFont(ofSize: NSFont.systemFontSize), style: nil)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {
        let (font, style) = context(charIndex, layoutManager)
        draw(cellFrame, font: font, style: style)
    }

    /// Where the label's box is in a cell drawn at `cellFrame` (flipped coordinates).
    func boxRect(inCell cellFrame: NSRect, font: NSFont, style: NoteStyle?) -> NSRect {
        let m = Self.metrics(font: font, style: style, format: block.format)
        let label = block.label.isEmpty ? "1." : block.label
        let width = Self.boxWidth(label, m, format: block.format)
        let baseline = cellFrame.maxY + font.descender
        let center = baseline - font.capHeight / 2
        let height = m.padX > 0 ? m.boxHeight : ceil(m.labelFont.ascender - m.labelFont.descender)
        let right = cellFrame.minX + max(width, cellFrame.width - m.gap)
        return NSRect(x: right - width, y: (center - height / 2).rounded(), width: width, height: height)
    }

    private func draw(_ cellFrame: NSRect, font: NSFont, style: NoteStyle?) {
        let format = block.format
        let m = Self.metrics(font: font, style: style, format: format)
        let label = block.label.isEmpty ? "1." : block.label
        let box = boxRect(inCell: cellFrame, font: font, style: style)
        if m.padX > 0 {
            let radius = format.punctuation == .circle ? box.height / 2 : min(box.height / 2, (font.pointSize * 0.28).rounded())
            let shape = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
            if format.background {
                NSColor.labelColor.withAlphaComponent(0.09).setFill()
                shape.fill()
            }
            if format.punctuation == .circle {
                let ring = NSBezierPath(roundedRect: box.insetBy(dx: 0.6, dy: 0.6), xRadius: radius - 0.6, yRadius: radius - 0.6)
                ring.lineWidth = 1.2
                NSColor.secondaryLabelColor.setStroke()
                ring.stroke()
            }
        }
        let text = NSAttributedString(string: label, attributes: Self.attributes(m))
        let size = text.size()
        let baseline = cellFrame.maxY + font.descender
        let y: CGFloat
        if m.padX > 0 {
            // Centered in the box on the label's own cap height.
            let capCenter = box.midY
            y = capCenter - (m.labelFont.ascender - m.labelFont.capHeight / 2)
        } else {
            y = baseline - m.labelFont.ascender
        }
        text.draw(at: NSPoint(x: box.midX - size.width / 2, y: y))
    }
}
