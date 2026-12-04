# Stickler for iOS

**Not started.** This is a placeholder, so the plan has a home; give it a real spec (structure, design, and a section per feature) before starting.

## Plan

- SwiftUI around a UIKit `UITextView` editor (TextKit 2), in `apps/ios/`.
- Shares the Mac's `SticklerCore` (the model, parsers, `WidgetEngine`, `NoteStore`) and `SticklerSync` (the Automerge mapping and the sync engine) as local package dependencies.
- Follows iOS conventions for look and interaction, as Android follows Android's ([apps/android.md](android.md) is the model for how a phone app adapts the features: notes in a grid, opened full screen; pins don't apply as floating windows).
- Syncs through Stickler Server like the other apps.

## Features

None built.

## Changes

- 2026-12-02 — Planned in [old/monorepo.md](../old/monorepo.md).
- 2026-12-04 — Placeholder spec written in the specs reorganisation.
