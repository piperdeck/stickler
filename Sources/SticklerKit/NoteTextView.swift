import AppKit

/// The note editor. Plain text plus bold/italic, with Markdown-ish list shortcuts:
/// "* " or "- " starts a bullet, "-[" starts a checklist item, Tab/Shift-Tab indent and outdent.
/// Brackets, quotes and backticks close themselves, and wrap the selection when there is one.
public final class NoteTextView: NSTextView, NSTextStorageDelegate {
    /// The text system is built by hand (TextKit 1), so the storage must be owned here.
    private let ownedStorage: NSTextStorage
    private var isRestyling = false
    private var isReplacingContent = false
    /// Whether typing an opening bracket, quote or backtick also inserts its closer.
    public var autoPairsEnabled = true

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
        configure()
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
        refreshTypingAttributes()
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
        breakUndoCoalescing()
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: ownedStorage.length, length: 0))
        refreshTypingAttributes()
        if let container = textContainer { layoutManager?.ensureLayout(for: container) }
        needsDisplay = true
    }

    var plainText: String { ownedStorage.string }
    var boldSpans: [Span] { NoteDocument.spans(of: .stBold, in: ownedStorage) }
    var italicSpans: [Span] { NoteDocument.spans(of: .stItalic, in: ownedStorage) }

    private var ns: NSString { ownedStorage.string as NSString }

    private func restyleAll() {
        isRestyling = true
        ownedStorage.beginEditing()
        NoteStyler.restyleAll(ownedStorage, style: style)
        ownedStorage.endEditing()
        isRestyling = false
    }

    // MARK: NSTextStorageDelegate

    /// Styling is applied as a separate attribute-only pass right after each edit. Doing it
    /// inside the edit itself would widen the edited range, and NSTextView would then move
    /// the caret to the end of the paragraph.
    private var pendingRestyle: NSRange?

    public func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                            range editedRange: NSRange, changeInLength delta: Int) {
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
    }

    public override func didChangeText() {
        flushRestyle()
        super.didChangeText()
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
            attrs[.paragraphStyle] = style.paragraphStyle(indent: 0, hasMarker: false)
            if newValue[.stCodeBlock] != nil || newValue[.stInlineCode] != nil {
                // Code is never bold or italic.
                attrs[.stBold] = nil
                attrs[.stItalic] = nil
            }
            let isBold = attrs[.stBold] != nil, isItalic = attrs[.stItalic] != nil
            if newValue[.stCodeBlock] != nil {
                attrs[.font] = style.monoFont(bold: false, italic: false)
            } else {
                attrs[.font] = style.font(bold: isBold, italic: isItalic)
                if newValue[.stInlineCode] != nil { attrs[.foregroundColor] = Theme.text }
            }
            super.typingAttributes = attrs
        }
    }

    static func withoutDerivedKeys(_ attrs: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var attrs = attrs
        for key in [NSAttributedString.Key.stMarker, .stCodeBlock, .stInlineCode, .stAutoCloser] { attrs[key] = nil }
        return attrs
    }

    private func refreshTypingAttributes() {
        let sel = selectedRange()
        var bold = false
        var italic = false
        if ownedStorage.length > 0 {
            let probe = sel.location > 0 ? sel.location - 1 : 0
            let attrs = ownedStorage.attributes(at: min(probe, ownedStorage.length - 1), effectiveRange: nil)
            bold = attrs[.stBold] != nil
            italic = attrs[.stItalic] != nil
        }
        var attrs = style.defaultAttributes
        if bold { attrs[.stBold] = true }
        if italic { attrs[.stItalic] = true }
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

    private func attributesForInsertion(at range: NSRange) -> [NSAttributedString.Key: Any] {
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
    private func asSeparateUndoStep(_ body: () -> Void) {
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
        if replacementRange.location == NSNotFound, !hasMarkedText(), insertPair(typed, dashBullet: dashBullet) { return }
        super.insertText(string, replacementRange: replacementRange)
        guard !hasMarkedText() else { return }
        if typed == " " || typed == "[" || typed == "]" {
            applyListShortcut(after: typed, dashBullet: dashBullet)
        }
    }

    private func isInCodeBlock(_ prefix: LinePrefix) -> Bool {
        prefix.paragraphRange.length > 0 && ownedStorage.attribute(.stCodeBlock, at: prefix.start, effectiveRange: nil) != nil
    }

    private func applyListShortcut(after typed: String, dashBullet: Int?) {
        let caret = selectedRange()
        guard caret.length == 0, selectedRanges.count == 1 else { return }
        let prefix = LineParser.parse(ns, paragraphContaining: caret.location)
        guard caret.location >= prefix.contentStart, !isInCodeBlock(prefix) else { return }
        let lead = ns.substring(with: NSRange(location: prefix.contentStart, length: caret.location - prefix.contentStart))

        var marker: Marker?
        switch lead {
        case "* ", "- ": marker = .bullet
        case "-[", "- [": marker = .unchecked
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
        ("(", ")"), ("[", "]"), ("{", "}"), ("\"", "\""), ("'", "'"), ("`", "`"), ("“", "”"), ("‘", "’"),
    ].map { (($0.0 as NSString).character(at: 0), ($0.1 as NSString).character(at: 0)) })

    private static func isQuote(_ c: unichar) -> Bool { pairs[c] == c }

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
        let sel = selectedRange()

        if sel.length == 0, sel.location < ns.length, ns.character(at: sel.location) == c,
           ownedStorage.attribute(.stAutoCloser, at: sel.location, effectiveRange: nil) != nil {
            setAutoCloser(false, at: sel.location)
            setSelectedRange(NSRange(location: sel.location + 1, length: 0))
            return true
        }

        guard let close = Self.pairs[c] else { return false }
        let closeString = String(utf16CodeUnits: [close], count: 1)
        if sel.length > 0 {
            wrapSelection(sel, open: typed, close: closeString)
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
        super.insertText(typed + closeString, replacementRange: sel)
        setAutoCloser(true, at: sel.location + 1)
        setSelectedRange(NSRange(location: sel.location + 1, length: 0))
        return true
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

    // MARK: Return, Tab, Delete

    public override func insertNewline(_ sender: Any?) {
        let sel = selectedRange()
        guard !hasMarkedText(), selectedRanges.count == 1 else { return super.insertNewline(sender) }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)

        // Return at the end of an opening ``` line adds the closing fence below.
        if sel.length == 0, sel.location == prefix.contentEnd, CodeParser.isFence(ns, prefix),
           !CodeParser.fencedBlocks(ns).contains(where: { NSLocationInRange(prefix.start, $0) }) {
            let indent = String(repeating: "\t", count: prefix.indent)
            super.insertText("\n" + indent + "\n" + indent + "```", replacementRange: sel)
            setSelectedRange(NSRange(location: sel.location + 1 + prefix.indent, length: 0))
            return
        }
        guard prefix.length > 0, sel.location >= prefix.contentStart else { return super.insertNewline(sender) }

        if sel.length == 0 && prefix.isContentEmpty {
            // Return on an empty item ends the list: outdent first, then drop the marker.
            if prefix.indent > 0 {
                applyEdits([(NSRange(location: prefix.start, length: 1), "")])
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
        shiftIndent(by: 1)
    }

    public override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText() else { return super.insertBacktab(sender) }
        shiftIndent(by: -1)
    }

    @objc public func indentLines(_ sender: Any?) { shiftIndent(by: 1) }
    @objc public func outdentLines(_ sender: Any?) { shiftIndent(by: -1) }

    func shiftIndent(by delta: Int) {
        guard isEditable else { return }
        var edits: [(NSRange, String)] = []
        for start in LineParser.paragraphStarts(ns, covering: unionOfSelection) {
            let prefix = LineParser.parse(ns, paragraphContaining: start)
            if delta > 0, prefix.indent < LineParser.maxIndent {
                edits.append((NSRange(location: start, length: 0), "\t"))
            } else if delta < 0, prefix.indent > 0 {
                edits.append((NSRange(location: start, length: 1), ""))
            }
        }
        if edits.isEmpty { NSSound.beep(); return }
        applyEdits(edits, actionName: delta > 0 ? "Indent" : "Outdent")
    }

    public override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        dashBulletCaret = nil
        if sel.length == 0, selectedRanges.count == 1, !hasMarkedText() {
            // Deleting the opener of an empty automatic pair deletes its closer too.
            if sel.location > 0, sel.location < ns.length,
               let close = Self.pairs[ns.character(at: sel.location - 1)], ns.character(at: sel.location) == close,
               ownedStorage.attribute(.stAutoCloser, at: sel.location, effectiveRange: nil) != nil {
                setSelectedRange(NSRange(location: sel.location - 1, length: 2))
                return super.deleteBackward(sender)
            }
            let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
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
        let sel = selectedRange()
        if sel.length == 0, selectedRanges.count == 1, !hasMarkedText() {
            let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
            let paraEnd = NSMaxRange(prefix.paragraphRange)
            if sel.location == prefix.contentEnd, paraEnd > prefix.contentEnd, paraEnd < ns.length {
                let next = LineParser.parse(ns, paragraphContaining: paraEnd)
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
        var adjusted = ranges
        if let caret = dashBulletCaret, ranges.first?.rangeValue != NSRange(location: caret, length: 0) {
            dashBulletCaret = nil
        }
        if ranges.count == 1, let r = ranges.first?.rangeValue, r.length == 0, r.location <= ns.length {
            let prefix = LineParser.parse(ns, paragraphContaining: r.location)
            if prefix.length > 0, r.location >= prefix.start, r.location < prefix.contentStart {
                adjusted = [NSValue(range: NSRange(location: prefix.contentStart, length: 0))]
            }
        }
        super.setSelectedRanges(adjusted, affinity: affinity, stillSelecting: stillSelecting)
    }

    /// If the caret sits at the start of an item's text, moving left jumps to the previous line.
    private func moveBackOverPrefix() -> Bool {
        let sel = selectedRange()
        guard sel.length == 0, selectedRanges.count == 1 else { return false }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard prefix.length > 0, sel.location == prefix.contentStart else { return false }
        if prefix.start > 0 {
            setSelectedRange(NSRange(location: prefix.start - 1, length: 0))
        }
        return true
    }

    public override func moveLeft(_ sender: Any?) {
        if !moveBackOverPrefix() { super.moveLeft(sender) }
    }

    public override func moveBackward(_ sender: Any?) {
        if !moveBackOverPrefix() { super.moveBackward(sender) }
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

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isEditable, event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
           let prefix = checkboxParagraph(at: point) {
            toggleCheckboxes(at: [prefix])
            return
        }
        super.mouseDown(with: event)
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

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard uncoveredRect.contains(point) else {
            if showingHandCursor { NSCursor.arrow.set() }
            showingHandCursor = false
            return
        }
        let overCheckbox = isEditable && checkboxParagraph(at: point) != nil
        if overCheckbox {
            NSCursor.pointingHand.set()
        } else if showingHandCursor {
            NSCursor.iBeam.set()
        }
        showingHandCursor = overCheckbox
    }

    public override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if showingHandCursor { NSCursor.arrow.set() }
        showingHandCursor = false
    }

    private func toggleCheckboxes(at prefixes: [LinePrefix]) {
        let boxes = prefixes.filter { $0.marker?.isCheckbox == true }
        guard !boxes.isEmpty else { return }
        let checkAll = boxes.contains { $0.marker == .unchecked }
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

    @objc public func toggleChecked(_ sender: Any?) {
        let boxes = selectedPrefixes.filter { $0.marker?.isCheckbox == true }
        if boxes.isEmpty { NSSound.beep(); return }
        toggleCheckboxes(at: boxes)
    }

    @objc public func toggleBulletList(_ sender: Any?) { toggleList(.bullet) }
    @objc public func toggleChecklist(_ sender: Any?) { toggleList(.unchecked) }

    private func toggleList(_ kind: Marker) {
        guard isEditable else { return }
        let prefixes = selectedPrefixes
        let matches: (LinePrefix) -> Bool = { kind == .bullet ? $0.marker == .bullet : $0.marker?.isCheckbox == true }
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
        applyEdits(edits, actionName: kind == .bullet ? "Bulleted List" : "Checklist")
    }

    @objc public func toggleBold(_ sender: Any?) { toggle(.stBold, actionName: "Bold") }
    @objc public func toggleItalic(_ sender: Any?) { toggle(.stItalic, actionName: "Italic") }

    private func toggle(_ key: NSAttributedString.Key, actionName: String) {
        guard isEditable else { return }
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        // Code can't be bold or italic, so those parts of the selection are left alone.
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
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if selected.isEmpty { return !isCaretInCode && typingAttributes[key] != nil }
        let ranges = selected.flatMap(textOutsideCode)
        return !ranges.isEmpty && isApplied(key, in: ranges)
    }

    /// Whether bold and italic can apply to the selection: some of it is outside code.
    var canStyleSelection: Bool {
        let selected = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        return selected.isEmpty ? !isCaretInCode : !selected.flatMap(textOutsideCode).isEmpty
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
        let sel = selectedRange()
        guard let code = codeContaining(sel.location) ?? codeContaining(sel.location + 1) else { return false }
        return sel.location >= code.location && NSMaxRange(sel) <= NSMaxRange(code)
    }

    /// Turns the selection into inline code, or back into text. Bold and italic are removed
    /// from text that becomes code. A selection across lines becomes a fenced block, and
    /// inside a fenced block this removes the fences.
    @objc public func toggleCode(_ sender: Any?) {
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
        for key in [NSAttributedString.Key.stBold, .stItalic, .stInlineCode, .stAutoCloser] { inner.removeAttribute(key, range: all) }
        let fence = inner.string.contains("`") ? "``" : "`"
        var tickAttrs = inner.length > 0 ? inner.attributes(at: 0, effectiveRange: nil) : typingAttributes
        tickAttrs = Self.withoutDerivedKeys(tickAttrs)
        tickAttrs[.stBold] = nil
        tickAttrs[.stItalic] = nil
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
        validateFormatItem(item) ?? super.validateUserInterfaceItem(item)
    }

    public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        validateFormatItem(item) ?? super.validateMenuItem(item)
    }

    private func validateFormatItem(_ item: NSValidatedUserInterfaceItem) -> Bool? {
        switch item.action {
        case #selector(toggleBold(_:)):
            (item as? NSMenuItem)?.state = isActive(.stBold) ? .on : .off
            return isEditable && canStyleSelection
        case #selector(toggleItalic(_:)):
            (item as? NSMenuItem)?.state = isActive(.stItalic) ? .on : .off
            return isEditable && canStyleSelection
        case #selector(toggleCode(_:)):
            (item as? NSMenuItem)?.state = isSelectionCode ? .on : .off
            return isEditable
        case #selector(setHeading(_:)):
            if let menuItem = item as? NSMenuItem { menuItem.state = currentHeadingLevel == menuItem.tag ? .on : .off }
            return isEditable
        case #selector(toggleChecked(_:)):
            return isEditable && selectedPrefixes.contains { $0.marker?.isCheckbox == true }
        case #selector(toggleBulletList(_:)), #selector(toggleChecklist(_:)),
             #selector(indentLines(_:)), #selector(outdentLines(_:)):
            return isEditable
        default:
            return nil
        }
    }

    // MARK: Pasteboard

    public override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.rtf, .string] }

    public override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !ranges.isEmpty else { return false }
        let selection = NSMutableAttributedString()
        for (i, range) in ranges.enumerated() {
            if i > 0 { selection.append(NSAttributedString(string: "\n")) }
            selection.append(ownedStorage.attributedSubstring(from: range))
        }
        let exported = NoteDocument.markdownExport(selection)
        switch type {
        case .string:
            return pboard.setString(exported.string, forType: .string)
        case .rtf:
            guard let data = NoteDocument.rtfData(for: exported, fontSize: style.fontSize) else { return false }
            return pboard.setData(data, forType: .rtf)
        default:
            return false
        }
    }

    public override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { NoteDocument.readableTypes }

    public override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard isEditable, let incoming = NoteDocument.read(from: pboard, type: type) else { return false }
        if type == .string {
            // Plain text picks up the current bold/italic, like typing would.
            let range = NSRange(location: 0, length: incoming.length)
            for key in [NSAttributedString.Key.stBold, .stItalic] where typingAttributes[key] != nil {
                incoming.addAttribute(key, value: true, range: range)
            }
        }
        insertPasted(incoming)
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
        guard shouldChangeText(in: range, replacementString: incoming.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: incoming)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + incoming.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Context menu

    public override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event) else { return nil }
        let unwanted: Set<Selector> = [
            #selector(NSFontManager.orderFrontFontPanel(_:)),
            #selector(NSTextView.changeLayoutOrientation(_:)),
        ]
        for item in menu.items.reversed() {
            if let submenu = item.submenu, submenu.items.contains(where: { $0.action.map(unwanted.contains) ?? false }) {
                menu.removeItem(item)
            }
        }
        return menu
    }
}
