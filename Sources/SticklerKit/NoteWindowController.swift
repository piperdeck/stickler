import AppKit

public final class NoteWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSTextFieldDelegate {
    static let defaultSize = NSSize(width: 420, height: 375)
    static let minContentSize = NSSize(width: 150, height: 70)

    public private(set) var note: Note
    public let textView: NoteTextView
    private let store: NoteStore
    weak var notes: NotesController?

    private var isDirty = false
    let chrome: NoteChromeView
    /// Margin between the text and the note's edge, the same on all four sides, with room in
    /// it for collapse chevrons.
    static let margin: CGFloat = 18
    /// Height of the strip along the top edge that brings up the title bar.
    static let hotZoneHeight: CGFloat = 14

    init(note: Note, store: NoteStore) {
        self.note = note
        self.store = store
        let frame = note.frame ?? NSRect(origin: .zero, size: Self.defaultSize)

        let window = NoteWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.setFrame(frame, display: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.contentMinSize = Self.minContentSize
        window.animationBehavior = .documentWindow
        // Always see-through, so a pinned note can fade its paper without the window switching
        // to non-opaque at the start of the fade, which redraws it and makes it flicker.
        window.isOpaque = false

        // The text runs under the (hidden) title bar, so the margin can be even all round.
        let contentSize = window.contentRect(forFrameRect: window.frame).size
        chrome = NoteChromeView(frame: NSRect(origin: .zero, size: contentSize))
        chrome.barHeight = max(window.frame.height - window.contentLayoutRect.height, 22)
        chrome.hotZoneHeight = Self.hotZoneHeight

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
        textView.style = NoteStyle(fontSize: CGFloat(note.fontSize), family: note.font)
        textView.textContainerInset = NSSize(width: Self.margin, height: Self.margin - 3)
        scroll.documentView = textView
        chrome.install(scroll: scroll)
        window.contentView = chrome
        window.initialFirstResponder = textView

        super.init(window: window)
        window.delegate = self
        textView.delegate = self
        chrome.bar.controller = self
        chrome.titleField.delegate = self
        chrome.titleField.onDoubleClick = { [weak self] in self?.beginEditingTitle() }
        textView.setContent(NoteDocument.attributedString(note))
        textView.onFoldChange = { [weak self] in self?.scheduleSave() }
        textView.onChipChange = { [weak self] in
            guard let self else { return }
            self.note.modifiedAt = Date()
            self.updateTitle()
            self.scheduleSave()
        }

        configureTitlebar()
        applyColor()
        applyTitle()
        applyLevel()
        refreshBar()
        applySettings()
        chrome.onPointerInsideChange = { [weak self] _ in self?.updateDiscreet() }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(settingsDidChange(_:)), name: Settings.didChange, object: nil)
        for name in [Notification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange,
                     .NSUndoManagerDidRedoChange] {
            center.addObserver(self, selector: #selector(undoHistoryChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(appActivationChanged(_:)),
                           name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivationChanged(_:)),
                           name: NSApplication.didResignActiveNotification, object: nil)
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
        // With auto-hide off the bar always shows, except while the note is discreet.
        let visible = (visible || !Settings.shared.autoHideTitleBars) && !isDiscreet
        chrome.setBarVisible(visible, animated: animated)
        updateCoveredTop()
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

    /// Shows a menu under a bar button, keeping the bar up while the menu is open.
    func popUp(_ menu: NSMenu, from button: NSView) {
        chrome.holdsBar = true
        let y = button.isFlipped ? button.bounds.maxY + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button)
        chrome.holdsBar = false
        if let window {
            let p = chrome.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            if !chrome.barFrame.contains(p) { setTitleBarVisible(false) }
        }
        refreshBar()
    }

    func refreshBar() {
        chrome.bar.refresh(pinned: isPinned, color: note.color)
        chrome.setPinBadgeVisible(isPinned)
    }

    private func updateTitle() {
        var probe = Note(text: textView.plainText, links: textView.links, images: textView.images,
                         widgets: textView.widgets, tables: textView.tables)
        probe.customTitle = note.customTitle
        let title = probe.title
        window?.title = title.isEmpty ? "New Note" : String(title.prefix(80))
    }

    // MARK: Saving

    /// Copies the live editor and window state into the note.
    private func syncNote() {
        note.text = textView.plainText
        note.bold = textView.boldSpans
        note.italic = textView.italicSpans
        note.links = textView.links
        note.images = textView.images
        note.widgets = textView.widgets
        note.tables = textView.tables
        note.collapsed = textView.collapsedParagraphs
        note.fontSize = Double(textView.style.fontSize)
        note.font = textView.style.family
        note.frame = window?.frame ?? note.frame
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

    /// ⌘S: there's nothing to do but say so (and write any pending edits straight away).
    @objc public func saveNote(_ sender: Any?) {
        saveNow()
        chrome.showToast("Stickler saves your notes automatically!")
    }

    /// The note as it stands, with any pending edits folded in.
    func currentNote() -> Note {
        syncNote()
        return note
    }

    // MARK: Export and Finder

    /// ⌘E: saves the note as a Markdown text file.
    @objc public func exportNote(_ sender: Any?) {
        if chrome.titleField.isEditing { commitTitleEdit() }
        NoteExport.exportOne(currentNote(), from: window)
    }

    /// Shows the note's own file in the Finder, writing it first if it hasn't been yet.
    @objc public func showInFinder(_ sender: Any?) {
        syncNote()
        if store.save(note) { isDirty = false }
        let url = store.fileURL(for: note.id)
        guard FileManager.default.fileExists(atPath: url.path) else { return NSSound.beep() }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Final state for archiving, with any pending edits folded in.
    func finalNote() -> Note {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveNow), object: nil)
        if chrome.titleField.isEditing { commitTitleEdit() }
        syncNote()
        isDirty = false
        return note
    }

    public func textDidChange(_ notification: Notification) {
        note.modifiedAt = Date()
        updateTitle()
        scheduleSave()
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        chrome.bar.refreshFormatting()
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

    // MARK: Text size and font

    @objc public func makeTextBigger(_ sender: Any?) {
        setFontSize(NoteStyle.nextSize(after: textView.style.fontSize))
    }

    @objc public func makeTextSmaller(_ sender: Any?) {
        setFontSize(NoteStyle.previousSize(before: textView.style.fontSize))
    }

    @objc public func makeTextStandardSize(_ sender: Any?) {
        setFontSize(CGFloat(Settings.shared.defaultFontSize))
    }

    private func setFontSize(_ size: CGFloat) {
        guard size != textView.style.fontSize else { NSSound.beep(); return }
        textView.style = NoteStyle(fontSize: size, family: textView.style.family)
        textView.scrollRangeToVisible(textView.selectedRange())
        scheduleSave()
    }

    /// Menu action; the item's represented object is a `NoteFont` raw value.
    @objc public func setNoteFont(_ sender: Any?) {
        guard let raw = (sender as? NSMenuItem)?.representedObject as? String, let font = NoteFont(rawValue: raw) else { return }
        setFont(font)
    }

    public func setFont(_ font: NoteFont) {
        guard font != textView.style.family else { return }
        textView.style = NoteStyle(fontSize: textView.style.fontSize, family: font)
        note.font = font
        scheduleSave()
    }

    // MARK: Pinning

    public var isPinned: Bool { note.pinned }

    /// Pinned notes float above other apps' windows; see `WindowLevels`.
    func applyLevel() { WindowLevels.apply(to: window) }

    /// Pinned notes float above every other app's windows.
    @objc public func togglePinned(_ sender: Any?) {
        guard window != nil else { return }
        note.pinned.toggle()
        applyLevel()
        refreshBar()
        updateDiscreet()
        scheduleSave()
    }

    // MARK: Settings

    /// The font families the style was built with, so a settings change only restyles when they change.
    private var fontSignature: [String?] = []

    private static var currentFontSignature: [String?] {
        let settings = Settings.shared
        return [settings.sansFamily, settings.serifFamily, settings.monoFamily, settings.codeFamily]
    }

    @objc private func settingsDidChange(_ notification: Notification) { applySettings() }

    /// Brings the note in line with the app's settings.
    func applySettings() {
        let settings = Settings.shared
        if fontSignature != Self.currentFontSignature {
            let firstTime = fontSignature.isEmpty
            fontSignature = Self.currentFontSignature
            if !firstTime { textView.style = NoteStyle(fontSize: textView.style.fontSize, family: textView.style.family) }
        }
        textView.autoPairsEnabled = settings.autoPairs
        textView.isContinuousSpellCheckingEnabled = !settings.disableSpellcheck
        textView.isAutomaticSpellingCorrectionEnabled = !settings.disableSpellcheck
            && NSSpellChecker.isAutomaticSpellingCorrectionEnabled
        chrome.barAlwaysShown = !settings.autoHideTitleBars
        chrome.updateTitleStrip(hasTitle: !note.customTitle.isEmpty || chrome.titleField.isEditing)
        updateDiscreet()
        setTitleBarVisible(chrome.isPointerInHotZone, animated: false)
    }

    // MARK: Discreet floating

    /// Whether the note is faded down to its text: pinned, with Stickler in the background
    /// and the pointer elsewhere.
    public private(set) var isDiscreet = false

    @objc private func appActivationChanged(_ notification: Notification) {
        updateDiscreet()
    }

    func updateDiscreet() {
        guard let window else { return }
        let discreet = Settings.shared.discreetFloating && isPinned && !NSApp.isActive && !chrome.isPointerInside
        guard discreet != isDiscreet else { return }
        isDiscreet = discreet
        fadePaper(to: discreet ? NotePalette.discreetAlpha : 1)
        if discreet {
            setTitleBarVisible(false)
        } else {
            setTitleBarVisible(chrome.isPointerInHotZone)
        }
        chrome.isDiscreet = discreet
    }

    // MARK: Paper fade

    /// How much of the paper shows: 1 normally, `NotePalette.discreetAlpha` while discreet.
    private var paperAlpha: CGFloat = 1
    private var paperFade: (from: CGFloat, to: CGFloat, start: CFTimeInterval, duration: CFTimeInterval)?
    private var paperLink: CADisplayLink?

    /// Fades the paper (not the text) to `alpha`, easing in and out, in step with the display.
    private func fadePaper(to alpha: CGFloat) {
        guard let window else { return }
        guard window.isVisible, alpha != paperAlpha else {
            paperLink?.invalidate(); paperLink = nil; paperFade = nil
            paperAlpha = alpha
            finishPaperFade()
            return
        }
        // Fading out lingers a little; coming back is quicker, since the pointer is waiting.
        let duration: CFTimeInterval = alpha < paperAlpha ? 0.2 : 0.2
        paperFade = (paperAlpha, alpha, CACurrentMediaTime(), duration)
        window.hasShadow = true
        if paperLink == nil {
            let link = window.displayLink(target: self, selector: #selector(paperFadeStep(_:)))
            link.add(to: .main, forMode: .common)
            paperLink = link
        }
    }

    @objc private func paperFadeStep(_ link: CADisplayLink) {
        guard let fade = paperFade else { link.invalidate(); paperLink = nil; return }
        let t = min(max((CACurrentMediaTime() - fade.start) / fade.duration, 0), 1)
        // Ease in and out, like Core Animation's default timing curve.
        let eased = t * t * (3 - 2 * t)
        paperAlpha = fade.from + (fade.to - fade.from) * CGFloat(eased)
        applyPaper()
        window?.invalidateShadow()
        if t >= 1 {
            link.invalidate(); paperLink = nil; paperFade = nil
            finishPaperFade()
        }
    }

    /// Jumps a running fade to its end.
    public func completePaperFade() {
        guard let fade = paperFade else { return }
        paperLink?.invalidate(); paperLink = nil; paperFade = nil
        paperAlpha = fade.to
        finishPaperFade()
    }

    /// Settles the window once the paper is fully shown or fully discreet.
    private func finishPaperFade() {
        guard let window else { return }
        applyPaper()
        window.hasShadow = paperAlpha >= 1
        window.invalidateShadow()
    }

    private func applyPaper() {
        let palette = NotePalette.of(note.color)
        window?.backgroundColor = paperAlpha >= 1 ? palette.paper : palette.paper(alpha: paperAlpha)
    }

    // MARK: Color

    /// Menu action; the item's represented object is a `NoteColor` raw value.
    @objc public func setNoteColor(_ sender: Any?) {
        guard let raw = (sender as? NSMenuItem)?.representedObject as? String, let color = NoteColor(rawValue: raw) else { return }
        setColor(color)
    }

    public func setColor(_ color: NoteColor) {
        guard color != note.color else { return }
        note.color = color
        applyColor()
        refreshBar()
        scheduleSave()
    }

    private func applyColor() {
        let palette = NotePalette.of(note.color)
        applyPaper()
        chrome.palette = palette
        textView.palette = palette
    }

    // MARK: Title

    @objc public func editTitle(_ sender: Any?) { beginEditingTitle() }

    // MARK: Undo

    /// The note's undo history: the window's, shared by the text and its tables' cells.
    private var noteUndoManager: UndoManager? { window?.undoManager ?? textView.undoManager }
    var canUndo: Bool { noteUndoManager?.canUndo ?? false }
    var undoTitle: String { noteUndoManager?.undoMenuItemTitle ?? "Undo" }

    /// The undo button: undoes the latest change in this note, like ⌘Z.
    @objc public func undoInNote(_ sender: Any?) {
        guard let manager = noteUndoManager, manager.canUndo else { return NSSound.beep() }
        // A cell being edited ends its typing first, so its change is part of the history.
        if let editor = window?.firstResponder as? NSTextView { editor.breakUndoCoalescing() }
        manager.undo()
        chrome.bar.refreshFormatting()
    }

    @objc private func undoHistoryChanged(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager, manager === noteUndoManager else { return }
        chrome.bar.refreshFormatting()
    }

    public func setTitle(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != note.customTitle else { return }
        note.customTitle = trimmed
        note.modifiedAt = Date()
        applyTitle()
        scheduleSave()
    }

    private var titleBeforeEditing = ""

    func beginEditingTitle() {
        guard let window, !chrome.titleField.isEditing else { return }
        titleBeforeEditing = note.customTitle
        chrome.titleField.isEditing = true
        chrome.updateTitleStrip(hasTitle: true)
        window.makeFirstResponder(chrome.titleField)
        chrome.titleField.currentEditor()?.selectAll(nil)
    }

    private func commitTitleEdit() {
        guard chrome.titleField.isEditing else { return }
        chrome.titleField.isEditing = false
        setTitle(chrome.titleField.stringValue)
        applyTitle()
        if window?.firstResponder == chrome.titleField.currentEditor() || window?.firstResponder == chrome.titleField {
            window?.makeFirstResponder(textView)
        }
    }

    private func applyTitle() {
        chrome.titleField.stringValue = note.customTitle
        chrome.updateTitleStrip(hasTitle: !note.customTitle.isEmpty || chrome.titleField.isEditing)
        updateCoveredTop()
        updateTitle()
    }

    /// The part of the text's top edge that shows an arrow, not an I-beam: whatever the bar
    /// covers while it's up, and the hot zone while it's down, so a pointer coming in from
    /// above never flashes the I-beam on its way to bringing up the bar.
    private func updateCoveredTop() {
        let covered = isTitleBarVisible ? chrome.barHeight : chrome.hotZone.height
        textView.coveredTopHeight = max(0, covered - chrome.titleStripHeight)
    }

    public func controlTextDidEndEditing(_ obj: Notification) {
        commitTitleEdit()
        window?.makeFirstResponder(textView)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            chrome.titleField.stringValue = titleBeforeEditing
            window?.makeFirstResponder(self.textView)
            return true
        }
        return false
    }

    // MARK: Menus

    func textStyleMenu() -> NSMenu {
        let menu = NSMenu(title: "Text Style")
        for (title, level) in MainMenu.headingLevels {
            let item = NSMenuItem(title: title, action: #selector(NoteTextView.setHeading(_:)), keyEquivalent: "")
            item.tag = level
            item.target = textView
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let quote = NSMenuItem(title: "Quote", action: #selector(NoteTextView.toggleQuote(_:)), keyEquivalent: "")
        quote.target = textView
        menu.addItem(quote)
        return menu
    }

    func fontMenu() -> NSMenu {
        let menu = MainMenu.fontMenu()
        menu.items.forEach { $0.target = self }
        return menu
    }

    func colorMenu() -> NSMenu {
        let menu = MainMenu.colorMenu()
        menu.items.forEach { $0.target = self }
        return menu
    }

    /// The ⋯ menu: whatever the bar had no room for, then note-wide actions.
    func moreMenu(hidden: [NoteTitleBar.Item]) -> NSMenu {
        let menu = NSMenu(title: "More")
        for item in NoteTitleBar.Item.visualOrder where hidden.contains(item) {
            switch item {
            case .undo:
                let entry = NSMenuItem(title: canUndo ? undoTitle : item.title, action: #selector(undoInNote(_:)),
                                       keyEquivalent: "")
                entry.target = self
                menu.addItem(entry)
            case .bold, .italic, .code:
                let entry = NSMenuItem(title: item.title, action: item.action, keyEquivalent: "")
                entry.target = textView
                menu.addItem(entry)
            case .textStyle:
                menu.addItem(submenuItem(textStyleMenu()))
            case .font:
                menu.addItem(submenuItem(fontMenu()))
            case .color:
                menu.addItem(submenuItem(colorMenu()))
            }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        for (name, action) in [("Set Title…", #selector(editTitle(_:))), ("Export…", #selector(exportNote(_:))),
                               ("Show in Finder", #selector(showInFinder(_:)))] {
            let entry = NSMenuItem(title: name, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        return menu
    }

    private func submenuItem(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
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
            return size != CGFloat(Settings.shared.defaultFontSize)
        case #selector(undoInNote(_:)):
            return canUndo
        case #selector(togglePinned(_:)):
            item.state = isPinned ? .on : .off
            return true
        case #selector(setNoteColor(_:)):
            item.state = item.representedObject as? String == note.color.rawValue ? .on : .off
            return true
        case #selector(setNoteFont(_:)):
            item.state = item.representedObject as? String == textView.style.family.rawValue ? .on : .off
            return true
        default:
            return true
        }
    }
}

/// The note's content view: the scrolling text, an optional title strip above it, and the
/// title bar laid over the top edge.
final class NoteChromeView: NSView {
    /// Height of the strip along the top edge that brings up the title bar.
    var hotZoneHeight: CGFloat = 14
    var barHeight: CGFloat = 28 { didSet { bar.frame = barFrame; needsLayout = true } }
    var onHoverChange: ((Bool) -> Void)?
    /// While true (a bar menu is open), leaving the bar doesn't hide it.
    var holdsBar = false
    private(set) var isBarVisible = false
    /// With title bars set not to auto-hide, room is kept for the bar above the text.
    var barAlwaysShown = false
    /// A discreet note hides its pin badge along with its paper.
    var isDiscreet = false { didSet { pinBadge.isHidden = !pinned || isBarVisible || isDiscreet } }
    var onPointerInsideChange: ((Bool) -> Void)?
    private(set) var isPointerInside = false
    let bar = NoteTitleBar()
    let titleField = NoteTitleField()
    private let pinBadge = NSImageView()
    private var scroll: NSScrollView?
    private var areas: [NSTrackingArea] = []
    /// Height reserved above the text for the note's title, 0 when it has none.
    private(set) var titleStripHeight: CGFloat = 0
    private var pinned = false

    var palette = NotePalette.of(.yellow) {
        didSet { bar.palette = palette }
    }

    /// The strip that brings up the bar: the top edge, or the whole title strip when the note
    /// has a title, since there's no editable text there to keep clickable.
    var hotZone: NSRect {
        let height = max(hotZoneHeight, titleStripHeight)
        return NSRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
    }
    var barFrame: NSRect { NSRect(x: 0, y: bounds.maxY - barHeight, width: bounds.width, height: barHeight) }

    func install(scroll: NSScrollView) {
        self.scroll = scroll
        addSubview(scroll)

        bar.frame = barFrame
        bar.autoresizingMask = [.width, .minYMargin]
        bar.alphaValue = 0
        bar.isHidden = true
        addSubview(bar)

        titleField.autoresizingMask = [.minYMargin]
        addSubview(titleField)

        pinBadge.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        pinBadge.contentTintColor = .secondaryLabelColor
        pinBadge.alphaValue = 0.45
        pinBadge.isHidden = true
        addSubview(pinBadge)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        bar.frame = barFrame
        bar.layoutSubtreeIfNeeded()
        if let scroll {
            let frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - titleStripHeight)
            if scroll.frame != frame { scroll.frame = frame }
        }
        layoutTitle()
        layoutToast()
        let pin = convert(bar.pinButton.frame, from: bar)
        let size = pinBadge.image?.size ?? NSSize(width: 12, height: 12)
        pinBadge.frame = NSRect(x: (pin.midX - size.width / 2).rounded(), y: (pin.midY - size.height / 2).rounded(),
                                width: size.width, height: size.height)
    }

    /// The title starts beside the close button. With the bar up it keeps to the bar's free
    /// space; at rest it may run on to the pin.
    private func layoutTitle() {
        let drag = convert(bar.dragRegion, from: bar)
        let pin = convert(bar.pinButton.frame, from: bar)
        let end = isBarVisible || titleField.isEditing ? drag.maxX - 4 : pin.minX - 4
        let fieldHeight = ceil(titleField.intrinsicContentSize.height)
        titleField.frame = NSRect(x: drag.minX, y: (bounds.maxY - barHeight / 2 - fieldHeight / 2).rounded(),
                                  width: max(0, end - drag.minX), height: fieldHeight)
    }

    /// Reserves room above the text for the title, or gives it back.
    func updateTitleStrip(hasTitle: Bool) {
        titleField.isHidden = !hasTitle
        let strip: CGFloat = hasTitle || barAlwaysShown ? barHeight - 8 : 0
        guard strip != titleStripHeight else { return }
        titleStripHeight = strip
        needsLayout = true
        layoutSubtreeIfNeeded()
        updateTrackingAreas()
        window?.invalidateCursorRects(for: self)
    }

    func setPinBadgeVisible(_ visible: Bool) {
        pinned = visible
        pinBadge.isHidden = !visible || isBarVisible || isDiscreet
    }

    func setBarVisible(_ visible: Bool, animated: Bool) {
        guard visible != isBarVisible else { return }
        isBarVisible = visible
        layoutTitle()
        if visible {
            bar.isHidden = false
            bar.refreshFormatting()
            pinBadge.isHidden = true
        }
        let finish = { [weak self] in
            guard let self, !self.isBarVisible else { return }
            self.bar.isHidden = true
            self.pinBadge.isHidden = !self.pinned || self.isDiscreet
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

    // MARK: Toast

    private(set) var toast: ToastView?

    /// Shows `message` in a small rounded label near the bottom of the note for a moment.
    func showToast(_ message: String) {
        toast?.removeFromSuperview()
        let toast = ToastView(message: message)
        self.toast = toast
        addSubview(toast)
        layoutToast()
        toast.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            toast.animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self, weak toast] in
            guard let toast else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.4
                toast.animator().alphaValue = 0
            }, completionHandler: {
                toast.removeFromSuperview()
                if self?.toast === toast { self?.toast = nil }
            })
        }
    }

    private func layoutToast() {
        guard let toast else { return }
        let size = toast.fittingSize(maxWidth: bounds.width - 24)
        toast.frame = NSRect(x: ((bounds.width - size.width) / 2).rounded(), y: 16,
                             width: size.width, height: size.height)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        areas.forEach(removeTrackingArea)
        areas = [("hot", hotZone), ("bar", barFrame), ("all", bounds)].map { name, rect in
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways],
                                      owner: self, userInfo: ["zone": name])
            addTrackingArea(area)
            return area
        }
    }

    /// An arrow over the hot zone, so the pointer doesn't pick up the text's I-beam there
    /// before the bar has come up. (Left alone while the title is being edited.)
    override func resetCursorRects() {
        guard !titleField.isEditing else { return }
        addCursorRect(hotZone, cursor: .arrow)
    }

    /// Whether the pointer is over the hot zone right now, for when no entered event was sent.
    var isPointerInHotZone: Bool {
        guard let window else { return false }
        return hotZone.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        if event.trackingArea?.userInfo?["zone"] as? String == "all" {
            isPointerInside = true
            onPointerInsideChange?(true)
            return
        }
        if event.trackingArea?.userInfo?["zone"] as? String == "hot" {
            NSCursor.arrow.set()
            onHoverChange?(true)
        }
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea?.userInfo?["zone"] as? String == "all" {
            isPointerInside = false
            onPointerInsideChange?(false)
            return
        }
        if event.trackingArea?.userInfo?["zone"] as? String == "bar", !holdsBar { onHoverChange?(false) }
    }
}

/// A short message in a dark rounded label, shown over the note for a moment.
final class ToastView: NSView {
    let label: NSTextField
    private static let pad = NSSize(width: 12, height: 6)

    init(message: String) {
        label = NSTextField(wrappingLabelWithString: message)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.isSelectable = false
        addSubview(label)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(message)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func fittingSize(maxWidth: CGFloat) -> NSSize {
        let room = max(40, maxWidth - 2 * Self.pad.width)
        label.preferredMaxLayoutWidth = room
        let fit = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: room, height: .greatestFiniteMagnitude)) ?? .zero
        let size = NSSize(width: ceil(min(fit.width, room)), height: ceil(fit.height))
        label.frame = NSRect(x: Self.pad.width, y: Self.pad.height, width: size.width, height: size.height)
        return NSSize(width: size.width + 2 * Self.pad.width, height: size.height + 2 * Self.pad.height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The hover bar: the close button's strip on the left, free space to drag the note by,
/// formatting and note buttons, a ⋯ menu for whatever doesn't fit, and the pin at the far right.
final class NoteTitleBar: NSView {
    enum Item: CaseIterable {
        case undo, bold, italic, code, textStyle, font, color

        /// Left to right, as shown.
        static let visualOrder: [Item] = [.undo, .bold, .italic, .code, .textStyle, .font, .color]
        /// Most important first: the last ones move into the ⋯ menu first as the note narrows.
        static let priority: [Item] = [.color, .undo, .bold, .italic, .code, .textStyle, .font]

        var title: String {
            switch self {
            case .undo: return "Undo"
            case .bold: return "Bold"
            case .italic: return "Italic"
            case .code: return "Code"
            case .textStyle: return "Text Style"
            case .font: return "Font"
            case .color: return "Color"
            }
        }

        var symbol: String {
            switch self {
            case .undo: return "arrow.uturn.backward"
            case .bold: return "bold"
            case .italic: return "italic"
            case .code: return "chevron.left.forwardslash.chevron.right"
            case .textStyle: return "textformat.size"
            case .font: return "textformat"
            case .color: return "circle"
            }
        }

        var action: Selector? {
            switch self {
            case .bold: return #selector(NoteTextView.toggleBold(_:))
            case .italic: return #selector(NoteTextView.toggleItalic(_:))
            case .code: return #selector(NoteTextView.toggleCode(_:))
            default: return nil
            }
        }
    }

    /// Room on the left for the close button.
    static let leadingInset: CGFloat = 30
    /// Empty bar that is always left free for dragging the note.
    static let minimumDragWidth: CGFloat = 48
    static let buttonSize = NSSize(width: 22, height: 20)
    static let spacing: CGFloat = 2

    weak var controller: NoteWindowController?
    var palette = NotePalette.of(.yellow) { didSet { needsDisplay = true } }
    private var buttons: [Item: BarButton] = [:]
    let moreButton = BarButton(symbol: "ellipsis", label: "More")
    let pinButton = BarButton(symbol: "pin", label: "Pin")
    private(set) var hiddenItems: [Item] = []
    /// The free part of the bar, in the bar's coordinates.
    private(set) var dragRegion = NSRect.zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        for item in Item.allCases {
            let button = BarButton(symbol: item.symbol, label: item.title)
            button.target = self
            button.action = #selector(itemClicked(_:))
            buttons[item] = button
            addSubview(button)
        }
        moreButton.target = self
        moreButton.action = #selector(moreClicked(_:))
        pinButton.target = self
        pinButton.action = #selector(pinClicked(_:))
        addSubview(moreButton)
        addSubview(pinButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var mouseDownCanMoveWindow: Bool { true }

    func button(_ item: Item) -> BarButton { buttons[item]! }
    var visibleItems: [Item] { Item.visualOrder.filter { !hiddenItems.contains($0) } }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutButtons()
    }

    override func layout() {
        super.layout()
        layoutButtons()
    }

    /// Fits as many buttons as the width allows, by priority, keeping the drag space free.
    private func layoutButtons() {
        let size = Self.buttonSize
        let y = ((bounds.height - size.height) / 2).rounded()
        let step = size.width + Self.spacing
        pinButton.frame = NSRect(x: bounds.maxX - 6 - size.width, y: y, width: size.width, height: size.height)
        moreButton.frame = pinButton.frame.offsetBy(dx: -step, dy: 0)
        let room = moreButton.frame.minX - Self.spacing - 4 - Self.leadingInset - Self.minimumDragWidth
        let count = max(0, min(Item.allCases.count, Int(floor(room / step))))
        let shown = Set(Item.priority.prefix(count))
        hiddenItems = Item.visualOrder.filter { !shown.contains($0) }
        var x = moreButton.frame.minX - Self.spacing - 4
        for item in Item.visualOrder.reversed() {
            let button = buttons[item]!
            button.isHidden = !shown.contains(item)
            guard shown.contains(item) else { continue }
            x -= size.width
            button.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
            x -= Self.spacing
        }
        let freeEnd = (visibleItems.first.map { buttons[$0]!.frame.minX } ?? moreButton.frame.minX) - Self.spacing
        dragRegion = NSRect(x: Self.leadingInset, y: 0, width: max(0, freeEnd - Self.leadingInset), height: bounds.height)
    }

    func refresh(pinned: Bool, color: NoteColor) {
        pinButton.setSymbol(pinned ? "pin.fill" : "pin")
        pinButton.isActive = pinned
        pinButton.toolTip = pinned ? "Unpin (stop floating over other apps)" : "Pin (float over other apps)"
        button(.color).image = NotePalette.swatch(color, diameter: 13)
        refreshFormatting()
    }

    /// Bold, italic and code light up when they apply to the selection; undo is available
    /// when there's something to undo.
    func refreshFormatting() {
        guard let controller, !isHidden else { return }
        let textView = controller.textView
        let undo = button(.undo)
        undo.isEnabled = controller.canUndo
        undo.toolTip = controller.canUndo ? controller.undoTitle : "Undo"
        button(.bold).isActive = textView.isActive(.stBold)
        button(.italic).isActive = textView.isActive(.stItalic)
        button(.code).isActive = textView.isSelectionCode
        button(.textStyle).isActive = textView.currentHeadingLevel > 0
        button(.bold).isEnabled = textView.canStyleSelection
        button(.italic).isEnabled = textView.canStyleSelection
    }

    @objc private func itemClicked(_ sender: BarButton) {
        guard let controller, let item = buttons.first(where: { $0.value === sender })?.key else { return }
        switch item {
        case .undo:
            controller.undoInNote(sender)
        case .bold, .italic, .code:
            if let action = item.action { NSApp.sendAction(action, to: controller.textView, from: sender) }
            refreshFormatting()
        case .textStyle: controller.popUp(controller.textStyleMenu(), from: sender)
        case .font: controller.popUp(controller.fontMenu(), from: sender)
        case .color: controller.popUp(controller.colorMenu(), from: sender)
        }
    }

    @objc private func moreClicked(_ sender: BarButton) {
        guard let controller else { return }
        controller.popUp(controller.moreMenu(hidden: hiddenItems), from: sender)
    }

    @objc private func pinClicked(_ sender: BarButton) {
        controller?.togglePinned(sender)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func draw(_ dirtyRect: NSRect) {
        palette.titleBar.setFill()
        bounds.fill()
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

/// A small borderless symbol button for the title bar.
final class BarButton: NSButton {
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            contentTintColor = isActive ? .labelColor : .secondaryLabelColor
            needsDisplay = true
        }
    }

    init(symbol: String, label: String) {
        super.init(frame: NSRect(origin: .zero, size: NoteTitleBar.buttonSize))
        isBordered = false
        imagePosition = .imageOnly
        refusesFirstResponder = true
        contentTintColor = .secondaryLabelColor
        toolTip = label
        setAccessibilityLabel(label)
        setSymbol(symbol)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setSymbol(_ symbol: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    }

    /// Whether the pointer is over the button. Like a toolbar button, it then gets a faint
    /// rounded background, a little stronger when the button is also on.
    private(set) var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        refreshHover()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = isEnabled }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        // A click can open a menu or move the button, so the pointer may have left meanwhile.
        refreshHover()
    }

    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
    }

    override var isEnabled: Bool {
        didSet { if !isEnabled { isHovered = false } }
    }

    /// Re-reads the pointer position, for when it may have moved without an exit event.
    func refreshHover() {
        guard let window, !isHiddenOrHasHiddenAncestor, isEnabled else { isHovered = false; return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        isHovered = bounds.contains(point)
    }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = isHighlighted ? 0.16 : isActive && isHovered ? 0.13 : isActive ? 0.09 : isHovered ? 0.07 : 0
        if alpha > 0 {
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        }
        super.draw(dirtyRect)
    }
}

/// The note's title, at the top left beside the close button. Dragging it moves the note; double-clicking edits it.
final class NoteTitleField: NSTextField {
    var onDoubleClick: (() -> Void)?

    var isEditing = false {
        didSet {
            isEditable = isEditing
            isSelectable = isEditing
            cell?.isScrollable = isEditing
            superview?.needsLayout = true
            if let superview { window?.invalidateCursorRects(for: superview) }
            placeholderString = isEditing ? "Title" : nil
        }
    }

    init() {
        super.init(frame: .zero)
        isBordered = false
        drawsBackground = false
        isEditable = false
        isSelectable = false
        alignment = .left
        font = .systemFont(ofSize: 12, weight: .semibold)
        textColor = .secondaryLabelColor
        lineBreakMode = .byTruncatingTail
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.truncatesLastVisibleLine = true
        isHidden = true
        focusRingType = .none
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var mouseDownCanMoveWindow: Bool { !isEditing }

    override func mouseDown(with event: NSEvent) {
        guard !isEditing else { return super.mouseDown(with: event) }
        if event.clickCount == 2 {
            onDoubleClick?()
        } else {
            window?.performDrag(with: event)
        }
    }
}

/// A note's window. Its close button is faded out while the title bar is hidden, and AppKit
/// takes a fully transparent close button to mean the window can't close, which would
/// disable ⌘W. Notes can always be closed.
final class NoteWindow: NSWindow {
    override func performClose(_ sender: Any?) {
        if let delegate, delegate.windowShouldClose?(self) == false { return }
        close()
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(performClose(_:)) { return true }
        return super.validateMenuItem(item)
    }
}
