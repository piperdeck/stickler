import AppKit

/// Date stamps (`:now`, `:today`) in the editor. Unlike widgets they sit inline, in the text,
/// like link chips: typing `:now ` anywhere a word could start makes one.
extension NoteTextView {
    // MARK: Making stamps

    /// The stamps on offer while `:name` is typed where a word starts in the middle of a line
    /// (or after a list marker). A line holding nothing but `:name` gets the full list of
    /// widgets instead, stamps included.
    func stampCompletionCandidate() -> WidgetCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, sel.length == 0, sel.location > 0 else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard sel.location > prefix.contentStart, sel.location <= prefix.contentEnd, !isInCodeBlock(prefix), !isCaretInCode
        else { return nil }
        // The word being typed: letters back from the caret, after a colon.
        var start = sel.location
        while start > prefix.contentStart, let c = Unicode.Scalar(ns.character(at: start - 1)),
              CharacterSet.letters.contains(c) { start -= 1 }
        guard start < sel.location, start > prefix.contentStart, ns.character(at: start - 1) == 0x3A else { return nil }
        let colon = start - 1
        if colon > prefix.contentStart {
            // Only where a word could start: after a space or an opening bracket or quote.
            guard let before = Unicode.Scalar(ns.character(at: colon - 1)),
                  CharacterSet.whitespaces.contains(before) || "([{\"'“‘".unicodeScalars.contains(before) else { return nil }
        } else if prefix.marker == nil && sel.location == prefix.contentEnd {
            return nil  // A line of its own: the whole list.
        }
        if sel.location < prefix.contentEnd, let next = Unicode.Scalar(ns.character(at: sel.location)),
           CharacterSet.alphanumerics.contains(next) { return nil }
        let query = ns.substring(with: NSRange(location: start, length: sel.location - start))
        let matches = NoteMacro.all.filter {
            if case .stamp = $0 { return $0.offeredName(for: query) != nil }
            return false
        }
        guard !matches.isEmpty else { return nil }
        return WidgetCompletion(range: NSRange(location: colon, length: sel.location - colon), query: query,
                                matches: matches, selected: 0)
    }

    /// Replaces `range` (the typed `:now`) with a stamp of the present moment, followed by a space.
    func insertStamp(_ kind: NoteStamp.Kind, replacing range: NSRange, date: Date = Date()) {
        dismissedWidgetCompletion = nil
        hideCompletionMenu()
        var attrs = attributesForInsertion(at: range)
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        let out = StampAttachment.string(for: StampBlock(kind: kind, date: date), attributes: attrs)
        let end = NSMaxRange(range)
        let spaceFollows = end < ns.length && ns.character(at: end) == 0x20
        if !spaceFollows { out.append(NSAttributedString(string: " ", attributes: attributesForInsertion(at: range))) }
        asSeparateUndoStep {
            guard shouldChangeText(in: range, replacementString: out.string) else { return }
            ownedStorage.replaceCharacters(in: range, with: out)
            didChangeText()
            undoManager?.setActionName(kind.showsTime ? "Insert Date and Time" : "Insert Date")
        }
        setSelectedRange(NSRange(location: range.location + 2, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: Finding stamps

    /// The stamp drawn under `point` (view coordinates), with its index and rect.
    func stamp(at point: NSPoint) -> (index: Int, attachment: StampAttachment, rect: NSRect)? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? StampAttachment
        else { return nil }
        let rect = noteLayoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard rect.contains(p) else { return nil }
        return (index, attachment, rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y))
    }

    func setHoveredStamp(_ attachment: StampAttachment?) {
        guard attachment !== hoveredStamp else { return }
        for (candidate, on) in [(hoveredStamp, false), (attachment, true)] {
            guard let candidate, let cell = candidate.attachmentCell as? StampCell else { continue }
            cell.isHovered = on
            if let index = location(of: candidate) {
                noteLayoutManager.invalidateDisplay(forCharacterRange: NSRange(location: index, length: 1))
            }
        }
        hoveredStamp = attachment
    }

    func location(of attachment: StampAttachment) -> Int? {
        var found: Int?
        ownedStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: ownedStorage.length),
                                        options: []) { value, range, stop in
            if value as? StampAttachment === attachment { found = range.location; stop.pointee = true }
        }
        return found
    }

    // MARK: Changing stamps

    /// Shows the date picker for the stamp at `index`.
    func showStampEditor(at index: Int) {
        guard isEditable, index < ownedStorage.length,
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? StampAttachment
        else { return }
        if let window, !window.isKeyWindow || window.firstResponder !== self {
            if !NSApp.isActive { NSApp.activate() }
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(self)
        }
        scrollRangeToVisible(NSRange(location: index, length: 1))
        let value = StampEditor.Value(kind: attachment.block.kind, date: attachment.block.date)
        Self.presentStampEditor(self, value, rect(forCharacterAt: index)) { [weak self] value in
            self?.setStamp(at: index, kind: value.kind, date: value.date)
        }
    }

    /// Shows the stamp popover. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentStampEditor: (NoteTextView, StampEditor.Value, NSRect,
                                                        @escaping (StampEditor.Value) -> Void) -> Void = { view, value, rect, change in
        StampEditor.show(value, relativeTo: rect, of: view, onChange: change)
    }

    /// Changes the stamp at `index`, as one undoable step.
    func setStamp(at index: Int, kind: NoteStamp.Kind? = nil, date: Date? = nil) {
        guard isEditable, index < ownedStorage.length,
              let old = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? StampAttachment else { return }
        let block = old.block.duplicate()
        block.kind = kind ?? block.kind
        block.date = date ?? block.date
        guard block.kind != old.block.kind || block.date != old.block.date else { return }
        let actionName = block.kind != old.block.kind
            ? (block.kind.showsTime ? "Show Time" : "Hide Time")
            : (block.kind.showsTime ? "Change Date and Time" : "Change Date")
        let range = NSRange(location: index, length: 1)
        let selection = selectedRange()
        let attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: index, effectiveRange: nil))
        let replacement = StampAttachment.string(for: block, attributes: attrs)
        breakUndoCoalescing()
        guard shouldChangeText(in: range, replacementString: replacement.string) else { return }
        ownedStorage.replaceCharacters(in: range, with: replacement)
        didChangeText()
        undoManager?.setActionName(actionName)
        breakUndoCoalescing()
        setSelectedRange(selection)
    }

    // MARK: Right-click menu

    /// The menu for a right-clicked stamp: change it, set it to now, or turn it into the other kind.
    func stampMenu(for event: NSEvent) -> NSMenu? {
        guard isEditable, let hit = stamp(at: convert(event.locationInWindow, from: nil)) else { return nil }
        let block = hit.attachment.block
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = hit.attachment
        }
        add(block.kind.showsTime ? "Change Date and Time…" : "Change Date…", #selector(editStampFromMenu(_:)))
        add(block.kind.showsTime ? "Set to Now" : "Set to Today", #selector(setStampToNow(_:)))
        menu.addItem(.separator())
        add(block.kind.showsTime ? "Change to :today (Date Only)" : "Change to :now (Date and Time)", #selector(switchStampKind(_:)))
        menu.addItem(.separator())
        add("Copy as Text", #selector(copyStampText(_:)))
        return menu
    }

    private func stampIndex(_ sender: Any?) -> (Int, StampAttachment)? {
        guard let attachment = (sender as? NSMenuItem)?.representedObject as? StampAttachment,
              let index = location(of: attachment) else { return nil }
        return (index, attachment)
    }

    @objc func editStampFromMenu(_ sender: Any?) {
        guard let (index, _) = stampIndex(sender) else { return }
        // After the menu has closed, so the popover isn't dismissed with it.
        DispatchQueue.main.async { [weak self] in self?.showStampEditor(at: index) }
    }

    @objc func setStampToNow(_ sender: Any?) {
        guard let (index, _) = stampIndex(sender) else { return }
        setStamp(at: index, date: Date())
    }

    @objc func switchStampKind(_ sender: Any?) {
        guard let (index, attachment) = stampIndex(sender) else { return }
        setStamp(at: index, kind: attachment.block.kind.other)
    }

    @objc func copyStampText(_ sender: Any?) {
        guard let (index, attachment) = stampIndex(sender) else { return }
        let pboard = NSPasteboard.general
        pboard.clearContents()
        pboard.setString(attachment.block.noteStamp(at: index).text, forType: .string)
    }
}
