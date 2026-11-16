import AppKit

/// Draws list markers. The marker characters ("•", "[ ]", "[x]") stay in the text but are
/// rendered transparent; this draws a crisp bullet or round checkbox in their place.
final class NoteLayoutManager: NSLayoutManager {
    var style = NoteStyle(fontSize: Note.defaultFontSize)

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, storage.length > 0 else { return }
        let charRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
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
            Theme.paper.setStroke()
            check.stroke()
        }
    }
}
