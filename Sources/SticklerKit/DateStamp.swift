import AppKit

/// A date stamp saved in a note: a `:now` (a date and time) or a `:today` (a date), sitting
/// inline in the text like a link chip. In the text it is a single attachment character
/// (U+FFFC) at `location`. It never changes by itself: it keeps the moment it was made, until
/// another is picked.
public struct NoteStamp: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable {
        /// A date and time.
        case now
        /// A date alone.
        case today

        /// What it's typed as, after the colon.
        public var name: String { rawValue }

        public var showsTime: Bool { self == .now }

        public var other: Kind { self == .now ? .today : .now }

        /// Shown beside the name in the list of widgets.
        public var summary: String {
            switch self {
            case .now: return "A date and time stamp"
            case .today: return "A date stamp"
            }
        }

        /// The kind, as a menu shows it.
        public var title: String { self == .now ? "Date and Time" : "Date Only" }
    }

    public var location: Int
    public var kind: Kind
    /// The moment stamped. A `:today` keeps the time it was made too, unshown, so turning it
    /// into a `:now` and back loses nothing.
    public var date: Date

    public init(location: Int, kind: Kind, date: Date) {
        self.location = location
        self.kind = kind
        self.date = date
    }

    /// As shown on its chip: `Thu, Nov 19, 2026, 2:30 PM`.
    public var displayText: String { StampFormat.display(date, kind: kind) }

    /// As other apps get it, in the format chosen in Settings: `[2026-11-19 14:30]`.
    public var text: String { "[" + Settings.shared.stampFormat.string(from: date, kind: kind) + "]" }
}

// MARK: - Formats

/// How a stamp is written for other apps (between square brackets), as chosen in Settings.
public enum StampFormat: String, CaseIterable {
    /// `2026-11-19 14:30` and `2026-11-19`: ISO 8601 dates, the most widely understood.
    case iso
    /// `2026-11-19 Thu 14:30`, as Org mode writes them.
    case isoWeekday
    /// `2026-11-19T14:30:00-08:00`: RFC 3339, with seconds and the time zone.
    case rfc3339
    /// The system's short, medium or long style, in the current language: `11/19/26, 2:30 PM`.
    case short, medium, long
    /// Patterns typed in Settings.
    case custom

    /// Shown in Settings.
    public var title: String {
        switch self {
        case .iso: return "ISO 8601"
        case .isoWeekday: return "ISO 8601 with weekday"
        case .rfc3339: return "ISO 8601 with seconds and time zone"
        case .short: return "System, short"
        case .medium: return "System, medium"
        case .long: return "System, long"
        case .custom: return "Custom"
        }
    }

    static let defaultCustomDateTime = "yyyy-MM-dd HH:mm"
    static let defaultCustomDate = "yyyy-MM-dd"

    /// The formatter for `kind` in this format. Custom patterns come from Settings.
    func formatter(for kind: NoteStamp.Kind, settings: Settings = .shared) -> DateFormatter {
        let key = "\(rawValue)|\(kind.rawValue)|" + (self == .custom ? (kind.showsTime ? settings.stampCustomDateTime : settings.stampCustomDate) : "")
        if let cached = Self.formatters[key] { return cached }
        let f = DateFormatter()
        f.isLenient = false
        switch self {
        case .iso, .isoWeekday, .rfc3339:
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            switch (self, kind.showsTime) {
            case (.iso, true): f.dateFormat = "yyyy-MM-dd HH:mm"
            case (.isoWeekday, true): f.dateFormat = "yyyy-MM-dd EEE HH:mm"
            case (.isoWeekday, false): f.dateFormat = "yyyy-MM-dd EEE"
            case (.rfc3339, true): f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
            default: f.dateFormat = "yyyy-MM-dd"
            }
        case .short, .medium, .long:
            let style: DateFormatter.Style = self == .short ? .short : self == .medium ? .medium : .long
            f.dateStyle = style
            f.timeStyle = kind.showsTime ? .short : .none
        case .custom:
            let pattern = kind.showsTime ? settings.stampCustomDateTime : settings.stampCustomDate
            f.dateFormat = pattern.isEmpty ? (kind.showsTime ? Self.defaultCustomDateTime : Self.defaultCustomDate) : pattern
        }
        Self.formatters[key] = f
        return f
    }

    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]

    /// `date` written in this format, with plain spaces (never the narrow ones some
    /// languages put before AM and PM).
    public func string(from date: Date, kind: NoteStamp.Kind) -> String {
        formatter(for: kind).string(from: date).replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// Reads `text` (without the brackets) in this format, as a `:now` or a `:today`.
    func parse(_ text: String) -> (NoteStamp.Kind, Date)? {
        let candidates = [text, text.replacingOccurrences(of: " ", with: "\u{202F}"),
                          Self.narrowBeforeDayPeriod(text)]
        for kind in NoteStamp.Kind.allCases {
            let f = formatter(for: kind)
            for candidate in candidates {
                // A formatter only matches the whole string, so a date never parses as a date and time.
                if let date = f.date(from: candidate) { return (kind, date) }
            }
        }
        return nil
    }

    /// `2:30 PM` with the narrow space macOS puts before AM and PM.
    private static func narrowBeforeDayPeriod(_ text: String) -> String {
        text.replacingOccurrences(of: #" (?=[AaPp]\.?[Mm]\.?$)"#, with: "\u{202F}", options: .regularExpression)
    }

    /// Reads a stamp written in any format (the chosen one first), or nil.
    static func parseAny(_ text: String) -> (NoteStamp.Kind, Date)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 60, trimmed.contains(where: \.isNumber) else { return nil }
        let chosen = Settings.shared.stampFormat
        for format in [chosen] + allCases.filter({ $0 != chosen }) {
            if let found = format.parse(trimmed) { return found }
        }
        return nil
    }

    /// What a stamp's chip shows.
    static func display(_ date: Date, kind: NoteStamp.Kind) -> String {
        let day = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day().year()
        return kind.showsTime ? date.formatted(day.hour().minute()) : date.formatted(day)
    }

    /// `[…]` in plain text that might be a stamp: not a Markdown link's title.
    static let bracketPattern = try! NSRegularExpression(pattern: #"\[([^\[\]\n]{6,60})\](?!\()"#)
}

// MARK: - Live state

/// The live state of one stamp in the editor.
final class StampBlock: NSObject {
    var kind: NoteStamp.Kind
    var date: Date

    init(kind: NoteStamp.Kind, date: Date = Date()) {
        self.kind = kind
        self.date = date
    }

    convenience init(_ stamp: NoteStamp) {
        self.init(kind: stamp.kind, date: stamp.date)
    }

    func noteStamp(at location: Int) -> NoteStamp { NoteStamp(location: location, kind: kind, date: date) }

    func duplicate() -> StampBlock { StampBlock(kind: kind, date: date) }

    var displayText: String { StampFormat.display(date, kind: kind) }
}

// MARK: - Attachment and drawing

/// The attachment behind each stamp character. Its cell draws the stamp.
final class StampAttachment: NSTextAttachment {
    let block: StampBlock

    init(_ block: StampBlock) {
        self.block = block
        super.init(data: nil, ofType: nil)
        attachmentCell = StampCell(block: block)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func string(for block: StampBlock, attributes: [NSAttributedString.Key: Any] = [:]) -> NSMutableAttributedString {
        let s = NSMutableAttributedString(attachment: StampAttachment(block))
        if !attributes.isEmpty {
            var attrs = attributes
            attrs[.attachment] = s.attribute(.attachment, at: 0, effectiveRange: nil)
            s.setAttributes(attrs, range: NSRange(location: 0, length: s.length))
        }
        return s
    }
}

/// Draws a stamp: a rounded chip holding a clock or calendar and the date, sized to the text
/// around it, like a link chip.
final class StampCell: NSTextAttachmentCell {
    let block: StampBlock
    /// Set while the pointer is over the stamp.
    var isHovered = false

    init(block: StampBlock) {
        self.block = block
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func metrics(for font: NSFont) -> (padX: CGFloat, padY: CGFloat, iconSide: CGFloat, gap: CGFloat) {
        let size = font.pointSize
        return ((size * 0.4).rounded(), max(1, (size * 0.1).rounded()), (size * 0.9).rounded(), (size * 0.3).rounded())
    }

    private static func font(at index: Int, in layoutManager: NSLayoutManager?) -> NSFont {
        guard let storage = layoutManager?.textStorage, index < storage.length,
              let font = storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont else {
            return .systemFont(ofSize: NSFont.systemFontSize)
        }
        // A stamp keeps its own look: bold or italic text around it doesn't change it.
        let manager = NSFontManager.shared
        return manager.convert(manager.convert(font, toNotHaveTrait: .boldFontMask), toNotHaveTrait: .italicFontMask)
    }

    private func label(_ font: NSFont) -> NSAttributedString {
        NSAttributedString(string: block.displayText, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
    }

    func frame(for font: NSFont, maxWidth: CGFloat) -> NSRect {
        let m = Self.metrics(for: font)
        let natural = m.padX + m.iconSide + m.gap + ceil(label(font).size().width) + m.padX
        let height = ceil(font.ascender - font.descender) + m.padY * 2
        return NSRect(x: 0, y: (font.descender - m.padY).rounded(), width: min(natural, max(40, maxWidth)), height: height)
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let font = Self.font(at: charIndex, in: textContainer.layoutManager)
        var available = lineFrag.width
        if let storage = textContainer.layoutManager?.textStorage, charIndex < storage.length,
           let paragraph = storage.attribute(.paragraphStyle, at: charIndex, effectiveRange: nil) as? NSParagraphStyle {
            available -= max(paragraph.headIndent, paragraph.firstLineHeadIndent)
            if paragraph.tailIndent < 0 { available += paragraph.tailIndent }
        }
        return frame(for: font, maxWidth: available - 2)
    }

    override func cellSize() -> NSSize { frame(for: .systemFont(ofSize: NSFont.systemFontSize), maxWidth: 300).size }

    override func cellBaselineOffset() -> NSPoint {
        NSPoint(x: 0, y: frame(for: .systemFont(ofSize: NSFont.systemFontSize), maxWidth: 300).minY)
    }

    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        draw(cellFrame, font: .systemFont(ofSize: NSFont.systemFontSize))
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int,
                       layoutManager: NSLayoutManager) {
        draw(cellFrame, font: Self.font(at: charIndex, in: layoutManager))
    }

    private func draw(_ rect: NSRect, font: NSFont) {
        let m = Self.metrics(for: font)
        let box = rect.insetBy(dx: 0.5, dy: 0.5)
        let radius = min(box.height / 2, font.pointSize * 0.45)
        let shape = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(isHovered ? 0.13 : 0.07).setFill()
        shape.fill()
        NSColor.labelColor.withAlphaComponent(0.16).setStroke()
        shape.lineWidth = 1
        shape.stroke()

        let iconRect = NSRect(x: rect.minX + m.padX, y: rect.midY - m.iconSide / 2, width: m.iconSide, height: m.iconSide)
        let name = block.kind.showsTime ? "clock" : "calendar"
        if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: block.kind.title)?
            .withSymbolConfiguration(.init(pointSize: m.iconSide * 0.85, weight: .regular)) {
            let tinted = NSImage(size: iconRect.size, flipped: false) { r in
                let s = symbol.size
                let fit = min(r.width / max(s.width, 1), r.height / max(s.height, 1), 1)
                symbol.draw(in: NSRect(x: (r.width - s.width * fit) / 2, y: (r.height - s.height * fit) / 2,
                                       width: s.width * fit, height: s.height * fit))
                NSColor.secondaryLabelColor.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }

        let textX = iconRect.maxX + m.gap
        let lineHeight = ceil(font.ascender - font.descender)
        let textRect = NSRect(x: textX, y: rect.minY + (rect.height - lineHeight) / 2,
                              width: max(0, rect.maxX - m.padX - textX), height: lineHeight)
        label(font).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

// MARK: - Editing

/// The popover for a stamp: a calendar (and a time, for a `:now`), a button that sets it to
/// the present moment, and a menu that turns a `:now` into a `:today` or back. Changes apply
/// as they're made.
final class StampEditor: NSViewController, NSPopoverDelegate {
    struct Value: Equatable {
        var kind: NoteStamp.Kind
        var date: Date
    }

    private var value: Value
    private let onChange: (Value) -> Void
    private let calendar = NSDatePicker()
    private let time = NSDatePicker()
    private let kindMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let nowButton = NSButton(title: "Now", target: nil, action: nil)

    init(value: Value, onChange: @escaping (Value) -> Void) {
        self.value = value
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func show(_ value: Value, relativeTo rect: NSRect, of view: NSView, onChange: @escaping (Value) -> Void) {
        let editor = StampEditor(value: value, onChange: onChange)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    override func loadView() {
        calendar.datePickerStyle = .clockAndCalendar
        calendar.datePickerElements = .yearMonthDay
        calendar.isBordered = false
        calendar.drawsBackground = false
        time.datePickerStyle = .textFieldAndStepper
        time.datePickerElements = .hourMinute
        for picker in [calendar, time] {
            picker.target = self
            picker.action = #selector(datePicked(_:))
        }
        for kind in NoteStamp.Kind.allCases {
            kindMenu.addItem(withTitle: kind.title)
            kindMenu.lastItem?.representedObject = kind.rawValue
        }
        kindMenu.target = self
        kindMenu.action = #selector(kindPicked(_:))
        kindMenu.toolTip = "Show a time with the date (:now), or the date alone (:today)"
        nowButton.target = self
        nowButton.action = #selector(setToNow(_:))
        nowButton.bezelStyle = .push

        let bottom = NSStackView(views: [time, NSView(), nowButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8
        let stack = NSStackView(views: [kindMenu, calendar, bottom])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            bottom.widthAnchor.constraint(equalTo: stack.widthAnchor),
            kindMenu.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        view = container
        refresh()
        container.layoutSubtreeIfNeeded()
        preferredContentSize = container.fittingSize
        container.setFrameSize(container.fittingSize)
    }

    private func refresh() {
        calendar.dateValue = value.date
        time.dateValue = value.date
        time.isHidden = !value.kind.showsTime
        kindMenu.selectItem(at: NoteStamp.Kind.allCases.firstIndex(of: value.kind) ?? 0)
        nowButton.title = value.kind.showsTime ? "Now" : "Today"
    }

    private func apply(_ next: Value) {
        guard next != value else { return }
        value = next
        refresh()
        onChange(value)
    }

    @objc private func datePicked(_ sender: NSDatePicker) {
        // The calendar picks the day and the time field the time; each keeps the other's part.
        let cal = Calendar.current
        let day = cal.dateComponents([.year, .month, .day], from: calendar.dateValue)
        let clock = cal.dateComponents([.hour, .minute, .second], from: sender === time ? time.dateValue : value.date)
        var parts = sender === time ? cal.dateComponents([.year, .month, .day], from: value.date) : day
        parts.hour = clock.hour
        parts.minute = clock.minute
        parts.second = sender === time ? 0 : clock.second
        guard let date = cal.date(from: parts) else { return }
        apply(Value(kind: value.kind, date: date))
    }

    @objc private func kindPicked(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String, let kind = NoteStamp.Kind(rawValue: raw) else { return }
        apply(Value(kind: kind, date: value.date))
    }

    @objc private func setToNow(_ sender: Any?) {
        apply(Value(kind: value.kind, date: Date()))
    }
}

// MARK: - Finding notes by their stamps

/// The archive's date filter: notes with a stamp in a span of days.
public enum StampFilter: Equatable {
    case any
    /// Notes with any stamp at all.
    case stamped
    case today, yesterday, thisWeek, past7Days, thisMonth, past30Days, thisYear
    /// Days from one to the other, both included.
    case range(Date, Date)

    /// The choices in the archive's menu, in order. `nil` is a separator.
    static let menu: [StampFilter?] = [.any, nil, .stamped, nil, .today, .yesterday, .thisWeek, .past7Days, .thisMonth,
                                       .past30Days, .thisYear]

    public var title: String {
        switch self {
        case .any: return "Any Date"
        case .stamped: return "Any Date Stamp"
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .thisWeek: return "This Week"
        case .past7Days: return "Past 7 Days"
        case .thisMonth: return "This Month"
        case .past30Days: return "Past 30 Days"
        case .thisYear: return "This Year"
        case .range(let from, let to):
            let f = Date.FormatStyle(date: .abbreviated, time: .omitted)
            return Calendar.current.isDate(from, inSameDayAs: to) ? from.formatted(f) : "\(from.formatted(f)) – \(to.formatted(f))"
        }
    }

    /// The span of time a stamp must fall in, or nil when any stamp (or none) will do.
    public func interval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        let today = calendar.startOfDay(for: now)
        func days(_ start: Date, _ count: Int) -> DateInterval {
            DateInterval(start: start, end: calendar.date(byAdding: .day, value: count, to: start)!)
        }
        switch self {
        case .any, .stamped: return nil
        case .today: return days(today, 1)
        case .yesterday: return days(calendar.date(byAdding: .day, value: -1, to: today)!, 1)
        case .thisWeek: return calendar.dateInterval(of: .weekOfYear, for: now)
        case .past7Days: return DateInterval(start: calendar.date(byAdding: .day, value: -6, to: today)!, end: days(today, 1).end)
        case .thisMonth: return calendar.dateInterval(of: .month, for: now)
        case .past30Days: return DateInterval(start: calendar.date(byAdding: .day, value: -29, to: today)!, end: days(today, 1).end)
        case .thisYear: return calendar.dateInterval(of: .year, for: now)
        case .range(let a, let b):
            let from = calendar.startOfDay(for: min(a, b))
            let to = calendar.startOfDay(for: max(a, b))
            return DateInterval(start: from, end: calendar.date(byAdding: .day, value: 1, to: to)!)
        }
    }

    /// Whether `note` has a stamp this filter lets through. Every span is whole days, so a
    /// `:today` counts on its day whatever time it keeps.
    public func matches(_ note: Note, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if self == .any { return true }
        guard let interval = interval(now: now, calendar: calendar) else { return !note.stamps.isEmpty }
        return note.stamps.contains { $0.date >= interval.start && $0.date < interval.end }
    }
}
