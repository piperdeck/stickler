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
        // Mission Control and Spaces only manage normal-level windows by default, so a floating
        // one (pinned, or the window in use) would vanish from Mission Control. Opt it back in.
        if !window.collectionBehavior.contains(.managed) { window.collectionBehavior.insert(.managed) }
    }

    /// Ordinary document-style windows: notes, the archive, Settings. Menus, panels and
    /// other system windows keep their own levels.
    @MainActor static func manages(_ window: NSWindow) -> Bool {
        if window.windowController is NoteWindowController { return true }
        return !(window is NSPanel) && window.styleMask.contains(.titled)
            && (window.level == .normal || window.level == .floating)
    }
}

/// ⌘` and ⇧⌘`: move to the next or previous window.
///
/// AppKit's own cycling follows the windows' front-to-back order, which `WindowLevels` changes
/// whenever focus moves (the window in use floats), so it would bounce between two windows.
/// Stickler cycles in a fixed order instead, the order the windows were first shown in.
enum WindowCycle {
    /// The window after `current` in `windows` (or before it, `reversed`), wrapping round.
    static func next<W: AnyObject>(after current: W?, in windows: [W], reversed: Bool = false) -> W? {
        guard !windows.isEmpty else { return nil }
        guard let current, let index = windows.firstIndex(where: { $0 === current }) else {
            return reversed ? windows.last : windows.first
        }
        let step = reversed ? windows.count - 1 : 1
        return windows[(index + step) % windows.count]
    }

    /// Notes, the archive and Settings, if they're on screen.
    @MainActor static var candidates: [NSWindow] {
        NSApp.windows
            .filter { $0.isVisible && !$0.isMiniaturized && $0.canBecomeKey && WindowLevels.manages($0) }
            .sorted { $0.windowNumber < $1.windowNumber }
    }

    @MainActor static func advance(reversed: Bool) {
        guard let target = next(after: NSApp.keyWindow, in: candidates, reversed: reversed),
              target !== NSApp.keyWindow else { return }
        target.makeKeyAndOrderFront(nil)
    }
}
