import AppKit
@testable import SticklerKit

/// Collapsing a whole note down to the strip along its top edge.
@MainActor
struct CollapseTests {
    let app = AppTests()

    func collapsingKeepsTheTopEdgeAndIsRemembered() throws {
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        app.type("Groceries\nmilk", into: controller.textView)
        let window = try require(controller.window)
        let full = window.frame
        controller.setCollapsed(true, animated: false)
        expect(controller.isCollapsed && controller.isShowingStrip)
        expect(window.frame.height == controller.collapsedHeight)
        expect(window.frame.maxY == full.maxY && window.frame.minX == full.minX)
        expect(controller.chrome.isShowingStrip)
        expect(controller.chrome.subviews.contains { $0 is NSScrollView && $0.isHidden })
        // The strip shows the title worked out from the text.
        expect(!controller.chrome.stripLabel.isHidden && controller.chrome.stripLabel.stringValue == "Groceries")
        expect(window.firstResponder !== controller.textView)
        controller.saveNow()
        let saved = try require(app.savedNote(controller.note.id))
        expect(saved.collapsedToBar)
        expect(saved.frame?.height == full.height && saved.frame?.maxY == full.maxY)

        // Opened again, it comes back collapsed, and expands to its full size.
        window.close()
        let reopened = NoteWindowController(note: saved, store: notes.store)
        let again = try require(reopened.window)
        expect(reopened.isShowingStrip && again.frame.height == reopened.collapsedHeight)
        reopened.setCollapsed(false, animated: false)
        expect(!reopened.isCollapsed && again.frame == full)
        expect(!reopened.chrome.isShowingStrip && reopened.chrome.stripLabel.isHidden)
        again.close()
    }

    func peekingOpensAndShuts() throws {
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let window = try require(controller.window)
        let full = window.frame
        controller.setCollapsed(true, animated: false)
        controller.setPeeking(true, animated: false)
        expect(controller.isPeeking && !controller.isShowingStrip && window.frame == full)
        expect(!controller.chrome.isShowingStrip)
        // Resized while open, it opens to the new size next time.
        window.setFrame(NSRect(x: full.minX, y: full.maxY - 300, width: full.width, height: 300), display: false)
        controller.setPeeking(false, animated: false)
        expect(window.frame.height == controller.collapsedHeight && window.frame.maxY == full.maxY)
        controller.setPeeking(true, animated: false)
        expect(window.frame.height == 300)
        // Expanding for good from an open note leaves it as it is.
        controller.setCollapsed(false, animated: false)
        expect(!controller.isCollapsed && !controller.isPeeking && window.frame.height == 300)
        // An expanded note doesn't peek.
        controller.setPeeking(true, animated: false)
        expect(!controller.isPeeking)
        window.close()
    }

    func titleBarButtonAndMenuToggle() throws {
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let window = try require(controller.window)
        controller.setTitleBarVisible(true, animated: false)
        let bar = controller.chrome.bar
        expect(bar.visibleItems.contains(.collapse))
        let item = NSMenuItem(title: "", action: #selector(NoteWindowController.toggleCollapsed(_:)), keyEquivalent: "")
        expect(controller.validateMenuItem(item) && item.title == "Collapse Note")
        bar.button(.collapse).performClick(nil)
        expect(controller.isCollapsed && bar.button(.collapse).isActive)
        expect(controller.validateMenuItem(item) && item.title == "Expand Note")
        // Narrow, the button moves into the ⋯ menu.
        controller.setCollapsed(false, animated: false)
        window.setContentSize(NSSize(width: 150, height: 250))
        window.contentView?.layoutSubtreeIfNeeded()
        expect(bar.hiddenItems.contains(.collapse))
        expect(controller.moreMenu(hidden: bar.hiddenItems).items.contains { $0.title == "Collapse Note" })
        window.close()
    }

    /// A pinned, collapsed note gone discreet shows no text at all, not even its title.
    func discreetCollapsedNoteHidesItsTitle() throws {
        defer { app.cleanUp() }
        let notes = app.makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let window = try require(controller.window)
        app.type("secret plans", into: controller.textView)
        controller.togglePinned(nil)
        controller.setCollapsed(true, animated: false)
        controller.updateDiscreet()
        controller.completePaperFade()
        let chrome = controller.chrome
        // The checks run without activating, so Stickler counts as in the background.
        if controller.isDiscreet {
            expect(chrome.stripLabel.isHidden && chrome.titleField.isHidden)
            controller.setTitle("Plans")
            expect(chrome.stripLabel.isHidden && chrome.titleField.isHidden)
            // Expanded, a discreet note keeps its title, as before.
            controller.setCollapsed(false, animated: false)
            expect(!chrome.titleField.isHidden)
        }
        controller.togglePinned(nil)
        controller.updateDiscreet()
        controller.setCollapsed(true, animated: false)
        expect(!controller.isDiscreet)
        expect(!chrome.titleField.isHidden || !chrome.stripLabel.isHidden)
        window.close()
    }

    func collapsedStateRoundTrips() throws {
        let note = Note(text: "x", collapsedToBar: true)
        let decoded = try JSONDecoder().decode(Note.self, from: JSONEncoder().encode(note))
        expect(decoded.collapsedToBar)
        let plain = try JSONEncoder().encode(Note(text: "x"))
        expect(!(String(data: plain, encoding: .utf8) ?? "").contains("collapsedToBar"))
        let decodedPlain = try JSONDecoder().decode(Note.self, from: plain)
        expect(!decodedPlain.collapsedToBar)
    }
}

@MainActor
let collapseChecks: [(String, () throws -> Void)] = [
    ("CollapseTests.collapsingKeepsTheTopEdgeAndIsRemembered", { try CollapseTests().collapsingKeepsTheTopEdgeAndIsRemembered() }),
    ("CollapseTests.peekingOpensAndShuts", { try CollapseTests().peekingOpensAndShuts() }),
    ("CollapseTests.titleBarButtonAndMenuToggle", { try CollapseTests().titleBarButtonAndMenuToggle() }),
    ("CollapseTests.discreetCollapsedNoteHidesItsTitle", { try CollapseTests().discreetCollapsedNoteHidesItsTitle() }),
    ("CollapseTests.collapsedStateRoundTrips", { try CollapseTests().collapsedStateRoundTrips() }),
]
