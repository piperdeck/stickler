> **Old spec (moved here 2026-12-04).** Done (2026-12-02). Superseded by [project.md](../project.md).

#spec #stickler

The Stickler repo is currently a single macOS app: a Swift package at the root, with `Sources/`, `Resources/` and `scripts/`. This spec turns it into a monorepo that holds every Stickler app (macOS now, Android next, and later iOS, Windows and Linux), plus Stickler Server, and the things they share: the note format, the sync format, and the tests that prove each app and the server follow them.

Sync goes through **Stickler Server** (see `specs/Stickler Server.md`), a self-hosted server that runs as a Docker container. So the monorepo gains a backend, in `apps/server/`. It also gains a **format** that every app implements, and **fixtures** that every app and the server test against. Folder-based sync (`specs/Stickler Sync.md`) is on pause.

# Target layout

```
stickler/
  README.md                 what Stickler is, and a table of the apps, with links
  CLAUDE.md                 rules for every app (commits, 🛎️/💬, branches, "build and reinstall what you changed")
  specs/                    feature specs, as now (committed: see "First steps")
  format/
    NoteFormat.md           the note file format, platform-neutral: the source of truth
    SyncFormat.md           how a note maps to an Automerge document, and the server protocol (from the Server spec)
    CHANGELOG.md            one entry per formatVersion
    schema/note.schema.json a JSON Schema for a note file, for validating fixtures
    fixtures/notes/         synthetic notes (.json), each with its Markdown export (.expected.md)
    fixtures/sync/          note ↔ Automerge document round trips, and sync scenarios as data: starting states, events, expected end states
  apps/
    macos/
      Package.swift
      Sources/              SticklerCore, SticklerKit, Stickler, SticklerChecks (see below)
      Resources/
      scripts/build.sh      unchanged, apart from the version lookup (see "Versions")
      README.md             today's README, the Mac's "Using it" table and build steps
      CHANGELOG.md          today's CHANGELOG
      CLAUDE.md             Mac-only notes: how to build, install and run the checks
    android/                see "Stickler for Android.md"
      README.md, CHANGELOG.md, CLAUDE.md, settings.gradle.kts, app/, scripts/build.sh
    server/                 see "Stickler Server.md": the Docker image, admin panel and tests
      README.md, CHANGELOG.md, CLAUDE.md, Dockerfile, docker-compose.yml
    ios/                    later
    windows/                later
    linux/                  later
  scripts/
    check-all.sh            runs every app's tests, and the format conformance checks
```

# Changes

## 1. Move the Mac app into `apps/macos/`

Move `Package.swift`, `Sources/`, `Resources/`, `scripts/`, `README.md` and `CHANGELOG.md` with `git mv`, **in a commit that only moves files**, so git's rename detection follows them in blame, logs and rebases.

Nothing inside needs to change. `scripts/build.sh` starts with `cd "$(dirname "$0")/.."`, and every path in it is relative to the app's folder, so it works from `apps/macos/` as it is. `.build/` and `build/` then appear under `apps/macos/`, and the existing `.gitignore` patterns already match them there.

**Timing.** Five feature branches are waiting for review (format-menu, pdf-export, multi-cursor, numlist and header-links), and the rule is to rebase each onto main before merging it. Git usually carries a pure move through a rebase without trouble, but it's safest to merge those branches first and do the move after them. If the move has to come first, rebase each branch afterwards with `git rebase -X find-renames main`, and check that `swift run SticklerChecks` passes on it.

## 2. Split a platform-neutral core out of SticklerKit

Today `SticklerKit` mixes the model with AppKit. To share the model, parsers and engines with a future iOS app, add a `SticklerCore` target that imports only Foundation:

- **Into SticklerCore:** `Note`, `Span`, `Highlight`, the enums for color and font, the `Codable` parts of `NoteImage`, `NoteLink`, `NoteWidget`, `NoteStamp`, `NoteTable`/`TableContent`, and `CellLink`; `LineParser`, `CodeParser`, `HeadingParser`, `QuoteParser`, `Folding` (the pure parts), `Tags`, `WidgetEngine` and `MathOperations`; Markdown export; `NoteStore`; and, when it's written, the sync engine.
- **Staying in SticklerKit:** everything that draws or handles events: the text view, the layout manager, windows, image rendering, `LinkPresentation` fetching, and settings windows.

Several files mix both (for example, `LineParser.swift` defines `NSAttributedString.Key`s next to the parser, and `NoteImage.swift` holds both the `Codable` struct and `ImageStore`'s `NSImage` cache). Split them along that line. This is a refactor with no change in behaviour: `SticklerChecks` must pass before and after, and should depend on `SticklerCore` wherever it can. Do it as its own branch, after step 1.

Also in this step, make the model keep unknown keys (Sync spec Q16), so that a Mac running this version doesn't strip fields written by Android. This is a behaviour change, so give it its own commits and a `SticklerChecks` test.

## 3. Add `format/`

Write `format/NoteFormat.md` from the Swift model. The Android spec describes it in its "The note format" section, which is the starting point. Then add:

- **Fixtures** in `format/fixtures/notes/`. These are synthetic, never the user's notes, and each Markdown export is generated by the Mac's exporter.
- **`schema/note.schema.json`**, which validates the fixtures. Run it from `scripts/check-all.sh` with any small JSON Schema validator (a pinned `npx ajv-cli` or `check-jsonschema` is fine).
- **A `formatVersion`**, starting at 1 for the format as it is today. Bump the major version for any change an older app can't safely ignore, and the minor version for additions that older apps keep (unknown keys) and can ignore. Record each one in `format/CHANGELOG.md`.

Every app has a conformance test that loads every fixture, checks that saving an unchanged note gives back identical bytes, and checks that the Markdown export matches. On the Mac this goes in `SticklerChecks`, which reads the fixtures through a path relative to the package (`../../format/fixtures`). On Android it's a JVM test that reads them as test resources from the same folder (point `sourceSets.test.resources` at it rather than copying them).

Changing the format means changing `NoteFormat.md` and the fixtures **in the same commit** as the code, and the same rule applies to the sync format and the server protocol.

The server relays Automerge changes and never writes notes, but it reads them back for the admin panel and for export, so it runs the read half of the sync fixtures: every app's documents in `format/fixtures/sync/` read back as their notes in `format/fixtures/notes/`. It also runs the protocol's scenarios there.

## 4. Versions, branches and changelogs per app

Today each version is a branch (`v0.3`, `v0.3.1`, …), and `scripts/build.sh` finds the newest one that HEAD contains. With several apps, versions need a prefix:

- **All apps share one version line.** A release that ships on several platforms has the same number everywhere. A bug fix for one platform only bumps the third digit on that platform alone, so macOS can be on 0.5.1 while Android is on 0.5.0. A new app's first version is the next shared one, not 0.1.
- New version branches are `macos/v0.5`, `android/v0.5`, and so on, one per app that ships that version. The existing `v*` branches stay as they are, and count as macOS versions.
- In `apps/macos/scripts/build.sh`, change the lookup to search both patterns:
  `git for-each-ref --merged HEAD --format='%(refname:short)' 'refs/heads/v[0-9]*' 'refs/heads/macos/v[0-9]*' | sed 's|^macos/||; s/^v//' | …`
  Android's build reads `android/v*` in the same way, for `versionName`, and uses the commit count for `versionCode`.
- The server shares the version line too, with `server/v*` branches, so a version number always shows how close an app and a server are: Stickler 0.5 and Stickler Server 0.5 are the same release. Every release (any version that bumps the first or second digit) is cut for every platform, the server included, even one it didn't change. Its `package.json` version says it (`0.5.0`, shown as `0.5`, as the apps show theirs), and its Docker images are tagged with the full version (`0.5.1`), the release (`0.5`) and `latest`. `scripts/check-versions.sh`, run by `check-all.sh`, fails when the newest version branches HEAD contains are on different releases, or `package.json` disagrees with `server/v*`. Whether a device and a server can sync is still decided by the **protocol version** (`format/SyncFormat.md`), which lets an older app keep working with a newer server.
- Each app has its own `CHANGELOG.md`, with its own "## Unreleased". The merging convention (add the feature to the changelog under "## Unreleased" first, then `git merge --no-ff`) applies to the changelog of whichever app the branch changes. A branch that changes the format adds to `format/CHANGELOG.md` too.
- Feature branches name their platform when they're for one: `feature/android-tables`, `feature/macos-sync`. Unprefixed names (`feature/sync`) are for work that spans apps.

## 5. CLAUDE.md files

Claude Code reads a `CLAUDE.md` in each folder it works in, as well as the root one. Split the current one:

- **The root `CLAUDE.md`** keeps the commit and 🛎️/💬 rules, which apply everywhere. Its build rule becomes: "Before you finish a piece of work that involved changes, build and reinstall each app you changed, as its own CLAUDE.md describes. If it won't install because it's running, quit it cleanly and relaunch it afterwards. If you changed `format/`, run `scripts/check-all.sh`."
- **`apps/macos/CLAUDE.md`** says how: `scripts/build.sh install`, quitting Stickler with `osascript -e 'quit app "Stickler"'` if it's running, then `open /Applications/Stickler.app`, and running the checks with `swift run SticklerChecks`.
- **`apps/android/CLAUDE.md`** gives the Gradle and `adb` commands from the Android spec.
- **`apps/server/CLAUDE.md`** says how to run its tests, build the Docker image, and run it locally (with a throwaway `/data` volume) so the Mac and Android apps can connect to it. "Reinstall" for the server means rebuilding the image and restarting the local container.

`CLAUDE.md` is listed in `.gitignore` today. If you'd like these files to be shared through the repo, which a monorepo with several apps benefits from, remove that line. If they're meant to stay private, keep it, and add `**/CLAUDE.md` so the per-app ones stay out too.

## 6. `.gitignore` additions

```
# Android
apps/android/.gradle/
apps/android/**/build/
apps/android/local.properties
apps/android/.idea/
*.apk
*.aab
*.keystore
```

The Mac's patterns (`.build/`, `build/`) already work in subfolders. The line `Stickler-Sync-Spec.md` looks like a leftover from before `specs/` existed. Remove it if it is.

## 7. `scripts/check-all.sh`

One command that runs, for each app whose toolchain is installed (skipping, with a message, any that isn't): the Mac's `swift run SticklerChecks` in `apps/macos`; Android's `./gradlew :app:testDebugUnitTest` in `apps/android`; the server's tests in `apps/server`; and the schema validation of `format/fixtures`. It exits with an error if any of them fail. Later, CI can run the same script (a GitHub Actions job on a macOS runner can do all three), but CI isn't part of this spec.

# Shared code beyond the format

Each app is written in its platform's own language, and the apps share the format, the fixtures and the sync scenarios, not code. The exception is Swift: `SticklerCore` (step 2) is shared by the macOS app and a future iOS app, as a local package dependency.

The sync engine is the one piece where writing it more than once is a real risk: it's subtle, and a bug in one copy loses data. Automerge takes most of that risk away: the merging itself is one Rust library, which the Mac uses through `automerge-swift` and Android through `automerge-java`. What each app writes for itself is the mapping between a note and its Automerge document, and the connection to the server. The shared `format/fixtures/sync/` round trips and scenarios protect those. **If a third platform that can't use Swift or Kotlin is added** (Windows in C#, say), reconsider writing the mapping once in Rust on top of Automerge, with bindings generated by UniFFI, in a `core/` folder. Don't do that yet.

# Future apps

These are placeholders, so that the layout leaves room for them. Each gets its own spec before it's started.

- **`apps/ios/`:** SwiftUI around a UIKit `UITextView` editor (TextKit 2), sharing `SticklerCore`, and syncing through Stickler Server like the other apps.
- **`apps/windows/`:** WinUI 3 (C#), or Kotlin Multiplatform with Compose for Desktop, reusing Android's model and sync engine. Decide in its spec. Compose for Desktop would also cover Linux.
- **`apps/linux/`:** GTK 4, or Compose for Desktop as above.

# First steps, in order

1. Commit `specs/` (it's untracked today) on a `feature/monorepo` branch.
2. Merge the waiting feature branches, or agree to rebase them after the move (step 1 above).
3. Move the Mac app into `apps/macos/` (a commit that only moves files). Update the README links, split CLAUDE.md, and update `.gitignore`. Build and install from `apps/macos/` to check that nothing broke.
4. Add `format/` with `NoteFormat.md`, the first fixtures, the schema and the Mac conformance test.
5. Add the version prefixes to `build.sh`.
6. Split out `SticklerCore`, and keep unknown keys (on its own branch).
7. Start `apps/android/` (the Android spec's phase 1).

Steps 1 to 5 are a day's work at most, and they change no behaviour. Step 6 is the first step that changes Mac code in any meaningful way. Step 7 can begin as soon as step 4 is done.

# Questions for you

1. Should the CLAUDE.md files be committed (see change 5)?
2. Is the repo going to be public? That affects whether OAuth client IDs can live in it. They're not secret for installed apps, but they're easier to manage out of the repo.
3. Do you want CI now, or is `scripts/check-all.sh` run by hand enough for the moment?
