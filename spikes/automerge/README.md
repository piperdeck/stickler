# Automerge spike

Step 1 of "Building it" in `specs/Stickler Server.md`: do Stickler notes survive Automerge, in both bindings and between them? Run everything with `./run.sh` (needs Xcode's Swift, Node, and Android Studio's JDK).

- `swift/`: `automerge-swift` 0.7.2 and `automerge-repo-swift` 0.3.2, as the Mac would use them.
- `jvm/`: `automerge-java` 0.0.9 (`org.automerge:automerge`, which includes `org.automerge.repo`, plus `automerge-websocket`), in Kotlin on the JVM, using the Android app's `AppleJson` writer. The jar includes native libraries for macOS, Linux and Windows. On Android the same Java code loads `aarch64-linux-android` from `androidnative`, which wasn't run on a device.
- `server/`: the smallest `automerge-repo` 2.5.6 sync server (Node), with `get.mjs`/`put.mjs` as reference clients.

Both sides use the same throwaway mapping (`Mapping.swift`, `Mapping.kt`). `text` is an Automerge text with marks for bold, italic, strikethrough and highlights. Objects are kept in lists, each with a cursor and its other fields. Every other key is a plain value. The real mapping is step 2.

## Results

All checks pass on 2026-12-03.

| Check | Result |
| --- | --- |
| Every fixture → document → note, on each side, in memory and after save and load | Same bytes, except that range lists come back sorted (see 1) |
| Swift's saved documents loaded on the JVM, and the JVM's loaded in Swift, for every fixture | Same bytes |
| A Swift edit (delete a link chip, bold a word) merged with a JVM edit ("🎉 " at the start) | Merged. Every object moves with its U+FFFC, and the bold moves by the emoji's 2 UTF-16 units |
| Swift → server → JVM, then the JVM's edit → server → Swift | Same bytes on the JVM, and Swift receives the JVM's edit |
| Presence (ephemeral messages) | Not shown on either side (see 3 and 4) |

## What step 2 and later need to know

1. **Range order isn't kept.** Marks come back in text order, with touching runs of the same mark joined. `text.json` has bold `[41,4]` before `[2,9]`, so it comes back reordered. Either the format's ranges become canonical (sorted, joined), which is simplest, or the "byte for byte" fixture rule allows for it.
2. **Swift can't rebuild a saved cursor.** `Cursor` has no public initializer in 0.7.2 or on main. The spike reinterprets its bytes (`unsafeBitCast`, marked `shortcut:`). Before step 2: get `init(bytes:)` upstream (it's tiny), or anchor objects differently, for example a one-character mark on the object's U+FFFC whose value is the object's ID. That works in both bindings today, and when the character is deleted the object goes with it.
3. **Offsets are in code points on both platforms in practice, not only on Android.** `Document(textEncoding: .utf16)` works for a document the Mac creates. But `Document(bytes)` takes no encoding (loaded documents report `unicodeScalar`), and `automerge-repo-swift` creates and loads its documents with the default. So both apps convert offsets in one place. The spike's `Offsets` does it on each side, and the emoji fixtures pass.
4. **Presence.** `org.automerge.repo` 0.0.9 has no public API to send or receive ephemeral messages (it handles them internally). `automerge-repo-swift` has `Repo.send(count:sessionId:documentId:data:)`, but in this spike no ephemeral frame left the client (the server's raw socket log shows only `join` and `sync`). Not debugged further. So presence needs its own channel on Android, and maybe on the Mac: the "own messages over the same WebSocket" fallback in "The API".
5. **Save a note as one change.** Filling a repo's document in place made `automerge-repo-swift` send one sync message per change (137 for `objects.json`). The server's copy then stayed in `loading` and never answered, until it timed out after 60 s and crashed the stock server (an unhandled rejection). Building the note in a document and handing it over whole (`repo.import`), or a single transaction per save, syncs in one message. The real server must survive that timeout.
6. **IDs.** A repo document ID is 16 bytes (`DocumentId(UUID)` in Swift, `DocumentId.fromBytes` in Java), so a note's document can take the note's own UUID. Then nothing has to map one to the other.
7. **Versions.** `automerge-swift`'s newest release is 0.7.2 (Dec 2025). Its core update to 0.12 is only on main. The spec's table said 0.6.1 with core 0.12.
8. `automerge-repo-swift` force-unwraps `Bundle.main.bundleIdentifier` in its logger, so a bare command-line tool needs an embedded Info.plist (see `Package.swift`). The Mac app is unaffected.

## Not checked

- `automerge-java` on an Android device. The JVM run uses the same Java API with the macOS native library.
- Sync through the server with Java as the first writer, and live editing (several edits in flight at once).
- Version History reads (`fork(heads)` / `forkAt`).
