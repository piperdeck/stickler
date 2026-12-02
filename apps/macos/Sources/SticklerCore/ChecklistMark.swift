import Foundation

/// What smart checklists save in a note, each at a location in its text: a Done section's
/// header (a U+FFFC), an item that has a copy in a Done section (the start of its paragraph),
/// or such a copy (a U+FFFC standing in for the item's text).
public struct ChecklistMark: Codable, Equatable {
    public enum Kind: String, Codable {
        case done, item, copy
    }

    public var location: Int
    public var kind: Kind
    /// The item's id, for an item or a copy of it.
    public var id: String?
    /// A copy's text as it was last seen, for when its item can't be found.
    public var text: String?

    public init(location: Int, kind: Kind, id: String? = nil, text: String? = nil) {
        self.location = location
        self.kind = kind
        self.id = id
        self.text = text
    }
}
