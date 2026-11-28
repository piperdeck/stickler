import Foundation

/// Finds `#tags` in text: a `#` straight after the start of a line, a space or an opening
/// bracket or quote, followed by letters, digits, `_` and `-`, with at least one letter
/// (so `#1` and `issue #42` aren't tags). Tags can also sit right next to each other with
/// nothing between them: `#one#two` is two tags. `# ` with a space is a heading, never a tag, and
/// nothing in code is a tag. In a saved note a tag is this text; in the editor it's a single
/// object (`TagAttachment`), made from the text as it's loaded, pasted or typed.
public enum TagParser {
    /// Whether `c` can be part of a tag's name.
    static func isNameCharacter(_ c: unichar) -> Bool {
        if c == 0x5F || c == 0x2D { return true }  // _ -
        guard let scalar = UnicodeScalar(c) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    /// Whether a tag's `#` can come straight after `c`.
    static func canPrecede(_ c: unichar) -> Bool {
        if let scalar = UnicodeScalar(c), CharacterSet.whitespacesAndNewlines.contains(scalar) { return true }
        return "([{\"'“‘«".utf16.contains(c)
    }

    /// Whether a `#` at `location` could start a tag, judging by what's before it.
    static func canStart(_ s: NSString, at location: Int, lineStart: Int) -> Bool {
        guard location < s.length, s.character(at: location) == 0x23 else { return false }
        return location == lineStart || canPrecede(s.character(at: location - 1))
    }

    /// The tag whose `#` is at `location`, or nil. A trailing `-` isn't part of it. A `#` that
    /// comes straight `afterTag` can start one whatever it follows.
    static func tag(_ s: NSString, at location: Int, lineStart: Int, end: Int, afterTag: Bool = false) -> NSRange? {
        guard afterTag ? (location < s.length && s.character(at: location) == 0x23) : canStart(s, at: location, lineStart: lineStart)
        else { return nil }
        var i = location + 1
        while i < end, isNameCharacter(s.character(at: i)) { i += 1 }
        while i > location + 1, s.character(at: i - 1) == 0x2D { i -= 1 }
        let name = NSRange(location: location + 1, length: i - location - 1)
        guard name.length > 0, s.substring(with: name).contains(where: \.isLetter) else { return nil }
        return NSRange(location: location, length: i - location)
    }

    /// The tags in `range` (one paragraph's text, not in a code block), `#` included,
    /// skipping inline code spans. `isTag` says whether the character at an index is already
    /// a tag (in the editor, where a tag is one character), so a `#` right after it starts another.
    public static func spans(_ s: NSString, in range: NSRange, skipping code: [NSRange] = [],
                             isTag: ((Int) -> Bool)? = nil) -> [NSRange] {
        var spans: [NSRange] = []
        var lastEnd = -1
        var i = range.location
        let end = NSMaxRange(range)
        while i < end {
            if let span = code.first(where: { NSLocationInRange(i, $0) }) {
                i = NSMaxRange(span)
                continue
            }
            let afterTag = i == lastEnd || (i > range.location && isTag?(i - 1) == true)
            if let tag = tag(s, at: i, lineStart: range.location, end: end, afterTag: afterTag),
               !code.contains(where: { NSIntersectionRange($0, tag).length > 0 }) {
                spans.append(tag)
                i = NSMaxRange(tag)
                lastEnd = i
            } else {
                i += 1
            }
        }
        return spans
    }

    /// The tags in the paragraphs `range` touches, `#` included, skipping inline code and any
    /// paragraph `inCodeBlock` says is in a code block.
    static func spans(_ ns: NSString, inParagraphsOf range: NSRange, isTag: ((Int) -> Bool)? = nil,
                      inCodeBlock: (NSRange) -> Bool) -> [NSRange] {
        guard ns.length > 0 else { return [] }
        let start = min(range.location, ns.length)
        let all = ns.paragraphRange(for: NSRange(location: start, length: min(range.length, ns.length - start)))
        var found: [NSRange] = []
        var loc = all.location
        while loc < NSMaxRange(all) {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            guard para.length > 0 else { break }
            loc = NSMaxRange(para)
            guard !inCodeBlock(para) else { continue }
            let prefix = LineParser.parse(ns, paragraphRange: para)
            found += spans(ns, in: prefix.contentRange, skipping: CodeParser.inlineSpans(ns, in: prefix.contentRange), isTag: isTag)
        }
        return found
    }

    /// Every tag in `ns`, `#` included, outside code.
    static func allSpans(_ ns: NSString) -> [NSRange] {
        let blocks = CodeParser.fencedBlocks(ns)
        return spans(ns, inParagraphsOf: NSRange(location: 0, length: ns.length)) { para in
            blocks.contains { NSLocationInRange(para.location, $0) }
        }
    }

    /// Every tag in a note's text, without its `#`, in order, each spelling once. Code blocks
    /// and inline code are skipped.
    public static func tags(in text: String) -> [String] {
        let ns = text as NSString
        var seen = Set<String>()
        var tags: [String] = []
        for span in allSpans(ns) {
            let name = ns.substring(with: NSRange(location: span.location + 1, length: span.length - 1))
            if seen.insert(name).inserted { tags.append(name) }
        }
        return tags
    }

    /// The name tags are compared by: tags ignore case.
    public static func key(_ name: String) -> String { name.lowercased() }
}

/// A tag and how many notes use it, for the list offered while one is typed and the archive's
/// tag menu.
public struct TagCount: Equatable {
    public var name: String
    public var count: Int

    /// Counts the notes that use each tag, ignoring case; each is shown as it's spelled in the
    /// first of `tagLists` that uses it. Most used first, then alphabetically.
    public static func counting(_ tagLists: [[String]]) -> [TagCount] {
        var counts: [String: TagCount] = [:]
        var order: [String] = []
        for tags in tagLists {
            for key in Set(tags.map(TagParser.key)) {
                if counts[key] != nil {
                    counts[key]!.count += 1
                } else {
                    counts[key] = TagCount(name: tags.first { TagParser.key($0) == key }!, count: 1)
                    order.append(key)
                }
            }
        }
        return order.compactMap { counts[$0] }.sorted {
            $0.count != $1.count ? $0.count > $1.count
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

extension Note {
    /// The note's tags, without their `#`.
    public var tags: [String] { TagParser.tags(in: text) }

    /// Whether the note has a tag starting with `query` (no `#`), ignoring case.
    public func hasTag(startingWith query: String) -> Bool {
        let query = TagParser.key(query)
        return tags.contains { TagParser.key($0).hasPrefix(query) }
    }
}

extension NoteStore {
    /// The tags of every note in the store (open or archived) other than `excluded`, one list
    /// per note, most recently changed first.
    public func tagLists(excluding excluded: UUID? = nil, archivedOnly: Bool = false) -> [[String]] {
        notes.values
            .filter { $0.id != excluded && !$0.isTrashed && (!archivedOnly || $0.isArchived) }
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .map(\.tags)
            .filter { !$0.isEmpty }
    }
}
