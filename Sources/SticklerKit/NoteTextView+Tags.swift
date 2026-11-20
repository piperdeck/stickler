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
              TagParser.canStart(ns, at: hash, lineStart: prefix.contentStart),
              !CodeParser.inlineSpans(ns, in: prefix.contentRange).contains(where: { NSLocationInRange(hash, $0) })
        else { return nil }

        let range = NSRange(location: hash + 1, length: sel.location - hash - 1)
        let query = ns.substring(with: range)
        let key = TagParser.key(query)
        // This note's tags (bar the one being typed) come first, so their spelling wins.
        let own = TagParser.tags(in: ns.replacingCharacters(in: NSRange(location: hash, length: range.length + 1), with: " "))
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

    /// Replaces the typed part of a tag with the whole tag.
    func insertTag(_ tag: TagCount, replacing range: NSRange) {
        hideCompletionMenu()
        let length = (tag.name as NSString).length
        asSeparateUndoStep {
            applyEdits([(range, tag.name)], selection: NSRange(location: range.location + length, length: 0),
                       actionName: "Complete Tag")
        }
        // Completing never reopens the list for the same tag.
        hideCompletionMenu()
    }
}
