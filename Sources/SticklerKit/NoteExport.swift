import AppKit

/// Exporting notes as plain-text Markdown files (⌘E, the ⋯ menu, and the archive).
enum NoteExport {
    /// The file contents for a note.
    static func contents(of note: Note) -> String { NoteDocument.markdown(for: note) }

    /// A file name (without extension) for a note: its title, made safe for the Finder, or
    /// its id when it has no title.
    static func baseName(for note: Note) -> String {
        var name = note.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        name = name.components(separatedBy: .controlCharacters).joined()
        name = name.trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        name = String(name.prefix(100)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? note.id.uuidString : name
    }

    /// File names for `notes` in `directory`, each `<name>.<ext>`, with " 1", " 2"… added to
    /// any name another of the notes, or a file already there, has taken.
    static func fileNames(for notes: [Note], ext: String, existing: Set<String>) -> [String] {
        var taken = Set(existing.map { $0.lowercased() })
        let suffix = ext.isEmpty ? "" : "." + ext
        return notes.map { note in
            let base = baseName(for: note)
            var name = base + suffix
            var n = 1
            while taken.contains(name.lowercased()) {
                name = "\(base) \(n)\(suffix)"
                n += 1
            }
            taken.insert(name.lowercased())
            return name
        }
    }

    /// Writes `notes` into `directory`, named by `fileNames`. Returns the files written.
    @discardableResult
    static func write(_ notes: [Note], to directory: URL, ext: String) throws -> [URL] {
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        let names = fileNames(for: notes, ext: ext, existing: existing)
        var written: [URL] = []
        for (note, name) in zip(notes, names) {
            let url = directory.appendingPathComponent(name)
            try contents(of: note).write(to: url, atomically: true, encoding: .utf8)
            written.append(url)
        }
        return written
    }

    // MARK: Panels

    /// Asks where to save one note, and in what format, then writes it.
    @MainActor
    static func exportOne(_ note: Note, from window: NSWindow?) {
        let panel = NSSavePanel()
        let format = ExportFormatView()
        panel.title = "Export Note"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.accessoryView = format
        panel.nameFieldStringValue = baseName(for: note)
        // The extension is kept in the name field by hand: a content type would swap a custom
        // extension for its type's usual one (.text for .txt, say).
        panel.allowsOtherFileTypes = true
        var shownExt = ""
        func applyFormat() {
            var name = panel.nameFieldStringValue
            if !shownExt.isEmpty, name.lowercased().hasSuffix("." + shownExt.lowercased()) {
                name.removeLast(shownExt.count + 1)
            }
            shownExt = format.fileExtension
            panel.nameFieldStringValue = name + "." + shownExt
        }
        applyFormat()
        format.onChange = applyFormat
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, var url = panel.url else { return }
            let ext = format.fileExtension
            if !ext.isEmpty, url.pathExtension.lowercased() != ext.lowercased() { url.appendPathExtension(ext) }
            do {
                try contents(of: note).write(to: url, atomically: true, encoding: .utf8)
            } catch {
                show(error, in: window)
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    /// Asks for a folder and a format, then writes each note there, named by its title.
    @MainActor
    static func exportMany(_ notes: [Note], from window: NSWindow?) {
        guard notes.count > 1 else {
            if let note = notes.first { exportOne(note, from: window) }
            return
        }
        let panel = NSOpenPanel()
        let format = ExportFormatView()
        panel.title = "Export Notes"
        panel.message = "Choose a folder for the \(notes.count) notes. Each is named by its title."
        panel.prompt = "Export"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.accessoryView = format
        panel.isAccessoryViewDisclosed = true
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let directory = panel.url else { return }
            do {
                try write(notes, to: directory, ext: format.fileExtension)
            } catch {
                show(error, in: window)
            }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    @MainActor
    private static func show(_ error: Error, in window: NSWindow?) {
        let alert = NSAlert(error: error)
        if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
}

/// The export panels' format picker: Markdown (.md, the default), plain text (.txt), or an
/// extension of your own. The file is the same Markdown text whichever is chosen.
final class ExportFormatView: NSView, NSTextFieldDelegate {
    private let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let customField = NSTextField()
    var onChange: (() -> Void)?

    private static let presets = [("Markdown (.md)", "md"), ("Plain Text (.txt)", "txt")]
    private static let otherTitle = "Other…"

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 360, height: 44))
        let label = NSTextField(labelWithString: "Format:")
        for (title, _) in Self.presets { popup.addItem(withTitle: title) }
        popup.menu?.addItem(.separator())
        popup.addItem(withTitle: Self.otherTitle)
        popup.target = self
        popup.action = #selector(formatChanged(_:))
        customField.placeholderString = "extension"
        customField.delegate = self
        customField.isHidden = true
        let stack = NSStackView(views: [label, popup, customField])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            customField.widthAnchor.constraint(equalToConstant: 90),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var isOther: Bool { popup.titleOfSelectedItem == Self.otherTitle }

    /// The chosen extension, without its dot.
    var fileExtension: String {
        if let preset = Self.presets.first(where: { $0.0 == popup.titleOfSelectedItem }) { return preset.1 }
        let typed = customField.stringValue.trimmingCharacters(in: .whitespaces)
        let cleaned = String(typed.drop { $0 == "." }).replacingOccurrences(of: "/", with: "")
        return cleaned.isEmpty ? "md" : cleaned
    }

    /// Picks a format, as the popup would. (`ext` other than md or txt picks Other.)
    func select(_ ext: String) {
        if let preset = Self.presets.first(where: { $0.1 == ext }) {
            popup.selectItem(withTitle: preset.0)
        } else {
            popup.selectItem(withTitle: Self.otherTitle)
            customField.stringValue = ext
        }
        formatChanged(nil)
    }

    @objc private func formatChanged(_ sender: Any?) {
        customField.isHidden = !isOther
        if isOther, sender != nil { window?.makeFirstResponder(customField) }
        onChange?()
    }

    func controlTextDidChange(_ obj: Notification) { onChange?() }
}
