import AppKit
import PDFKit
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

    // MARK: PDF

    /// A long note: a heading, a link chip, an address in the text, a table and a collapsed section.
    static func longNote() -> Note {
        var lines = ["# Packing list", "Read \u{FFFC} first", "\u{FFFC}", "• Folded away", "\thidden under it"]
        lines += (1...80).map { "[ ] Item number \($0)" }
        lines.append("See https://example.org/end for more")
        let text = lines.joined(separator: "\n")
        let ns = text as NSString
        var chip = -1, table = -1
        for i in 0..<ns.length where ns.character(at: i) == 0xFFFC { if chip < 0 { chip = i } else { table = i } }
        return Note(text: text, links: [NoteLink(location: chip, url: "https://swift.org", title: "Swift")],
                    tables: [NoteTable(location: table, content: TableContent(cells: [["Day", "Plan"], ["Fri", "Leave early"]]))],
                    collapsed: [ns.range(of: "• Folded away").location], customTitle: "Packing")
    }

    func pdfPaperFollowsTheLocale() {
        expect(NotePDF.paperSize(for: Locale(identifier: "en_US")) == NotePDF.letter)
        expect(NotePDF.paperSize(for: Locale(identifier: "fr_CA")) == NotePDF.letter)
        expect(NotePDF.paperSize(for: Locale(identifier: "en_GB")) == NotePDF.a4)
        expect(NotePDF.paperSize(for: Locale(identifier: "de_DE")) == NotePDF.a4)
    }

    func pdfHasPagesTextAndLinks() throws {
        let data = NotePDF.data(for: Self.longNote(), options: NotePDF.Options(usesNoteColor: false, paperSize: NotePDF.a4))
        let document = try require(PDFDocument(data: data))
        expect(document.pageCount >= 2)
        let page = try require(document.page(at: 0))
        expect(page.bounds(for: .mediaBox).size == NotePDF.a4)
        expect((document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String) == "Packing")
        // Every line is there once, collapsed ones included: none is cut between pages or repeated.
        let text = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
        for n in [1, 40, 80] {
            expect(text.components(separatedBy: "Item number \(n)\n").count == 2 || text.hasSuffix("Item number \(n)"))
        }
        expect(text.contains("hidden under it") && text.contains("Leave early") && text.contains("Packing list"))
        // The chip and the written-out address are clickable.
        let urls = (0..<document.pageCount).flatMap { document.page(at: $0)?.annotations ?? [] }.compactMap(\.url?.absoluteString)
        expect(urls.contains("https://swift.org"))
        expect(urls.contains("https://example.org/end"))
    }

    func pdfPagesBreakBetweenLines() {
        let layout = NotePDF.Layout(note: Self.longNote(), options: NotePDF.Options(paperSize: NotePDF.letter),
                                    appearance: NSAppearance(named: .aqua)!)
        defer { layout.window.close() }
        let pages = layout.pages()
        expect(pages.count >= 2)
        expect(pages.first?.lowerBound == 0 && pages.last.map { abs($0.upperBound - layout.height) < 1 } == true)
        let blocks = layout.blocks()
        for (page, next) in zip(pages, pages.dropFirst()) {
            expect(page.upperBound == next.lowerBound)
            expect(page.upperBound - page.lowerBound <= layout.pageHeight + 0.5)
            expect(!blocks.contains { $0.range.lowerBound < page.upperBound - 0.5 && $0.range.upperBound > page.upperBound + 0.5 })
        }
    }

    func pdfFormatWritesPDFFiles() throws {
        let format = ExportFormatView()
        expect(format.noteColorBox.isHidden && !format.usesNoteColor)
        format.select("pdf")
        expect(format.fileExtension == "pdf" && !format.noteColorBox.isHidden)
        format.noteColorBox.state = .on
        expect(format.usesNoteColor)
        format.select("md")
        expect(format.noteColorBox.isHidden && !format.usesNoteColor)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let written = try NoteExport.write([Note(text: "Todo\n[ ] call", color: .mint), Note(text: "Todo\n[x] done")],
                                           to: directory, ext: "pdf", usesNoteColor: true)
        expect(written.map(\.lastPathComponent) == ["Todo.pdf", "Todo 1.pdf"])
        let data = try Data(contentsOf: written[0])
        expect(data.starts(with: Data("%PDF".utf8)))
        expect(PDFDocument(data: data)?.page(at: 0)?.string?.contains("call") == true)
    }

    /// In dark mode the PDF is still dark text on light paper.
    func pdfIsLightInDarkMode() throws {
        let old = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
        defer { NSApp.appearance = old }
        let data = NotePDF.data(for: Note(text: "Dark text on white\n[x] done", color: .storm))
        let page = try require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)?.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        let rep = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(box.width), pixelsHigh: Int(box.height),
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try require(NSGraphicsContext(bitmapImageRep: rep)).cgContext.drawPDFPage(page)
        var dark = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.3 { dark += 1 }
        }
        expect(rep.colorAt(x: 5, y: 5)?.brightnessComponent ?? 0 > 0.99)
        expect(dark > 30)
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
    ("ExportTests.pdfPaperFollowsTheLocale", { ExportTests().pdfPaperFollowsTheLocale() }),
    ("ExportTests.pdfHasPagesTextAndLinks", { try ExportTests().pdfHasPagesTextAndLinks() }),
    ("ExportTests.pdfPagesBreakBetweenLines", { ExportTests().pdfPagesBreakBetweenLines() }),
    ("ExportTests.pdfFormatWritesPDFFiles", { try ExportTests().pdfFormatWritesPDFFiles() }),
    ("ExportTests.pdfIsLightInDarkMode", { try ExportTests().pdfIsLightInDarkMode() }),
]
