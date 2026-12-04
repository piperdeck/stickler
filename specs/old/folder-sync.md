> **Old spec (moved here 2026-12-04).** On pause since 2026-12-03, in favour of Stickler Server ([features/sync.md](../features/sync.md)). Kept for its questions and answers, which the server spec referred to as "Sync Q1" to "Sync Q30".

#spec #stickler

Stickler can be configured to backup all its notes to a directory of choice, including to a cloud filesystem. The sync directory contains everything needed to have total parity between two devices. Stickler fetches updates from that server at a customizable frequency.

# Settings

There's a new tab in the settings window called "Sync".

## If unsynced
If an installation of Stickler is unsynced, this tab initially shows a list of sync options:
- Google Drive
- DropBox
- iCloud
- Microsoft OneDrive
- Local storage
When you click on one of the cloud options, it takes you to the login flow for that cloud provider.
When you click on the Local storage option, it opens a file picker.

## If synced

If an installation is synced already, it shows:
- the current sync option
- An option to choose a new sync location
- the time since last updated
- A preference of how frequently it should fetch updates
	- A time interval (default 1 minute)
	- Whether to fetch a sync on every save (default true)
- A button to fetch updates now

# In a note

While synced, while a note is focused, there's an indicator in the bottom right margin that says the sync status.
	If Stickler is currently fetching a sync, it shows a little sync icon (two arrows pointing at each other in a circle), and the message: "syncing..."
	Otherwise, it shows a checkmark icon, and the message:



# Questions and suggestions

Each item has a question, then a suggestion in *italics*. They're numbered so other specs (like Stickler for Android) can refer to them.

## The spec as it stands

**Q1. The last section stops mid-sentence**, at "it shows a checkmark icon, and the message:". What does the message say?
*Suggestion: "Synced", or "Synced 2 min ago" when the last sync wasn't just now. Clicking the indicator could fetch updates right away.*

**Q2. Only two states are given: syncing, and (probably) synced.** What does the indicator show when sync can't work?
*Suggestion: add these states, each with its own icon and a click action:*
- *Offline (the folder or provider can't be reached): "Offline · changes saved here". Changes keep saving locally and go up later.*
- *Signed out or expired login: "Sign in to sync", which opens Settings ▸ Sync.*
- *Out of storage at the provider: "Sync folder is full".*
- *Conflict (see Q7): "Edited on another device", which opens the conflict.*
- *A newer format than this version understands (see Q16): "Update Stickler to sync this note".*

**Q3. Should the indicator always show, or only when there's something to know?** Notes are small and the margin is precious, and this would be on every focused note all the time.
*Suggestion: show it while syncing and on errors, and fade it out a few seconds after a successful sync. It also needs rules for a collapsed note (Note ▸ Collapse Note) and for a very narrow note, where it would collide with text. Hide it in both.*

**Q4. What does "fetch a sync on every save" mean?** Fetching is downloading. Notes save themselves continuously while you type, so this could mean a network round-trip every second or two.
*Suggestion: split it into two things. **Push**: upload a note's changes a few seconds after typing stops (debounced, say 3 s), and always on closing a note, quitting, or the Mac sleeping. **Fetch**: download on the interval, on launch, on waking, and when Stickler comes to the front. Then the setting is "Upload changes as I type" (default on), with "every N minutes" as the alternative.*

**Q5. Is "time since last updated" the last successful fetch, the last upload, or the last time anything changed?**
*Suggestion: "Last synced: 2 minutes ago", meaning the last time both directions finished without error. Show the last error underneath it when there is one.*

**Q6. Is the 1 minute interval a minimum, a maximum, or a fixed choice? Can it be "never" (manual only)?**
*Suggestion: offer 30 s, 1 min, 5 min, 15 min, 1 hour, and Manual. Where the provider can tell Stickler about changes (FSEvents for local folders, Dropbox's longpoll, Google Drive's changes feed, Microsoft Graph delta queries), use that and treat the interval as a fallback. Android can't run background work more often than every 15 minutes (see the Android spec), so "1 minute" can only hold there while the app is open.*

## Conflicts and merging

**Q7. What happens when the same note is edited on two devices before they sync?** This is the biggest gap. Each note is one JSON file, and its bold, italic, highlights, links, images, widgets, tables, stamps and collapsed lines are all stored as UTF-16 offsets into `text`. Merging two versions of `text` without moving every offset to match corrupts the formatting. Whole-file "last writer wins" silently loses one device's edits.
*Suggestion, in order of effort:*
1. *Minimum: detect conflicts, don't merge them. Each device remembers the revision of each note it last synced (see Q9). If both sides changed, keep the local version and save the remote one as a new note titled "<title> (from <device name>)", and flag both with the conflict indicator. Nothing is ever lost.*
2. *Better: a three-way merge using the last synced version as the base. Note-level properties (color, font, title, pinned and so on) merge field by field. For `text`, do a diff3 on paragraphs, and map every offset-based range through the edits. Fall back to (1) when the same paragraph changed on both sides.*
3. *Best, and much bigger: store notes as a CRDT (Automerge, Yjs, or a custom text CRDT with marks) in the sync folder, alongside or instead of the JSON. This gives real-time-style merges, but it's a format change for every platform.*

*I'd ship (1) first and design the format so that (2) can come later without another migration.*

**Q8. Which clock decides "newer"?** `modifiedAt` comes from each device's own clock. Clocks drift, and a phone in airplane mode can be hours off.
*Suggestion: never use timestamps to decide conflicts. Use revisions (Q9). Keep `modifiedAt` for display and sorting only.*

**Q9. How does a device know what changed since it last synced?**
*Suggestion: give each note in the sync folder a `revision` (a counter plus a device ID, or a hash of its contents), and have each device keep a local record of the revision it last synced for each note: `{noteID: revision}`. If the local note is unchanged since then and the remote revision is new, take the remote one. If only the local note changed, upload it. If both changed, it's a conflict (Q7).*

**Q10. Can a note be open on two devices at once?** For example, a note is open on the Mac while the phone edits it. What does the Mac's open window do when a remote change arrives?
*Suggestion: if the window has no unsaved local edits, replace its contents in place, keeping the caret and scroll position as close as possible (map them through the diff), and clear its undo history (or make "replace with remote" one undoable step). If it does have local edits, treat it as a conflict (Q7). A note that's being typed in should hold off applying remote changes until typing pauses.*

## Deletion, archiving and garbage collection

**Q11. How is a deletion synced?** If device A deletes a note and device B still has it, B would just upload it again. The note comes back.
*Suggestion: on deletion, replace the note's file with a small tombstone (`{"id": …, "deletedAt": …, "revision": …}`). Keep tombstones for, say, 90 days, and remove them after that. A device that hasn't synced for longer than that should do a full comparison on its next sync rather than trusting its local record.*

**Q12. Do archived notes sync?** "Total parity" suggests yes, but the archive can grow large, with many images.
*Suggestion: yes, sync them. Closing a note (which archives it) and reopening one from the archive are both ordinary edits to `archivedAt`.*

**Q13. Images are shared between notes, and `ImageStore.removeUnused` deletes files that no note refers to.** On a device that hasn't downloaded every note yet, "unused" is wrong. It could delete images from the sync folder that another device's notes still use.
*Suggestion: only collect unused images in the sync folder after a complete, successful sync, and only images older than a grace period (say 7 days). Local collection should count the notes known to be in the sync folder, not just the ones loaded. Images are content-addressed (hash file names), so uploading the same image twice is harmless, and an image can be skipped if it's already there.*

## What syncs and what stays on each device

**Q14. Which properties of a note belong to the device, not the note?** `frame` is a window position in this Mac's screen coordinates, and it means nothing on a phone or on a Mac with different displays. `pinned` and `collapsedToBar` are arguably per-device too. `collapsed` (folded paragraphs) is a judgment call.
*Answered in part (2026-12-02): pins are per platform. Android keeps its own pins locally and never touches the file's `pinned`, which stays the Mac's. `starred` is part of the note and syncs. Whether two Macs share `pinned` is still open.*
*Suggestion: sync the content and the look (`text`, ranges, attachments, `color`, `font`, `fontSize`, `customTitle`, dates, `archivedAt`). Keep `frame`, `pinned` and `collapsedToBar` per device: they live in a local sidecar, keyed by note ID, not in the synced file. A note that arrives from another device for the first time opens with the default size, cascaded like a new note. Either way, a device must never drop these fields from the synced file just because it doesn't use them (see Q16).*

**Q15. Do settings sync?** These include default color, font and size, font families, widget aliases, stamp formats, auto-pairs and spell checking.
*Suggestion: sync the ones that mean the same everywhere (widget aliases, stamp formats, default note color, auto-pairs) in a `settings.json` in the sync folder. Keep the platform-specific ones local (font family names, which differ between macOS and Android; default note size, which is in points on a screen). Let the user turn settings sync off.*

## Format and compatibility

**Q16. What happens when versions differ?** `Note.encode` writes only the keys this version knows. So if a newer Stickler (or the Android app) adds a field, an older Mac that edits the note would save it without that field, and sync would spread the loss everywhere. This is the most likely way for sync to destroy data.
*Suggestion:*
- *Add a `formatVersion` to each note file and to a `stickler-sync.json` manifest at the root of the sync folder.*
- *Every client keeps unknown keys and writes them back unchanged (on the Mac: decode to the model plus a `[String: JSONValue]` of extras).*
- *A client that sees a newer major `formatVersion` than it understands treats that note as read-only and shows the "Update Stickler" state (Q2).*
- *Do this on the Mac before any other device starts writing to the sync folder.*

**Q17. What's the layout of the sync folder?** The spec says it "contains everything needed", but not what that is. Other platforms need to know exactly.
*Suggestion:*
```
Stickler/                     the folder the user picked, or the app's own folder at the provider
  stickler-sync.json          formatVersion, library ID, created date, list of devices that have joined
  Notes/<UUID>.json           one note each, the same format as today's local notes
  Notes/<UUID>.deleted.json   tombstones (Q11)
  Images/<hash>.<ext>         content-addressed, never changed once written
  settings.json               synced settings (Q15)
  Devices/<deviceID>.json     each device's name, platform, app version and last sync time (useful for Q7's "from <device>" and for diagnosing problems)
```
*Write each file atomically: write `name.tmp-<deviceID>`, then rename it. Ignore other devices' temporary files.*

**Q18. Should the sync folder be encrypted?** Notes would sit in plain text in Google's, Dropbox's or Microsoft's storage.
*Suggestion: offer optional end-to-end encryption with a passphrase. Derive a key with Argon2id or scrypt, encrypt each file with XChaCha20-Poly1305 or AES-GCM, and keep the salt and parameters in the manifest. If the passphrase is lost, the synced copy is lost (each device still has its local notes), so say that plainly at setup. This affects the format, so decide before 1.0 even if it ships later.*

## Providers

**Q19. Does "Google Drive" mean the Drive API, or the Google Drive app's folder on the Mac?** The same question applies to Dropbox and OneDrive. With the provider's desktop app, "Local storage" pointed at `~/Library/CloudStorage/…` already works, and the provider does the syncing. But it brings their problems: files that aren't downloaded yet (placeholders), "conflicted copy" duplicates, and partly-synced folders.
*Suggestion: the cloud options use the providers' APIs directly, with their app-scoped folders: Google Drive's `drive.file` scope in a visible "Stickler" folder, Dropbox's App Folder (`Apps/Stickler`), and OneDrive's `approot`. Every platform's Stickler must use the same app registration (Google Cloud project, Dropbox app, Microsoft app) so they can all see each other's files. "Local storage" is for anything else (Syncthing, a NAS, a provider's own app), and Stickler should recognise and ignore "conflicted copy" files and placeholders there.*

**Q20. iCloud can't be used from Android, Windows or Linux.** Apple offers no iCloud Drive API outside its own platforms (CloudKit JS exists, but only for an app's CloudKit container, not iCloud Drive).
*Suggestion: keep iCloud, but label it "iCloud (Apple devices only)". If you think you'll add another platform later, warn when it's chosen. On Android, show it greyed out with an explanation.*

**Q21. Where are sign-ins kept, and what happens when they expire?**
*Suggestion: keep tokens in the Keychain on Apple platforms and in Android Keystore-backed storage on Android. Refresh them silently. If a refresh fails, show the signed-out state (Q2) and keep saving locally.*

## Setting up and changing sync

**Q22. What happens the first time a device with notes joins a sync folder that already has notes?**
*Suggestion: merge them. Notes have UUIDs, so there's no overlap unless the same note really is on both sides, and that's only possible if a folder was copied by hand. Show a summary before starting ("Upload 31 notes and download 12?"). Also offer "Replace this Mac's notes with the synced ones" for a fresh device. Back up the local notes folder before either.*

**Q23. What does "choose a new sync location" do?** Does it move the synced notes to the new place, or start fresh there? What happens to the old copy?
*Suggestion: ask. "Move my notes there" copies everything, then switches. "Start syncing with what's there" joins an existing folder, as in Q22. The old location is never deleted automatically.*

**Q24. How do you stop syncing?**
*Suggestion: a "Stop Syncing" button. It keeps every note on this device and leaves the sync folder alone. Offer to also remove this device from the folder's `Devices/`.*

**Q25. Can one installation sync with more than one folder, or can two people share one folder?**
*Suggestion: one folder per installation, and say in the spec that sharing a folder between people isn't supported yet. Sharing raises permission questions that this design doesn't answer.*

**Q26. What if the local storage folder isn't there,** for example an unplugged drive or an unmounted network share?
*Suggestion: treat it as offline (Q2), and never recreate the folder at the old path. Recreating it would start an empty library on the Mac's own disk where the drive used to be.*

## Smaller things

**Q27. The `:paste` widget keeps running state on each device** (it watches the clipboard while its note is open). Two devices with the same note open would both write clipboard contents into it.
*Suggestion: a `:paste` only writes on the device where it was last clicked or created. Record that device's ID on the widget, and show the widget as paused on the others.*

**Q28. Limits.** Is there a maximum note or image size? Image-heavy notes and animated GIFs could make the first sync slow on a phone.
*Suggestion: download images lazily on mobile (when a note that uses them is opened, or on Wi-Fi), and show a placeholder in the meantime.*

**Q29. Testing.** Sync bugs lose data, and they're hard to reproduce by hand.
*Suggestion: build the sync engine against a "provider" interface with a local-folder implementation and an in-memory one that can inject delays, failures, partial uploads and clock skew. Then test the scenarios above (two-device conflicts, delete versus edit, offline for a week, a newer format) in `SticklerChecks`. The same scenarios, written as data, become the conformance tests every platform runs (see the Monorepo spec).*

**Q30. Is there a sync history or a way to undo a bad sync?**
*Suggestion: keep the last few versions of each note locally (say 10 versions or 30 days), with a "Version History…" item in the note's ⋯ menu. It's the safety net for every merge decision above.*
