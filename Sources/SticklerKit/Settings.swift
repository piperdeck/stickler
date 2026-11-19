import AppKit
import Combine

/// App-wide preferences, stored in user defaults. Open notes follow every change at once:
/// observe `Settings.didChange`.
public final class Settings: ObservableObject {
    public static let shared = Settings(defaults: .standard)
    public static let didChange = Notification.Name("SticklerSettingsDidChange")

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.defaultFontSize: Note.defaultFontSize,
            Key.defaultColor: NoteColor.yellow.rawValue,
            Key.defaultFont: NoteFont.sans.rawValue,
            Key.discreetFloating: true,
            Key.autoHideTitleBars: true,
            Key.autoPairs: true,
            Key.disableSpellcheck: false,
        ])
    }

    private enum Key {
        static let sansFamily = "sansFontFamily"
        static let serifFamily = "serifFontFamily"
        static let monoFamily = "monoFontFamily"
        static let codeFamily = "codeFontFamily"
        static let defaultFontSize = "defaultFontSize"
        static let defaultColor = "defaultColor"
        static let defaultFont = "defaultFont"
        static let discreetFloating = "discreetFloating"
        static let autoHideTitleBars = "autoHideTitleBars"
        static let autoPairs = "autoPairs"
        static let disableSpellcheck = "disableSpellcheck"
        static let widgetAliases = "widgetAliases"
        static let stampFormat = "stampFormat"
        static let stampCustomDateTime = "stampCustomDateTime"
        static let stampCustomDate = "stampCustomDate"
    }

    private func changed() {
        objectWillChange.send()
        DispatchQueue.main.async { NotificationCenter.default.post(name: Settings.didChange, object: self) }
    }

    private func string(_ key: String) -> String? {
        defaults.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 }
    }

    private func set(_ value: Any?, _ key: String) {
        defaults.set(value, forKey: key)
        changed()
    }

    // MARK: Fonts

    /// Font family for each note family, nil for the system's own face.
    public var sansFamily: String? {
        get { string(Key.sansFamily) }
        set { set(newValue, Key.sansFamily) }
    }

    public var serifFamily: String? {
        get { string(Key.serifFamily) }
        set { set(newValue, Key.serifFamily) }
    }

    public var monoFamily: String? {
        get { string(Key.monoFamily) }
        set { set(newValue, Key.monoFamily) }
    }

    /// Font family for inline code and code blocks, nil for the system's monospaced face.
    public var codeFamily: String? {
        get { string(Key.codeFamily) }
        set { set(newValue, Key.codeFamily) }
    }

    public func family(for font: NoteFont) -> String? {
        switch font {
        case .sans: return sansFamily
        case .serif: return serifFamily
        case .mono: return monoFamily
        }
    }

    public func setFamily(_ family: String?, for font: NoteFont) {
        switch font {
        case .sans: sansFamily = family
        case .serif: serifFamily = family
        case .mono: monoFamily = family
        }
    }

    // MARK: New notes

    public var defaultFontSize: Double {
        get {
            let size = defaults.double(forKey: Key.defaultFontSize)
            return size > 0 ? size : Note.defaultFontSize
        }
        set { set(newValue, Key.defaultFontSize) }
    }

    public var defaultColor: NoteColor {
        get { string(Key.defaultColor).flatMap(NoteColor.init(rawValue:)) ?? .yellow }
        set { set(newValue.rawValue, Key.defaultColor) }
    }

    public var defaultFont: NoteFont {
        get { string(Key.defaultFont).flatMap(NoteFont.init(rawValue:)) ?? .sans }
        set { set(newValue.rawValue, Key.defaultFont) }
    }

    // MARK: Behavior

    /// Pinned notes fade to their text while Stickler isn't the active app.
    public var discreetFloating: Bool {
        get { defaults.bool(forKey: Key.discreetFloating) }
        set { set(newValue, Key.discreetFloating) }
    }

    /// The title bar hides until the pointer reaches a note's top edge. When off, it always shows.
    public var autoHideTitleBars: Bool {
        get { defaults.bool(forKey: Key.autoHideTitleBars) }
        set { set(newValue, Key.autoHideTitleBars) }
    }

    /// Brackets, quotes and backticks close themselves as you type.
    public var autoPairs: Bool {
        get { defaults.bool(forKey: Key.autoPairs) }
        set { set(newValue, Key.autoPairs) }
    }

    public var disableSpellcheck: Bool {
        get { defaults.bool(forKey: Key.disableSpellcheck) }
        set { set(newValue, Key.disableSpellcheck) }
    }

    // MARK: Widgets

    /// Other names for each widget (and for tables), as typed in Settings, by the name they
    /// stand for (`sum`, `table`…): several names separated by commas or spaces.
    public var widgetAliasText: [String: String] {
        get { defaults.dictionary(forKey: Key.widgetAliases) as? [String: String] ?? [:] }
        set { set(newValue.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }, Key.widgetAliases) }
    }

    /// The aliases for each widget name, cleaned up: lowercase letters only, never a widget's
    /// own name, and each used once (the first widget to claim it keeps it).
    var widgetAliases: [String: [String]] {
        let text = widgetAliasText
        guard !text.isEmpty else { return [:] }
        var taken = Set(NoteMacro.builtIn.map(\.name))
        var out: [String: [String]] = [:]
        for macro in NoteMacro.builtIn {
            let words = (text[macro.name] ?? "").lowercased()
                .split(whereSeparator: { $0 == "," || $0.isWhitespace })
                .map { String($0.drop { $0 == ":" }) }
                .filter { !$0.isEmpty && $0.allSatisfy(\.isLetter) }
            for word in words where !taken.contains(word) {
                taken.insert(word)
                out[macro.name, default: []].append(word)
            }
        }
        return out
    }

    /// The widget name an alias stands for.
    func widgetName(forAlias alias: String) -> String? {
        let alias = alias.lowercased()
        return widgetAliases.first { $0.value.contains(alias) }?.key
    }

    // MARK: Date stamps

    /// How `:now` and `:today` stamps are written for other apps and in exported files.
    public var stampFormat: StampFormat {
        get { string(Key.stampFormat).flatMap(StampFormat.init(rawValue:)) ?? .iso }
        set { set(newValue.rawValue, Key.stampFormat) }
    }

    /// The date format pattern (`yyyy-MM-dd HH:mm`) for a `:now`, with the custom format.
    public var stampCustomDateTime: String {
        get { string(Key.stampCustomDateTime) ?? StampFormat.defaultCustomDateTime }
        set { set(newValue, Key.stampCustomDateTime) }
    }

    /// The date format pattern (`yyyy-MM-dd`) for a `:today`, with the custom format.
    public var stampCustomDate: String {
        get { string(Key.stampCustomDate) ?? StampFormat.defaultCustomDate }
        set { set(newValue, Key.stampCustomDate) }
    }

    // MARK: Font lists

    /// Every installed font family, sorted for menus.
    public static var allFamilies: [String] {
        NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Installed families whose faces are monospaced.
    public static var monospacedFamilies: [String] {
        let names = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
        let families = Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName }).filter { !$0.hasPrefix(".") }
        return families.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
