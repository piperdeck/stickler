import AppKit
@testable import SticklerKit

/// Records which menu action a keyboard shortcut reaches.
final class ShortcutRecorder: NSObject {
    var fired: [String] = []
    @objc func makeTextBigger(_ sender: Any?) { fired.append("bigger") }
    @objc func makeTextSmaller(_ sender: Any?) { fired.append("smaller") }
    @objc func makeTextStandardSize(_ sender: Any?) { fired.append("standard") }
    @objc func toggleBold(_ sender: Any?) { fired.append("bold") }
    @objc func toggleItalic(_ sender: Any?) { fired.append("italic") }
    @objc func toggleStrikethrough(_ sender: Any?) { fired.append("strikethrough") }
    @objc func indentLines(_ sender: Any?) { fired.append("indent") }
    @objc func outdentLines(_ sender: Any?) { fired.append("outdent") }
    @objc func toggleChecklist(_ sender: Any?) { fired.append("checklist") }
    @objc func toggleBulletList(_ sender: Any?) { fired.append("bullets") }
    @objc func toggleChecked(_ sender: Any?) { fired.append("checked") }
    @objc func newNote(_ sender: Any?) { fired.append("new") }
    @objc func showArchive(_ sender: Any?) { fired.append("archive") }
    @objc func toggleCode(_ sender: Any?) { fired.append("code") }
    @objc func setHeading(_ sender: Any?) { fired.append("heading\((sender as? NSMenuItem)?.tag ?? -1)") }
    @objc func togglePinned(_ sender: Any?) { fired.append("pin") }
    @objc func editTitle(_ sender: Any?) { fired.append("title") }
    @objc func cycleWindows(_ sender: Any?) { fired.append("cycle") }
    @objc func cycleWindowsBackwards(_ sender: Any?) { fired.append("cycleBack") }
    @objc func saveNote(_ sender: Any?) { fired.append("save") }
    @objc func exportNote(_ sender: Any?) { fired.append("export") }
    @objc func toggleCollapsed(_ sender: Any?) { fired.append("collapse") }
}

@MainActor
struct AppTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-app-\(UUID().uuidString)")

    func makeNotes() -> NotesController {
        NotesController(store: NoteStore(directory: directory))
    }

    func cleanUp() { try? FileManager.default.removeItem(at: directory) }

    func type(_ text: String, into view: NoteTextView) {
        for ch in text {
            if ch == "\n" { view.doCommand(by: #selector(NSResponder.insertNewline(_:))); continue }
            view.insertText(String(ch), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func savedNote(_ id: UUID) -> Note? {
        let fresh = NoteStore(directory: directory)
        fresh.load()
        return fresh.note(id)
    }

    func firstLaunchShowsWelcomeNote() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.start()
        expect(notes.store.openNotes.count == 1)
        expect(notes.store.openNotes.first?.title == "Welcome to Stickler")
    }

    func typingAutosavesWithoutAnyAction() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        type("* milk\neggs", into: controller.textView)
        expect(savedNote(controller.note.id)?.text == "")  // debounce hasn't fired yet
        wait(0.7)
        expect(savedNote(controller.note.id)?.text == "• milk\n• eggs")
    }

    func quitSavesImmediately() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        type("unsaved thought", into: controller.textView)
        controller.textView.setSelectedRange(NSRange(location: 0, length: 7))
        controller.textView.toggleBold(nil)
        notes.saveAll()  // what quitting does
        let saved = savedNote(controller.note.id)
        expect(saved?.text == "unsaved thought")
        expect(saved?.bold == [Span(0, 7)])
    }

    func closingArchivesAndRestoringReopens() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let id = controller.note.id
        type("-[call sam", into: controller.textView)
        let window = controller.window!
        expect(controller.windowShouldClose(window))
        window.close()
        expect(notes.store.openNotes.isEmpty)
        expect(notes.store.archivedNotes.map(\.id) == [id])
        expect(savedNote(id)?.archivedAt != nil)
        expect(savedNote(id)?.text == "[ ] call sam")
        expect(!notes.hasOpenNotes)

        notes.restore([id])
        expect(notes.hasOpenNotes)
        expect(notes.store.archivedNotes.isEmpty)
        expect(savedNote(id)?.archivedAt == nil)

        notes.deletePermanently([id])
        expect(savedNote(id) == nil)
        expect(!notes.hasOpenNotes)
    }

    func closingBlankNoteDiscardsIt() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        type("* ", into: controller.textView)
        _ = controller.windowShouldClose(controller.window!)
        controller.window?.close()
        expect(notes.store.notes.isEmpty)
    }

    func fontSizeIsPerNoteAndPersists() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let a = notes.newNote()
        type("hello", into: a.textView)
        a.makeTextBigger(nil)
        a.makeTextBigger(nil)
        expect(a.textView.style.fontSize == 16)
        let font = a.textView.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as! NSFont
        expect(font.pointSize == 16)
        a.makeTextSmaller(nil)
        expect(a.textView.style.fontSize == 15)
        // Text typed after resizing uses the new size.
        type("!", into: a.textView)
        let typed = a.textView.textStorage!.attribute(.font, at: 5, effectiveRange: nil) as! NSFont
        expect(typed.pointSize == 15)
        notes.saveAll()
        expect(savedNote(a.note.id)?.fontSize == 15)
        a.makeTextStandardSize(nil)
        expect(a.textView.style.fontSize == 14)
    }

    func notesReopenWhereTheyWere() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        type("remember me", into: controller.textView)
        controller.textView.setSelectedRange(NSRange(location: 0, length: 8))
        controller.textView.toggleItalic(nil)
        let screen = NSScreen.main!.visibleFrame
        let frame = NSRect(x: screen.minX + 60, y: screen.minY + 80, width: 320, height: 210)
        controller.window?.setFrame(frame, display: false)
        controller.togglePinned(nil)
        notes.saveAll()

        let relaunched = makeNotes()
        relaunched.start()
        let saved = relaunched.store.openNotes
        expect(saved.count == 1)
        expect(saved.first?.frame == frame)
        expect(saved.first?.pinned == true)
        expect(saved.first?.italic == [Span(0, 8)])
        expect(saved.first?.text == "remember me")
    }

    func shortcutsReachTheRightActions() {
        let menu = MainMenu.build()
        let recorder = ShortcutRecorder()
        func retarget(_ menu: NSMenu) {
            for item in menu.items {
                if let action = item.action, recorder.responds(to: action) { item.target = recorder }
                if let submenu = item.submenu { retarget(submenu) }
            }
        }
        retarget(menu)

        // Events are built from virtual key codes, so the system fills in the characters
        // exactly as it would for a physical key press on the current layout.
        func press(_ keyCode: CGKeyCode, _ flags: CGEventFlags) -> String? {
            recorder.fired = []
            guard let cg = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) else { return nil }
            cg.flags = flags
            guard let event = NSEvent(cgEvent: cg) else { return nil }
            _ = menu.performKeyEquivalent(with: event)
            return recorder.fired.first
        }

        expect(press(24, .maskCommand) == "bigger")                          // ⌘=
        expect(press(24, [.maskCommand, .maskShift]) == "bigger")            // ⌘+
        expect(press(69, [.maskCommand, .maskNumericPad]) == "bigger")       // keypad +
        expect(press(27, .maskCommand) == "smaller")                         // ⌘-
        expect(press(78, [.maskCommand, .maskNumericPad]) == "smaller")      // keypad -
        expect(press(29, .maskCommand) == "standard")                        // ⌘0
        expect(press(11, .maskCommand) == "bold")                            // ⌘B
        expect(press(34, .maskCommand) == "italic")                          // ⌘I
        expect(press(7, [.maskCommand, .maskShift]) == "strikethrough")      // ⇧⌘X
        expect(press(30, .maskCommand) == "indent")                          // ⌘]
        expect(press(33, .maskCommand) == "outdent")                         // ⌘[
        expect(press(37, [.maskCommand, .maskShift]) == "checklist")         // ⇧⌘L
        expect(press(32, [.maskCommand, .maskShift]) == "checked")           // ⇧⌘U
        expect(press(26, [.maskCommand, .maskShift]) == "bullets")           // ⇧⌘7
        expect(press(45, .maskCommand) == "new")                             // ⌘N
        expect(press(0, [.maskCommand, .maskShift]) == "archive")            // ⇧⌘A
        expect(press(8, [.maskCommand, .maskAlternate]) == "code")           // ⌥⌘C
        expect(press(18, [.maskCommand, .maskAlternate]) == "heading1")      // ⌥⌘1
        expect(press(19, [.maskCommand, .maskAlternate]) == "heading2")      // ⌥⌘2
        expect(press(20, [.maskCommand, .maskAlternate]) == "heading3")      // ⌥⌘3
        expect(press(29, [.maskCommand, .maskAlternate]) == "heading0")      // ⌥⌘0
        expect(press(35, [.maskCommand, .maskAlternate]) == "pin")           // ⌥⌘P
        expect(press(17, [.maskCommand, .maskAlternate]) == "title")         // ⌥⌘T
        expect(press(50, .maskCommand) == "cycle")                           // ⌘`
        expect(press(50, [.maskCommand, .maskShift]) == "cycleBack")         // ⇧⌘`
        expect(press(1, .maskCommand) == "save")                             // ⌘S
        expect(press(14, .maskCommand) == "export")                          // ⌘E
        expect(press(8, [.maskCommand, .maskControl]) == "collapse")         // ⌃⌘C
        expect(press(11, [.maskCommand, .maskShift]) == nil)                 // ⇧⌘B is unbound
    }

    /// ⌘` follows how recently windows were used, not the order they opened in, and keeps
    /// going round rather than bouncing between two.
    func windowCycleVisitsEveryWindowInTurn() {
        let a = NSObject(), b = NSObject(), c = NSObject(), d = NSObject()
        let windows = [a, b, c, d]
        // Used most recently: c, then a, then d; b never.
        var recent: [NSObject] = [c, a, d]
        expect(WindowCycle.ordered(windows, byRecency: recent) == [c, a, d, b])
        // From c, ⌘` goes to a, the one used before it, and c goes to the back of the line.
        var visited: [NSObject] = []
        var current = c
        for _ in 0..<4 {
            let line = WindowCycle.ordered(windows, byRecency: recent)
            let next = WindowCycle.target(from: current, in: line)!
            recent = WindowCycle.rotated(line, leaving: current)
            recent.removeAll { $0 === next }
            recent.insert(next, at: 0)
            visited.append(next)
            current = next
        }
        expect(visited == [a, d, b, c])
        // ⇧⌘` goes to the least recently used.
        expect(WindowCycle.target(from: c, in: [c, a, d, b], reversed: true) === b)
        expect(WindowCycle.target(from: nil, in: [c, a]) === c)
        expect(WindowCycle.target(from: a, in: [a]) == nil)
    }

    /// Closing the note in use hands focus to the note used before it, even when a pinned note
    /// floats in front.
    func closingANoteFocusesTheOneUsedBefore() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let pinned = notes.newNote()
        pinned.togglePinned(nil)
        let older = notes.newNote()
        let newest = notes.newNote()
        for controller in [pinned, older, newest] { WindowCycle.used(controller.window!) }
        expect(WindowCycle.candidates.prefix(3).map { $0 } == [newest.window!, older.window!, pinned.window!])
        // The pinned note floats, so it's frontmost, but it isn't next in line.
        expect(WindowCycle.target(from: newest.window, in: WindowCycle.candidates) === older.window)
        pinned.togglePinned(nil)
    }

    /// While a sheet (such as the export panel) or a popover has the focus, the window it
    /// belongs to is still the one in use, so it stays in front of pinned notes.
    func windowWithASheetStaysInUse() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let pinned = notes.newNote()
        pinned.togglePinned(nil)
        defer { pinned.togglePinned(nil) }
        let used = notes.newNote()
        for controller in [pinned, used] { WindowCycle.used(controller.window!) }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        used.window!.beginSheet(sheet)
        wait(0.3)
        sheet.makeKey()
        wait(0.1)
        expect(WindowLevels.windowInUse === used.window)
        used.window!.endSheet(sheet)
    }

    func themeSettingSetsTheAppsAppearance() {
        let defaults = UserDefaults(suiteName: "stickler-test-\(UUID().uuidString)")!
        let settings = Settings(defaults: defaults)
        defer { NSApp.appearance = nil }
        expect(settings.theme == .system)
        settings.theme = .dark
        expect(NSApp.appearance?.name == .darkAqua)
        settings.theme = .light
        expect(NSApp.appearance?.name == .aqua)
        settings.theme = .system
        expect(NSApp.appearance == nil)
        expect(Settings(defaults: defaults).theme == .system)
    }

    func settingsWindowOpensFullyOnScreen() {
        let controller = SettingsWindowController.shared
        controller.show()
        wait(0.5)
        defer { controller.window?.orderOut(nil) }
        guard let window = controller.window, let visible = window.screen?.visibleFrame else { return expect(false) }
        expect(window.frame.height > 200)
        expect(visible.contains(window.frame))
        expect(window.styleMask.contains(.resizable))
        // Switching eases the window to the new tab's size, keeping its top edge, rather than
        // snapping to it; but a taller tab doesn't make the window grow, and scrolls instead.
        let general = window.frame
        for tab in ["Export", "Appearance", "Widgets"] {
            let before = window.frame
            controller.show(tab: tab)
            expect(window.frame == before)
            wait(0.5)
            expect(window.frame.maxY == general.maxY)
            expect(window.frame.height <= general.height && window.frame.height > 150)
            expect(visible.contains(window.frame))
        }
        let widgets = window.frame
        controller.show(tab: "General")
        wait(0.5)
        expect(window.frame == general)
        // Made shorter by hand, it stays that short; a short tab still shrinks it to fit.
        var shorter = general
        shorter.size.height -= 60
        shorter.origin.y += 60
        window.setFrame(shorter, display: false)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
        controller.show(tab: "Widgets")
        wait(0.5)
        expect(window.frame.height == min(shorter.height, widgets.height))
        expect(window.contentMaxSize.height >= window.contentRect(forFrameRect: window.frame).height)
        controller.show(tab: "General")
        wait(0.5)
        expect(window.frame.height == shorter.height)
        // Put back for the next check.
        window.setFrame(general, display: false)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
    }

    func clickingCircleTogglesCheckbox() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let view = controller.textView
        type("-[task one\nsecond", into: view)
        view.layoutManager!.ensureLayout(for: view.textContainer!)

        func click(_ point: NSPoint, _ flags: NSEvent.ModifierFlags = []) {
            let inWindow = view.convert(point, to: nil)
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: inWindow, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: controller.window!.windowNumber, context: nil,
                                           eventNumber: 0, clickCount: 1, pressure: 1)!
            view.mouseDown(with: event)
        }
        let box = view.noteLayoutManager.markerRect(forCharacterAt: 0)!
        let center = NSPoint(x: box.midX + view.textContainerOrigin.x, y: box.midY + view.textContainerOrigin.y)
        let caret = view.selectedRange()
        click(center)
        expect(view.string == "[x] task one\n[ ] second")
        expect(view.selectedRange() == caret)  // toggling doesn't move the caret
        click(center)
        expect(view.string == "[ ] task one\n[ ] second")
        // Text to the right of the circle is not a checkbox hit.
        expect(view.checkboxParagraph(at: NSPoint(x: center.x + 60, y: center.y)) == nil)
        // The second row's circle is its own target.
        let second = view.noteLayoutManager.markerRect(forCharacterAt: 13)!
        expect(second.minY > box.maxY)
        click(NSPoint(x: second.midX + view.textContainerOrigin.x, y: second.midY + view.textContainerOrigin.y))
        expect(view.string == "[ ] task one\n[x] second")
        // Option-click carries the new state down to nested items.
        view.setSelectedRange(NSRange(location: 13, length: 0))
        view.indentLines(nil)
        view.layoutManager!.ensureLayout(for: view.textContainer!)
        expect(view.string == "[ ] task one\n\t[x] second")
        click(center, .option)
        expect(view.string == "[x] task one\n\t[x] second")
        click(center, .option)
        expect(view.string == "[ ] task one\n\t[ ] second")
    }

    func undoStepsThroughRealEventGroups() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let view = controller.textView
        let undo = controller.window!.undoManager!
        expect(undo.groupsByEvent)
        for ch in "* a" {
            type(String(ch), into: view)
            wait(0.02)  // let the event's undo group close, as it does between key presses
        }
        expect(view.string == "• a")
        undo.undo()
        wait(0.02)
        expect(view.string == "• ")
        undo.undo()
        wait(0.02)
        expect(view.string == "* ")  // the shortcut conversion is its own undo step
        undo.undo()
        wait(0.02)
        expect(view.string == "")
        undo.redo()
        undo.redo()
        wait(0.02)
        expect(view.string == "• ")
    }

    func emojiAndOtherScriptsKeepTheirFonts() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let view = controller.textView
        type("* ok 😀 你好", into: view)
        controller.makeTextBigger(nil)
        let storage = view.textStorage!
        storage.ensureAttributesAreFixed(in: NSRange(location: 0, length: storage.length))
        let emojiIndex = (view.string as NSString).range(of: "😀").location
        let emojiFont = storage.attribute(.font, at: emojiIndex, effectiveRange: nil) as! NSFont
        expect(emojiFont.fontName.contains("Emoji"))
        expect(emojiFont.pointSize == 15)
    }

    func pointerOutsideNoteIsLeftAlone() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let window = controller.window!
        let view = controller.textView
        type("-[task", into: view)
        view.layoutManager!.ensureLayout(for: view.textContainer!)
        expect(!window.acceptsMouseMovedEvents)
        func move(_ p: NSPoint) {
            view.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [],
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                     eventNumber: 0, clickCount: 0, pressure: 0)!)
        }
        let box = view.noteLayoutManager.markerRect(forCharacterAt: 0)!
        let center = view.convert(NSPoint(x: box.midX + view.textContainerOrigin.x, y: box.midY + view.textContainerOrigin.y), to: nil)
        NSCursor.arrow.set()
        move(center)
        expect(NSCursor.current == NSCursor.pointingHand)
        move(NSPoint(x: -150, y: center.y))   // straight out of the window
        expect(NSCursor.current == NSCursor.arrow)
        move(NSPoint(x: -150, y: 40))
        expect(NSCursor.current == NSCursor.arrow)
    }

    func titleBarShowsOnlyWhenPointerIsAtTheTop() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        let controller = notes.newNote()
        let window = controller.window!
        let view = controller.textView
        type("First line of the note", into: view)
        let frameView = window.contentView!.superview!
        // Just below the top edge, over the first line of text.
        let top = NSPoint(x: window.frame.width / 2, y: window.frame.height - NoteWindowController.margin - 4)
        func hit() -> NSView? { frameView.hitTest(frameView.convert(top, from: nil)) }
        expect(!controller.isTitleBarVisible)
        expect(hit()?.isDescendant(of: view) == true)
        // NSTextView doesn't let a click move the window, so the frame passes it to the text.
        expect(view.mouseDownCanMoveWindow == false)
        expect(window.standardWindowButton(.closeButton)?.alphaValue == 0)

        controller.setTitleBarVisible(true, animated: false)
        // The bar's free space, left of the buttons, drags the note.
        let bar = controller.chrome.bar
        let free = bar.convert(NSPoint(x: bar.dragRegion.midX, y: bar.bounds.midY), to: nil)
        expect(frameView.hitTest(frameView.convert(free, from: nil)) is NoteTitleBar)
        expect(window.standardWindowButton(.closeButton)?.alphaValue == 1)
        // The text's I-beam must stop where the bar begins.
        expect(view.coveredTopHeight > 0)

        controller.setTitleBarVisible(false, animated: false)
        expect(hit()?.isDescendant(of: view) == true)
        // With the bar down, only the hot zone along the top edge keeps the arrow.
        expect(view.coveredTopHeight == controller.chrome.hotZone.height)

        // The text area reaches the top of the window, under where the title bar was, and
        // nothing pushes the first line down from its margin.
        window.layoutIfNeeded()
        let scroll = view.enclosingScrollView!
        expect(scroll.frame == window.contentView!.bounds)
        expect(window.contentView!.bounds.height == window.frame.height)
        expect(scroll.contentView.bounds.origin == .zero)
        let firstLine = view.convert(NSPoint(x: view.textContainerOrigin.x, y: view.textContainerOrigin.y), to: nil)
        expect(firstLine.x == NoteWindowController.margin)
        expect(window.frame.height - firstLine.y == view.textContainerInset.height)
    }

    func archiveSearchFiltersNotes() {
        defer { cleanUp() }
        let notes = makeNotes()
        notes.store.load()
        notes.store.save(Note(text: "Wifi password\nlakehouse-2024", archivedAt: Date()))
        notes.store.save(Note(text: "Book list\n• Piranesi", archivedAt: Date().addingTimeInterval(-60)))
        notes.store.save(Note(text: "still open"))
        let archive = ArchiveWindowController(store: notes.store, notes: notes)
        let table = archive.window!.contentViewController!.children[0].view.subviews
            .compactMap { ($0 as? NSClipView)?.documentView as? NSTableView }.first!
        expect(table.numberOfRows == 2)
        let field = NSSearchField()
        field.stringValue = "PIRANESI book"
        archive.searchChanged(field)
        expect(table.numberOfRows == 1)
        field.stringValue = "nothing matches this"
        archive.searchChanged(field)
        expect(table.numberOfRows == 0)
    }
}

@MainActor
let appChecks: [(String, () throws -> Void)] = [
    ("AppTests.firstLaunchShowsWelcomeNote", { AppTests().firstLaunchShowsWelcomeNote() }),
    ("AppTests.typingAutosavesWithoutAnyAction", { AppTests().typingAutosavesWithoutAnyAction() }),
    ("AppTests.quitSavesImmediately", { AppTests().quitSavesImmediately() }),
    ("AppTests.closingArchivesAndRestoringReopens", { AppTests().closingArchivesAndRestoringReopens() }),
    ("AppTests.closingBlankNoteDiscardsIt", { AppTests().closingBlankNoteDiscardsIt() }),
    ("AppTests.fontSizeIsPerNoteAndPersists", { AppTests().fontSizeIsPerNoteAndPersists() }),
    ("AppTests.notesReopenWhereTheyWere", { AppTests().notesReopenWhereTheyWere() }),
    ("AppTests.shortcutsReachTheRightActions", { AppTests().shortcutsReachTheRightActions() }),
    ("AppTests.windowCycleVisitsEveryWindowInTurn", { AppTests().windowCycleVisitsEveryWindowInTurn() }),
    ("AppTests.closingANoteFocusesTheOneUsedBefore", { AppTests().closingANoteFocusesTheOneUsedBefore() }),
    ("AppTests.windowWithASheetStaysInUse", { AppTests().windowWithASheetStaysInUse() }),
    ("AppTests.themeSettingSetsTheAppsAppearance", { AppTests().themeSettingSetsTheAppsAppearance() }),
    ("AppTests.settingsWindowOpensFullyOnScreen", { AppTests().settingsWindowOpensFullyOnScreen() }),
    ("AppTests.clickingCircleTogglesCheckbox", { AppTests().clickingCircleTogglesCheckbox() }),
    ("AppTests.undoStepsThroughRealEventGroups", { AppTests().undoStepsThroughRealEventGroups() }),
    ("AppTests.emojiAndOtherScriptsKeepTheirFonts", { AppTests().emojiAndOtherScriptsKeepTheirFonts() }),
    ("AppTests.pointerOutsideNoteIsLeftAlone", { AppTests().pointerOutsideNoteIsLeftAlone() }),
    ("AppTests.titleBarShowsOnlyWhenPointerIsAtTheTop", { AppTests().titleBarShowsOnlyWhenPointerIsAtTheTop() }),
    ("AppTests.archiveSearchFiltersNotes", { AppTests().archiveSearchFiltersNotes() }),
]

