# Stickler for Windows

**Not started.** This is a placeholder, so the plan has a home; give it a real spec (structure, design, and a section per feature) before starting.

## Plan

- In `apps/windows/`. Choose in its spec between WinUI 3 (C#) and Kotlin Multiplatform with Compose for Desktop, reusing Android's model and sync mapping. Compose for Desktop would also cover [Linux](linux.md).
- If it's C#, consider writing the note ↔ Automerge mapping once in Rust with UniFFI bindings (`specs/project.md`, "Shared code"), rather than a third time.
- Notes are windows, as on the Mac, so [pinning](../features/pinning.md) and [collapsed notes](../features/collapsed-notes.md) apply; whether `frame` and `pinned` are shared with the Mac or kept per platform needs deciding.
- Follows Windows conventions for look and interaction.

## Features

None built.

## Changes

- 2026-12-02 — Planned in [old/monorepo.md](../old/monorepo.md).
- 2026-12-04 — Placeholder spec written in the specs reorganisation.
