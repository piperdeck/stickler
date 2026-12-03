#spec #stickler

Stickler Server is a self-hosted server that syncs Stickler between devices. It runs as a Docker container. It:

- keeps the source-of-truth copy of all your notes,
- lets people who keep their notes on the same server share notes with each other,
- lets several people edit the same note at once, live, with each other's cursors showing, like Google Docs.

It's another choice in Settings ▸ Sync, next to the folder-based options in `specs/Stickler Sync.md`. A device syncs with one of them at a time, never both.

The answers to many of the Sync spec's questions apply here too. Where this spec says "Sync Q7", it means question 7 in that spec.

# On a device

## Connecting

1. In Settings ▸ Sync, choose **Stickler Server**.
2. Type the server's address. Accept any of `notes.example.com`, `notes.example.com:8443`, `https://notes.example.com/stickler` or an IP address. With no scheme, assume `https://`.
3. Stickler looks for the server by requesting `GET <address>/api/info`. While it looks, it shows a spinner and "Looking for server…". When it finds one, it shows the server's name (set by whoever runs it) and asks for a **username** and **password**. If it can't, it says why in plain words: "No server at this address", "This is a Stickler Server, but it needs a newer version of Stickler", "The server's certificate isn't trusted" (see Q6), or "Can't reach this address".
4. Signing in exchanges the username and password for a **device token**. The password is never stored. The token goes in the Keychain (Apple) or Keystore-backed storage (Android), as in Sync Q21. The device sends its name and platform ("Piper's MacBook Air, macOS") so it can be listed and revoked later.
5. Stickler shows what's about to happen, as in Sync Q22: "Upload 31 notes from this Mac and download 12 from the server?", with **Sync** and **Cancel**. When the server account is empty it skips straight to uploading. It also offers "Replace this Mac's notes with the server's", for a device that should start fresh.
6. Before either, Stickler copies its local library to a dated backup folder.
7. It then uploads every note and image on the device that the server doesn't have, and downloads every note and image on the server that the device doesn't have. Notes are matched by UUID. A note that exists on both sides is merged (see "How notes merge"), never duplicated.

## Connected

While connected, Settings ▸ Sync shows:

- the server's name and address, and the signed-in username,
- the connection state: **Connected**, **Connecting…**, **Offline · changes saved here**, or an error (signed out, server too old or too new, storage full),
- "Last synced: 2 minutes ago", and the last error when there is one,
- **Sync Now**,
- **Change Password…**,
- **Sign Out** (see "Signing out").

There's no sync interval setting: the device keeps a live connection to the server while the app is running, so changes arrive as soon as they're made. The interval in the Sync spec is only for folder sync.

## When changes go up and come down

- **Up:** every time a note saves, its changes go to the server if the device is online. If it's offline, they queue on the device and go up, in order, when it reconnects. Nothing is lost by quitting or restarting while offline.
- **Live:** while a note is open on more than one device (yours or someone else's), changes go up as you type, in batches about every 100 ms, not only on save. That's what makes the editing live.
- **Down:** the server pushes changes to every connected device as they happen. On launch, on waking and on reconnecting, the device catches up on everything it missed.
- **In the background:** the Mac keeps its connection while it runs. Android can't hold a connection in the background, so it catches up on opening, and with WorkManager at most every 15 minutes otherwise, as in the Android spec.

## Signing out

Sign Out keeps every note you own on the device, as local notes. Notes other people shared with you are removed from the device, since they aren't yours. Stickler says so before signing out: "Notes shared with you (3) will be removed from this Mac." The device's token is revoked on the server.

# Sharing

Sharing only works between accounts on the same server.

## Sharing a note

- A note's ⋯ menu (and right-click in All Notes) has **Share…**. It opens a small panel: a field to type a username (it suggests matching usernames and display names on the server), and a list of who has the note already.
- Each person gets one of two permissions: **Can edit** or **Can view**. The owner can change it or remove the person at any time.
- Only the owner can share a note or change who it's shared with.

## Receiving a shared note

- A note shared with you appears in All Notes with a small shared badge and "Shared by Alex" in place of where it's from. It doesn't open a window on the Mac by itself.
- The first time a note is shared with you, Stickler shows a notification: "Alex shared “Groceries” with you".
- A **Can view** note opens read-only: you can select, copy, follow links and fold, but not edit. Widgets still show their results.
- **Remove from My Notes** takes a shared note out of your library without affecting anyone else. The owner sees that you left.

## What's shared and what's yours

Each person keeps their own copy of how they arrange a shared note. Shared, the same for everyone: the text, formatting, objects (links, images, widgets, tables, stamps), smart checklist marks, anchors, `customTitle`, `color`, `font` and `fontSize`. Per person: `archivedAt`, `trashedAt`, `closed`, `starred`, `collapsed` (folding), and the per-device fields from Sync Q14 (`frame`, `pinned`, `collapsedToBar`). So archiving a shared note archives it only for you.

When the owner trashes a note, it's trashed for everyone it's shared with, and each of them sees "Alex deleted this note". Restoring it restores it for everyone. When the trash empties, it's gone for everyone.

## Links between notes

A shared note can link to a note (`stickler://note/<UUID>`) that the reader can't see. That link chip shows as "Note not shared with you" and does nothing when clicked.

## Images

Images stay content-addressed (`<hash>.<ext>`, as in `format/NoteFormat.md`), and the server keeps one copy of each, however many notes use it. A user can download an image if any note they can see uses it.

# Live editing

- While two or more people have a note open, each sees the others' **cursors and selections**, in a color per person, with their name in a small flag above the cursor that fades after a couple of seconds without movement.
- The note shows who else is in it: small initials circles at the top right (on Android, in the top app bar). Hovering or tapping one shows the full name and their device.
- Your own devices count too: the same note open on your Mac and your phone shows both cursors, labeled with the device name.
- **Undo** undoes only your own changes, never someone else's.
- Widgets (`:sum`, `:count`, `:math`, `:toc`, numbered lists) are computed on each device from the shared text, so everyone sees the same answers without the server running them.
- A `:paste` widget only writes on the device where it was last clicked or created (Sync Q27). Everywhere else it shows as paused, with that person's or device's name.
- Smart checklists' moves (checking an item sends it to the Done section) are ordinary edits, so they merge like any other.

# How notes merge

Folder sync can only detect conflicts (Sync Q7). Live editing needs more: two people typing in the same paragraph at the same time have to end up with the same note, without either losing a character. This needs a CRDT: a data structure that merges concurrent edits the same way on every device, in any order.

Suggestion (see Q1): **Automerge**. It has rich text with marks, stable cursors, and official, maintained bindings for Swift (`automerge-swift`) and for the JVM (`automerge-java`), plus a JavaScript sync server (`automerge-repo`).

- Each note is one Automerge document. `text` is an Automerge text with **marks** for bold, italic, strikethrough and highlights, so formatting moves with the text instead of being stored as offsets. Objects sitting on a U+FFFC (links, images, widgets, tables, stamps, checklist marks, anchors) are kept in a map by object ID, each with an Automerge **cursor** in place of `location`. Table cells are their own texts. Note properties are map keys, merged field by field.
- **Unknown keys survive** (the format's "Unknown data" rule): every key a device doesn't know is stored in the document as its JSON value and written back unchanged.
- **The note file doesn't change.** Each device keeps its notes in `Notes/<UUID>.json` exactly as today, and keeps the Automerge document beside it (`Notes/Sync/<UUID>.automerge`). On save, it diffs the note against the document and applies the difference as changes. On receiving changes, it renders the document back into the note. So the editors, widgets, export and fixtures keep working on the format they know.
- **The server doesn't read notes.** It stores and relays Automerge changes, and checks only who's allowed to send and receive them. So a new note format version needs no server update.
- The mapping between the note format and an Automerge document is part of `format/`: written down in `format/SyncFormat.md`, with fixtures in `format/fixtures/sync/` that every app checks (`note.json` → document → `note.json`, byte for byte).

# The server

## Running it

```sh
docker run -d --name stickler-server \
  -p 8080:8080 \
  -v stickler-data:/data \
  -e STICKLER_SERVER_NAME="Deck family notes" \
  ghcr.io/<owner>/stickler-server:1
```

- **One container, one volume.** Everything it keeps is in `/data`: an SQLite database (accounts, devices, sharing, note documents) and an `images/` folder.
- It listens on plain HTTP on one port, for both its API and its WebSocket. HTTPS comes from a reverse proxy in front of it (Caddy, Traefik, nginx), and the README shows a Caddy example. See Q6.
- Settings are environment variables: `STICKLER_SERVER_NAME`, `STICKLER_PUBLIC_URL`, `STICKLER_MAX_IMAGE_MB` (default 25), `STICKLER_USER_QUOTA_GB` (default none), `STICKLER_ALLOW_SIGNUP` (default `false`).
- A `docker-compose.yml` example in the README, with the reverse proxy.
- Images for `linux/amd64` and `linux/arm64` (a Raspberry Pi or a NAS), tagged with the full version, the major version and `latest`.

## First run and accounts

- On first start with an empty `/data`, the server prints a one-time setup link to its log. Opening it creates the first account, which is the **admin**.
- The admin adds people (see Q4). There's no open sign-up unless `STICKLER_ALLOW_SIGNUP` is `true`.
- An account has a username (unique, case-insensitive, letters, digits, `.`, `_`, `-`), a display name, and a password (at least 10 characters, hashed with Argon2id).
- Each account has a list of its devices, with name, platform, app version and last seen. A device's token can be revoked (from another device's Settings ▸ Sync ▸ Devices…, or by the admin), which signs that device out.
- Signing in is rate-limited per username and per IP address.

## The API

A small HTTP API for everything but note editing, and one WebSocket per device for note changes.

- `GET /api/info`: server name, server version, the protocol versions it speaks, and whether sign-up is open. No sign-in needed. It's how a device "finds" a server.
- `POST /api/sessions`: username, password, device name and platform → device token.
- `GET /api/notes`: every note the account can see, with its role (owner, editor, viewer) and the account's per-person fields.
- `PUT /api/images/<name>` and `GET /api/images/<name>`. The server checks that an uploaded image's hash matches its name.
- `GET/PUT/DELETE /api/notes/<id>/shares`, `GET /api/users?query=`, `GET/DELETE /api/devices`, `POST /api/password`.
- `GET /api/ws`: the WebSocket. It carries Automerge sync messages per note, presence (cursors, selections, who's in a note), and notices (a note shared with you, removed, trashed).

Every request but `/api/info` and sign-in carries the device token. The **protocol version** is separate from the app and server versions. A server keeps speaking older protocol versions for at least a year, and a device that's too old or too new gets a clear message, not broken sync.

## Keeping notes safe

- The server keeps every note's full history (Automerge keeps it anyway). A note's ⋯ menu has **Version History…** (Sync Q30), listing versions by time and person, with **Restore**, which is itself a new change, so restoring can be undone.
- **Backups:** back up the `/data` volume. The container also has `stickler-server backup <file>`, which writes a consistent snapshot while the server runs, and `stickler-server export <user> <folder>`, which writes a user's notes as ordinary note files and images, readable by any Stickler without the server.
- The database is migrated automatically on start, after a backup copy of it is made in `/data/backups/`.

# Where it lives

`apps/server/`, with its own `CLAUDE.md` (how to build, test and run the container locally) and its own tests. The clients' sync code lives in each app. The protocol and the note ↔ document mapping are in `format/`, with fixtures every app and the server test against. This changes the Monorepo spec, which says the monorepo doesn't gain a backend.

# Questions and suggestions

Each item has a question, then a suggestion in *italics*. Everything above already follows the suggestions; answering differently changes the spec.

## Big decisions

**Q1. Is a CRDT acceptable, and is it Automerge?** Live, Google Docs-style editing isn't possible with whole-note saves and conflict detection. Every client has to keep a CRDT document per note and turn its edits into CRDT changes. It's the biggest piece of work in this spec, and it touches the Mac and Android editors.
*Suggestion: Automerge, as described in "How notes merge", because of its official Swift and JVM bindings. The alternative is Yjs (via `yrs`, the Rust port), whose Swift and Kotlin bindings are less mature. Build the note ↔ document mapping and its fixtures first, before any server code.*

**Q2. Does folder sync still happen at all?** Building CRDT-based sync for the server and conflict-detecting sync for folders means two sync engines.
*Suggestion: one engine. Folder sync stores the same Automerge documents in the folder (`Notes/<UUID>.automerge`), and merges them when it fetches. Then folders get real merges too (Sync Q7, option 3), and Sync Q7 to Q11 are answered for both. Folder sync just has no live editing, sharing or presence.*

**Q3. Is there a web app?** A server could serve Stickler in a browser, which would make sharing with someone who doesn't have a Mac or Android phone possible.
*Suggestion: not in the first version. Leave room for it: Automerge runs in the browser, and the API doesn't assume a native client.*

## Accounts

**Q4. How do people get accounts?** The spec only says devices sign in.
*Suggestion: the admin creates invite links (one use, 7 days) from a small admin page the server serves at `/admin`, or with `docker exec stickler-server stickler-server invite`. Opening the link sets a username and password. The admin can also reset passwords and disable accounts. Open sign-up only with `STICKLER_ALLOW_SIGNUP`.*

**Q5. Do you want two-factor sign-in or passkeys?** It's a self-hosted server, probably reachable from the internet so phones can sync away from home.
*Suggestion: not in the first version, but rate limiting from day one. Passkeys could come later; they fit "username, then password" with one more screen.*

## Connecting

**Q6. Should the server do HTTPS itself?** A reverse proxy is the usual answer, but it's an extra step for someone who just wants to run one container. And on a home network, people often use plain HTTP or a self-signed certificate.
*Suggestion: HTTPS through a reverse proxy, documented. Devices refuse plain `http://` except to a private address (192.168.x.x, 10.x.x.x, `.local`), and then warn once. For a self-signed certificate, show its fingerprint and let the person trust it for that server only (pinned, never all certificates).*

**Q7. Should devices find a server on the local network on their own?** "Once it's found" could mean a search.
*Suggestion: also advertise the server over Bonjour (`_stickler._tcp`) when the container runs with host networking, and list servers found nearby under the address field. Typing an address always works.*

**Q8. Can one device be signed in to more than one account or server?**
*Suggestion: no. One sync destination per device, as with folders (Sync Q25).*

**Q9. What happens to notes when a device switches from folder sync to the server, or back?**
*Suggestion: the same as joining for the first time (step 5 of "Connecting"): show the upload and download summary, back up, and merge. The old folder is left as it was.*

## Sharing

**Q10. Is my split between shared and per-person fields right?** In particular: should `color` be per person (so I can make your shared note blue on my screen), and should folding be shared?
*Suggestion: as in "What's shared and what's yours": color shared, folding per person.*

**Q11. Can people share with groups, or share a whole tag or folder of notes?**
*Suggestion: single notes with single people for now. A shared tag would be a natural next step ("share everything tagged #family with Alex").*

**Q12. Can an editor reshare, and can the owner hand a note over?**
*Suggestion: only the owner shares. The owner can make someone else the owner, which makes the old owner an editor.*

**Q13. When a note is shared with you, does it open on your screen?** On the Mac, an active note has a window.
*Suggestion: no. It arrives as an active note without a window (`closed`), listed in All Notes, with a notification you can click to open it.*

**Q14. Should mentions or comments exist?** Google Docs-style collaboration often brings comments with it.
*Suggestion: no. Out of scope.*

## Limits and running it

**Q15. What happens when someone's image uploads would go over a quota, or an image is bigger than the server allows?**
*Suggestion: the image stays in the note on that device and shows a small "Not synced: too large" badge. The rest of the note syncs.*

**Q16. How many people and notes should one server handle?**
*Suggestion: design for a family or a small team: up to about 50 accounts and 10,000 notes each, on a Raspberry Pi 4. SQLite is plenty for that. Load a note's document into memory only while a device has it open or is syncing it.*

**Q17. Should the server's notes be end-to-end encrypted?** With a server that merges, the server has to be able to read the changes it merges, unless the clients do all the merging and the server only relays encrypted blobs, which makes sharing and catch-up much harder.
*Suggestion: no end-to-end encryption on the server. It's self-hosted, so the person running it is trusted, and connections are HTTPS. Say so plainly in Settings ▸ Sync: "Notes on this server can be read by whoever runs it." Encrypt `/data` at rest with the host's disk encryption if needed.*

**Q18. How does the server get updated, and what if a device is older than the server?**
*Suggestion: pull a new image and restart. The protocol version (see "The API") keeps old devices working for a year. Devices show "The server needs updating" or "Update Stickler to keep syncing" when they've drifted too far apart, and keep saving locally either way.*

## Smaller things

**Q19. Does anything about the note itself change because it's shared?** For example, should a note show who last edited each paragraph?
*Suggestion: no, apart from the presence circles and cursors. Version History covers "who changed this".*

**Q20. What does the sync indicator in a note show?** The Sync spec gives a note an indicator in the bottom right (Sync Q1 to Q3).
*Suggestion: the same indicator and states, plus the presence circles while others are in the note. "Offline · changes saved here" matters most for live notes, since you might think others can see your typing.*

**Q21. Should settings sync through the server?**
*Suggestion: yes, the same settings as Sync Q15, stored per account.*
