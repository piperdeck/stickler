# Stickler for Linux

**Not started.** This is a placeholder, so the plan has a home; give it a real spec (structure, design, and a section per feature) before starting.

## Plan

- In `apps/linux/`. Choose in its spec between GTK 4 and Kotlin Multiplatform with Compose for Desktop, which would reuse Android's model and sync mapping, and could be shared with [Windows](windows.md) if it makes the same choice.
- If it's neither Swift nor Kotlin, consider writing the note ↔ Automerge mapping once in Rust with UniFFI bindings (`specs/project.md`, "Shared code"), rather than another time.
- Notes are windows, as on the Mac, so [pinning](../features/pinning.md) and [collapsed notes](../features/collapsed-notes.md) apply where the desktop allows. Floating above other windows depends on the window manager (X11 and Wayland compositors differ), which the spec needs to settle.
- Follows the desktop's conventions (GNOME's, if GTK) for look and interaction.
- Syncs through Stickler Server like the other apps.

## Features

None built.

## Changes

- 2026-12-02 — Planned in [old/monorepo.md](../old/monorepo.md).
- 2026-12-04 — Added as a future platform, with this placeholder spec.
