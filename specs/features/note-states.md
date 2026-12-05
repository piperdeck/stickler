# Note states

Every note is in one of four states.

| State | What it means |
| --- | --- |
| **Open** | On screen: in a window on a desktop, or open in the editor on a phone. |
| **Active** | Kept at hand: listed under Active Notes in [All Notes](all-notes.md), whether or not it's open. Closing an open note leaves it active. |
| **Archived** | Kept out of sight, for good. |
| **Trashed** | In the trash, and deleted for good 30 days after it got there. Each trashed note says how long it has left. |

- **Starring** keeps an active note first in All Notes. Only active notes are starred: archiving or trashing a note unstars it.
- **Moving between states:** an active note can be archived or trashed; an archived note can be unarchived (back to active), opened or trashed; a trashed note can be put back (to active or to the archive), opened (which puts it back) or deleted for good, after asking. The trash can be emptied.
- **An archived note opened** (from All Notes, or by a link) stays in the archive while it's open. Its archive control shows it's on, as formatting controls do: using it unarchives the note, which stays open, and using it again archives and closes it. Closing the note leaves it in the archive. An archived note can't be starred.
- Deleting for good can't be undone. Everything else can be moved back.
- The 30-day purge runs when the app starts and every hour while it runs.
- On a platform without windows, "open" and "active" are the same to the person; the app still writes `closed` as the format says, so a desktop knows whether to open a window for the note.

## Data

`archivedAt`, `trashedAt` (which wins over `archivedAt`), `closed` and `starred` in the note file: see `format/NoteFormat.md`, "Note keys". With [sync](sync.md) each person has their own state for a shared note, except that the owner trashing it trashes it for everyone ([sharing](sharing.md)).

## Changes

- Before 2026-11-28 — Notes were open or archived, and closing a note archived it.
- 2026-11-28 — Four states: open, active, archived and trashed, with starring and a trash that empties itself after 30 days. Closing a note keeps it active. See [old/all-notes-window.md](../old/all-notes-window.md).
- 2026-12-03 — Starring works from an open note, not only from All Notes.
- 2026-12-04 — Spec written, from the Mac app, in the specs reorganisation.
- 2026-12-04 — Opening an archived note no longer unarchives it: it stays in the archive while open, with its archive control lit (on the Mac; Android to follow). On `cross-platform/various/changes`.
