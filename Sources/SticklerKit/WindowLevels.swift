import AppKit

/// Which of Stickler's windows float above other apps' windows.
///
/// Pinned notes always float. Lowering them while Stickler is active and raising them again when
/// it's left would let a click in another app put that app's window over a pinned note for a
/// frame, before Stickler hears it's been left, which shows as a flicker. Instead, while
/// Stickler is active the window being used floats too, so it still comes in front of pinned
/// notes.
enum WindowLevels {
    private static var observers: [NSObjectProtocol] = []

    /// Starts keeping levels up to date as windows gain and lose focus and the app is
    /// entered and left.
    static func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                                          NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
        observers = names.map { center.addObserver(forName: $0, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { updateAll() }
        } }
    }

    @MainActor static func updateAll() {
        for window in NSApp.windows { apply(to: window) }
    }

    @MainActor static func apply(to window: NSWindow?) {
        guard let window, manages(window) else { return }
        let pinned = (window.windowController as? NoteWindowController)?.isPinned ?? false
        let floats = pinned || (NSApp.isActive && window.isKeyWindow)
        let level: NSWindow.Level = floats ? .floating : .normal
        if window.level != level { window.level = level }
    }

    /// Ordinary document-style windows: notes, the archive, Settings. Menus, panels and
    /// other system windows keep their own levels.
    @MainActor private static func manages(_ window: NSWindow) -> Bool {
        if window.windowController is NoteWindowController { return true }
        return !(window is NSPanel) && window.styleMask.contains(.titled)
            && (window.level == .normal || window.level == .floating)
    }
}
