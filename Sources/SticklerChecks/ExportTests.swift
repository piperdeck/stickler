import AppKit
@testable import SticklerKit

/// Exporting notes as Markdown files, and ⌘S.
@MainActor
struct ExportTests {
    func markdownSpellsOutTheNote() {
        let text = "# Groceries\n• eggs and milk\n[x] bread\n\tplain `code` here\n\u{FFFC}\n:after"
        let link = NoteLink(location: (text as NSString).range(of: "\u{FFFC}").location, url: "https://example.com", title: "Example")
        // "eggs" bold, "and milk" bold-italic, "bread" italic.
        let ns = text as NSString
        let eggs = ns.range(of: "eggs and milk")
        let andMilk = ns.range(of: "and milk")
        let note = Note(text: text, bold: [Span(eggs)], italic: [Span(andMilk), Span(ns.range(of: "bread"))], links: [link])
        let md = NoteDocument.markdown(for: note)
        expect(md == "# Groceries\n- **eggs *and milk***\n- [x] *bread*\n\tplain `code` here\n[Example](https://example.com)\n:after\n")
    }

    func emphasisKeepsSpacesOutsideTheMarks() {
        let text = "a bold word here"
        let ns = text as NSString
        // " bold " with its spaces, as a double-click and drag might select it.
        let note = Note(text: text, bold: [Span(ns.range(of: " bold word "))])
        expect(NoteDocument.markdown(for: note) == "a **bold word** here\n")
        let whole = Note(text: "one\ntwo", italic: [Span(0, 7)])
        expect(NoteDocument.markdown(for: whole) == "*one*\n*two*\n")
    }

    func exportedTablesAndWidgetsAreText() {
        let text = "\u{FFFC}\n\u{FFFC}\nend"
        let note = Note(text: text, widgets: [NoteWidget(location: 0, kind: .sum)],
                        tables: [NoteTable(location: 2, content: TableContent(cells: [["a", "b"], ["1", "2"]]))])
        expect(NoteDocument.markdown(for: note) == ":sum\n| a | b |\n| --- | --- |\n| 1 | 2 |\nend\n")
    }

    func fileNamesComeFromTitlesWithoutClashing() {
        let a = Note(text: "Shopping\nmilk"), b = Note(text: "Shopping\neggs"), c = Note(text: "")
        let d = Note(text: "a/b: c"), e = Note(text: "x", customTitle: "Plans")
        let names = NoteExport.fileNames(for: [a, b, c, d, e], ext: "md", existing: ["plans.md", "Plans 1.md"])
        expect(names == ["Shopping.md", "Shopping 1.md", "\(c.id.uuidString).md", "a-b- c.md", "Plans 2.md"])
        expect(NoteExport.fileNames(for: [a], ext: "", existing: []) == ["Shopping"])
    }

    func writesEveryNoteIntoAFolder() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try "old".write(to: directory.appendingPathComponent("Todo.txt"), atomically: true, encoding: .utf8)
        let written = try NoteExport.write([Note(text: "Todo\n[ ] call"), Note(text: "Todo\n[x] done")], to: directory, ext: "txt")
        expect(written.map(\.lastPathComponent) == ["Todo 1.txt", "Todo 2.txt"])
        expect((try? String(contentsOf: written[0], encoding: .utf8)) == "Todo\n- [ ] call\n")
        expect((try? String(contentsOf: directory.appendingPathComponent("Todo.txt"), encoding: .utf8)) == "old")
    }

    func formatPickerOffersOtherExtensions() {
        let format = ExportFormatView()
        expect(format.fileExtension == "md")
        format.select("txt")
        expect(format.fileExtension == "txt")
        format.select(".text")
        expect(format.fileExtension == "text")
    }

    func saveShowsAToastAndTheMoreMenuExports() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let notes = NotesController(store: NoteStore(directory: directory))
        notes.store.load()
        let controller = notes.newNote()
        controller.textView.insertText("Hello", replacementRange: NSRange(location: NSNotFound, length: 0))
        controller.saveNote(nil)
        expect(controller.chrome.toast?.label.stringValue == "Stickler saves your notes automatically!")
        // It also writes the pending edit straight away.
        let fresh = NoteStore(directory: directory)
        fresh.load()
        expect(fresh.note(controller.note.id)?.text == "Hello")
        let titles = controller.moreMenu(hidden: []).items.map(\.title)
        expect(titles.contains("Export…") && titles.contains("Show in Finder"))
        controller.window?.close()
    }

    func moreMenuDeletesTheNoteForGood() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-delete-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let notes = NotesController(store: NoteStore(directory: directory))
        notes.store.load()
        let controller = notes.newNote()
        controller.textView.insertText("Doomed", replacementRange: NSRange(location: NSNotFound, length: 0))
        controller.saveNote(nil)
        let id = controller.note.id
        expect(FileManager.default.fileExists(atPath: notes.store.fileURL(for: id).path))
        let titles = controller.moreMenu(hidden: []).items.map(\.title)
        expect(titles.last == "Delete Note…")
        let deleteItem = controller.moreMenu(hidden: []).items.last
        expect(deleteItem?.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .systemRed)
        // An edit still waiting to be saved mustn't bring it back.
        controller.textView.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
        controller.deleteNotePermanently()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        expect(notes.store.note(id) == nil)
        expect(!FileManager.default.fileExists(atPath: notes.store.fileURL(for: id).path))
        expect(controller.window?.isVisible != true)
        let fresh = NoteStore(directory: directory)
        fresh.load()
        expect(fresh.note(id) == nil)
    }
}

@MainActor
let exportChecks: [(String, () throws -> Void)] = [
    ("ExportTests.markdownSpellsOutTheNote", { ExportTests().markdownSpellsOutTheNote() }),
    ("ExportTests.emphasisKeepsSpacesOutsideTheMarks", { ExportTests().emphasisKeepsSpacesOutsideTheMarks() }),
    ("ExportTests.exportedTablesAndWidgetsAreText", { ExportTests().exportedTablesAndWidgetsAreText() }),
    ("ExportTests.fileNamesComeFromTitlesWithoutClashing", { ExportTests().fileNamesComeFromTitlesWithoutClashing() }),
    ("ExportTests.writesEveryNoteIntoAFolder", { try ExportTests().writesEveryNoteIntoAFolder() }),
    ("ExportTests.formatPickerOffersOtherExtensions", { ExportTests().formatPickerOffersOtherExtensions() }),
    ("ExportTests.saveShowsAToastAndTheMoreMenuExports", { ExportTests().saveShowsAToastAndTheMoreMenuExports() }),
    ("ExportTests.moreMenuDeletesTheNoteForGood", { ExportTests().moreMenuDeletesTheNoteForGood() }),
]
