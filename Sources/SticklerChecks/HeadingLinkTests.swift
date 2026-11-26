import AppKit
@testable import SticklerKit

/// Links to headings: in the same note or another one, kept by anchors that survive edits,
/// followed by scrolling to the heading and expanding what hides it.
@MainActor
struct HeadingLinkTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-headings-\(UUID().uuidString)")

    func cleanUp() { try? FileManager.default.removeItem(at: directory) }

    func makeNotes() -> NotesController {
        let notes = NotesController(store: NoteStore(directory: directory))
        notes.store.load()
        return notes
    }

    func type(_ text: String, into view: NoteTextView) {
        for ch in text {
            if ch == "\n" { view.doCommand(by: #selector(NSResponder.insertNewline(_:))); continue }
            view.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func load(_ text: String, into view: NoteTextView) {
        view.setContent(NoteDocument.attributedString(text: text, bold: [], italic: []))
    }

    /// A chip linking to `url`, inserted at the end of the note.
    func insertChip(_ url: String, title: String = "", into view: NoteTextView) -> LinkChip {
        let chip = LinkChip(url: url, title: title)
        view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
        view.insertText(LinkChipAttachment.string(for: chip), replacementRange: view.selectedRange())
        return chip
    }

    func targetsParseAndPrint() {
        let id = UUID()
        let target = try! require(NoteLinkTarget("stickler://note/\(id.uuidString)#habc1234"))
        expect(target.note == id && target.fragment == "habc1234" && target.isHeading)
        expect(target.url == "stickler://note/\(id.uuidString)#habc1234")
        expect(NoteLinkTarget("stickler://note/\(id.uuidString)") == NoteLinkTarget(note: id))
        expect(NoteLinkTarget("stickler://note/\(id.uuidString)#shopping%20list")?.fragment == "shopping list")
        expect(NoteLinkTarget(note: id, fragment: "a b").url.hasSuffix("#a%20b"))
        expect(NoteLinkTarget("https://example.com") == nil)
        expect(NoteLinkTarget("stickler://note/not-an-id") == nil)
    }

    func headingsAreFoundWithSlugs() {
        let note = Note(text: "# Shopping List!\nmilk\n## Tools & Parts\n```\n# not a heading\n```\n## Shopping list\n#tag")
        let headings = HeadingLinks.headings(of: note)
        expect(headings.map(\.text) == ["Shopping List!", "Tools & Parts", "Shopping list"])
        expect(headings.map(\.level) == [1, 2, 2])
        expect(headings.map(\.slug) == ["shopping-list", "tools--parts", "shopping-list-1"])
        // A link names a heading by its anchor, its Markdown name, or its text.
        expect(HeadingLinks.resolve("shopping-list-1", in: headings)?.location == headings[2].location)
        expect(HeadingLinks.resolve("tools & parts", in: headings)?.level == 2)
        expect(HeadingLinks.resolve("nowhere", in: headings) == nil)
    }

    func anchorsSurviveEditsAndSaving() {
        let e = Editor()
        e.load("# Groceries\nmilk\n## Tools")
        let id = try! require(e.view.ensureAnchor(forParagraphAt: 0))
        expect(e.view.anchors == [NoteAnchor(location: 0, id: id)])
        // Retyping the heading's text keeps the anchor, as long as some of it is left.
        e.select(2, 9)
        e.type("Food")
        expect(e.text.hasPrefix("# Food\n"))
        expect(e.view.anchors == [NoteAnchor(location: 0, id: id)])
        expect(e.view.headings.first?.anchor == id)
        // Changing its level too.
        e.select(0)
        e.type("#")
        expect(e.view.anchors == [NoteAnchor(location: 0, id: id)])
        expect(e.view.headings.first?.level == 2 && e.view.headings.first?.anchor == id)
        // What's typed on a new line after it isn't part of it.
        e.select(7)
        e.returnKey()
        e.type("bread")
        expect(e.view.anchors == [NoteAnchor(location: 0, id: id)])
        expect(e.attribute(.stAnchor, at: 8) == nil)
        // Split in two, the first half keeps it.
        e.select(5)
        e.returnKey()
        expect(e.text.hasPrefix("## Fo\nod\nbread"))
        expect(e.view.anchors == [NoteAnchor(location: 0, id: id)])
        // Saved and loaded again.
        let note = Note(text: e.view.plainText, anchors: e.view.anchors)
        let reloaded = NoteDocument.attributedString(note)
        expect(HeadingLinks.anchors(in: reloaded) == [NoteAnchor(location: 0, id: id)])
        expect(reloaded.attribute(.stAnchor, at: 4, effectiveRange: nil) as? String == id)
        expect(reloaded.attribute(.stAnchor, at: 5, effectiveRange: nil) == nil)
    }

    func pastedCopiesDoNotStealTheAnchor() {
        let e = Editor()
        e.load("# Groceries\nmilk\n")
        let id = try! require(e.view.ensureAnchor(forParagraphAt: 0))
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        e.select(0, 12)
        _ = e.view.writeSelection(to: pb, types: [NoteDocument.noteFragmentType])
        // Pasted above the original, the copy has no anchor; the original keeps it.
        e.select(0)
        e.event { _ = e.view.readSelection(from: pb, type: NoteDocument.noteFragmentType) }
        expect(e.text == "# Groceries\n# Groceries\nmilk\n")
        expect(e.view.anchors == [NoteAnchor(location: 12, id: id)])
        // Into another note, it comes along.
        let other = Editor()
        other.event { _ = other.view.readSelection(from: pb, type: NoteDocument.noteFragmentType) }
        expect(other.view.anchors == [NoteAnchor(location: 0, id: id)])
    }

    func followingALinkInTheSameNoteRevealsTheHeading() {
        defer { cleanUp() }
        let notes = makeNotes()
        let controller = notes.newNote()
        let view = controller.textView
        load("# Intro\n## Details\nmore\n# Other\nlast line\n", into: view)
        let details = (view.string as NSString).range(of: "## Details").location
        let anchor = try! require(view.ensureAnchor(forParagraphAt: details))
        // "# Intro" is collapsed, hiding the heading, and "## Details" is collapsed too.
        view.setCollapsed(true, [NSRange(location: details, length: 11)])
        view.setCollapsed(true, [NSRange(location: 0, length: 8)])
        expect(!view.foldedRanges.isEmpty)
        let chip = insertChip(NoteLinkTarget(note: controller.note.id, fragment: anchor).url, into: view)
        expect(chip.displayTitle == "Intro | Details")
        view.open(chip)
        expect(view.foldedRanges.isEmpty)
        expect(view.selectedRange() == NSRange(location: details + 10, length: 0))
        controller.window?.close()
    }

    func chipTitlesFollowTheHeading() {
        defer { cleanUp() }
        let notes = makeNotes()
        let controller = notes.newNote()
        let view = controller.textView
        load("# Groceries\nmilk\n", into: view)
        let anchor = try! require(view.ensureAnchor(forParagraphAt: 0))
        let chip = insertChip(NoteLinkTarget(note: controller.note.id, fragment: anchor).url, into: view)
        expect(chip.displayTitle == "Groceries")
        view.setSelectedRange(NSRange(location: 11, length: 0))
        type(" and more", into: view)
        expect(chip.displayTitle == "Groceries and more")
        // A title of its own stays put.
        chip.title = "Shopping"
        expect(chip.displayTitle == "Shopping")
        // A heading that's gone.
        let gone = LinkChip(url: NoteLinkTarget(note: controller.note.id, fragment: "hmissing").url)
        expect(gone.displayTitle == "Missing Heading")
        controller.window?.close()
    }

    func menuListsHeadingsAndGivesThemAnchors() throws {
        defer { cleanUp() }
        let notes = makeNotes()
        let first = notes.newNote()
        load("# Mine\nbody\n", into: first.textView)
        let second = notes.newNote()
        load("Recipes\n## Soup\n### Stock\n", into: second.textView)
        notes.store.save(Note(text: "# Old Plans\nstuff", archivedAt: Date()))
        var picked: [(String, String)] = []
        let menu = first.textView.linkTargetMenu { picked.append(($0, $1)) }
        let titles = menu.items.map(\.title); print(titles)
        expect(titles.contains("This Note") && titles.contains("Mine") && titles.contains("Other Notes"))
        expect(titles.contains("Recipes") && titles.contains("Archived Notes"))

        // A heading in this note.
        let mine = try require(menu.items.first { $0.title == "Mine" })
        menu.performActionForItem(at: menu.index(of: mine))
        let ownAnchor = try require(first.textView.anchors.first?.id)
        expect(picked.last.map { $0.0 } == NoteLinkTarget(note: first.note.id, fragment: ownAnchor).url)
        expect(picked.last?.1 == "Mine")

        // A heading in another open note, which gets its anchor there.
        let recipes = try require(menu.items.first { $0.title == "Recipes" }?.submenu)
        expect(recipes.items.map(\.title) == ["Whole Note", "", "Soup", "Stock"])
        expect(recipes.items[3].indentationLevel == 2)
        recipes.performActionForItem(at: 3)
        let stock = try require(second.textView.headings.last?.anchor)
        expect(picked.last.map { $0.0 } == NoteLinkTarget(note: second.note.id, fragment: stock).url)
        recipes.performActionForItem(at: 0)
        expect(picked.last.map { $0.0 } == NoteLinkTarget(note: second.note.id).url)
        expect(picked.last?.1 == "Recipes")

        // One in an archived note, saved straight to it.
        let archive = try require(menu.items.first { $0.title == "Archived Notes" }?.submenu)
        let old = try require(archive.items.first { $0.title == "Old Plans" })
        // With nothing but its heading under the title, it still lists the heading.
        let oldMenu = try require(old.submenu)
        oldMenu.performActionForItem(at: 2)
        let archived = try require(notes.store.archivedNotes.first)
        expect(archived.anchors.count == 1)
        expect(picked.last.map { $0.0 } == NoteLinkTarget(note: archived.id, fragment: archived.anchors[0].id).url)
        first.window?.close()
        second.window?.close()
    }

    func followingALinkToAnotherNoteOpensIt() {
        defer { cleanUp() }
        let notes = makeNotes()
        let first = notes.newNote()
        let second = notes.newNote()
        load("# Top\n## Deep\ntext\n", into: second.textView)
        let deep = (second.textView.string as NSString).range(of: "## Deep").location
        let anchor = try! require(second.textView.ensureAnchor(forParagraphAt: deep))
        second.textView.setCollapsed(true, [NSRange(location: 0, length: 6)])
        second.setCollapsed(true, animated: false)
        let chip = insertChip(NoteLinkTarget(note: second.note.id, fragment: anchor).url, into: first.textView)
        expect(chip.displayTitle == "Top | Deep")
        first.textView.open(chip)
        expect(second.isPeeking)
        expect(second.textView.foldedRanges.isEmpty)
        expect(second.textView.selectedRange().location == deep + 7)
        // A link to an archived note brings it back.
        notes.store.save(Note(text: "# Kept\nold", archivedAt: Date()))
        let archived = notes.store.archivedNotes[0]
        let back = insertChip(NoteLinkTarget(note: archived.id, fragment: "kept").url, into: first.textView)
        expect(back.displayTitle == "Kept")
        first.textView.open(back)
        expect(notes.store.note(archived.id)?.isArchived == false)
        let ids = [first.note.id, second.note.id, archived.id]
        for window in NSApp.windows where ids.contains((window.windowController as? NoteWindowController)?.note.id ?? UUID()) {
            window.close()
        }
    }

    func exportedAndCopiedLinks() {
        let id = UUID(), other = UUID()
        let text = "# Shopping List\nsee \u{FFFC} and \u{FFFC}"
        let ns = text as NSString
        let first = ns.range(of: "\u{FFFC}").location
        let note = Note(id: id, text: text,
                        links: [NoteLink(location: first, url: NoteLinkTarget(note: id, fragment: "habc").url, title: ""),
                                NoteLink(location: first + 6, url: NoteLinkTarget(note: other, fragment: "hdef").url, title: "Elsewhere")],
                        anchors: [NoteAnchor(location: 0, id: "habc")])
        let md = NoteDocument.markdown(for: note)
        expect(md == "# Shopping List\nsee [Shopping List](#shopping-list) and [Elsewhere](stickler://note/\(other.uuidString)#hdef)\n")
        // Pasting a link like that makes a chip again.
        let s = NSMutableAttributedString(string: "[Elsewhere](stickler://note/\(other.uuidString)#hdef)")
        NoteDocument.makeChips(in: s)
        expect(NoteDocument.links(in: s).map(\.url) == [NoteLinkTarget(note: other, fragment: "hdef").url])
    }
}

@MainActor
let headingLinkChecks: [(String, () throws -> Void)] = [
    ("HeadingLinkTests.targetsParseAndPrint", { HeadingLinkTests().targetsParseAndPrint() }),
    ("HeadingLinkTests.headingsAreFoundWithSlugs", { HeadingLinkTests().headingsAreFoundWithSlugs() }),
    ("HeadingLinkTests.anchorsSurviveEditsAndSaving", { HeadingLinkTests().anchorsSurviveEditsAndSaving() }),
    ("HeadingLinkTests.pastedCopiesDoNotStealTheAnchor", { HeadingLinkTests().pastedCopiesDoNotStealTheAnchor() }),
    ("HeadingLinkTests.followingALinkInTheSameNoteRevealsTheHeading", { HeadingLinkTests().followingALinkInTheSameNoteRevealsTheHeading() }),
    ("HeadingLinkTests.chipTitlesFollowTheHeading", { HeadingLinkTests().chipTitlesFollowTheHeading() }),
    ("HeadingLinkTests.menuListsHeadingsAndGivesThemAnchors", { try HeadingLinkTests().menuListsHeadingsAndGivesThemAnchors() }),
    ("HeadingLinkTests.followingALinkToAnotherNoteOpensIt", { HeadingLinkTests().followingALinkToAnotherNoteOpensIt() }),
    ("HeadingLinkTests.exportedAndCopiedLinks", { HeadingLinkTests().exportedAndCopiedLinks() }),
    ("HeadingLinkTests.notesTitledByLinksToEachOtherDoNotLoop", { HeadingLinkTests().notesTitledByLinksToEachOtherDoNotLoop() }),
    ("HeadingLinkTests.headingTitlesNameTheirNote", { HeadingLinkTests().headingTitlesNameTheirNote() }),
    ("HeadingLinkTests.typingAnAddressSuggestsNotesAndHeadings", { try HeadingLinkTests().typingAnAddressSuggestsNotesAndHeadings() }),
    ("HeadingLinkTests.copiedLinksPasteAsChips", { try HeadingLinkTests().copiedLinksPasteAsChips() }),
    ("HeadingLinkTests.deadLinksAreMarked", { HeadingLinkTests().deadLinksAreMarked() }),
]

extension HeadingLinkTests {
    func notesTitledByLinksToEachOtherDoNotLoop() {
        defer { cleanUp() }
        let notes = makeNotes()
        let a = notes.newNote(), b = notes.newNote()
        let toB = insertChip(NoteLinkTarget(note: b.note.id).url, into: a.textView)
        _ = insertChip(NoteLinkTarget(note: a.note.id).url, into: b.textView)
        expect(!toB.displayTitle.isEmpty)
        a.window?.close()
        b.window?.close()
    }
}

extension HeadingLinkTests {
    func headingTitlesNameTheirNote() {
        expect(HeadingLinks.title(note: "Recipes", heading: "Soup") == "Recipes | Soup")
        // A heading that's the note's title too is named once.
        expect(HeadingLinks.title(note: "Groceries", heading: "groceries") == "groceries")
        expect(HeadingLinks.title(note: nil, heading: "Soup") == "Soup")
    }

    func typingAnAddressSuggestsNotesAndHeadings() throws {
        defer { cleanUp() }
        let notes = makeNotes()
        let first = notes.newNote()
        load("# Mine\n## Shopping\nbody\n", into: first.textView)
        let second = notes.newNote()
        load("Recipes\n## Soup\n### Stock\n", into: second.textView)
        let all = first.textView.linkSuggestions()
        expect(all.map(\.title) == ["Mine", "Mine | Shopping", "Recipes", "Recipes | Soup", "Recipes | Stock"])

        let titles = { (q: String) in LinkChipEditor.filter(all, by: q).map(\.title) }
        expect(titles("") == [])
        expect(titles("soup") == ["Recipes | Soup"])
        // Every word has to be there, in any order.
        expect(titles("stock rec") == ["Recipes | Stock"])
        // What starts with the query comes first.
        expect(titles("s") == ["Mine | Shopping", "Recipes | Soup", "Recipes | Stock", "Recipes"])
        // Web addresses aren't looked up.
        expect(titles("soup.com") == [] && titles("https://soup") == [])

        // In the editor: typing shows them, Return picks the highlighted one.
        var result: LinkChipEditor.Result?
        let editor = LinkChipEditor(chip: LinkChip(url: ""), isNew: true,
                                    suggestions: { first.textView.linkSuggestions() }) { result = $0 }
        _ = editor.view
        let url = try require(editor.view.firstDescendant { ($0 as? NSTextField)?.placeholderString == "https://" } as? NSTextField)
        url.stringValue = "stock"
        editor.updateSuggestions()
        expect(editor.isShowingSuggestions && editor.shownSuggestions.map(\.title) == ["Recipes | Stock"])
        editor.pickSuggestion(at: 0)
        expect(!editor.isShowingSuggestions)
        let stock = try require(second.textView.headings.last?.anchor)
        expect(url.stringValue == NoteLinkTarget(note: second.note.id, fragment: stock).url)
        editor.cancelOperation(nil)
        expect(result == nil)
        first.window?.close()
        second.window?.close()
    }
}

extension NSView {
    func firstDescendant(where match: (NSView) -> Bool) -> NSView? {
        for sub in subviews {
            if match(sub) { return sub }
            if let found = sub.firstDescendant(where: match) { return found }
        }
        return nil
    }
}

extension HeadingLinkTests {
    func copiedLinksPasteAsChips() throws {
        defer { cleanUp() }
        let notes = makeNotes()
        let first = notes.newNote()
        load("Plans\nintro\n## Later\nmore\n", into: first.textView)
        let ns = first.textView.string as NSString
        // Only headings have links to copy, from anywhere in their line.
        expect(first.textView.linkToHeading(at: ns.range(of: "intro").location) == nil)
        let target = try require(first.textView.linkToHeading(at: ns.range(of: "Later").location + 2))
        expect(target.fragment == first.textView.headings.last?.anchor && target.note == first.note.id)
        let pb = NSPasteboard(name: NSPasteboard.Name("stickler-test-\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        NoteTextView.copyLink(to: target, pasteboard: pb)
        expect(pb.string(forType: .string) == target.url)
        // Pasted into another note, it's a chip titled after the heading.
        let second = notes.newNote()
        _ = second.textView.readSelection(from: pb, type: .string)
        let link = try require(NoteDocument.links(in: second.textView.ownedStorage).first)
        expect(link.url == target.url && link.displayTitle == "Plans | Later")
        first.window?.close()
        second.window?.close()
    }

    func deadLinksAreMarked() {
        defer { cleanUp() }
        let notes = makeNotes()
        let controller = notes.newNote()
        load("# Here\n", into: controller.textView)
        let anchor = controller.textView.ensureAnchor(forParagraphAt: 0)
        let live = LinkChip(url: NoteLinkTarget(note: controller.note.id, fragment: anchor).url, title: "Mine")
        expect(!live.isDeadLink && !LinkChip(url: NoteLinkTarget(note: controller.note.id).url).isDeadLink)
        expect(LinkChip(url: NoteLinkTarget(note: controller.note.id, fragment: "hgone").url, title: "Mine").isDeadLink)
        expect(LinkChip(url: NoteLinkTarget(note: UUID()).url).isDeadLink)
        expect(!LinkChip(url: "https://example.com").isDeadLink)
        controller.window?.close()
    }
}
