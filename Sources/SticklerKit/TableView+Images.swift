import AppKit

/// Images in table cells. A cell holds an image in place of text; the image fills the column's
/// width, so the column's maximum width is what sets its size.
extension TableView {
    // MARK: Pasting

    /// The images on `pboard`, if it holds images rather than text: images copied from a note
    /// (keeping their crop and background), or image files and data from anywhere else, which
    /// are saved in the image store.
    static func tableImages(from pboard: NSPasteboard) -> [TableImage] {
        if pboard.availableType(from: [NoteDocument.noteFragmentType]) != nil {
            guard let fragment = NoteDocument.read(from: pboard, type: NoteDocument.noteFragmentType),
                  NoteTextView.isOnlyImages(fragment) else { return [] }
            return NoteTextView.imageBlocks(in: fragment).map(TableImage.init)
        }
        return ImagePasteboard.images(from: pboard).compactMap { item in
            ImageStore.shared.add(item.data, type: item.type).map { TableImage(file: $0) }
        }
    }

    /// Whether `pboard` holds images to paste (without saving any).
    static func hasImages(_ pboard: NSPasteboard) -> Bool {
        if pboard.availableType(from: [NoteDocument.noteFragmentType]) != nil {
            guard let fragment = NoteDocument.read(from: pboard, type: NoteDocument.noteFragmentType) else { return false }
            return NoteTextView.isOnlyImages(fragment) && !NoteTextView.imageBlocks(in: fragment).isEmpty
        }
        return ImagePasteboard.hasImages(pboard)
    }

    /// Pastes the images on `pboard` into the table, the first in `origin` and any more in the
    /// cells below it (adding rows as needed), each in place of the cell's text. Returns false
    /// when there are no images to paste.
    @discardableResult
    func pasteImages(from pboard: NSPasteboard, at origin: Cell) -> Bool {
        let images = Self.tableImages(from: pboard)
        guard !images.isEmpty else { return false }
        putImages(images, at: origin, actionName: images.count == 1 ? "Paste Image" : "Paste Images")
        return true
    }

    /// Puts `images` in the cells from `origin` down, as one undoable step. One image leaves its
    /// cell being edited; several are left selected.
    func putImages(_ images: [TableImage], at origin: Cell, actionName: String) {
        let end = Cell(row: origin.row + images.count - 1, column: origin.column)
        update(actionName) { content in
            while content.rowCount <= end.row { content.insertRow(at: content.rowCount) }
            while content.columnCount <= end.column { content.insertColumn(at: content.columnCount) }
            for (i, image) in images.enumerated() { content.setImage(image, row: origin.row + i, column: origin.column) }
        }
        if images.count == 1 {
            activate(origin)
        } else {
            selectCells(CellRange(anchor: origin, head: end))
        }
    }

    // MARK: Changing a cell's image

    /// The cell a menu item is for, or the cell being edited.
    private func imageCell(_ sender: Any?) -> Cell? {
        if let item = sender as? NSMenuItem, let cell = item.representedObject as? CellBox { return cell.cell }
        return active
    }

    /// Changes the image in `cell` as one undoable step, keeping the cell being edited.
    func updateImage(at cell: Cell, actionName: String, _ change: (inout TableImage?) -> Void) {
        guard cell.row < content.rowCount, cell.column < content.columnCount else { return }
        let wasActive = active == cell
        update(actionName) { content in
            var image = content.image(row: cell.row, column: cell.column)
            change(&image)
            content.setImage(image, row: cell.row, column: cell.column)
        }
        if wasActive { activate(cell, caret: .keep) }
        needsDisplay = true
    }

    /// Takes the image out of the cell being edited (Delete, or Backspace).
    func removeActiveImage() {
        guard let cell = active, activeImage != nil else { return }
        updateImage(at: cell, actionName: "Delete Image") { $0 = nil }
    }

    /// Puts the image on the pasteboard, as Copy Image does for an image in the note.
    func copyImage(_ image: TableImage) {
        guard let textView, textView.writeImage(imageBlock(for: image), to: NoteTextView.imagePasteboard, clearing: true) else {
            return NSSound.beep()
        }
        Toast.show("Image Copied", in: textView.window)
    }

    // MARK: Menu

    /// Boxes a cell for a menu item's represented object.
    final class CellBox: NSObject {
        let cell: Cell
        init(_ cell: Cell) { self.cell = cell }
    }

    /// The items for an image's cell: its background, its crop, copying and saving it, and
    /// deleting it. (It has no width or alignment of its own: it fills its column.)
    func addImageItems(to menu: NSMenu, for cell: Cell) {
        guard let image = content.image(row: cell.row, column: cell.column) else { return }
        let box = CellBox(cell)
        func add(_ title: String, _ action: Selector, tag: Int = 0, on: Bool = false, to menu: NSMenu = menu) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = on ? .on : .off
            item.representedObject = box
            return item
        }
        if image.crop != nil {
            _ = add("Remove Crop", #selector(removeCellImageCrop(_:)))
            menu.addItem(.separator())
        }
        let backgrounds = NSMenu()
        backgrounds.autoenablesItems = false
        _ = add("None", #selector(setCellImageBackground(_:)), tag: -1, on: image.background == nil, to: backgrounds)
        backgrounds.addItem(.separator())
        for (i, background) in NoteImage.Background.allCases.enumerated() {
            let item = add(background.displayName, #selector(setCellImageBackground(_:)), tag: i, on: image.background == background,
                           to: backgrounds)
            item.image = NoteTextView.swatch(background.color)
        }
        menu.addItem(withTitle: "Background", action: nil, keyEquivalent: "").submenu = backgrounds
        menu.addItem(.separator())
        _ = add("Copy Image", #selector(copyCellImage(_:)))
        _ = add("Save Image…", #selector(saveCellImage(_:)))
        _ = add("Delete Image", #selector(deleteCellImage(_:)))
        menu.addItem(.separator())
    }

    @objc func setCellImageBackground(_ sender: Any?) {
        guard let cell = imageCell(sender), let tag = (sender as? NSMenuItem)?.tag else { return }
        let all = NoteImage.Background.allCases
        updateImage(at: cell, actionName: "Image Background") { $0?.background = all.indices.contains(tag) ? all[tag] : nil }
    }

    @objc func removeCellImageCrop(_ sender: Any?) {
        guard let cell = imageCell(sender) else { return }
        updateImage(at: cell, actionName: "Remove Crop") { $0?.crop = nil }
    }

    @objc func copyCellImage(_ sender: Any?) {
        guard let cell = imageCell(sender), let image = content.image(row: cell.row, column: cell.column) else { return }
        copyImage(image)
    }

    @objc func saveCellImage(_ sender: Any?) {
        guard let cell = imageCell(sender), let image = content.image(row: cell.row, column: cell.column) else { return }
        textView?.saveImage(of: imageBlock(for: image))
    }

    @objc func deleteCellImage(_ sender: Any?) {
        guard let cell = imageCell(sender) else { return }
        updateImage(at: cell, actionName: "Delete Image") { $0 = nil }
    }
}
