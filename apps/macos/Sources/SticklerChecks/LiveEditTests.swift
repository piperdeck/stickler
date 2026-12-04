import AppKit
@testable import SticklerCore
@testable import SticklerKit

/// Changes from elsewhere going into an open note in place (spec, "Live editing").
@MainActor
enum LiveEditTests {
    static func content(_ text: String) -> NSAttributedString { NoteDocument.attributedString(Note(text: text)) }

    static func aChangeBelowKeepsUndoAndTheCaret() {
        let e = Editor()
        e.view.setContent(content("one\ntwo"))
        e.select(3)
        e.type("!")
        e.view.applyChange(from: content("one!\ntwo and more"))
        expect(e.text == "one!\ntwo and more")
        expect(e.caret == 4)
        expect(e.undo.canUndo)
        e.undo.undo()
        expect(e.text == "one\ntwo and more")
    }

    static func aChangeAboveMovesTheCaretAndClearsUndo() {
        let e = Editor()
        e.view.setContent(content("one\ntwo"))
        e.select(7)
        e.type("!")
        e.view.applyChange(from: content("zero\none\ntwo!"))
        expect(e.text == "zero\none\ntwo!")
        expect(e.caret == 13)
        expect(!e.undo.canUndo)
        // Typing after it is undoable again, on its own.
        e.type("?")
        e.undo.undo()
        expect(e.text == "zero\none\ntwo!")
    }

    static func aChangeInsideTheSelectionKeepsItsEnds() {
        let e = Editor()
        e.view.setContent(content("alpha beta gamma"))
        e.select(6, 4)
        e.view.applyChange(from: content("alpha bexta gamma"))
        expect(e.view.selectedRange() == NSRange(location: 6, length: 5))
    }

    static func formattingStaysOnTheTextAround() {
        let e = Editor()
        e.view.setContent(NoteDocument.attributedString(Note(text: "bold plain", bold: [Span(0, 4)])))
        e.view.applyChange(from: NoteDocument.attributedString(Note(text: "bold plain text", bold: [Span(0, 4)])))
        expect(e.view.boldSpans == [Span(0, 4)])
        expect(e.view.plainText == "bold plain text")
    }
}

@MainActor
let liveEditChecks: [(String, () throws -> Void)] = [
    ("LiveEditTests.aChangeBelowKeepsUndoAndTheCaret", { LiveEditTests.aChangeBelowKeepsUndoAndTheCaret() }),
    ("LiveEditTests.aChangeAboveMovesTheCaretAndClearsUndo", { LiveEditTests.aChangeAboveMovesTheCaretAndClearsUndo() }),
    ("LiveEditTests.aChangeInsideTheSelectionKeepsItsEnds", { LiveEditTests.aChangeInsideTheSelectionKeepsItsEnds() }),
    ("LiveEditTests.formattingStaysOnTheTextAround", { LiveEditTests.formattingStaysOnTheTextAround() }),
]
