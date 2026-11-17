import AppKit

extension NSAttributedString.Key {
    /// Display-only: a number seen by one or more sums. The value is the sums' colors, `[Int]`.
    static let stNumberHighlight = NSAttributedString.Key("app.stickler.numberHighlight")
    /// Display-only: the answer to a math line, drawn after this character. The value is a `String`.
    static let stMathAnswer = NSAttributedString.Key("app.stickler.mathAnswer")
}

/// The list of widgets offered while `:name` is typed at the start of an empty line.
struct WidgetCompletion: Equatable {
    /// From the start of the line through the caret: what a chosen widget replaces.
    var range: NSRange
    /// What was typed after the colon.
    var query: String
    var matches: [NoteWidget.Kind]
    var selected: Int

    var selectedKind: NoteWidget.Kind { matches[selected] }
}

extension NoteTextView {
    // MARK: Working out what widgets show

    /// Every widget in the note, with its location.
    var widgetAttachments: [(Int, WidgetAttachment)] {
        var found: [(Int, WidgetAttachment)] = []
        ownedStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ownedStorage.length),
                                        options: []) { value, range, _ in
            guard let attachment = value as? WidgetAttachment else { return }
            for i in 0..<range.length { found.append((range.location + i, attachment)) }
        }
        return found
    }

    /// Recomputes sums, word counts and answers, and the highlights on the numbers sums see.
    /// Runs after every edit, since a widget can see the whole note.
    func refreshWidgets() {
        let found = widgetAttachments
        guard !found.isEmpty || hasWidgetDecorations else { return }
        let results = WidgetEngine.evaluate(ns, widgets: found.map {
            WidgetEngine.Widget(location: $0.0, kind: $0.1.block.kind, direction: $0.1.block.direction, color: $0.1.block.color)
        })

        var changed: [Int] = []
        for (location, attachment) in found {
            let block = attachment.block
            let value = results.values[location] ?? ""
            let color = block.kind == .sum ? results.colors[location] : nil
            if block.value != value || block.color != color {
                block.value = value
                block.color = color
                changed.append(location)
            }
        }

        let all = NSRange(location: 0, length: ownedStorage.length)
        isRestyling = true
        ownedStorage.beginEditing()
        ownedStorage.removeAttribute(.stNumberHighlight, range: all)
        ownedStorage.removeAttribute(.stMathAnswer, range: all)
        for highlight in results.highlights {
            ownedStorage.addAttribute(.stNumberHighlight, value: highlight.colors, range: highlight.range)
        }
        for answer in results.answers where answer.location >= 0 && answer.location < ownedStorage.length {
            ownedStorage.addAttribute(.stMathAnswer, value: answer.text, range: NSRange(location: answer.location, length: 1))
        }
        ownedStorage.endEditing()
        isRestyling = false
        hasWidgetDecorations = !found.isEmpty

        // A chip whose value changed may have changed width.
        for location in changed {
            noteLayoutManager.invalidateLayout(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        }
        needsDisplay = true
    }

    // MARK: Keeping widgets on lines of their own

    /// Typing right after a widget starts a new line first; typing right before one (at the
    /// start of its line) pushes it down a line.
    func keepTypingOffWidgetLines() {
        let sel = selectedRange()
        guard isEditable, selectedRanges.count == 1, sel.length == 0 else { return }
        if sel.location > 0, ownedStorage.attribute(.attachment, at: sel.location - 1, effectiveRange: nil) is WidgetAttachment,
           sel.location == ns.length || LineParser.isNewline(ns.character(at: sel.location)) {
            super.insertText("\n", replacementRange: sel)
        } else if sel.location < ns.length,
                  ownedStorage.attribute(.attachment, at: sel.location, effectiveRange: nil) is WidgetAttachment,
                  sel.location == 0 || LineParser.isNewline(ns.character(at: sel.location - 1)) {
            super.insertText("\n", replacementRange: sel)
            setSelectedRange(NSRange(location: sel.location, length: 0))
        }
    }

    /// Backspace at the start of a line that follows a widget selects the widget, rather than
    /// pulling the line up beside it. Returns false when that doesn't apply.
    func selectWidgetBeforeLine() -> Bool {
        let sel = selectedRange()
        guard sel.length == 0, sel.location >= 2, ns.character(at: sel.location - 1) == 0x0A,
              ownedStorage.attribute(.attachment, at: sel.location - 2, effectiveRange: nil) is WidgetAttachment else { return false }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard prefix.start == sel.location, !(prefix.isContentEmpty && prefix.length == 0) else { return false }
        setSelectedRange(NSRange(location: sel.location - 2, length: 1))
        return true
    }

    // MARK: Changing direction

    /// The widget whose direction arrow is under `point` (view coordinates), if there is one.
    func widgetArrow(at point: NSPoint) -> Int? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment,
              let cell = attachment.attachmentCell as? WidgetCell else { return nil }
        let line = rect(forCharacterAt: index)
        let size = noteLayoutManager.attachmentSize(forGlyphAt: glyph)
        let font = WidgetCell.font(at: index, in: noteLayoutManager)
        let chip = NSRect(x: line.minX, y: line.minY, width: size.width, height: line.height)
        guard let arrow = cell.arrowRect(inCell: chip, font: font) else { return nil }
        let target = NSRect(x: arrow.minX - 4, y: line.minY, width: chip.maxX - arrow.minX + 4, height: line.height)
        return target.contains(point) ? index : nil
    }

    /// Points the widget at `index` the other way, as one undoable step.
    func toggleWidgetDirection(at index: Int) {
        guard isEditable, index < ownedStorage.length,
              let old = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment,
              old.block.kind.hasDirection else { return }
        let block = old.block.duplicate()
        block.direction = block.direction.flipped
        let range = NSRange(location: index, length: 1)
        let selection = selectedRange()
        let attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: index, effectiveRange: nil))
        let replacement = WidgetAttachment.string(for: block, attributes: attrs)
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        undoManager?.setActionName(block.direction == .up ? "Look Up" : "Look Down")
        breakUndoCoalescing()
        setSelectedRange(selection)
    }

    // MARK: Making widgets

    /// What would be offered for the text at the caret: a line holding only `:` and letters,
    /// with the caret at its end, outside code.
    func widgetCompletionCandidate() -> WidgetCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, sel.length == 0 else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard prefix.marker == nil, sel.location == prefix.contentEnd, !prefix.isContentEmpty, !isInCodeBlock(prefix) else { return nil }
        let content = ns.substring(with: prefix.contentRange)
        guard content.hasPrefix(":") else { return nil }
        let query = String(content.dropFirst())
        guard query.allSatisfy({ $0.isLetter }) else { return nil }
        let matches = NoteWidget.Kind.allCases.filter { $0.name.hasPrefix(query.lowercased()) }
        guard !matches.isEmpty else { return nil }
        return WidgetCompletion(range: NSRange(location: prefix.start, length: prefix.contentEnd - prefix.start),
                                query: query, matches: matches, selected: 0)
    }

    /// Shows, updates or hides the list of widgets to match the text at the caret.
    func updateWidgetCompletion() {
        var next = widgetCompletionCandidate()
        if let dismissed = dismissedWidgetCompletion {
            if let candidate = next, candidate.range == dismissed.range, candidate.query == dismissed.query {
                next = nil
            } else {
                dismissedWidgetCompletion = nil
            }
        }
        // Keep the highlighted row while it still matches.
        if let current = widgetCompletion, var candidate = next,
           let kept = candidate.matches.firstIndex(of: current.selectedKind) {
            candidate.selected = kept
            next = candidate
        }
        guard next != widgetCompletion else { return }
        widgetCompletion = next
        Self.presentWidgetMenu(self, next)
    }

    /// Shows the list of widgets. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentWidgetMenu: (NoteTextView, WidgetCompletion?) -> Void = { view, completion in
        WidgetMenu.update(for: view, completion: completion)
    }

    /// Handles a key while the list of widgets is showing. Returns false to handle it normally.
    func handleWidgetMenuCommand(_ selector: Selector) -> Bool {
        guard var completion = widgetCompletion else { return false }
        switch selector {
        case #selector(moveDown(_:)):
            completion.selected = (completion.selected + 1) % completion.matches.count
        case #selector(moveUp(_:)):
            completion.selected = (completion.selected + completion.matches.count - 1) % completion.matches.count
        case #selector(insertNewline(_:)), #selector(insertTab(_:)), #selector(insertLineBreak(_:)):
            insertWidget(completion.selectedKind, replacing: completion.range)
            return true
        case #selector(cancelOperation(_:)), #selector(complete(_:)):
            dismissedWidgetCompletion = completion
            widgetCompletion = nil
            Self.presentWidgetMenu(self, nil)
            return true
        default:
            return false
        }
        widgetCompletion = completion
        Self.presentWidgetMenu(self, completion)
        return true
    }

    /// Typing a space right after a widget's whole name (`:sum `) makes the widget.
    func completeWidget(onTyping typed: String) -> Bool {
        guard typed == " ", let candidate = widgetCompletionCandidate(),
              let kind = NoteWidget.Kind(rawValue: candidate.query.lowercased()) else { return false }
        insertWidget(kind, replacing: candidate.range)
        return true
    }

    /// Replaces `range` (a line's text) with a widget, and leaves the caret on an empty line
    /// below it.
    func insertWidget(_ kind: NoteWidget.Kind, replacing range: NSRange) {
        widgetCompletion = nil
        dismissedWidgetCompletion = nil
        Self.presentWidgetMenu(self, nil)
        var attrs = attributesForInsertion(at: range)
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        let out = WidgetAttachment.string(for: WidgetBlock(kind: kind), attributes: attrs)
        let end = NSMaxRange(range)
        let nextLine = end < ns.length ? LineParser.parse(ns, paragraphContaining: end + 1) : nil
        let reuseNextLine = end < ns.length && nextLine.map { $0.start == end + 1 && $0.paragraphRange.length <= 1 && $0.isContentEmpty } == true
        if !reuseNextLine { out.append(NSAttributedString(string: "\n", attributes: attrs)) }
        asSeparateUndoStep {
            guard shouldChangeText(in: range, replacementString: out.string) else { return }
            ownedStorage.replaceCharacters(in: range, with: out)
            didChangeText()
            undoManager?.setActionName("Insert Widget")
        }
        setSelectedRange(NSRange(location: range.location + 2, length: 0))
        scrollRangeToVisible(selectedRange())
    }
}

// MARK: - The list of widgets

/// A small popover under the caret listing the widgets that match what's been typed. It never
/// takes the keyboard: the note keeps typing, and arrow keys, Return, Tab and Escape are
/// passed to it by the note.
final class WidgetMenu: NSViewController {
    private static var shown: (popover: NSPopover, menu: WidgetMenu, view: NoteTextView)?

    private var completion: WidgetCompletion
    private weak var textView: NoteTextView?
    private let stack = NSStackView()

    init(completion: WidgetCompletion, textView: NoteTextView) {
        self.completion = completion
        self.textView = textView
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func update(for view: NoteTextView, completion: WidgetCompletion?) {
        guard let completion, view.window != nil else {
            if let shown, shown.view === view {
                shown.popover.close()
                Self.shown = nil
            }
            return
        }
        let anchor = view.rect(forCharacterAt: max(completion.range.location, NSMaxRange(completion.range) - 1))
        // Moving the highlight redraws the list in place; a different list gets a popover of its own size.
        if let shown, shown.view === view, shown.menu.completion.matches == completion.matches {
            shown.menu.completion = completion
            shown.menu.reload()
            shown.popover.positioningRect = anchor
            return
        }
        shown?.popover.close()
        let menu = WidgetMenu(completion: completion, textView: view)
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.contentViewController = menu
        popover.show(relativeTo: anchor, of: view, preferredEdge: .maxY)
        shown = (popover, menu, view)
    }

    override func loadView() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        view = stack
        reload()
    }

    func reload() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rows = completion.matches.enumerated().map { i, kind in
            WidgetMenuRow(kind: kind, selected: i == completion.selected) { [weak self] in self?.choose(kind) }
        }
        // Sized from the rows: the popover pins its view's frame, so the stack can't report a
        // smaller size by itself when the list gets shorter.
        let width = ceil(rows.map(\.fittingSize.width).max() ?? 0)
        var height = stack.edgeInsets.top + stack.edgeInsets.bottom + stack.spacing * CGFloat(max(0, rows.count - 1))
        for row in rows {
            height += row.fittingSize.height
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        let size = NSSize(width: width + stack.edgeInsets.left + stack.edgeInsets.right, height: ceil(height))
        preferredContentSize = size
        view.setFrameSize(size)
    }

    private func choose(_ kind: NoteWidget.Kind) {
        guard let textView, let completion = textView.widgetCompletion else { return }
        textView.window?.makeKey()
        textView.window?.makeFirstResponder(textView)
        textView.insertWidget(kind, replacing: completion.range)
    }
}

/// One widget in the list: its name and what it does.
private final class WidgetMenuRow: NSView {
    private let onChoose: () -> Void
    private let selected: Bool

    init(kind: NoteWidget.Kind, selected: Bool, onChoose: @escaping () -> Void) {
        self.onChoose = onChoose
        self.selected = selected
        super.init(frame: .zero)
        let name = NSTextField(labelWithString: ":" + kind.name)
        name.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        let summary = NSTextField(labelWithString: kind.summary)
        summary.font = .systemFont(ofSize: 12)
        summary.textColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
        name.textColor = selected ? .alternateSelectedControlTextColor : .labelColor
        let row = NSStackView(views: [name, summary])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        name.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        guard selected else { return }
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onChoose() }
}
