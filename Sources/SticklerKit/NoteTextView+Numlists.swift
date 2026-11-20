import AppKit

extension NoteTextView {
    // MARK: Working out the numbers

    /// Gives numbered markers that lack an item one, then works out every item's number and
    /// look, and how far in each succession's text starts. Runs after every edit, since an
    /// item's number depends on the lines above it.
    func refreshNumlists() {
        let length = ownedStorage.length
        guard length > 0 else { numlistItems = [:]; return }
        isRestyling = true
        ownedStorage.beginEditing()
        NumberedLists.attachMissing(in: ownedStorage)
        ownedStorage.endEditing()
        isRestyling = false

        let (options, blocks, ends) = NumberedLists.scan(ownedStorage)
        guard !blocks.isEmpty else { numlistItems = [:]; return }
        let items = NumberedLists.evaluate(ns, items: options, ends: ends)
        numlistItems = items

        let font = style.regular
        var slots: [Int: CGFloat] = [:]
        for (head, members) in NumberedLists.successions(items) {
            let m = NumlistCell.metrics(font: font, style: style, format: members[0].format)
            let widest = members.map { NumlistCell.boxWidth($0.label, m, format: $0.format) }.max() ?? 0
            slots[head] = NumlistCell.slotWidth(widestBox: widest, m)
        }

        var changed: [Int] = []
        var indents: [(NSRange, CGFloat)] = []
        for (location, block) in blocks {
            guard let item = items[location] else { continue }
            let slot = slots[item.head] ?? style.markerWidth
            if block.number != item.number || block.label != item.label || block.format != item.format || block.slotWidth != slot {
                block.number = item.number
                block.label = item.label
                block.format = item.format
                block.slotWidth = slot
                changed.append(location)
            }
            // Wrapped lines of the item's text line up with its first line.
            let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
            guard let current = ownedStorage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
            else { continue }
            let headIndent = CGFloat(item.indent) * style.indentWidth + slot + current.firstLineHeadIndent
            if abs(current.headIndent - headIndent) > 0.01 { indents.append((paragraph, headIndent)) }
        }
        if !indents.isEmpty {
            isRestyling = true
            ownedStorage.beginEditing()
            for (paragraph, headIndent) in indents {
                guard let current = ownedStorage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle,
                      let adjusted = current.mutableCopy() as? NSMutableParagraphStyle else { continue }
                adjusted.headIndent = headIndent
                ownedStorage.addAttribute(.paragraphStyle, value: adjusted, range: paragraph)
            }
            ownedStorage.endEditing()
            isRestyling = false
        }
        for location in changed {
            noteLayoutManager.invalidateLayout(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
            noteLayoutManager.invalidateDisplay(forCharacterRange: NSRange(location: location, length: 1))
        }
    }

    // MARK: Making items

    /// Replaces `range` (the text of an otherwise empty line) with a numbered item, keeping
    /// the line's indentation, and leaves the caret after it.
    func insertNumlist(replacing range: NSRange) {
        dismissedWidgetCompletion = nil
        hideCompletionMenu()
        let prefix = LineParser.parse(ns, paragraphContaining: range.location)
        let target = NSRange(location: prefix.contentStart, length: max(0, NSMaxRange(range) - prefix.contentStart))
        var attrs = attributesForInsertion(at: target)
        attrs[.stBold] = nil
        attrs[.stItalic] = nil
        let marker = NumlistAttachment.marker(for: NumlistBlock(), attributes: attrs)
        asSeparateUndoStep {
            guard shouldChangeText(in: target, replacementString: marker.string) else { return }
            ownedStorage.replaceCharacters(in: target, with: marker)
            didChangeText()
            undoManager?.setActionName("Numbered List")
        }
        setSelectedRange(NSRange(location: target.location + marker.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    @objc public func toggleNumberedList(_ sender: Any?) { toggleList(.numbered) }

    /// The edit that moves a line `delta` levels in or out. A numbered item is given a fresh
    /// item as it goes, so it counts and looks like its new level (or carries on from the list
    /// it joins); out from the top level, it stops being numbered.
    func indentEdit(_ prefix: LinePrefix, by delta: Int) -> (NSRange, String)? {
        let indent = prefix.indent + delta
        if prefix.marker == .numbered {
            if indent < 0 { return prefix.markerRange.map { ($0, "") } }
            guard indent <= LineParser.maxIndent else { return nil }
            return (NSRange(location: prefix.start, length: prefix.indent + 1), String(repeating: "\t", count: indent) + "\u{FFFC}")
        }
        if delta > 0, prefix.indent < LineParser.maxIndent {
            return (NSRange(location: prefix.start, length: 0), "\t")
        } else if delta < 0, prefix.indent > 0 {
            return (NSRange(location: prefix.start, length: 1), "")
        }
        return nil
    }

    // MARK: Options

    /// The numbered item whose label is under `point` (view coordinates), with the label's rect.
    func numlistLabel(at point: NSPoint) -> (index: Int, rect: NSRect)? {
        guard ownedStorage.length > 0, let container = textContainer else { return nil }
        let p = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = noteLayoutManager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < noteLayoutManager.numberOfGlyphs else { return nil }
        let index = noteLayoutManager.characterIndexForGlyph(at: glyph)
        guard index < ownedStorage.length, !noteLayoutManager.isFolded(index),
              let attachment = ownedStorage.attribute(.attachment, at: index, effectiveRange: nil) as? NumlistAttachment,
              let cell = attachment.attachmentCell as? NumlistCell,
              let box = numlistBox(at: index, cell: cell) else { return nil }
        return box.insetBy(dx: -3, dy: -3).contains(point) ? (index, box) : nil
    }

    /// The label's box of the numbered item at `index`, in view coordinates.
    private func numlistBox(at index: Int, cell: NumlistCell) -> NSRect? {
        let lm = noteLayoutManager
        let glyph = lm.glyphIndexForCharacter(at: index)
        guard glyph < lm.numberOfGlyphs else { return nil }
        let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard !line.isEmpty else { return nil }
        let location = lm.location(forGlyphAt: glyph)
        let size = lm.attachmentSize(forGlyphAt: glyph)
        let font = WidgetCell.font(at: index, in: lm)
        let baseline = line.minY + location.y
        let frame = NSRect(x: line.minX + location.x, y: baseline - font.descender - size.height, width: size.width, height: size.height)
        return cell.boxRect(inCell: frame, font: font, style: style)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// Shows the options of the numbered item at `index`.
    func showNumlistOptions(at index: Int, rect: NSRect) {
        guard let item = numlistItems[index] else { return }
        Self.presentNumlistOptions(self, item, rect) { [weak self] change in
            guard let self else { return }
            switch change {
            case .continues(let continues): self.setNumlistContinues(continues, at: index)
            case .format(let format): self.setNumlistFormat(format, at: index)
            }
        }
    }

    /// Shows the numbered item options popover. Checks swap it out so no popover appears.
    nonisolated(unsafe) static var presentNumlistOptions: (NoteTextView, NumberedLists.Item, NSRect,
                                                           @escaping (NumlistOptionsEditor.Change) -> Void) -> Void = { view, item, rect, change in
        NumlistOptionsEditor.show(item, relativeTo: rect, of: view, onChange: change)
    }

    /// Makes the item at `index` carry on from the list above it, or start again at 1.
    func setNumlistContinues(_ continues: Bool, at index: Int) {
        guard let item = numlistItems[index], continues != item.continues, !continues || item.canResume else { return }
        // Left to itself, does it carry on? Then that's all it needs.
        var options = numlistItems.keys.reduce(into: [Int: NumlistOptions]()) { all, location in
            all[location] = (ownedStorage.attribute(.attachment, at: location, effectiveRange: nil) as? NumlistAttachment)?.block.options
        }
        options[index]?.start = .auto
        let (_, _, ends) = NumberedLists.scan(ownedStorage)
        let automatic = NumberedLists.evaluate(ns, items: options, ends: ends)[index]?.continues ?? false
        let start: NumlistOptions.Start = automatic == continues ? .auto : continues ? .resume : .restart
        replaceNumlists([index], actionName: continues ? "Continue Numbering" : "Restart Numbering") { $0.start = start }
    }

    /// Changes how the list the item at `index` belongs to looks: every item in its succession.
    func setNumlistFormat(_ format: NumlistFormat, at index: Int) {
        guard let item = numlistItems[index] else { return }
        let members = numlistItems.values.filter { $0.head == item.head }.map(\.location)
        replaceNumlists(members, actionName: "Change Numbering") { $0.format = format }
    }

    /// Replaces the numbered items at `locations` with changed copies, as one undoable step.
    private func replaceNumlists(_ locations: [Int], actionName: String, _ change: (inout NumlistOptions) -> Void) {
        guard isEditable else { return }
        var edits: [(NSRange, NSAttributedString)] = []
        for location in locations.sorted() where location < ownedStorage.length {
            guard let old = ownedStorage.attribute(.attachment, at: location, effectiveRange: nil) as? NumlistAttachment else { continue }
            let block = old.block.duplicate()
            change(&block.options)
            guard block.options != old.block.options else { continue }
            var attrs = Self.withoutDerivedKeys(ownedStorage.attributes(at: location, effectiveRange: nil))
            attrs[.attachment] = NumlistAttachment(block)
            edits.append((NSRange(location: location, length: 1), NSAttributedString(string: "\u{FFFC}", attributes: attrs)))
        }
        guard !edits.isEmpty else { return }
        let selection = selectedRange()
        breakUndoCoalescing()
        guard shouldChangeText(inRanges: edits.map { NSValue(range: $0.0) }, replacementStrings: edits.map(\.1.string)) else { return }
        ownedStorage.beginEditing()
        for (range, replacement) in edits.reversed() { ownedStorage.replaceCharacters(in: range, with: replacement) }
        ownedStorage.endEditing()
        didChangeText()
        undoManager?.setActionName(actionName)
        breakUndoCoalescing()
        setSelectedRange(selection)
    }
}

// MARK: - The options popover

/// The popover for a numbered item: whether it carries on from the list above or starts at
/// 1, and how its whole list looks. Changes apply as they're made.
final class NumlistOptionsEditor: NSViewController, NSPopoverDelegate {
    enum Change: Equatable {
        case continues(Bool)
        case format(NumlistFormat)
    }

    private var item: NumberedLists.Item
    private let onChange: (Change) -> Void
    private let numbering = NSSegmentedControl(labels: ["Continue", "Start at 1"], trackingMode: .selectOne, target: nil, action: nil)
    private let styles = NSPopUpButton()
    private let punctuation = NSPopUpButton()
    private let background = NSButton(checkboxWithTitle: "Background", target: nil, action: nil)

    init(item: NumberedLists.Item, onChange: @escaping (Change) -> Void) {
        self.item = item
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func show(_ item: NumberedLists.Item, relativeTo rect: NSRect, of view: NSView, onChange: @escaping (Change) -> Void) {
        let editor = NumlistOptionsEditor(item: item, onChange: onChange)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = editor
        popover.delegate = editor
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }

    private static func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        field.textColor = .secondaryLabelColor
        return field
    }

    override func loadView() {
        numbering.target = self
        numbering.action = #selector(numberingChanged(_:))
        numbering.isEnabled = item.canResume
        if !item.canResume { numbering.toolTip = "There's no numbered list above this one to carry on from" }
        for control in [styles, punctuation, background] as [NSControl] {
            control.target = self
            control.action = #selector(formatChanged(_:))
        }
        let numberingDetail = NSTextField(wrappingLabelWithString: item.canResume
            ? "Carry on from the numbered list above, at the same indentation."
            : "There's no numbered list above this one to carry on from.")
        numberingDetail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        numberingDetail.textColor = .secondaryLabelColor
        numberingDetail.preferredMaxLayoutWidth = 230

        let formatDetail = NSTextField(wrappingLabelWithString: "Applies to the whole list.")
        formatDetail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        formatDetail.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [Self.label("Numbering"), numbering, numberingDetail,
                                        Self.label("Look"), styles, punctuation, background, formatDetail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(14, after: numberingDetail)
        stack.setCustomSpacing(8, after: background)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),
            numberingDetail.widthAnchor.constraint(equalToConstant: 230),
            numbering.widthAnchor.constraint(equalToConstant: 230),
            styles.widthAnchor.constraint(equalToConstant: 230),
            punctuation.widthAnchor.constraint(equalToConstant: 230),
        ])
        view = container
        refresh()
        container.layoutSubtreeIfNeeded()
        preferredContentSize = container.fittingSize
        container.setFrameSize(container.fittingSize)
    }

    private func refresh() {
        numbering.selectedSegment = item.continues ? 0 : 1
        styles.removeAllItems()
        for style in NumlistFormat.Style.allCases {
            styles.addItem(withTitle: style.example)
            styles.lastItem?.representedObject = style.rawValue
        }
        styles.selectItem(at: NumlistFormat.Style.allCases.firstIndex(of: item.format.style) ?? 0)
        punctuation.removeAllItems()
        let counter = NumlistFormat.counter(1, item.format.style)
        for mark in NumlistFormat.Punctuation.allCases {
            punctuation.addItem(withTitle: mark.example(counter))
        }
        punctuation.selectItem(at: NumlistFormat.Punctuation.allCases.firstIndex(of: item.format.punctuation) ?? 0)
        background.state = item.format.background ? .on : .off
    }

    @objc private func numberingChanged(_ sender: Any?) {
        let continues = numbering.selectedSegment == 0
        guard continues != item.continues else { return }
        item.continues = continues
        onChange(.continues(continues))
    }

    @objc private func formatChanged(_ sender: Any?) {
        var format = item.format
        format.style = NumlistFormat.Style.allCases[max(0, styles.indexOfSelectedItem)]
        format.punctuation = NumlistFormat.Punctuation.allCases[max(0, punctuation.indexOfSelectedItem)]
        format.background = background.state == .on
        guard format != item.format else { return }
        item.format = format
        refresh()
        onChange(.format(format))
    }
}
