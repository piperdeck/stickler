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

/// One sticky note. The text is the single source of truth for structure:
/// leading tabs are indentation, and a leading "• ", "[ ] " or "[x] " is a list marker.
/// Bold and italic are the only formatting, stored as ranges.
public struct Note: Codable, Identifiable, Equatable {
    public static let defaultFontSize: Double = 14

    public var id: UUID
    public var text: String
    public var bold: [Span]
    public var italic: [Span]
    public var fontSize: Double
    /// The note's expanded window frame in screen coordinates.
    public var frame: CGRect?
    public var floating: Bool
    public var collapsed: Bool
    public var createdAt: Date
    public var modifiedAt: Date
    /// Set when the note is closed. Archived notes live in the searchable archive.
    public var archivedAt: Date?

    public init(id: UUID = UUID(), text: String = "", bold: [Span] = [], italic: [Span] = [],
                fontSize: Double = Note.defaultFontSize, frame: CGRect? = nil, floating: Bool = false,
                collapsed: Bool = false, createdAt: Date = Date(), modifiedAt: Date = Date(),
                archivedAt: Date? = nil) {
        self.id = id
        self.text = text
        self.bold = bold
        self.italic = italic
        self.fontSize = fontSize
        self.frame = frame
        self.floating = floating
        self.collapsed = collapsed
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.archivedAt = archivedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        bold = try c.decodeIfPresent([Span].self, forKey: .bold) ?? []
        italic = try c.decodeIfPresent([Span].self, forKey: .italic) ?? []
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? Note.defaultFontSize
        frame = try c.decodeIfPresent(CGRect.self, forKey: .frame)
        floating = try c.decodeIfPresent(Bool.self, forKey: .floating) ?? false
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? createdAt
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
    }

    public var isArchived: Bool { archivedAt != nil }

    public var isBlank: Bool {
        LineParser.contentLines(of: text).allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// First non-empty line, without list markers.
    public var title: String {
        LineParser.contentLines(of: text)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }

    /// The text after the title line, flattened for previews.
    public var snippet: String {
        let lines = LineParser.contentLines(of: text)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.dropFirst().joined(separator: "  ")
    }
}
