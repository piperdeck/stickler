import AppKit

/// Owns the open note windows and moves notes between the desktop and the archive.
public final class NotesController {
    public let store: NoteStore
    private var controllers: [UUID: NoteWindowController] = [:]
    private var archiveController: ArchiveWindowController?

    public init(store: NoteStore) {
        self.store = store
        NoteTextView.noteLinks = self
    }

    public var hasOpenNotes: Bool { !controllers.isEmpty }

    // MARK: Launch

    public func start() {
        store.load()
        ImageStore.shared = ImageStore(directory: ImageStore.directory(besideNotesIn: store.directory))
        // Images no note uses any more (deleted, or in notes deleted from the archive) go at
        // launch, when no undo can bring them back. Not if some note couldn't be read, though.
        if !store.hadUnreadableNotes {
            ImageStore.shared.removeUnused(keeping: Set(store.notes.values.flatMap(\.imageFiles)))
        }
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
        let settings = Settings.shared
        var note = Note(fontSize: settings.defaultFontSize, color: settings.defaultColor, font: settings.defaultFont)
        let others = controllers.values.compactMap { $0.window?.frame }
        if let key = keyNoteController, let window = key.window {
            // Beside the note being used, or as near to it as there's room.
            let frame = window.frame
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? frame
            let size = Self.fitting(settings.defaultNoteSize, in: visible)
            let preferred = NSPoint(x: frame.maxX + Self.noteGap, y: frame.maxY - size.height)
            note.frame = Self.freeSpot(for: size, near: preferred, in: visible, avoiding: others)
        } else {
            let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let size = Self.fitting(settings.defaultNoteSize, in: visible)
            let preferred = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 120)
            note.frame = Self.freeSpot(for: size, near: preferred, in: visible, avoiding: others)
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
        note.frame = Self.onScreen(note.frame ?? NSRect(origin: .zero, size: Settings.shared.defaultNoteSize))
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

    /// Space left between a new note and the notes around it.
    static let noteGap: CGFloat = 12

    /// Where to put a new note of `size`: the spot nearest `preferred` that covers no other
    /// note, or failing that, the one that covers the least. Always on screen.
    static func freeSpot(for size: NSSize, near preferred: NSPoint, in visible: NSRect, avoiding others: [NSRect]) -> NSRect {
        let bounds = visible.insetBy(dx: 8, dy: 8)
        let maxX = max(bounds.minX, bounds.maxX - size.width), maxY = max(bounds.minY, bounds.maxY - size.height)
        func clamp(_ p: NSPoint) -> NSPoint {
            NSPoint(x: min(max(p.x, bounds.minX), maxX), y: min(max(p.y, bounds.minY), maxY))
        }
        // Candidates: the preferred spot, spots snug against each note, and a grid over the screen.
        var candidates = [clamp(preferred)]
        for other in others {
            let o = other.insetBy(dx: -noteGap, dy: -noteGap)
            candidates += [NSPoint(x: o.maxX, y: other.maxY - size.height), NSPoint(x: o.minX - size.width, y: other.maxY - size.height),
                           NSPoint(x: other.minX, y: o.minY - size.height), NSPoint(x: other.minX, y: o.maxY)].map(clamp)
        }
        let step: CGFloat = 24
        var y = maxY
        while y >= bounds.minY {
            var x = bounds.minX
            while x <= maxX {
                candidates.append(NSPoint(x: x, y: y))
                x += step
            }
            y -= step
        }
        func covered(_ p: NSPoint) -> CGFloat {
            let rect = NSRect(origin: p, size: size).insetBy(dx: -noteGap / 2, dy: -noteGap / 2)
            return others.reduce(0) { total, other in
                let overlap = rect.intersection(other)
                return total + (overlap.isNull ? 0 : overlap.width * overlap.height)
            }
        }
        func distance(_ p: NSPoint) -> CGFloat { hypot(p.x - preferred.x, p.y - preferred.y) }
        let best = candidates.min { a, b in
            let ca = covered(a), cb = covered(b)
            return ca != cb ? ca < cb : distance(a) < distance(b)
        } ?? clamp(preferred)
        return NSRect(origin: best, size: size)
    }

    /// Keeps a saved frame reachable if the display layout changed since it was stored.
    /// `size`, made no bigger than the screen area it goes on (less a small margin).
    static func fitting(_ size: NSSize, in visible: NSRect) -> NSSize {
        let room = visible.insetBy(dx: 8, dy: 8).size
        return NSSize(width: max(min(size.width, room.width), NoteWindowController.minContentSize.width),
                      height: max(min(size.height, room.height), NoteWindowController.minContentSize.height))
    }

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

    /// Brings a note to the front, restoring it from the archive if need be, and shows the
    /// heading `heading` names (its anchor, or its Markdown name or text), if it's given.
    /// Used by stickler://note/<id> and stickler://note/<id>#<heading> links.
    @discardableResult
    public func open(_ id: UUID, heading: String? = nil) -> Bool {
        if controllers[id] == nil, let note = store.note(id) {
            if note.isArchived { restore([id]) } else { show(note, makeKey: true) }
        }
        guard let controller = controllers[id] else { return false }
        controller.reveal(heading: heading)
        return true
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

// MARK: - Links to notes and headings

extension NotesController: NoteLinkProvider {
    nonisolated(unsafe) private static var resolvingTitles = Set<UUID>()

    /// A note's headings: from its window while it's open, so they're always up to date.
    private func headings(of id: UUID) -> [NoteHeading]? {
        if let controller = controllers[id] { return controller.textView.headings }
        return store.note(id).map(HeadingLinks.headings(of:))
    }

    private func title(of id: UUID) -> String? {
        guard let title = controllers[id]?.liveTitle ?? store.note(id)?.title else { return nil }
        return title.isEmpty ? "New Note" : title
    }

    func linkTitle(for target: NoteLinkTarget) -> LinkTitle? {
        // A note whose title holds a link to a note whose title links back can't go round forever.
        guard !NotesController.resolvingTitles.contains(target.note) else { return nil }
        NotesController.resolvingTitles.insert(target.note)
        defer { NotesController.resolvingTitles.remove(target.note) }
        guard let note = title(of: target.note) else { return nil }
        guard let fragment = target.fragment else { return LinkTitle(note: note) }
        guard let heading = headings(of: target.note).flatMap({ HeadingLinks.resolve(fragment, in: $0) }) else { return nil }
        return LinkTitle(note: note, heading: heading.text)
    }

    func open(_ target: NoteLinkTarget) -> Bool { open(target.note, heading: target.fragment) }

    func linkableNotes() -> [LinkableNote] {
        let open = store.openNotes
            .filter { note in
                controllers[note.id].map { !$0.textView.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    ?? !note.isBlank
            }
            .compactMap { note -> LinkableNote? in
                guard let title = title(of: note.id) else { return nil }
                return LinkableNote(id: note.id, title: title, isArchived: false, headings: headings(of: note.id) ?? [])
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let archived = store.archivedNotes.filter { !$0.isBlank }.prefix(50).map { note in
            LinkableNote(id: note.id, title: note.title.isEmpty ? "New Note" : note.title, isArchived: true,
                         headings: HeadingLinks.headings(of: note))
        }
        return open + archived
    }

    func anchor(for heading: NoteHeading, inNote id: UUID) -> String? {
        if let controller = controllers[id] { return controller.textView.ensureAnchor(forParagraphAt: heading.location) }
        guard var note = store.note(id) else { return nil }
        if let existing = HeadingLinks.headings(of: note).first(where: { $0.location == heading.location })?.anchor { return existing }
        let anchor = HeadingLinks.newAnchorID()
        note.anchors.append(NoteAnchor(location: heading.location, id: anchor))
        note.anchors.sort { $0.location < $1.location }
        store.save(note)
        return anchor
    }
}
