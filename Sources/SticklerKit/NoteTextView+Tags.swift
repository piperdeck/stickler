import AppKit

/// The tags offered while a `#tag` is typed: the ones already used, in this note or any other.
struct TagCompletion: Equatable {
    /// The part of the tag typed so far, after the `#`: what a chosen tag replaces.
    var range: NSRange
    var query: String
    var matches: [TagCount]
    var selected: Int

    /// The most offered at once.
    static let maxRows = 8

    var selectedTag: TagCount { matches[selected] }

    var menuContent: CompletionMenu.Content {
        CompletionMenu.Content(
            rows: matches.map { CompletionMenu.Row(title: "#" + $0.name, detail: $0.count == 1 ? "1 note" : "\($0.count) notes") },
            selected: selected, anchor: range.location - 1)
    }
}

extension NoteTextView {
    /// The tags that start with what's typed after a `#` just before the caret (outside code),
    /// most used first: every tag, once just the `#` is typed. Nil if there are none, or the
    /// tag is typed out in full already.
    func tagCompletionCandidate() -> TagCompletion? {
        let sel = selectedRange()
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1, sel.length == 0 else { return nil }
        let prefix = LineParser.parse(ns, paragraphContaining: sel.location)
        guard sel.location > prefix.contentStart, sel.location <= prefix.contentEnd, !isInCodeBlock(prefix) else { return nil }
        if sel.location < prefix.contentEnd, TagParser.isNameCharacter(ns.character(at: sel.location)) { return nil }
        var hash = sel.location
        while hash > prefix.contentStart, TagParser.isNameCharacter(ns.character(at: hash - 1)) { hash -= 1 }
        hash -= 1
        guard hash >= prefix.contentStart,
              TagParser.canStart(ns, at: hash, lineStart: prefix.contentStart) || followsTag(hash),
              !CodeParser.inlineSpans(ns, in: prefix.contentRange).contains(where: { NSLocationInRange(hash, $0) })
        else { return nil }

        let range = NSRange(location: hash + 1, length: sel.location - hash - 1)
        let query = ns.substring(with: range)
        let key = TagParser.key(query)
        // This note's tags (bar the one being typed) come first, so their spelling wins.
        let others = NSMutableAttributedString(attributedString: ownedStorage)
        others.replaceCharacters(in: NSRange(location: hash, length: range.length + 1), with: " ")
        let own = TagParser.tags(in: NoteDocument.expandingTags(others).string)
        let matches = TagCount.counting([own] + otherNotesTags()).filter {
            let candidate = TagParser.key($0.name)
            return candidate.hasPrefix(key) && candidate != key
        }
        guard !matches.isEmpty else { return nil }
        return TagCompletion(range: range, query: query, matches: Array(matches.prefix(TagCompletion.maxRows)), selected: 0)
    }

    /// What the list of tags should become. Only typing opens it; moving the caret just keeps
    /// it up to date, and one put away with Escape stays away for that tag.
    func nextTagCompletion(typing: Bool) -> TagCompletion? {
        guard typing || tagCompletion != nil, var candidate = tagCompletionCandidate() else {
            if typing { dismissedTagCompletion = nil }
            return nil
        }
        if let dismissed = dismissedTagCompletion {
            if candidate.range.location == dismissed.range.location { return nil }
            dismissedTagCompletion = nil
        }
        // Keep the highlighted row while it still matches.
        if let current = tagCompletion,
           let kept = candidate.matches.firstIndex(where: { TagParser.key($0.name) == TagParser.key(current.selectedTag.name) }) {
            candidate.selected = kept
        }
        return candidate
    }

    /// Whether the `#` at `hash` comes straight after a tag, as when typing tags back to back.
    func followsTag(_ hash: Int) -> Bool {
        guard hash > 0, hash < ns.length, ns.character(at: hash) == 0x23 else { return false }
        return ownedStorage.attribute(.attachment, at: hash - 1, effectiveRange: nil) is TagAttachment
    }

    /// Replaces the typed tag, `#` and all, with the chosen tag. One typed straight after
    /// another tag gets a space between them, so it's still a tag of its own once saved.
    func insertTag(_ tag: TagCount, replacing range: NSRange) {
        hideCompletionMenu()
        let typed = NSRange(location: range.location - 1, length: range.length + 1)
        let spaced = followsTag(typed.location)
        asSeparateUndoStep {
            replaceWithTags([(typed, tag.name)], actionName: "Complete Tag")
            if spaced, shouldChangeText(in: NSRange(location: typed.location, length: 0), replacementString: " ") {
                let caret = selectedRange()
                ownedStorage.replaceCharacters(in: NSRange(location: typed.location, length: 0),
                                               with: NSAttributedString(string: " ", attributes: attributesForInsertion(at: NSRange(location: typed.location, length: 0))))
                didChangeText()
                setSelectedRange(NSRange(location: caret.location + 1, length: 0))
            }
        }
        // Completing never reopens the list for the same tag.
        hideCompletionMenu()
    }

    // MARK: Making tags from typing

    /// Turns `#tag` text in the paragraphs `range` touches into tags, except one the caret is
    /// at the end of, unless `finishing`: that one's still being typed. Each round of tags made
    /// is an undo step of its own, like autocorrect.
    func makeTypedTags(around range: NSRange, finishing: Bool = false) {
        guard isEditable, !isMakingTags, !tagMakingPaused, !hasMarkedText(), ownedStorage.length > 0 else { return }
        let sel = selectedRange()
        let typing = selectedRanges.count == 1 && sel.length == 0 && !finishing ? sel.location : nil
        let spans = TagParser.spans(ns, inParagraphsOf: range) { para in
            self.ownedStorage.attribute(.stCodeBlock, at: para.location, effectiveRange: nil) != nil
        }.filter { NSMaxRange($0) != typing }
        guard !spans.isEmpty else { return }
        let edits = spans.map { ($0, ns.substring(with: NSRange(location: $0.location + 1, length: $0.length - 1))) }
        // Made after the caret moved, outside any event, the change needs a group of its own.
        let undo = undoManager
        let opened = undo.map { $0.groupingLevel == 0 } ?? false
        if opened { undo?.beginUndoGrouping() }
        asSeparateUndoStep { replaceWithTags(edits, actionName: "Make Tag") }
        if opened { undo?.endUndoGrouping() }
    }

    /// Replaces each range with a tag of that name, as one undoable change, keeping the
    /// selection where it was in the text around them.
    func replaceWithTags(_ edits: [(NSRange, String)], actionName: String) {
        let sorted = edits.sorted { $0.0.location < $1.0.location }
        guard shouldChangeText(inRanges: sorted.map { NSValue(range: $0.0) },
                               replacementStrings: sorted.map { _ in "\u{FFFC}" }) else { return }
        isMakingTags = true
        defer { isMakingTags = false }
        let old = selectedRange()
        ownedStorage.beginEditing()
        for (range, name) in sorted.reversed() {
            ownedStorage.replaceCharacters(in: range, with: TagAttachment.string(name: name, attributes: attributesForInsertion(at: range)))
        }
        ownedStorage.endEditing()
        didChangeText()
        undoManager?.setActionName(actionName)
        let placed = sorted.map { ($0.0, "\u{FFFC}") }
        let start = Self.map(old.location, through: placed)
        let end = Self.map(NSMaxRange(old), through: placed)
        setSelectedRange(NSRange(location: start, length: max(0, end - start)))
    }

    /// After the caret moves (a click, an arrow key), any tag it left behind is finished. Done
    /// once the move has settled, outside whatever edit or event moved it.
    func scheduleTagMaking(from old: Int) {
        let now = selectedRange().location
        // Every place the caret has been since the last round, so none is missed.
        let low = min(old, now, tagMakingSpan?.lowerBound ?? .max)
        let high = max(old, now, tagMakingSpan?.upperBound ?? 0)
        tagMakingSpan = low...high
        guard !tagMakingScheduled else { return }
        tagMakingScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let span = self.tagMakingSpan else { return }
            self.tagMakingScheduled = false
            self.tagMakingSpan = nil
            let low = min(span.lowerBound, self.ns.length), high = min(span.upperBound, self.ns.length)
            self.makeTypedTags(around: NSRange(location: low, length: high - low))
        }
    }
}
