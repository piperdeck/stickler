import AppKit

extension NSAttributedString.Key {
    /// Display-only: a number seen by one or more sums. The value is where the sums are, `[Int]`.
    static let stNumberHighlight = NSAttributedString.Key("app.stickler.numberHighlight")
    /// Display-only: the answer to a math line, drawn after this character. The value is a `String`.
    static let stMathAnswer = NSAttributedString.Key("app.stickler.mathAnswer")
    /// On the character before a math answer (its `=`): the room kept after it for the answer,
    /// made with kerning so lines wrap around the answer, and the `=` wraps along with it.
    static let stMathAnswerRoom = NSAttributedString.Key("app.stickler.mathAnswerRoom")
}

/// What can be made by typing `:name` at the start of an empty line: a widget, or a table.
/// (Date stamps can be typed in the middle of a line too.)
enum NoteMacro: Equatable {
    case widget(NoteWidget.Kind)
    case table
    case stamp(NoteStamp.Kind)

    /// A table comes before a table of contents, so `:t` still offers it first.
    static let builtIn: [NoteMacro] = NoteWidget.Kind.allCases.filter { $0 != .toc }.map { .widget($0) } + [.table, .widget(.toc)]
        + NoteStamp.Kind.allCases.map { .stamp($0) }
    static var all: [NoteMacro] { builtIn }

    /// The macro typed as `name` (after the colon): by its own name or one of its aliases.
    static func named(_ name: String) -> NoteMacro? {
        let name = name.lowercased()
        let own = Settings.shared.widgetName(forAlias: name) ?? name
        return builtIn.first { $0.name == own }
    }

    /// What it's offered as for a typed `query`: its name if that matches, otherwise the first
    /// alias that does. Nil when neither does.
    func offeredName(for query: String) -> String? {
        let query = query.lowercased()
        if name.hasPrefix(query) { return name }
        return (Settings.shared.widgetAliases[name] ?? []).first { $0.hasPrefix(query) }
    }

    /// What it's typed as, after the colon.
    var name: String {
        switch self {
        case .widget(let kind): return kind.name
        case .table: return "table"
        case .stamp(let kind): return kind.name
        }
    }

    /// Shown beside the name in the list.
    var summary: String {
        switch self {
        case .widget(let kind): return kind.summary
        case .table: return "A grid of cells, like a small spreadsheet"
        case .stamp(let kind): return kind.summary
        }
    }
}

/// The list of widgets (and tables) offered while `:name` is typed at the start of an empty line.
struct WidgetCompletion: Equatable {
    /// From the start of the line through the caret: what a chosen widget replaces.
    var range: NSRange
    /// What was typed after the colon.
    var query: String
    var matches: [NoteMacro]
    var selected: Int

    var selectedMacro: NoteMacro { matches[selected] }
}

/// The variables offered while a name is typed in a math area.
struct VariableCompletion: Equatable {
    /// The part of the name typed so far: what a chosen variable replaces.
    var range: NSRange
    var query: String
    var matches: [WidgetEngine.Variable]
    var selected: Int

    var selectedVariable: WidgetEngine.Variable { matches[selected] }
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
        if selectedAnswer != nil { selectedAnswer = nil }
        let results = WidgetEngine.evaluate(ns, widgets: found.map {
            WidgetEngine.Widget(location: $0.0, kind: $0.1.block.kind, direction: $0.1.block.direction,
                                count: $0.1.block.count, math: $0.1.block.math, sum: $0.1.block.sum)
        }, tables: Dictionary(tableAttachments.map { ($0.0, $0.1.block.content.cells) },
                              uniquingKeysWith: { a, _ in a }))

        var changed: [Int] = []
        for (location, attachment) in found {
            let block = attachment.block
            let value = block.kind == .paste ? pasteStatus(at: location, block: block) : results.values[location] ?? ""
            if block.value != value {
                block.value = value
                changed.append(location)
            }
        }
        // Tables of contents list the headings, and know which one they're under.
        let tocs = found.filter { $0.1.block.kind == .toc }
        if !tocs.isEmpty {
            let entries = HeadingLinks.headings(in: ownedStorage).map {
                WidgetBlock.TOCEntry(level: $0.level, text: $0.text, location: $0.location)
            }
            for (location, attachment) in tocs {
                let block = attachment.block
                let current = entries.lastIndex { $0.location < location }
                guard block.toc != entries || block.tocCurrent != current else { continue }
                block.toc = entries
                block.tocCurrent = current
                changed.append(location)
            }
        }

        let all = NSRange(location: 0, length: ownedStorage.length)
        isRestyling = true
        ownedStorage.beginEditing()
        ownedStorage.removeAttribute(.stNumberHighlight, range: all)
        ownedStorage.removeAttribute(.stMathAnswer, range: all)
        ownedStorage.enumerateAttribute(.stMathAnswerRoom, in: all, options: []) { value, range, _ in
            guard value != nil else { return }
            ownedStorage.removeAttribute(.kern, range: range)
            ownedStorage.removeAttribute(.stMathAnswerRoom, range: range)
        }
        ownedStorage.removeAttribute(.stMathTerm, range: all)
        for term in results.terms where NSMaxRange(term.range) <= ownedStorage.length {
            ownedStorage.addAttribute(.stMathTerm, value: term.isPlaceholder, range: term.range)
        }
        for highlight in results.highlights {
            ownedStorage.addAttribute(.stNumberHighlight, value: highlight.sums, range: highlight.range)
        }
        for answer in results.answers where answer.location >= 0 && answer.location < ownedStorage.length {
            ownedStorage.addAttribute(.stMathAnswer, value: answer.text, range: NSRange(location: answer.location, length: 1))
            if let (location, room) = answerRoom(for: answer) {
                ownedStorage.addAttributes([.kern: room, .stMathAnswerRoom: room], range: NSRange(location: location, length: 1))
            }
        }
        ownedStorage.endEditing()
        isRestyling = false
        hasWidgetDecorations = !found.isEmpty
        widgetResults = results
        noteLayoutManager.answerSums = results.answerSums
        // The hovered sum may have moved.
        noteLayoutManager.hoveredSum = hoveredSum.flatMap { sum in found.first { $0.1.block === sum }?.0 }
        updateSystemMathCompletion()
        updateClipboardWatch()

        // A chip whose value changed may have changed width.
        for location in changed {
            noteLayoutManager.invalidateLayout(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        }
        needsDisplay = true
    }

    /// Where the room for `answer` goes (the line's last character that isn't a space, its
    /// `=`), and how wide it is: a space and the answer.
    func answerRoom(for answer: WidgetEngine.Answer) -> (Int, CGFloat)? {
        let para = ns.paragraphRange(for: NSRange(location: answer.location, length: 0))
        var location = answer.location
        while location > para.location, ns.character(at: location) == 0x20 || ns.character(at: location) == 0x09 { location -= 1 }
        guard ns.character(at: location) != 0x20 else { return nil }
        let font = ownedStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont ?? style.regular
        return (location, NoteLayoutManager.answerWidth(answer.text, font: font))
    }

    // MARK: Keeping widgets on lines of their own

    /// Whether the character at `index` is a widget or a table, which keep to lines of their own.
    func isLineBlock(at index: Int) -> Bool {
        guard index >= 0, index < ownedStorage.length else { return false }
        let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil)
        return attachment is WidgetAttachment || attachment is TableAttachment
    }

    /// Typing right after a widget starts a new line first; typing right before one (at the
    /// start of its line) pushes it down a line.
    func keepTypingOffWidgetLines() {
        let sel = selectedRange()
        guard isEditable, selectedRanges.count == 1, sel.length == 0 else { return }
        if sel.location > 0, isLineBlock(at: sel.location - 1),
           sel.location == ns.length || LineParser.isNewline(ns.character(at: sel.location)) {
            super.insertText("\n", replacementRange: sel)
        } else if sel.location < ns.length,
                  isLineBlock(at: sel.location),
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
              isLineBlock(at: sel.location - 2) else { return false }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard prefix.start == sel.location, !(prefix.isContentEmpty && prefix.length == 0) else { return false }
        setSelectedRange(NSRange(location: sel.location - 2, length: 1))
        return true
    }

    /// Where the variable whose name is selected on the line that sets it appears in its math
    /// area: that name, then every other place it's set or used, in order. Nil unless exactly
    /// the name of a variable being set is selected.
    func variableAppearances(of selection: NSRange) -> [NSRange]? {
        guard selection.length > 0, NSMaxRange(selection) <= ns.length else { return nil }
        let para = ns.paragraphRange(for: NSRange(location: selection.location, length: 0))
        guard let variable = widgetResults.variables.first(where: { $0.line == para.location }),
              setNameRange(inParagraph: para).map({ $0 == selection }) == true else { return nil }
        let key = variable.key
        // Every variable in the area, so a longer name (`unit price`) isn't taken for a shorter one.
        var known: [String: Double] = [:]
        for v in widgetResults.variables where v.area == variable.area { known[v.key] = v.value }
        var found: [NSRange] = []
        var loc = variable.area.location
        while loc < NSMaxRange(variable.area) {
            let line = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            guard line.length > 0 else { break }
            loc = NSMaxRange(line)
            let prefix = LineParser.parse(ns, paragraphRange: line)
            var expression = prefix.contentRange
            if let name = setNameRange(inParagraph: line) {
                if MathExpression.variableName(ns.substring(with: name)) == key { found.append(name) }
                expression = NSRange(location: NSMaxRange(name), length: prefix.contentEnd - NSMaxRange(name))
            }
            for term in MathExpression.termRanges(in: ns.substring(with: expression), variables: known) {
                let range = NSRange(location: expression.location + term.location, length: term.length)
                if MathExpression.variableName(ns.substring(with: range)) == key { found.append(range) }
            }
        }
        return found.count > 1 ? found : nil
    }

    /// The name before the `=` on a line of the form `name = …`, without the spaces around it.
    private func setNameRange(inParagraph para: NSRange) -> NSRange? {
        let prefix = LineParser.parse(ns, paragraphRange: para)
        let equals = ns.range(of: "=", options: .literal, range: prefix.contentRange)
        guard equals.location != NSNotFound else { return nil }
        var start = prefix.contentStart, end = equals.location
        // A heading's marks aren't part of the name.
        if let marks = HeadingParser.marksRange(ns, prefix) { start = max(start, NSMaxRange(marks)) }
        while start < end, ns.character(at: start) == 0x20 || ns.character(at: start) == 0x09 { start += 1 }
        while end > start, ns.character(at: end - 1) == 0x20 || ns.character(at: end - 1) == 0x09 { end -= 1 }
        let range = NSRange(location: start, length: end - start)
        return range.length > 0 && MathExpression.variableName(ns.substring(with: range)) != nil ? range : nil
    }

    /// Selecting a variable's name on the line that sets it selects it everywhere else in its
    /// math area too, with a cursor at each, so it can be renamed in one go.
    func selectVariableEverywhere() {
        guard isEditable, !hasExtraCursors, selectedRanges.count == 1,
              let found = variableAppearances(of: selectedRange()) else { return }
        let primary = found.firstIndex(of: selectedRange()) ?? 0
        setCursors(found.map { TextCursor($0) }, primary: primary)
    }

    /// Highlights the numbers the sum chip `hit` adds up, while the pointer is on it.
    func setHoveredSum(_ hit: (index: Int, block: WidgetBlock, rect: NSRect)?) {
        guard hit?.block !== hoveredSum || noteLayoutManager.hoveredSum != hit?.index else { return }
        hoveredSum = hit?.block
        noteLayoutManager.hoveredSum = hit?.index
        needsDisplay = true
        // Numbers in tables are highlighted by their tables.
        for (_, attachment) in tableAttachments { tableView(for: attachment.block)?.needsDisplay = true }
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

    /// The widget chip under `point` (view coordinates), with the chip's rect, if there is one.
    func widgetChip(at point: NSPoint) -> (index: Int, block: WidgetBlock, rect: NSRect)? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment
        else { return nil }
        let line = rect(forCharacterAt: index)
        let size = noteLayoutManager.attachmentSize(forGlyphAt: glyph)
        let chip = NSRect(x: line.minX, y: line.minY, width: size.width, height: line.height)
        return chip.contains(point) ? (index, attachment.block, chip) : nil
    }

    /// Where the `:toc` at `index` is drawn, in view coordinates. (An attachment glyph's
    /// location is its cell's bottom left corner, already moved off the baseline.)
    func tocFrame(at index: Int) -> NSRect? {
        guard index < ownedStorage.length, let container = textContainer,
              let cell = (ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment)?
                .attachmentCell as? WidgetCell, cell.block.kind == .toc else { return nil }
        let glyph = noteLayoutManager.glyphIndexForCharacter(at: index)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let fragment = noteLayoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let origin = noteLayoutManager.location(forGlyphAt: glyph)
        let frame = cell.cellFrame(for: container, proposedLineFragment: fragment, glyphPosition: origin, characterIndex: index)
        let bottom = fragment.minY + origin.y
        return NSRect(x: fragment.minX + origin.x + textContainerOrigin.x, y: bottom - frame.height + textContainerOrigin.y,
                      width: frame.width, height: frame.height)
    }

    /// The heading whose row of a `:toc` is under `point` (view coordinates): where its paragraph starts.
    func tocHeading(at point: NSPoint) -> Int? {
        guard let hit = widgetChip(at: point), hit.block.kind == .toc, let frame = tocFrame(at: hit.index),
              let cell = (ownedStorage.attribute(.attachment, at: hit.index, effectiveRange: nil) as? WidgetAttachment)?
                .attachmentCell as? WidgetCell,
              let row = cell.tocRow(at: point, inCell: frame, font: WidgetCell.font(at: hit.index, in: noteLayoutManager),
                                    flipped: isFlipped) else { return nil }
        return hit.block.toc[row].location
    }

    /// Clicking a heading in a `:toc` goes to it.
    func followTOC(at point: NSPoint) -> Bool {
        guard let location = tocHeading(at: point) else { return false }
        window?.makeFirstResponder(self)
        revealHeading(at: location)
        return true
    }

    /// The `:wc`, `:math` or `:paste` chip under `point` (but not its arrow), which opens its options when clicked.
    func optionsChip(at point: NSPoint) -> (index: Int, kind: NoteWidget.Kind, rect: NSRect)? {
        guard isEditable, widgetArrow(at: point) == nil, let hit = widgetChip(at: point),
              [.wc, .math, .paste, .sum].contains(hit.block.kind) else { return nil }
        return (hit.index, hit.block.kind, hit.rect)
    }

    /// The `:wc` chip under `point` (but not its arrow).
    func countChip(at point: NSPoint) -> (index: Int, rect: NSRect)? {
        optionsChip(at: point).flatMap { $0.kind == .wc ? ($0.index, $0.rect) : nil }
    }

    /// Opens the options of the `:wc` or `:math` chip at `index`.
    func showWidgetOptions(at index: Int, rect: NSRect) {
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment
        else { return }
        switch attachment.block.kind {
        case .wc: showCountOptions(at: index, rect: rect)
        case .math:
            Self.presentMathOptions(self, attachment.block.math, rect) { [weak self] options in
                self?.setMathOptions(options, forWidgetAt: index)
            }
        case .paste: showPasteOptions(at: index, rect: rect)
        case .sum:
            Self.presentSumOptions(self, attachment.block.sum, rect) { [weak self] options in
                self?.setSumOptions(options, forWidgetAt: index)
            }
        default: break
        }
    }

    /// Shows the sum options popover. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentSumOptions: (NoteTextView, NoteWidget.SumOptions, NSRect,
                                                       @escaping (NoteWidget.SumOptions) -> Void) -> Void = { view, options, rect, change in
        SumOptionsEditor.show(options, relativeTo: rect, of: view, onChange: change)
    }

    /// Changes what the `:sum` at `index` adds up, as one undoable step.
    func setSumOptions(_ options: NoteWidget.SumOptions, forWidgetAt index: Int) {
        replaceWidget(at: index, actionName: "Change Sum") { block in
            guard block.kind == .sum, block.sum != options else { return false }
            block.sum = options
            return true
        }
    }

    /// Shows the math options popover. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentMathOptions: (NoteTextView, NoteWidget.MathOptions, NSRect,
                                                        @escaping (NoteWidget.MathOptions) -> Void) -> Void = { view, options, rect, change in
        MathOptionsEditor.show(options, relativeTo: rect, of: view, onChange: change)
    }

    /// Changes how the `:math` at `index` shows answers, as one undoable step.
    func setMathOptions(_ options: NoteWidget.MathOptions, forWidgetAt index: Int) {
        replaceWidget(at: index, actionName: "Change Math") { block in
            guard block.kind == .math, block.math != options else { return false }
            block.math = options
            return true
        }
    }

    /// Shows what the `:wc` at `index` counts, for changing.
    func showCountOptions(at index: Int, rect: NSRect) {
        guard let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment
        else { return }
        Self.presentCountOptions(self, attachment.block.count, rect) { [weak self] options in
            self?.setCountOptions(options, forWidgetAt: index)
        }
    }

    /// Shows the count options popover. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentCountOptions: (NoteTextView, NoteWidget.CountOptions, NSRect,
                                                         @escaping (NoteWidget.CountOptions) -> Void) -> Void = { view, options, rect, change in
        CountOptionsEditor.show(options, relativeTo: rect, of: view, onChange: change)
    }

    /// Changes what the `:wc` at `index` counts, as one undoable step.
    func setCountOptions(_ options: NoteWidget.CountOptions, forWidgetAt index: Int) {
        replaceWidget(at: index, actionName: "Change Count") { block in
            guard block.kind == .wc, block.count != options else { return false }
            block.count = options
            return true
        }
    }

    /// Points the widget at `index` the other way, as one undoable step.
    func toggleWidgetDirection(at index: Int) {
        guard index < ownedStorage.length,
              let old = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment else { return }
        replaceWidget(at: index, actionName: old.block.direction == .down ? "Look Up" : "Look Down") { block in
            guard block.kind.hasDirection else { return false }
            block.direction = block.direction.flipped
            return true
        }
    }

    /// Replaces the widget at `index` with a changed copy, as one undoable step. `change`
    /// returns false to leave it as it is.
    func replaceWidget(at index: Int, actionName: String, _ change: (WidgetBlock) -> Bool) {
        guard isEditable, index < ownedStorage.length,
              let old = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? WidgetAttachment else { return }
        let block = old.block.duplicate()
        guard change(block) else { return }
        let range = NSRange(location: index, length: 1)
        let selection = selectedRange()
        let attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: index, effectiveRange: nil))
        let replacement = WidgetAttachment.string(for: block, attributes: attrs)
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        undoManager?.setActionName(actionName)
        breakUndoCoalescing()
        setSelectedRange(selection)
    }

    // MARK: Making widgets

    /// What would be offered for the text at the caret: a line holding only `:` and letters,
    /// with the caret at its end, outside code.
    func widgetCompletionCandidate() -> WidgetCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), !hasExtraCursors, selectedRanges.count == 1, sel.length == 0 else { return nil }
        if let inline = stampCompletionCandidate() { return inline }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard prefix.marker == nil, sel.location == prefix.contentEnd, !prefix.isContentEmpty, !isInCodeBlock(prefix) else { return nil }
        let content = ns.substring(with: prefix.contentRange)
        guard content.hasPrefix(":") else { return nil }
        let query = String(content.dropFirst())
        guard query.allSatisfy({ $0.isLetter }) else { return nil }
        let matches = NoteMacro.all.filter { $0.offeredName(for: query) != nil }
        guard !matches.isEmpty else { return nil }
        return WidgetCompletion(range: NSRange(location: prefix.start, length: prefix.contentEnd - prefix.start),
                                query: query, matches: matches, selected: 0)
    }

    /// Shows, updates or hides the list of widgets, or of variables, to match the text at the
    /// caret. Only typing opens the list of variables; moving the caret just keeps it up to date.
    func updateWidgetCompletion(typing: Bool = true) {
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
           let kept = candidate.matches.firstIndex(of: current.selectedMacro) {
            candidate.selected = kept
            next = candidate
        }

        var nextOperations = next == nil ? operationCompletionCandidate() : nil
        if let dismissed = dismissedOperationCompletion {
            if let candidate = nextOperations, candidate.range.location == dismissed.range.location {
                nextOperations = nil
            } else {
                dismissedOperationCompletion = nil
            }
        }
        if !typing && operationCompletion == nil { nextOperations = nil }
        // The list opened with ⌘. stays while the selection does.
        if nextOperations == nil, next == nil, let current = operationCompletion, current.explicit,
           selectedRanges.count == 1, selectedRange() == current.range {
            nextOperations = current
        }
        if let current = operationCompletion, var candidate = nextOperations,
           let kept = candidate.matches.firstIndex(of: current.selectedOperation) {
            candidate.selected = kept
            nextOperations = candidate
        }

        var nextVariables = next == nil && nextOperations == nil ? variableCompletionCandidate() : nil
        if let dismissed = dismissedVariableCompletion {
            if let candidate = nextVariables, candidate.range.location == dismissed.range.location {
                nextVariables = nil
            } else {
                dismissedVariableCompletion = nil
            }
        }
        if !typing && variableCompletion == nil { nextVariables = nil }
        if let current = variableCompletion, var candidate = nextVariables,
           let kept = candidate.matches.firstIndex(where: { $0.key == current.selectedVariable.key }) {
            candidate.selected = kept
            nextVariables = candidate
        }

        let nextTags = next == nil && nextOperations == nil && nextVariables == nil
            ? nextTagCompletion(typing: typing) : nil

        guard next != widgetCompletion || nextVariables != variableCompletion
                || nextOperations != operationCompletion || nextTags != tagCompletion
        else { return }
        widgetCompletion = next
        operationCompletion = nextOperations
        variableCompletion = nextVariables
        tagCompletion = nextTags
        showCompletionMenu()
    }

    /// Whether the caret (or any part of the selection) is in the text a `:math` can see.
    var selectionIsInMathArea: Bool {
        let areas = widgetResults.mathAreas
        guard !areas.isEmpty else { return false }
        return selectedRanges.map(\.rangeValue).contains { sel in
            areas.contains { area in
                sel.location >= area.location && sel.location <= NSMaxRange(area)
                    || NSIntersectionRange(sel, area).length > 0
            }
        }
    }

    /// macOS offers its own answers to math typed in a text view (Math Results), which would
    /// clash with a `:math`'s answers. It's turned off while the caret is in a math area.
    func updateSystemMathCompletion() {
        guard #available(macOS 15.0, *) else { return }
        let wanted: NSTextInputTraitType = selectionIsInMathArea ? .no : .default
        if mathExpressionCompletionType != wanted { mathExpressionCompletionType = wanted }
    }

    /// The variables set above the caret's line in the math area it's in, matching the name
    /// being typed. A name can be several words, so the longest typed run that matches wins.
    func variableCompletionCandidate() -> VariableCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), !hasExtraCursors, selectedRanges.count == 1, sel.length == 0,
              !widgetResults.variables.isEmpty else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard sel.location > prefix.contentStart, sel.location <= prefix.contentEnd, !isInCodeBlock(prefix) else { return nil }
        let isWordChar: (Character) -> Bool = { $0.isLetter || $0.isNumber || $0 == "_" }
        if sel.location < prefix.contentEnd,
           let next = ns.substring(with: NSRange(location: sel.location, length: 1)).first, isWordChar(next) { return nil }

        // What this line can use: the variables set on earlier lines of its area, latest value.
        var known: [WidgetEngine.Variable] = []
        for variable in widgetResults.variables
        where variable.line < prefix.start && prefix.start >= variable.area.location && prefix.start <= NSMaxRange(variable.area) {
            if let i = known.firstIndex(where: { $0.key == variable.key }) {
                known[i].value = variable.value
            } else {
                known.append(variable)
            }
        }
        guard !known.isEmpty else { return nil }

        let typed = Array(ns.substring(with: NSRange(location: prefix.contentStart, length: sel.location - prefix.contentStart)))
        guard let last = typed.last, isWordChar(last) else { return nil }
        var runStart = typed.count
        while runStart > 0, isWordChar(typed[runStart - 1]) || typed[runStart - 1] == " " { runStart -= 1 }
        for start in runStart..<typed.count {
            guard typed[start].isLetter || typed[start] == "_", start == 0 || !isWordChar(typed[start - 1]) else { continue }
            let query = String(typed[start...])
            let normalized = query.split(separator: " ").joined(separator: " ").lowercased()
            let matches = known.filter { $0.key.hasPrefix(normalized) && $0.key != normalized }
            guard !matches.isEmpty else { continue }
            let length = (query as NSString).length
            return VariableCompletion(range: NSRange(location: sel.location - length, length: length),
                                      query: query, matches: matches, selected: 0)
        }
        return nil
    }

    /// What the list shows now: widgets or variables, or nothing.
    var completionMenuContent: CompletionMenu.Content? {
        if let completion = widgetCompletion {
            return CompletionMenu.Content(
                rows: completion.matches.map { macro in
                    let offered = macro.offeredName(for: completion.query) ?? macro.name
                    let detail = offered == macro.name ? macro.summary : "\(macro.summary) (:\(macro.name))"
                    return CompletionMenu.Row(title: ":" + offered, detail: detail)
                },
                selected: completion.selected, anchor: completion.range.location)
        }
        if let completion = operationCompletion {
            return CompletionMenu.Content(
                rows: completion.matches.map { CompletionMenu.Row(title: $0.template, detail: $0.name) },
                selected: completion.selected, anchor: completion.range.location, atCaret: completion.explicit,
                filter: completion.explicit ? completion.query : nil)
        }
        if let completion = variableCompletion {
            return CompletionMenu.Content(
                rows: completion.matches.map { CompletionMenu.Row(title: $0.name, detail: "= " + Numbers.format($0.value)) },
                selected: completion.selected, anchor: completion.range.location)
        }
        if let completion = tagCompletion { return completion.menuContent }
        return nil
    }

    func showCompletionMenu() { Self.presentCompletionMenu(self, completionMenuContent) }

    /// Shows the list. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentCompletionMenu: (NoteTextView, CompletionMenu.Content?) -> Void = { view, content in
        CompletionMenu.update(for: view, content: content)
    }

    func hideCompletionMenu() {
        guard widgetCompletion != nil || variableCompletion != nil || operationCompletion != nil
                || tagCompletion != nil
        else { return }
        widgetCompletion = nil
        variableCompletion = nil
        operationCompletion = nil
        tagCompletion = nil
        showCompletionMenu()
    }

    /// Takes the row at `index` of whichever list is showing.
    func chooseCompletion(at index: Int) {
        if let completion = widgetCompletion, completion.matches.indices.contains(index) {
            insertMacro(completion.matches[index], replacing: completion.range)
        } else if let completion = operationCompletion, completion.matches.indices.contains(index) {
            insertOperation(completion.matches[index], completion: completion)
        } else if let completion = variableCompletion, completion.matches.indices.contains(index) {
            insertVariable(completion.matches[index], replacing: completion.range)
        } else if let completion = tagCompletion, completion.matches.indices.contains(index) {
            insertTag(completion.matches[index], replacing: completion.range)
        }
    }

    /// Handles a key while a list is showing. Returns false to handle it normally.
    func handleWidgetMenuCommand(_ selector: Selector) -> Bool {
        guard let content = completionMenuContent else { return false }
        let count = content.rows.count
        var selected = content.selected
        switch selector {
        case #selector(moveDown(_:)):
            selected = (selected + 1) % count
        case #selector(moveUp(_:)):
            selected = (selected + count - 1) % count
        case #selector(insertNewline(_:)), #selector(insertTab(_:)), #selector(insertLineBreak(_:)):
            chooseCompletion(at: selected)
            return true
        case #selector(cancelOperation(_:)), #selector(complete(_:)):
            dismissedWidgetCompletion = widgetCompletion
            dismissedVariableCompletion = variableCompletion
            dismissedOperationCompletion = operationCompletion
            dismissedTagCompletion = tagCompletion
            hideCompletionMenu()
            return true
        default:
            return false
        }
        widgetCompletion?.selected = selected
        variableCompletion?.selected = selected
        operationCompletion?.selected = selected
        tagCompletion?.selected = selected
        showCompletionMenu()
        return true
    }

    /// Typing a space right after a widget's whole name (`:sum `) makes the widget.
    func completeWidget(onTyping typed: String) -> Bool {
        guard typed == " ", let candidate = widgetCompletionCandidate(),
              let macro = NoteMacro.named(candidate.query), candidate.matches.contains(macro) else { return false }
        insertMacro(macro, replacing: candidate.range)
        return true
    }

    func insertMacro(_ macro: NoteMacro, replacing range: NSRange) {
        switch macro {
        case .widget(.numlist): insertNumlist(replacing: range)
        case .widget(let kind): insertWidget(kind, replacing: range)
        case .table: insertTable(replacing: range)
        case .stamp(let kind): insertStamp(kind, replacing: range)
        }
    }

    /// Replaces `range` (a line's text) with a widget, and leaves the caret on an empty line
    /// below it.
    func insertWidget(_ kind: NoteWidget.Kind, replacing range: NSRange) {
        dismissedWidgetCompletion = nil
        hideCompletionMenu()
        var attrs = attributesForInsertion(at: range)
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        attrs[.stHighlight] = nil
        attrs[.stStrikethrough] = nil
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

    /// Replaces the typed part of a name with the whole variable name.
    func insertVariable(_ variable: WidgetEngine.Variable, replacing range: NSRange) {
        hideCompletionMenu()
        let length = (variable.name as NSString).length
        asSeparateUndoStep {
            applyEdits([(range, variable.name)], selection: NSRange(location: range.location + length, length: 0),
                       actionName: "Complete Name")
        }
        // Completing never reopens the list for the same name.
        hideCompletionMenu()
    }

    // MARK: Selecting answers

    /// Where the answer drawn after `location` is, in view coordinates.
    func answerRect(at location: Int) -> NSRect? {
        noteLayoutManager.mathAnswerLayout(at: location)?.rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// The answer under `point` (view coordinates): the location of the character it's drawn after.
    func mathAnswer(at point: NSPoint) -> Int? {
        var found: Int?
        ownedStorage.enumerateAttribute(.stMathAnswer, in: NSRange(location: 0, length: ownedStorage.length),
                                        options: []) { value, range, stop in
            guard value != nil, let rect = answerRect(at: range.location), rect.insetBy(dx: -2, dy: -1).contains(point) else { return }
            found = range.location
            stop.pointee = true
        }
        return found
    }

    /// Selects the answer drawn after `location`, as one piece. The caret waits at the end of
    /// its line, hidden, so typing carries on there.
    func selectAnswer(at location: Int) {
        guard location < ownedStorage.length, ownedStorage.attribute(.stMathAnswer, at: location, effectiveRange: nil) != nil
        else { return }
        window?.makeFirstResponder(self)
        isSelectingAnswer = true
        setSelectedRange(NSRange(location: location + 1, length: 0))
        isSelectingAnswer = false
        selectedAnswer = location
    }

    /// The selected answer's text, as shown.
    var selectedAnswerText: String? {
        guard let location = selectedAnswer, location < ownedStorage.length else { return nil }
        return ownedStorage.attribute(.stMathAnswer, at: location, effectiveRange: nil) as? String
    }
}

// MARK: - The list of widgets, variables or tags

/// A small popover under the caret listing the widgets or variables that match what's been
/// typed. It never takes the keyboard: the note keeps typing, and arrow keys, Return, Tab and
/// Escape are passed to it by the note.
final class CompletionMenu: NSViewController {
    struct Row: Equatable {
        var title: String
        var detail: String
    }

    struct Content: Equatable {
        var rows: [Row]
        var selected: Int
        /// The character the popover points at.
        var anchor: Int
        /// Points at the caret just before `anchor`, rather than at the character there.
        var atCaret = false
        /// For a list narrowed by typing that doesn't go into the note: what's been typed,
        /// shown above the rows.
        var filter: String?
    }

    private static var shown: (popover: NSPopover, menu: CompletionMenu, view: NoteTextView)?

    private(set) var content: Content
    private weak var textView: NoteTextView?
    private let stack = NSStackView()

    init(content: Content, textView: NoteTextView) {
        self.content = content
        self.textView = textView
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func update(for view: NoteTextView, content: Content?) {
        guard let content, view.window != nil else {
            if let shown, shown.view === view {
                shown.popover.close()
                Self.shown = nil
            }
            return
        }
        let anchor = content.atCaret ? view.caretRect(at: content.anchor) : view.rect(forCharacterAt: content.anchor)
        // Moving the highlight redraws the list in place; a different list gets a popover of its own size.
        if let shown, shown.view === view, shown.menu.content.rows == content.rows, shown.menu.content.anchor == content.anchor,
           shown.menu.content.filter == content.filter {
            shown.menu.content = content
            shown.menu.reload()
            return
        }
        shown?.popover.close()
        let menu = CompletionMenu(content: content, textView: view)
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
        // The details line up in a column after the widest title.
        let titleWidth = max(52, ceil(content.rows.map { CompletionMenuRow.titleWidth($0.title) }.max() ?? 0))
        let rows = content.rows.enumerated().map { i, row in
            CompletionMenuRow(row, selected: i == content.selected, titleWidth: titleWidth) { [weak self] in self?.choose(i) }
        }
        // Sized from the rows: the popover pins its view's frame, so the stack can't report a
        // smaller size by itself when the list gets shorter.
        var views: [NSView] = rows
        if let filter = content.filter {
            let label = NSTextField(labelWithString: filter.isEmpty ? "Type to find an operation" : filter)
            label.font = filter.isEmpty ? .systemFont(ofSize: 12) : .systemFont(ofSize: 12, weight: .medium)
            label.textColor = filter.isEmpty ? .tertiaryLabelColor : .labelColor
            let icon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Find")?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .medium)) ?? NSImage())
            icon.contentTintColor = .secondaryLabelColor
            let header = NSStackView(views: [icon, label])
            header.spacing = 5
            header.edgeInsets = NSEdgeInsets(top: 2, left: 8, bottom: 3, right: 10)
            views.insert(header, at: 0)
        }
        let width = ceil(views.map(\.fittingSize.width).max() ?? 0)
        var height = stack.edgeInsets.top + stack.edgeInsets.bottom + stack.spacing * CGFloat(max(0, views.count - 1))
        for row in views {
            height += row.fittingSize.height
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        let size = NSSize(width: width + stack.edgeInsets.left + stack.edgeInsets.right, height: ceil(height))
        preferredContentSize = size
        view.setFrameSize(size)
    }

    private func choose(_ index: Int) {
        guard let textView else { return }
        textView.window?.makeKey()
        textView.window?.makeFirstResponder(textView)
        textView.chooseCompletion(at: index)
    }
}

/// One row of the list: a name, and what it does or holds.
private final class CompletionMenuRow: NSView {
    private let onChoose: () -> Void
    private let selected: Bool

    static let titleFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)

    static func titleWidth(_ title: String) -> CGFloat {
        let label = NSTextField(labelWithString: title)
        label.font = titleFont
        return label.fittingSize.width
    }

    init(_ content: CompletionMenu.Row, selected: Bool, titleWidth: CGFloat, onChoose: @escaping () -> Void) {
        self.onChoose = onChoose
        self.selected = selected
        super.init(frame: .zero)
        let name = NSTextField(labelWithString: content.title)
        name.font = Self.titleFont
        let detail = NSTextField(labelWithString: content.detail)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
        name.textColor = selected ? .alternateSelectedControlTextColor : .labelColor
        let row = NSStackView(views: [name, detail])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 10)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        name.widthAnchor.constraint(equalToConstant: titleWidth).isActive = true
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

// MARK: - What a word count counts

/// The popover for a `:wc`: words or characters, and for characters, whether spaces and
/// widgets count. Changes apply as they're made.
final class CountOptionsEditor: NSViewController, NSPopoverDelegate {
    private var options: NoteWidget.CountOptions
    private let onChange: (NoteWidget.CountOptions) -> Void
    private let mode = NSSegmentedControl(labels: ["Words", "Characters"], trackingMode: .selectOne, target: nil, action: nil)
    private let whitespace = NSButton(checkboxWithTitle: "Include spaces", target: nil, action: nil)
    private let widgets = NSButton(checkboxWithTitle: "Count widgets", target: nil, action: nil)

    init(options: NoteWidget.CountOptions, onChange: @escaping (NoteWidget.CountOptions) -> Void) {
        self.options = options
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func show(_ options: NoteWidget.CountOptions, relativeTo rect: NSRect, of view: NSView,
                     onChange: @escaping (NoteWidget.CountOptions) -> Void) {
        let editor = CountOptionsEditor(options: options, onChange: onChange)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    override func loadView() {
        for control in [mode, whitespace, widgets] as [NSControl] {
            control.target = self
            control.action = #selector(changed(_:))
        }
        widgets.toolTip = "Each widget, table, image and link counts as one character"
        let options = NSStackView(views: [whitespace, widgets])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 6
        let stack = NSStackView(views: [mode, options])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The controls sit inside a padded container: a stack's own edge insets weren't
        // counted in the popover's size, so the toggle ran into its edges.
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            mode.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
        ])
        view = container
        refresh()
        container.layoutSubtreeIfNeeded()
        preferredContentSize = container.fittingSize
        container.setFrameSize(container.fittingSize)
    }

    private func refresh() {
        mode.selectedSegment = options.characters ? 1 : 0
        whitespace.state = options.whitespace ? .on : .off
        widgets.state = options.widgets ? .on : .off
        whitespace.isEnabled = options.characters
        widgets.isEnabled = options.characters
    }

    @objc private func changed(_ sender: Any?) {
        options.characters = mode.selectedSegment == 1
        options.whitespace = whitespace.state == .on
        options.widgets = widgets.state == .on
        refresh()
        onChange(options)
    }
}

/// The popover for a `:sum`: every number on a line or only the one that ends it, and
/// what to leave out.
final class SumOptionsEditor: NSViewController, NSPopoverDelegate {
    private var options: NoteWidget.SumOptions
    private let onChange: (NoteWidget.SumOptions) -> Void
    private let endOfLine = NSButton(radioButtonWithTitle: "End of line", target: nil, action: nil)
    private let everything = NSButton(radioButtonWithTitle: "Everything", target: nil, action: nil)
    private let tables = NSButton(checkboxWithTitle: "Ignore numbers in tables", target: nil, action: nil)
    private let code = NSButton(checkboxWithTitle: "Ignore numbers in backticks", target: nil, action: nil)
    private let quotes = NSButton(checkboxWithTitle: "Ignore numbers in quotation marks", target: nil, action: nil)

    init(options: NoteWidget.SumOptions, onChange: @escaping (NoteWidget.SumOptions) -> Void) {
        self.options = options
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func show(_ options: NoteWidget.SumOptions, relativeTo rect: NSRect, of view: NSView,
                     onChange: @escaping (NoteWidget.SumOptions) -> Void) {
        let editor = SumOptionsEditor(options: options, onChange: onChange)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    private func detail(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 240
        return label
    }

    override func loadView() {
        for control in [endOfLine, everything, tables, code, quotes] {
            control.target = self
            control.action = #selector(changed(_:))
        }
        let endDetail = detail("Only a number that ends its line")
        let everythingDetail = detail("Every number anywhere in a line")
        let modes = NSStackView(views: [endOfLine, endDetail, everything, everythingDetail])
        modes.orientation = .vertical
        modes.alignment = .leading
        modes.spacing = 3
        modes.setCustomSpacing(10, after: endDetail)
        let ignores = NSStackView(views: [tables, code, quotes])
        ignores.orientation = .vertical
        ignores.alignment = .leading
        ignores.spacing = 6
        let stack = NSStackView(views: [modes, ignores])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        for label in [endDetail, everythingDetail] {
            label.leadingAnchor.constraint(equalTo: modes.leadingAnchor, constant: 20).isActive = true
        }
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
        ])
        view = container
        refresh()
        container.layoutSubtreeIfNeeded()
        preferredContentSize = container.fittingSize
        container.setFrameSize(container.fittingSize)
    }

    private func refresh() {
        endOfLine.state = options.endOfLine ? .on : .off
        everything.state = options.endOfLine ? .off : .on
        tables.state = options.ignoreTables ? .on : .off
        code.state = options.ignoreCode ? .on : .off
        quotes.state = options.ignoreQuotes ? .on : .off
    }

    @objc private func changed(_ sender: Any?) {
        if sender as? NSButton === endOfLine { options.endOfLine = true }
        if sender as? NSButton === everything { options.endOfLine = false }
        options.ignoreTables = tables.state == .on
        options.ignoreCode = code.state == .on
        options.ignoreQuotes = quotes.state == .on
        refresh()
        onChange(options)
    }
}

/// The popover for a `:math`: whether answers that are fractions show as one.
final class MathOptionsEditor: NSViewController, NSPopoverDelegate {
    private var options: NoteWidget.MathOptions
    private let onChange: (NoteWidget.MathOptions) -> Void
    private let fractions = NSButton(checkboxWithTitle: "Show fractions", target: nil, action: nil)

    init(options: NoteWidget.MathOptions, onChange: @escaping (NoteWidget.MathOptions) -> Void) {
        self.options = options
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func show(_ options: NoteWidget.MathOptions, relativeTo rect: NSRect, of view: NSView,
                     onChange: @escaping (NoteWidget.MathOptions) -> Void) {
        let editor = MathOptionsEditor(options: options, onChange: onChange)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    override func loadView() {
        fractions.target = self
        fractions.action = #selector(changed(_:))
        fractions.state = options.fractions ? .on : .off
        let detail = NSTextField(wrappingLabelWithString: "Answers that are fractions show as one too, beside the decimal: 3/4 (0.75)")
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        detail.preferredMaxLayoutWidth = 220
        let stack = NSStackView(views: [fractions, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            detail.widthAnchor.constraint(equalToConstant: 220),
        ])
        view = container
        container.layoutSubtreeIfNeeded()
        preferredContentSize = container.fittingSize
        container.setFrameSize(container.fittingSize)
    }

    @objc private func changed(_ sender: Any?) {
        options.fractions = fractions.state == .on
        onChange(options)
    }
}
