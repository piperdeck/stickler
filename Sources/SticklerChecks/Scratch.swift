import AppKit
@testable import SticklerKit

/// TEMPORARY experiments. Not committed.
@MainActor
enum Scratch {
    static func wait(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    static func mouse(_ type: NSEvent.EventType, _ p: NSPoint, _ window: NSWindow, clicks: Int = 0) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: type == .leftMouseDown ? 1 : 0)!
    }

    static func cursorName() -> String {
        let c = NSCursor.current
        if c == NSCursor.iBeam { return "iBeam" }
        if c == NSCursor.arrow { return "arrow" }
        if c == NSCursor.pointingHand { return "hand" }
        return "other(\(c))"
    }

    static func shot(_ w: NSWindow, _ path: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", String(w.windowNumber), path]
        try? task.run()
        task.waitUntilExit()
    }

    static func time(_ label: String, _ body: () -> Void) {
        let t0 = CFAbsoluteTimeGetCurrent()
        body()
        let t1 = CFAbsoluteTimeGetCurrent()
        print(String(format: "  %-44@ %7.2f ms", label as NSString, (t1 - t0) * 1000))
    }

    static func run(_ args: [String]) {
        let which = args.first ?? ""
        let out = args.count > 1 ? args[1] : NSTemporaryDirectory()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-scratch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        NSApp.setActivationPolicy(.accessory); wait(0.3)
        let notes = NotesController(store: NoteStore(directory: dir))
        notes.store.load()
        let c = notes.newNote()
        let w = c.window!
        let v = c.textView
        var text = "Title line\n"
        for i in 0..<8 { text += (i % 3 == 0 ? "[x] " : "[ ] ") + "item number \(i) with some words\n" }
        text += "plain one\nplain two\nplain three\n• bullet a\n\t• bullet b\nlast"
        v.insertPasted(NSMutableAttributedString(string: text))
        wait(0.6)
        print("active:", NSApp.isActive, "key:", w.isKeyWindow, "frame:", w.frame)
        switch which {
        case "cursor":
            for area in v.trackingAreas { print("textview tracking area:", area.rect, String(area.options.rawValue, radix: 16), "owner:", type(of: area.owner as AnyObject)) }
            print("acceptsMouseMoved:", w.acceptsMouseMovedEvents)
            let inside = NSPoint(x: w.frame.width / 2, y: 60)
            w.sendEvent(mouse(.mouseMoved, inside, w)); print("moved inside text  ->", cursorName())
            NSCursor.arrow.set()
            let titlebar = NSPoint(x: w.frame.width / 2, y: w.frame.height - 8)
            w.sendEvent(mouse(.mouseMoved, titlebar, w)); print("moved in title bar ->", cursorName())
            NSCursor.arrow.set()
            let outside = NSPoint(x: -200, y: -150)
            w.sendEvent(mouse(.mouseMoved, outside, w)); print("moved outside win  ->", cursorName())
        case "delete":
            let ns = v.string as NSString
            func at(_ needle: String, end: Bool = false) -> Int { let r = ns.range(of: needle); return end ? NSMaxRange(r) : r.location }
            func cmd(_ sel: Selector) { v.doCommand(by: sel); w.displayIfNeeded() }
            let fwd = #selector(NSResponder.deleteForward(_:)), back = #selector(NSResponder.deleteBackward(_:))
            v.setSelectedRange(NSRange(location: at("item number 2"), length: 0))
            time("fwd mid checklist line (char)") { cmd(fwd) }
            time("fwd mid checklist line (char) again") { cmd(fwd) }
            v.setSelectedRange(NSRange(location: at("item number 3 with some words", end: true), length: 0))
            time("fwd at end of item (join next item)") { cmd(fwd) }
            v.setSelectedRange(NSRange(location: (v.string as NSString).range(of: "plain one").upperBound, length: 0))
            time("fwd at end of plain line (join)") { cmd(fwd) }
            let para = (v.string as NSString).paragraphRange(for: NSRange(location: (v.string as NSString).range(of: "item number 5").location, length: 0))
            v.setSelectedRange(para)
            time("fwd with whole checklist line selected") { cmd(fwd) }
            let para2 = (v.string as NSString).paragraphRange(for: NSRange(location: (v.string as NSString).range(of: "item number 6").location, length: 0))
            v.setSelectedRange(para2)
            time("back with whole checklist line selected") { cmd(back) }
            v.setSelectedRange(NSRange(location: (v.string as NSString).range(of: "item number 7").location + 4, length: 0))
            time("back mid checklist line (char)") { cmd(back) }
            // Hold-style: delete a whole line char by char forward.
            let start = (v.string as NSString).range(of: "item number 1").location
            v.setSelectedRange(NSRange(location: start, length: 0))
            time("fwd x30 (hold through a line and joins)") { for _ in 0..<30 { cmd(fwd) } }
            print(v.string.replacingOccurrences(of: "\n", with: "⏎"))
        case "select":
            v.setSelectedRange(NSRange(location: 0, length: (v.string as NSString).length))
            w.displayIfNeeded()
            wait(0.5)
            shot(w, out + "/select-live.png")
            if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/select-offscreen.png"))
            }
            print("selectedTextAttributes:", v.selectedTextAttributes)
        case "cursor2":
            print("cursorRectsEnabled:", w.areCursorRectsEnabled, "textview bounds:", v.bounds, "visible:", v.visibleRect)
            let inside = NSPoint(x: w.frame.width / 2, y: 60)
            w.sendEvent(mouse(.mouseMoved, inside, w)); print("moved inside text        ->", cursorName())
            w.sendEvent(mouse(.mouseMoved, NSPoint(x: w.frame.width / 2, y: w.frame.height - 8), w)); print("then title bar (no reset) ->", cursorName())
            w.sendEvent(mouse(.mouseMoved, inside, w))
            w.sendEvent(mouse(.mouseMoved, NSPoint(x: -200, y: 60), w)); print("then left of window      ->", cursorName())
            NSCursor.arrow.set()
            w.sendEvent(mouse(.mouseMoved, NSPoint(x: w.frame.width / 2, y: -120), w)); print("below window (doc extends)->", cursorName())
            NSCursor.arrow.set()
            w.sendEvent(mouse(.mouseMoved, NSPoint(x: w.frame.width + 150, y: 60), w)); print("right of window          ->", cursorName())
            // Over a checkbox, then straight out of the window to the left.
            NSCursor.arrow.set()
            v.layoutManager!.ensureLayout(for: v.textContainer!)
            let box = v.noteLayoutManager.markerRect(forCharacterAt: 11)!
            let inView = NSPoint(x: box.midX + v.textContainerOrigin.x, y: box.midY + v.textContainerOrigin.y)
            let inWindow = v.convert(inView, to: nil)
            w.sendEvent(mouse(.mouseMoved, inWindow, w)); print("over checkbox            ->", cursorName())
            NSCursor.arrow.set()   // what AppKit does when the pointer leaves the text view's cursor rect
            w.sendEvent(mouse(.mouseMoved, NSPoint(x: -80, y: inWindow.y), w)); print("then left of the window  ->", cursorName())
        case "lag":
            try? "\(w.windowNumber)".write(toFile: out + "/winid", atomically: true, encoding: .utf8)
            wait(2.5)
            func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags) {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                             isARepeat: false, keyCode: code)!
                    NSApp.sendEvent(e)
                }
            }
            func fwd() { key(117, "\u{F728}", [.function]) }
            func back() { key(51, "\u{7F}", []) }
            func loc(_ needle: String, end: Bool = false) -> Int { let r = (v.string as NSString).range(of: needle); return end ? NSMaxRange(r) : r.location }
            func para(_ needle: String) -> NSRange { (v.string as NSString).paragraphRange(for: NSRange(location: loc(needle), length: 0)) }
            let steps: [(String, () -> Void)] = [
                ("fwd-mid-char", { v.setSelectedRange(NSRange(location: loc("item number 1"), length: 0)); wait(0.3); fwd() }),
                ("fwd-join-item", { v.setSelectedRange(NSRange(location: loc("item number 2 with some words", end: true), length: 0)); wait(0.3); fwd() }),
                ("fwd-selected-line", { v.setSelectedRange(para("item number 4")); wait(0.3); fwd() }),
                ("back-selected-line", { v.setSelectedRange(para("item number 5")); wait(0.3); back() }),
                ("fwd-empty-line-content", { v.setSelectedRange(NSRange(location: loc("plain two"), length: 9)); wait(0.3); fwd(); wait(0.3); fwd() }),
                ("fwd-plain-selected-line", { v.setSelectedRange(para("plain three")); wait(0.3); fwd() }),
            ]
            for (i, (name, body)) in steps.enumerated() {
                let before = v.string
                let t0 = CFAbsoluteTimeGetCurrent()
                body()
                let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000
                let changed = v.string != before
                wait(0.03)
                try? "\(name)".write(toFile: out + "/step-\(i)", atomically: true, encoding: .utf8)
                print("step \(i) \(name): changed=\(changed) took \(Int(dt))ms (incl. 300ms settle per press)")
                wait(2.6)
            }
            try? "done".write(toFile: out + "/done", atomically: true, encoding: .utf8)
        case "keytime":
            if args.contains("menu") { NSApp.mainMenu = MainMenu.build(); wait(0.5) }
            func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags) {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                             isARepeat: false, keyCode: code)!
                    NSApp.sendEvent(e)
                }
                w.displayIfNeeded()
            }
            v.setSelectedRange(NSRange(location: 30, length: 0))
            for round in 0..<3 {
                print("round \(round)")
                time("backspace") { key(51, "\u{7F}", []) }
                time("fn-delete (forward)") { key(117, "\u{F728}", [.function]) }
                time("left arrow") { key(123, "\u{F702}", [.function, .numericPad]) }
                time("letter a") { key(0, "a", []) }
                wait(0.3)
            }
            print(v.string.prefix(60).replacingOccurrences(of: "\n", with: "⏎"))
        case "realkey":
            if args.contains("activate") { NSApp.setActivationPolicy(.regular); NSApp.activate(); w.makeKeyAndOrderFront(nil); wait(1.0) }
            if args.contains("menu") { NSApp.mainMenu = MainMenu.build() }
            print("active:", NSApp.isActive, "key:", w.isKeyWindow)
            let pid = ProcessInfo.processInfo.processIdentifier
            func post(_ code: CGKeyCode, _ flags: CGEventFlags) -> Double {
                let before = v.string
                let t0 = CFAbsoluteTimeGetCurrent()
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
                    e.flags = flags
                    e.postToPid(pid)
                }
                while v.string == before && CFAbsoluteTimeGetCurrent() - t0 < 3 { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
                return (CFAbsoluteTimeGetCurrent() - t0) * 1000
            }
            v.setSelectedRange(NSRange(location: 30, length: 0))
            for round in 0..<3 {
                print(String(format: "round %d  backspace %6.1f  fn-delete %6.1f  letter %6.1f  fn-delete(no fn flag) %6.1f ms", round,
                             post(51, []), post(117, [.maskSecondaryFn]), post(0, []), post(117, [])))
                wait(0.2)
            }
        case "archive":
            func archived(_ text: String, size: Double, minutesAgo: Double) {
                var n = Note(text: text)
                n.text = text; n.fontSize = size; n.archivedAt = Date().addingTimeInterval(-minutesAgo * 60)
                notes.store.save(n)
            }
            if args.count > 2 {
                let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
                for f in try! FileManager.default.contentsOfDirectory(atPath: args[2]) {
                    notes.store.save(try! dec.decode(Note.self, from: Data(contentsOf: URL(fileURLWithPath: args[2] + "/" + f))))
                }
            } else {
            archived("Short note\nline two\nline three", size: 16, minutesAgo: 1)
            archived((1...20).map { "long note line \($0)" }.joined(separator: "\n"), size: 14, minutesAgo: 2)
            }
            notes.showAllNotes(); wait(0.8)
            let aw = NSApp.windows.first { $0.title == "All Notes" }!
            notes.allNotes?.setSection(.archive); wait(0.6)
            if args.contains("small") { aw.setContentSize(NSSize(width: 700, height: 360)) }
            shot(aw, out + "/archive.png")
        case "allnotes":
            c.window?.close()
            let now = Date()
            let samples: [(String, NoteColor, Bool, Double)] = [
                ("# Groceries #home\n• eggs\n• flour\n• oat milk\n[ ] call the bakery", .yellow, true, 1),
                ("Trip to Lisbon #travel\nFlights booked for March. Hotel near Alfama.\n[x] passport\n[ ] adapters", .mint, false, 5),
                ("Book list #reading #home\n• The Overstory\n• Piranesi\n• Klara and the Sun", .blossom, false, 30),
                ("Standup notes #work\nShipped the export pipeline. Next: All Notes window.", .fog, true, 90),
                ("Wifi password\nguest network: lakehouse-2024", .peach, false, 600),
                ("Ideas\n## Garden #garden\nTomatoes along the south fence\n## Kitchen\nNew shelf", .sage, false, 3000),
                ("#home#work#urgent\nPay the electricity bill before Friday, and ask about the new tariff. The old one ends this month and the letter said something about smart meters too.", .coral, false, 4000),
            ]
            for (text, color, starred, minutes) in samples {
                notes.store.save(Note(text: text, color: color, modifiedAt: now.addingTimeInterval(-minutes * 60), isOpen: false, starred: starred))
            }
            TagColors.set(.green, for: "home"); TagColors.set(.orange, for: "urgent")
            defer { TagColors.set(nil, for: "home"); TagColors.set(nil, for: "urgent") }
            if let appearance = args.dropFirst(2).first, appearance == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua) }
            notes.showAllNotes(); wait(1.0)
            let aw = NSApp.windows.first { $0.title == "All Notes" }!
            aw.setContentSize(NSSize(width: 960, height: 620)); wait(0.5)
            notes.allNotes?.setLayout(.grid); wait(0.6)
            shot(aw, out + "/allnotes-grid.png")
            notes.allNotes?.setLayout(.list); wait(0.6)
            shot(aw, out + "/allnotes-list.png")
            notes.allNotes?.selectTag("home"); wait(0.6)
            shot(aw, out + "/allnotes-tag.png")
            notes.allNotes?.selectTag(nil)
            notes.allNotes?.setSection(.trash); wait(0.6)
            shot(aw, out + "/allnotes-trash.png")
            notes.allNotes?.setSection(.active)
            notes.allNotes?.setLayout(.grid)
        case "redraw":
            NSApp.mainMenu = MainMenu.build()
            func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags) {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                                     isARepeat: false, keyCode: code)!)
                }
            }
            func loc(_ needle: String, end: Bool = false) -> Int { let r = (v.string as NSString).range(of: needle); return end ? NSMaxRange(r) : r.location }
            func para(_ needle: String) -> NSRange { (v.string as NSString).paragraphRange(for: NSRange(location: loc(needle), length: 0)) }
            let steps: [(String, () -> Void)] = [
                ("join-items", { v.setSelectedRange(NSRange(location: loc("item number 2 with some words", end: true), length: 0)) }),
                ("selected-item-line", { v.setSelectedRange(para("item number 4")) }),
                ("join-plain", { v.setSelectedRange(NSRange(location: loc("plain one", end: true), length: 0)) }),
                ("selected-plain-line", { v.setSelectedRange(para("plain three")) }),
                ("mid-char", { v.setSelectedRange(NSRange(location: loc("item number 6"), length: 0)) }),
            ]
            for (name, setup) in steps {
                setup(); wait(0.4)
                key(117, "\u{F728}", [.function])
                wait(0.02)
                shot(w, out + "/\(name)-a.png")
                wait(1.2)
                shot(w, out + "/\(name)-b.png")
            }
        default:
            print("unknown experiment")
        }
    }
}
