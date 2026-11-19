import AppKit
@testable import SticklerKit

/// Strikethrough, and the right-click menu's Format submenu.
@MainActor
struct FormatTests {
    func strikethroughTogglesAndSkipsCode() {
        let e = Editor()
        e.load("a `code` b")
        e.select(0, 10)
        e.event { e.view.toggleStrikethrough(nil) }
        expect(e.view.strikethroughSpans == [Span(0, 2), Span(8, 2)])
        expect(e.attribute(.strikethroughStyle, at: 0) as? Int == NSUnderlineStyle.single.rawValue)
        expect(e.attribute(.strikethroughStyle, at: 4) == nil)
        expect(e.view.isActive(.stStrikethrough))
        e.event { e.view.toggleStrikethrough(nil) }
        expect(e.view.strikethroughSpans.isEmpty)
        expect(e.attribute(.strikethroughStyle, at: 0) == nil)
        e.undo.undo()
        expect(e.view.strikethroughSpans == [Span(0, 2), Span(8, 2)])
    }

    func strikethroughLeavesMarkersAndHeadingMarksAlone() {
        let e = Editor()
        e.load("• item\n# Title")
        e.select(0, e.text.utf16.count)
        e.event { e.view.toggleStrikethrough(nil) }
        expect(e.attribute(.strikethroughStyle, at: 0) == nil)   // the bullet
        expect(e.attribute(.strikethroughStyle, at: 3) != nil)   // "item"
        expect(e.attribute(.strikethroughStyle, at: 7) == nil)   // "#"
        expect(e.attribute(.strikethroughStyle, at: 10) != nil)  // "Title"
    }

    func strikethroughTypesAndStopsAtNewline() {
        let e = Editor()
        e.type("a")
        e.event { e.view.toggleStrikethrough(nil) }
        e.type("bc")
        expect(e.view.strikethroughSpans == [Span(1, 2)])
        expect(e.attribute(.strikethroughStyle, at: 1) != nil)
        e.returnKey()
        e.type("d")
        expect(e.view.strikethroughSpans == [Span(1, 2)])
        // Code turns it off.
        e.select(1, 2)
        e.event { e.view.toggleCode(nil) }
        expect(e.text == "a`bc`\nd")
        expect(e.view.strikethroughSpans.isEmpty)
    }

    func strikethroughIsSavedCopiedAndExported() throws {
        let note = Note(text: "done and dusted", strikethrough: [Span(0, 4)])
        let decoded = try JSONDecoder().decode(Note.self, from: try JSONEncoder().encode(note))
        expect(decoded.strikethrough == [Span(0, 4)])
        // Notes without any leave the key out, and older notes without it load.
        let plain = try JSONEncoder().encode(Note(text: "x"))
        expect(String(data: plain, encoding: .utf8)?.contains("strikethrough") == false)
        let old = try JSONDecoder().decode(Note.self, from: plain)
        expect(old.strikethrough.isEmpty)

        let s = NoteDocument.attributedString(note)
        let fragment = try require(NoteDocument.fragmentData(for: s))
        let pasted = try JSONDecoder().decode(Note.self, from: fragment)
        expect(pasted.strikethrough == [Span(0, 4)])
        // RTF carries it to other apps, and back again.
        let rtf = try require(NoteDocument.rtfData(for: s, fontSize: 14))
        let back = NoteDocument.sanitized(try require(NSAttributedString(rtf: rtf, documentAttributes: nil)))
        expect(NoteDocument.spans(of: .stStrikethrough, in: back) == [Span(0, 4)])

        expect(NoteDocument.markdown(for: note) == "~~done~~ and dusted\n")
        let mixed = Note(text: "a b c", bold: [Span(0, 5)], strikethrough: [Span(2, 1)])
        expect(NoteDocument.markdown(for: mixed) == "**a ~~b~~ c**\n")
    }

    func contextMenuHasAFormatSubmenu() throws {
        let e = Editor()
        e.load("plain words")
        e.select(0, 5)
        e.event { e.view.toggleBold(nil) }
        let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 20, y: 380), modifierFlags: [],
                                                   timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                                   clickCount: 1, pressure: 1))
        let menu = try require(e.view.menu(for: event))
        // AppKit's own items stay; its Font submenu gives way to Format.
        expect(menu.item(withTitle: "Copy") != nil)
        expect(menu.item(withTitle: "Spelling and Grammar") != nil)
        expect(menu.item(withTitle: "Font") == nil)
        let format = try require(menu.item(withTitle: "Format")?.submenu)
        let titles = format.items.filter { !$0.isSeparatorItem }.map(\.title)
        expect(titles == ["Bold", "Italic", "Strikethrough", "Code", "Highlight", "H1", "H2", "H3", "Body",
                          "Bulleted List", "Checklist", "Quote"])
        // Every item shows its shortcut.
        expect(format.items.allSatisfy { $0.isSeparatorItem || !$0.keyEquivalent.isEmpty })
        // Validating an item sets its checkmark, as AppKit does when the menu opens.
        func state(_ title: String) -> NSControl.StateValue {
            guard let item = format.item(withTitle: title) else { return .mixed }
            expect(item.target === e.view)
            expect(e.view.validateMenuItem(item))
            return item.state
        }
        func choose(_ title: String) {
            guard let item = format.item(withTitle: title), let action = item.action else { return expect(false) }
            e.event { _ = NSApp.sendAction(action, to: item.target, from: item) }
        }
        expect(state("Bold") == .on)
        expect(state("Italic") == .off)
        expect(state("Body") == .on)
        expect(state("H1") == .off)
        // Choosing an item formats the selection.
        choose("Strikethrough")
        expect(e.view.strikethroughSpans == [Span(0, 5)])
        expect(state("Strikethrough") == .on)
        choose("H1")
        expect(e.text == "# plain words")
        expect(state("H1") == .on)
    }

    func formatMenusShareTheirShortcuts() throws {
        let main = MainMenu.build()
        let format = try require(main.items.first { $0.submenu?.title == "Format" }?.submenu)
        let context = MainMenu.contextFormatMenu(target: NSObject())
        func shortcut(_ item: NSMenuItem) -> String { "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)" }
        for item in context.items where !item.isSeparatorItem {
            let twin = format.item(withTitle: item.title)
                ?? format.items.compactMap(\.submenu).compactMap { $0.item(withTitle: item.title) }.first
            expect(twin.map(shortcut) == shortcut(item))
        }
        // No two items in the main menu share a shortcut.
        var seen: [String: String] = [:]
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let submenu = item.submenu { walk(submenu) }
                guard !item.keyEquivalent.isEmpty, !item.isHidden, !item.isAlternate else { continue }
                let key = shortcut(item)
                if let other = seen[key], other != item.title { failures.append("\(currentCheck) — \(other) and \(item.title) share \(key)") }
                seen[key] = item.title
            }
        }
        walk(main)
    }
}

@MainActor
let formatChecks: [(String, () throws -> Void)] = [
    ("FormatTests.strikethroughTogglesAndSkipsCode", { FormatTests().strikethroughTogglesAndSkipsCode() }),
    ("FormatTests.strikethroughLeavesMarkersAndHeadingMarksAlone", { FormatTests().strikethroughLeavesMarkersAndHeadingMarksAlone() }),
    ("FormatTests.strikethroughTypesAndStopsAtNewline", { FormatTests().strikethroughTypesAndStopsAtNewline() }),
    ("FormatTests.strikethroughIsSavedCopiedAndExported", { try FormatTests().strikethroughIsSavedCopiedAndExported() }),
    ("FormatTests.contextMenuHasAFormatSubmenu", { try FormatTests().contextMenuHasAFormatSubmenu() }),
    ("FormatTests.formatMenusShareTheirShortcuts", { try FormatTests().formatMenusShareTheirShortcuts() }),
]
