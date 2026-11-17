import AppKit

public final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    static let defaultSize = NSSize(width: 280, height: 250)
    static let minContentSize = NSSize(width: 150, height: 70)

    public private(set) var note: Note
    public let textView: NoteTextView
    private let store: NoteStore
    weak var notes: NotesController?

    private var isDirty = false
    private let chrome: NoteChromeView
    /// Margin between the text and the note's edge, the same on all four sides.
    static let margin: CGFloat = 14

    init(note: Note, store: NoteStore) {
        self.note = note
        self.store = store
        let frame = note.frame ?? NSRect(origin: .zero, size: Self.defaultSize)

        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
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
        window.animationBehavior = .documentWindow

        // The text runs under the (hidden) title bar, so the margin can be even all round.
        let contentSize = window.contentRect(forFrameRect: window.frame).size
        chrome = NoteChromeView(frame: NSRect(origin: .zero, size: contentSize))
        chrome.barHeight = max(window.frame.height - window.contentLayoutRect.height, 22)
        chrome.hotZoneHeight = Self.margin

        let scroll = NSScrollView(frame: chrome.bounds)
        scroll.autoresizingMask = [.width, .height]
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.contentView.automaticallyAdjustsContentInsets = false
        scroll.contentView.contentInsets = NSEdgeInsetsZero
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .automatic

        textView = NoteTextView(frame: NSRect(origin: .zero, size: scroll.contentSize), fontSize: CGFloat(note.fontSize))
        textView.textContainerInset = NSSize(width: Self.margin, height: Self.margin - 3)
        scroll.documentView = textView
        chrome.addSubview(scroll)
        chrome.installBar()
        window.contentView = chrome
        window.initialFirstResponder = textView

        super.init(window: window)
        window.delegate = self
        textView.delegate = self
        textView.setContent(NoteDocument.attributedString(text: note.text, bold: note.bold, italic: note.italic))

        configureTitlebar()
        updateTitle()
        window.level = note.floating ? .floating : .normal
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Chrome

    private var closeButton: NSButton? { window?.standardWindowButton(.closeButton) }

    /// The title bar, close button included, stays hidden until the pointer reaches the top
    /// edge of the note, and hides again once it leaves the bar.
    private func configureTitlebar() {
        guard let window else { return }
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        closeButton?.alphaValue = 0
        chrome.onHoverChange = { [weak self] visible in self?.setTitleBarVisible(visible) }
    }

    public var isTitleBarVisible: Bool { chrome.isBarVisible }

    func setTitleBarVisible(_ visible: Bool, animated: Bool = true) {
        chrome.setBarVisible(visible, animated: animated)
        textView.coveredTopHeight = visible ? chrome.barHeight : 0
        guard let closeButton else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = visible ? 0.12 : 0.25
                closeButton.animator().alphaValue = visible ? 1 : 0
            }
        } else {
            closeButton.alphaValue = visible ? 1 : 0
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
        note.frame = window?.frame ?? note.frame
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

    public func windowDidResize(_ notification: Notification) { scheduleSave() }

    public func windowDidResignKey(_ notification: Notification) { saveNow() }

    public func windowDidBecomeKey(_ notification: Notification) {
        // A note that opens with the pointer at its top edge never gets a mouse-entered event.
        if let window {
            let p = chrome.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            if chrome.hotZone.contains(p) { setTitleBarVisible(true) }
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
            return size < NoteStyle.sizes.last!
        case #selector(makeTextSmaller(_:)):
            return size > NoteStyle.sizes.first!
        case #selector(makeTextStandardSize(_:)):
            return size != CGFloat(Note.defaultFontSize)
        case #selector(toggleFloating(_:)):
            item.state = window?.level == .floating ? .on : .off
            return true
        default:
            return true
        }
    }
}

/// The note's content view: the scrolling text, with the title bar laid over its top edge.
final class NoteChromeView: NSView {
    /// Height of the strip along the top edge that brings up the title bar.
    var hotZoneHeight: CGFloat = 14
    var barHeight: CGFloat = 28 { didSet { bar.frame = barFrame } }
    var onHoverChange: ((Bool) -> Void)?
    private(set) var isBarVisible = false
    private let bar = NoteTitleBar()
    private var areas: [NSTrackingArea] = []

    var hotZone: NSRect { NSRect(x: 0, y: bounds.maxY - hotZoneHeight, width: bounds.width, height: hotZoneHeight) }
    private var barFrame: NSRect { NSRect(x: 0, y: bounds.maxY - barHeight, width: bounds.width, height: barHeight) }

    /// Adds the bar above everything else; call after adding the scroll view.
    func installBar() {
        bar.frame = barFrame
        bar.autoresizingMask = [.width, .minYMargin]
        bar.alphaValue = 0
        bar.isHidden = true
        addSubview(bar)
    }

    func setBarVisible(_ visible: Bool, animated: Bool) {
        guard visible != isBarVisible else { return }
        isBarVisible = visible
        if visible { bar.isHidden = false }
        let finish = { [weak self] in
            guard let self, !self.isBarVisible else { return }
            self.bar.isHidden = true
        }
        guard animated else {
            bar.alphaValue = visible ? 1 : 0
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = visible ? 0.12 : 0.25
            bar.animator().alphaValue = visible ? 1 : 0
        }, completionHandler: finish)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        areas.forEach(removeTrackingArea)
        areas = [("hot", hotZone), ("bar", barFrame)].map { name, rect in
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways],
                                      owner: self, userInfo: ["zone": name])
            addTrackingArea(area)
            return area
        }
    }

    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea?.userInfo?["zone"] as? String == "hot" { onHoverChange?(true) }
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea?.userInfo?["zone"] as? String == "bar" { onHoverChange?(false) }
    }
}

/// The bar behind the close button. Dragging it moves the note.
final class NoteTitleBar: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func draw(_ dirtyRect: NSRect) {
        Theme.titleBar.setFill()
        bounds.fill()
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
