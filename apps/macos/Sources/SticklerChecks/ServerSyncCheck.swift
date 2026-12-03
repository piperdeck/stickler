import Foundation
@testable import SticklerCore
@testable import SticklerSync

/// `swift run SticklerChecks server-sync <address> <username> <password>`: two Macs' engines, each with
/// its own notes folder and the real `automerge-repo-swift` transport, sync through a running Stickler
/// Server (`apps/server/CLAUDE.md` runs one). Not in the default checks, since it needs the server.
@MainActor
enum ServerSyncCheck {
    @MainActor final class Mac {
        let store: NoteStore
        let engine: SyncEngine
        let transport = RepoTransport()

        init(_ api: ServerAPI, _ session: ServerAPI.Session) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stickler-server-sync-\(UUID().uuidString)")
            store = NoteStore(directory: folder)
            store.load()
            engine = SyncEngine(store: store, server: api, transport: transport, author: .init(user: session.user.username, device: session.device.id),
                                directory: SyncEngine.directory(besideNotesIn: folder), imagesDirectory: folder.appendingPathComponent("Images"))
            engine.start()
        }
    }

    static func signIn(_ base: URL, _ username: String, _ password: String, _ name: String) async throws -> Mac {
        let api = ServerAPI(base: base)
        let session = try await api.signIn(username: username, password: password, deviceName: name, appVersion: "checks")
        api.token = session.token
        let mac = Mac(api, session)
        try await mac.transport.connect(to: base, token: session.token)
        return mac
    }

    /// Waits up to `seconds` for `condition`, letting the main queue run.
    static func until(_ seconds: Double, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return condition()
    }

    static func run(_ args: [String]) throws {
        guard args.count == 3, let base = ServerAPI.address(args[0]) else {
            print("usage: SticklerChecks server-sync <address> <username> <password>")
            exit(2)
        }
        var a: Mac!, b: Mac!
        try wait {
            a = try await signIn(base, args[1], args[2], "Checks A")
            b = try await signIn(base, args[1], args[2], "Checks B")
        }
        func step(_ what: String, _ ok: Bool) {
            print(ok ? "✓ \(what)" : "✗ \(what)")
            if !ok { failures.append(what) }
        }

        var note = Note(text: "Synced through the server \(UUID().uuidString.prefix(6))\nfirst line")
        a.store.save(note)
        try wait { try await a.engine.catchUp() }
        try wait { try await b.engine.catchUp() }
        step("a note made on A downloads to B", until(10) { b.store.note(note.id)?.text == note.text })

        note.text += "\nadded on A"
        note.modifiedAt = Date()
        a.store.save(note)
        step("an edit on A arrives on B live", until(10) { b.store.note(note.id)?.text == note.text })

        var other = b.store.note(note.id)!
        other.text = "B was here. " + other.text
        other.modifiedAt = Date()
        b.store.save(other)
        note.text += " and more"
        note.modifiedAt = Date()
        a.store.save(note)
        step("edits on both at once merge the same on both",
             until(10) { a.store.note(note.id)?.text == "B was here. " + note.text && b.store.note(note.id)?.text == a.store.note(note.id)?.text })

        // As in the app: to the Trash first (everyone's, since A owns it), then out of it.
        note = a.store.note(note.id)!
        note.trashedAt = Date()
        a.store.save(note)
        step("trashing it on A trashes it on B", until(10) { b.store.note(note.id)?.isTrashed == true })
        a.store.delete(note.id)
        step("deleting it on A deletes it on the server", until(10) { (try? awaitResult { try await a.engine.server.notes() })?.contains { $0.uuid == note.id } == false })
        try wait { try await b.engine.catchUp() }
        step("and B's copy goes on catching up", b.store.note(note.id) == nil)

        print(failures.isEmpty ? "✓ server sync" : "✗ \(failures.count) failed")
        exit(failures.isEmpty ? 0 : 1)
    }

    static func awaitResult<T>(_ work: @escaping @MainActor () async throws -> T) throws -> T {
        var result: T?
        try wait { result = try await work() }
        return try require(result)
    }
}
