import AppKit
import SwiftUI

/// The Settings window (⌘,).
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let hosting = NSHostingController(rootView: SettingsView(settings: .shared))
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "Stickler Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
    }

    /// SwiftUI sizes the form only once it's laid out, and the window grows downward from its
    /// top edge when it does. Centering before that left the window hanging off the bottom of
    /// the screen, so size it to the form first, then center it within the visible screen.
    private func placeOnScreen(_ window: NSWindow) {
        guard let view = contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        if size.width > 0, size.height > 0 { window.setContentSize(size) }
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main ?? window.screen
        guard let visible = screen?.visibleFrame else { window.center(); return }
        var frame = window.frame
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = visible.midX - frame.width / 2
        // A little above center, as NSWindow.center() places windows.
        frame.origin.y = visible.minY + max(0, (visible.height - frame.height) * 2 / 3)
        window.setFrame(frame, display: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
        if let window, !window.isVisible { placeOnScreen(window) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    private let families = Settings.allFamilies
    private let monoFamilies = Settings.monospacedFamilies

    var body: some View {
        Form {
            Section("Fonts") {
                familyPicker("Sans-Serif", families, \.sansFamily, systemName: "System (SF Pro)")
                familyPicker("Serif", families, \.serifFamily, systemName: "System (New York)")
                familyPicker("Monospaced", monoFamilies, \.monoFamily, systemName: "System (SF Mono)")
                familyPicker("Code", monoFamilies, \.codeFamily, systemName: "System (SF Mono)")
            }

            Section {
                Picker("Font", selection: $settings.defaultFont) {
                    ForEach(NoteFont.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Picker("Size", selection: $settings.defaultFontSize) {
                    ForEach(NoteStyle.sizes, id: \.self) { Text("\(Int($0)) pt").tag(Double($0)) }
                }
                Picker("Color", selection: $settings.defaultColor) {
                    ForEach(NoteColor.allCases, id: \.self) { color in
                        Label { Text(color.displayName) } icon: { Image(nsImage: NotePalette.swatch(color)) }
                            .tag(color)
                    }
                }
            } header: {
                Text("New Notes")
            }

            Section("Behavior") {
                Toggle(isOn: $settings.discreetFloating) {
                    Text("Discreet floating")
                    Text("While Stickler is in the background, pinned notes fade to just their text. "
                        + "They come back when you switch to Stickler or point at them.")
                }
                Toggle(isOn: $settings.autoHideTitleBars) {
                    Text("Auto-hide title bars")
                    Text("Show a note's title bar only when the pointer reaches its top edge.")
                }
                Toggle(isOn: $settings.autoPairs) {
                    Text("Smart quotes and brackets")
                    Text("Brackets, quotes and backticks close themselves as you type.")
                }
                Toggle("Disable spell checking", isOn: $settings.disableSpellcheck)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func familyPicker(_ title: String, _ options: [String],
                              _ keyPath: ReferenceWritableKeyPath<Settings, String?>, systemName: String) -> some View {
        let selection = Binding<String>(
            get: { settings[keyPath: keyPath] ?? "" },
            set: { settings[keyPath: keyPath] = $0.isEmpty ? nil : $0 })
        let current = settings[keyPath: keyPath]
        // A family that has since been uninstalled still shows as chosen.
        let list = current.map { options.contains($0) ? options : [$0] + options } ?? options
        return Picker(title, selection: selection) {
            Text(systemName).tag("")
            Divider()
            ForEach(list, id: \.self) { Text($0).tag($0) }
        }
    }
}
