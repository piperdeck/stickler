import AppKit
@testable import SticklerKit

/// `#tags`: what counts as one, how they're shown, offered, searched and copied.
@MainActor
struct TagTests {
    /// The names of the tag objects in an editor, in order.
    private func tagNames(_ e: Editor) -> [String] {
        NoteDocument.tagAttachments(in: e.view.textStorage!).map(\.1.name)
    }

    func findsTagsButNotHeadingsOrCode() {
        expect(TagParser.tags(in: "#work and #home-life, (#x1) #work") == ["work", "home-life", "x1"])
        // A heading has a space after its marks; an address or a word with # inside isn't a tag.
        expect(TagParser.tags(in: "# Heading\n## Sub\nC#sharp a.com/#top") == [])
        // Numbers alone aren't tags, and a trailing dash isn't part of one.
        expect(TagParser.tags(in: "issue #42 and #2024plan #todo-") == ["2024plan", "todo"])
        // Nothing in code is a tag.
        expect(TagParser.tags(in: "`#notag` #yes\n```\n#code\n```\n• #listed") == ["yes", "listed"])
        // A heading can hold tags.
        expect(TagParser.tags(in: "# Plans #trip") == ["trip"])
        expect(Note(text: "a #Trip\nb").tags == ["Trip"])
    }

    /// A typed tag stays text while it's being typed, and becomes one object when it's finished.
    func typedTagsBecomeObjects() {
        let e = Editor()
        e.type("a #tag")
        expect(e.text == "a #tag" && tagNames(e).isEmpty)
        e.type(" b")
        expect(e.text == "a \u{FFFC} b" && tagNames(e) == ["tag"])
        // Saved, it's text again.
        expect(e.view.plainText == "a #tag b")
        // Punctuation and Return finish a tag too.
        e.type(" #x.\n#y\n")
        expect(tagNames(e) == ["tag", "x", "y"])
        expect(e.view.plainText == "a #tag b #x.\n#y\n")
        // Not in code, and not a heading or a number.
        e.type("`#code` # head #42 ")
        expect(tagNames(e) == ["tag", "x", "y"])
    }

    /// A tag never makes its line taller, in body text or a heading.
    func tagsKeepTheirLineHeight() {
        let e = Editor()
        e.type("plain\nwith #tag here\n# Head\n# Head #tag\nend")
        let lm = e.view.layoutManager!
        lm.ensureLayout(for: e.view.textContainer!)
        let ns = e.text as NSString
        func height(_ needle: String) -> CGFloat {
            lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: ns.range(of: needle).location), effectiveRange: nil).height
        }
        expect(tagNames(e) == ["tag", "tag"])
        expect(height("with") == height("plain"))
        expect(height("# Head \u{FFFC}") == height("# Head\n"))
    }

    /// Undo after finishing a tag goes back to typing it, as text.
    func undoingATagLeavesItsText() {
        let e = Editor()
        e.type("a #tag ")
        expect(tagNames(e) == ["tag"])
        e.undo.undo()
        expect(e.text == "a #tag" && tagNames(e).isEmpty)
        // And it isn't made again straight away.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(tagNames(e).isEmpty)
    }

    /// Moving the caret away from a tag being typed finishes it, once the move has settled.
    func movingAwayFinishesATag() {
        let e = Editor()
        e.type("one\ntwo #tag")
        e.select(1)
        expect(tagNames(e).isEmpty)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(tagNames(e) == ["tag"])
        expect(e.caret == 1)
    }

    /// A tag is one character: it's deleted whole, and can't be bold or italic.
    func tagsAreWhole() {
        let e = Editor()
        e.type("x #tag ")
        e.backspace()
        e.backspace()
        expect(e.text == "x " && tagNames(e).isEmpty)
        e.type("#tag more")
        e.select(0, (e.text as NSString).length)
        e.event { e.view.toggleBold(nil) }
        expect(e.view.plainText == "x #tag more")
        expect(e.view.boldSpans == [Span(0, 2), Span(6, 5)])
    }

    /// Loaded, a note's `#tags` are tag objects (not in code), and everything saved, with
    /// every location in it, is as it was.
    func tagsLoadAndSaveAsText() {
        let mark = "\u{FFFC}"
        let text = "#trip ideas \(mark)\n```\n#code\n```\nmore #x"
        let note = Note(text: text, bold: [Span(0, 5), Span(6, 5)],
                        links: [NoteLink(location: 12, url: "https://example.com", title: "Example")])
        let e = Editor()
        e.view.setContent(NoteDocument.attributedString(note))
        expect(tagNames(e) == ["trip", "x"])
        expect(e.view.plainText == text)
        // The tag drops the bold it had as text.
        expect(e.view.boldSpans == [Span(6, 5)])
        expect(e.view.links.map(\.location) == [12])
        expect(NoteDocument.expandedLocation(3, in: e.view.textStorage!) == 7)
    }

    /// Pasted `#tags` become tags, except into code.
    func pastedTagsBecomeTags() {
        let e = Editor()
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.declareTypes([.string], owner: nil)
        pb.setString("see #home and `#code`", forType: .string)
        var pasted = false
        e.event { pasted = e.view.readSelection(from: pb, type: .string) }
        expect(pasted)
        expect(tagNames(e) == ["home"])
        expect(e.view.plainText == "see #home and `#code`")
    }

    func countsTagsAcrossNotes() {
        let counts = TagCount.counting([["Work", "home"], ["work"], ["zoo", "home"], ["alpha"]])
        expect(counts == [TagCount(name: "home", count: 2), TagCount(name: "Work", count: 2),
                          TagCount(name: "alpha", count: 1), TagCount(name: "zoo", count: 1)])
    }

    func typingATagOffersKnownTags() {
        let e = Editor()
        e.view.otherNotesTags = { [["work", "weekend"], ["work"], ["home"]] }
        e.type("Plan #w")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["work", "weekend"])
        expect(e.view.completionMenuContent?.rows.first == CompletionMenu.Row(title: "#work", detail: "2 notes"))
        e.type("e")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["weekend"])
        e.returnKey()
        // Completing makes the tag.
        expect(e.view.plainText == "Plan #weekend" && tagNames(e) == ["weekend"])
        expect(e.view.tagCompletion == nil)
        // A tag typed out in full needs no completing.
        e.type(" #home")
        expect(e.view.tagCompletion == nil)
    }

    /// A `#` typed straight after a tag offers tags too, and the one chosen stays a tag of
    /// its own once saved.
    func hashAfterATagOffersTags() {
        let e = Editor()
        e.view.otherNotesTags = { [["work", "weekend"], ["work"]] }
        e.type("a #home ")
        expect(tagNames(e) == ["home"])
        e.press(#selector(NSResponder.deleteBackward(_:)))
        e.type("#w")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["work", "weekend"])
        e.returnKey()
        expect(tagNames(e) == ["home", "work"])
        expect(e.view.plainText == "a #home #work")
        expect(TagParser.tags(in: e.view.plainText) == ["home", "work"])
    }

    func tagsInThisNoteAreOfferedToo() {
        let e = Editor()
        e.type("#garden\nnext #g")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["garden"])
        expect(e.view.tagCompletion?.matches.first?.count == 1)
    }

    func noTagListInCodeHeadingsOrMidWord() {
        let e = Editor()
        e.view.otherNotesTags = { [["work"]] }
        e.type("`#w")
        expect(e.view.tagCompletion == nil)
        let f = Editor()
        f.view.otherNotesTags = { [["work"]] }
        f.type("C#w")
        expect(f.view.tagCompletion == nil)
        f.type("\n# ")
        expect(f.view.tagCompletion == nil)
        expect(f.view.completionMenuContent == nil)
    }

    func escapePutsTheTagListAway() {
        let e = Editor()
        e.view.otherNotesTags = { [["work", "weekend"]] }
        e.type("#w")
        expect(e.view.tagCompletion != nil)
        e.press(#selector(NSResponder.cancelOperation(_:)))
        expect(e.view.tagCompletion == nil)
        e.type("o")
        expect(e.view.tagCompletion == nil)
        e.type(" #w")
        expect(e.view.tagCompletion != nil)
        // Moving the caret back into a tag doesn't open the list.
        e.press(#selector(NSResponder.cancelOperation(_:)))
        e.select(2)
        expect(e.view.tagCompletion == nil)
    }

    func archiveSearchFiltersByTag() {
        let note = Note(text: "Trip #travel-plans\n`#code`")
        expect(note.matches(["#travel"]))
        expect(note.matches(["#TRAVEL-plans", "trip"]))
        expect(!note.matches(["#plans"]))
        expect(!note.matches(["#code"]))
        // A bare # is just text.
        expect(note.matches(["#"]))
    }

    func tagsCopyAndExportAsPlainText() {
        let text = "#trip ideas\n• pack #gear"
        let note = Note(text: text)
        expect(NoteDocument.markdown(for: note) == "#trip ideas\n- pack #gear\n")
        let e = Editor()
        e.view.setContent(NoteDocument.attributedString(note))
        e.select(0, e.text.utf16.count)
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.declareTypes([.string], owner: nil)
        expect(e.view.writeSelection(to: pb, type: .string))
        expect(pb.string(forType: .string) == "#trip ideas\n- pack #gear")
    }

    func bareHashOffersEveryTag() {
        let e = Editor()
        e.view.otherNotesTags = { [["work", "weekend"], ["work"], ["home"]] }
        e.type("Plan #")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["work", "home", "weekend"])
        e.type("h")
        expect(e.view.tagCompletion?.matches.map(\.name) == ["home"])
        // A heading's `# `, a second `#`, or a `#` mid-word close it or never open it.
        let f = Editor()
        f.view.otherNotesTags = { [["work"]] }
        f.type("#")
        expect(f.view.tagCompletion != nil)
        f.type("#")
        expect(f.view.tagCompletion == nil)
        f.type(" ")
        expect(f.view.tagCompletion == nil)
        f.type("\nC#")
        expect(f.view.tagCompletion == nil)
    }

    /// The archive's Tags menu is greyed out until an archived note has a tag.
    func archiveTagsMenuNeedsTags() {
        let app = AppTests()
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        notes.store.save(Note(text: "no tags here", archivedAt: Date()))
        notes.store.save(Note(text: "open, with #work"))
        let archive = ArchiveWindowController(store: notes.store, notes: notes)
        archive.window?.orderFront(nil)
        expect(!archive.isTagsMenuEnabled)
        let tagged = Note(text: "Trip #travel", archivedAt: Date())
        notes.store.save(tagged)
        expect(archive.isTagsMenuEnabled)
        notes.store.delete(tagged.id)
        expect(!archive.isTagsMenuEnabled)
        archive.window?.close()
    }

    func storeListsTagsOfOtherNotes() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-tags-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = NoteStore(directory: dir)
        let a = Note(text: "#one #two"), b = Note(text: "#two")
        var c = Note(text: "#three")
        c.archivedAt = Date()
        store.save(a)
        store.save(b)
        store.save(c)
        expect(Set(store.tagLists(excluding: a.id).flatMap { $0 }) == ["two", "three"])
        expect(store.tagLists(archivedOnly: true) == [["three"]])
    }
}

@MainActor
let tagChecks: [(String, () throws -> Void)] = [
    ("TagTests.findsTagsButNotHeadingsOrCode", { TagTests().findsTagsButNotHeadingsOrCode() }),
    ("TagTests.typedTagsBecomeObjects", { TagTests().typedTagsBecomeObjects() }),
    ("TagTests.tagsKeepTheirLineHeight", { TagTests().tagsKeepTheirLineHeight() }),
    ("TagTests.undoingATagLeavesItsText", { TagTests().undoingATagLeavesItsText() }),
    ("TagTests.movingAwayFinishesATag", { TagTests().movingAwayFinishesATag() }),
    ("TagTests.tagsAreWhole", { TagTests().tagsAreWhole() }),
    ("TagTests.tagsLoadAndSaveAsText", { TagTests().tagsLoadAndSaveAsText() }),
    ("TagTests.pastedTagsBecomeTags", { TagTests().pastedTagsBecomeTags() }),
    ("TagTests.countsTagsAcrossNotes", { TagTests().countsTagsAcrossNotes() }),
    ("TagTests.typingATagOffersKnownTags", { TagTests().typingATagOffersKnownTags() }),
    ("TagTests.tagsInThisNoteAreOfferedToo", { TagTests().tagsInThisNoteAreOfferedToo() }),
    ("TagTests.hashAfterATagOffersTags", { TagTests().hashAfterATagOffersTags() }),
    ("TagTests.noTagListInCodeHeadingsOrMidWord", { TagTests().noTagListInCodeHeadingsOrMidWord() }),
    ("TagTests.escapePutsTheTagListAway", { TagTests().escapePutsTheTagListAway() }),
    ("TagTests.archiveSearchFiltersByTag", { TagTests().archiveSearchFiltersByTag() }),
    ("TagTests.tagsCopyAndExportAsPlainText", { TagTests().tagsCopyAndExportAsPlainText() }),
    ("TagTests.storeListsTagsOfOtherNotes", { TagTests().storeListsTagsOfOtherNotes() }),
    ("TagTests.bareHashOffersEveryTag", { TagTests().bareHashOffersEveryTag() }),
    ("TagTests.archiveTagsMenuNeedsTags", { TagTests().archiveTagsMenuNeedsTags() }),
]
