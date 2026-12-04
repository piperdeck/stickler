# Image cropping

Showing part of an [image](images.md), without ever changing its file.

- **Cropping:** a crop mode shows the whole image faintly around the part that's kept, over a faded note, even where it spreads over the text. The crop's edges and corners can be dragged, and dragging inside it moves the image under it. Done (or confirming) keeps it; cancelling puts it back.
- As with resizing a window, a modifier keeps the crop's shape, another keeps its center where it is, and both do both.
- **Quick crop:** with a modifier, dragging the image's edge or corner crops it in one go.
- The image stays at the same scale while cropping, so it gets smaller as it's cropped; one set to fill the width fills it again when done. The edge being dragged stays put and the image moves around it.
- **Remove Crop** (or a quick gesture) shows the whole image again. A crop can always be widened again, since the file is untouched.
- A cropped image copied or dragged into another app, or saved, is just the part shown, as a PNG. Copied into another note, it keeps the whole image and its crop.
- In a [table cell](table-cells.md), the image stays where it is while the crop is dragged over it, and once done the part kept fills the column.

## Data

`crop`: `{x, y, width, height}` as fractions of the image, origin at the top left, clipped to the unit square. See `format/NoteFormat.md`.

## Changes

- 2026-11-28 — Cropping, with quick crop, Remove Crop, and modifiers that keep the shape or center.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
