import AppKit

// MARK: - Crop geometry

/// The arithmetic of cropping. Crops are rects in the unit square measured from the image's
/// top-left corner; on screen, everything is in the (flipped) text view's coordinates.
enum ImageCrop {
    /// The whole, unit-square crop.
    static let whole = NSRect(x: 0, y: 0, width: 1, height: 1)
    /// The smallest a crop can be dragged to, in points on screen.
    static let minSize: CGFloat = 12

    /// Where the whole image is drawn while it's being cropped: at the scale it's shown at, placed
    /// so that its shown part `crop` stays exactly where the image is now (`shown`).
    static func fullRect(shown: NSRect, crop: NSRect?) -> NSRect {
        let c = crop ?? whole
        let width = shown.width / c.width, height = shown.height / c.height
        return NSRect(x: shown.minX - c.minX * width, y: shown.minY - c.minY * height, width: width, height: height)
    }

    /// Where `crop` of an image drawn in `full` is.
    static func rect(of crop: NSRect, in full: NSRect) -> NSRect {
        NSRect(x: full.minX + crop.minX * full.width, y: full.minY + crop.minY * full.height,
               width: crop.width * full.width, height: crop.height * full.height)
    }

    /// `crop` after dragging its `edge` (or corner) by `delta` points, kept inside the image and
    /// no smaller than `minSize`.
    static func dragged(_ crop: NSRect, edge: ImageEdge, by delta: NSPoint, in full: NSRect) -> NSRect {
        guard full.width > 0, full.height > 0 else { return crop }
        let dx = delta.x / full.width, dy = delta.y / full.height
        let minW = min(minSize / full.width, crop.width), minH = min(minSize / full.height, crop.height)
        var minX = crop.minX, maxX = crop.maxX, minY = crop.minY, maxY = crop.maxY
        switch edge.horizontal {
        case -1: minX = min(max(0, minX + dx), maxX - minW)
        case 1: maxX = max(min(1, maxX + dx), minX + minW)
        default: break
        }
        switch edge.vertical {
        case -1: minY = min(max(0, minY + dy), maxY - minH)
        case 1: maxY = max(min(1, maxY + dy), minY + minH)
        default: break
        }
        return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// `crop` moved by `delta` points, kept inside the image.
    static func panned(_ crop: NSRect, by delta: NSPoint, in full: NSRect) -> NSRect {
        guard full.width > 0, full.height > 0 else { return crop }
        var r = crop
        r.origin.x = min(max(0, crop.minX + delta.x / full.width), 1 - crop.width)
        r.origin.y = min(max(0, crop.minY + delta.y / full.height), 1 - crop.height)
        return r
    }
}

// MARK: - Crop mode

/// An image being cropped. Its crop only changes in the note when cropping finishes.
final class ImageCropSession {
    let attachment: ImageAttachment
    /// The crop when cropping began, which places the whole image on screen.
    let start: NSRect
    /// The crop as it's being dragged. The note lays the image out with it as it changes.
    var crop: NSRect {
        didSet { if crop != oldValue { onChange?() } }
    }
    /// How wide the whole image is shown, which stays the same while cropping.
    var fullWidth: CGFloat = 0
    var onChange: (() -> Void)?
    /// A ⌘-drag, which crops just while the mouse is down and has no Done button.
    let isQuick: Bool
    let overlay: ImageCropOverlay
    /// Set while an edge or the crop is being dragged.
    var isDragging = false

    init(attachment: ImageAttachment, isQuick: Bool, overlay: ImageCropOverlay) {
        self.attachment = attachment
        start = attachment.block.crop ?? ImageCrop.whole
        crop = start
        self.isQuick = isQuick
        self.overlay = overlay
    }
}

extension NoteTextView {
    /// Context menu: enters crop mode for the image.
    @objc func cropImage(_ sender: Any?) {
        guard let (index, attachment) = imageIndex(sender) else { return }
        beginCrop(attachment, at: index, quick: false)
    }

    /// Context menu: shows the whole image again, at the same scale.
    @objc func removeImageCrop(_ sender: Any?) {
        guard let (index, attachment) = imageIndex(sender), let crop = attachment.block.crop else { return }
        endCrop(commit: false)
        updateImage(at: index, actionName: "Remove Crop") { block in
            if let width = block.maxWidth { block.maxWidth = (width / crop.width).rounded() }
            block.crop = nil
        }
    }

    /// Starts cropping the image `attachment` at `index`: the whole image shows, faded around the
    /// part that's kept, over a faded note.
    @discardableResult
    func beginCrop(_ attachment: ImageAttachment, at index: Int, quick: Bool) -> ImageCropSession? {
        guard isEditable, attachment.block.image != nil else { return nil }
        endCrop(commit: true)
        let overlay = ImageCropOverlay(textView: self, isQuick: quick)
        let session = ImageCropSession(attachment: attachment, isQuick: quick, overlay: overlay)
        cropSession = session
        setSelectedRange(NSRange(location: index, length: 1))
        attachment.block.isBeingCropped = true
        // The image keeps its scale while it's cropped, and the note lays it out as it'll be.
        if let container = textContainer { noteLayoutManager.ensureLayout(for: container) }
        let shown = attachment.block.imageRect(inCell: rect(forCharacterAt: index))
        session.fullWidth = shown.width / session.start.width
        session.onChange = { [weak self, weak session] in
            guard let self, let session else { return }
            self.previewCrop(of: session)
        }
        previewCrop(of: session)
        overlay.frame = bounds
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        // Menu commands skip the note's text while cropping, so nothing edits it underneath.
        overlay.nextResponder = window
        overlay.refresh()
        if !quick {
            window?.makeFirstResponder(overlay)
            if let frames = cropFrames() { scrollToVisible(frames.crop.union(overlay.doneButton.frame).insetBy(dx: -8, dy: -8)) }
        }
        return session
    }

    /// Lays the image out as it'll be with the session's crop, at the scale it's shown at.
    func previewCrop(of session: ImageCropSession) {
        session.attachment.block.cropPreview = (session.crop, session.fullWidth * session.crop.width)
        guard let index = location(of: session.attachment) else { return }
        relayoutImage(at: index)
        session.overlay.refresh()
    }

    /// The whole image and the crop within it, on screen, while cropping. The crop is where the
    /// note lays the cropped image out, and the whole image is placed around it.
    func cropFrames() -> (full: NSRect, crop: NSRect)? {
        guard let session = cropSession, let index = location(of: session.attachment) else { return nil }
        if let container = textContainer { noteLayoutManager.ensureLayout(for: container) }
        let shown = session.attachment.block.imageRect(inCell: rect(forCharacterAt: index))
        let full = ImageCrop.fullRect(shown: shown, crop: session.crop)
        return (full, shown)
    }

    /// Leaves crop mode, applying the crop as one undoable change (or not, with `commit` false).
    /// The image keeps its scale, so it's shown just as it looked while cropping.
    func endCrop(commit: Bool) {
        guard let session = cropSession else { return }
        let frames = cropFrames()
        cropSession = nil
        let block = session.attachment.block
        block.isBeingCropped = false
        block.cropPreview = nil
        session.onChange = nil
        let overlayHadKeyboard = window?.firstResponder === session.overlay
        session.overlay.close()
        if overlayHadKeyboard { window?.makeFirstResponder(self) }
        guard let index = location(of: session.attachment) else { return needsDisplay = true }
        let crop = ImageBlock.normalized(session.crop)
        guard commit, crop != block.crop else {
            setSelectedRange(NSRange(location: index, length: 1))
            relayoutImage(at: index)
            return
        }
        updateImage(at: index, actionName: "Crop Image") { block in
            block.crop = crop
            if block.maxWidth != nil, let frames {
                block.maxWidth = max(ImageBlock.minWidth, frames.crop.width.rounded())
            }
        }
    }

    /// ⌘-dragging an image's edge crops it just while the mouse is down.
    func quickCrop(_ hit: ImageHit, edge: ImageEdge, from event: NSEvent) {
        guard beginCrop(hit.attachment, at: hit.index, quick: true) != nil else { return }
        trackCropDrag(edge: edge, from: event)
        endCrop(commit: true)
    }

    /// Follows the mouse until it's released, dragging the crop's `edge`, or moving the whole
    /// crop across the image when `edge` is nil. Returns whether it moved.
    @discardableResult
    func trackCropDrag(edge: ImageEdge?, from event: NSEvent) -> Bool {
        guard let window, let session = cropSession, let frames = cropFrames() else { return false }
        let origin = convert(event.locationInWindow, from: nil)
        let start = session.crop
        var moved = false
        (edge?.cursor ?? .closedHand).set()
        defer {
            session.isDragging = false
            session.overlay.refresh()
        }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            let p = convert(next.locationInWindow, from: nil)
            let delta = NSPoint(x: p.x - origin.x, y: p.y - origin.y)
            guard moved || abs(delta.x) > 1 || abs(delta.y) > 1 else { continue }
            moved = true
            session.isDragging = true
            // The crop stays where the note puts it, so moving it drags the image along under it.
            session.crop = edge.map { ImageCrop.dragged(start, edge: $0, by: delta, in: frames.full) }
                ?? ImageCrop.panned(start, by: NSPoint(x: -delta.x, y: -delta.y), in: frames.full)
            autoscroll(with: next)
            window.displayIfNeeded()
        }
        return moved
    }
}

// MARK: - Overlay

/// Laid over the whole note while an image is being cropped: fades the note, and draws the
/// whole image faded around the part that's kept, with handles on the crop's edges.
final class ImageCropOverlay: NSView {
    weak var textView: NoteTextView?
    let isQuick: Bool
    let doneButton = NSButton(title: "Done", target: nil, action: nil)
    private var hoverArea: NSTrackingArea?
    /// Shows the parts of the whole image that reach past the note's window.
    private var outside: ImageCropOutsideWindow?
    private var observers: [NSObjectProtocol] = []

    init(textView: NoteTextView, isQuick: Bool) {
        self.textView = textView
        self.isQuick = isQuick
        super.init(frame: textView.bounds)
        doneButton.bezelStyle = .push
        doneButton.keyEquivalent = "\r"
        doneButton.target = self
        doneButton.action = #selector(done(_:))
        doneButton.sizeToFit()
        doneButton.isHidden = isQuick
        if !isQuick { addSubview(doneButton) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        outside?.orderOut(nil)
    }

    override var isFlipped: Bool { true }

    /// Redraws, after the crop changes or the note scrolls or resizes.
    func refresh() {
        needsDisplay = true
        updateDoneButton()
        updateOutside()
    }

    /// Takes the overlay, and what it shows outside the window, away.
    func close() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let outside {
            outside.parent?.removeChildWindow(outside)
            outside.orderOut(nil)
        }
        outside = nil
        removeFromSuperview()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard window != nil, let clip = textView?.enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    /// The whole image is drawn past the note's edges by a borderless window above it that
    /// mouse clicks pass through; inside the note, the overlay draws it.
    private func updateOutside() {
        guard let textView, let window, window.isVisible, let session, let image = session.attachment.block.image,
              let frames = textView.cropFrames() else {
            outside?.orderOut(nil)
            return
        }
        let inNote = textView.convert(textView.visibleRect, to: nil)
        let full = window.convertToScreen(textView.convert(frames.full, to: nil))
        let visible = window.convertToScreen(inNote)
        var area = full.insetBy(dx: -1, dy: -1)
        if let screen = window.screen?.frame { area = area.intersection(screen) }
        guard !area.isEmpty, !visible.contains(full) else {
            outside?.orderOut(nil)
            return
        }
        let panel = outside ?? ImageCropOutsideWindow()
        outside = panel
        panel.show(image: image, background: session.attachment.block.background?.color, full: full, hole: visible, frame: area)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    override var acceptsFirstResponder: Bool { !isQuick }

    /// A ⌘-drag is tracked by the note itself; the overlay only draws.
    override func hitTest(_ point: NSPoint) -> NSView? { isQuick ? nil : super.hitTest(point) }

    private var session: ImageCropSession? {
        guard let session = textView?.cropSession, session.overlay === self else { return nil }
        return session
    }

    // MARK: Done button

    /// Puts the Done button just below the crop's bottom-right corner, inside the note.
    func updateDoneButton() {
        guard !isQuick, let frames = textView?.cropFrames() else { return }
        let size = doneButton.frame.size
        var origin = NSPoint(x: frames.crop.maxX - size.width, y: frames.crop.maxY + 10)
        origin.x = min(max(origin.x, bounds.minX + 8), bounds.maxX - size.width - 8)
        origin.y = min(max(origin.y, bounds.minY + 4), bounds.maxY - size.height - 4)
        doneButton.setFrameOrigin(origin)
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        refresh()
    }

    @objc func done(_ sender: Any?) { textView?.endCrop(commit: true) }

    // MARK: Keys and commands

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: textView?.endCrop(commit: true)  // Return, Enter
        case 53: textView?.endCrop(commit: false)  // Escape
        default: break  // Typing waits until cropping is done.
        }
    }

    override func cancelOperation(_ sender: Any?) { textView?.endCrop(commit: false) }

    /// Undo while cropping puts the crop back as it was.
    @objc func undo(_ sender: Any?) { textView?.endCrop(commit: false) }
    @objc func redo(_ sender: Any?) {}

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let textView, let frames = textView.cropFrames() else { return }
        let p = convert(event.locationInWindow, from: nil)
        if let edge = ImageEdge.at(p, of: frames.crop, tolerance: 7) {
            textView.trackCropDrag(edge: edge, from: event)
        } else if frames.crop.contains(p) {
            if event.clickCount == 2 { return textView.endCrop(commit: true) }
            textView.trackCropDrag(edge: nil, from: event)
        } else {
            // Clicking anywhere else is done.
            textView.endCrop(commit: true)
            return
        }
        updateCursor(at: convert(NSEvent.mouseLocation(in: window), from: nil))
    }

    override func rightMouseDown(with event: NSEvent) {}
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        guard !isQuick else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(at: convert(event.locationInWindow, from: nil)) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(at: convert(event.locationInWindow, from: nil)) }

    private func updateCursor(at point: NSPoint) {
        guard let frames = textView?.cropFrames() else { return NSCursor.arrow.set() }
        if doneButton.frame.contains(point) {
            NSCursor.arrow.set()
        } else if let edge = ImageEdge.at(point, of: frames.crop, tolerance: 7) {
            edge.cursor.set()
        } else if frames.crop.contains(point) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let textView, let session, let frames = textView.cropFrames(),
              let image = session.attachment.block.image else { return }
        let block = session.attachment.block
        let context = NSGraphicsContext.current?.cgContext
        let hints: [NSImageRep.HintKey: Any] = [.interpolation: NSImageInterpolation.high.rawValue]

        // The note fades back, so the whole image shows over it.
        textView.palette.paper.withAlphaComponent(0.72).setFill()
        dirtyRect.fill(using: .sourceOver)

        // The whole image, faded.
        context?.saveGState()
        context?.setAlpha(0.38)
        context?.beginTransparencyLayer(auxiliaryInfo: nil)
        block.background?.color.setFill()
        if block.background != nil { frames.full.fill() }
        image.draw(in: frames.full, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: hints)
        context?.endTransparencyLayer()
        context?.restoreGState()

        // The part that's kept, as it will look.
        let crop = frames.crop
        NSGraphicsContext.saveGraphicsState()
        ImageCell.shadow.set()
        if let background = block.background {
            background.color.setFill()
            crop.fill()
            NSShadow().set()
        }
        image.draw(in: crop, from: block.sourceRect(for: session.crop), operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: hints)
        NSGraphicsContext.restoreGraphicsState()

        drawFrame(around: crop, guides: session.isDragging)
    }

    /// The crop's border and handles, white with a soft shadow so they show on any image.
    private func drawFrame(around crop: NSRect, guides: Bool) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = .zero
        shadow.set()
        NSColor.white.setStroke()
        NSColor.white.setFill()

        if guides {
            // Thirds, while dragging.
            let lines = NSBezierPath()
            for i in 1...2 {
                let x = (crop.minX + crop.width * CGFloat(i) / 3).rounded() + 0.5
                let y = (crop.minY + crop.height * CGFloat(i) / 3).rounded() + 0.5
                lines.move(to: NSPoint(x: x, y: crop.minY))
                lines.line(to: NSPoint(x: x, y: crop.maxY))
                lines.move(to: NSPoint(x: crop.minX, y: y))
                lines.line(to: NSPoint(x: crop.maxX, y: y))
            }
            lines.lineWidth = 0.5
            NSColor.white.withAlphaComponent(0.7).setStroke()
            lines.stroke()
            NSColor.white.setStroke()
        }

        let border = NSBezierPath(rect: crop.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        border.stroke()

        // Corner brackets, and bars at the middle of each edge when there's room.
        let thickness: CGFloat = 3
        let arm = min(16, crop.width / 2, crop.height / 2)
        let outer = crop.insetBy(dx: -thickness, dy: -thickness)
        let handles = NSBezierPath()
        for (x, dx) in [(outer.minX, CGFloat(1)), (outer.maxX, -1)] {
            for (y, dy) in [(outer.minY, CGFloat(1)), (outer.maxY, -1)] {
                handles.append(NSBezierPath(rect: NSRect(x: dx > 0 ? x : x - arm - thickness, y: dy > 0 ? y : y - thickness,
                                                         width: arm + thickness, height: thickness)))
                handles.append(NSBezierPath(rect: NSRect(x: dx > 0 ? x : x - thickness, y: dy > 0 ? y : y - arm - thickness,
                                                         width: thickness, height: arm + thickness)))
            }
        }
        let bar: CGFloat = 18
        if crop.width > 2 * arm + bar + 8 {
            handles.append(NSBezierPath(rect: NSRect(x: crop.midX - bar / 2, y: outer.minY, width: bar, height: thickness)))
            handles.append(NSBezierPath(rect: NSRect(x: crop.midX - bar / 2, y: crop.maxY, width: bar, height: thickness)))
        }
        if crop.height > 2 * arm + bar + 8 {
            handles.append(NSBezierPath(rect: NSRect(x: outer.minX, y: crop.midY - bar / 2, width: thickness, height: bar)))
            handles.append(NSBezierPath(rect: NSRect(x: crop.maxX, y: crop.midY - bar / 2, width: thickness, height: bar)))
        }
        handles.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - Outside the note

/// A borderless, see-through window that shows the faded whole image where it reaches past the
/// note's window, leaving a hole where the note shows it.
final class ImageCropOutsideWindow: NSPanel {
    private let canvas = Canvas()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        contentView = canvas
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Shows `image` filling `full`, outside `hole`; all in screen coordinates.
    func show(image: NSImage, background: NSColor?, full: NSRect, hole: NSRect, frame: NSRect) {
        setFrame(frame, display: false)
        canvas.image = image
        canvas.background = background
        canvas.full = full.offsetBy(dx: -frame.minX, dy: -frame.minY)
        canvas.hole = hole.offsetBy(dx: -frame.minX, dy: -frame.minY)
        canvas.needsDisplay = true
    }

    private final class Canvas: NSView {
        var image: NSImage?
        var background: NSColor?
        var full = NSRect.zero
        var hole = NSRect.zero

        override func draw(_ dirtyRect: NSRect) {
            guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
            context.saveGState()
            let clip = NSBezierPath(rect: bounds)
            clip.append(NSBezierPath(rect: hole))
            clip.windingRule = .evenOdd
            clip.addClip()
            context.setAlpha(0.38)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            if let background {
                background.setFill()
                full.fill()
            }
            image.draw(in: full, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                       hints: [.interpolation: NSImageInterpolation.high.rawValue])
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }
}

private extension NSEvent {
    /// The pointer's location in `window`'s coordinates.
    static func mouseLocation(in window: NSWindow?) -> NSPoint {
        window?.mouseLocationOutsideOfEventStream ?? .zero
    }
}
