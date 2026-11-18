import AppKit

/// Draws list markers. The marker characters ("•", "[ ]", "[x]") stay in the text but their
/// glyphs are never drawn; this draws a crisp bullet or round checkbox in their place.
final class NoteLayoutManager: NSLayoutManager {
    var style = NoteStyle(fontSize: Note.defaultFontSize)
    var palette = NotePalette.of(.yellow)

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard let storage = textStorage, storage.length > 0 else {
            return super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        }
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)

        // Draw everything except marker glyphs. Skipping them (rather than relying on a clear
        // text color) keeps selection and find highlighting from revealing "[ ]" or "•".
        var cursor = glyphsToShow.location
        storage.enumerateAttribute(.stMarker, in: charRange, options: []) { value, range, _ in
            guard value != nil else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            if glyphs.location > cursor {
                super.drawGlyphs(forGlyphRange: NSRange(location: cursor, length: glyphs.location - cursor), at: origin)
            }
            cursor = max(cursor, NSMaxRange(glyphs))
        }
        if cursor < NSMaxRange(glyphsToShow) {
            super.drawGlyphs(forGlyphRange: NSRange(location: cursor, length: NSMaxRange(glyphsToShow) - cursor), at: origin)
        }
        drawMathAnswers(in: charRange, at: origin)

        var drawn = Set<Int>()
        storage.enumerateAttribute(.stMarker, in: charRange, options: []) { value, range, _ in
            guard let raw = value as? Int, let marker = Marker(rawValue: raw & 0xF) else { return }
            var full = NSRange()
            _ = storage.attribute(.stMarker, at: range.location, longestEffectiveRange: &full,
                                  in: NSRange(location: 0, length: storage.length))
            guard drawn.insert(full.location).inserted,
                  let rect = markerRect(forCharacterAt: full.location) else { return }
            draw(marker, indent: raw >> 4, in: rect.offsetBy(dx: origin.x, dy: origin.y))
        }
    }

    /// Code backgrounds go down first, so the selection highlight is drawn over them.
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        if let storage = textStorage, storage.length > 0, let container = textContainers.first {
            let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
            let all = NSRange(location: 0, length: storage.length)
            let lineSpacing = style.lineSpacing
            palette.codeBackground.setFill()

            var blocksDrawn = Set<Int>()
            storage.enumerateAttribute(.stCodeBlock, in: charRange, options: []) { value, range, _ in
                guard value != nil else { return }
                var block = NSRange()
                _ = storage.attribute(.stCodeBlock, at: range.location, longestEffectiveRange: &block, in: all)
                guard blocksDrawn.insert(block.location).inserted else { return }
                let glyphs = glyphRange(forCharacterRange: block, actualCharacterRange: nil)
                var rect = NSRect.null
                enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, _, _ in rect = rect.union(line) }
                guard !rect.isNull else { return }
                // The text view clips to the container, so the panel stays inside it and the
                // code is padded in from its edges by the paragraph style instead.
                rect.size.height -= lineSpacing / 2 + style.paragraphSpacing
                let box = rect.insetBy(dx: 0, dy: -2).offsetBy(dx: origin.x, dy: origin.y)
                NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            }

            drawNumberHighlights(in: charRange, container: container, at: origin)
            drawThreadLines(in: charRange, container: container, at: origin)

            storage.enumerateAttribute(.stInlineCode, in: charRange, options: []) { value, range, _ in
                guard value != nil else { return }
                var span = NSRange()
                _ = storage.attribute(.stInlineCode, at: range.location, longestEffectiveRange: &span, in: all)
                let glyphs = glyphRange(forCharacterRange: span, actualCharacterRange: nil)
                // The paragraph's last line also carries the space below the paragraph…
                let paragraph = (storage.string as NSString).paragraphRange(for: span)
                let lastLine = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: NSMaxRange(paragraph) - 1),
                                                effectiveRange: nil)
                let firstLine = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: paragraph.location), effectiveRange: nil)
                let paragraphStyle = storage.attribute(.paragraphStyle, at: span.location, effectiveRange: nil) as? NSParagraphStyle
                let after = paragraphStyle?.paragraphSpacing ?? 0
                // And its first line, the space above it (headings).
                let before = paragraphStyle?.paragraphSpacingBefore ?? 0
                enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                        in: container) { rect, _ in
                    var r = rect
                    r.size.height -= lineSpacing
                    if rect.maxY >= lastLine.maxY - 0.5 { r.size.height -= after }
                    if before > 0, rect.minY <= firstLine.minY + 0.5 {
                        r.origin.y += before
                        r.size.height -= before
                    }
                    let box = r.insetBy(dx: -2, dy: 0).offsetBy(dx: origin.x, dy: origin.y)
                    NSBezierPath(roundedRect: box, xRadius: 3.5, yRadius: 3.5).fill()
                }
            }
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    /// How many thread lines the paragraph at `range` gets: one per indent level, if it's an
    /// indented, non-blank plain paragraph (not a list item, heading or code) that comes
    /// straight after another, non-blank paragraph. Zero otherwise.
    func threadDepth(ofParagraph range: NSRange) -> Int {
        guard let storage = textStorage, range.location > 0, range.length > 0 else { return 0 }
        let ns = storage.string as NSString
        let prefix = LineParser.parse(ns, paragraphRange: range)
        // A blank line, even one holding only tabs, ends the thread.
        let own = ns.substring(with: prefix.contentRange).trimmingCharacters(in: .whitespaces)
        guard prefix.indent > 0, prefix.marker == nil, !own.isEmpty,
              storage.attribute(.stCodeBlock, at: range.location, effectiveRange: nil) == nil,
              HeadingParser.level(ns, prefix) == 0 else { return 0 }
        let previous = ns.paragraphRange(for: NSRange(location: range.location - 1, length: 0))
        let text = ns.substring(with: previous).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? 0 : prefix.indent
    }

    /// Faint vertical lines to the left of indented plain paragraphs, one per level, joined
    /// up between consecutive paragraphs, like the threads of a forum's comments.
    private func drawThreadLines(in charRange: NSRange, container: NSTextContainer, at origin: NSPoint) {
        guard let storage = textStorage else { return }
        let ns = storage.string as NSString
        let width: CGFloat = 1.5
        var location = ns.paragraphRange(for: NSRange(location: charRange.location, length: 0)).location
        let end = NSMaxRange(charRange)
        var any = false
        while location < ns.length, location <= end {
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            defer { location = NSMaxRange(paragraph) }
            let depth = threadDepth(ofParagraph: paragraph)
            guard depth > 0 else { continue }
            let glyphs = glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
            guard glyphs.length > 0 else { continue }
            let first = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            // Joined to the next paragraph's lines at the levels it has too; otherwise stopping
            // at the text rather than running on through the space below it.
            let nextDepth = NSMaxRange(paragraph) < ns.length
                ? threadDepth(ofParagraph: ns.paragraphRange(for: NSRange(location: NSMaxRange(paragraph), length: 0))) : 0
            // The bottom of the last line's text.
            let textBottom = last.minY + self.location(forGlyphAt: NSMaxRange(glyphs) - 1).y - self.style.regular.descender
            if !any { Theme.threadLine.setFill(); any = true }
            for level in 1...depth {
                let x = first.minX + container.lineFragmentPadding + (CGFloat(level) - 0.5) * self.style.indentWidth
                let bottom = level <= nextDepth ? last.maxY : textBottom
                NSRect(x: (x - width / 2).rounded(), y: first.minY, width: width, height: bottom - first.minY)
                    .offsetBy(dx: origin.x, dy: origin.y).fill()
            }
        }
    }

    /// Numbers seen by sums: a rounded patch in the sum's color, or a left-to-right blend of
    /// the colors of every sum that saw it.
    private func drawNumberHighlights(in charRange: NSRange, container: NSTextContainer, at origin: NSPoint) {
        guard let storage = textStorage else { return }
        storage.enumerateAttribute(.stNumberHighlight, in: charRange, options: []) { value, range, _ in
            guard let colors = value as? [Int], !colors.isEmpty else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                    in: container) { rect, _ in
                // Only around the text itself, not the space below the line.
                let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? self.style.regular
                let top = self.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil).minY
                    + self.location(forGlyphAt: glyphs.location).y - font.ascender
                let box = NSRect(x: rect.minX - 2, y: top - 1, width: rect.width + 4, height: font.ascender - font.descender + 2)
                    .offsetBy(dx: origin.x, dy: origin.y)
                let path = NSBezierPath(roundedRect: box, xRadius: 3.5, yRadius: 3.5)
                if colors.count == 1 {
                    WidgetColors.highlight(colors[0]).setFill()
                    path.fill()
                } else {
                    NSGradient(colors: colors.map(WidgetColors.highlight))?.draw(in: path, angle: 0)
                }
            }
        }
    }

    /// The math answer the note has selected, if any.
    var selectedAnswer: Int?

    /// How the answer drawn after the character at `location` is laid out, in container coordinates.
    func mathAnswerLayout(at location: Int) -> (rect: NSRect, text: String, attributes: [NSAttributedString.Key: Any])? {
        guard let storage = textStorage, location < storage.length, let container = textContainers.first,
              let answer = storage.attribute(.stMathAnswer, at: location, effectiveRange: nil) as? String else { return nil }
        let glyph = glyphIndexForCharacter(at: location)
        guard glyph < numberOfGlyphs else { return nil }
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let glyphRect = boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        let font = storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont ?? style.regular
        let baseline = line.minY + self.location(forGlyphAt: glyph).y
        let ns = storage.string as NSString
        let gap = ns.character(at: location) == 0x20 ? 0 : (" " as NSString).size(withAttributes: [.font: font]).width
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), .foregroundColor: Theme.mathAnswer,
        ]
        let size = (answer as NSString).size(withAttributes: attrs)
        let rect = NSRect(x: glyphRect.maxX + gap, y: baseline - font.ascender, width: ceil(size.width), height: ceil(size.height))
        return (rect, answer, attrs)
    }

    /// Answers to math lines, drawn just after the line's last character. A selected answer
    /// sits on the selection color.
    private func drawMathAnswers(in charRange: NSRange, at origin: NSPoint) {
        guard let storage = textStorage else { return }
        storage.enumerateAttribute(.stMathAnswer, in: charRange, options: []) { value, range, _ in
            guard value != nil, let layout = mathAnswerLayout(at: range.location) else { return }
            let rect = layout.rect.offsetBy(dx: origin.x, dy: origin.y)
            if range.location == selectedAnswer {
                let view = firstTextView
                let focused = view?.window?.isKeyWindow == true && view?.window?.firstResponder === view
                (focused ? NSColor.selectedTextBackgroundColor : NSColor.unemphasizedSelectedTextBackgroundColor).setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -1), xRadius: 4, yRadius: 4).fill()
            }
            (layout.text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: layout.attributes)
        }
    }

    /// An image selected on its own is outlined by its cell instead of highlighted.
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        if charRange.length == 1, let storage = textStorage, charRange.location < storage.length,
           storage.attribute(.attachment, at: charRange.location, effectiveRange: nil) is ImageAttachment {
            return
        }
        super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
    }

    /// The marker's drawing box in text-container coordinates.
    func markerRect(forCharacterAt charIndex: Int) -> NSRect? {
        let glyphIndex = glyphIndexForCharacter(at: charIndex)
        guard glyphIndex < numberOfGlyphs else { return nil }
        let line = lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: true)
        guard !line.isEmpty else { return nil }
        let glyph = location(forGlyphAt: glyphIndex)
        let d = style.checkboxDiameter
        let centerY = line.minY + glyph.y - style.regular.capHeight / 2
        return NSRect(x: line.minX + glyph.x, y: (centerY - d / 2).rounded(), width: d, height: d)
    }

    private func draw(_ marker: Marker, indent: Int, in box: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let d = box.width
        switch marker {
        case .bullet:
            let b = style.bulletDiameter
            let dot = NSRect(x: box.midX - b / 2, y: box.midY - b / 2, width: b, height: b)
            if indent % 2 == 0 {
                Theme.bullet.setFill()
                NSBezierPath(ovalIn: dot).fill()
            } else {
                Theme.bullet.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.6, dy: 0.6))
                ring.lineWidth = 1.2
                ring.stroke()
            }
        case .unchecked:
            let lineWidth = max(1.1, d / 13)
            let circle = NSBezierPath(ovalIn: box.insetBy(dx: lineWidth / 2, dy: lineWidth / 2))
            circle.lineWidth = lineWidth
            Theme.checkboxStroke.setStroke()
            circle.stroke()
        case .checked:
            Theme.checkboxFill.setFill()
            NSBezierPath(ovalIn: box).fill()
            let check = NSBezierPath()
            check.move(to: NSPoint(x: box.minX + d * 0.28, y: box.minY + d * 0.52))
            check.line(to: NSPoint(x: box.minX + d * 0.44, y: box.minY + d * 0.67))
            check.line(to: NSPoint(x: box.minX + d * 0.73, y: box.minY + d * 0.35))
            check.lineWidth = max(1.4, d / 9)
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            palette.paper.setStroke()
            check.stroke()
        }
    }
}
