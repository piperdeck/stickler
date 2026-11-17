import AppKit

/// Owns the open note windows and moves notes between the desktop and the archive.
public final class NotesController {
    public let store: NoteStore
    private var controllers: [UUID: NoteWindowController] = [:]
    private var archiveController: ArchiveWindowController?
    public let widgets: WidgetPublisher

    public init(store: NoteStore) {
        self.store = store
        widgets = WidgetPublisher(store: store)
    }

    public var hasOpenNotes: Bool { !controllers.isEmpty }

    // MARK: Launch

    public func start() {
        store.load()
        widgets.publish()
        for note in store.openNotes {
            show(note, makeKey: false)
        }
        if store.isFirstLaunch {
            show(makeWelcomeNote(), makeKey: true)
        } else if controllers.isEmpty {
            newNote()
        } else if let front = store.openNotes.last, let window = controllers[front.id]?.window {
            window.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: Opening

    @discardableResult
    public func newNote() -> NoteWindowController {
        var note = Note()
        let size = NoteWindowController.defaultSize
        if let key = keyNoteController, let frame = key.window?.frame {
            note.fontSize = Double(key.textView.style.fontSize)
            note.frame = NSRect(x: frame.minX + 28, y: frame.maxY - 28 - size.height, width: size.width, height: size.height)
        } else {
            let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let offset = CGFloat(controllers.count % 8) * 28
            note.frame = NSRect(x: screen.midX - size.width / 2 + offset,
                                y: screen.maxY - size.height - 120 - offset, width: size.width, height: size.height)
        }
        store.save(note)
        return show(note, makeKey: true)
    }

    @discardableResult
    private func show(_ note: Note, makeKey: Bool) -> NoteWindowController {
        if let existing = controllers[note.id] {
            existing.window?.makeKeyAndOrderFront(nil)
            return existing
        }
        var note = note
        note.frame = Self.onScreen(note.frame ?? NSRect(origin: .zero, size: NoteWindowController.defaultSize))
        let controller = NoteWindowController(note: note, store: store)
        controller.notes = self
        controllers[note.id] = controller
        if makeKey {
            controller.window?.makeKeyAndOrderFront(nil)
        } else {
            controller.window?.orderFront(nil)
        }
        return controller
    }

    private var keyNoteController: NoteWindowController? {
        if let key = NSApp.keyWindow?.windowController as? NoteWindowController { return key }
        return NSApp.orderedWindows.lazy.compactMap { $0.windowController as? NoteWindowController }.first
    }

    /// Keeps a saved frame reachable if the display layout changed since it was stored.
    static func onScreen(_ frame: NSRect) -> NSRect {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return frame }
        let reachable = screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(frame)
            return overlap.width >= 80 && overlap.height >= 40 && frame.maxY <= screen.frame.maxY + 1
        }
        if reachable { return frame }
        let visible = (NSScreen.main ?? screens[0]).visibleFrame
        let size = NSSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
        return NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Archive

    /// Called when a note window is closed: blank notes are discarded, everything else is archived.
    func archive(_ controller: NoteWindowController) {
        var note = controller.finalNote()
        controllers[note.id] = nil
        if note.isBlank {
            store.delete(note.id)
        } else {
            note.archivedAt = Date()
            store.save(note)
        }
    }

    func restore(_ ids: [UUID]) {
        for id in ids {
            guard var note = store.note(id) else { continue }
            note.archivedAt = nil
            store.save(note)
            show(note, makeKey: true)
        }
    }

    func deletePermanently(_ ids: [UUID]) {
        for id in ids {
            controllers[id]?.window?.close()
            controllers[id] = nil
            store.delete(id)
        }
    }

    /// Brings a note to the front, restoring it from the archive if need be. Used when a
    /// widget is clicked.
    public func open(_ id: UUID) {
        if let controller = controllers[id] {
            controller.window?.makeKeyAndOrderFront(nil)
        } else if let note = store.note(id) {
            if note.isArchived { restore([id]) } else { show(note, makeKey: true) }
        }
    }

    // MARK: Widgets

    /// The note shown by a widget slot, whether it's open or archived.
    func note(inWidgetSlot slot: Int) -> Note? {
        if let controller = controllers.values.first(where: { $0.note.widgetSlot == slot }) { return controller.note }
        return store.notes.values.first { $0.widgetSlot == slot }
    }

    /// Shows a note in a widget slot (or none), taking the slot away from any other note.
    func assignWidget(slot: Int?, to controller: NoteWindowController) {
        if let slot {
            for other in store.notes.values where other.widgetSlot == slot && other.id != controller.note.id {
                if let open = controllers[other.id] {
                    open.updateWidgetSlot(nil)
                } else {
                    var updated = other
                    updated.widgetSlot = nil
                    store.save(updated)
                }
            }
        }
        controller.updateWidgetSlot(slot)
    }

    public func showArchive() {
        if archiveController == nil {
            archiveController = ArchiveWindowController(store: store, notes: self)
        }
        archiveController?.showWindow(nil)
        archiveController?.window?.makeKeyAndOrderFront(nil)
    }

    public func saveAll() {
        controllers.values.forEach { $0.saveNow() }
    }

    // MARK: Welcome

    private func makeWelcomeNote() -> Note {
        let text = """
        Welcome to Stickler
        Notes save themselves as you type.
        [x] Open your first note
        [ ] Type -[ to start a checklist
        [ ] Click a circle to check it off
        • Type * and a space for a bullet
        \t• Tab indents, Shift-Tab outdents
        ⌘B is bold, ⌘I is italic, and ⌘+ or ⌘− resizes the text.
        Close a note to archive it. Find it again with ⇧⌘A.
        """
        let ns = text as NSString
        var note = Note(text: text)
        note.bold = [Span(ns.range(of: "Welcome to Stickler")), Span(ns.range(of: "bold"))]
        note.italic = [Span(ns.range(of: "italic"))]
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let size = NSSize(width: 340, height: 330)
        note.frame = NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2 + 60,
                            width: size.width, height: size.height)
        store.save(note)
        return note
    }
}
