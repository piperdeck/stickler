import AppKit
@testable import SticklerKit

/// Math helpers: the numbers math works with, picking an operation, and its empty slots.
@MainActor
struct MathHelperTests {
    private func termTexts(_ e: Editor) -> [String] {
        e.view.widgetResults.terms.map { (e.text as NSString).substring(with: $0.range) }
    }

    func findsTheNumbersMathWorksWith() {
        let text = ":math\nx = 2 + 1,200.5\nnote 5 here\nmeeting at 3 = fun\nx * 4 =\n□ + 7 =\n:end\n8 + 9 ="
        let s = NSMutableAttributedString(string: text)
        NoteDocument.makeWidgets(in: s)
        let found = NoteDocument.widgets(in: s).map {
            WidgetEngine.Widget(location: $0.location, kind: $0.kind, direction: $0.direction, color: $0.color)
        }
        let ns = s.string as NSString
        let results = WidgetEngine.evaluate(ns, widgets: found)
        // Not a variable's name, a line math doesn't work out, or past the `:end`.
        expect(results.terms.map { ns.substring(with: $0.range) } == ["2", "1,200.5", "4", "□", "7"])
        expect(results.terms.map(\.isPlaceholder) == [false, false, false, true, false])
        // A line with an empty slot waits for it before answering.
        expect(results.answers.map(\.text) == ["4,810"])
        expect(results.mathAreas.count == 1)
        expect(MathExpression.numberRanges(in: "x2 + €3.5 ÷ (10)") == [NSRange(location: 6, length: 3), NSRange(location: 13, length: 2)])
    }

    func termsAreMarkedForDrawing() {
        let e = Editor()
        e.loadWithWidgets(":math\n12 + 3 =\n")
        let twelve = (e.text as NSString).range(of: "12").location
        expect(e.attribute(.stMathTerm, at: twelve) as? Bool == false)
        expect(e.attribute(.stMathTerm, at: twelve + 2) == nil)
        expect(termTexts(e) == ["12", "3"])
    }

    func atOffersOperationsInMathAreas() {
        let e = Editor()
        e.loadWithWidgets("outside\n:math\n")
        e.type("@")
        expect(e.view.operationCompletion?.matches == MathOperation.all)
        expect(e.view.completionMenuContent?.rows.first == CompletionMenu.Row(title: "□ + □", detail: "Add"))
        e.type("sq")
        expect(e.view.operationCompletion?.matches.map(\.name) == ["Square", "Square root"])
        e.type("x")
        expect(e.view.operationCompletion == nil)

        // Not outside a math area, nor in an email address.
        let f = Editor()
        f.loadWithWidgets("outside\n:math\n")
        f.select(7)
        f.type(" @")
        expect(f.view.operationCompletion == nil)
        let g = Editor()
        g.loadWithWidgets(":math\n")
        g.type("me@")
        expect(g.view.operationCompletion == nil)
    }

    func choosingAnOperationFillsInItsSlots() {
        let e = Editor()
        e.loadWithWidgets(":math\n")
        let start = e.caret
        e.type("@")
        e.returnKey()
        expect(e.text.hasSuffix("\n□ + □ ="))
        expect(e.view.operationCompletion == nil)
        expect(e.view.selectedRange() == NSRange(location: start, length: 1))
        // Waiting for numbers: no answer yet.
        expect(e.view.widgetResults.answers.isEmpty)
        e.type("3")
        e.tab()
        expect(e.view.selectedRange() == NSRange(location: start + 4, length: 1))
        e.type("4")
        expect(e.text.hasSuffix("\n3 + 4 ="))
        expect(e.attribute(.stMathAnswer, at: (e.text as NSString).length - 1) as? String == "7")
        // With no slots left, Tab goes round the numbers.
        e.tab()
        expect(e.view.selectedRange() == NSRange(location: start, length: 1))
        e.backtab()
        expect(e.view.selectedRange() == NSRange(location: start + 4, length: 1))
        // One undo takes the operation back out.
    }

    func aNumberBeforeTakesTheFirstSlot() {
        let e = Editor()
        e.loadWithWidgets(":math\n")
        e.type("12 @plu")
        e.returnKey()
        expect(e.text.hasSuffix("\n12 + □ ="))
        // One undo takes the operation back out.
        e.undo.undo()
        expect(e.text.hasSuffix("\n12 @plu"))
        e.undo.redo()
        expect(e.text.hasSuffix("\n12 + □ ="))
        e.select((e.text as NSString).range(of: "□").location, 1)
        e.type("5")
        expect(e.attribute(.stMathAnswer, at: (e.text as NSString).length - 1) as? String == "17")

        let f = Editor()
        f.loadWithWidgets(":math\n")
        f.type("5 @fact")
        f.returnKey()
        expect(f.text.hasSuffix("\n5! ="))
        expect(f.attribute(.stMathAnswer, at: (f.text as NSString).length - 1) as? String == "120")

        // A function after a number multiplies it; nothing is added after an existing `=`.
        let g = Editor()
        g.loadWithWidgets(":math\n")
        g.type("x = 2 @sqrt")
        g.returnKey()
        expect(g.text.hasSuffix("\nx = 2 × sqrt(□)"))
    }

    func escapePutsTheListAway() {
        let e = Editor()
        e.loadWithWidgets(":math\n")
        e.type("@")
        e.press(#selector(NSResponder.cancelOperation(_:)))
        expect(e.view.operationCompletion == nil)
        e.type("a")
        expect(e.view.operationCompletion == nil)
        e.type(" @")
        expect(e.view.operationCompletion != nil)
    }

    func shortcutWrapsTheSelection() {
        let e = Editor()
        e.loadWithWidgets(":math\n9 =")
        let nine = (e.text as NSString).range(of: "9")
        e.select(nine.location, 1)
        expect(e.view.validateMenuItem(NSMenuItem(title: "", action: #selector(NoteTextView.showMathOperations(_:)), keyEquivalent: "")))
        e.view.showMathOperations(nil)
        expect(e.view.operationCompletion?.matches == MathOperation.all)
        expect(e.view.completionMenuContent != nil)
        let sqrt = MathOperation.all.firstIndex { $0.name == "Square root" }!
        for _ in 0..<sqrt { e.press(#selector(NSResponder.moveDown(_:))) }
        expect(e.view.operationCompletion?.selectedOperation.name == "Square root")
        e.returnKey()
        expect(e.text.hasSuffix("\nsqrt(9) ="))
        expect(e.attribute(.stMathAnswer, at: (e.text as NSString).length - 1) as? String == "3")

        // Not outside a math area.
        let f = Editor()
        f.load("plain")
        expect(!f.view.validateMenuItem(NSMenuItem(title: "", action: #selector(NoteTextView.showMathOperations(_:)), keyEquivalent: "")))
    }

    func choosingAnOperationPutsTheListAway() {
        let present = NoteTextView.presentCompletionMenu
        defer { NoteTextView.presentCompletionMenu = present }
        var shown: CompletionMenu.Content??
        NoteTextView.presentCompletionMenu = { _, content in shown = .some(content) }

        // Opened with ⌘.
        let e = Editor()
        e.loadWithWidgets(":math\n")
        e.view.showMathOperations(nil)
        expect(shown??.rows.isEmpty == false)
        e.returnKey()
        expect(shown == .some(nil))

        // Opened by typing `@`.
        shown = nil
        let f = Editor()
        f.loadWithWidgets(":math\n")
        f.type("@")
        expect(shown??.rows.isEmpty == false)
        f.returnKey()
        expect(shown == .some(nil))
    }

    func clickingANumberSelectsIt() throws {
        let e = Editor()
        e.loadWithWidgets(":math\n120 + 3 =\n")
        e.view.layoutManager?.ensureLayout(for: e.view.textContainer!)
        let term = try require(e.view.widgetResults.terms.first)
        let glyphs = e.view.layoutManager!.glyphRange(forCharacterRange: term.range, actualCharacterRange: nil)
        let rect = e.view.layoutManager!.boundingRect(forGlyphRange: glyphs, in: e.view.textContainer!)
            .offsetBy(dx: e.view.textContainerOrigin.x, dy: e.view.textContainerOrigin.y)
        expect(e.view.mathTerm(at: NSPoint(x: rect.midX, y: rect.midY)) == term)
        expect(e.view.mathTerm(at: NSPoint(x: rect.maxX + 40, y: rect.midY)) == nil)
        // A plain click leaves the caret in it, which then selects the whole number.
        e.select(term.range.location + 1)
        e.view.selectClickedTerm(term, selectionBefore: NSRange(location: 0, length: 0))
        expect(e.view.selectedRange() == term.range)
        // Clicking it again places the caret.
        e.select(term.range.location + 1)
        e.view.selectClickedTerm(term, selectionBefore: term.range)
        expect(e.view.selectedRange() == NSRange(location: term.range.location + 1, length: 0))
        // Typing replaces it.
        e.select(term.range.location, term.range.length)
        e.type("7")
        expect(e.text.hasSuffix("\n7 + 3 =\n"))
    }

    func tabStillIndentsElsewhere() {
        let e = Editor()
        e.loadWithWidgets(":math\n2 + 2 =\nwords")
        e.tab()
        expect(e.text.hasSuffix("\n\twords"))
        let f = Editor()
        f.load("1 + 2 =")
        f.tab()
        expect(f.text == "\t1 + 2 =")
    }
}

@MainActor
let mathHelperChecks: [(String, () throws -> Void)] = [
    ("MathHelperTests.findsTheNumbersMathWorksWith", { MathHelperTests().findsTheNumbersMathWorksWith() }),
    ("MathHelperTests.termsAreMarkedForDrawing", { MathHelperTests().termsAreMarkedForDrawing() }),
    ("MathHelperTests.atOffersOperationsInMathAreas", { MathHelperTests().atOffersOperationsInMathAreas() }),
    ("MathHelperTests.choosingAnOperationFillsInItsSlots", { MathHelperTests().choosingAnOperationFillsInItsSlots() }),
    ("MathHelperTests.aNumberBeforeTakesTheFirstSlot", { MathHelperTests().aNumberBeforeTakesTheFirstSlot() }),
    ("MathHelperTests.escapePutsTheListAway", { MathHelperTests().escapePutsTheListAway() }),
    ("MathHelperTests.shortcutWrapsTheSelection", { MathHelperTests().shortcutWrapsTheSelection() }),
    ("MathHelperTests.choosingAnOperationPutsTheListAway", { MathHelperTests().choosingAnOperationPutsTheListAway() }),
    ("MathHelperTests.clickingANumberSelectsIt", { try MathHelperTests().clickingANumberSelectsIt() }),
    ("MathHelperTests.tabStillIndentsElsewhere", { MathHelperTests().tabStillIndentsElsewhere() }),
]
