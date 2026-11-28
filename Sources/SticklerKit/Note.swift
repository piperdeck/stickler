import Foundation

/// A UTF-16 range inside a note's text, stored compactly as `[location, length]`.
public struct Span: Codable, Equatable {
    public var location: Int
    public var length: Int

    public init(_ location: Int, _ length: Int) {
        self.location = location
        self.length = length
    }

    public init(_ range: NSRange) {
        self.init(range.location, range.length)
    }

    public var range: NSRange { NSRange(location: location, length: length) }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        location = try c.decode(Int.self)
        length = try c.decode(Int.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(location)
        try c.encode(length)
    }
}

/// The color of a highlight, like a highlighter pen's.
public enum HighlightColor: String, Codable, CaseIterable {
    case yellow, green, blue, pink, purple

    public var displayName: String { rawValue.capitalized }
}

/// A highlighted range of a note's text, stored compactly as `[location, length, "color"]`.
public struct Highlight: Codable, Equatable {
    public var location: Int
    public var length: Int
    public var color: HighlightColor

    public init(_ location: Int, _ length: Int, _ color: HighlightColor = .yellow) {
        self.location = location
        self.length = length
        self.color = color
    }

    public var range: NSRange { NSRange(location: location, length: length) }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        location = try c.decode(Int.self)
        length = try c.decode(Int.self)
        // A color this version doesn't know is shown as the default.
        color = c.isAtEnd ? .yellow : (try? c.decode(HighlightColor.self)) ?? .yellow
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(location)
        try c.encode(length)
        try c.encode(color)
    }
}

/// The paper color of a note.
public enum NoteColor: String, Codable, CaseIterable {
    case yellow, coral, peach, mint, sage, fog, storm, dusk, blossom, clay, chalk

    public var displayName: String {
        switch self {
        case .yellow: return "Yellow"
        case .coral: return "Coral"
        case .peach: return "Peach"
        case .mint: return "Mint"
        case .sage: return "Sage"
        case .fog: return "Fog"
        case .storm: return "Storm"
        case .dusk: return "Dusk"
        case .blossom: return "Blossom"
        case .clay: return "Clay"
        case .chalk: return "Chalk"
        }
    }
}

/// The typeface family a note is set in.
public enum NoteFont: String, Codable, CaseIterable {
    case sans, serif, mono

    public var displayName: String {
        switch self {
        case .sans: return "Sans-Serif"
        case .serif: return "Serif"
        case .mono: return "Monospaced"
        }
    }
}

/// One sticky note. The text is the single source of truth for structure:
/// leading tabs are indentation, a leading "• ", "[ ] " or "[x] " is a list marker, and a
/// leading "# ", "## " or "### " is a heading. Bold, italic, strikethrough and highlights are stored as ranges.
public struct Note: Codable, Identifiable, Equatable {
    public static let defaultFontSize: Double = 14

    public var id: UUID
    public var text: String
    public var bold: [Span]
    public var italic: [Span]
    public var strikethrough: [Span]
    /// Highlighted ranges, each with its color.
    public var highlights: [Highlight]
    /// Link chips, each at a U+FFFC character in `text`.
    public var links: [NoteLink]
    /// Images, each at a U+FFFC character in `text`.
    public var images: [NoteImage]
    /// Widgets (`:sum`, `:wc`, `:math`, `:end`), each at a U+FFFC character in `text`.
    public var widgets: [NoteWidget]
    /// Tables, each at a U+FFFC character in `text`.
    public var tables: [NoteTable]
    /// Date stamps (`:now`, `:today`), each at a U+FFFC character in `text`.
    public var stamps: [NoteStamp]
    /// Start offsets of the paragraphs that are collapsed, hiding what's nested under them.
    public var collapsed: [Int]
    /// The paragraphs (headings) that links point to, each with its id.
    public var anchors: [NoteAnchor]
    /// Smart checklists' Done section headers, and the items with copies in them.
    public var checklist: [ChecklistMark]
    public var fontSize: Double
    /// The note's window frame in screen coordinates.
    public var frame: CGRect?
    /// Pinned notes float above other apps' windows.
    public var pinned: Bool
    /// A collapsed note shows only a slim strip along its top edge (`frame` keeps its full
    /// size), opening up while the pointer is over it.
    public var collapsedToBar: Bool
    public var color: NoteColor
    public var font: NoteFont
    /// A title set by hand. When empty, the note's first line is its title.
    public var customTitle: String
    public var createdAt: Date
    public var modifiedAt: Date
    /// Set when the note is archived: kept out of sight, but preserved indefinitely.
    public var archivedAt: Date?
    /// Set when the note is moved to the trash. Trashed notes are deleted for good once
    /// they've been there for `Note.trashDays` days.
    public var trashedAt: Date?
    /// Whether an active note has its own window on screen. Closing the window keeps the
    /// note active, listed in All Notes.
    public var isOpen: Bool
    /// Starred notes come first in All Notes. Only active notes can be starred.
    public var starred: Bool
    /// Smart checklists turned on or off for this note alone; nil goes by Settings.
    public var smartChecklists: Bool?

    public init(id: UUID = UUID(), text: String = "", bold: [Span] = [], italic: [Span] = [], strikethrough: [Span] = [], highlights: [Highlight] = [], links: [NoteLink] = [],
                images: [NoteImage] = [], widgets: [NoteWidget] = [], tables: [NoteTable] = [], stamps: [NoteStamp] = [], collapsed: [Int] = [], anchors: [NoteAnchor] = [], checklist: [ChecklistMark] = [], fontSize: Double = Note.defaultFontSize, frame: CGRect? = nil, pinned: Bool = false, collapsedToBar: Bool = false,
                color: NoteColor = .yellow, font: NoteFont = .sans, customTitle: String = "",
                createdAt: Date = Date(), modifiedAt: Date = Date(), archivedAt: Date? = nil, trashedAt: Date? = nil,
                isOpen: Bool? = nil, starred: Bool = false, smartChecklists: Bool? = nil) {
        self.id = id
        self.text = text
        self.bold = bold
        self.italic = italic
        self.strikethrough = strikethrough
        self.highlights = highlights
        self.links = links
        self.images = images
        self.widgets = widgets
        self.tables = tables
        self.stamps = stamps
        self.collapsed = collapsed
        self.anchors = anchors
        self.checklist = checklist
        self.fontSize = fontSize
        self.frame = frame
        self.pinned = pinned
        self.collapsedToBar = collapsedToBar
        self.color = color
        self.font = font
        self.customTitle = customTitle
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.archivedAt = archivedAt
        self.trashedAt = trashedAt
        self.isOpen = isOpen ?? (archivedAt == nil && trashedAt == nil)
        self.starred = starred
        self.smartChecklists = smartChecklists
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        bold = try c.decodeIfPresent([Span].self, forKey: .bold) ?? []
        italic = try c.decodeIfPresent([Span].self, forKey: .italic) ?? []
        strikethrough = (try? c.decodeIfPresent([Span].self, forKey: .strikethrough)) ?? []
        highlights = (try? c.decodeIfPresent([Highlight].self, forKey: .highlights)) ?? []
        links = (try? c.decodeIfPresent([NoteLink].self, forKey: .links)) ?? []
        images = (try? c.decodeIfPresent([NoteImage].self, forKey: .images)) ?? []
        widgets = (try? c.decodeIfPresent([NoteWidget].self, forKey: .widgets)) ?? []
        tables = (try? c.decodeIfPresent([NoteTable].self, forKey: .tables)) ?? []
        stamps = (try? c.decodeIfPresent([NoteStamp].self, forKey: .stamps)) ?? []
        collapsed = (try? c.decodeIfPresent([Int].self, forKey: .collapsed)) ?? []
        anchors = (try? c.decodeIfPresent([NoteAnchor].self, forKey: .anchors)) ?? []
        checklist = (try? c.decodeIfPresent([ChecklistMark].self, forKey: .checklist)) ?? []
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? Note.defaultFontSize
        frame = try c.decodeIfPresent(CGRect.self, forKey: .frame)
        // Pinning used to be called floating.
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned)
            ?? c.decodeIfPresent(Bool.self, forKey: .floating) ?? false
        collapsedToBar = try c.decodeIfPresent(Bool.self, forKey: .collapsedToBar) ?? false
        color = (try? c.decodeIfPresent(NoteColor.self, forKey: .color)) ?? .yellow
        font = (try? c.decodeIfPresent(NoteFont.self, forKey: .font)) ?? .sans
        customTitle = try c.decodeIfPresent(String.self, forKey: .customTitle) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? createdAt
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        trashedAt = try c.decodeIfPresent(Date.self, forKey: .trashedAt)
        // Notes saved before closing kept them active were all open while they were active.
        let closed = try c.decodeIfPresent(Bool.self, forKey: .closed) ?? false
        let starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        isOpen = archivedAt == nil && trashedAt == nil && !closed
        self.starred = archivedAt == nil && trashedAt == nil && starred
        smartChecklists = try? c.decodeIfPresent(Bool.self, forKey: .smartChecklists)
    }

    enum CodingKeys: String, CodingKey {
        case id, text, bold, italic, strikethrough, highlights, links, images, widgets, tables, stamps, collapsed, anchors, checklist, fontSize, frame, pinned, floating, collapsedToBar, color, font, customTitle
        case createdAt, modifiedAt, archivedAt, trashedAt, closed, starred, smartChecklists
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        try c.encode(bold, forKey: .bold)
        try c.encode(italic, forKey: .italic)
        if !strikethrough.isEmpty { try c.encode(strikethrough, forKey: .strikethrough) }
        if !highlights.isEmpty { try c.encode(highlights, forKey: .highlights) }
        if !links.isEmpty { try c.encode(links, forKey: .links) }
        if !images.isEmpty { try c.encode(images, forKey: .images) }
        if !widgets.isEmpty { try c.encode(widgets, forKey: .widgets) }
        if !tables.isEmpty { try c.encode(tables, forKey: .tables) }
        if !stamps.isEmpty { try c.encode(stamps, forKey: .stamps) }
        if !collapsed.isEmpty { try c.encode(collapsed, forKey: .collapsed) }
        if !anchors.isEmpty { try c.encode(anchors, forKey: .anchors) }
        if !checklist.isEmpty { try c.encode(checklist, forKey: .checklist) }
        try c.encode(fontSize, forKey: .fontSize)
        try c.encodeIfPresent(frame, forKey: .frame)
        try c.encode(pinned, forKey: .pinned)
        if collapsedToBar { try c.encode(collapsedToBar, forKey: .collapsedToBar) }
        try c.encode(color, forKey: .color)
        try c.encode(font, forKey: .font)
        if !customTitle.isEmpty { try c.encode(customTitle, forKey: .customTitle) }
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(modifiedAt, forKey: .modifiedAt)
        try c.encodeIfPresent(archivedAt, forKey: .archivedAt)
        try c.encodeIfPresent(trashedAt, forKey: .trashedAt)
        if state == .active { try c.encode(true, forKey: .closed) }
        if starred { try c.encode(true, forKey: .starred) }
        try c.encodeIfPresent(smartChecklists, forKey: .smartChecklists)
    }

    /// How long a note stays in the trash before it's deleted for good.
    public static let trashDays = 30

    /// Where a note is: in a window of its own, active (listed in All Notes), archived or in the trash.
    public enum State: Equatable {
        case windowed, active, archived, trashed
    }

    public var state: State {
        if trashedAt != nil { return .trashed }
        if archivedAt != nil { return .archived }
        return isOpen ? .windowed : .active
    }

    public var isArchived: Bool { trashedAt == nil && archivedAt != nil }
    public var isTrashed: Bool { trashedAt != nil }
    /// Active notes, with a window or without one.
    public var isActive: Bool { trashedAt == nil && archivedAt == nil }

    /// When a trashed note will be deleted for good.
    public var purgeDate: Date? {
        trashedAt.map { Calendar.current.date(byAdding: .day, value: Note.trashDays, to: $0) ?? $0 }
    }

    /// The note moved to `state`. Only active notes stay starred.
    public func moved(to state: State, at date: Date = Date()) -> Note {
        var note = self
        note.isOpen = state == .windowed
        note.archivedAt = state == .archived ? (isArchived ? archivedAt : date) : nil
        note.trashedAt = state == .trashed ? (isTrashed ? trashedAt : date) : nil
        if state == .archived || state == .trashed { note.starred = false }
        return note
    }

    /// The latest date stamp in the note, if it has one.
    public var latestStamp: Date? { stamps.map(\.date).max() }

    /// The text with each link chip replaced by its title and each date stamp by its date,
    /// and images, widgets and tables left out, for titles, previews and search.
    public var displayText: String {
        let checklistObjects = checklist.filter { $0.kind != .item }
        guard !links.isEmpty || !images.isEmpty || !widgets.isEmpty || !tables.isEmpty || !stamps.isEmpty
            || !checklistObjects.isEmpty else { return text }
        let ns = text as NSString
        let replacements = (links.map { ($0.location, $0.displayTitle) } + images.map { ($0.location, "") }
                            + widgets.map { ($0.location, "") } + tables.map { ($0.location, "") }
                            + stamps.map { ($0.location, $0.displayText) }
                            + checklistObjects.map { ($0.location, $0.kind == .done ? "Done" : $0.text ?? "") })
            .sorted { $0.0 < $1.0 }
        var out = ""
        var loc = 0
        for (location, replacement) in replacements
        where location >= loc && location < ns.length && ns.character(at: location) == 0xFFFC {
            out += ns.substring(with: NSRange(location: loc, length: location - loc)) + replacement
            loc = location + 1
        }
        return out + ns.substring(from: loc)
    }

    /// The files of every image the note uses, in its text or in its tables' cells.
    public var imageFiles: [String] {
        images.map(\.file) + tables.flatMap { $0.content.allImages.map(\.file) }
    }

    /// Whether every word in `terms` appears in the note's text, link titles or addresses, or tables.
    /// A term like `#name` instead matches a note with a tag that starts with `name`.
    public func matches(_ terms: [String]) -> Bool {
        let cells = tables.flatMap(\.content.searchableCells)
        let haystack = ([displayText] + links.map(\.url) + cells + stamps.map(\.text)).joined(separator: "\n")
        return terms.allSatisfy { term in
            if term.count > 1, term.hasPrefix("#") { return hasTag(startingWith: String(term.dropFirst())) }
            return haystack.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    public var isBlank: Bool {
        images.isEmpty && widgets.isEmpty && tables.isEmpty && stamps.isEmpty && LineParser.contentLines(of: displayText).allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var trimmedCustomTitle: String { customTitle.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The custom title if there is one, otherwise the first non-empty line without list
    /// markers or heading marks.
    public var title: String {
        let custom = trimmedCustomTitle
        guard custom.isEmpty else { return custom }
        // A note of nothing but tags is titled by them.
        return displayLines.first ?? LineParser.contentLines(of: displayText)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    /// The text after the title line (all of it, for a note with a custom title), flattened
    /// for previews.
    public var snippet: String {
        (trimmedCustomTitle.isEmpty ? displayLines.dropFirst() : displayLines[...]).joined(separator: "  ")
    }

    /// The note's lines without list markers or heading marks, leaving out empty lines and
    /// lines of nothing but tags (tags often sit on a line of their own at the top).
    private var displayLines: [String] {
        LineParser.contentLines(of: displayText)
            .map { HeadingParser.stripped($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !Note.isOnlyTags($0) }
    }

    static func isOnlyTags(_ line: String) -> Bool {
        let ns = line as NSString
        let spans = TagParser.spans(ns, in: NSRange(location: 0, length: ns.length))
        guard !spans.isEmpty else { return false }
        var rest = line
        for span in spans.reversed() { rest = (rest as NSString).replacingCharacters(in: span, with: "") }
        return rest.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// A title the note really has: one set by hand, or a heading on its first line. Nil when
    /// its first line is just the start of its text.
    public var explicitTitle: String? {
        let custom = trimmedCustomTitle
        if !custom.isEmpty { return custom }
        let first = LineParser.contentLines(of: displayText)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !Note.isOnlyTags($0) }
        guard let first, HeadingParser.stripped(first) != first else { return nil }
        let title = HeadingParser.stripped(first).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    /// The note's text, flattened for a preview: everything after an explicit title, or all
    /// of it when it has none.
    public var previewText: String { previewLines.joined(separator: "  ") }

    /// The lines `previewText` is made of.
    public var previewLines: [String] {
        if !trimmedCustomTitle.isEmpty { return displayLines }
        return Array(explicitTitle == nil ? displayLines[...] : displayLines.dropFirst())
    }
}
