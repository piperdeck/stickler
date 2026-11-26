import AppKit

extension NSAttributedString.Key {
    /// Display-only: a number a math line works with (`false`), or an empty slot for one (`true`).
    static let stMathTerm = NSAttributedString.Key("app.stickler.mathTerm")
}

/// Something math can do, offered in a list in math areas (type `@`, or ⌘.) and pasted in
/// with an empty slot (`□`) for each number it needs.
struct MathOperation: Equatable {
    /// What's pasted in, with `□` for each number.
    var template: String
    var name: String
    /// What it can be found by, typed after the `@`.
    var keywords: [String]

    static let all: [MathOperation] = [
        .init(template: "□ + □", name: "Add", keywords: ["add", "plus", "sum"]),
        .init(template: "□ − □", name: "Subtract", keywords: ["subtract", "minus", "difference", "less"]),
        .init(template: "□ × □", name: "Multiply", keywords: ["multiply", "times", "product"]),
        .init(template: "□ ÷ □", name: "Divide", keywords: ["divide", "over", "quotient"]),
        .init(template: "□^□", name: "Power", keywords: ["power", "exponent", "raise"]),
        .init(template: "□^2", name: "Square", keywords: ["square", "squared"]),
        .init(template: "sqrt(□)", name: "Square root", keywords: ["sqrt", "square root", "root"]),
        .init(template: "□% × □", name: "Percent of", keywords: ["percent", "percentage"]),
        .init(template: "□!", name: "Factorial", keywords: ["factorial"]),
        .init(template: "(□)", name: "Parentheses", keywords: ["parentheses", "brackets", "group"]),
        .init(template: "abs(□)", name: "Absolute value", keywords: ["abs", "absolute value"]),
        .init(template: "round(□)", name: "Round", keywords: ["round"]),
        .init(template: "floor(□)", name: "Round down", keywords: ["floor", "round down"]),
        .init(template: "ceil(□)", name: "Round up", keywords: ["ceil", "ceiling", "round up"]),
        .init(template: "ln(□)", name: "Natural log", keywords: ["ln", "natural log", "logarithm"]),
        .init(template: "log(□)", name: "Log base 10", keywords: ["log", "logarithm"]),
        .init(template: "exp(□)", name: "e to the power", keywords: ["exp", "exponential", "e"]),
        .init(template: "sin(□)", name: "Sine (radians)", keywords: ["sin", "sine"]),
        .init(template: "cos(□)", name: "Cosine (radians)", keywords: ["cos", "cosine"]),
        .init(template: "tan(□)", name: "Tangent (radians)", keywords: ["tan", "tangent"]),
        .init(template: "pi", name: "Pi", keywords: ["pi"]),
    ]

    /// The operations whose name or keywords start with `query` (any word of them).
    static func matching(_ query: String) -> [MathOperation] {
        let query = query.lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { op in
            ([op.name.lowercased()] + op.keywords).contains { phrase in
                phrase.hasPrefix(query) || phrase.split(separator: " ").contains { $0.hasPrefix(query) }
            }
        }
    }

    /// Whether the template's first slot can be filled by a number or name already typed
    /// before it (`□ + □` after `12 ` is just `+ □`).
    var takesOperandBefore: Bool { template.hasPrefix(MathArea.placeholder) }
}

/// The math operations offered at the caret in a math area.
struct OperationCompletion: Equatable {
    /// What a chosen operation replaces: the typed `@` and what follows it, or the selection.
    var range: NSRange
    var query: String
    var matches: [MathOperation]
    var selected: Int
    /// Opened with the keyboard shortcut rather than by typing `@`. The selected text, if
    /// any, goes in the operation's first slot.
    var explicit = false

    var selectedOperation: MathOperation { matches[selected] }
}

extension NoteTextView {
    // MARK: Math areas and terms

    /// The math area the line at `location` is in, if any.
    func mathArea(containing location: Int) -> NSRange? {
        let prefix = LineParser.parse(ns, paragraphContaining: location)
        guard !isLineBlock(at: prefix.start) else { return nil }
        return widgetResults.mathAreas.first {
            NSLocationInRange(prefix.start, $0) || (prefix.start == NSMaxRange($0) && prefix.start == ns.length)
        }
    }

    /// The numbers and slots math works with in `area`.
    func mathTerms(in area: NSRange) -> [WidgetEngine.Term] {
        widgetResults.terms.filter { NSLocationInRange($0.range.location, area) }
    }

    /// The math term drawn under `point` (view coordinates), if there is one.
    func mathTerm(at point: NSPoint) -> WidgetEngine.Term? {
        guard !widgetResults.terms.isEmpty, ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard let term = widgetResults.terms.first(where: { NSLocationInRange(index, $0.range) }) else { return nil }
        let glyphs = noteLayoutManager.glyphRange(forCharacterRange: term.range, actualCharacterRange: nil)
        let rect = noteLayoutManager.boundingRect(forGlyphRange: glyphs, in: container)
        return rect.insetBy(dx: -2, dy: 0).contains(p) ? term : nil
    }

    /// After a plain click on a term (not a drag, and not on one already selected), selects
    /// the whole term, so typing replaces it. A second click places the caret inside it.
    func selectClickedTerm(_ term: WidgetEngine.Term, selectionBefore: NSRange) {
        let sel = selectedRange()
        guard selectionBefore != term.range, selectedRanges.count == 1, sel.length == 0,
              sel.location >= term.range.location, sel.location <= NSMaxRange(term.range),
              NSMaxRange(term.range) <= ns.length else { return }
        setSelectedRange(term.range)
    }

    /// Tab and ⇧Tab move between the numbers of a math area, selecting each, when the
    /// selection is on one (or the caret is beside one), or the line has an empty slot. While
    /// the area has empty slots, they're all Tab visits. Returns false to indent as usual.
    func moveToMathTerm(forward: Bool) -> Bool {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, let area = mathArea(containing: sel.location)
        else { return false }
        let terms = mathTerms(in: area)
        guard !terms.isEmpty else { return false }
        let line = ns.paragraphRange(for: NSRange(location: sel.location, length: 0))
        let onTerm = terms.contains { term in
            term.range == sel
                || (sel.length == 0 && sel.location >= term.range.location && sel.location <= NSMaxRange(term.range))
        }
        let lineHasSlot = terms.contains { $0.isPlaceholder && NSLocationInRange($0.range.location, line) }
        guard onTerm || lineHasSlot else { return false }
        let slots = terms.filter(\.isPlaceholder)
        let candidates = slots.isEmpty ? terms : slots
        let target: WidgetEngine.Term?
        if forward {
            target = candidates.first { $0.range.location >= NSMaxRange(sel) && $0.range != sel } ?? candidates.first
        } else {
            target = candidates.last { NSMaxRange($0.range) <= sel.location && $0.range != sel } ?? candidates.last
        }
        guard let target else { return false }
        setSelectedRange(target.range)
        scrollRangeToVisible(target.range)
        return true
    }

    // MARK: Choosing an operation

    /// What would be offered for an `@` typed in a math area, with letters after it to narrow
    /// the list (`@sq`). An `@` right after a letter or digit is left alone (an email address).
    func operationCompletionCandidate() -> OperationCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, sel.length == 0 else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard sel.location > prefix.contentStart, sel.location <= prefix.contentEnd, !isInCodeBlock(prefix),
              mathArea(containing: sel.location) != nil else { return nil }
        let typed = ns.substring(with: NSRange(location: prefix.contentStart, length: sel.location - prefix.contentStart)) as NSString
        let at = typed.range(of: "@", options: .backwards)
        guard at.location != NSNotFound else { return nil }
        let query = typed.substring(from: NSMaxRange(at))
        guard query.count <= 16, query.allSatisfy({ $0.isLetter }) else { return nil }
        if at.location > 0, let before = typed.substring(with: NSRange(location: at.location - 1, length: 1)).first,
           before.isLetter || before.isNumber || before == "_" || before == "." || before == "@" { return nil }
        let matches = MathOperation.matching(query)
        guard !matches.isEmpty else { return nil }
        return OperationCompletion(range: NSRange(location: prefix.contentStart + at.location, length: typed.length - at.location),
                                   query: query, matches: matches, selected: 0)
    }

    /// Opens the list of math operations at the caret (⌘.). Anything selected goes in the
    /// chosen operation's first slot.
    @objc func showMathOperations(_ sender: Any?) {
        guard let sel = mathOperationTarget else { return NSSound.beep() }
        dismissedOperationCompletion = nil
        widgetCompletion = nil
        variableCompletion = nil
        operationCompletion = OperationCompletion(range: sel, query: "", matches: MathOperation.all, selected: 0, explicit: true)
        showCompletionMenu()
    }

    /// While the list opened with ⌘. is showing, what's typed narrows it down by name (it
    /// doesn't go into the note), and Delete takes it back a letter at a time. Returns false
    /// for anything the list doesn't take, which is typed as usual.
    func filterOperations(typing typed: String) -> Bool {
        guard let current = operationCompletion, current.explicit else { return false }
        if typed.isEmpty {
            guard !current.query.isEmpty else { return false }
            setOperationFilter(String(current.query.dropLast()))
            return true
        }
        // Names start with a letter; a number or a space typed first goes into the note.
        let allowed = typed.allSatisfy { $0.isLetter || (!current.query.isEmpty && ($0.isNumber || $0 == " ")) }
        guard allowed else { return false }
        let query = current.query + typed
        guard query.count <= 24 else { return true }
        if MathOperation.matching(query).isEmpty { NSSound.beep() } else { setOperationFilter(query) }
        return true
    }

    private func setOperationFilter(_ query: String) {
        guard var completion = operationCompletion else { return }
        completion.query = query
        completion.matches = MathOperation.matching(query)
        completion.selected = 0
        operationCompletion = completion
        showCompletionMenu()
    }

    /// Where an operation chosen with ⌘. would go: the selection, if it's in a math area and
    /// on one line.
    var mathOperationTarget: NSRange? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, mathArea(containing: sel.location) != nil else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard sel.location >= prefix.contentStart, NSMaxRange(sel) <= prefix.contentEnd, !isInCodeBlock(prefix) else { return nil }
        return sel
    }

    /// The text an operation puts in place of `range`, and what to select after: its first
    /// empty slot, or the caret after it. A number or name just before takes the first slot
    /// of `□ + □` and the like, and an operation pasted into an empty line, or at the end of
    /// one without an `=`, gets ` =` so its answer shows.
    func operationEdit(_ op: MathOperation, replacing range: NSRange, wrapping: String?) -> (range: NSRange, text: String, selection: NSRange) {
        let prefix = LineParser.parse(ns, paragraphContaining: range.location)
        var range = range
        let before = ns.substring(with: NSRange(location: prefix.contentStart, length: range.location - prefix.contentStart))
        let after = ns.substring(with: NSRange(location: NSMaxRange(range), length: max(0, prefix.contentEnd - NSMaxRange(range))))
        var text = op.template
        if let wrapping, !wrapping.isEmpty {
            if let slot = text.range(of: MathArea.placeholder) {
                text.replaceSubrange(slot, with: wrapping)
            } else {
                text = wrapping + " × " + text
            }
        } else {
            let trimmed = before.trimmingCharacters(in: .whitespaces)
            let endsWithSpace = before.last?.isWhitespace == true
            let hasOperand = trimmed.last.map { $0.isLetter || $0.isNumber || ")!%_π□".contains($0) } ?? false
            if hasOperand {
                if op.takesOperandBefore {
                    text.removeFirst()
                    if text.first == " " {
                        if endsWithSpace { text.removeFirst() }
                    } else if endsWithSpace {
                        // `12 @` and Factorial is `12!`.
                        let spaces = (before as NSString).length - (before.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) as NSString).length
                        range = NSRange(location: range.location - spaces, length: range.length + spaces)
                    }
                } else {
                    text = (endsWithSpace ? "" : " ") + "× " + text
                }
            }
        }
        // Anything put in the middle of an expression is worked out as one piece: `□ + □` in
        // place of the `4` in `4 ^ 2` makes `(□ + □) ^ 2`.
        // (Not when it carries on from a number before it, as in `12 + □`.)
        if let first = text.first(where: { !$0.isWhitespace }), !"+−×÷^!%".contains(first) {
            let left = before.range(of: "=", options: .backwards).map { before[$0.upperBound...] } ?? before[...]
            let right = after.range(of: "=").map { after[..<$0.lowerBound] } ?? after[...]
            if MathExpression.needsParentheses(text, before: String(left), after: String(right)) {
                text = "(" + text + ")"
            }
        }
        let body = (text as NSString).length
        if after.trimmingCharacters(in: .whitespaces).isEmpty, !(before + after).contains("=") {
            text += " ="
        }
        let slot = (text as NSString).range(of: MathArea.placeholder)
        let selection = slot.location != NSNotFound
            ? NSRange(location: range.location + slot.location, length: slot.length)
            : NSRange(location: range.location + body, length: 0)
        return (range, text, selection)
    }

    /// Pastes in `op` in place of the typed `@…` (or the selection), selecting its first slot.
    func insertOperation(_ op: MathOperation, completion: OperationCompletion) {
        let wrapping = completion.explicit && completion.range.length > 0 ? ns.substring(with: completion.range) : nil
        let edit = operationEdit(op, replacing: completion.range, wrapping: wrapping)
        hideCompletionMenu()
        asSeparateUndoStep {
            applyEdits([(edit.range, edit.text)], selection: edit.selection, actionName: "Insert \(op.name)")
        }
        hideCompletionMenu()
        scrollRangeToVisible(selectedRange())
    }
}
