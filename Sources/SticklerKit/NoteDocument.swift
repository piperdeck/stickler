import AppKit

/// Conversions between persisted notes, the editor's attributed text, and the pasteboard.
enum NoteDocument {
    // MARK: Note <-> attributed string

    static func attributedString(_ note: Note) -> NSMutableAttributedString {
        let s = attributedString(text: note.text, bold: note.bold, italic: note.italic, links: note.links, images: note.images,
                                 widgets: note.widgets, tables: note.tables, stamps: note.stamps)
        let ns = s.string as NSString
        for start in note.collapsed where start >= 0 && start < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: start, length: 0))
            if para.location == start { s.addAttribute(.stCollapsed, value: true, range: para) }
        }
        return s
    }

    static func attributedString(text: String, bold: [Span], italic: [Span], links: [NoteLink] = [],
                                 images: [NoteImage] = [], widgets: [NoteWidget] = [], tables: [NoteTable] = [],
                                 stamps: [NoteStamp] = []) -> NSMutableAttributedString {
        let s = NSMutableAttributedString(string: text)
        apply(.stBold, spans: bold, to: s)
        apply(.stItalic, spans: italic, to: s)
        let ns = s.string as NSString
        for link in links where link.location >= 0 && link.location < ns.length && ns.character(at: link.location) == 0xFFFC {
            s.addAttribute(.attachment, value: LinkChipAttachment(LinkChip(link)), range: NSRange(location: link.location, length: 1))
        }
        for image in images where image.location >= 0 && image.location < ns.length && ns.character(at: image.location) == 0xFFFC {
            s.addAttribute(.attachment, value: ImageAttachment(ImageBlock(image)), range: NSRange(location: image.location, length: 1))
        }
        for widget in widgets where widget.location >= 0 && widget.location < ns.length && ns.character(at: widget.location) == 0xFFFC {
            s.addAttribute(.attachment, value: WidgetAttachment(WidgetBlock(widget)), range: NSRange(location: widget.location, length: 1))
        }
        for table in tables where table.location >= 0 && table.location < ns.length && ns.character(at: table.location) == 0xFFFC {
            s.addAttribute(.attachment, value: TableAttachment(TableBlock(table)), range: NSRange(location: table.location, length: 1))
        }
        for stamp in stamps where stamp.location >= 0 && stamp.location < ns.length && ns.character(at: stamp.location) == 0xFFFC {
            s.addAttribute(.attachment, value: StampAttachment(StampBlock(stamp)), range: NSRange(location: stamp.location, length: 1))
        }
        return s
    }

    /// The tables in `s`, with their locations.
    static func tables(in s: NSAttributedString) -> [NoteTable] {
        var tables: [NoteTable] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let block = (value as? TableAttachment)?.block else { return }
            for i in 0..<range.length { tables.append(block.noteTable(at: range.location + i)) }
        }
        return tables
    }

    /// Each table spelled out as a Markdown table, for other apps.
    static func flatteningTables(_ s: NSAttributedString) -> NSAttributedString {
        let tables = tables(in: s)
        guard !tables.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for table in tables.reversed() {
            var attrs = out.attributes(at: table.location, effectiveRange: nil)
            attrs[.attachment] = nil
            attrs[.stBold] = nil
            attrs[.stItalic] = nil
            out.replaceCharacters(in: NSRange(location: table.location, length: 1),
                                  with: NSAttributedString(string: table.content.markdown, attributes: attrs))
        }
        return out
    }

    /// Turns Markdown tables (a `| header |` line, a `| --- |` line, then `| … |` rows) back
    /// into tables, e.g. in pasted text.
    static func makeTables(in s: NSMutableAttributedString) {
        let ns = s.string as NSString
        var lines: [(range: NSRange, content: NSRange, text: String)] = []
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let prefix = LineParser.parse(ns, paragraphRange: para)
            lines.append((para, NSRange(location: para.location, length: prefix.contentEnd - para.location),
                          ns.substring(with: prefix.contentRange)))
            loc = NSMaxRange(para)
        }
        var found: [(NSRange, TableContent)] = []
        var i = 0
        while i < lines.count {
            var j = i
            while j < lines.count, lines[j].text.trimmingCharacters(in: .whitespaces).hasPrefix("|") { j += 1 }
            if j - i >= 2, let content = TableContent.parseMarkdown(lines[i..<j].map(\.text)) {
                let range = NSRange(location: lines[i].range.location, length: NSMaxRange(lines[j - 1].content) - lines[i].range.location)
                found.append((range, content))
                i = j
            } else {
                i = max(j, i + 1)
            }
        }
        for (range, content) in found.reversed() {
            var attrs = s.attributes(at: range.location, effectiveRange: nil)
            attrs[.stBold] = nil
            attrs[.stItalic] = nil
            s.replaceCharacters(in: range, with: TableAttachment.string(for: TableBlock(content), attributes: attrs))
        }
    }

    /// The widgets in `s`, with their locations.
    static func widgets(in s: NSAttributedString) -> [NoteWidget] {
        var widgets: [NoteWidget] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let block = (value as? WidgetAttachment)?.block else { return }
            for i in 0..<range.length { widgets.append(block.noteWidget(at: range.location + i)) }
        }
        return widgets
    }

    /// Each widget spelled out as text (`:sum`), for other apps.
    static func flatteningWidgets(_ s: NSAttributedString) -> NSAttributedString {
        let widgets = widgets(in: s)
        guard !widgets.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for widget in widgets.reversed() {
            var attrs = out.attributes(at: widget.location, effectiveRange: nil)
            attrs[.attachment] = nil
            out.replaceCharacters(in: NSRange(location: widget.location, length: 1),
                                  with: NSAttributedString(string: widget.text, attributes: attrs))
        }
        return out
    }

    /// Turns lines that spell a widget (`:sum`, `:wc ↑`…) back into widgets, e.g. in pasted text.
    static func makeWidgets(in s: NSMutableAttributedString) {
        let ns = s.string as NSString
        var found: [(NSRange, NoteWidget.Kind, NoteWidget.Direction)] = []
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let prefix = LineParser.parse(ns, paragraphRange: para)
            if prefix.marker == nil, let (kind, direction) = NoteWidget.parse(ns.substring(with: prefix.contentRange)) {
                found.append((NSRange(location: para.location, length: prefix.contentEnd - para.location), kind, direction))
            }
            loc = NSMaxRange(para)
        }
        for (range, kind, direction) in found.reversed() {
            let attrs = s.attributes(at: range.location, effectiveRange: nil)
            s.replaceCharacters(in: range, with: WidgetAttachment.string(for: WidgetBlock(kind: kind, direction: direction),
                                                                         attributes: attrs))
        }
    }

    /// The date stamps in `s`, with their locations.
    static func stamps(in s: NSAttributedString) -> [NoteStamp] {
        var stamps: [NoteStamp] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let block = (value as? StampAttachment)?.block else { return }
            for i in 0..<range.length { stamps.append(block.noteStamp(at: range.location + i)) }
        }
        return stamps
    }

    /// Each date stamp written out between square brackets (`[2026-11-19 14:30]`), in the
    /// format chosen in Settings, for other apps.
    static func flatteningStamps(_ s: NSAttributedString) -> NSAttributedString {
        let stamps = stamps(in: s)
        guard !stamps.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for stamp in stamps.reversed() {
            var attrs = out.attributes(at: stamp.location, effectiveRange: nil)
            attrs[.attachment] = nil
            out.replaceCharacters(in: NSRange(location: stamp.location, length: 1),
                                  with: NSAttributedString(string: stamp.text, attributes: attrs))
        }
        return out
    }

    /// Turns dates and times between square brackets (`[2026-11-19 14:30]`, `[2026-11-19]`,
    /// or the format chosen in Settings) back into stamps, e.g. in pasted text.
    static func makeStamps(in s: NSMutableAttributedString) {
        let matches = StampFormat.bracketPattern.matches(in: s.string, range: NSRange(location: 0, length: s.length))
        for match in matches.reversed() {
            let ns = s.string as NSString
            guard let (kind, date) = StampFormat.parseAny(ns.substring(with: match.range(at: 1))) else { continue }
            var attrs = s.attributes(at: match.range.location, effectiveRange: nil)
            attrs[.stBold] = nil
            attrs[.stItalic] = nil
            s.replaceCharacters(in: match.range, with: StampAttachment.string(for: StampBlock(kind: kind, date: date), attributes: attrs))
        }
    }

    /// The images in `s`, with their locations.
    static func images(in s: NSAttributedString) -> [NoteImage] {
        var images: [NoteImage] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let block = (value as? ImageAttachment)?.block else { return }
            for i in 0..<range.length { images.append(block.noteImage(at: range.location + i)) }
        }
        return images
    }

    /// `s` without its images, for other apps.
    static func removingImages(_ s: NSAttributedString) -> NSAttributedString {
        let images = images(in: s)
        guard !images.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for image in images.reversed() {
            // An image's line goes with it.
            var range = NSRange(location: image.location, length: 1)
            let ns = out.string as NSString
            if NSMaxRange(range) < ns.length, ns.character(at: NSMaxRange(range)) == 0x0A,
               range.location == 0 || ns.character(at: range.location - 1) == 0x0A {
                range.length += 1
            }
            out.deleteCharacters(in: range)
        }
        return out
    }

    /// `s` as other apps should get it: without images, and with widgets, tables and date
    /// stamps spelled out.
    static func forOtherApps(_ s: NSAttributedString) -> NSAttributedString {
        flatteningStamps(flatteningTables(flatteningWidgets(removingImages(s))))
    }

    /// The link chips in `s`, with their locations.
    static func links(in s: NSAttributedString) -> [NoteLink] {
        var links: [NoteLink] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let chip = (value as? LinkChipAttachment)?.chip else { return }
            for i in 0..<range.length { links.append(chip.noteLink(at: range.location + i)) }
        }
        return links
    }

    /// A copy of `s` whose chips are fresh objects, so editing one copy never changes another.
    static func detachingChips(_ s: NSAttributedString) -> NSMutableAttributedString {
        let out = NSMutableAttributedString(attributedString: s)
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            if let attachment = value as? LinkChipAttachment {
                out.addAttribute(.attachment, value: LinkChipAttachment(attachment.copyOfChip()), range: range)
            } else if let attachment = value as? ImageAttachment {
                out.addAttribute(.attachment, value: ImageAttachment(attachment.block.duplicate()), range: range)
            } else if let attachment = value as? WidgetAttachment {
                out.addAttribute(.attachment, value: WidgetAttachment(attachment.block.duplicate()), range: range)
            } else if let attachment = value as? TableAttachment {
                out.addAttribute(.attachment, value: TableAttachment(attachment.block.duplicate()), range: range)
            } else if let attachment = value as? StampAttachment {
                out.addAttribute(.attachment, value: StampAttachment(attachment.block.duplicate()), range: range)
            }
        }
        return out
    }

    private static func apply(_ key: NSAttributedString.Key, spans: [Span], to s: NSMutableAttributedString) {
        for span in spans {
            let start = max(0, min(span.location, s.length))
            let end = max(start, min(span.location + span.length, s.length))
            if end > start { s.addAttribute(key, value: true, range: NSRange(location: start, length: end - start)) }
        }
    }

    static func spans(of key: NSAttributedString.Key, in s: NSAttributedString) -> [Span] {
        var spans: [Span] = []
        s.enumerateAttribute(key, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard value != nil else { return }
            if let last = spans.last, last.location + last.length == range.location {
                spans[spans.count - 1].length += range.length
            } else {
                spans.append(Span(range))
            }
        }
        return spans
    }

    // MARK: Pasteboard

    /// Stickler's own format: text, bold, italic, link chips and images, so they survive copy and paste.
    static let noteFragmentType = NSPasteboard.PasteboardType("app.stickler.note-fragment")
    static let readableTypes: [NSPasteboard.PasteboardType] = [noteFragmentType, .rtf, .rtfd, .string]

    static func fragmentData(for s: NSAttributedString) -> Data? {
        let note = Note(text: s.string, bold: spans(of: .stBold, in: s), italic: spans(of: .stItalic, in: s),
                        links: links(in: s), images: images(in: s), widgets: widgets(in: s), tables: tables(in: s), stamps: stamps(in: s))
        return try? JSONEncoder().encode(note)
    }

    /// Replaces each chip with what other apps should see: its Markdown, or its bare address
    /// when the chip is all there is.
    static func flatteningChips(_ s: NSAttributedString) -> NSAttributedString {
        let links = links(in: s)
        guard !links.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        let loneChip = links.count == 1 && s.length == 1
        for link in links.reversed() {
            var attrs = out.attributes(at: link.location, effectiveRange: nil)
            attrs[.attachment] = nil
            attrs[.link] = URL(string: link.url)
            let text = loneChip ? link.url : "[\(link.displayTitle)](\(link.url))"
            out.replaceCharacters(in: NSRange(location: link.location, length: 1),
                                  with: NSAttributedString(string: text, attributes: attrs))
        }
        return out
    }

    /// For RTF: each chip becomes its title, linked to its address.
    static func linkingChips(_ s: NSAttributedString) -> NSAttributedString {
        let links = links(in: s)
        guard !links.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for link in links.reversed() {
            var attrs = out.attributes(at: link.location, effectiveRange: nil)
            attrs[.attachment] = nil
            attrs[.link] = URL(string: link.url)
            out.replaceCharacters(in: NSRange(location: link.location, length: 1),
                                  with: NSAttributedString(string: link.displayTitle, attributes: attrs))
        }
        return out
    }

    /// Plain-text-plus-bold/italic RTF for other apps, at the note's size, with no colors.
    /// Rewrites list markers as Markdown for other apps: "• " → "- ", "[ ] " → "- [ ] ",
    /// "[x] " → "- [x] ". Pasting back into a note turns them into markers again.
    static func markdownExport(_ s: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: s)
        let ns = s.string as NSString
        var edits: [(NSRange, String)] = []
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let prefix = LineParser.parse(ns, paragraphRange: para)
            if let marker = prefix.marker, let range = prefix.markerRange {
                let markdown: String
                switch marker {
                case .bullet: markdown = "- "
                case .unchecked: markdown = "- [ ] "
                case .checked: markdown = "- [x] "
                }
                edits.append((range, markdown))
            }
            loc = NSMaxRange(para)
        }
        for (range, text) in edits.reversed() {
            let attrs = out.attributes(at: range.location, effectiveRange: nil)
            out.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: attrs))
        }
        return out
    }

    // MARK: Export

    /// The whole note as a Markdown text file: lists, headings, code, bold and italic,
    /// links as `[title](address)`, widgets as their names and tables as Markdown tables.
    /// Images are left out. Collapsed paragraphs are written out in full.
    static func markdown(for note: Note) -> String {
        let s = attributedString(text: note.text, bold: note.bold, italic: note.italic, links: note.links,
                                 images: note.images, widgets: note.widgets, tables: note.tables, stamps: note.stamps)
        var text = markdownExport(flatteningChips(forOtherApps(emphasizing(s)))).string
        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
        return text
    }

    /// Writes bold and italic as `**` and `*` around the text they cover, line by line (Markdown
    /// emphasis can't span lines), keeping list markers, heading marks and the spaces at either
    /// end of a run outside the marks.
    static func emphasizing(_ s: NSAttributedString) -> NSAttributedString {
        let ns = s.string as NSString
        var inserts: [(Int, String)] = []
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(para)
            let prefix = LineParser.parse(ns, paragraphRange: para)
            var start = prefix.contentStart
            if let marks = HeadingParser.marksRange(ns, prefix) { start = NSMaxRange(marks) }
            guard start < prefix.contentEnd else { continue }
            // Each character's (bold, italic). Spaces take what both sides share, so marks hug words.
            var flags: [(Bool, Bool)] = []
            for i in start..<prefix.contentEnd {
                let attachment = s.attribute(.attachment, at: i, effectiveRange: nil)
                if attachment != nil && !(attachment is LinkChipAttachment) {
                    flags.append((false, false))
                } else {
                    flags.append((s.attribute(.stBold, at: i, effectiveRange: nil) != nil,
                                  s.attribute(.stItalic, at: i, effectiveRange: nil) != nil))
                }
            }
            let isSpace = (start..<prefix.contentEnd).map { i -> Bool in
                let c = ns.character(at: i)
                return c == 0x20 || c == 0x09 || c == 0xA0
            }
            for i in flags.indices where isSpace[i] {
                let before = flags[..<i].indices.last { !isSpace[$0] }.map { flags[$0] } ?? (false, false)
                let after = flags[(i + 1)...].indices.first { !isSpace[$0] }.map { flags[$0] } ?? (false, false)
                flags[i] = (before.0 && after.0, before.1 && after.1)
            }
            // Opens and closes marks at each change, closing in the reverse of the order opened.
            var open: [String] = []
            func transition(at index: Int, to next: (Bool, Bool)) {
                var text = ""
                let want = [(next.0, "**"), (next.1, "*")]
                // Close down to the first open mark that should no longer be open.
                if let firstWrong = open.firstIndex(where: { mark in !(want.first { $0.1 == mark }!.0) }) {
                    for mark in open[firstWrong...].reversed() { text += mark }
                    open.removeSubrange(firstWrong...)
                }
                for (on, mark) in want where on && !open.contains(mark) {
                    text += mark
                    open.append(mark)
                }
                if !text.isEmpty { inserts.append((index, text)) }
            }
            var current = (false, false)
            for (offset, f) in flags.enumerated() where f != current {
                transition(at: start + offset, to: f)
                current = f
            }
            transition(at: prefix.contentEnd, to: (false, false))
        }
        guard !inserts.isEmpty else { return s }
        let out = NSMutableAttributedString(attributedString: s)
        for (index, text) in inserts.reversed() {
            var attrs = index < out.length ? out.attributes(at: index, effectiveRange: nil) : [:]
            attrs[.attachment] = nil
            out.insert(NSAttributedString(string: text, attributes: attrs), at: index)
        }
        return out
    }

    static func rtfData(for s: NSAttributedString, fontSize: CGFloat) -> Data? {
        let style = NoteStyle(fontSize: fontSize)
        let out = NSMutableAttributedString(string: s.string)
        s.enumerateAttributes(in: NSRange(location: 0, length: s.length), options: []) { attrs, range, _ in
            out.addAttribute(.font, value: style.font(bold: attrs[.stBold] != nil, italic: attrs[.stItalic] != nil), range: range)
            if let link = attrs[.link] { out.addAttribute(.link, value: link, range: range) }
        }
        return out.rtf(from: NSRange(location: 0, length: out.length),
                       documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    static func read(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> NSMutableAttributedString? {
        if type == noteFragmentType, let data = pboard.data(forType: noteFragmentType),
           let note = try? JSONDecoder().decode(Note.self, from: data) {
            return attributedString(note)
        }
        var source: NSAttributedString?
        if type == .rtf, let data = pboard.data(forType: .rtf) {
            source = NSAttributedString(rtf: data, documentAttributes: nil)
        } else if type == .rtfd, let data = pboard.data(forType: .rtfd) {
            source = NSAttributedString(rtfd: data, documentAttributes: nil)
        }
        if source == nil, let string = pboard.string(forType: .string) {
            source = NSAttributedString(string: string)
        }
        return source.map(sanitized)
    }

    /// Keeps only characters, bold and italic; normalizes newlines and drops attachments.
    static func sanitized(_ source: NSAttributedString) -> NSMutableAttributedString {
        let out = NSMutableAttributedString(string: source.string)
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length), options: []) { attrs, range, _ in
            var bold = attrs[.stBold] != nil
            var italic = attrs[.stItalic] != nil
            if let font = attrs[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                bold = bold || traits.contains(.bold) || isHeavy(font)
                italic = italic || traits.contains(.italic)
            }
            if bold { out.addAttribute(.stBold, value: true, range: range) }
            if italic { out.addAttribute(.stItalic, value: true, range: range) }
        }
        let text = out.mutableString
        for (target, replacement) in [("\r\n", "\n"), ("\r", "\n"), ("\u{2028}", "\n"), ("\u{2029}", "\n"),
                                      ("\u{FFFC}", ""), ("\u{0}", "")] {
            text.replaceOccurrences(of: target, with: replacement, options: [.literal],
                                    range: NSRange(location: 0, length: text.length))
        }
        return out
    }

    /// Turns pasted web addresses into chips: a paste that is only an address, and any
    /// Markdown links `[title](https://…)`. Returns the chips made, so their pages can be looked up.
    @discardableResult
    static func makeChips(in s: NSMutableAttributedString) -> [LinkChip] {
        if let url = LinkChip.webURL(in: s.string) {
            let chip = LinkChip(url: url.absoluteString)
            let attrs = s.length > 0 ? s.attributes(at: 0, effectiveRange: nil) : [:]
            s.setAttributedString(LinkChipAttachment.string(for: chip, attributes: attrs))
            return [chip]
        }
        var chips: [LinkChip] = []
        let matches = LinkChip.markdownPattern.matches(in: s.string, range: NSRange(location: 0, length: s.length))
        for match in matches.reversed() {
            let ns = s.string as NSString
            let chip = LinkChip(url: ns.substring(with: match.range(at: 2)), title: ns.substring(with: match.range(at: 1)))
            let attrs = s.attributes(at: match.range.location, effectiveRange: nil)
            s.replaceCharacters(in: match.range, with: LinkChipAttachment.string(for: chip, attributes: attrs))
            chips.insert(chip, at: 0)
        }
        return chips
    }

    private static func isHeavy(_ font: NSFont) -> Bool {
        let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
        let weight = (traits?[.weight] as? NSNumber)?.doubleValue ?? 0
        return weight >= Double(NSFont.Weight.semibold.rawValue) - 0.01
    }

    enum FirstLineMode { case convert, strip, keep }

    private static let checkboxPattern = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:[-*+•◦▪‣⁃]\s+)?\[([ xX])\][ \t]+"#)
    private static let bulletPattern = try! NSRegularExpression(
        pattern: #"^([ \t]*)[-*+•◦▪‣⁃][ \t]+"#)

    /// Turns Markdown-ish list lines ("- item", "* item", "- [ ] task") into note markers,
    /// converting leading spaces to indentation levels.
    static func normalizeLists(_ s: NSMutableAttributedString, firstLine: FirstLineMode) {
        let ns = s.string as NSString
        struct Match { var range: NSRange; var whitespace: String; var marker: Marker; var line: Int }
        var matches: [Match] = []
        var loc = 0
        var lineNumber = 0
        while loc < ns.length || (loc == 0 && ns.length == 0) {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let prefix = LineParser.parse(ns, paragraphRange: para)
            let line = ns.substring(with: NSRange(location: para.location, length: prefix.contentEnd - para.location))
            let lineRange = NSRange(location: 0, length: (line as NSString).length)
            if let m = checkboxPattern.firstMatch(in: line, range: lineRange) {
                let mark = (line as NSString).substring(with: m.range(at: 2)) == " " ? Marker.unchecked : .checked
                matches.append(Match(range: NSRange(location: para.location, length: m.range.length),
                                     whitespace: (line as NSString).substring(with: m.range(at: 1)),
                                     marker: mark, line: lineNumber))
            } else if let m = bulletPattern.firstMatch(in: line, range: lineRange) {
                matches.append(Match(range: NSRange(location: para.location, length: m.range.length),
                                     whitespace: (line as NSString).substring(with: m.range(at: 1)),
                                     marker: .bullet, line: lineNumber))
            }
            lineNumber += 1
            guard NSMaxRange(para) > loc else { break }
            loc = NSMaxRange(para)
        }
        guard !matches.isEmpty else { return }

        let spaceCounts = matches.map { $0.whitespace.filter { $0 == " " }.count }.filter { $0 > 0 }
        let unit = max(2, min(4, spaceCounts.min() ?? 4))

        for match in matches.reversed() {
            if match.line == 0 && firstLine == .keep { continue }
            let replacement: String
            if match.line == 0 && firstLine == .strip {
                replacement = ""
            } else {
                let tabs = match.whitespace.filter { $0 == "\t" }.count
                let spaces = match.whitespace.filter { $0 == " " }.count
                let level = min(LineParser.maxIndent, tabs + spaces / unit)
                replacement = String(repeating: "\t", count: level) + match.marker.text
            }
            let attrs = match.range.length > 0 ? s.attributes(at: match.range.location, effectiveRange: nil) : [:]
            s.replaceCharacters(in: match.range, with: NSAttributedString(string: replacement, attributes: attrs))
        }
    }
}
