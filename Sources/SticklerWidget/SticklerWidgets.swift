import SwiftUI
import WidgetKit

// The "Sticky Note" widgets. Stickler writes the notes assigned to widget slots, already
// broken into styled lines, to ~/Library/Application Support/Stickler/Widgets.json; each
// widget here shows one slot. (A widget with a "choose a note" setting needs App Intents
// metadata that only Xcode can generate, so slots are chosen from the app instead.)

struct Payload: Decodable {
    struct Run: Decodable {
        var text: String
        var bold: Bool
        var italic: Bool
        var code: Bool
    }

    struct Line: Decodable {
        var indent: Int
        var marker: String?
        var heading: Int
        var code: Bool
        var runs: [Run]
    }

    struct Item: Decodable {
        var slot: Int
        var id: UUID
        var title: String
        var customTitle: String
        var lightPaper: String
        var darkPaper: String
        var font: String
        var fontSize: Double
        var lines: [Line]
    }

    var notes: [Item]

    static var fileURL: URL {
        // The extension is sandboxed, so HOME points into its container; the notes live in
        // the real home folder, which its entitlements allow it to read.
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/Stickler/Widgets.json")
    }

    static func load() -> Payload? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }
}

struct NoteEntry: TimelineEntry {
    let date: Date
    let slot: Int
    let note: Payload.Item?
}

struct NoteProvider: TimelineProvider {
    let slot: Int

    func placeholder(in context: Context) -> NoteEntry {
        NoteEntry(date: Date(), slot: slot, note: Self.sample(slot))
    }

    func getSnapshot(in context: Context, completion: @escaping (NoteEntry) -> Void) {
        let note = Payload.load()?.notes.first { $0.slot == slot }
        completion(NoteEntry(date: Date(), slot: slot, note: note ?? (context.isPreview ? Self.sample(slot) : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NoteEntry>) -> Void) {
        let note = Payload.load()?.notes.first { $0.slot == slot }
        // Stickler reloads the widgets whenever a note shown in one changes.
        completion(Timeline(entries: [NoteEntry(date: Date(), slot: slot, note: note)], policy: .never))
    }

    static func sample(_ slot: Int) -> Payload.Item {
        func line(_ text: String, marker: String? = nil, heading: Int = 0) -> Payload.Line {
            Payload.Line(indent: 0, marker: marker, heading: heading, code: false,
                         runs: [Payload.Run(text: text, bold: false, italic: false, code: false)])
        }
        return Payload.Item(slot: slot, id: UUID(), title: "Sticky Note \(slot)", customTitle: "",
                            lightPaper: "FFF6CC", darkPaper: "353128", font: "sans", fontSize: 13,
                            lines: [line("Sticky Note \(slot)", heading: 2),
                                    line("In Stickler, choose", marker: "bullet"),
                                    line("⋯ ▸ Show as Widget", marker: "bullet"),
                                    line("on any note", marker: "bullet")])
    }
}

struct NoteWidgetView: View {
    let entry: NoteEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let note = entry.note {
                content(note)
                    .widgetURL(URL(string: "stickler://note/\(note.id.uuidString)"))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sticky Note \(entry.slot)").font(.headline)
                    Text("In Stickler, open a note's ⋯ menu and choose Show as Widget ▸ Sticky Note \(entry.slot).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(for: .widget) { paper }
    }

    private var paper: Color {
        guard let note = entry.note else { return Self.color(colorScheme == .dark ? "353128" : "FFF6CC") }
        return Self.color(colorScheme == .dark ? note.darkPaper : note.lightPaper)
    }

    private var baseSize: CGFloat {
        let size = CGFloat(entry.note?.fontSize ?? 13)
        // Widgets are small; scale big notes down but keep small text legible.
        return min(max(size * 0.85, 10), family == .systemSmall ? 13 : 15)
    }

    private func design(_ note: Payload.Item) -> Font.Design {
        switch note.font {
        case "serif": return .serif
        case "mono": return .monospaced
        default: return .default
        }
    }

    @ViewBuilder
    private func content(_ note: Payload.Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if !note.customTitle.isEmpty {
                Text(note.customTitle)
                    .font(.system(size: baseSize - 1, weight: .semibold, design: design(note)))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 2)
            }
            ForEach(Array(note.lines.enumerated()), id: \.offset) { _, line in
                lineView(line, note: note)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static let headingScale: [Int: CGFloat] = [1: 1.5, 2: 1.25, 3: 1.1]

    private func lineView(_ line: Payload.Line, note: Payload.Item) -> some View {
        let size = (baseSize * (Self.headingScale[line.heading] ?? 1)).rounded()
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let marker = line.marker {
                markerView(marker, size: size)
            }
            Text(attributed(line, note: note, size: size))
                .foregroundStyle(line.marker == "checked" ? .secondary : .primary)
                .strikethrough(false)
        }
        .padding(.leading, CGFloat(line.indent) * size * 1.2)
        .frame(minHeight: line.runs.isEmpty ? size * 0.6 : nil)
    }

    @ViewBuilder
    private func markerView(_ marker: String, size: CGFloat) -> some View {
        switch marker {
        case "checked":
            Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.95)).foregroundStyle(.secondary)
        case "unchecked":
            Image(systemName: "circle").font(.system(size: size * 0.95)).foregroundStyle(.secondary)
        default:
            Text("•").font(.system(size: size, weight: .bold))
        }
    }

    private func attributed(_ line: Payload.Line, note: Payload.Item, size: CGFloat) -> AttributedString {
        var result = AttributedString()
        for run in line.runs {
            var piece = AttributedString(run.text)
            var font: Font
            if run.code || line.code {
                font = .system(size: (size * 0.9).rounded(), design: .monospaced)
            } else {
                font = .system(size: size, weight: line.heading > 0 || run.bold ? .bold : .regular, design: design(note))
                if run.italic { font = font.italic() }
            }
            piece.font = font
            result += piece
        }
        return result
    }

    static func color(_ hex: String) -> Color {
        let value = UInt32(hex, radix: 16) ?? 0xFFF6CC
        return Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

enum NoteWidgetConfiguration {
    static func make(slot: Int) -> some WidgetConfiguration {
        StaticConfiguration(kind: "StickyNote\(slot)", provider: NoteProvider(slot: slot)) { entry in
            NoteWidgetView(entry: entry)
        }
        .configurationDisplayName("Sticky Note \(slot)")
        .description("Shows the Stickler note set to Sticky Note \(slot) (⋯ ▸ Show as Widget). Click it to open the note.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct StickyNote1: Widget { var body: some WidgetConfiguration { NoteWidgetConfiguration.make(slot: 1) } }
struct StickyNote2: Widget { var body: some WidgetConfiguration { NoteWidgetConfiguration.make(slot: 2) } }
struct StickyNote3: Widget { var body: some WidgetConfiguration { NoteWidgetConfiguration.make(slot: 3) } }
struct StickyNote4: Widget { var body: some WidgetConfiguration { NoteWidgetConfiguration.make(slot: 4) } }

@main
struct SticklerWidgets: WidgetBundle {
    var body: some Widget {
        StickyNote1()
        StickyNote2()
        StickyNote3()
        StickyNote4()
    }
}
