# Automerge spike

Step 1 of "Building it" in `specs/Stickler Server.md`: do Stickler notes survive Automerge, in both bindings and between them? Run everything with `./run.sh` (needs Xcode's Swift, Node, and Android Studio's JDK).

- `swift/`: `automerge-swift` 0.7.2 and `automerge-repo-swift` 0.3.2, as the Mac would use them.
- `jvm/`: `automerge-java` 0.0.9 (`org.automerge:automerge`, which includes `org.automerge.repo`, plus `automerge-websocket`), in Kotlin on the JVM, using the Android app's `AppleJson` writer. The jar includes native libraries for macOS, Linux and Windows. On Android the same Java code loads `aarch64-linux-android` from `androidnative`, which wasn't run on a device.
- `server/`: the smallest `automerge-repo` 2.5.6 sync server (Node), with `get.mjs`/`put.mjs` as reference clients.

Both sides use the same throwaway mapping (`Mapping.swift`, `Mapping.kt`). `text` is an Automerge text with marks for bold, italic, strikethrough and highlights. Each object is placed by a one-character mark `obj:<id>` on its U+FFFC (or on its paragraph's first character), with its other fields in a map by that ID. Every other key is a plain value. The real mapping is step 2.

## Results

All checks pass on 2026-12-03.

| Check | Result |
| --- | --- |
| Every fixture → document → note, on each side, in memory and after save and load | Same bytes |
| Swift's saved documents loaded on the JVM, and the JVM's loaded in Swift, for every fixture | Same bytes |
| A Swift edit (delete a link chip, bold a word) merged with a JVM edit ("🎉 " at the start) | Merged. The deleted chip's object is gone, every other object stays on its U+FFFC, the bold moves by the emoji's 2 UTF-16 units, and the anchor still starts its heading |
| Swift → server → JVM, then the JVM's edit → server → Swift | Same bytes on the JVM, and Swift receives the JVM's edit |
| A fold saved as a cursor in a personal document, made on one side and read on the other | Swift's and Java's cursors for the same character have the same bytes, and each finds the paragraph and follows it through edits (needs `Cursor(bytes:)`, see 2) |
| Presence (ephemeral messages) | Not shown on either side (see 4) |

"Same bytes" uses each side's own writer. Swift's `JSONSerialization` writes `0.1` as `0.10000000000000001` (the Mac app uses `JSONEncoder`, which doesn't), and `legacy.json` is in an old form on purpose, so those two differ from their files in the same way on both sides of each comparison.

## What it found, and what was decided

1. **Order isn't kept.** Marks come back in text order with touching runs joined, and objects keyed by ID come back in whatever order you sort them. **Decided:** the format's canonical order is text order, with touching ranges joined (`format/NoteFormat.md`, "JSON"). Both apps already save that way. Two hand-written fixtures (`text.json`, `unknown.json`) weren't in it and have been reordered.
2. **Swift can't rebuild a saved cursor.** `Cursor` has no public initializer in 0.7.2 or on main. **Decided:** objects are placed by one-character marks, which both bindings support and which delete the object with its character. That's what the mapping here does. Folded paragraphs still need cursors, since they live in the personal document, so `swift/Package.swift` pins `automerge-swift` to 72d288c: 0.7.2 plus a public `Cursor(bytes:)`, on branch `stickler/0.7.2-cursor-bytes` of our fork, github.com/piperdeck/automerge-swift (Q29 in the spec). A SwiftPM mirror (`swift/.swiftpm/configuration/mirrors.json`) sends the upstream URL to the fork, so `automerge-repo-swift`'s own dependency on it resolves to the same package without an identity conflict.
3. **Offsets are in code points on both platforms, not only on Android.** `Document(bytes)` takes no encoding (loaded documents report `unicodeScalar`), and `automerge-repo-swift` makes and loads its documents with the default. **Decided:** both apps convert offsets in one place, as `Offsets` does here, and the emoji fixtures pass.
4. **Presence.** `org.automerge.repo` 0.0.9 has no public API for ephemeral messages. `automerge-repo-swift` has `Repo.send(count:sessionId:documentId:data:)`, but no ephemeral frame left the client here (the server's raw socket log shows only `join` and `sync`). **Decided:** presence and notices get their own WebSocket, `/api/live`, since the repo libraries own `/api/ws` and drop message types they don't know.
5. **A burst of separate changes stalls the stock server.** Filling a repo's document in place sent one sync message per change (137 for `objects.json`), and the server's copy stayed in `loading` until it timed out after 60 s, crashing the stock server (an unhandled rejection). **Decided:** a save is one change, and our server gives up on a stuck document without crashing. Here `repo-put` imports a finished document instead.
6. **IDs.** A repo document ID is 16 bytes (`DocumentId(UUID)` in Swift, `DocumentId.fromBytes` in Java), so a note's document can take the note's own UUID.
7. **Versions.** `automerge-swift`'s newest release is 0.7.2 (Dec 2025). Its core update to 0.12 is only on main.
8. `automerge-repo-swift` force-unwraps `Bundle.main.bundleIdentifier` in its logger, so a bare command-line tool needs an embedded Info.plist (see `Package.swift`). The Mac app is unaffected.

## Live editing through Stickler Server

`./live-edit.sh` (2026-12-03, after step 3) runs the server's container with two accounts. Piper owns a note on the Swift client and shares it with Alex, who edits on the JVM client. Then both type into the same spot at once, one character per change (`repo-type`), for about two overlapping seconds. Swift's text, Java's and the server's own copy (from `stickler-server export`) come out identical, each person's typing is in one piece, emoji included, and the rest of the note is untouched. It found two things the apps need:

1. **`reconnectOnError: false` drops the connection after one message** in `automerge-repo-swift` 0.3.2: its receive loop is `repeat … while reconnectOnError`, so it reads one message and ends, and everything sent afterwards fails with "Attempt to send a message without a connection". Uploading and reading in one go (`repo-put`, `repo-get`) never noticed. Use `WebSocketProvider(.default)`. It also has `connect(to: URLRequest)`, so the Mac can send its token as a header.
2. **A caret has to stay on the character before it**, the one just typed. Kept as a cursor on the character after it (`repo-type`'s first version), two people typing at the same spot interleave letter by letter: each new letter goes in before that character, so after the other person's latest one. They still converge, but into nonsense. With each caret on the character before it, each person's run stays whole.

## Not checked

- `automerge-java` on an Android device. The JVM run uses the same Java API with the macOS native library.
- Sync through the server with Java as the first writer.
- Version History reads (`fork(heads)` / `forkAt`).
