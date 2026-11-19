import AppKit

/// Exporting a note as a PDF that looks like the note: its fonts, headings, lists, checkboxes,
/// link chips, images, widgets with their answers and tables, laid out on Letter or A4 pages
/// (whichever the locale uses) with margins, on white or on the note's own color.
enum NotePDF {
    struct Options {
        /// Paint the pages the note's color instead of white.
        var usesNoteColor = false
        var paperSize = NotePDF.defaultPaperSize
    }

    /// Page margins: three quarters of an inch.
    static let margin: CGFloat = 54
    /// The note is drawn at this fraction of its size on screen, so a 14-point note prints at
    /// about 11 points, like a document.
    static let scale: CGFloat = 0.8
    /// Wide tables shrink the whole note to fit the page, but no further than this.
    static let minimumScale: CGFloat = 0.5
    /// Room either side of the text, so code backgrounds that reach a little past it aren't cut off.
    static let gutter: CGFloat = 4

    static let letter = NSSize(width: 612, height: 792)
    static let a4 = NSSize(width: 595.28, height: 841.89)

    /// Countries and regions that use Letter paper; everywhere else uses A4.
    private static let letterRegions: Set<String> = ["US", "CA", "MX", "CL", "CO", "CR", "DO", "GT", "HN", "NI", "PA",
                                                      "PH", "PR", "SV", "VE", "BZ"]

    static func paperSize(for locale: Locale) -> NSSize {
        guard let region = locale.region?.identifier else { return a4 }
        return letterRegions.contains(region) ? letter : a4
    }

    static var defaultPaperSize: NSSize { paperSize(for: .current) }

    // MARK: Rendering

    /// The PDF for `note`.
    @MainActor
    static func data(for note: Note, options: Options = Options()) -> Data {
        let appearance = NSAppearance(named: .aqua)!
        var result = Data()
        appearance.performAsCurrentDrawingAppearance {
            result = render(note, options: options, appearance: appearance)
        }
        return result
    }

    /// A note laid out in an offscreen text view, ready to be cut into pages.
    @MainActor
    final class Layout {
        let textView: NoteTextView
        let window: NSWindow
        /// How much the view is shrunk onto the page.
        let scale: CGFloat
        let contentSize: NSSize

        init(note: Note, options: Options, appearance: NSAppearance) {
            contentSize = NSSize(width: options.paperSize.width - 2 * NotePDF.margin,
                                 height: options.paperSize.height - 2 * NotePDF.margin)
            var note = note
            // Everything is printed, as it is in Markdown: collapsed sections come out open.
            note.collapsed = []
            let fontSize = CGFloat(note.fontSize)
            var scale = NotePDF.scale
            var width = contentSize.width / scale + 2 * NotePDF.gutter
            textView = NoteTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100), fontSize: fontSize)
            // The view sits in a small offscreen window, for its appearance; it's never shown.
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless],
                              backing: .buffered, defer: true)
            window.appearance = appearance
            window.isReleasedWhenClosed = false
            textView.autoresizingMask = []
            window.contentView?.addSubview(textView)
            textView.isRenderingForExport = true
            textView.isContinuousSpellCheckingEnabled = false
            textView.textContainerInset = NSSize(width: NotePDF.gutter, height: 0)
            textView.style = NoteStyle(fontSize: fontSize, family: note.font)
            textView.palette = NotePalette.of(options.usesNoteColor ? note.color : .chalk)
            textView.setContent(NoteDocument.attributedString(note))

            // Tables wider than the page shrink the whole note, within reason.
            let widest = textView.tableViews.values.map { $0.gridLeft + $0.layout.gridSize.width + 1 }.max() ?? 0
            if widest > width - NotePDF.gutter {
                scale = max(NotePDF.minimumScale, contentSize.width / (widest - NotePDF.gutter))
                width = contentSize.width / scale + 2 * NotePDF.gutter
            }
            self.scale = scale
            setWidth(width)
            fitHeight()
        }

        private func setWidth(_ width: CGFloat) {
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
            if let container = textView.textContainer { textView.layoutManager?.ensureLayout(for: container) }
            textView.positionTables()
        }

        private func fitHeight() {
            guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            var height = layoutManager.usedRect(for: container).maxY
            for table in textView.tableViews.values where !table.isHidden { height = max(height, table.frame.maxY) }
            let size = NSSize(width: textView.frame.width, height: ceil(max(height, 1)))
            textView.setFrameSize(size)
            textView.positionTables()
        }

        var height: CGFloat { textView.frame.height }
        /// How much of the view fits on one page.
        var pageHeight: CGFloat { contentSize.height / scale }

        /// The stretches of the view a page break mustn't cut through: each line, or each row
        /// of a table. Headings are flagged, as they should stay with what follows them.
        func blocks() -> [(range: ClosedRange<CGFloat>, isHeading: Bool)] {
            guard let layoutManager = textView.layoutManager, let storage = textView.textStorage else { return [] }
            let origin = textView.textContainerOrigin
            let ns = storage.string as NSString
            var out: [(ClosedRange<CGFloat>, Bool)] = []
            let glyphs = layoutManager.glyphRange(for: textView.textContainer!)
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, glyphRange, _ in
                let top = rect.minY + origin.y, bottom = rect.maxY + origin.y
                guard bottom > top else { return }
                let chars = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
                if chars.length > 0, let table = self.textView.tableView(at: chars.location) {
                    let l = table.layout
                    var start = top
                    for row in 0..<l.rowHeights.count {
                        let end = row == l.rowHeights.count - 1 ? max(bottom, table.frame.minY + table.gridTop + l.rowY[row + 1] + 1)
                            : table.frame.minY + table.gridTop + l.rowY[row + 1]
                        if end > start { out.append((start...end, false)) }
                        start = end
                    }
                    return
                }
                var heading = false
                if chars.length > 0 {
                    let paragraph = ns.paragraphRange(for: NSRange(location: chars.location, length: 0))
                    let inCode = storage.attribute(.stCodeBlock, at: chars.location, effectiveRange: nil) != nil
                    heading = !inCode && HeadingParser.level(ns, LineParser.parse(ns, paragraphRange: paragraph)) > 0
                }
                out.append((top...bottom, heading))
            }
            return out
        }

        /// Where each page starts and ends, in the view.
        func pages() -> [ClosedRange<CGFloat>] {
            let blocks = blocks()
            let limit = pageHeight
            var pages: [ClosedRange<CGFloat>] = []
            var top: CGFloat = 0
            while height - top > limit + 0.5 {
                let bottom = top + limit
                // The last break at or above the page's bottom that cuts through nothing.
                var cut = top
                var index = 0
                for (i, block) in blocks.enumerated() where block.range.lowerBound >= top - 0.5 {
                    guard block.range.upperBound <= bottom + 0.5 else { break }
                    cut = block.range.upperBound
                    index = i
                }
                // Don't leave a heading at the foot of a page.
                if cut > top, blocks.indices.contains(index), blocks[index].isHeading, index + 1 < blocks.count {
                    let before = blocks[index].range.lowerBound
                    if before - top > limit / 2 { cut = before }
                }
                if cut <= top + 1 { cut = bottom }  // Something taller than a page: it has to be cut.
                pages.append(top...cut)
                top = cut
            }
            pages.append(top...max(top + 1, height))
            return pages
        }

        /// Web addresses in the note: each chip, and addresses written out in the text, with
        /// where they're drawn in the view.
        func links() -> [(url: URL, rect: NSRect)] {
            guard let layoutManager = textView.layoutManager, let container = textView.textContainer,
                  let storage = textView.textStorage else { return [] }
            let origin = textView.textContainerOrigin
            func rects(_ range: NSRange) -> [NSRect] {
                var out: [NSRect] = []
                let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                      in: container) { rect, _ in
                    out.append(rect.offsetBy(dx: origin.x, dy: origin.y))
                }
                return out
            }
            var found: [(URL, NSRect)] = []
            for link in NoteDocument.links(in: storage) {
                guard let url = URL(string: link.url), url.scheme != nil else { continue }
                found += rects(NSRange(location: link.location, length: 1)).map { (url, $0) }
            }
            if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
                let all = NSRange(location: 0, length: storage.length)
                for match in detector.matches(in: storage.string, range: all) {
                    guard let url = match.url,
                          storage.attribute(.stCodeBlock, at: match.range.location, effectiveRange: nil) == nil,
                          storage.attribute(.stInlineCode, at: match.range.location, effectiveRange: nil) == nil else { continue }
                    found += rects(match.range).map { (url, $0) }
                }
            }
            return found
        }
    }

    @MainActor
    private static func render(_ note: Note, options: Options, appearance: NSAppearance) -> Data {
        let layout = Layout(note: note, options: options, appearance: appearance)
        defer { layout.window.close() }
        let paper = options.paperSize
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: paper)
        var info: [CFString: Any] = [kCGPDFContextCreator: "Stickler"]
        if !note.title.isEmpty { info[kCGPDFContextTitle] = note.title }
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else { return Data() }
        let background = options.usesNoteColor
            ? (NotePalette.of(note.color).paper.usingColorSpace(.sRGB) ?? .white).cgColor : NSColor.white.cgColor
        let links = layout.links()
        let scale = layout.scale
        let left = margin - gutter * scale

        for page in layout.pages() {
            context.beginPDFPage(nil)
            context.setFillColor(background)
            context.fill(mediaBox)
            let slice = NSRect(x: 0, y: page.lowerBound, width: layout.textView.frame.width, height: page.upperBound - page.lowerBound)
            // The page's top-left corner in the PDF, where the slice's top-left goes.
            let top = paper.height - margin
            if let pdf = CGDataProvider(data: layout.textView.dataWithPDF(inside: slice) as CFData).flatMap(CGPDFDocument.init),
               let sliceDocument = pdf.page(at: 1) {
                context.saveGState()
                context.translateBy(x: left, y: top - slice.height * scale)
                context.scaleBy(x: scale, y: scale)
                context.drawPDFPage(sliceDocument)
                context.restoreGState()
            }
            for (url, rect) in links where rect.midY >= slice.minY && rect.midY < slice.maxY {
                let box = CGRect(x: left + rect.minX * scale, y: top - (rect.maxY - slice.minY) * scale,
                                 width: rect.width * scale, height: rect.height * scale)
                context.setURL(url as CFURL, for: box)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
