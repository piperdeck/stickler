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
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show() {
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
