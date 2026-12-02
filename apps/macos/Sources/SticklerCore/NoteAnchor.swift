import Foundation

/// A paragraph that links point to (a heading, when it was linked to), saved as where it
/// starts in the text and its id.
public struct NoteAnchor: Codable, Equatable {
    public var location: Int
    public var id: String

    public init(location: Int, id: String) {
        self.location = location
        self.id = id
    }
}
