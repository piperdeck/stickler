import AppKit
@testable import SticklerKit

/// `#tags`: what counts as one, how they're shown, offered, searched and copied.
@MainActor
struct TagTests {
    private func tagTexts(_ text: String) -> [String] {
        let e = Editor()
        e.view.setContent(NoteDocument.attributedString(text: text, bold: [], italic: []))
        let ns = e.text as NSString
        var found: [String] = []
        e.view.textStorage!.enumerateAttribute(.stTag, in: NSRange(location: 0, length: ns.length)) { value, range, _ in
            if value != nil { found.append(ns.substring(with: range)) }
        }
        return found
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

    func tagsAreMarkedForDisplay() {
        expect(tagTexts("Plan #trip today\n# Title #ideas\n`#nope` #yes-") == ["#trip", "#ideas", "#yes"])
        let e = Editor()
        e.type("a #tag")
        expect(e.attribute(.stTag, at: 2) != nil)
        // Typing on after a tag isn't part of it once there's a space.
        e.type(" more")
        expect(e.attribute(.stTag, at: e.text.utf16.count - 1) == nil)
        expect(e.view.typingAttributes[.stTag] == nil)
    }

    /// A tag keeps room beside it for its border: after it, after the character before it,
    /// or, opening a paragraph, in the paragraph's first-line indent.
    func tagsKeepRoomForTheirBorder() {
        let e = Editor()
        e.type("a #tag b\n#first\n• #item")
        let ns = e.text as NSString
        expect(e.attribute(.kern, at: 1) as? CGFloat == NoteStyle.tagSpace)
        expect(e.attribute(.kern, at: 5) as? CGFloat == NoteStyle.tagSpace)
        expect(e.attribute(.kern, at: 6) == nil)
        let first = ns.range(of: "#first").location
        let style = e.attribute(.paragraphStyle, at: first) as? NSParagraphStyle
        expect(style?.firstLineHeadIndent == NoteStyle.tagSpace)
        expect(e.attribute(.kern, at: first) == nil)
        // After a marker, its own room and the tag's add up.
        let item = ns.range(of: "#item").location
        let markerKern = e.view.style.kern(for: .bullet)
        expect(e.attribute(.kern, at: item - 1) as? CGFloat == markerKern + NoteStyle.tagSpace)
        // None of it is typed on with the next character.
        expect(e.view.typingAttributes[.kern] == nil)
    }

    func tagHashIsFaded() {
        let e = Editor()
        e.type("a #tag\n[x] done #tag")
        expect(e.attribute(.foregroundColor, at: 2) as? NSColor == Theme.tagHash)
        expect(e.attribute(.foregroundColor, at: 3) as? NSColor != Theme.tagHash)
        // A checked item is faded all over, its tags included.
        let checked = (e.text as NSString).range(of: "#tag", options: .backwards).location
        expect(e.attribute(.foregroundColor, at: checked) as? NSColor != Theme.tagHash)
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
        expect(e.text == "Plan #weekend")
        expect(e.view.tagCompletion == nil)
        // A tag typed out in full needs no completing.
        e.type(" #home")
        expect(e.view.tagCompletion == nil)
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
    ("TagTests.tagsAreMarkedForDisplay", { TagTests().tagsAreMarkedForDisplay() }),
    ("TagTests.tagHashIsFaded", { TagTests().tagHashIsFaded() }),
    ("TagTests.tagsKeepRoomForTheirBorder", { TagTests().tagsKeepRoomForTheirBorder() }),
    ("TagTests.countsTagsAcrossNotes", { TagTests().countsTagsAcrossNotes() }),
    ("TagTests.typingATagOffersKnownTags", { TagTests().typingATagOffersKnownTags() }),
    ("TagTests.tagsInThisNoteAreOfferedToo", { TagTests().tagsInThisNoteAreOfferedToo() }),
    ("TagTests.noTagListInCodeHeadingsOrMidWord", { TagTests().noTagListInCodeHeadingsOrMidWord() }),
    ("TagTests.escapePutsTheTagListAway", { TagTests().escapePutsTheTagListAway() }),
    ("TagTests.archiveSearchFiltersByTag", { TagTests().archiveSearchFiltersByTag() }),
    ("TagTests.tagsCopyAndExportAsPlainText", { TagTests().tagsCopyAndExportAsPlainText() }),
    ("TagTests.storeListsTagsOfOtherNotes", { TagTests().storeListsTagsOfOtherNotes() }),
    ("TagTests.bareHashOffersEveryTag", { TagTests().bareHashOffersEveryTag() }),
    ("TagTests.archiveTagsMenuNeedsTags", { TagTests().archiveTagsMenuNeedsTags() }),
]
