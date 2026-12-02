import Foundation

/// A web link saved in a note. In the text it is a single attachment character (U+FFFC) at
/// `location`; the editor shows it as a chip with the page's icon and title.
public struct NoteLink: Codable, Equatable {
    public var location: Int
    public var url: String
    public var title: String
    /// PNG data for the chip's icon, if the page has one (or one was chosen by hand).
    public var icon: Data?

    public init(location: Int, url: String, title: String, icon: Data? = nil) {
        self.location = location
        self.url = url
        self.title = title
        self.icon = icon
    }

}
