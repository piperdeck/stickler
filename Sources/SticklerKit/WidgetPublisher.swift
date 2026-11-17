import AppKit
import WidgetKit

/// What the widget extension shows: the notes assigned to widget slots, already broken into
/// styled lines so the extension needs no knowledge of the note format. Written to
/// `Widgets.json` beside the notes folder, which the sandboxed extension may read.
public struct WidgetPayload: Codable, Equatable {
    public struct Run: Codable, Equatable {
        public var text: String
        public var bold = false
        public var italic = false
        public var code = false
    }

    public struct Line: Codable, Equatable {
        public var indent = 0
        /// "bullet", "unchecked" or "checked".
        public var marker: String?
        public var heading = 0
        /// A line of a fenced code block.
        public var code = false
        public var runs: [Run] = []
    }

    public struct Item: Codable, Equatable {
        public var slot: Int
        public var id: UUID
        public var title: String
        /// Shown above the text; empty when the note has no title of its own.
        public var customTitle: String
        public var lightPaper: String
        public var darkPaper: String
        public var font: String
        public var fontSize: Double
        public var lines: [Line]
    }

    public var notes: [Item]
}

public final class WidgetPublisher: NSObject {
    private let store: NoteStore
    public let fileURL: URL
    private var lastWritten: Data?
    private var observer: NSObjectProtocol?

    init(store: NoteStore) {
        self.store = store
        fileURL = store.directory.deletingLastPathComponent().appendingPathComponent("Widgets.json")
        super.init()
        observer = NotificationCenter.default.addObserver(forName: .noteStoreDidChange, object: store, queue: .main) { [weak self] _ in
            self?.schedulePublish()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func schedulePublish() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(publishNow), object: nil)
        perform(#selector(publishNow), with: nil, afterDelay: 0.3, inModes: [.common])
    }

    @objc private func publishNow() { publish() }

    /// Writes the widget file if what the widgets show has changed, and asks WidgetKit to redraw.
    public func publish() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(publishNow), object: nil)
        let payload = Self.payload(for: Array(store.notes.values))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload), data != lastWritten else { return }
        if lastWritten == nil, let existing = try? Data(contentsOf: fileURL), existing == data {
            lastWritten = data
            return
        }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            lastWritten = data
        } catch {
            NSLog("Stickler: failed to write widget data: \(error)")
            return
        }
        // Only a real app bundle has widgets to reload.
        if Bundle.main.bundleIdentifier == "app.stickler.Stickler" {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    public static func payload(for notes: [Note]) -> WidgetPayload {
        let items = notes.compactMap { note -> WidgetPayload.Item? in
            guard let slot = note.widgetSlot, (1...Note.widgetSlots).contains(slot) else { return nil }
            let (light, dark) = NotePalette.hex(note.color)
            return WidgetPayload.Item(slot: slot, id: note.id, title: note.title,
                                      customTitle: note.customTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                                      lightPaper: String(format: "%06X", light), darkPaper: String(format: "%06X", dark),
                                      font: note.font.rawValue, fontSize: note.fontSize, lines: lines(of: note))
        }
        return WidgetPayload(notes: items.sorted { $0.slot < $1.slot })
    }

    static func lines(of note: Note) -> [WidgetPayload.Line] {
        let styled = NoteDocument.attributedString(note)
        let ns = note.text as NSString
        // Images and in-note widgets aren't shown in desktop widgets: each is spelled as nothing,
        // and a line holding only those is skipped.
        let hidden = note.images.map(\.location) + note.widgets.map(\.location)
        let chipTitles = Dictionary(note.links.map { ($0.location, $0.displayTitle) } + hidden.map { ($0, "") },
                                    uniquingKeysWith: { a, _ in a })
        let imageLocations = Set(hidden)
        let blocks = CodeParser.fencedBlocks(ns)
        var lines: [WidgetPayload.Line] = []
        var loc = 0
        while loc < ns.length {
            let para = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(para)
            let prefix = LineParser.parse(ns, paragraphRange: para)
            let inBlock = blocks.contains { NSLocationInRange(para.location, $0) }
            if inBlock && CodeParser.isFence(ns, prefix) { continue }
            let body = prefix.contentRange
            if body.length > 0, (body.location..<NSMaxRange(body)).allSatisfy({ imageLocations.contains($0) }) { continue }
            var line = WidgetPayload.Line(indent: prefix.indent)
            switch prefix.marker {
            case .bullet: line.marker = "bullet"
            case .unchecked: line.marker = "unchecked"
            case .checked: line.marker = "checked"
            case nil: break
            }
            if inBlock {
                line.code = true
                line.runs = [WidgetPayload.Run(text: text(prefix.contentRange, ns, chipTitles), code: true)]
                lines.append(line)
                continue
            }
            var content = prefix.contentRange
            line.heading = HeadingParser.level(ns, prefix)
            if line.heading > 0 {
                content = NSRange(location: content.location + line.heading + 1, length: content.length - line.heading - 1)
            }
            line.runs = runs(in: content, ns: ns, styled: styled, chipTitles: chipTitles)
            lines.append(line)
        }
        return lines
    }

    /// The characters of `range`, with each link chip spelled out as its title.
    private static func text(_ range: NSRange, _ ns: NSString, _ chipTitles: [Int: String]) -> String {
        guard !chipTitles.isEmpty else { return ns.substring(with: range) }
        var out = ""
        var loc = range.location
        for i in range.location..<NSMaxRange(range) {
            guard let title = chipTitles[i] else { continue }
            out += ns.substring(with: NSRange(location: loc, length: i - loc)) + title
            loc = i + 1
        }
        return out + ns.substring(with: NSRange(location: loc, length: NSMaxRange(range) - loc))
    }

    private static func runs(in content: NSRange, ns: NSString, styled: NSAttributedString,
                             chipTitles: [Int: String]) -> [WidgetPayload.Run] {
        var runs: [WidgetPayload.Run] = []
        func add(_ range: NSRange, code: Bool) {
            guard range.length > 0 else { return }
            if code {
                runs.append(WidgetPayload.Run(text: text(range, ns, chipTitles), code: true))
                return
            }
            styled.enumerateAttributes(in: range, options: []) { attrs, run, _ in
                runs.append(WidgetPayload.Run(text: text(run, ns, chipTitles), bold: attrs[.stBold] != nil,
                                              italic: attrs[.stItalic] != nil))
            }
        }
        var loc = content.location
        for span in CodeParser.inlineSpans(ns, in: content) {
            add(NSRange(location: loc, length: span.location - loc), code: false)
            var ticks = 0
            while ticks < span.length, ns.character(at: span.location + ticks) == 0x60 { ticks += 1 }
            add(NSRange(location: span.location + ticks, length: span.length - 2 * ticks), code: true)
            loc = NSMaxRange(span)
        }
        add(NSRange(location: loc, length: NSMaxRange(content) - loc), code: false)
        return runs
    }
}
