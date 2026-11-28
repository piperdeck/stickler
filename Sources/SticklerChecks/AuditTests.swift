import AppKit
@testable import SticklerKit

/// Checks for the restructuring audit: content taken from the editor in one pass, and saved
/// locations that agree with the saved text.
@MainActor
struct AuditTests {
    /// A highlight after a tag is saved where it is in the saved text, where the tag is `#name`.
    func highlightsAfterTagsKeepTheirPlace() throws {
        let e = Editor()
        e.type("#garden hello")
        e.type(" ")
        let ns = e.view.string as NSString
        e.view.setSelectedRange(ns.range(of: "hello"))
        e.event { e.view.toggleHighlight(nil) }
        var note = Note()
        note.takeContent(from: e.view)
        let saved = note.text as NSString
        let highlight = try require(note.highlights.first)
        expect(saved.substring(with: highlight.range) == "hello")
    }
}

@MainActor
let auditChecks: [(String, () throws -> Void)] = [
    ("Audit: highlights after tags keep their place", { try AuditTests().highlightsAfterTagsKeepTheirPlace() }),
]
