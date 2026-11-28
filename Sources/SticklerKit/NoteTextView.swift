import AppKit
import UniformTypeIdentifiers

/// The note editor. Plain text plus bold/italic, with Markdown-ish list shortcuts:
/// "* " or "- " starts a bullet, "-[" starts a checklist item, "1. " or "a) " a numbered list,
/// Tab/Shift-Tab indent and outdent.
/// Brackets, quotes and backticks close themselves, and wrap the selection when there is one.
public final class NoteTextView: NSTextView, NSTextStorageDelegate {
    /// The text system is built by hand (TextKit 1), so the storage must be owned here.
    let ownedStorage: NSTextStorage
    var isRestyling = false
    private var isReplacingContent = false
    /// Whether typing an opening bracket, quote or backtick also inserts its closer.
    public var autoPairsEnabled = true
    /// The straight characters whose pairs close themselves, while `autoPairsEnabled` is on
    /// (curly quotes go by the straight ones they're typed with).
    public var autoPairOpeners: Set<unichar> = Set(Settings.AutoPair.allCases.map(\.opener))
    /// Whether checked items move to a Done section at the end of their checklist. Turning it
    /// on puts the note's checked items away; turning it off takes its Done sections apart.
    public var smartChecklistsEnabled = false {
        didSet {
            guard smartChecklistsEnabled != oldValue || !checklistsConformed else { return }
            checklistsConformed = true
            conformChecklists()
        }
    }
    /// Whether the text has been brought in line with `smartChecklistsEnabled` since it was loaded.
    var checklistsConformed = false
    /// Set while checklists are being put in order, or edited on purpose by smart checklists,
    /// so Done sections may change.
    var isTidyingChecklists = false
    var checklistTidyScheduled = false
    /// The Done section under the pointer, whose chevron and menu button show.
    weak var hoveredDone: DoneBlock?
    /// Where the checked item under the pointer starts; its ✕ shows.
    var hoveredDoneItem: Int?
    /// Whether the text carries highlights or answers from widgets, which must be cleared
    /// when the last widget goes.
    var hasWidgetDecorations = false
    /// The date stamp under the pointer, drawn highlighted.
    weak var hoveredStamp: StampAttachment?
    /// The sum under the pointer, whose numbers are highlighted.
    weak var hoveredSum: WidgetBlock?
    /// Set while the caret is just past a collapsed line's ellipsis: its place in the text is
    /// the end of the line, but it's drawn after the ellipsis, standing for the end of what's
    /// hidden. Any other change of selection clears it.
    var caretPastEllipsis = false
    var isPlacingEllipsisCaret = false
    /// The list of widgets on offer while `:name` is being typed.
    var widgetCompletion: WidgetCompletion?
    /// The list as it was when Escape put it away; it stays away until the line changes.
    var dismissedWidgetCompletion: WidgetCompletion?
    /// The variables on offer while a name is being typed in a math area.
    var variableCompletion: VariableCompletion?
    /// Put away with Escape; it stays away until a different name is typed.
    var dismissedVariableCompletion: VariableCompletion?
    /// The math operations on offer after `@` (or ⌘.) in a math area.
    var operationCompletion: OperationCompletion?
    /// Put away with Escape; it stays away until another `@` is typed.
    var dismissedOperationCompletion: OperationCompletion?
    /// The tags on offer while a `#tag` is being typed.
    var tagCompletion: TagCompletion?
    /// Put away with Escape; it stays away until a different tag is typed.
    var dismissedTagCompletion: TagCompletion?
    /// The tags used in other notes, one list per note, offered while a tag is typed.
    public var otherNotesTags: () -> [[String]] = { [] }
    /// Set while typed `#tag` text is being turned into tags.
    var isMakingTags = false
    var tagMakingScheduled = false
    /// The stretch of text the caret has moved over since tags were last made.
    var tagMakingSpan: ClosedRange<Int>?
    /// After an undo or redo, typed tags aren't made again until the next key or click, so
    /// undoing a tag leaves its text for now instead of making it again straight away.
    var tagMakingPaused = false
    /// What the widgets worked out after the last edit.
    var widgetResults = WidgetEngine.Results()
    /// Every numbered list item's number and look, by its location, after the last edit.
    var numlistItems: [Int: NumberedLists.Item] = [:]
    /// The math answer selected by clicking it: the location of the character it's drawn after.
    var selectedAnswer: Int? {
        didSet {
            guard selectedAnswer != oldValue else { return }
            noteLayoutManager.selectedAnswer = selectedAnswer
            needsDisplay = true
            updateInsertionPointStateAndRestartTimer(true)
        }
    }
    var isSelectingAnswer = false
    /// The collapsible paragraph under the pointer, whose chevron shows.
    var hoveredFold: NSRange?
    /// Called when a section is collapsed or expanded, which isn't an edit but is saved.
    var onFoldChange: (() -> Void)?
    /// Set after an edit: once the selection has settled, any collapsed section it ended up
    /// inside is expanded.
    var pendingFoldReveal = false
    /// While a plain click (or drag) in the text is being tracked.
    var isTrackingClick = false
    let chevronView = FoldChevronView()
    /// Draws the bold or italic caret, which would be clipped to the text's margins if the
    /// text view drew it itself.
    let caretOverlay = CaretOverlayView()
    /// The views laid over the note's tables, by table.
    var tableViews: [ObjectIdentifier: TableView] = [:]
    var hasTables = false
    /// Watches the clipboard while the note holds a `:paste`.
    let clipboardWatch = ClipboardWatch()
    let imageAnimator = ImageAnimator()
    var isPositioningTables = false
    var tablePositioningScheduled = false
    /// The image being cropped, while one is.
    var cropSession: ImageCropSession?
    /// The note this text belongs to, which links to its own headings name.
    public var noteID: UUID?
    /// The headings, worked out once after each edit.
    var headingCache: [NoteHeading]?
    /// Called when a heading is given an anchor, which isn't an edit but is saved.
    var onAnchorChange: (() -> Void)?
    /// Called when what's typed next changes (⌘B with nothing selected, say), so the title
    /// bar's formatting buttons can follow.
    var onTypingAttributesChange: (() -> Void)?
    /// Where links to other notes are looked up and followed. The notes controller.
    nonisolated(unsafe) static weak var noteLinks: NoteLinkProvider?

    /// The cursors added with ⌘-click, besides the text view's own selection.
    var extraCursors: [TextCursor] = []
    /// Where the primary cursor's selection started, once there are several cursors.
    var primaryAnchor: Int?
    /// Set while the selection is moved through the cursors one by one, or set from them,
    /// so the extra cursors aren't dropped as they would be for a click.
    var isDrivingCursors = false
    /// Set while text is changed at every cursor, which places the cursors itself.
    var isEditingAtCursors = false
    /// Set from a change made elsewhere until the text view has placed its selection after it.
    var isFollowingEdit = false
    /// The typing (or deleting) at several cursors that one undo will take back.
    var multiEditRun: MultiEditRun?
    var hasExtraHighlights = false
    var extraHighlightsEmphasized = false
    var extraCursorRefreshScheduled = false
    /// The width of the caret the text view last drew, which the extra carets match.
    var lastCaretWidth: CGFloat = 1
    let extraCaretsView = ExtraCaretsView()

    var noteLayoutManager: NoteLayoutManager { layoutManager as! NoteLayoutManager }

    /// The note's paper color, which a few drawn details (like the check mark) depend on.
    public var palette = NotePalette.of(.yellow) {
        didSet {
            noteLayoutManager.palette = palette
            needsDisplay = true
        }
    }

    public var style: NoteStyle {
        didSet {
            noteLayoutManager.style = style
            guard !isReplacingContent else { return }
            restyleAll()
            refreshTypingAttributes()
        }
    }

    public init(frame: NSRect, fontSize: CGFloat = Note.defaultFontSize) {
        style = NoteStyle(fontSize: fontSize)
        ownedStorage = NSTextStorage()
        let layout = NoteLayoutManager()
        layout.style = style
        ownedStorage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: frame.width, height: .greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        super.init(frame: frame, textContainer: container)
        ownedStorage.delegate = self
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(undoneOrRedone(_:)), name: name, object: nil)
        }
        // A menu command (⌘V, Cut…) doesn't come through the window as a key press does.
        NotificationCenter.default.addObserver(self, selector: #selector(menuSentAction(_:)), name: NSMenu.didSendActionNotification, object: nil)
        // Chips showing another note's title or heading follow it as it changes.
        for name in [Notification.Name.noteHeadingsDidChange, .noteStoreDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshNoteLinkChips(_:)), name: name, object: nil)
        }
        configure()
        updateDragTypeRegistration()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func configure() {
        isRichText = true
        importsGraphics = false
        allowsImageEditing = false
        allowsUndo = true
        usesFontPanel = false
        usesRuler = false
        usesInspectorBar = false
        allowsDocumentBackgroundColorChange = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        smartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        drawsBackground = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = NSSize(width: 0, height: 0)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainerInset = NSSize(width: 14, height: 6)
        chevronView.textView = self
        chevronView.frame = bounds
        chevronView.autoresizingMask = [.width, .height]
        addSubview(chevronView)
        caretOverlay.frame = bounds
        caretOverlay.autoresizingMask = [.width, .height]
        addSubview(caretOverlay)
        extraCaretsView.host = self
        extraCaretsView.frame = bounds
        extraCaretsView.autoresizingMask = [.width, .height]
        addSubview(extraCaretsView)
        noteLayoutManager.onLayoutComplete = { [weak self] in
            guard let self else { return }
            self.setNeedsTablePositioning()
            // Extra carets move with the text when it's laid out again (when the note is resized, say).
            if self.hasExtraCursors, !self.extraCursorRefreshScheduled {
                self.extraCursorRefreshScheduled = true
                DispatchQueue.main.async { [weak self] in
                    self?.extraCursorRefreshScheduled = false
                    self?.refreshExtraCursorDisplay()
                }
            }
        }
        refreshTypingAttributes()
    }

    // Whatever is redrawn here may have a chevron beside it, out in the margin where the text's
    // own redrawing doesn't reach, so the chevrons redraw across the whole width.
    public override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
        chevronView.setNeedsDisplay(NSRect(x: bounds.minX, y: invalidRect.minY, width: bounds.width, height: invalidRect.height))
    }

    public override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
        chevronView.setNeedsDisplay(NSRect(x: bounds.minX, y: rect.minY, width: bounds.width, height: rect.height))
    }

    public override var needsDisplay: Bool {
        didSet { if needsDisplay { chevronView.needsDisplay = true } }
    }

    // MARK: Content

    /// Replaces the whole document (used when loading a note), optionally switching style at
    /// the same time. Not undoable. The old text is never laid out in the new style, and the
    /// whole view is repainted, so no part of the previous note can linger on screen.
    func setContent(_ content: NSAttributedString, style newStyle: NoteStyle? = nil) {
        if let newStyle {
            isReplacingContent = true
            style = newStyle
            isReplacingContent = false
        }
        isRestyling = true
        ownedStorage.beginEditing()
        ownedStorage.setAttributedString(content)
        NoteStyler.restyleAll(ownedStorage, style: style)
        ownedStorage.endEditing()
        isRestyling = false
        hoveredFold = nil
        hoveredDone = nil
        hoveredDoneItem = nil
        checklistsConformed = false
        clearExtraCursors()
        headingCache = nil
        refreshFolds()
        refreshChecklistDisplay()
        refreshNumlists()
        refreshWidgets()
        positionTables()
        refreshNoteLinkChips()
        breakUndoCoalescing()
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: ownedStorage.length, length: 0))
        refreshTypingAttributes()
        if let container = textContainer { layoutManager?.ensureLayout(for: container) }
        needsDisplay = true
        updateImageAnimation()
    }

    /// The note as it's saved: as it's shown, but with each tag written out as `#name`. What's
    /// saved, and every location in it, is taken from this.
    var storedForm: NSAttributedString { NoteDocument.expandingTags(ownedStorage) }
    var plainText: String { storedForm.string }
    var boldSpans: [Span] { NoteDocument.spans(of: .stBold, in: storedForm) }
    var italicSpans: [Span] { NoteDocument.spans(of: .stItalic, in: storedForm) }
    var strikethroughSpans: [Span] { NoteDocument.spans(of: .stStrikethrough, in: storedForm) }
    var links: [NoteLink] { NoteDocument.links(in: storedForm) }
    var images: [NoteImage] { NoteDocument.images(in: storedForm) }
    var widgets: [NoteWidget] { NoteDocument.widgets(in: storedForm) }
    var tables: [NoteTable] { NoteDocument.tables(in: storedForm) }
    var stamps: [NoteStamp] { NoteDocument.stamps(in: storedForm) }

    /// Called when a chip changes outside of an edit, e.g. when its page's title arrives.
    var onChipChange: (() -> Void)?

    var ns: NSString { ownedStorage.string as NSString }

    private func restyleAll() {
        isRestyling = true
        ownedStorage.beginEditing()
        NoteStyler.restyleAll(ownedStorage, style: style)
        ownedStorage.endEditing()
        isRestyling = false
        refreshFolds()
        refreshNumlists()
        refreshWidgets()
        positionTables()
    }

    // MARK: NSTextStorageDelegate

    /// Styling is applied as a separate attribute-only pass right after each edit. Doing it
    /// inside the edit itself would widen the edited range, and NSTextView would then move
    /// the caret to the end of the paragraph.
    private var pendingRestyle: NSRange?

    public func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                            range editedRange: NSRange, changeInLength delta: Int) {
        if editedMask.contains(.editedCharacters) { textDidChangeUnderCursors(editedRange: editedRange, delta: delta) }
        guard !isRestyling else { return }
        if let pending = pendingRestyle {
            pendingRestyle = delta == 0 ? NSUnionRange(pending, editedRange)
                                        : NSRange(location: 0, length: textStorage.length)
        } else {
            pendingRestyle = editedRange
            // Safety net for edits that don't end in didChangeText().
            DispatchQueue.main.async { [weak self] in self?.flushRestyle() }
        }
    }

    private func flushRestyle() {
        guard let pending = pendingRestyle else { return }
        pendingRestyle = nil
        let start = min(pending.location, ownedStorage.length)
        // One extra character so a paragraph split off by a new newline is restyled too.
        var range = NSRange(location: start, length: min(pending.length + 1, ownedStorage.length - start))
        // Adding or removing a ``` line changes how every line after it is shown.
        let blocks = CodeParser.fencedBlocks(ns)
        if let changed = NoteStyler.codeBlockChanges(ownedStorage, blocks: blocks) {
            range = NSUnionRange(range, changed)
        }
        isRestyling = true
        ownedStorage.beginEditing()
        NoteStyler.restyle(ownedStorage, range: range, style: style, blocks: blocks)
        ownedStorage.endEditing()
        isRestyling = false
        // Whether a paragraph has thread lines depends on the one before it, and its lines join
        // the next one's, so the paragraphs either side are redrawn too.
        let around = ns.paragraphRange(for: range)
        let before = around.location > 0 ? ns.paragraphRange(for: NSRange(location: around.location - 1, length: 0)).location : 0
        let after = NSMaxRange(around) < ns.length ? NSMaxRange(ns.paragraphRange(for: NSRange(location: NSMaxRange(around), length: 0))) : ns.length
        var redraw = NSRange(location: before, length: after - before)
        // So do whole quotes beside it: a line can change which bars every line of its quote gets.
        let storage = ownedStorage
        for run in QuoteParser.runs(ns, touching: redraw, isCode: { storage.attribute(.stCodeBlock, at: $0, effectiveRange: nil) != nil }) {
            if let first = run.lines.first, let last = run.lines.last {
                redraw = NSUnionRange(redraw, NSUnionRange(first.paragraphRange, last.paragraphRange))
            }
        }
        layoutManager?.invalidateDisplay(forCharacterRange: redraw)
        // What's collapsible, and what collapsing hides, depends on the lines around the edit.
        hoveredFold = nil
        refreshFolds()
        if !pendingFoldReveal {
            pendingFoldReveal = true
            // The selection may not have settled yet (it's set after the edit), so this
            // usually happens when it is; this catches edits that never set it.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.pendingFoldReveal else { return }
                self.pendingFoldReveal = false
                self.revealFoldsAroundSelection()
            }
        }
        // An item's number depends on the lines above it.
        refreshNumlists()
        // What widgets show depends on text anywhere in the note.
        refreshWidgets()
        // Tables move with the text around them.
        positionTables()
        // Anchors stay one to a paragraph, and chips showing a heading's text follow it.
        refreshAnchors()
        // Copies in Done sections show their items as they are now.
        refreshChecklistDisplay()
    }

    // MARK: Scrolling past the end

    /// How far past its last line a note can always scroll (Sublime's "scroll past end",
    /// VS Code's "scroll beyond last line"). Going past the bottom edge at the end of a note,
    /// typing or with the arrow keys, leaves the caret this far above it.
    public static let scrollPastEnd: CGFloat = 100

    /// `scrollPastEnd`, or, in a window shorter than that, half the window's height, so the
    /// caret is left at the middle. None outside a scroll view.
    var scrollPastEndSpace: CGFloat {
        guard let visible = enclosingScrollView?.contentView.bounds.height, visible > 0 else { return 0 }
        return visible < Self.scrollPastEnd ? (visible / 2).rounded() : Self.scrollPastEnd
    }

    /// Set from an edit until the end of the event, so the scroll that brings the caret into
    /// view after typing is eased like an arrow key's.
    private var isScrollingAfterEdit = false

    /// The text view reaches `scrollPastEndSpace` below its last line (taking in the inset
    /// below it), whatever height it's given.
    public override func setFrameSize(_ newSize: NSSize) {
        var size = newSize
        let space = scrollPastEndSpace
        if isVerticallyResizable, space > 0, let container = textContainer {
            let lastLine = noteLayoutManager.usedRect(for: container).height + textContainerInset.height
            size.height = max(size.height, (lastLine + max(space, textContainerInset.height)).rounded(.up))
        }
        super.setFrameSize(size)
    }

    /// After an edit, the caret is brought into view as arrow keys bring it: AppKit picks the
    /// same spot for both (the caret at the middle of the window, or as far down as the room
    /// past the end allows), but scrolls there at once after an edit, so it's eased there
    /// here, as arrow keys ease it.
    public override func scrollRangeToVisible(_ range: NSRange) {
        guard isScrollingAfterEdit, let clip = enclosingScrollView?.contentView else { return super.scrollRangeToVisible(range) }
        let start = clip.bounds.origin
        super.scrollRangeToVisible(range)
        let target = clip.bounds.origin
        guard target != start else { return }
        clip.setBoundsOrigin(start)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.caretScrollDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(target)
        }
    }

    /// How long arrow keys take to scroll the caret back into view.
    static let caretScrollDuration: TimeInterval = 0.18

    public override func didChangeText() {
        flushRestyle()
        if !isScrollingAfterEdit {
            isScrollingAfterEdit = true
            DispatchQueue.main.async { [weak self] in self?.isScrollingAfterEdit = false }
        }
        super.didChangeText()
        isFollowingEdit = false
        scheduleChecklistTidy()
        updateWidgetCompletion()
        updateImageAnimation()
    }

    // MARK: Typing attributes

    /// Display-only attributes are derived from the text, so typed characters never inherit them.
    /// The font is re-derived too: NSTextView copies it from the text beside the caret, and a
    /// monospaced face left over from inline code would otherwise set the height of the caret
    /// and of an empty line, even after the code itself is deleted. So is the paragraph style:
    /// it's copied from the newline before the caret, and after a heading that would give the
    /// empty line below it the heading's space above until something is typed there.
    public override var typingAttributes: [NSAttributedString.Key: Any] {
        get { super.typingAttributes }
        set {
            var attrs = Self.withoutDerivedKeys(newValue)
            // What's typed never becomes part of a link's target by being typed beside it.
            attrs[.stAnchor] = nil
            attrs[.paragraphStyle] = style.paragraphStyle(indent: 0, hasMarker: false)
            if newValue[.stCodeBlock] != nil || newValue[.stInlineCode] != nil {
                // Code is never bold, italic or highlighted.
                attrs[.stBold] = nil
                attrs[.stItalic] = nil
                attrs[.stHighlight] = nil
                attrs[.stStrikethrough] = nil
            }
            let isBold = attrs[.stBold] != nil, isItalic = attrs[.stItalic] != nil
            if newValue[.stCodeBlock] != nil {
                attrs[.font] = style.monoFont(bold: false, italic: false)
            } else {
                attrs[.font] = style.font(bold: isBold, italic: isItalic)
                if newValue[.stInlineCode] != nil { attrs[.foregroundColor] = Theme.text }
            }
            attrs[.strikethroughStyle] = attrs[.stStrikethrough] != nil ? NSUnderlineStyle.single.rawValue : nil
            let oldShape = caretShape
            super.typingAttributes = attrs
            onTypingAttributesChange?()
            // Turning bold, italic or highlighting on or off reshapes the caret straight away.
            if window != nil, caretShape != oldShape { updateInsertionPointStateAndRestartTimer(true) }
        }
    }

    static func withoutDerivedKeys(_ attrs: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var attrs = attrs
        for key in [NSAttributedString.Key.stMarker, .stCodeBlock, .stInlineCode, .stAutoCloser, .attachment,
                    .stNumberHighlight, .stMathAnswer, .stMathAnswerRoom, .stEllipsisRoom, .stMathTerm, .stCollapsed, .stFolded, .kern, .stChecklistID, .stSelectionMark] { attrs[key] = nil }
        return attrs
    }

    /// Turns bold, italic, strikethrough and highlighting off for whatever is typed next.
    func clearInlineTypingFormatting() {
        var attrs = typingAttributes
        guard attrs[.stBold] != nil || attrs[.stItalic] != nil || attrs[.stStrikethrough] != nil
            || attrs[.stHighlight] != nil else { return }
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        attrs[.stStrikethrough] = nil
        attrs[.stHighlight] = nil
        typingAttributes = attrs
    }

    private func refreshTypingAttributes() {
        let sel = selectedRange()
        var bold = false
        var italic = false
        var struck = false
        var highlight: Any?
        if ownedStorage.length > 0 {
            let probe = sel.location > 0 ? sel.location - 1 : 0
            let attrs = ownedStorage.attributes(at: min(probe, ownedStorage.length - 1), effectiveRange: nil)
            bold = attrs[.stBold] != nil
            italic = attrs[.stItalic] != nil
            struck = attrs[.stStrikethrough] != nil
            highlight = attrs[.stHighlight]
        }
        var attrs = style.defaultAttributes
        if bold { attrs[.stBold] = true }
        if italic { attrs[.stItalic] = true }
        if struck { attrs[.stStrikethrough] = true }
        attrs[.stHighlight] = highlight
        attrs[.font] = style.font(bold: bold, italic: italic)
        typingAttributes = attrs
    }

    // MARK: Undoable edits

    /// Applies non-overlapping replacements (original coordinates) as one undoable change,
    /// then maps the selection through them.
    @discardableResult
    func applyEdits(_ edits: [(NSRange, String)], selection: NSRange? = nil, actionName: String? = nil) -> Bool {
        guard !edits.isEmpty else { return false }
        let sorted = edits.sorted { $0.0.location < $1.0.location }
        let ranges = sorted.map { NSValue(range: $0.0) }
        guard shouldChangeText(inRanges: ranges, replacementStrings: sorted.map(\.1)) else { return false }
        let oldSelection = selectedRange()
        ownedStorage.beginEditing()
        for (range, string) in sorted.reversed() {
            let attrs = attributesForInsertion(at: range)
            ownedStorage.replaceCharacters(in: range, with: NSAttributedString(string: string, attributes: attrs))
        }
        ownedStorage.endEditing()
        didChangeText()
        if let actionName { undoManager?.setActionName(actionName) }
        let target = selection ?? NSRange(location: Self.map(oldSelection.location, through: sorted),
                                          length: 0)
        if selection == nil && oldSelection.length > 0 {
            let start = Self.map(oldSelection.location, through: sorted)
            let end = Self.map(NSMaxRange(oldSelection), through: sorted)
            setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        } else {
            setSelectedRange(target)
        }
        return true
    }

    func attributesForInsertion(at range: NSRange) -> [NSAttributedString.Key: Any] {
        guard ownedStorage.length > 0 else { return typingAttributes }
        let index = range.length > 0 ? range.location : max(0, range.location - 1)
        return Self.withoutDerivedKeys(ownedStorage.attributes(at: min(index, ownedStorage.length - 1), effectiveRange: nil))
    }

    static func map(_ position: Int, through edits: [(NSRange, String)]) -> Int {
        var result = position
        for (range, string) in edits {
            let n = (string as NSString).length
            if range.length == 0 {
                if position >= range.location { result += n }
            } else if position >= NSMaxRange(range) {
                result += n - range.length
            } else if position > range.location {
                result += range.location + n - position
            }
        }
        return result
    }

    /// Runs `body` as its own undo step, separate from surrounding typing — so ⌘Z after
    /// an automatic conversion restores what was typed, like autocorrect.
    func asSeparateUndoStep(_ body: () -> Void) {
        breakUndoCoalescing()
        if let undo = undoManager, undo.groupingLevel > 0 {
            undo.endUndoGrouping()
            undo.beginUndoGrouping()
        }
        body()
        breakUndoCoalescing()
    }

    // MARK: Typing shortcuts

    /// Where a bullet made by typing "- " left the caret. A "[" typed right there turns it
    /// into a checklist item, so "- [ ] " still works like Markdown.
    private var dashBulletCaret: Int?

    public override func insertText(_ string: Any, replacementRange: NSRange) {
        let typed = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        let dashBullet = dashBulletCaret
        dashBulletCaret = nil
        if hasExtraCursors {
            if replacementRange.location == NSNotFound, !hasMarkedText() { return insertAtCursors(typed) }
            if hasMarkedText() { return commitMarkedTextAtCursors(string, typed: typed, replacementRange: replacementRange) }
            clearExtraCursors()
        }
        // Typed past a collapsed line's ellipsis, it goes at the end of what's hidden, shown;
        // a line break there is Return, which starts a line after what's hidden.
        if replacementRange.location == NSNotFound, !hasMarkedText(), sectionPastEllipsis != nil {
            if typed == "\n" || typed == "\r" { return insertNewline(nil) }
            openSectionPastEllipsis()
        }
        if replacementRange.location == NSNotFound, !hasMarkedText(), filterOperations(typing: typed) { return }
        if replacementRange.location == NSNotFound, !hasMarkedText(), completeWidget(onTyping: typed) { return }
        if replacementRange.location == NSNotFound, !hasMarkedText() { keepTypingOffWidgetLines() }
        if replacementRange.location == NSNotFound, !hasMarkedText(), typeInMathDeclaration(typed) { return }
        // A character that can't be part of a tag finishes the one before the caret.
        if replacementRange.location == NSNotFound, !hasMarkedText(), let first = typed.utf16.first,
           !TagParser.isNameCharacter(first) {
            makeTypedTags(around: selectedRange(), finishing: true)
        }
        if replacementRange.location == NSNotFound, !hasMarkedText(), insertPair(typed, dashBullet: dashBullet) { return }
        super.insertText(string, replacementRange: replacementRange)
        guard !hasMarkedText() else { return }
        if typed == " " || typed == "[" || typed == "]" {
            applyListShortcut(after: typed, dashBullet: dashBullet)
        }
    }

    func isInCodeBlock(_ prefix: LinePrefix) -> Bool {
        prefix.paragraphRange.length > 0 && ownedStorage.attribute(.stCodeBlock, at: prefix.start, effectiveRange: nil) != nil
    }

    /// The line's prefix as the editor treats it: in code, "> " is text, not a quote.
    func linePrefix(containing location: Int) -> LinePrefix {
        let prefix = LineParser.parse(ns, paragraphContaining: location)
        return prefix.isQuote && isInCodeBlock(prefix) ? prefix.droppingQuote : prefix
    }

    private func applyListShortcut(after typed: String, dashBullet: Int?) {
        let caret = selectedRange()
        guard caret.length == 0, selectedRanges.count == 1 else { return }
        let prefix = LineParser.parse(ns, paragraphContaining: caret.location)
        guard caret.location >= prefix.contentStart, !isInCodeBlock(prefix) else { return }
        let lead = ns.substring(with: NSRange(location: prefix.contentStart, length: caret.location - prefix.contentStart))
        if typed == " ", applyNumlistShortcut(lead: lead, prefix: prefix, caret: caret.location) { return }

        var marker: Marker?
        switch lead {
        // A quote holds text, not lists: "- " in one stays as typed.
        case _ where prefix.isQuote: break
        case "* ", "- ": marker = .bullet
        case "-[", "- [": marker = .unchecked
        // "> " at the start of an item makes it a quote line instead.
        case "> " where prefix.marker != nil: marker = .quote
        case "[" where prefix.marker == .bullet && dashBullet == prefix.contentStart: marker = .unchecked
        default: break
        }
        if let marker {
            let start = prefix.marker == nil ? prefix.contentStart : prefix.markerLocation
            let range = NSRange(location: start, length: caret.location - start)
            asSeparateUndoStep {
                applyEdits([(range, marker.text)], selection: NSRange(location: start + marker.length, length: 0))
            }
            if lead == "- " { dashBulletCaret = start + marker.length }
            return
        }

        // Forgive Markdown habits after a conversion: "-[ ] ", "-[] ", "-[x] ".
        guard let current = prefix.marker else { return }
        let rest = ns.substring(with: NSRange(location: caret.location, length: prefix.contentEnd - caret.location))
        guard rest.isEmpty else { return }
        if lead == " " {
            applyEdits([(NSRange(location: prefix.contentStart, length: 1), "")])
        } else if current.isCheckbox, lead == "]" || lead == " ]" {
            applyEdits([(NSRange(location: prefix.contentStart, length: (lead as NSString).length), "")])
        } else if current.isCheckbox, lead == "x]" || lead == "X]" {
            let check = NSRange(location: prefix.markerLocation + 1, length: 1)
            applyEdits([(check, "x"), (NSRange(location: prefix.contentStart, length: 2), "")])
        }
    }

    // MARK: Brackets and quotes

    static let pairs: [unichar: unichar] = Dictionary(uniqueKeysWithValues: [
        ("(", ")"), ("[", "]"), ("{", "}"), ("<", ">"), ("\"", "\""), ("'", "'"), ("`", "`"), ("“", "”"), ("‘", "’"),
    ].map { (($0.0 as NSString).character(at: 0), ($0.1 as NSString).character(at: 0)) })

    private static func isQuote(_ c: unichar) -> Bool { pairs[c] == c }

    /// The character a pair's setting goes by: the straight quote for a curly one, and the
    /// opener for a closer (so stepping over a closer follows its pair's setting too).
    private static func straightOpener(of c: unichar) -> unichar {
        switch c {
        case 0x201C, 0x201D: return 0x22  // “ ”
        case 0x2018, 0x2019: return 0x27  // ‘ ’
        default: return pairs.first { $0.value == c && $0.key != c }?.key ?? c
        }
    }

    private static func isWordCharacter(_ c: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(c) else { return true }  // half of a surrogate pair
        return CharacterSet.alphanumerics.contains(scalar)
    }

    /// Handles a typed bracket, quote or backtick: wraps the selection, steps over a closer
    /// that was inserted automatically, or inserts the pair. Returns false to type normally.
    private func insertPair(_ typed: String, dashBullet: Int?) -> Bool {
        guard autoPairsEnabled, isEditable, selectedRanges.count == 1 else { return false }
        let typedNS = typed as NSString
        guard typedNS.length == 1 else { return false }
        let c = typedNS.character(at: 0)
        guard autoPairOpeners.contains(Self.straightOpener(of: c)) else { return false }
        let sel = selectedRange()

        // With Substitutions ▸ Smart Quotes on, quotes pair as curly ones. Inserting the straight
        // ones would have macOS replace them just after, leaving the caret past both.
        let smart = isSelectionInCode ? nil : smartQuotes(for: c)
        if sel.length == 0, sel.location < ns.length, ns.character(at: sel.location) == c || ns.character(at: sel.location) == smart?.close,
           ownedStorage.attribute(.stAutoCloser, at: sel.location, effectiveRange: nil) != nil {
            setAutoCloser(false, at: sel.location)
            setSelectedRange(NSRange(location: sel.location + 1, length: 0))
            return true
        }

        guard let close = smart?.close ?? Self.pairs[c] else { return false }
        let openString = smart.map { String(utf16CodeUnits: [$0.open], count: 1) } ?? typed
        let closeString = String(utf16CodeUnits: [close], count: 1)
        if sel.length > 0 {
            wrapSelection(sel, open: openString, close: closeString)
            return true
        }

        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        if c == 0x5B, sel.location >= prefix.contentStart {  // "[" may be starting a checklist
            let lead = ns.substring(with: NSRange(location: prefix.contentStart, length: sel.location - prefix.contentStart))
            if lead == "-" || lead == "- " || (lead.isEmpty && prefix.marker == .bullet && dashBullet == sel.location) {
                return false
            }
        }
        if sel.location < ns.length {
            let next = ns.character(at: sel.location)
            let closers = Set(Self.pairs.values)
            guard LineParser.isNewline(next) || next == 0x20 || next == 0x09 || closers.contains(next) else { return false }
        }
        if Self.isQuote(c), sel.location > 0 {
            let previous = ns.character(at: sel.location - 1)
            // An apostrophe (don't), inch marks (5"), or the third backtick of a fence.
            if Self.isWordCharacter(previous) || previous == c { return false }
        }
        // Code keeps its straight quotes, without macOS curling them.
        let substitutes = isAutomaticQuoteSubstitutionEnabled
        isAutomaticQuoteSubstitutionEnabled = false
        super.insertText(openString + closeString, replacementRange: sel)
        isAutomaticQuoteSubstitutionEnabled = substitutes
        setAutoCloser(true, at: sel.location + 1)
        setSelectedRange(NSRange(location: sel.location + 1, length: 0))
        return true
    }

    /// The curly quotes a straight quote pairs as, while macOS's Smart Quotes is on (for the
    /// language set in System Settings, as macOS's own substitution uses).
    private func smartQuotes(for c: unichar) -> (open: unichar, close: unichar)? {
        guard isAutomaticQuoteSubstitutionEnabled, c == 0x22 || c == 0x27 else { return nil }
        let locale = Locale.current
        let (open, close) = c == 0x22
            ? (locale.quotationBeginDelimiter ?? "“", locale.quotationEndDelimiter ?? "”")
            : (locale.alternateQuotationBeginDelimiter ?? "‘", locale.alternateQuotationEndDelimiter ?? "’")
        guard let o = open.utf16.first, let e = close.utf16.first, open.utf16.count == 1, close.utf16.count == 1 else { return nil }
        return (o, e)
    }

    /// Whether `open` and `close` make a pair, curly quotes for the language included.
    private func isEmptyPair(_ open: unichar, _ close: unichar) -> Bool {
        if Self.pairs[open] == close { return true }
        return [0x22, 0x27].contains { quote in smartQuotes(for: quote).map { $0.open == open && $0.close == close } ?? false }
    }

    private func setAutoCloser(_ on: Bool, at location: Int) {
        guard location < ownedStorage.length else { return }
        let range = NSRange(location: location, length: 1)
        isRestyling = true
        if on {
            ownedStorage.addAttribute(.stAutoCloser, value: true, range: range)
        } else {
            ownedStorage.removeAttribute(.stAutoCloser, range: range)
        }
        isRestyling = false
    }

    /// Surrounds the selection, keeping the surrounded text selected. A backtick around
    /// whole lines makes a fenced code block instead.
    private func wrapSelection(_ sel: NSRange, open: String, close: String) {
        var start = sel.location
        var end = NSMaxRange(sel)
        var openText = open
        var closeText = close
        if open == "`", ns.substring(with: sel).contains(where: \.isNewline) {
            start = ns.paragraphRange(for: NSRange(location: start, length: 0)).location
            let last = LineParser.parse(ns, paragraphContaining: max(start, end - 1))
            end = max(last.contentEnd, start)
            openText = "```\n"
            closeText = "\n```"
        }
        let openLength = (openText as NSString).length
        asSeparateUndoStep {
            applyEdits([(NSRange(location: start, length: 0), openText), (NSRange(location: end, length: 0), closeText)],
                       selection: NSRange(location: start + openLength, length: end - start))
        }
    }

    /// While the list of widgets is showing, it gets the arrow keys, Return, Tab and Escape.
    public override func doCommand(by selector: Selector) {
        if handleWidgetMenuCommand(selector) { return }
        if hasExtraCursors, handleMultiCursorCommand(selector) { return }
        super.doCommand(by: selector)
    }

    public override func cut(_ sender: Any?) {
        guard hasExtraCursors else { return super.cut(sender) }
        cutAtCursors(to: .general)
    }

    /// While a dead key is held, the accent shows at the primary cursor; the finished
    /// character is typed at all of them.
    public override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        guard hasExtraCursors else { return super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange) }
        isDrivingCursors = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        isDrivingCursors = false
        refreshExtraCursorDisplay()
    }

    public override func unmarkText() {
        isDrivingCursors = hasExtraCursors
        super.unmarkText()
        isDrivingCursors = false
    }

    private func commitMarkedTextAtCursors(_ string: Any, typed: String, replacementRange: NSRange) {
        isDrivingCursors = true
        super.insertText(string, replacementRange: replacementRange)
        isDrivingCursors = false
        // The primary cursor has its text; the others get it as an edit of their own.
        let (cursors, primary) = cursorsWithPrimary()
        let pieces = cursors.enumerated().map { i, cursor -> (NSRange, NSAttributedString)? in
            guard i != primary else { return nil }
            return (cursor.range, NSAttributedString(string: typed, attributes: attributesForInsertion(at: cursor.range)))
        }
        performMultiEdit(pieces, cursors: cursors, primary: primary, kind: .typing)
    }

    public override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, hasExtraCursors { refreshExtraCursorDisplay() }
        return became
    }

    public override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned, hasExtraCursors { DispatchQueue.main.async { [weak self] in self?.refreshExtraCursorDisplay() } }
        if resigned {
            caretOverlay.caret = nil
            hideCompletionMenu()
            if selectedAnswer != nil { needsDisplay = true }
        }
        return resigned
    }

    // MARK: Return, Tab, Delete

    public override func insertNewline(_ sender: Any?) {
        // Return finishes a tag being typed.
        if !hasMarkedText(), selectedRanges.count == 1 { makeTypedTags(around: selectedRange(), finishing: true) }
        let sel = selectedRange()
        guard !hasMarkedText(), selectedRanges.count == 1 else { return super.insertNewline(sender) }
        // Bold, italic, strikethrough and highlighting stay on the line they were used on: the new line starts plain.
        clearInlineTypingFormatting()
        defer { clearInlineTypingFormatting() }
        // Return on a selected table goes into it.
        if let (index, _) = selectedTable, let table = tableView(at: index) {
            table.activate(TableView.Cell(row: 0, column: 0))
            return
        }
        let prefix = linePrefix(containing: sel.location)

        // Return at the end of an opening ``` line adds the closing fence below.
        if sel.length == 0, sel.location == prefix.contentEnd, CodeParser.isFence(ns, prefix),
           !CodeParser.fencedBlocks(ns).contains(where: { NSLocationInRange(prefix.start, $0) }) {
            let indent = String(repeating: "\t", count: prefix.indent)
            super.insertText("\n" + indent + "\n" + indent + "```", replacementRange: sel)
            setSelectedRange(NSRange(location: sel.location + 1 + prefix.indent, length: 0))
            return
        }
        // Return at the end of a `---` line makes it a horizontal rule, as in Markdown.
        if sel.length == 0, sel.location == prefix.contentEnd, prefix.marker == nil, !isInCodeBlock(prefix),
           NoteWidget.isMarkdownRule(ns.substring(with: prefix.contentRange)) {
            insertWidget(.hr, replacing: NSRange(location: prefix.start, length: prefix.contentEnd - prefix.start))
            return
        }
        if sel.length == 0, sel.location == prefix.contentEnd, smartChecklistsEnabled,
           let section = SmartChecklists.doneSections(in: ownedStorage).first(where: { $0.header == prefix.start }) {
            // Return at the end of a Done header (collapsed or not) starts a line below the
            // whole section, since nothing can be typed in among its items.
            let end = NSMaxRange(section.range)
            let indent = String(repeating: "\t", count: prefix.indent)
            let endsLine = end > 0 && LineParser.isNewline(ns.character(at: end - 1))
            let line = endsLine ? indent + "\n" : "\n" + indent
            let caret = endsLine ? end + prefix.indent : end + 1 + prefix.indent
            applyEdits([(NSRange(location: end, length: 0), line)], selection: NSRange(location: caret, length: 0))
            return
        }
        if sel.length == 0, sel.location == prefix.contentEnd, isCollapsed(prefix.paragraphRange),
           let hidden = FoldParser.hiddenRange(ofParagraph: prefix.paragraphRange, in: ownedStorage) {
            // Return at the end of a collapsed line starts the next line after what it hides.
            var end = NSMaxRange(hidden)
            if end > 0, LineParser.isNewline(ns.character(at: end - 1)) { end -= 1 }
            var line = "\n" + String(repeating: "\t", count: prefix.indent)
            if let marker = prefix.marker { line += (marker == .checked ? Marker.unchecked : marker).text }
            let inserted = NSRange(location: end, length: (line as NSString).length)
            applyEdits([(NSRange(location: end, length: 0), line)],
                       selection: NSRange(location: NSMaxRange(inserted), length: 0))
            ownedStorage.removeAttribute(.stBold, range: inserted)
            ownedStorage.removeAttribute(.stItalic, range: inserted)
            ownedStorage.removeAttribute(.stStrikethrough, range: inserted)
            ownedStorage.removeAttribute(.stHighlight, range: inserted)
            return
        }
        guard prefix.length > 0, sel.location >= prefix.contentStart else { return super.insertNewline(sender) }

        if sel.length == 0 && prefix.isContentEmpty {
            // Return on an empty item ends the list: outdent first, then drop the marker.
            if prefix.indent > 0, let edit = indentEdit(prefix, by: -1) {
                applyEdits([edit])
            } else if let range = prefix.markerRange {
                applyEdits([(range, "")])
            }
            return
        }

        var continuation = "\n" + String(repeating: "\t", count: prefix.indent)
        if let marker = prefix.marker {
            continuation += (marker == .checked ? Marker.unchecked : marker).text
        }
        super.insertText(continuation, replacementRange: sel)
    }

    public override func insertTab(_ sender: Any?) {
        guard !hasMarkedText() else { return super.insertTab(sender) }
        if moveToMathTerm(forward: true) { return }
        shiftIndent(by: 1)
    }

    public override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText() else { return super.insertBacktab(sender) }
        if moveToMathTerm(forward: false) { return }
        shiftIndent(by: -1)
    }

    @objc public func indentLines(_ sender: Any?) { shiftIndent(by: 1) }
    @objc public func outdentLines(_ sender: Any?) { shiftIndent(by: -1) }

    func shiftIndent(by delta: Int) {
        guard isEditable else { return }
        // Lines nested under the selected ones always come along, keeping their shape.
        let selected = ns.paragraphRange(for: unionOfSelection)
        var starts = LineParser.paragraphStarts(ns, covering: selected)
        let childrenEnd = indentChildrenEnd(of: selected)
        if childrenEnd > NSMaxRange(selected) {
            starts += LineParser.paragraphStarts(ns, covering: NSRange(location: NSMaxRange(selected), length: childrenEnd - NSMaxRange(selected)))
        }
        let lines = starts.map { LineParser.parse(ns, paragraphContaining: $0) }
        // Indenting a line as far as it goes would flatten what's nested under it, so nothing moves.
        if delta > 0, lines.contains(where: { $0.indent >= LineParser.maxIndent }) { NSSound.beep(); return }
        var edits: [(NSRange, String)] = []
        for prefix in lines {
            guard var edit = indentEdit(prefix, by: delta) else { continue }
            if delta > 0, wouldJoinDoneSection(prefix, indentedBy: delta) {
                // Indented, the line straight after a Done section would read as a note on its
                // last item and be taken into it: an empty line keeps it out.
                // (Every indent edit starts at the start of its line.)
                edit.1 = "\n" + edit.1
            }
            edits.append(edit)
        }
        if edits.isEmpty { NSSound.beep(); return }
        applyEdits(edits, actionName: delta > 0 ? "Indent" : "Outdent")
    }

    // MARK: Moving lines

    @objc public func moveLinesUp(_ sender: Any?) { moveLines(up: true) }
    @objc public func moveLinesDown(_ sender: Any?) { moveLines(up: false) }

    /// The whole paragraphs the selection touches. A selection ending right at the start
    /// of a line doesn't take that line along.
    private var selectedLinesRange: NSRange {
        var sel = unionOfSelection
        if sel.length > 0, ns.character(at: NSMaxRange(sel) - 1) == 0x0A {
            sel.length -= 1
        }
        return ns.paragraphRange(for: sel)
    }

    /// The shallowest indentation among the lines of `block`.
    private func minimumIndent(of block: NSRange) -> Int {
        LineParser.paragraphStarts(ns, covering: block)
            .map { LineParser.parse(ns, paragraphContaining: $0).indent }.min() ?? 0
    }

    /// Where the lines nested under `block`'s lines (indented deeper than the shallowest of them,
    /// straight after it) end. `NSMaxRange(block)` if there are none.
    func indentChildrenEnd(of block: NSRange) -> Int {
        let level = minimumIndent(of: block)
        var end = NSMaxRange(block)
        while end < ns.length {
            let line = LineParser.parse(ns, paragraphContaining: end)
            guard line.indent > level, NSMaxRange(line.paragraphRange) > end else { break }
            end = NSMaxRange(line.paragraphRange)
        }
        return end
    }

    /// Whether lines starting at `block` would be part of `owner`'s section if they came right
    /// after it: nested deeper under a line, or anything but a heading as high under a heading.
    private func wouldBelong(_ block: NSRange, under owner: NSRange) -> Bool {
        let parent = LineParser.parse(ns, paragraphRange: owner)
        let line = LineParser.parse(ns, paragraphContaining: block.location)
        let level = HeadingParser.level(ns, parent)
        if level > 0 {
            let lineLevel = HeadingParser.level(ns, line)
            return lineLevel == 0 || lineLevel > level
        }
        return line.indent > parent.indent
    }

    /// Swaps the selected lines with the line above or below them, keeping the selection on
    /// the moved text.
    func moveLines(up: Bool) {
        guard isEditable, !hasMarkedText() else { return }
        var block = selectedLinesRange
        let folded = foldedRanges
        // A collapsed line takes what it hides along.
        if let hidden = folded.first(where: { $0.location == NSMaxRange(block) }) { block = NSUnionRange(block, hidden) }
        // The lines nested under the moved ones always come along.
        let childrenEnd = indentChildrenEnd(of: block)
        if childrenEnd > NSMaxRange(block) { block.length = childrenEnd - block.location }
        let level = minimumIndent(of: block)
        var neighbor: NSRange
        if up {
            guard block.location > 0 else { NSSound.beep(); return }
            neighbor = ns.paragraphRange(for: NSRange(location: block.location - 1, length: 0))
        } else {
            guard NSMaxRange(block) < ns.length else { NSSound.beep(); return }
            neighbor = ns.paragraphRange(for: NSRange(location: NSMaxRange(block), length: 0))
        }
        // Lines never land between a line at their own level and what's nested under it: they
        // hop over a sibling together with its nested lines.
        var hopped = false
        if up {
            var start = neighbor.location
            while LineParser.parse(ns, paragraphContaining: start).indent > level, start > 0 {
                start = ns.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
            }
            if start < neighbor.location {
                neighbor = NSRange(location: start, length: block.location - start)
                hopped = true
            }
        } else if LineParser.parse(ns, paragraphContaining: neighbor.location).indent == level {
            let end = indentChildrenEnd(of: neighbor)
            if end > NSMaxRange(neighbor) {
                neighbor.length = end - neighbor.location
                hopped = true
            }
        }
        // Next to a collapsed section, the lines hop over it whole, unless where they'd land
        // belongs to it, in which case it's expanded once they're there.
        let section: NSRange? = hopped ? nil
            : up ? folded.first { NSMaxRange($0) == block.location }
                 : folded.first { $0.location == NSMaxRange(neighbor) }
        if let section, section.location > 0 {
            let owner = ns.paragraphRange(for: NSRange(location: section.location - 1, length: 0))
            if !wouldBelong(block, under: owner) {
                neighbor = NSUnionRange(owner, section)
            }
        }
        // Done sections stay with their groups.
        guard let kept = checklistMove(block, past: neighbor, up: up) else { NSSound.beep(); return }
        (block, neighbor) = kept
        if kept.neighbor.length == 0 { NSSound.beep(); return }
        let (first, second) = up ? (neighbor, block) : (block, neighbor)
        let whole = NSUnionRange(first, second)
        // The lower of the two is the one that may lack a trailing newline (at the end of the
        // note). After the swap the newline has to sit between them instead.
        let upper = NSMutableAttributedString(attributedString: ownedStorage.attributedSubstring(from: first))
        let lower = NSMutableAttributedString(attributedString: ownedStorage.attributedSubstring(from: second))
        if !lower.string.hasSuffix("\n") {
            let newline = upper.attributedSubstring(from: NSRange(location: upper.length - 1, length: 1))
            upper.deleteCharacters(in: NSRange(location: upper.length - 1, length: 1))
            lower.append(newline)
        }
        let result = NSMutableAttributedString(attributedString: lower)
        result.append(upper)

        let sel = selectedRange()
        let shift = up ? -neighbor.length : lower.length
        guard shouldChangeText(in: whole, replacementString: result.string) else { return }
        ownedStorage.beginEditing()
        ownedStorage.replaceCharacters(in: whole, with: result)
        ownedStorage.endEditing()
        didChangeText()
        undoManager?.setActionName(up ? "Move Line Up" : "Move Line Down")
        let start = sel.location + shift
        setSelectedRange(NSRange(location: start, length: min(sel.length, ns.length - start)))
        scrollRangeToVisible(selectedRange())
    }

    public override func deleteBackward(_ sender: Any?) {
        // An answer isn't text, so there's nothing to delete; Delete just lets go of it.
        if selectedAnswer != nil { selectedAnswer = nil; return }
        if !hasMarkedText(), filterOperations(typing: "") { return }
        if deleteBackwardAroundDone() { return }
        // Past a collapsed line's ellipsis, Backspace deletes from the end of what it hides.
        openSectionPastEllipsis()
        if deleteInMathDeclaration(forward: false) { return }
        let sel = selectedRange()
        dashBulletCaret = nil
        if sel.length == 0, selectedRanges.count == 1, !hasMarkedText() {
            // Deleting the opener of an empty automatic pair deletes its closer too.
            if sel.location > 0, sel.location < ns.length,
               ownedStorage.attribute(.stAutoCloser, at: sel.location, effectiveRange: nil) != nil,
               isEmptyPair(ns.character(at: sel.location - 1), ns.character(at: sel.location)) {
                setSelectedRange(NSRange(location: sel.location - 1, length: 2))
                return super.deleteBackward(sender)
            }
            if selectWidgetBeforeLine() { return }
            let prefix = linePrefix(containing: sel.location)
            if prefix.length > 0, sel.location == prefix.contentStart {
                if let range = prefix.markerRange {
                    applyEdits([(range, "")], selection: NSRange(location: range.location, length: 0))
                } else {
                    applyEdits([(NSRange(location: prefix.start, length: 1), "")])
                }
                return
            }
        }
        super.deleteBackward(sender)
    }

    public override func deleteForward(_ sender: Any?) {
        if selectedAnswer != nil { selectedAnswer = nil; return }
        // Just before or after an ellipsis, Delete opens the section and deletes as usual.
        if !openSectionPastEllipsis(), selectedRanges.count == 1, selectedRange().length == 0, !hasMarkedText(),
           let section = collapsedSection(endingAt: selectedRange().location) {
            openSection(section, caretAtEnd: false)
        }
        if deleteInMathDeclaration(forward: true) { return }
        let sel = selectedRange()
        if sel.length == 0, selectedRanges.count == 1, !hasMarkedText() {
            let prefix = linePrefix(containing: sel.location)
            let paraEnd = NSMaxRange(prefix.paragraphRange)
            if sel.location == prefix.contentEnd, paraEnd > prefix.contentEnd, paraEnd < ns.length {
                let next = linePrefix(containing: paraEnd)
                if next.length > 0 {
                    let range = NSRange(location: sel.location, length: paraEnd - sel.location + next.length)
                    applyEdits([(range, "")], selection: NSRange(location: sel.location, length: 0))
                    return
                }
            }
        }
        super.deleteForward(sender)
    }

    // MARK: Keeping the caret out of markers

    public override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !isPlacingEllipsisCaret, caretPastEllipsis {
            caretPastEllipsis = false
            needsDisplay = true
        }
        if !isDrivingCursors, !isEditingAtCursors, !isFollowingEdit {
            // A click (without ⌘), or anything else that sets the selection, leaves one cursor.
            clearExtraCursors()
            primaryAnchor = nil
        }
        var adjusted = ranges
        if let caret = dashBulletCaret, ranges.first?.rangeValue != NSRange(location: caret, length: 0) {
            dashBulletCaret = nil
        }
        if pendingFoldReveal {
            // After an edit: whatever the selection lands on is shown, not skipped over.
            // (Not after undo, which selects what it put back: what was collapsed stays so.)
            pendingFoldReveal = false
            if !isChangingHistory { revealFolds(containing: adjusted.map(\.rangeValue)) }
        }
        adjusted = adjustingForFolds(adjusted, from: selectedRange())
        if !stillSelecting || isTrackingClick {
            adjusted = keepingCaretOffDoneItems(adjusted, from: selectedRanges, byMouse: isTrackingClick)
        }
        if adjusted.count == 1, let r = adjusted.first?.rangeValue, r.length == 0, r.location <= ns.length {
            let prefix = linePrefix(containing: r.location)
            if prefix.length > 0, r.location >= prefix.start, r.location < prefix.contentStart {
                adjusted = [NSValue(range: NSRange(location: prefix.contentStart, length: 0))]
            }
        }
        if !isSelectingAnswer { selectedAnswer = nil }
        // A moved caret is drawn afresh where it lands.
        caretOverlay.caret = nil
        let old = selectedRange().location
        super.setSelectedRanges(adjusted, affinity: affinity, stillSelecting: stillSelecting)
        if !stillSelecting, !isMakingTags, !(undoManager?.isUndoing ?? false), !(undoManager?.isRedoing ?? false) {
            scheduleTagMaking(from: old)
        }
        if !stillSelecting { updateWidgetCompletion(typing: false) }
        updateSystemMathCompletion()
        refreshTableSelection()
        // An ellipsis shows whether it's selected.
        if !foldedRanges.isEmpty {
            for section in ellipsisSections {
                if let rect = ellipsisRect(forParagraph: section.paragraph) { setNeedsDisplay(rect.insetBy(dx: -3, dy: -3)) }
            }
        }
    }

    /// If the caret sits at the start of an item's text, moving left jumps to the previous line.
    private func moveBackOverPrefix() -> Bool {
        let sel = selectedRange()
        guard sel.length == 0, selectedRanges.count == 1 else { return false }
        let prefix = linePrefix(containing: sel.location)
        guard prefix.length > 0, sel.location == prefix.contentStart else { return false }
        if prefix.start > 0 {
            setSelectedRange(NSRange(location: prefix.start - 1, length: 0))
        }
        return true
    }

    public override func moveDown(_ sender: Any?) {
        caretPastEllipsis = false
        let before = selectedRange()
        super.moveDown(sender)
        enterTableIfCaretLanded(from: before, down: true)
    }

    public override func moveUp(_ sender: Any?) {
        caretPastEllipsis = false
        let before = selectedRange()
        super.moveUp(sender)
        enterTableIfCaretLanded(from: before, down: false)
    }

    public override func moveLeft(_ sender: Any?) {
        if stepLeftOverEllipsis() { return }
        if enterTableSideways(right: false) { return }
        if !moveBackOverPrefix() { super.moveLeft(sender) }
    }

    public override func moveBackward(_ sender: Any?) {
        if stepLeftOverEllipsis() { return }
        if enterTableSideways(right: false) { return }
        if !moveBackOverPrefix() { super.moveBackward(sender) }
    }

    public override func moveRight(_ sender: Any?) {
        if stepRightOverEllipsis() { return }
        if !enterTableSideways(right: true) { super.moveRight(sender) }
    }

    public override func moveForward(_ sender: Any?) {
        if stepRightOverEllipsis() { return }
        if !enterTableSideways(right: true) { super.moveForward(sender) }
    }

    /// → at the end of a collapsed line stops just past its ellipsis before going on to the
    /// next line.
    private func stepRightOverEllipsis() -> Bool {
        guard !hasExtraCursors, selectedRanges.count == 1, selectedRange().length == 0, !caretPastEllipsis,
              let section = collapsedSection(endingAt: selectedRange().location) else {
            caretPastEllipsis = false
            return false
        }
        placeCaretPastEllipsis(section)
        return true
    }

    /// ← just past an ellipsis goes before it; ← at the start of the line after a collapsed
    /// section stops just past its ellipsis.
    private func stepLeftOverEllipsis() -> Bool {
        guard !hasExtraCursors, selectedRanges.count == 1, selectedRange().length == 0 else { return false }
        if sectionPastEllipsis != nil {
            placeCaretBeforeEllipsis()
            return true
        }
        let caret = selectedRange().location
        let line = linePrefix(containing: caret)
        guard caret == line.contentStart,
              let section = ellipsisSections.first(where: { NSMaxRange($0.hidden) == line.start }) else { return false }
        placeCaretPastEllipsis(section)
        return true
    }

    public override func moveWordLeft(_ sender: Any?) {
        _ = moveBackOverPrefix()
        super.moveWordLeft(sender)
    }

    public override func moveWordBackward(_ sender: Any?) {
        _ = moveBackOverPrefix()
        super.moveWordBackward(sender)
    }

    // MARK: Checkboxes

    func checkboxParagraph(at point: NSPoint) -> LinePrefix? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let index = noteLayoutManager.characterIndex(for: p, in: container, fractionOfDistanceBetweenInsertionPoints: nil)
        let prefix = LineParser.parse(ns, paragraphContaining: index)
        guard let marker = prefix.marker, marker.isCheckbox,
              let box = noteLayoutManager.markerRect(forCharacterAt: prefix.markerLocation) else { return nil }
        return box.insetBy(dx: -4, dy: -4).contains(p) ? prefix : nil
    }

    @objc private func menuSentAction(_ notification: Notification) { flushChecklistTidy() }

    @objc private func undoneOrRedone(_ notification: Notification) {
        guard let manager = notification.object as? UndoManager, manager === undoManager else { return }
        tagMakingPaused = true
        // What was left alone while the undo was under way, now it's done; and what it put
        // back stays collapsed if it was.
        pendingFoldReveal = false
        refreshFolds()
    }

    public override func keyDown(with event: NSEvent) {
        tagMakingPaused = false
        // ⌥⌘⌫ deletes the lines with the caret, and everything nested under them.
        if event.keyCode == 51, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .option], isEditable {
            deleteLinesWithChildren(nil)
            return
        }
        super.keyDown(with: event)
    }

    /// Deletes every line the selection touches, with the lines nested under each, leaving
    /// the caret at the start of the line after them (or at the end of the line before, at
    /// the end of the note).
    @objc public func deleteLinesWithChildren(_ sender: Any?) {
        guard ns.length > 0 else { return }
        // Each selection's lines (with several cursors, each cursor's), merged where they meet.
        var spans: [NSRange] = []
        for selection in cursorsWithPrimary().cursors.map(\.range) {
            let lines = LineParser.paragraphStarts(ns, covering: selection).map { LineParser.parse(ns, paragraphContaining: $0) }
            guard let first = lines.first, let last = lines.last else { continue }
            var end = NSMaxRange(last.paragraphRange)
            for line in lines {
                if let deepest = descendants(of: line).last { end = max(end, NSMaxRange(deepest.paragraphRange)) }
            }
            spans.append(NSRange(location: first.paragraphRange.location, length: end - first.paragraphRange.location))
        }
        spans.sort { $0.location < $1.location }
        var merged: [NSRange] = []
        for span in spans {
            if let previous = merged.last, span.location <= NSMaxRange(previous) {
                merged[merged.count - 1] = NSUnionRange(previous, span)
            } else {
                merged.append(span)
            }
        }
        guard var last = merged.last else { return }
        // The last lines of the note take the line break before them along, so no empty line
        // is left behind.
        if NSMaxRange(last) == ns.length, last.location > 0, !LineParser.isNewline(ns.character(at: ns.length - 1)) {
            last = NSRange(location: last.location - 1, length: last.length + 1)
            merged[merged.count - 1] = last
        }
        // A caret where each run of lines was.
        var removed = 0
        let carets = merged.map { span -> TextCursor in
            defer { removed += span.length }
            return .caret(span.location - removed)
        }
        let hadExtras = hasExtraCursors
        clearExtraCursors()
        asSeparateUndoStep {
            applyEdits(merged.map { ($0, "") }, selection: NSRange(location: carets[0].head, length: 0), actionName: "Delete Lines")
        }
        if hadExtras, carets.count > 1 { setCursors(carets, primary: 0) }
    }

    public override func mouseDown(with event: NSEvent) {
        tagMakingPaused = false
        let point = convert(event.locationInWindow, from: nil)
        if !event.modifierFlags.contains(.control), handleImageMouseDown(event, at: point) { return }
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty, let item = doneItemDelete(at: point) {
            deleteDoneItem(at: item)
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .control]).isEmpty, let header = doneHeader(at: point) {
            if isEditable, header.menu.contains(point) {
                showDoneMenu(header: header.paragraph.location, at: header.menu)
            } else {
                toggleFold(atParagraph: header.paragraph.location)
            }
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .control]).isEmpty, let section = ellipsis(at: point) {
            // Clicking the ellipsis opens what it stands for.
            toggleFold(atParagraph: section.paragraph.location, recursive: event.modifierFlags.contains(.option))
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty, event.clickCount == 1,
           let section = pastEllipsis(at: point) {
            window?.makeFirstResponder(self)
            placeCaretPastEllipsis(section)
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .control]).isEmpty, let para = chevronParagraph(at: point) {
            toggleFold(atParagraph: para.location, recursive: event.modifierFlags.contains(.option))
            return
        }
        if isEditable, event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let index = widgetArrow(at: point) {
            toggleWidgetDirection(at: index)
            return
        }
        if isEditable, event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let label = numlistLabel(at: point) {
            showNumlistOptions(at: label.index, rect: label.rect)
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty, event.clickCount == 1,
           followTOC(at: point) {
            return
        }
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let chip = optionsChip(at: point) {
            showWidgetOptions(at: chip.index, rect: chip.rect)
            return
        }
        if !event.modifierFlags.contains(.control), !event.modifierFlags.contains(.shift), let location = mathAnswer(at: point) {
            selectAnswer(at: location)
            return
        }
        if isEditable, event.modifierFlags.intersection([.shift, .command, .control]).isEmpty,
           let prefix = checkboxParagraph(at: point) {
            toggleCheckboxes(at: [prefix], withChildren: event.modifierFlags.contains(.option))
            return
        }
        if isEditable, event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let hit = stamp(at: point) {
            showStampEditor(at: hit.index)
            return
        }
        if !event.modifierFlags.contains(.control), event.clickCount == 1,
           let (_, attachment) = chip(at: point) {
            open(attachment.chip)
            return
        }
        // Clicking a tag picks its color.
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty, event.clickCount == 1,
           let (index, tag) = tag(at: point) {
            let rect = rect(forCharacterAt: index)
            TagColors.menu(for: tag.name).popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.maxY + 4), in: self)
            return
        }
        // A plain click on a number math works with selects it, ready to be typed over.
        if isEditable, event.clickCount == 1, event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let term = mathTerm(at: point) {
            let before = selectedRange()
            super.mouseDown(with: event)
            selectClickedTerm(term, selectionBefore: before)
            return
        }
        if isEditable, event.modifierFlags.intersection([.shift, .command, .option, .control]) == .command {
            addCursor(with: event)
            return
        }
        // AppKit's own click-and-drag tracking runs inside this call, until the button comes up.
        isTrackingClick = true
        super.mouseDown(with: event)
        isTrackingClick = false
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty { selectVariableEverywhere() }
    }

    private var showingHandCursor = false
    private var checkboxHoverArea: NSTrackingArea?

    /// Mouse-moved events come only from this view's own tracking area, so they stop at the
    /// edge of the visible text. (Window-wide mouse-moved events made NSTextView keep setting
    /// the I-beam even after the pointer left the note.)
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = checkboxHoverArea { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        checkboxHoverArea = area
    }

    /// How much of the top of the visible text the title bar covers while it's showing (none
    /// while it's hidden). Tables keep what sticks to the top of the note below it, so their
    /// handles and frozen rows can still be reached.
    var titleBarCover: CGFloat = 0 {
        didSet {
            guard titleBarCover != oldValue else { return }
            for table in tableViews.values { table.titleBarCoverDidChange() }
        }
    }

    /// Height of the strip along the top of the visible text that something else (the hover
    /// title bar) is covering. The pointer there is an arrow, not an I-beam.
    var coveredTopHeight: CGFloat = 0 {
        didSet {
            guard coveredTopHeight != oldValue, let window else { return }
            window.invalidateCursorRects(for: self)
            // Cursor rects only act when the pointer crosses into one, so a pointer already
            // inside the changed area (e.g. just below the bar as it hides) keeps the old
            // cursor until it leaves the window. Set the right one now.
            guard window.isKeyWindow else { return }
            let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            guard visibleRect.contains(point) else { return }
            if !uncoveredRect.contains(point) {
                NSCursor.arrow.set()
            } else if !showingHandCursor {
                NSCursor.iBeam.set()
            }
        }
    }

    /// The visible part of the text not covered from above. (The view is flipped.)
    private var uncoveredRect: NSRect {
        var rect = visibleRect
        let cut = min(max(coveredTopHeight, 0), rect.height)
        rect.origin.y += cut
        rect.size.height -= cut
        return rect
    }

    public override func resetCursorRects() {
        guard coveredTopHeight > 0 else { return super.resetCursorRects() }
        addCursorRect(uncoveredRect, cursor: .iBeam)
    }

    public override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if coveredTopHeight > 0, !uncoveredRect.contains(point) {
            NSCursor.arrow.set()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    /// ⌘ over an edge of a table's image shows the cursor for cropping it straight away.
    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if let table = tableView(atPoint: point) { return table.refreshCursor(modifiers: event.modifierFlags) }
        // ⌥ turns the I-beam into the crosshair for selecting a block of text, but over a
        // checkbox, chevron or anything else that's clicked, the pointer stays a hand.
        if cropSession == nil, uncoveredRect.contains(point), isOverClickable(point) { NSCursor.pointingHand.set() }
    }

    /// Whether `point` is over something a click acts on (a checkbox, chevron, chip and so on),
    /// where the pointer is a hand.
    func isOverClickable(_ point: NSPoint) -> Bool {
        (isEditable && (checkboxParagraph(at: point) != nil || widgetArrow(at: point) != nil || optionsChip(at: point) != nil
                        || stamp(at: point) != nil || numlistLabel(at: point) != nil))
            || chip(at: point) != nil || chevronParagraph(at: point) != nil || doneHeader(at: point) != nil
            || doneItemDelete(at: point) != nil || ellipsis(at: point) != nil || tocHeading(at: point) != nil
    }

    /// The collapsed section whose ellipsis is under `point`.
    func ellipsis(at point: NSPoint) -> (paragraph: NSRange, hidden: NSRange)? {
        ellipsisSections.first { ellipsisRect(forParagraph: $0.paragraph)?.insetBy(dx: -2, dy: -2).contains(point) == true }
    }

    /// The collapsed section whose line `point` is on, out past its ellipsis.
    func pastEllipsis(at point: NSPoint) -> (paragraph: NSRange, hidden: NSRange)? {
        ellipsisSections.first { section in
            guard let rect = ellipsisRect(forParagraph: section.paragraph) else { return false }
            let line = self.rect(forCharacterAt: LineParser.parse(ns, paragraphRange: section.paragraph).contentEnd)
            return point.x > rect.maxX + 2 && point.y >= line.minY && point.y < line.maxY
        }
    }

    public override func mouseMoved(with event: NSEvent) {
        // While cropping, the crop overlay sets the cursor.
        guard cropSession == nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        // A table sets its own cursors.
        if uncoveredRect.contains(point), tableView(atPoint: point) != nil {
            setHoveredChip(nil)
            showingHandCursor = false
            return
        }
        guard uncoveredRect.contains(point) else {
            setHoveredChip(nil)
            setHoveredSum(nil)
            setHoveredFold(nil)
            setHoveredDone(nil)
            setHoveredDoneItem(nil)
            if showingHandCursor { NSCursor.arrow.set() }
            showingHandCursor = false
            return
        }
        let hoveredChip = chip(at: point)
        setHoveredChip(hoveredChip?.0)
        let hoveredStamp = isEditable ? stamp(at: point) : nil
        setHoveredStamp(hoveredStamp?.attachment)
        setHoveredSum(widgetChip(at: point).flatMap { $0.block.kind == .sum ? $0 : nil })
        setHoveredFold(foldableParagraph(at: point))
        setHoveredDone(hoveredDoneSection(at: point))
        setHoveredDoneItem(isEditable ? doneItem(at: point)?.start : nil)
        let overCheckbox = isOverClickable(point)
        var cursor: NSCursor? = overCheckbox ? .pointingHand : nil
        if let hit = image(at: point) {
            cursor = isEditable ? hit.edge?.cursor ?? .arrow : .arrow
        }
        if let cursor {
            cursor.set()
        } else if showingHandCursor {
            // Back over text: with ⌥ held, the crosshair for selecting a block of it.
            (event.modifierFlags.contains(.option) ? NSCursor.crosshair : NSCursor.iBeam).set()
        }
        showingHandCursor = cursor != nil
    }

    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHoveredChip(nil)
        setHoveredStamp(nil)
        setHoveredSum(nil)
        setHoveredFold(nil)
        setHoveredDone(nil)
        setHoveredDoneItem(nil)
        if showingHandCursor { NSCursor.arrow.set() }
        showingHandCursor = false
    }

    /// Toggles `prefixes`' checkboxes. With `withChildren`, every checkbox nested under them
    /// (the following lines indented deeper) is set to the same new state.
    private func toggleCheckboxes(at prefixes: [LinePrefix], withChildren: Bool = false) {
        var boxes = prefixes.filter { $0.marker?.isCheckbox == true }
        guard !boxes.isEmpty else { return }
        if smartChecklistsEnabled { return toggleSmartCheckboxes(boxes, withChildren: withChildren) }
        let checkAll = boxes.contains { $0.marker == .unchecked }
        if withChildren {
            var seen = Set(boxes.map(\.start))
            for box in boxes {
                for child in descendants(of: box) where child.marker?.isCheckbox == true && !seen.contains(child.start) {
                    seen.insert(child.start)
                    boxes.append(child)
                }
            }
            boxes = boxes.filter { $0.marker != (checkAll ? .checked : .unchecked) }
            boxes.sort { $0.start < $1.start }
        }
        let edits = boxes.map { (NSRange(location: $0.markerLocation + 1, length: 1), checkAll ? "x" : " ") }
        applyEdits(edits, selection: selectedRange(), actionName: checkAll ? "Check" : "Uncheck")
    }

    // MARK: Format menu actions

    private var unionOfSelection: NSRange {
        let ranges = selectedRanges.map(\.rangeValue)
        guard let first = ranges.first else { return NSRange(location: 0, length: 0) }
        return ranges.dropFirst().reduce(first) { NSUnionRange($0, $1) }
    }

    private var selectedPrefixes: [LinePrefix] {
        LineParser.paragraphStarts(ns, covering: unionOfSelection).map { LineParser.parse(ns, paragraphContaining: $0) }
    }

    /// The lines nested under `parent`: those after it indented deeper, up to the first line
    /// that isn't.
    func descendants(of parent: LinePrefix) -> [LinePrefix] {
        var result: [LinePrefix] = []
        var loc = NSMaxRange(parent.paragraphRange)
        while loc < ns.length {
            let line = LineParser.parse(ns, paragraphContaining: loc)
            guard line.indent > parent.indent, NSMaxRange(line.paragraphRange) > loc else { break }
            result.append(line)
            loc = NSMaxRange(line.paragraphRange)
        }
        return result
    }

    @objc public func toggleChecked(_ sender: Any?) {
        let boxes = selectedPrefixes.filter { $0.marker?.isCheckbox == true }
        if boxes.isEmpty { NSSound.beep(); return }
        toggleCheckboxes(at: boxes)
    }

    /// Like `toggleChecked`, but also sets every checkbox nested under the toggled ones.
    @objc public func toggleCheckedWithChildren(_ sender: Any?) {
        let boxes = selectedPrefixes.filter { $0.marker?.isCheckbox == true }
        if boxes.isEmpty { NSSound.beep(); return }
        toggleCheckboxes(at: boxes, withChildren: true)
    }

    @objc public func toggleBulletList(_ sender: Any?) { toggleList(.bullet) }
    @objc public func toggleChecklist(_ sender: Any?) { toggleList(.unchecked) }

    /// Makes the selected lines quote lines, or plain lines again if they all are already.
    @objc public func toggleQuote(_ sender: Any?) { toggleList(.quote) }

    func toggleList(_ kind: Marker) {
        guard isEditable else { return }
        var prefixes = selectedPrefixes
        // Lines of code stay as they are.
        if kind == .quote { prefixes = prefixes.filter { !isInCodeBlock($0) } }
        guard !prefixes.isEmpty else { NSSound.beep(); return }
        let matches: (LinePrefix) -> Bool = { kind.isCheckbox ? $0.marker?.isCheckbox == true : $0.marker == kind }
        let removing = prefixes.allSatisfy(matches)
        var edits: [(NSRange, String)] = []
        for prefix in prefixes {
            if removing {
                if let range = prefix.markerRange { edits.append((range, "")) }
            } else if !matches(prefix) {
                let range = prefix.markerRange ?? NSRange(location: prefix.markerLocation, length: 0)
                edits.append((range, kind.text))
            }
        }
        applyEdits(edits, actionName: kind == .bullet ? "Bulleted List" : kind == .quote ? "Quote"
                    : kind == .numbered ? "Numbered List" : "Checklist")
    }

    @objc public func toggleBold(_ sender: Any?) { toggle(.stBold, actionName: "Bold") }
    @objc public func toggleItalic(_ sender: Any?) { toggle(.stItalic, actionName: "Italic") }
    @objc public func toggleStrikethrough(_ sender: Any?) { toggle(.stStrikethrough, actionName: "Strikethrough") }

    /// The formatting Clear Formatting takes off: everything set on the text itself rather than
    /// written into it, as code, headings, lists and quotes are.
    static let clearableKeys: [NSAttributedString.Key] = [.stBold, .stItalic, .stStrikethrough, .stHighlight]

    /// ⌘\: takes bold, italic, strikethrough and highlighting off the selection, or, with nothing
    /// selected, off whatever is typed next. Code, headings, lists, quotes and links stay.
    @objc public func clearFormatting(_ sender: Any?) {
        guard isEditable else { return }
        if let table = editingTable { return table.clearFormatting() }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if ranges.isEmpty { return clearInlineTypingFormatting() }
        guard hasClearableFormatting(in: ranges),
              shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: nil) else { return }
        ownedStorage.beginEditing()
        for range in ranges { Self.clearableKeys.forEach { ownedStorage.removeAttribute($0, range: range) } }
        ownedStorage.endEditing()
        didChangeText()
        undoManager?.setActionName("Clear Formatting")
        noteLayoutManager.invalidateDisplay(forCharacterRange: ranges.reduce(ranges[0]) { NSUnionRange($0, $1) })
        clearInlineTypingFormatting()
    }

    /// Whether Clear Formatting has anything to do: in the selection, or for what's typed next.
    var canClearFormatting: Bool {
        if let table = editingTable { return table.hasClearableFormatting }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if ranges.isEmpty { return Self.clearableKeys.contains { typingAttributes[$0] != nil } }
        return hasClearableFormatting(in: ranges)
    }

    private func hasClearableFormatting(in ranges: [NSRange]) -> Bool {
        ranges.contains { range in
            Self.clearableKeys.contains { key in
                var found = false
                ownedStorage.enumerateAttribute(key, in: range, options: []) { value, _, stop in
                    if value != nil { found = true; stop.pointee = true }
                }
                return found
            }
        }
    }

    private func toggle(_ key: NSAttributedString.Key, actionName: String) {
        guard isEditable else { return }
        // In a table, it's the cell being edited, or the selected cells, that change.
        if let table = editingTable { return table.toggleFormat(key, actionName: actionName) }
        // Turning formatting on turns code off: inline code in the selection loses its
        // backticks, and a caret in inline code steps out of it.
        if isTurningOn(key) { leaveInlineCode() }
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        // Code blocks can't be bold, italic or struck through, so those parts of the selection are left alone.
        let ranges = selected.flatMap(textOutsideCode)
        if !selected.isEmpty && ranges.isEmpty { NSSound.beep(); return }
        if ranges.isEmpty {
            if isCaretInCode { NSSound.beep(); return }
            var attrs = typingAttributes
            attrs[key] = attrs[key] == nil ? true : nil
            attrs[.font] = style.font(bold: attrs[.stBold] != nil, italic: attrs[.stItalic] != nil)
            typingAttributes = attrs
            return
        }
        let turnOn = !isApplied(key, in: ranges)
        guard shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: nil) else { return }
        ownedStorage.beginEditing()
        for range in ranges {
            if turnOn {
                ownedStorage.addAttribute(key, value: true, range: range)
            } else {
                ownedStorage.removeAttribute(key, range: range)
            }
        }
        ownedStorage.endEditing()
        didChangeText()
        undoManager?.setActionName(actionName)
    }

    /// Whether every character of text (ignoring markers, indentation and newlines) has `key`.
    func isApplied(_ key: NSAttributedString.Key, in ranges: [NSRange]) -> Bool {
        var sawText = false
        for range in ranges {
            for start in LineParser.paragraphStarts(ns, covering: range) {
                let content = LineParser.parse(ns, paragraphContaining: start).contentRange
                let overlap = NSIntersectionRange(content, range)
                guard overlap.length > 0 else { continue }
                sawText = true
                var all = true
                ownedStorage.enumerateAttribute(key, in: overlap, options: []) { value, _, stop in
                    if value == nil { all = false; stop.pointee = true }
                }
                if !all { return false }
            }
        }
        if sawText { return true }
        return ranges.allSatisfy { range in
            var all = true
            ownedStorage.enumerateAttribute(key, in: range, options: []) { value, _, stop in
                if value == nil { all = false; stop.pointee = true }
            }
            return all
        }
    }

    func isActive(_ key: NSAttributedString.Key) -> Bool {
        if let table = editingTable { return table.isFormatActive(key) }
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if selected.isEmpty { return !isCaretInCode && typingAttributes[key] != nil }
        let ranges = selected.flatMap(textOutsideCode)
        return !ranges.isEmpty && isApplied(key, in: ranges)
    }

    /// Whether bold, italic and strikethrough can apply to the selection: some of it is outside
    /// code blocks. (Inline code they turn back into text.)
    var canStyleSelection: Bool {
        if let table = editingTable { return table.canFormatSelection }
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if selected.isEmpty { return !isInCodeBlock(LineParser.parse(ns, paragraphContaining: selectedRange().location)) }
        let blocks = CodeParser.fencedBlocks(ns)
        return selected.contains { range in
            LineParser.paragraphStarts(ns, covering: range).contains { start in !blocks.contains { NSLocationInRange(start, $0) } }
        }
    }

    // MARK: Code

    /// Inline code spans and fenced blocks that overlap `range`.
    func codeRanges(overlapping range: NSRange) -> [NSRange] {
        var result = CodeParser.fencedBlocks(ns).filter { NSIntersectionRange($0, range).length > 0 }
        for start in LineParser.paragraphStarts(ns, covering: range) {
            let prefix = LineParser.parse(ns, paragraphContaining: start)
            guard !isInCodeBlock(prefix) else { continue }
            result += CodeParser.inlineSpans(ns, in: prefix.contentRange).filter { NSIntersectionRange($0, range).length > 0 }
        }
        return result.sorted { $0.location < $1.location }
    }

    /// The parts of `range` that aren't code.
    func textOutsideCode(_ range: NSRange) -> [NSRange] {
        var pieces: [NSRange] = []
        var loc = range.location
        for code in codeRanges(overlapping: range) {
            if code.location > loc { pieces.append(NSRange(location: loc, length: code.location - loc)) }
            loc = max(loc, NSMaxRange(code))
        }
        if loc < NSMaxRange(range) { pieces.append(NSRange(location: loc, length: NSMaxRange(range) - loc)) }
        return pieces
    }

    var hasSelection: Bool { selectedRanges.contains { $0.rangeValue.length > 0 } }

    /// Whether toggling `key` now would turn it on: for a caret, always worth making room for;
    /// for a selection, unless all of its text outside code already has it.
    func isTurningOn(_ key: NSAttributedString.Key) -> Bool {
        let outside = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }.flatMap(textOutsideCode)
        return !hasSelection || outside.isEmpty || !isApplied(key, in: outside)
    }

    /// Makes room for formatting where code is: inline code the selection touches loses its
    /// backticks, keeping the same text selected; a caret inside inline code steps out of it,
    /// before the opening backticks from its start, and past the closing ones from anywhere
    /// else. Fenced blocks stay.
    func leaveInlineCode() {
        guard selectedRanges.count == 1, !hasExtraCursors else { return }
        let sel = selectedRange()
        func ticks(at location: Int) -> Int {
            var n = 0
            while location + n < ns.length, ns.character(at: location + n) == 0x60 { n += 1 }
            return n
        }
        if sel.length == 0 {
            let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
            guard !isInCodeBlock(prefix), let span = CodeParser.inlineSpans(ns, in: prefix.contentRange).first(where: {
                sel.location > $0.location && sel.location < NSMaxRange($0)
            }) else { return }
            // (Closing and reopening it at the caret can't work: the two sets of backticks
            // would meet and read as one longer run, keeping it all code.)
            let n = ticks(at: span.location)
            let target = sel.location <= span.location + n ? span.location : NSMaxRange(span)
            setSelectedRange(NSRange(location: target, length: 0))
            return
        }
        var spans: [NSRange] = []
        for start in LineParser.paragraphStarts(ns, covering: sel) {
            let prefix = LineParser.parse(ns, paragraphContaining: start)
            guard !isInCodeBlock(prefix) else { continue }
            spans += CodeParser.inlineSpans(ns, in: prefix.contentRange).filter { NSIntersectionRange($0, sel).length > 0 }
        }
        guard !spans.isEmpty else { return }
        var removed: [NSRange] = []
        for span in spans {
            let n = ticks(at: span.location)
            removed.append(NSRange(location: span.location, length: n))
            removed.append(NSRange(location: NSMaxRange(span) - n, length: n))
        }
        // Where a place in the text ends up once the backticks are gone.
        func mapped(_ p: Int) -> Int {
            p - removed.reduce(0) { $0 + max(0, min(p, NSMaxRange($1)) - $1.location) }
        }
        let start = mapped(sel.location), end = mapped(NSMaxRange(sel))
        applyEdits(removed.map { ($0, "") }, selection: NSRange(location: start, length: end - start), actionName: "Code")
    }

    /// Whether the caret is inside code, between its backticks or within a fenced block.
    var isCaretInCode: Bool {
        let caret = selectedRange().location
        return codeContaining(caret) != nil
    }

    /// The inline span or fenced block that a caret at `location` would type into.
    private func codeContaining(_ location: Int) -> NSRange? {
        let prefix = LineParser.parse(ns, paragraphContaining: location)
        if isInCodeBlock(prefix) {
            return CodeParser.fencedBlocks(ns).first { NSLocationInRange(prefix.start, $0) }
        }
        return CodeParser.inlineSpans(ns, in: prefix.contentRange).first {
            location > $0.location && location < NSMaxRange($0)
        }
    }

    /// Whether the selection is code: inside one inline span or one fenced block.
    var isSelectionCode: Bool {
        if let table = editingTable { return table.isSelectionCode }
        let sel = selectedRange()
        guard let code = codeContaining(sel.location) ?? codeContaining(sel.location + 1) else { return false }
        return sel.location >= code.location && NSMaxRange(sel) <= NSMaxRange(code)
    }

    /// Turns the selection into inline code, or back into text. Bold, italic and strikethrough are removed
    /// from text that becomes code. A selection across lines becomes a fenced block, and
    /// inside a fenced block this removes the fences.
    @objc public func toggleCode(_ sender: Any?) {
        if isEditable, let table = editingTable { return table.toggleCode() }
        guard isEditable, selectedRanges.count == 1 else { NSSound.beep(); return }
        let sel = selectedRange()
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)

        if isInCodeBlock(prefix), let block = CodeParser.fencedBlocks(ns).first(where: { NSLocationInRange(prefix.start, $0) }) {
            removeFences(of: block)
            return
        }
        let spans = CodeParser.inlineSpans(ns, in: prefix.contentRange)
        if let span = spans.first(where: { sel.location >= $0.location && NSMaxRange(sel) <= NSMaxRange($0)
                                           && (sel.length > 0 || (sel.location > $0.location && sel.location < NSMaxRange($0))) }) {
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            asSeparateUndoStep {
                applyEdits([(NSRange(location: span.location, length: ticks), ""),
                            (NSRange(location: NSMaxRange(span) - ticks, length: ticks), "")], actionName: "Code")
            }
            return
        }
        if sel.length == 0 {
            asSeparateUndoStep {
                applyEdits([(sel, "``")], selection: NSRange(location: sel.location + 1, length: 0), actionName: "Code")
            }
            setAutoCloser(true, at: sel.location + 1)
            return
        }
        if ns.substring(with: sel).contains(where: \.isNewline) {
            wrapSelection(sel, open: "`", close: "`")
            return
        }

        // Absorb any code the selection overlaps, so the result is one span.
        var range = sel
        for span in spans where NSIntersectionRange(span, sel).length > 0 { range = NSUnionRange(range, span) }
        let inner = NSMutableAttributedString(attributedString: ownedStorage.attributedSubstring(from: range))
        for span in spans.reversed() where NSIntersectionRange(span, range).length == span.length {
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            let local = span.location - range.location
            inner.deleteCharacters(in: NSRange(location: local + span.length - ticks, length: ticks))
            inner.deleteCharacters(in: NSRange(location: local, length: ticks))
        }
        let all = NSRange(location: 0, length: inner.length)
        for key in [NSAttributedString.Key.stBold, .stItalic, .stStrikethrough, .stHighlight, .stInlineCode, .stAutoCloser] {
            inner.removeAttribute(key, range: all)
        }
        let fence = inner.string.contains("`") ? "``" : "`"
        var tickAttrs = inner.length > 0 ? inner.attributes(at: 0, effectiveRange: nil) : typingAttributes
        tickAttrs = Self.withoutDerivedKeys(tickAttrs)
        tickAttrs[.stBold] = nil
        tickAttrs[.stItalic] = nil
        tickAttrs[.stHighlight] = nil
        tickAttrs[.stStrikethrough] = nil
        let replacement = NSMutableAttributedString(string: fence, attributes: tickAttrs)
        replacement.append(inner)
        replacement.append(NSAttributedString(string: fence, attributes: tickAttrs))
        asSeparateUndoStep {
            guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
            ownedStorage.replaceCharacters(in: range, with: replacement)
            didChangeText()
            undoManager?.setActionName("Code")
            setSelectedRange(NSRange(location: range.location + fence.utf16.count, length: inner.length))
        }
    }

    private func removeFences(of block: NSRange) {
        let open = ns.paragraphRange(for: NSRange(location: block.location, length: 0))
        let closeStart = ns.paragraphRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0))
        var close = closeStart
        // The closing fence ends the text: take the newline before it instead of after.
        if NSMaxRange(close) == ns.length, close.location > NSMaxRange(open),
           !LineParser.isNewline(ns.character(at: NSMaxRange(close) - 1)) {
            close = NSRange(location: close.location - 1, length: close.length + 1)
        }
        asSeparateUndoStep {
            applyEdits([(open, ""), (close, "")], actionName: "Code")
        }
    }

    // MARK: Headings

    /// The heading level of the paragraph holding the caret (or the selection's first line).
    var currentHeadingLevel: Int {
        let prefix = LineParser.parse(ns, paragraphContaining: selectedRange().location)
        return isInCodeBlock(prefix) ? 0 : HeadingParser.level(ns, prefix)
    }

    /// Menu and toolbar action: the sender's tag is the level, 0 for body text.
    @objc public func setHeading(_ sender: Any?) {
        let level = (sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? 0
        applyHeading(level: level)
    }

    /// Makes every selected line a heading of `level` (0 for body text). Applying the level
    /// the lines already have turns them back into body text. List markers are replaced.
    public func applyHeading(level: Int) {
        guard isEditable, (0...HeadingParser.maxLevel).contains(level) else { return }
        let prefixes = selectedPrefixes.filter { !isInCodeBlock($0) && !CodeParser.isFence(ns, $0) }
        guard !prefixes.isEmpty else { NSSound.beep(); return }
        let target = level > 0 && prefixes.allSatisfy { HeadingParser.level(ns, $0) == level } ? 0 : level
        var edits: [(NSRange, String)] = []
        for prefix in prefixes {
            let current = HeadingParser.level(ns, prefix)
            guard current != target || prefix.marker != nil else { continue }
            let marks = target > 0 ? String(repeating: "#", count: target) + " " : ""
            let end = prefix.contentStart + (current > 0 ? current + 1 : 0)
            edits.append((NSRange(location: prefix.markerLocation, length: end - prefix.markerLocation), marks))
        }
        guard !edits.isEmpty else { return }
        applyEdits(edits, actionName: target > 0 ? "Heading" : "Body Text")
    }

    public override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)), selectedAnswer != nil { return true }
        if hasExtraCursors, item.action == #selector(copy(_:)) || item.action == #selector(cut(_:)) {
            return !copyRanges.isEmpty && (item.action == #selector(copy(_:)) || isEditable)
        }
        return validateFormatItem(item) ?? super.validateUserInterfaceItem(item)
    }

    public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(copy(_:)), selectedAnswer != nil { return true }
        if hasExtraCursors, item.action == #selector(copy(_:)) || item.action == #selector(cut(_:)) {
            return !copyRanges.isEmpty && (item.action == #selector(copy(_:)) || isEditable)
        }
        return validateFormatItem(item) ?? super.validateMenuItem(item)
    }

    /// Where ⌘C puts a selected math answer. Checks swap in a private pasteboard.
    nonisolated(unsafe) static var answerPasteboard: NSPasteboard = .general

    /// With a math answer selected, copies the answer.
    public override func copy(_ sender: Any?) {
        if hasExtraCursors, selectedAnswer == nil {
            if !copyAtCursors(to: .general) { NSSound.beep() }
            return
        }
        guard let answer = selectedAnswerText else { return super.copy(sender) }
        let pboard = Self.answerPasteboard
        pboard.clearContents()
        pboard.setString(answer, forType: .string)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateClipboardWatch()
        updateImageAnimation()
    }

    /// The caret stays out of sight while an answer is selected. While bold is on it's thicker,
    /// while italic is on it leans like italic text does, while strikethrough is on a small ~
    /// crosses its middle, and while highlighting is on a dot of the highlight's color hangs from its foot.
    public override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        let on = flag && selectedAnswer == nil
        lastCaretWidth = rect.width
        // At the end of a collapsed line, the caret is drawn before its ellipsis, or after it
        // when it's just past it.
        if selectedRanges.count == 1, !hasExtraCursors, selectedRange().length == 0, !foldedRanges.isEmpty,
           let section = collapsedSection(endingAt: selectedRange().location),
           let ellipsis = ellipsisRect(forParagraph: section.paragraph) {
            let gap = Self.ellipsisGap(style.regular)
            var moved = rect
            moved.origin.x = caretPastEllipsis ? ellipsis.maxX + gap : ellipsis.minX - gap - rect.width / 2
            let shape = caretShape
            super.drawInsertionPoint(in: rect, color: color, turnedOn: false)
            caretOverlay.caret = on ? CaretOverlayView.Caret(rect: moved, color: color, bold: shape.bold, italic: shape.italic,
                                                             highlight: shape.highlight, strikethrough: shape.strikethrough) : nil
            return
        }
        extraCaretsView.textViewDrewCaret(in: rect, on: on)
        let shape = caretShape
        guard on, shape.isShaped else {
            caretOverlay.caret = nil
            return super.drawInsertionPoint(in: rect, color: color, turnedOn: on)
        }
        super.drawInsertionPoint(in: rect, color: color, turnedOn: false)
        caretOverlay.caret = CaretOverlayView.Caret(rect: rect, color: color, bold: shape.bold, italic: shape.italic,
                                                    highlight: shape.highlight, strikethrough: shape.strikethrough)
    }

    /// Whatever is typed next: bold, italic, highlighted, struck through, or any mix.
    struct CaretShape: Equatable {
        var bold = false
        var italic = false
        var highlight: HighlightColor?
        var strikethrough = false

        /// Whether the caret looks any different from a regular one.
        var isShaped: Bool { bold || italic || highlight != nil || strikethrough }
    }

    var caretShape: CaretShape {
        guard selectedRange().length == 0, selectedRanges.count == 1 else { return CaretShape() }
        let attrs = typingAttributes
        return CaretShape(bold: attrs[.stBold] != nil, italic: attrs[.stItalic] != nil,
                          highlight: (attrs[.stHighlight] as? String).flatMap(HighlightColor.init(rawValue:)),
                          strikethrough: attrs[.stStrikethrough] != nil)
    }

    /// How far an italic caret leans: about the slant of the system font's italic.
    static let caretSlant: CGFloat = 0.2

    /// The caret drawn in `rect` (a regular caret's rectangle, in this flipped view), made
    /// `boldening` points thicker when it's bold.
    /// How much thicker than a regular caret a bold one is.
    static let caretBoldening: CGFloat = 1.5

    static func caretPath(in rect: NSRect, bold: Bool, italic: Bool, boldening: CGFloat = caretBoldening) -> NSBezierPath {
        let regular = max(rect.width, 1)
        let width = bold ? regular + boldening : regular
        // The lean pivots on the caret's middle, so it stays centred on the gap between letters.
        let lean = italic ? rect.height * caretSlant / 2 : 0
        let x = rect.midX - width / 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x + lean, y: rect.minY))
        path.line(to: NSPoint(x: x + lean + width, y: rect.minY))
        path.line(to: NSPoint(x: x - lean + width, y: rect.maxY))
        path.line(to: NSPoint(x: x - lean, y: rect.maxY))
        path.close()
        return path
    }

    /// The ~ across a struck-through caret in `rect`: one wave, centred on the caret's middle
    /// (which an italic caret's lean pivots on), and level however the caret leans. It's stroked
    /// at the caret's width, so it's thicker when the caret is bold.
    static func caretSquigglePath(in rect: NSRect, bold: Bool, boldening: CGFloat = caretBoldening) -> NSBezierPath {
        let width = rect.height * 0.5
        let rise = rect.height * 0.09
        let path = NSBezierPath()
        let steps = 24
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            // Up then down, like a ~ (y grows downwards in this flipped view).
            let point = NSPoint(x: rect.midX - width / 2 + width * t, y: rect.midY - rise * sin(2 * .pi * t))
            step == 0 ? path.move(to: point) : path.line(to: point)
        }
        path.lineWidth = max(rect.width, 1) + (bold ? boldening : 0)
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// How wide the dot under a highlighting caret is, border included.
    static let caretDotDiameter: CGFloat = 7

    /// The dot under a highlighting caret in `rect`: centred under the caret's foot (which an
    /// italic caret's lean moves left), its top border running into the caret so they read as one.
    static func caretDotRect(in rect: NSRect, italic: Bool) -> NSRect {
        let lean = italic ? rect.height * caretSlant / 2 : 0
        let border = max(rect.width, 1)
        let d = caretDotDiameter
        return NSRect(x: rect.midX - lean - d / 2, y: rect.maxY - border, width: d, height: d)
    }

    private func validateFormatItem(_ item: NSValidatedUserInterfaceItem) -> Bool? {
        // Bold, italic and code apply to the cell being edited, or the selected cells.
        if let table = editingTable, let valid = table.validateFormatItem(item) { return valid }
        guard let valid = validateNoteFormatItem(item) else { return nil }
        // While a table's cell is being edited, the note's other formatting doesn't apply.
        return editingTable == nil && valid
    }

    private func validateNoteFormatItem(_ item: NSValidatedUserInterfaceItem) -> Bool? {
        if let valid = validateHighlightItem(item) { return valid }
        switch item.action {
        case #selector(toggleBold(_:)):
            (item as? NSMenuItem)?.state = isActive(.stBold) ? .on : .off
            return isEditable && canStyleSelection
        case #selector(toggleItalic(_:)):
            (item as? NSMenuItem)?.state = isActive(.stItalic) ? .on : .off
            return isEditable && canStyleSelection
        case #selector(clearFormatting(_:)):
            return isEditable && canClearFormatting
        case #selector(toggleStrikethrough(_:)):
            (item as? NSMenuItem)?.state = isActive(.stStrikethrough) ? .on : .off
            return isEditable && canStyleSelection
        case #selector(toggleCode(_:)):
            (item as? NSMenuItem)?.state = isSelectionCode ? .on : .off
            return isEditable
        case #selector(setHeading(_:)):
            if let menuItem = item as? NSMenuItem { menuItem.state = currentHeadingLevel == menuItem.tag ? .on : .off }
            return isEditable
        case #selector(toggleChecked(_:)), #selector(toggleCheckedWithChildren(_:)):
            return isEditable && selectedPrefixes.contains { $0.marker?.isCheckbox == true }
        case #selector(insertLink(_:)):
            return isEditable && !isSelectionInCode
        case #selector(showMathOperations(_:)):
            return mathOperationTarget != nil
        case #selector(paste(_:)) where isEditable && ImagePasteboard.hasImages(Self.imagePasteboard):
            return true
        case #selector(toggleQuote(_:)):
            (item as? NSMenuItem)?.state = isEditable && !selectedPrefixes.isEmpty
                && selectedPrefixes.allSatisfy { $0.isQuote && !isInCodeBlock($0) } ? .on : .off
            return isEditable
        case #selector(toggleBulletList(_:)), #selector(toggleChecklist(_:)), #selector(toggleNumberedList(_:)),
             #selector(indentLines(_:)), #selector(outdentLines(_:)),
             #selector(moveLinesUp(_:)), #selector(moveLinesDown(_:)):
            return isEditable
        default:
            return nil
        }
    }

    // MARK: Link chips

    typealias ChipEditorPresenter = (NoteTextView, LinkChip, Bool, NSRect, @escaping (LinkChipEditor.Result?) -> Void) -> Void

    /// Shows the chip editor. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentChipEditor: ChipEditorPresenter = { view, chip, isNew, rect, finish in
        view.chipPopover = LinkChipEditor.show(for: chip, isNew: isNew, relativeTo: rect, of: view,
                                               suggestions: { [weak view] in view?.linkSuggestions() ?? [] },
                                               openAddress: { [weak view] address in view?.open(LinkChip(url: address)) },
                                               onFinish: finish)
    }

    /// Where ⌘K looks for an address to start the new chip with.
    nonisolated(unsafe) static var linkPasteboard: NSPasteboard = .general

    private var chipPopover: NSPopover?
    private weak var hoveredChip: LinkChipAttachment?

    /// Whether the caret, or any part of the selection, is code.
    var isSelectionInCode: Bool {
        let sel = selectedRange()
        return sel.length == 0 ? isCaretInCode : !codeRanges(overlapping: sel).isEmpty
    }

    /// The chip drawn under `point` (in view coordinates), with its character index.
    func chip(at point: NSPoint) -> (Int, LinkChipAttachment)? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? LinkChipAttachment
        else { return nil }
        let rect = noteLayoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        return rect.contains(p) ? (index, attachment) : nil
    }

    /// Where the character at `index` is drawn, in view coordinates.
    func rect(forCharacterAt index: Int) -> NSRect {
        guard let container = textContainer else { return .zero }
        let glyphs = noteLayoutManager.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
        return noteLayoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// The character index of `chip`, if it's still in the text.
    func location(of chip: LinkChip) -> Int? {
        var found: Int?
        ownedStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ownedStorage.length),
                                        options: []) { value, range, stop in
            if (value as? LinkChipAttachment)?.chip === chip { found = range.location; stop.pointee = true }
        }
        return found
    }

    private func redraw(_ chip: LinkChip, relayout: Bool) {
        guard let index = location(of: chip) else { return }
        let range = NSRange(location: index, length: 1)
        if relayout { noteLayoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil) }
        noteLayoutManager.invalidateDisplay(forCharacterRange: range)
    }

    private func setHoveredChip(_ index: Int?) {
        let attachment = index.flatMap { ownedStorage.attribute(.attachment, at: $0, effectiveRange: nil) as? LinkChipAttachment }
        guard attachment !== hoveredChip else { return }
        for (candidate, on) in [(hoveredChip, false), (attachment, true)] {
            guard let candidate, let cell = candidate.attachmentCell as? LinkChipCell else { continue }
            cell.isHovered = on
            redraw(candidate.chip, relayout: false)
        }
        hoveredChip = attachment
    }

    func open(_ chip: LinkChip) {
        if let target = NoteLinkTarget(chip.url) { return follow(target) }
        guard !chip.url.isEmpty, let url = URL(string: chip.url) else { NSSound.beep(); return }
        NSWorkspace.shared.open(url)
    }

    /// ⌘K: makes a new chip at the caret and opens its editor, starting from the address on the
    /// clipboard if there is one. Selected text becomes the title (or the address, if it is one).
    /// With just a chip selected, edits that chip.
    @objc public func insertLink(_ sender: Any?) {
        guard isEditable, selectedRanges.count == 1, !isSelectionInCode else { NSSound.beep(); return }
        let sel = selectedRange()
        if sel.length == 1,
           let attachment = ownedStorage.attribute(.attachment, at: sel.location, effectiveRange: nil) as? LinkChipAttachment {
            editChip(attachment, at: sel.location, isNew: false)
            return
        }
        var url = Self.linkPasteboard.string(forType: .string).flatMap(LinkChip.webURL(in:))?.absoluteString ?? ""
        var title = ""
        if sel.length > 0 {
            let selected = ns.substring(with: sel).replacingOccurrences(of: "\u{FFFC}", with: "")
            if let typed = LinkChip.webURL(in: selected) {
                url = typed.absoluteString
            } else if !selected.contains(where: \.isNewline) {
                title = selected.trimmingCharacters(in: .whitespaces)
            }
        }
        let chip = LinkChip(url: url, title: title)
        let replacement = LinkChipAttachment.string(for: chip, attributes: attributesForInsertion(at: sel))
        var inserted = false
        asSeparateUndoStep {
            guard shouldChangeText(in: sel, replacementString: replacement.string) else { return }
            ownedStorage.replaceCharacters(in: sel, with: replacement)
            didChangeText()
            undoManager?.setActionName(Self.insertLinkActionName)
            setSelectedRange(NSRange(location: sel.location + 1, length: 0))
            inserted = true
        }
        guard inserted, let attachment = ownedStorage.attribute(.attachment, at: sel.location, effectiveRange: nil)
                as? LinkChipAttachment else { return }
        editChip(attachment, at: sel.location, isNew: true)
    }

    static let insertLinkActionName = "Insert Link"

    func editChip(_ attachment: LinkChipAttachment, at index: Int, isNew: Bool) {
        guard isEditable else { return }
        // Right-clicking a chip in another note doesn't focus that note, so bring it forward
        // first; otherwise the popover can open behind the note that was in front.
        if let window, !window.isKeyWindow || window.firstResponder !== self {
            if !NSApp.isActive { NSApp.activate() }
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(self)
        }
        scrollRangeToVisible(NSRange(location: index, length: 1))
        Self.presentChipEditor(self, attachment.chip, isNew, rect(forCharacterAt: index)) { [weak self] result in
            self?.chipPopover = nil
            self?.finishEditing(attachment, isNew: isNew, result: result)
        }
    }

    /// Applies what was done in the chip editor. A new chip is filled in place, so a single
    /// undo removes it; changes to an existing chip are their own undoable step.
    func finishEditing(_ attachment: LinkChipAttachment, isNew: Bool, result: LinkChipEditor.Result?) {
        let old = attachment.chip
        guard let index = location(of: old) else { return }
        guard let result, !result.url.isEmpty else {
            // Escape on a new chip, or an emptied address: the chip goes.
            if isNew || result != nil { removeChip(at: index, undoingInsert: isNew) }
            return
        }
        let urlChanged = result.url != old.url
        var title = result.title
        // A title that came from the old page is looked up again for the new one.
        if urlChanged && !isNew && title == old.title { title = "" }
        var icon = result.iconEdited ? result.icon.flatMap(LinkChip.thumbnail) : old.icon
        if urlChanged && !result.iconEdited { icon = nil }
        let lookUpTitle = title.isEmpty
        let lookUpIcon = icon == nil && (urlChanged || result.iconEdited || isNew)

        let target: LinkChip
        if isNew {
            old.url = result.url
            old.title = title
            old.icon = icon
            target = old
            redraw(old, relayout: true)
            onChipChange?()
        } else {
            guard urlChanged || title != old.title || result.iconEdited else { return }
            target = LinkChip(url: result.url, title: title, icon: icon)
            let range = NSRange(location: index, length: 1)
            let attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: index, effectiveRange: nil))
            let replacement = LinkChipAttachment.string(for: target, attributes: attrs)
            asSeparateUndoStep {
                guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
                ownedStorage.replaceCharacters(in: range, with: replacement)
                didChangeText()
                undoManager?.setActionName("Edit Link")
            }
        }
        if lookUpTitle || lookUpIcon { lookUp(target, title: lookUpTitle, icon: lookUpIcon) }
    }

    private func removeChip(at index: Int, undoingInsert: Bool) {
        if undoingInsert, let undo = undoManager, undo.canUndo, undo.undoActionName == Self.insertLinkActionName {
            undo.undo()
            return
        }
        applyEdits([(NSRange(location: index, length: 1), "")], selection: NSRange(location: index, length: 0),
                   actionName: "Remove Link")
    }

    /// Fills in a chip's missing title and icon from its page, when they arrive.
    func lookUp(_ chip: LinkChip, title: Bool, icon: Bool) {
        let requested = chip.url
        guard let url = URL(string: requested), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        LinkMetadata.fetch(url) { [weak self] result in
            guard chip.url == requested else { return }
            var changed = false
            if title, chip.title.isEmpty,
               let found = result.title?.trimmingCharacters(in: .whitespacesAndNewlines), !found.isEmpty {
                chip.title = found
                changed = true
            }
            if icon, chip.icon == nil, let found = result.icon.flatMap(LinkChip.thumbnail) {
                chip.icon = found
                changed = true
            }
            guard changed, let self, self.location(of: chip) != nil else { return }
            self.redraw(chip, relayout: true)
            self.onChipChange?()
        }
    }

    // MARK: Images

    /// Where pasting and Copy Image read and write images. Checks swap in a private pasteboard.
    nonisolated(unsafe) static var imagePasteboard: NSPasteboard = .general

    typealias WidthPickerPresenter = (NoteTextView, CGFloat, ClosedRange<Int>, NSRect, @escaping (CGFloat?) -> Void) -> Void

    /// Shows the maximum-width picker. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentWidthPicker: WidthPickerPresenter = { view, width, range, rect, finish in
        view.widthPopover = ImageWidthPicker.show(width: width, range: range, relativeTo: rect, of: view, onFinish: finish)
    }

    private var widthPopover: NSPopover?

    typealias TableSizePickerPresenter = (NSView, String, CGFloat, ClosedRange<Int>, NSRect, @escaping (CGFloat?) -> Void) -> Void

    /// Shows the picker for a table column's maximum width or a row's maximum height. Checks
    /// swap it out so no popover appears.
    nonisolated(unsafe) static var presentTableSizePicker: TableSizePickerPresenter = { view, title, value, range, rect, finish in
        ImageWidthPicker.show(width: value, range: range, title: title, relativeTo: rect, of: view, onFinish: finish)
    }

    struct ImageHit {
        var index: Int
        var attachment: ImageAttachment
        /// The image, in view coordinates.
        var rect: NSRect
        /// The line the image sits on.
        var cell: NSRect
        /// The edge under the pointer, when it's on one.
        var edge: ImageEdge?
    }

    /// The image (or the edge of one) under `point`, in view coordinates.
    func image(at point: NSPoint) -> ImageHit? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? ImageAttachment
        else { return nil }
        let cell = rect(forCharacterAt: index)
        let rect = attachment.block.imageRect(inCell: cell)
        let edge = ImageEdge.at(point, of: rect)
        guard edge != nil || rect.contains(point) else { return nil }
        return ImageHit(index: index, attachment: attachment, rect: rect, cell: cell, edge: edge)
    }

    /// The image that is the whole selection, if one is.
    var selectedImage: (Int, ImageAttachment)? {
        let sel = selectedRange()
        guard selectedRanges.count == 1, sel.length == 1,
              let attachment = ownedStorage.attribute(.attachment, at: sel.location, effectiveRange: nil) as? ImageAttachment
        else { return nil }
        return (sel.location, attachment)
    }

    func location(of attachment: ImageAttachment) -> Int? {
        var found: Int?
        ownedStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ownedStorage.length),
                                        options: []) { value, range, stop in
            if value as? ImageAttachment === attachment { found = range.location; stop.pointee = true }
        }
        return found
    }

    /// A click on an image selects it, a double-click makes it fill the note's width, and
    /// dragging an edge or corner sets its maximum width.
    private func handleImageMouseDown(_ event: NSEvent, at point: NSPoint) -> Bool {
        guard isEditable, let hit = image(at: point) else { return false }
        window?.makeFirstResponder(self)
        // ⌘-double-clicking takes the crop off.
        if event.modifierFlags.contains(.command), event.clickCount == 2 {
            setSelectedRange(NSRange(location: hit.index, length: 1))
            resetCrop(hit.attachment, at: hit.index)
            return true
        }
        // ⌘-dragging an edge crops instead of resizing.
        if event.modifierFlags.contains(.command), let edge = hit.edge, event.clickCount == 1, hit.attachment.block.image != nil {
            quickCrop(hit, edge: edge, from: event)
            return true
        }
        if event.modifierFlags.contains(.shift) {
            extendSelection(toImageAt: hit.index)
            return true
        }
        if let edge = hit.edge, event.clickCount == 1 {
            trackResize(hit, edge: edge, from: event)
            return true
        }
        // Pressing an image that's part of a larger selection drags the whole selection.
        let sel = selectedRange()
        if event.clickCount == 1, sel.length > 1, NSLocationInRange(hit.index, sel) { return false }
        setSelectedRange(NSRange(location: hit.index, length: 1))
        if event.clickCount == 2 {
            updateImage(at: hit.index, actionName: "Fill Width") { $0.maxWidth = nil }
        } else {
            trackMove(hit, from: event)
        }
        return true
    }

    /// Shift-clicking an image extends the selection to take in all of it. (NSTextView's own
    /// shift-click goes to the nearer side of the image, which often leaves it out.)
    private func extendSelection(toImageAt index: Int) {
        let sel = selectedRange()
        guard sel.location != NSNotFound else { return setSelectedRange(NSRange(location: index, length: 1)) }
        if index >= sel.location {
            setSelectedRange(NSRange(location: sel.location, length: index + 1 - sel.location))
        } else {
            setSelectedRange(NSRange(location: index, length: NSMaxRange(sel) - index))
        }
    }

    // MARK: Moving images

    /// Where a dragged image would go: the start of a paragraph (or the end of the text), and
    /// the height of the gap above it, in view coordinates, for the indicator line.
    struct DropSlot: Equatable {
        var index: Int
        var y: CGFloat
    }

    /// The gap between paragraphs nearest `point` (in view coordinates).
    func dropSlot(at point: NSPoint) -> DropSlot? {
        guard let container = textContainer else { return nil }
        let layout = noteLayoutManager
        layout.ensureLayout(for: container)
        let origin = textContainerOrigin
        var slots: [DropSlot] = []
        var previousBottom: CGFloat?
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            let first = layout.glyphIndexForCharacter(at: para.location)
            let last = layout.glyphIndexForCharacter(at: NSMaxRange(para) - 1)
            let top = layout.lineFragmentRect(forGlyphAt: first, effectiveRange: nil).minY
            let bottom = layout.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil).maxY
            slots.append(DropSlot(index: para.location, y: ((previousBottom ?? top) + top) / 2 + origin.y))
            previousBottom = bottom
            loc = NSMaxRange(para)
        }
        if ns.length == 0 {
            slots.append(DropSlot(index: 0, y: origin.y))
        } else if ns.character(at: ns.length - 1) == 0x0A {
            // The empty line after a final line break.
            let extra = layout.extraLineFragmentRect
            let top = extra.isEmpty ? (previousBottom ?? 0) : extra.minY
            slots.append(DropSlot(index: ns.length, y: ((previousBottom ?? top) + top) / 2 + origin.y))
        } else {
            slots.append(DropSlot(index: ns.length, y: (previousBottom ?? 0) + origin.y + 2))
        }
        return slots.min { abs($0.y - point.y) < abs($1.y - point.y) }
    }

    /// Inline code, tags and highlights get their backgrounds here, where they aren't clipped to the text
    /// container; see `NoteLayoutManager.drawSpanBackgrounds`.
    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        noteLayoutManager.drawSpanBackgrounds(in: rect, origin: textContainerOrigin)
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawEllipses(in: dirtyRect)
        if selectedRanges.count == 1, selectedRange().length == 0 { extraCaretsView.textViewDrew(dirtyRect) }
        guard let target = dropIndicator, let container = textContainer else { return }
        NSColor.controlAccentColor.set()
        guard case .gap(let slot) = target else {
            if case .caret(_, let rect) = target { rect.fill() }
            return
        }
        let left = textContainerOrigin.x, right = left + container.size.width
        let y = slot.y.rounded()
        NSColor.controlAccentColor.set()
        let dot: CGFloat = 7
        // Drawing is clipped to the text container, so the circle starts inside it.
        let circle = NSBezierPath(ovalIn: NSRect(x: left + 1, y: y - dot / 2, width: dot, height: dot))
        circle.lineWidth = 2
        circle.stroke()
        NSRect(x: left + 1 + dot, y: y - 1, width: right - left - 1 - dot, height: 2).fill()
    }

    // MARK: Dragging text and images

    /// Dragging an image drags just it. A click that doesn't move selects it.
    private func trackMove(_ hit: ImageHit, from event: NSEvent) {
        guard let window else { return }
        let origin = convert(event.locationInWindow, from: nil)
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            let p = convert(next.locationInWindow, from: nil)
            guard hypot(p.x - origin.x, p.y - origin.y) > 4 else { continue }
            // The picture under the pointer, scaled down if it's big, held where it was grabbed.
            let size = hit.rect.size
            let scale = min(1, 160 / max(size.width, 1), 160 / max(size.height, 1))
            let frame = NSRect(x: origin.x - (origin.x - hit.rect.minX) * scale, y: origin.y - (origin.y - hit.rect.minY) * scale,
                               width: size.width * scale, height: size.height * scale)
            let picture = hit.attachment.block.shownImage ?? NSImage(size: frame.size)
            beginDrag(of: NSRange(location: hit.index, length: 1), event: event, picture: picture, frame: frame)
            return
        }
    }

    /// Dragging selected text (and any images in it) goes through the same drag as an image.
    public override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool {
        let sel = selectedRange()
        var origin = NSPoint.zero
        guard isEditable, selectedRanges.count == 1, sel.length > 0,
              let picture = dragImageForSelection(with: event, origin: &origin) else {
            return super.dragSelection(with: event, offset: mouseOffset, slideBack: slideBack)
        }
        // The origin is the picture's lower-left corner, and this view is flipped.
        let frame = NSRect(x: origin.x, y: origin.y - picture.size.height, width: picture.size.width, height: picture.size.height)
        beginDrag(of: sel, event: event, picture: picture, frame: frame)
        return true
    }

    /// What's being dragged out of this note, while it is.
    private(set) var dragSource: (range: NSRange, text: NSAttributedString)?
    /// Set when the drop has already dealt with the original: a move within this note.
    private var dragHandled = false

    private func beginDrag(of range: NSRange, event: NSEvent, picture: NSImage, frame: NSRect) {
        let items = startDrag(of: range)
        guard let first = items.first else { return }
        let dragging = NSDraggingItem(pasteboardWriter: first)
        dragging.setDraggingFrame(frame, contents: picture)
        // Each further image is an item of its own, so other apps get every one; their
        // pictures stack up behind the first.
        let blocks = Self.imageBlocks(in: ownedStorage.attributedSubstring(from: range))
        var others: [NSDraggingItem] = []
        for (n, item) in items.dropFirst().enumerated() {
            let other = NSDraggingItem(pasteboardWriter: item)
            let image = n + 1 < blocks.count ? blocks[n + 1].shownImage : nil
            let offset = CGFloat(min(n + 1, 4)) * 6
            other.setDraggingFrame(frame.offsetBy(dx: offset, dy: -offset), contents: image ?? picture)
            others.append(other)
        }
        beginDraggingSession(with: [dragging] + others, event: event, source: self)
    }

    /// Notes what's being dragged out of `range`, and returns what the drag carries.
    @discardableResult
    func startDrag(of range: NSRange) -> [NSPasteboardItem] {
        let fragment = ownedStorage.attributedSubstring(from: range)
        let items = Self.dragItems(for: fragment, fontSize: style.fontSize)
        guard !items.isEmpty else { return [] }
        dragSource = (range, fragment)
        dragHandled = false
        setImagesFaded(true, in: range)
        return items
    }

    /// What a drag out of a note carries: Stickler's own format for notes (text, bold, italic,
    /// highlights, link chips, and images with their settings), and text, rich text or the image files for
    /// other apps. A drag of nothing but images (and the line breaks between them) carries each
    /// image as an item of its own, the first one alongside the note's own format.
    static func dragItems(for shown: NSAttributedString, fontSize: CGFloat) -> [NSPasteboardItem] {
        let fragment = NoteDocument.expandingTags(shown)
        guard let data = NoteDocument.fragmentData(for: fragment) else { return [] }
        let item = NSPasteboardItem()
        item.setData(data, forType: NoteDocument.noteFragmentType)
        let text = NoteDocument.forOtherApps(fragment)
        let blocks = imageBlocks(in: fragment)
        let onlyImages = !blocks.isEmpty && isOnlyImages(fragment)
        // Images alone go out as images: the blank lines between them aren't text to paste.
        if !onlyImages, text.length > 0 {
            let plain = NoteDocument.forOtherApps(NoteDocument.markingHighlights(fragment))
            item.setString(NoteDocument.markdownExport(NoteDocument.flatteningChips(plain)).string, forType: .string)
            if let rtf = NoteDocument.rtfData(for: NoteDocument.markdownExport(NoteDocument.linkingChips(text)), fontSize: fontSize) {
                item.setData(rtf, forType: .rtf)
            }
        }
        guard onlyImages else { return [item] }
        // Rich text apps read only the first item, so it also holds every image as RTFD.
        if blocks.count > 1, let rtfd = rtfdData(for: blocks) { item.setData(rtfd, forType: .rtfd) }
        var items = [item]
        let files = imageFiles(for: blocks)
        for (n, block) in blocks.enumerated() {
            let target = n == 0 ? item : NSPasteboardItem()
            for (type, data) in imageRepresentations(block) { target.setData(data, forType: type) }
            // Most apps (the Finder, Mail, Messages) only take several images at once as files.
            if let url = files[n] { target.setString(url.absoluteString, forType: .fileURL) }
            if n > 0 { items.append(target) }
        }
        return items
    }

    /// Where copied and dragged images are written as files for other apps.
    static var imageFilesFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Stickler Images", isDirectory: true)
    }

    /// Writes each image to a file of its own, in a new folder, for other apps to take. Folders
    /// left from copies made over a day ago are cleared away.
    static func imageFiles(for blocks: [ImageBlock]) -> [URL?] {
        let fm = FileManager.default
        let root = imageFilesFolder
        let old = Date().addingTimeInterval(-24 * 60 * 60)
        for url in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? [] {
            if let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate, made < old {
                try? fm.removeItem(at: url)
            }
        }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard (try? fm.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return blocks.map { _ in nil }
        }
        return blocks.enumerated().map { n, block in
            guard let (type, data) = imageRepresentations(block).first,
                  let ext = UTType(type.rawValue)?.preferredFilenameExtension else { return nil }
            let url = folder.appendingPathComponent(blocks.count == 1 ? "Image.\(ext)" : "Image \(n + 1).\(ext)")
            return (try? data.write(to: url)) != nil ? url : nil
        }
    }

    /// The images as rich text, one to a line.
    static func rtfdData(for blocks: [ImageBlock]) -> Data? {
        let out = NSMutableAttributedString()
        for (n, block) in blocks.enumerated() {
            guard let (type, data) = imageRepresentations(block).first,
                  let ext = UTType(type.rawValue)?.preferredFilenameExtension else { continue }
            let wrapper = FileWrapper(regularFileWithContents: data)
            wrapper.preferredFilename = "Image \(n + 1).\(ext)"
            if out.length > 0 { out.append(NSAttributedString(string: "\n")) }
            out.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
        }
        guard out.length > 0 else { return nil }
        return out.rtfd(from: NSRange(location: 0, length: out.length), documentAttributes: [:])
    }

    /// The images in `s`, in order.
    static func imageBlocks(in s: NSAttributedString) -> [ImageBlock] {
        var blocks: [ImageBlock] = []
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, _ in
            guard let block = (value as? ImageAttachment)?.block else { return }
            blocks.append(contentsOf: Array(repeating: block, count: range.length))
        }
        return blocks
    }

    /// Whether `s` is images and nothing else but whitespace.
    static func isOnlyImages(_ s: NSAttributedString) -> Bool {
        var only = true
        s.enumerateAttribute(.attachment, in: NSRange(location: 0, length: s.length), options: []) { value, range, stop in
            guard !(value is ImageAttachment) else { return }
            let text = (s.string as NSString).substring(with: range)
            if !text.allSatisfy({ $0.isWhitespace }) { only = false; stop.pointee = true }
        }
        return only
    }

    public override func draggingSession(_ session: NSDraggingSession,
                                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        guard dragSource != nil else { return super.draggingSession(session, sourceOperationMaskFor: context) }
        // Other apps only ever get a copy, so nothing is lost to them.
        return context == .withinApplication ? [.move, .copy] : .copy
    }

    /// Images being dragged stay faded while they'd be moved, and not while Option makes a copy.
    public override func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        guard let source = dragSource else { return }
        setImagesFaded(!NSEvent.modifierFlags.contains(.option), in: source.range)
    }

    public override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                                         operation: NSDragOperation) {
        guard dragSource != nil else { return super.draggingSession(session, endedAt: screenPoint, operation: operation) }
        finishDrag(operation: operation)
    }

    /// After a drag out of this note: a move into another note removes the original.
    func finishDrag(operation: NSDragOperation) {
        guard let source = dragSource else { return }
        dragSource = nil
        setImagesFaded(false, in: source.range)
        defer { dragHandled = false }
        guard operation == .move, !dragHandled, NSMaxRange(source.range) <= ns.length,
              ownedStorage.attributedSubstring(from: source.range).string == source.text.string else { return }
        let range = removalRange(for: source.range)
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: "") else { return }
        ownedStorage.replaceCharacters(in: range, with: "")
        didChangeText()
        undoManager?.setActionName("Move")
        setSelectedRange(NSRange(location: min(range.location, ns.length), length: 0))
        breakUndoCoalescing()
    }

    private func setImagesFaded(_ on: Bool, in range: NSRange) {
        guard NSMaxRange(range) <= ownedStorage.length else { return }
        ownedStorage.enumerateAttribute(.attachment, in: range, options: []) { value, run, _ in
            guard let block = (value as? ImageAttachment)?.block, block.isBeingMoved != on else { return }
            block.isBeingMoved = on
            noteLayoutManager.invalidateDisplay(forCharacterRange: run)
        }
    }

    /// Whether `s` holds images or tables, which sit on lines of their own.
    private func containsImages(_ s: NSAttributedString) -> Bool {
        !NoteDocument.images(in: s).isEmpty || !NoteDocument.tables(in: s).isEmpty
    }

    /// What to take away when `range` is moved somewhere else. Lines of images go whole: a
    /// selection of whole lines takes its line break too (the one before it, on the last line).
    private func removalRange(for range: NSRange) -> NSRange {
        guard containsImages(ownedStorage.attributedSubstring(from: range)) else { return range }
        let end = NSMaxRange(range)
        let startsLine = range.location == 0 || ns.character(at: range.location - 1) == 0x0A
        guard startsLine, end == ns.length || ns.character(at: end) == 0x0A || ns.character(at: end - 1) == 0x0A else {
            return range
        }
        if ns.character(at: end - 1) == 0x0A { return range }
        if end < ns.length { return NSRange(location: range.location, length: range.length + 1) }
        return range.location > 0 ? NSRange(location: range.location - 1, length: range.length + 1) : range
    }

    /// Inserts dragged text at `target` and selects it. Text with images in it goes between
    /// paragraphs (`target` is the start of one), as whole lines.
    private func insertDropped(_ fragment: NSMutableAttributedString, at target: Int, actionName: String) {
        let target = min(target, ns.length)
        if containsImages(fragment) {
            let attrs = attributesForInsertion(at: NSRange(location: target, length: 0))
            if !fragment.string.hasSuffix("\n") { fragment.append(NSAttributedString(string: "\n", attributes: attrs)) }
            if target == ns.length, ns.length > 0, ns.character(at: ns.length - 1) != 0x0A {
                fragment.insert(NSAttributedString(string: "\n", attributes: attrs), at: 0)
            }
            let range = NSRange(location: target, length: 0)
            HeadingLinks.removeDuplicateAnchors(in: fragment, existing: ownedStorage)
            guard shouldChangeText(in: range, replacementString: fragment.string) else { return }
            ownedStorage.replaceCharacters(in: range, with: fragment)
            didChangeText()
        } else {
            setSelectedRange(NSRange(location: target, length: 0))
            insertPasted(fragment)
        }
        undoManager?.setActionName(actionName)
        setSelectedRange(NSRange(location: target, length: min(fragment.length, ns.length - target)))
    }

    /// Drops text dragged from a note (this one or another) at `target`. Moving within this
    /// note is done here as one change; a move from another note is finished by that note,
    /// which removes the original.
    func dropFragment(_ fragment: NSMutableAttributedString, from source: NoteTextView?, at target: Int, copying: Bool) {
        breakUndoCoalescing()
        defer { breakUndoCoalescing() }
        guard source === self, !copying, let original = dragSource else {
            insertDropped(fragment, at: target, actionName: copying ? "Copy" : "Move")
            return
        }
        dragHandled = true
        let removal = removalRange(for: original.range)
        // Dropped on itself: nothing changes.
        guard target <= removal.location || target >= NSMaxRange(removal) else { return }
        guard shouldChangeText(in: removal, replacementString: "") else { return }
        ownedStorage.replaceCharacters(in: removal, with: "")
        didChangeText()
        insertDropped(fragment, at: target > removal.location ? target - removal.length : target, actionName: "Move")
    }

    /// Selects the first image at or after `start`.
    private func selectImage(from start: Int) {
        var found = min(start, ns.length)
        while found < ns.length, !(ownedStorage.attribute(.attachment, at: found, effectiveRange: nil) is ImageAttachment) {
            found += 1
        }
        if found < ns.length { setSelectedRange(NSRange(location: found, length: 1)) }
    }

    /// Moves the image at `index` to the paragraph boundary `target`, as one undoable change.
    func moveImage(at index: Int, to target: Int) {
        guard isEditable, index < ns.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? ImageAttachment
        else { return }
        // The image's line goes with it.
        let removal = removalRange(for: NSRange(location: index, length: 1))
        // Dropping it where it already is changes nothing.
        guard target < removal.location || target > NSMaxRange(removal) else {
            setSelectedRange(NSRange(location: index, length: 1))
            return
        }
        let newTarget = target > removal.location ? target - removal.length : target
        breakUndoCoalescing()
        guard shouldChangeText(in: removal, replacementString: "") else { return }
        ownedStorage.replaceCharacters(in: removal, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: min(newTarget, ns.length), length: 0))
        insertImages([attachment.block], actionName: "Move Image")
        // insertImages makes a new attachment for the same image; select it.
        selectImage(from: newTarget)
        breakUndoCoalescing()
    }

    private func trackResize(_ hit: ImageHit, edge: ImageEdge, from event: NSEvent) {
        guard let window else { return }
        let block = hit.attachment.block
        let original = block.maxWidth
        let origin = convert(event.locationInWindow, from: nil)
        let room = ImageBlock.contentWidth(inCellWidth: hit.cell.width)
        var moved = false
        edge.cursor.set()
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            let p = convert(next.locationInWindow, from: nil)
            let delta = NSPoint(x: p.x - origin.x, y: p.y - origin.y)
            guard moved || abs(delta.x) > 1 || abs(delta.y) > 1 else { continue }
            moved = true
            let width = edge.width(from: hit.rect.size, delta: delta, alignment: block.alignment)
            block.maxWidth = min(max(width, ImageBlock.minWidth), room).rounded()
            relayoutImage(at: hit.index)
            autoscroll(with: next)
            displayIfNeeded()
        }
        guard moved else {
            setSelectedRange(NSRange(location: hit.index, length: 1))
            return
        }
        let final = block.maxWidth
        block.maxWidth = original
        updateImage(at: hit.index, actionName: "Resize Image") { $0.maxWidth = final }
    }

    func relayoutImage(at index: Int) {
        let range = NSRange(location: index, length: 1)
        noteLayoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        if let container = textContainer { noteLayoutManager.ensureLayout(for: container) }
        needsDisplay = true
    }

    /// Changes an image's settings as one undoable step, leaving it selected.
    func updateImage(at index: Int, actionName: String, _ change: (ImageBlock) -> Void) {
        guard isEditable, index < ownedStorage.length,
              let old = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? ImageAttachment else { return }
        let block = old.block.duplicate()
        change(block)
        let range = NSRange(location: index, length: 1)
        defer { setSelectedRange(range) }
        guard block.maxWidth != old.block.maxWidth || block.alignment != old.block.alignment
                || block.background != old.block.background || block.crop != old.block.crop else { return }
        let attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: index, effectiveRange: nil))
        let replacement = ImageAttachment.string(for: block, attributes: attrs)
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        undoManager?.setActionName(actionName)
        breakUndoCoalescing()
    }

    /// Pastes the images on `pboard`, if it holds images rather than text.
    @discardableResult
    func pasteImages(from pboard: NSPasteboard) -> Bool {
        guard isEditable else { return false }
        let items = ImagePasteboard.images(from: pboard)
        guard !items.isEmpty else { return false }
        insertImageItems(items, actionName: items.count == 1 ? "Paste Image" : "Paste Images")
        return true
    }

    /// Saves the images and inserts them at the caret.
    private func insertImageItems(_ items: [ImagePasteboard.Item], actionName: String, isDrop: Bool = false) {
        let blocks = items.compactMap { item -> ImageBlock? in
            guard let file = ImageStore.shared.add(item.data, type: item.type) else { return nil }
            let block = ImageBlock(file: file)
            // Shown at its own size, or narrower to fit the note.
            if block.image != nil { block.maxWidth = block.naturalSize.width.rounded() }
            return block
        }
        guard !blocks.isEmpty else { return NSSound.beep() }
        insertImages(blocks, actionName: actionName, usingNextLineBreak: isDrop)
    }

    /// Inserts images at the caret, each on a line of its own. A drop at the end of a line (not
    /// on an empty one) uses the line break already there, rather than leaving an empty line
    /// after the images.
    func insertImages(_ blocks: [ImageBlock], actionName: String, usingNextLineBreak: Bool = false) {
        let range = rangeForUserTextChange
        guard range.location != NSNotFound else { return }
        var attrs = attributesForInsertion(at: range)
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        attrs[.stHighlight] = nil
        attrs[.stStrikethrough] = nil
        let prefix = LineParser.parse(ns, paragraphContaining: range.location)
        let out = NSMutableAttributedString()
        if range.location > prefix.contentStart { out.append(NSAttributedString(string: "\n", attributes: attrs)) }
        for block in blocks {
            out.append(ImageAttachment.string(for: block, attributes: attrs))
            out.append(NSAttributedString(string: "\n", attributes: attrs))
        }
        let end = NSMaxRange(range)
        if usingNextLineBreak, range.location > prefix.contentStart, end < ns.length, ns.character(at: end) == 0x0A {
            out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1))
        }
        guard shouldChangeText(in: range, replacementString: out.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: out)
        didChangeText()
        undoManager?.setActionName(actionName)
        let caret = range.location + out.length
        setSelectedRange(NSRange(location: out.string.hasSuffix("\n") ? caret : caret + 1, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Dropping images

    public override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + ImagePasteboard.dragTypes
    }

    public override func dragOperation(for dragInfo: NSDraggingInfo, type: NSPasteboard.PasteboardType) -> NSDragOperation {
        if dropTarget(for: dragInfo) != nil { return dropOperation(dragInfo) }
        return super.dragOperation(for: dragInfo, type: type)
    }

    /// Where a drop would go: a gap between paragraphs (for images), or a caret position (for text).
    enum DropTarget: Equatable {
        case gap(DropSlot)
        case caret(index: Int, rect: NSRect)

        var index: Int {
            switch self {
            case .gap(let slot): return slot.index
            case .caret(let index, _): return index
            }
        }
    }

    private var dropIndicator: DropTarget? {
        didSet { if dropIndicator != oldValue { needsDisplay = true } }
    }

    /// The text a drag from a note carries, if this drag is one.
    private func draggedFragment(_ info: NSDraggingInfo) -> NSMutableAttributedString? {
        guard info.draggingSource is NoteTextView else { return nil }
        return NoteDocument.read(from: info.draggingPasteboard, type: NoteDocument.noteFragmentType)
    }

    /// Where `info` would drop, if this note takes it: text and images dragged from a note, or
    /// images from another app. Nil for anything else (which NSTextView handles as usual).
    func dropTarget(for info: NSDraggingInfo) -> DropTarget? {
        guard isEditable else { return nil }
        let point = convert(info.draggingLocation, from: nil)
        if let fragment = draggedFragment(info) {
            if containsImages(fragment) { return dropSlot(at: point).map(DropTarget.gap) }
            let index = characterIndexForInsertion(at: point)
            if info.draggingSource as? NoteTextView === self, let original = dragSource,
               index > original.range.location, index < NSMaxRange(original.range) {
                return nil
            }
            return .caret(index: index, rect: caretRect(at: index))
        }
        guard info.draggingSource as? NoteTextView !== self, ImagePasteboard.mayHoldImages(info.draggingPasteboard) else {
            return nil
        }
        return dropSlot(at: point).map(DropTarget.gap)
    }

    /// Where the caret is drawn at `index`, in view coordinates.
    func caretRect(at index: Int) -> NSRect {
        guard let container = textContainer else { return .zero }
        let layout = noteLayoutManager
        let font = style.regular
        if index >= ns.length, layout.extraLineFragmentRect.height > 0 {
            let line = layout.extraLineFragmentRect
            return NSRect(x: line.minX + textContainerOrigin.x, y: line.minY + textContainerOrigin.y, width: 2,
                          height: ceil(font.ascender - font.descender))
        }
        let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: min(index, max(ns.length - 1, 0)), length: ns.length > 0 ? 1 : 0),
                                       actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        if index >= ns.length { rect.origin.x = rect.maxX }
        rect.size.width = 2
        return rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// A drag from a note moves unless Option is held (which leaves only copying allowed).
    private func dropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        if info.draggingSource is NoteTextView, mask.contains(.move) { return .move }
        return mask.contains(.copy) ? .copy : .generic
    }

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard dropTarget(for: sender) != nil || sender.draggingSource as? NoteTextView === self else {
            return super.draggingEntered(sender)
        }
        return draggingUpdated(sender)
    }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let target = dropTarget(for: sender)
        let ours = target != nil || (sender.draggingSource is NoteTextView && draggedFragment(sender) != nil)
        guard ours else { return super.draggingUpdated(sender) }
        dropIndicator = target
        return target == nil ? [] : dropOperation(sender)
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) {
        dropIndicator = nil
        super.draggingExited(sender)
    }

    public override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTarget(for: sender) != nil || super.prepareForDragOperation(sender)
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let target = dropTarget(for: sender) else { return super.performDragOperation(sender) }
        dropIndicator = nil
        if let fragment = draggedFragment(sender) {
            dropFragment(fragment, from: sender.draggingSource as? NoteTextView, at: target.index,
                         copying: dropOperation(sender) != .move)
        } else if !dropImages(from: sender.draggingPasteboard, at: target.index) {
            return false
        }
        // The note dropped into comes forward.
        if let window, !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        window?.makeFirstResponder(self)
        return true
    }

    public override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        dropIndicator = nil
        super.concludeDragOperation(sender)
    }

    public override func draggingEnded(_ sender: NSDraggingInfo) {
        dropIndicator = nil
        super.draggingEnded(sender)
    }

    /// Drops the images on `pboard` at `index`: image files and data at once, and images other
    /// apps (like Photos) only promise, once they've been written out.
    @discardableResult
    func dropImages(from pboard: NSPasteboard, at index: Int) -> Bool {
        let items = ImagePasteboard.images(from: pboard)
        if !items.isEmpty {
            setSelectedRange(NSRange(location: min(index, ns.length), length: 0))
            insertImageItems(items, actionName: items.count == 1 ? "Drop Image" : "Drop Images", isDrop: true)
            return true
        }
        let receivers = ImagePasteboard.imagePromises(on: pboard)
        guard !receivers.isEmpty else { return false }
        let marker = NSRange(location: min(index, ns.length), length: 0)
        ImagePasteboard.receive(receivers) { [weak self] items in
            guard let self, !items.isEmpty else { return }
            self.setSelectedRange(NSRange(location: min(marker.location, self.ns.length), length: 0))
            self.insertImageItems(items, actionName: items.count == 1 ? "Drop Image" : "Drop Images", isDrop: true)
        }
        return true
    }

    /// The image's file in its own format, plus TIFF when that format is one few apps read. A
    /// cropped image goes as just the part that's shown, as PNG.
    static func imageRepresentations(_ block: ImageBlock) -> [(NSPasteboard.PasteboardType, Data)] {
        if block.crop != nil {
            guard let png = block.croppedPNG else { return [] }
            return [(.png, png)]
        }
        let store = ImageStore.shared
        guard let data = store.data(for: block.file), let type = store.type(of: block.file) else { return [] }
        var out = [(NSPasteboard.PasteboardType(type.identifier), data)]
        let widelyRead: [UTType] = [.png, .jpeg, .tiff, .pdf, .gif]
        if !widelyRead.contains(type), let tiff = block.image?.tiffRepresentation { out.append((.tiff, tiff)) }
        return out
    }

    /// Puts the image on `pboard` (see `imageRepresentations`).
    @discardableResult
    func writeImage(_ block: ImageBlock, to pboard: NSPasteboard, clearing: Bool) -> Bool {
        let representations = Self.imageRepresentations(block)
        guard !representations.isEmpty else { return false }
        let types = representations.map(\.0)
        if clearing { pboard.declareTypes(types, owner: nil) } else { pboard.addTypes(types, owner: nil) }
        for (type, data) in representations { pboard.setData(data, forType: type) }
        return true
    }

    func imageMenu(for event: NSEvent) -> NSMenu? {
        guard isEditable, let hit = image(at: convert(event.locationInWindow, from: nil)) else { return nil }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: hit.index, length: 1))
        let block = hit.attachment.block
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, tag: Int = 0, on: Bool = false, to menu: NSMenu = menu) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = on ? .on : .off
            item.representedObject = hit.attachment
            return item
        }
        _ = add("Maximum Width…", #selector(chooseImageMaxWidth(_:)))
        _ = add("Fill Width", #selector(toggleImageFillsWidth(_:)), on: block.maxWidth == nil)
        menu.addItem(.separator())
        if block.image != nil {
            _ = add("Crop", #selector(cropImage(_:)))
            if block.crop != nil { _ = add("Remove Crop", #selector(removeImageCrop(_:))) }
            menu.addItem(.separator())
        }
        for (i, alignment) in NoteImage.Alignment.allCases.enumerated() {
            _ = add("Align \(alignment.rawValue.capitalized)", #selector(alignImage(_:)), tag: i, on: block.alignment == alignment)
        }
        menu.addItem(.separator())
        let backgrounds = NSMenu()
        _ = add("None", #selector(setImageBackground(_:)), tag: -1, on: block.background == nil, to: backgrounds)
        backgrounds.addItem(.separator())
        for (i, background) in NoteImage.Background.allCases.enumerated() {
            let item = add(background.displayName, #selector(setImageBackground(_:)), tag: i, on: block.background == background,
                           to: backgrounds)
            item.showInTitle(Self.swatch(background.color))
        }
        menu.addItem(withTitle: "Background", action: nil, keyEquivalent: "").submenu = backgrounds
        menu.addItem(.separator())
        _ = add("Copy Image", #selector(copyImage(_:)))
        _ = add("Save Image…", #selector(saveImage(_:)))
        return menu
    }

    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let square = NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1))
            color.setFill()
            square.fill()
            NSColor.tertiaryLabelColor.setStroke()
            square.lineWidth = 1
            square.stroke()
            return true
        }
    }

    func imageIndex(_ sender: Any?) -> (Int, ImageAttachment)? {
        if let attachment = (sender as? NSMenuItem)?.representedObject as? ImageAttachment,
           let index = location(of: attachment) {
            return (index, attachment)
        }
        return selectedImage
    }

    @objc func chooseImageMaxWidth(_ sender: Any?) {
        guard let (index, attachment) = imageIndex(sender) else { return }
        let cell = rect(forCharacterAt: index)
        let shown = attachment.block.imageRect(inCell: cell)
        Self.presentWidthPicker(self, shown.width, Int(ImageBlock.minWidth)...4000, shown) { [weak self] width in
            guard let self else { return }
            self.widthPopover = nil
            guard let width, let index = self.location(of: attachment) else { return }
            self.updateImage(at: index, actionName: "Maximum Width") { $0.maxWidth = width }
        }
    }

    @objc func toggleImageFillsWidth(_ sender: Any?) {
        guard let (index, attachment) = imageIndex(sender) else { return }
        let fills = attachment.block.maxWidth == nil
        updateImage(at: index, actionName: "Fill Width") { block in
            block.maxWidth = fills ? (block.image != nil ? block.naturalSize.width.rounded() : 320) : nil
        }
    }

    @objc func alignImage(_ sender: Any?) {
        guard let (index, _) = imageIndex(sender), let tag = (sender as? NSMenuItem)?.tag,
              NoteImage.Alignment.allCases.indices.contains(tag) else { return }
        updateImage(at: index, actionName: "Align Image") { $0.alignment = NoteImage.Alignment.allCases[tag] }
    }

    @objc func setImageBackground(_ sender: Any?) {
        guard let (index, _) = imageIndex(sender), let tag = (sender as? NSMenuItem)?.tag else { return }
        let all = NoteImage.Background.allCases
        updateImage(at: index, actionName: "Image Background") { $0.background = all.indices.contains(tag) ? all[tag] : nil }
    }

    @objc func copyImage(_ sender: Any?) {
        guard let (_, attachment) = imageIndex(sender) else { return }
        guard writeImage(attachment.block, to: Self.imagePasteboard, clearing: true) else { NSSound.beep(); return }
        Toast.show("Image Copied", in: window)
    }

    /// Saves a copy of the image's file, exactly as it was pasted; or, when it's cropped, the
    /// part that's shown, as PNG.
    @objc func saveImage(_ sender: Any?) {
        guard let (_, attachment) = imageIndex(sender) else { return }
        saveImage(of: attachment.block)
    }

    /// Asks where to save a copy of `block`'s image (see `saveImage(_:)`).
    func saveImage(of block: ImageBlock) {
        guard let window else { return }
        let store = ImageStore.shared
        let source = store.url(for: block.file)
        guard FileManager.default.fileExists(atPath: source.path) else { NSSound.beep(); return }
        let cropped = block.crop != nil ? block.croppedPNG : nil
        if block.crop != nil, cropped == nil { NSSound.beep(); return }
        let panel = NSSavePanel()
        if cropped != nil {
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Image.png"
        } else {
            if let type = store.type(of: block.file) { panel.allowedContentTypes = [type] }
            panel.nameFieldStringValue = "Image." + source.pathExtension
        }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                if let cropped {
                    try cropped.write(to: url, options: .atomic)
                } else {
                    try FileManager.default.copyItem(at: source, to: url)
                }
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    // MARK: Pasteboard

    public override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [NoteDocument.noteFragmentType, .rtf, .string]
    }

    /// Everything selected, at every cursor, each selected range on a line of its own.
    var selectedFragment: NSAttributedString {
        let joined = NSMutableAttributedString()
        for (i, range) in copyRanges.enumerated() {
            if i > 0 { joined.append(NSAttributedString(string: "\n")) }
            joined.append(ownedStorage.attributedSubstring(from: range))
        }
        return joined
    }

    public override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let joined = selectedFragment
        guard joined.length > 0 else { return false }
        // Tags go out as their text; pasted back into a note, they're tags again.
        let selection = NoteDocument.expandingTags(joined)
        switch type {
        case NoteDocument.noteFragmentType:
            guard let data = NoteDocument.fragmentData(for: selection) else { return false }
            return pboard.setData(data, forType: type)
        case .string:
            let exported = NoteDocument.markdownExport(NoteDocument.flatteningChips(
                NoteDocument.forOtherApps(NoteDocument.markingHighlights(selection))))
            return pboard.setString(exported.string, forType: .string)
        case .rtf:
            let exported = NoteDocument.markdownExport(NoteDocument.linkingChips(NoteDocument.forOtherApps(selection)))
            guard let data = NoteDocument.rtfData(for: exported, fontSize: style.fontSize) else { return false }
            return pboard.setData(data, forType: .rtf)
        default:
            return false
        }
    }

    /// A lone image copied as part of the text is also put on the pasteboard as itself.
    public override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard super.writeSelection(to: pboard, types: types) else { return false }
        if let (_, attachment) = selectedImage {
            writeImage(attachment.block, to: pboard, clearing: false)
        } else if case let fragment = selectedFragment,
                  Self.imageBlocks(in: fragment).count > 1, Self.isOnlyImages(fragment) {
            // Several images: each is an item of its own, as when they're dragged, so other
            // apps get every one.
            let items = Self.dragItems(for: fragment, fontSize: style.fontSize)
            pboard.clearContents()
            pboard.writeObjects(items)
        }
        return true
    }

    public override func paste(_ sender: Any?) {
        if hasExtraCursors {
            if pasteAtCursors(from: .general) { return }
            clearExtraCursors()
        }
        if !pasteImages(from: Self.imagePasteboard) { super.paste(sender) }
    }

    /// Image types come last, so text is preferred when both are there. (They're readable so
    /// images can be dropped in.)
    public override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        NoteDocument.readableTypes + ImagePasteboard.dragTypes
    }

    public override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard isEditable else { return false }
        // A drop puts the caret where the images go. (A paste of images never gets here.)
        if type != NoteDocument.noteFragmentType, dropImages(from: pboard, at: rangeForUserTextChange.location) { return true }
        guard let incoming = NoteDocument.read(from: pboard, type: type) else { return false }
        // Nothing but images: each goes on a line of its own, as a pasted image does.
        let blocks = Self.imageBlocks(in: incoming)
        if !blocks.isEmpty, Self.isOnlyImages(incoming) {
            insertImages(blocks, actionName: blocks.count == 1 ? "Paste Image" : "Paste Images")
            return true
        }
        if type == .string {
            // Plain text picks up the current bold/italic/strikethrough/highlight, like typing would.
            let range = NSRange(location: 0, length: incoming.length)
            for key in [NSAttributedString.Key.stBold, .stItalic, .stStrikethrough] where typingAttributes[key] != nil {
                incoming.addAttribute(key, value: true, range: range)
            }
            if let highlight = typingAttributes[.stHighlight], !isSelectionInCode {
                incoming.addAttribute(.stHighlight, value: highlight, range: range)
            }
        }
        // `==text==` from Markdown editors becomes highlighted text.
        if type != NoteDocument.noteFragmentType, !isSelectionInCode { NoteDocument.makeHighlights(in: incoming) }
        // Web addresses become chips, except in code, where they're just text.
        let chips = type == NoteDocument.noteFragmentType || isSelectionInCode ? [] : NoteDocument.makeChips(in: incoming)
        if type != NoteDocument.noteFragmentType, !isSelectionInCode {
            NoteDocument.makeStamps(in: incoming)
            NoteDocument.makeWidgets(in: incoming)
            NoteDocument.makeTables(in: incoming)
        }
        // `#tags` become tags, from Stickler or anywhere else; in code they're just text.
        if !isSelectionInCode { NoteDocument.makeTags(in: incoming) }
        insertPasted(incoming)
        for chip in chips { lookUp(chip, title: chip.title.isEmpty, icon: true) }
        return true
    }

    func insertPasted(_ incoming: NSMutableAttributedString) {
        let range = rangeForUserTextChange
        guard range.location != NSNotFound else { return }
        let prefix = LineParser.parse(ns, paragraphContaining: range.location)
        let mode: NoteDocument.FirstLineMode
        if range.location == prefix.start {
            mode = .convert
        } else if range.location == prefix.contentStart {
            mode = prefix.marker == nil ? .convert : .strip
        } else {
            mode = .keep
        }
        NoteDocument.normalizeLists(incoming, firstLine: mode)
        HeadingLinks.removeDuplicateAnchors(in: incoming, existing: ownedStorage)
        guard shouldChangeText(in: range, replacementString: incoming.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: incoming)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + incoming.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Context menu

    public override func menu(for event: NSEvent) -> NSMenu? {
        // The image menu is shown here rather than returned, so AppKit doesn't add the text
        // view's AutoFill and Services items to it.
        if let menu = imageMenu(for: event) {
            menu.popUp(positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
            return nil
        }
        if let menu = stampMenu(for: event) {
            menu.popUp(positioning: nil, at: convert(event.locationInWindow, from: nil), in: self)
            return nil
        }
        // Right-clicking a chip edits it instead.
        if isEditable, let (index, attachment) = chip(at: convert(event.locationInWindow, from: nil)) {
            DispatchQueue.main.async { [weak self] in self?.editChip(attachment, at: index, isNew: false) }
            return nil
        }
        guard let menu = super.menu(for: event) else { return nil }
        addHeadingLinkItem(to: menu, for: event)
        let format = isEditable ? MainMenu.contextFormatMenu(target: self, highlightColors: contextHighlightColorMenu(for: event)) : nil
        let clear = MainMenu.clearFormattingItem()
        clear.target = self
        Self.putFormatMenu(format, atTopOf: menu, followedBy: [clear])
        return menu
    }

    /// Puts `format` at the top of a text view's right-click menu, in place of AppKit's Font
    /// submenu (which goes even when there's no `format`, as when the text can't be edited).
    /// `extras` go just after it, before the separator.
    static func putFormatMenu(_ format: NSMenu?, atTopOf menu: NSMenu, followedBy extras: [NSMenuItem] = []) {
        let unwanted: Set<Selector> = [
            #selector(NSFontManager.orderFrontFontPanel(_:)),
            #selector(NSTextView.changeLayoutOrientation(_:)),
        ]
        for item in menu.items.reversed() {
            if let submenu = item.submenu, submenu.items.contains(where: { $0.action.map(unwanted.contains) ?? false }) {
                menu.removeItem(item)
            }
        }
        // No doubled separators where the Font submenu was.
        var previous: NSMenuItem?
        for item in menu.items {
            if item.isSeparatorItem, previous == nil || previous!.isSeparatorItem { menu.removeItem(item) } else { previous = item }
        }
        if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        guard let format else { return }
        let item = NSMenuItem(title: "Format", action: nil, keyEquivalent: "")
        item.submenu = format
        menu.insertItem(item, at: 0)
        for (i, extra) in extras.enumerated() { menu.insertItem(extra, at: i + 1) }
        if menu.items.count > extras.count + 1 { menu.insertItem(.separator(), at: extras.count + 1) }
    }
}

/// Draws the caret while bold, italic, strikethrough or highlighting is on, over the text and its margins. The text view
/// says where and when (as the caret blinks); this view just shows it.
final class CaretOverlayView: NSView {
    struct Caret: Equatable {
        var rect: NSRect
        var color: NSColor
        var bold: Bool
        var italic: Bool
        var highlight: HighlightColor?
        var strikethrough = false
        /// How much thicker it is when bold.
        var boldening: CGFloat = NoteTextView.caretBoldening
    }

    var caret: Caret? {
        didSet {
            guard caret != oldValue else { return }
            if let old = oldValue { setNeedsDisplay(area(of: old)) }
            if let caret { setNeedsDisplay(area(of: caret)) }
        }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func area(of caret: Caret) -> NSRect {
        var area = NoteTextView.caretPath(in: caret.rect, bold: caret.bold, italic: caret.italic, boldening: caret.boldening).bounds
        if caret.highlight != nil { area = area.union(NoteTextView.caretDotRect(in: caret.rect, italic: caret.italic)) }
        if caret.strikethrough {
            let squiggle = NoteTextView.caretSquigglePath(in: caret.rect, bold: caret.bold, boldening: caret.boldening)
            area = area.union(squiggle.bounds.insetBy(dx: -squiggle.lineWidth, dy: -squiggle.lineWidth))
        }
        return area.insetBy(dx: -2, dy: -2)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Only while the note's text has the keyboard, in case the caret stopped without saying so.
        guard let caret, let window, window.isKeyWindow, window.firstResponder === superview else { return }
        let note = superview as? NoteTextView ?? (superview as? TableCellEditor)?.table?.textView
        Self.draw(caret, paper: note?.palette.paper ?? Theme.paper, dark: Theme.isDark(effectiveAppearance))
    }

    /// Draws `caret` into the current context, on a note of color `paper`.
    static func draw(_ caret: Caret, paper: NSColor, dark: Bool) {
        caret.color.setFill()
        NoteTextView.caretPath(in: caret.rect, bold: caret.bold, italic: caret.italic, boldening: caret.boldening).fill()
        if caret.strikethrough {
            caret.color.setStroke()
            NoteTextView.caretSquigglePath(in: caret.rect, bold: caret.bold, boldening: caret.boldening).stroke()
        }
        guard let highlight = caret.highlight, let context = NSGraphicsContext.current else { return }
        // Bordered at a regular caret's width, even when the caret itself is bold.
        let border = max(caret.rect.width, 1)
        let dot = NSBezierPath(ovalIn: NoteTextView.caretDotRect(in: caret.rect, italic: caret.italic)
            .insetBy(dx: border / 2, dy: border / 2))
        // Inked onto paper as highlights are, rather than over whatever's under the dot.
        paper.setFill()
        dot.fill()
        context.saveGraphicsState()
        if !dark { context.compositingOperation = .multiply }
        highlight.fill.setFill()
        dot.fill()
        context.restoreGraphicsState()
        dot.lineWidth = border
        caret.color.setStroke()
        dot.stroke()
    }
}
