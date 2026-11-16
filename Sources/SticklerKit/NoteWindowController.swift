import AppKit

/// A note window. Double-clicking its title bar collapses it, like a window shade.
final class NoteWindow: NSWindow {
    var onTitlebarDoubleClick: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, event.clickCount == 2, let content = contentView,
           event.locationInWindow.y > content.frame.maxY, !isOverCloseButton(event) {
            onTitlebarDoubleClick?()
            return
        }
        super.sendEvent(event)
    }

    private func isOverCloseButton(_ event: NSEvent) -> Bool {
        guard let button = standardWindowButton(.closeButton), let parent = button.superview else { return false }
        return button.frame.insetBy(dx: -4, dy: -4).contains(parent.convert(event.locationInWindow, from: nil))
    }
}

public final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    static let defaultSize = NSSize(width: 280, height: 250)
    static let minContentSize = NSSize(width: 150, height: 70)

    public private(set) var note: Note
    public let textView: NoteTextView
    private let store: NoteStore
    weak var notes: NotesController?

    private var isDirty = false
    private var isCollapsed = false
    private var expandedHeight: CGFloat
    private var hoverArea: NSTrackingArea?

    init(note: Note, store: NoteStore) {
        self.note = note
        self.store = store
        let frame = note.frame ?? NSRect(origin: .zero, size: Self.defaultSize)
        expandedHeight = frame.height

        let window = NoteWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                backing: .buffered, defer: true)
        window.setFrame(frame, display: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = Theme.paper
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.contentMinSize = Self.minContentSize
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .documentWindow

        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: window.contentLayoutRect.size))
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .automatic

        textView = NoteTextView(frame: NSRect(origin: .zero, size: scroll.contentSize), fontSize: CGFloat(note.fontSize))
        scroll.documentView = textView
        window.contentView = scroll
        window.initialFirstResponder = textView

        super.init(window: window)
        window.delegate = self
        window.onTitlebarDoubleClick = { [weak self] in self?.toggleCollapsed(nil) }
        textView.delegate = self
        textView.setContent(NoteDocument.attributedString(text: note.text, bold: note.bold, italic: note.italic))

        configureTitlebar()
        updateTitle()
        window.level = note.floating ? .floating : .normal
        if note.collapsed { setCollapsed(true, animate: false) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Chrome

    private var closeButton: NSButton? { window?.standardWindowButton(.closeButton) }

    private func configureTitlebar() {
        guard let window else { return }
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        closeButton?.alphaValue = 0
        // The close button only appears while the pointer is over the note.
        if let frameView = window.contentView?.superview {
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            frameView.addTrackingArea(area)
            hoverArea = area
        }
    }

    public override func mouseEntered(with event: NSEvent) { setCloseButtonVisible(true) }
    public override func mouseExited(with event: NSEvent) { setCloseButtonVisible(false) }

    private func setCloseButtonVisible(_ visible: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = visible ? 0.12 : 0.25
            closeButton?.animator().alphaValue = visible ? 1 : 0
        }
    }

    private func updateTitle() {
        let title = Note(text: textView.plainText).title
        window?.title = title.isEmpty ? "New Note" : String(title.prefix(80))
    }

    // MARK: Saving

    /// Copies the live editor and window state into the note.
    private func syncNote() {
        note.text = textView.plainText
        note.bold = textView.boldSpans
        note.italic = textView.italicSpans
        note.fontSize = Double(textView.style.fontSize)
        note.frame = expandedFrame
        note.collapsed = isCollapsed
        note.floating = window?.level == .floating
    }

    private func scheduleSave() {
        isDirty = true
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveNow), object: nil)
        perform(#selector(saveNow), with: nil, afterDelay: 0.4, inModes: [.common])
    }

    /// Writes the note to disk if anything changed. Safe to call at any time.
    @objc public func saveNow() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveNow), object: nil)
        guard isDirty else { return }
        syncNote()
        if store.save(note) { isDirty = false }
    }

    /// Final state for archiving, with any pending edits folded in.
    func finalNote() -> Note {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveNow), object: nil)
        syncNote()
        isDirty = false
        return note
    }

    public func textDidChange(_ notification: Notification) {
        note.modifiedAt = Date()
        updateTitle()
        scheduleSave()
    }

    // MARK: Window delegate

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        notes?.archive(self)
        return true
    }

    public func windowDidMove(_ notification: Notification) { scheduleSave() }

    public func windowDidResize(_ notification: Notification) {
        if !isCollapsed, let window { expandedHeight = window.frame.height }
        scheduleSave()
    }

    public func windowDidResignKey(_ notification: Notification) { saveNow() }

    public func windowDidBecomeKey(_ notification: Notification) {
        // A note that opens under the pointer never gets a mouse-entered event.
        if let window, window.frame.contains(NSEvent.mouseLocation) { setCloseButtonVisible(true) }
    }

    // MARK: Collapse

    private var titlebarHeight: CGFloat {
        guard let window else { return 28 }
        return window.frameRect(forContentRect: .zero).height
    }

    private var expandedFrame: NSRect? {
        guard let frame = window?.frame else { return note.frame }
        guard isCollapsed else { return frame }
        return NSRect(x: frame.minX, y: frame.maxY - expandedHeight, width: frame.width, height: expandedHeight)
    }

    @objc public func toggleCollapsed(_ sender: Any?) {
        setCollapsed(!isCollapsed, animate: true)
        scheduleSave()
    }

    private func setCollapsed(_ collapsed: Bool, animate: Bool) {
        guard let window else { return }
        let frame = window.frame
        if collapsed {
            if !isCollapsed { expandedHeight = frame.height }
            isCollapsed = true
            window.makeFirstResponder(nil)
            window.contentMinSize = NSSize(width: Self.minContentSize.width, height: 0)
            window.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 0)
            let height = titlebarHeight
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height),
                            display: true, animate: animate)
            window.titleVisibility = .visible
        } else {
            isCollapsed = false
            window.titleVisibility = .hidden
            window.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            let height = max(expandedHeight, titlebarHeight + Self.minContentSize.height)
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height),
                            display: true, animate: animate)
            window.contentMinSize = Self.minContentSize
            window.makeFirstResponder(textView)
        }
    }

    // MARK: Menu actions

    @objc public func makeTextBigger(_ sender: Any?) {
        setFontSize(NoteStyle.nextSize(after: textView.style.fontSize))
    }

    @objc public func makeTextSmaller(_ sender: Any?) {
        setFontSize(NoteStyle.previousSize(before: textView.style.fontSize))
    }

    @objc public func makeTextStandardSize(_ sender: Any?) {
        setFontSize(CGFloat(Note.defaultFontSize))
    }

    private func setFontSize(_ size: CGFloat) {
        guard size != textView.style.fontSize else { NSSound.beep(); return }
        textView.style = NoteStyle(fontSize: size)
        textView.scrollRangeToVisible(textView.selectedRange())
        scheduleSave()
    }

    @objc public func toggleFloating(_ sender: Any?) {
        guard let window else { return }
        window.level = window.level == .floating ? .normal : .floating
        scheduleSave()
    }
}

extension NoteWindowController: NSMenuItemValidation {
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let size = textView.style.fontSize
        switch item.action {
        case #selector(makeTextBigger(_:)):
            return !isCollapsed && size < NoteStyle.sizes.last!
        case #selector(makeTextSmaller(_:)):
            return !isCollapsed && size > NoteStyle.sizes.first!
        case #selector(makeTextStandardSize(_:)):
            return !isCollapsed && size != CGFloat(Note.defaultFontSize)
        case #selector(toggleFloating(_:)):
            item.state = window?.level == .floating ? .on : .off
            return true
        case #selector(toggleCollapsed(_:)):
            item.title = isCollapsed ? "Expand Note" : "Collapse Note"
            return true
        default:
            return true
        }
    }
}
