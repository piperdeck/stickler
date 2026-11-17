import AppKit

enum Theme {
    /// The note "paper": a soft warm tone that adapts to light and dark mode.
    static let paper = NSColor(name: "SticklerPaper") { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.205, green: 0.192, blue: 0.157, alpha: 1)
        }
        return NSColor(srgbRed: 1.0, green: 0.965, blue: 0.80, alpha: 1)
    }

    static let text = NSColor.labelColor
    static let checkedText = NSColor.secondaryLabelColor
    static let bullet = NSColor.labelColor
    static let checkboxStroke = NSColor.secondaryLabelColor
    static let checkboxFill = NSColor(name: "SticklerCheckFill") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.82, alpha: 1)
            : NSColor(white: 0.22, alpha: 1)
    }
    /// Backticks and ``` fence lines.
    static let codeDelimiter = NSColor.tertiaryLabelColor
    static let codeBackground = NSColor(name: "SticklerCodeBackground") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.08)
            : NSColor(srgbRed: 0.45, green: 0.36, blue: 0.0, alpha: 0.09)
    }
    /// The hover title bar: the paper, a shade darker.
    static let titleBar = NSColor(name: "SticklerTitleBar") { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 0.245, green: 0.230, blue: 0.190, alpha: 1)
        }
        return NSColor(srgbRed: 0.965, green: 0.920, blue: 0.730, alpha: 1)
    }
}

/// Fonts and metrics for one note at one font size. Every display attribute in a note
/// is derived from its text plus this style, so changing the size is just a restyle.
public final class NoteStyle {
    public static let sizes: [CGFloat] = [9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 28, 32, 36, 42, 48, 56, 64, 72]

    public let fontSize: CGFloat
    let regular: NSFont
    let bold: NSFont
    let italic: NSFont
    let boldItalic: NSFont
    /// Monospaced faces for code, slightly smaller so they sit well beside the regular text.
    private let monoFaces: [NSFont]
    /// Distance from a marker's left edge to the start of the item's text. Also one indent level.
    let markerWidth: CGFloat
    var indentWidth: CGFloat { markerWidth }
    let checkboxDiameter: CGFloat
    let bulletDiameter: CGFloat
    let lineSpacing: CGFloat
    /// Height of one line of regular text, before line spacing.
    let textLineHeight: CGFloat
    private var paragraphStyles: [Int: NSParagraphStyle] = [:]
    private var kerns: [Marker: CGFloat] = [:]

    public init(fontSize: CGFloat) {
        let size = min(max(fontSize, NoteStyle.sizes.first!), NoteStyle.sizes.last!)
        self.fontSize = size
        regular = NSFont.systemFont(ofSize: size)
        bold = NoteStyle.font(size, [.bold])
        italic = NoteStyle.font(size, [.italic])
        boldItalic = NoteStyle.font(size, [.bold, .italic])
        let monoSize = (size * 0.9).rounded()
        monoFaces = [(false, false), (true, false), (false, true), (true, true)].map { isBold, isItalic in
            let base = NSFont.monospacedSystemFont(ofSize: monoSize, weight: isBold ? .bold : .regular)
            guard isItalic else { return base }
            return NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.italic), size: monoSize) ?? base
        }
        checkboxDiameter = (regular.capHeight * 1.45).rounded()
        bulletDiameter = max(4, (regular.capHeight * 0.42).rounded())
        markerWidth = (checkboxDiameter + size * 0.5).rounded()
        lineSpacing = (size * 0.22).rounded()
        textLineHeight = NSLayoutManager().defaultLineHeight(for: regular)
    }

    private static func font(_ size: CGFloat, _ traits: NSFontDescriptor.SymbolicTraits) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        let descriptor = base.fontDescriptor.withSymbolicTraits(traits)
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    public static func nextSize(after size: CGFloat) -> CGFloat {
        sizes.first { $0 > size + 0.01 } ?? sizes.last!
    }

    public static func previousSize(before size: CGFloat) -> CGFloat {
        sizes.last { $0 < size - 0.01 } ?? sizes.first!
    }

    func font(bold isBold: Bool, italic isItalic: Bool) -> NSFont {
        switch (isBold, isItalic) {
        case (true, true): return boldItalic
        case (true, false): return bold
        case (false, true): return italic
        case (false, false): return regular
        }
    }

    func monoFont(bold isBold: Bool, italic isItalic: Bool) -> NSFont {
        monoFaces[(isBold ? 1 : 0) + (isItalic ? 2 : 0)]
    }

    /// Inset of code from the edges of its block's background.
    var codePadding: CGFloat { (fontSize * 0.6).rounded() }

    func paragraphStyle(indent: Int, hasMarker: Bool, inCodeBlock: Bool = false) -> NSParagraphStyle {
        let key = indent * 4 + (hasMarker ? 1 : 0) + (inCodeBlock ? 2 : 0)
        if let cached = paragraphStyles[key] { return cached }
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.tabStops = (1...24).map { NSTextTab(textAlignment: .left, location: CGFloat($0) * indentWidth) }
        style.defaultTabInterval = indentWidth
        let pad = inCodeBlock ? codePadding : 0
        // Inline code is set in a smaller monospaced face, so a line holding nothing else
        // would otherwise come out shorter than its neighbours.
        if !inCodeBlock { style.minimumLineHeight = textLineHeight }
        style.firstLineHeadIndent = pad
        style.headIndent = CGFloat(indent) * indentWidth + (hasMarker ? markerWidth : 0) + pad
        style.tailIndent = -pad
        style.lineBreakMode = .byWordWrapping
        paragraphStyles[key] = style
        return style
    }

    /// Extra advance after a marker's trailing space so the item text lands exactly at `markerWidth`.
    func kern(for marker: Marker) -> CGFloat {
        if let k = kerns[marker] { return k }
        let width = (marker.text as NSString).size(withAttributes: [.font: regular]).width
        let k = markerWidth - width
        kerns[marker] = k
        return k
    }

    var defaultAttributes: [NSAttributedString.Key: Any] {
        [.font: regular, .foregroundColor: Theme.text, .paragraphStyle: paragraphStyle(indent: 0, hasMarker: false)]
    }
}

/// Derives every display attribute from the text, the persisted bold/italic flags, and a `NoteStyle`.
/// Anything else (pasted colors, fonts, links…) is stripped, which is what keeps notes plain.
enum NoteStyler {
    /// Attributes that survive a restyle. Underline is kept only so input-method marked text renders.
    static let preservedKeys: [NSAttributedString.Key] = [
        .stBold, .stItalic, .stAutoCloser, .underlineStyle, .underlineColor, .markedClauseSegment, .textAlternatives,
    ]

    static func restyleAll(_ storage: NSTextStorage, style: NoteStyle) {
        restyle(storage, range: NSRange(location: 0, length: storage.length), style: style)
    }

    /// Paragraphs whose fenced-code status no longer matches the text, e.g. everything after
    /// a newly typed or deleted ``` line. Nil when nothing changed.
    static func codeBlockChanges(_ storage: NSTextStorage, blocks: [NSRange]) -> NSRange? {
        let ns = storage.string as NSString
        var changed: NSRange?
        var loc = 0
        var b = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            while b < blocks.count, NSMaxRange(blocks[b]) <= para.location { b += 1 }
            let shouldBe = b < blocks.count && blocks[b].location <= para.location
            let isNow = storage.attribute(.stCodeBlock, at: para.location, effectiveRange: nil) != nil
            if shouldBe != isNow { changed = changed.map { NSUnionRange($0, para) } ?? para }
            loc = NSMaxRange(para)
        }
        return changed
    }

    static func restyle(_ storage: NSTextStorage, range: NSRange, style: NoteStyle, blocks known: [NSRange]? = nil) {
        let ns = storage.string as NSString
        guard ns.length > 0 else { return }
        let blocks = known ?? CodeParser.fencedBlocks(ns)
        let start = min(range.location, ns.length)
        let length = min(range.length, ns.length - start)
        let full = ns.paragraphRange(for: NSRange(location: start, length: length))
        var loc = full.location
        while loc < NSMaxRange(full) {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            guard para.length > 0 else { break }
            let inBlock = blocks.contains { NSLocationInRange(para.location, $0) }
            styleParagraph(storage, ns: ns, paragraph: para, style: style, inCodeBlock: inBlock)
            loc = NSMaxRange(para)
        }
    }

    private static func styleParagraph(_ storage: NSTextStorage, ns: NSString, paragraph para: NSRange,
                                       style: NoteStyle, inCodeBlock: Bool) {
        let prefix = LineParser.parse(ns, paragraphRange: para)
        let paragraphStyle = style.paragraphStyle(indent: prefix.indent, hasMarker: prefix.marker != nil, inCodeBlock: inCodeBlock)
        let isFence = inCodeBlock && CodeParser.isFence(ns, prefix)
        let color = isFence ? Theme.codeDelimiter : prefix.marker == .checked ? Theme.checkedText : Theme.text

        var runs: [(NSRange, [NSAttributedString.Key: Any])] = []
        storage.enumerateAttributes(in: para, options: []) { attrs, run, _ in
            var next: [NSAttributedString.Key: Any] = [:]
            for key in preservedKeys { if let v = attrs[key] { next[key] = v } }
            let isBold = attrs[.stBold] != nil, isItalic = attrs[.stItalic] != nil
            next[.font] = inCodeBlock ? style.monoFont(bold: isBold, italic: isItalic)
                                      : style.font(bold: isBold, italic: isItalic)
            next[.foregroundColor] = color
            next[.paragraphStyle] = paragraphStyle
            if inCodeBlock { next[.stCodeBlock] = true }
            runs.append((run, next))
        }
        for (run, attrs) in runs {
            storage.setAttributes(attrs, range: run)
        }

        if !inCodeBlock {
            for span in CodeParser.inlineSpans(ns, in: prefix.contentRange) {
                storage.addAttribute(.stInlineCode, value: true, range: span)
                storage.enumerateAttributes(in: span, options: []) { attrs, run, _ in
                    storage.addAttribute(.font, value: style.monoFont(bold: attrs[.stBold] != nil, italic: attrs[.stItalic] != nil),
                                         range: run)
                }
                var ticks = span.location
                while ticks < NSMaxRange(span), ns.character(at: ticks) == 0x60 { ticks += 1 }
                let tickCount = ticks - span.location
                storage.addAttribute(.foregroundColor, value: Theme.codeDelimiter,
                                     range: NSRange(location: span.location, length: tickCount))
                storage.addAttribute(.foregroundColor, value: Theme.codeDelimiter,
                                     range: NSRange(location: NSMaxRange(span) - tickCount, length: tickCount))
            }
        }

        guard prefix.length > 0 else { return }
        storage.addAttributes([.font: style.regular, .foregroundColor: Theme.text],
                              range: NSRange(location: prefix.start, length: prefix.length))
        if let marker = prefix.marker {
            let glyphs = NSRange(location: prefix.markerLocation, length: marker.length - 1)
            storage.addAttributes([.foregroundColor: NSColor.clear, .stMarker: marker.rawValue | (prefix.indent << 4)],
                                  range: glyphs)
            storage.addAttribute(.kern, value: style.kern(for: marker),
                                 range: NSRange(location: NSMaxRange(glyphs), length: 1))
        }
    }
}
