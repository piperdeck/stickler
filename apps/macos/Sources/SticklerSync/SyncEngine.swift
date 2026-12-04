import Automerge
import Combine
import Foundation
import SticklerCore

/// The calls the engine makes to the server; `ServerAPI` in the app, a fake in the checks.
public protocol SyncServer: AnyObject, Sendable {
    func notes() async throws -> [ServerAPI.NoteEntry]
    func register(_ id: UUID) async throws -> ServerAPI.NoteEntry
    func delete(_ id: UUID) async throws
    func upload(image name: String, data: Data) async throws -> Bool
    func image(_ name: String) async throws -> Data
}

extension ServerAPI: SyncServer {}

/// What keeps documents in sync with the server: `automerge-repo-swift` in the app (`RepoTransport`),
/// a fake in the checks. A folder of documents could be another one later (spec, "Later").
public protocol DocumentTransport: AnyObject, Sendable {
    /// Starts syncing a document this device has. Returns the document to use from then on (the same
    /// one, or the one the transport already had, with this one merged in).
    func add(_ doc: Document, id: String) async throws -> Document
    /// A document the server has and this device doesn't.
    func fetch(id: String) async throws -> Document
    /// Stops syncing a document.
    func remove(id: String) async
}

/// Told about notes changing underneath an open window.
@MainActor public protocol SyncEngineDelegate: AnyObject {
    /// Write any edits waiting in the note's window to the store now, before the note changes.
    func flushEdits(to id: UUID)
    /// The note changed on another device (or person's): show it.
    func noteDidArrive(_ note: Note)
    /// A note someone shared with this person, arriving for the first time with no personal values yet:
    /// gives it this person's own, as for a new note (spec, "What's shared and what's yours").
    func sharedNoteArrives(_ note: Note) -> Note
}

extension SyncEngineDelegate {
    /// Without a window (`closed`), as "Receiving a shared note" says.
    public func sharedNoteArrives(_ note: Note) -> Note { note.moved(to: .active) }
}

/// Keeps the notes in a `NoteStore` in sync with Stickler Server (spec, "When changes go up and come down").
///
/// Each note on the server has its shared document and this person's personal document, kept in
/// `Notes/Sync/` beside the note files. Each save of a note is written into them as one change
/// (`NoteSync.save`), which the transport sends up; changes that come down are rendered back into the
/// note. Documents are written to disk on every change, so nothing waiting to go up is lost by
/// quitting while offline. On each connection, `catchUp()` matches the device's notes with the server's.
@MainActor public final class SyncEngine {
    public let store: NoteStore
    public let server: SyncServer
    public let transport: DocumentTransport
    public let author: NoteSync.Author
    public weak var delegate: SyncEngineDelegate?
    /// Where the documents and the engine's own state are kept.
    public let directory: URL
    public let imagesDirectory: URL

    /// What the engine remembers between launches.
    struct State: Codable {
        /// The server's entry for every note it has given this device.
        var entries: [UUID: ServerAPI.NoteEntry] = [:]
        /// Notes deleted here while offline, to delete on the server when it's back.
        var pendingDeletes: Set<UUID> = []
        /// Images the server has.
        var uploaded: Set<String> = []
        /// Notes whose syncing is paused on this device (spec, "The sync indicator in a note").
        var paused: Set<UUID> = []

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entries = try c.decode([UUID: ServerAPI.NoteEntry].self, forKey: .entries)
            pendingDeletes = try c.decode(Set<UUID>.self, forKey: .pendingDeletes)
            uploaded = try c.decode(Set<String>.self, forKey: .uploaded)
            paused = try c.decodeIfPresent(Set<UUID>.self, forKey: .paused) ?? []
        }
    }

    private(set) var state = State()
    private var docs: [UUID: (shared: Document, personal: Document)] = [:]
    /// A paused note's documents the transport holds, while `docs` has forks of them that edits go into.
    private var pausedFrom: [UUID: (shared: Document, personal: Document)] = [:]
    /// Each note's documents' heads when the engine last wrote or read them, to tell others' changes from its own.
    private var seen: [UUID: [Set<ChangeHash>]] = [:]
    private var watchers: [UUID: AnyCancellable] = [:]
    /// Documents the transport already holds (fetched from it, or added): adding one again would merge it into itself.
    private var attached: Set<String> = []
    private var pendingRenders: Set<UUID> = []
    /// While the engine itself saves a note into the store.
    private var applying = false
    private var connected = false
    private var observer: NSObjectProtocol?

    public init(store: NoteStore, server: SyncServer, transport: DocumentTransport, author: NoteSync.Author,
                directory: URL, imagesDirectory: URL) {
        self.store = store
        self.server = server
        self.transport = transport
        self.author = author
        self.directory = directory
        self.imagesDirectory = imagesDirectory
    }

    public static func directory(besideNotesIn notes: URL) -> URL { notes.appendingPathComponent("Sync", isDirectory: true) }

    // MARK: Starting and stopping

    /// Loads the documents from disk and starts following saves. Works offline: changes queue in the documents.
    public func start() {
        if let data = try? Data(contentsOf: stateURL), let saved = try? JSONDecoder().decode(State.self, from: data) { state = saved }
        for id in state.entries.keys {
            guard let shared = try? Data(contentsOf: url(id, personal: false)).document,
                  let personal = try? Data(contentsOf: url(id, personal: true)).document else { continue }
            hold(id, shared: shared, personal: personal)
        }
        observer = NotificationCenter.default.addObserver(forName: .noteStoreDidChange, object: store, queue: nil) { [weak self] n in
            guard let id = n.userInfo?["id"] as? UUID else { return }
            MainActor.assumeIsolated { self?.storeDidChange(id) }
        }
    }

    public func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        watchers.removeAll()
        connected = false
    }

    /// Every note's documents, and the engine's state, removed from disk (signing out).
    public func forget() {
        stop()
        try? FileManager.default.removeItem(at: directory)
        docs.removeAll()
        state = State()
    }

    /// Notes the server lists that this person doesn't own.
    public var notesSharedWithMe: [UUID] { state.entries.filter { $0.value.role != "owner" }.map(\.key) }

    /// The note's role for this person, once the server has it: `owner`, `editor` or `viewer`.
    public func role(of id: UUID) -> String? { state.entries[id]?.role }
    /// Every note the server has listed for this account, as it last listed it.
    public var entries: [UUID: ServerAPI.NoteEntry] { state.entries }

    // MARK: Pausing

    public var pausedNotes: Set<UUID> { state.paused }

    /// Stops the note's changes going up or coming down on this device: its edits go into forks of its
    /// documents, which the transport doesn't hold. It stays paused across launches.
    public func pause(_ id: UUID) {
        guard state.paused.insert(id).inserted else { return }
        if let pair = docs[id] {
            pausedFrom[id] = pair
            docs[id] = (pair.shared.fork(), pair.personal.fork())
        }
        saveState()
    }

    /// Merges both ways, as after being offline: the edits made while paused go up, others' come down.
    public func resume(_ id: UUID) async {
        guard state.paused.remove(id) != nil else { return }
        saveState()
        if let forks = docs[id], let live = pausedFrom.removeValue(forKey: id) {
            do {
                try live.shared.merge(other: forks.shared)
                try live.personal.merge(other: forks.personal)
            } catch { NSLog("Stickler: couldn't merge note \(id)'s paused edits: \(error)") }
            // `seen` stays at the forks' heads, so what others changed while paused is rendered.
            docs[id] = live
            persist(id)
        } else if connected, state.entries[id] != nil, docs[id] != nil {
            // Paused since before this launch: the transport never had it.
            try? await attach(id)
        } else if connected, state.entries[id] == nil {
            try? await upload(id)
        }
        render(id)
    }

    // MARK: Catching up

    /// What connecting would do: notes to upload, and notes to download.
    public func plan() async throws -> (upload: Int, download: Int) {
        let remote = Set(try await server.notes().compactMap(\.uuid))
        let local = Set(store.notes.keys)
        return (local.subtracting(remote).count, remote.subtracting(local).count)
    }

    /// Matches this device's notes with the server's (spec, "Connecting", step 7): uploads the ones the
    /// server doesn't have, downloads the ones this device doesn't, and merges the ones both have.
    /// Run on every connection.
    public func catchUp() async throws {
        connected = true
        for id in state.pendingDeletes {
            try await server.delete(id)
            state.pendingDeletes.remove(id)
        }
        let list = try await server.notes()
        var remote: [UUID: ServerAPI.NoteEntry] = [:]
        for entry in list { if let id = entry.uuid { remote[id] = entry } }

        // Gone from the server while this device wasn't listening.
        for (id, entry) in state.entries where remote[id] == nil {
            if entry.role == "owner", let note = store.note(id), !note.isTrashed {
                // Never lose an owner's live note to a server that forgot it: upload it again.
                state.entries[id] = nil
                drop(id)
            } else {
                await remove(id)
            }
        }
        for (id, entry) in remote {
            state.entries[id] = entry
            if state.paused.contains(id), docs[id] != nil { continue }
            if docs[id] == nil {
                let shared = try await fetch(entry.document)
                let personal = try await fetch(entry.personalDocument)
                hold(id, shared: shared, personal: personal)
                if store.note(id) != nil {
                    writeIntoDocs(id)
                } else {
                    seen[id] = nil  // Nothing on this device has read them yet.
                }
                render(id)
            } else {
                try await attach(id)
                render(id)
            }
        }
        for id in store.notes.keys where remote[id] == nil && !state.paused.contains(id) { try await upload(id) }
        saveState()
        await syncImages()
    }

    /// The connection dropped: changes keep queueing in the documents.
    public func disconnected() { connected = false }

    /// The server has no entry for this note yet: registers it and sends its documents.
    private func upload(_ id: UUID) async throws {
        let entry: ServerAPI.NoteEntry
        do { entry = try await server.register(id) } catch let failure as ServerAPI.Failure where failure.code == "note_taken" {
            NSLog("Stickler: note \(id) belongs to another account on the server; not syncing it")
            return
        }
        state.entries[id] = entry
        let shared = try NoteSync.newSharedDocument()
        // The server made the personal document, so no two devices make one at once.
        let personal = try await fetch(entry.personalDocument)
        hold(id, shared: shared, personal: personal)
        writeIntoDocs(id)
        try await attach(id)
        saveState()
    }

    private func fetch(_ doc: String) async throws -> Document {
        let fetched = try await transport.fetch(id: doc)
        attached.insert(doc)
        return fetched
    }

    private func attach(_ id: UUID) async throws {
        guard let entry = state.entries[id], var pair = docs[id] else { return }
        if attached.insert(entry.document).inserted { pair.shared = try await transport.add(pair.shared, id: entry.document) }
        if attached.insert(entry.personalDocument).inserted { pair.personal = try await transport.add(pair.personal, id: entry.personalDocument) }
        if pair.shared !== docs[id]?.shared || pair.personal !== docs[id]?.personal { hold(id, shared: pair.shared, personal: pair.personal) }
    }

    /// Takes a note off this device: it was deleted for everyone, or this person was taken off it.
    public func remove(_ id: UUID) async {
        if let entry = state.entries[id] {
            attached.subtract([entry.document, entry.personalDocument])
            await transport.remove(id: entry.document)
            await transport.remove(id: entry.personalDocument)
        }
        state.entries[id] = nil
        drop(id)
        applying = true
        store.delete(id)
        applying = false
        saveState()
    }

    private func drop(_ id: UUID) {
        docs[id] = nil
        pausedFrom[id] = nil
        seen[id] = nil
        watchers[id] = nil
        try? FileManager.default.removeItem(at: url(id, personal: false))
        try? FileManager.default.removeItem(at: url(id, personal: true))
    }

    // MARK: Changes going up

    private func storeDidChange(_ id: UUID) {
        guard !applying else { return }
        if store.note(id) == nil {
            // Left the trash (or never had one): deleted for everyone if it's this person's, left otherwise.
            guard state.entries[id] != nil else { return }
            Task {
                await remove(id)
                do { try await server.delete(id) } catch {
                    state.pendingDeletes.insert(id)
                    saveState()
                }
            }
            return
        }
        if docs[id] != nil {
            writeIntoDocs(id)
            if connected { Task { await syncImages() } }
        } else if connected, state.entries[id] == nil, !state.paused.contains(id) {
            Task { try? await upload(id) }
        }
    }

    /// Writes the store's copy of the note into its documents, as one change made by this device.
    private func writeIntoDocs(_ id: UUID) {
        guard let note = store.note(id), let pair = docs[id], role(of: id) != "viewer" else { return }
        do {
            try NoteSync.save(note, to: pair.shared, personal: pair.personal, owner: role(of: id) != "editor", by: author)
        } catch {
            NSLog("Stickler: couldn't write note \(id) into its documents: \(error)")
            return
        }
        seen[id] = [pair.shared.heads(), pair.personal.heads()]
        persist(id)
    }

    // MARK: Changes coming down

    /// Keeps a note's documents, and renders them whenever someone else's changes arrive.
    private func hold(_ id: UUID, shared: Document, personal: Document) {
        docs[id] = (shared, personal)
        seen[id] = [shared.heads(), personal.heads()]
        // objectWillChange comes before the change: render once it's in.
        watchers[id] = shared.objectWillChange.merge(with: personal.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleRender(id) }
            }
        persist(id)
    }

    private func scheduleRender(_ id: UUID) {
        guard pendingRenders.insert(id).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingRenders.remove(id)
                self?.render(id)
            }
        }
    }

    /// Reads the note back from its documents into the store, if someone else changed them.
    func render(_ id: UUID) {
        guard !state.paused.contains(id), let pair = docs[id] else { return }
        guard seen[id] != [pair.shared.heads(), pair.personal.heads()] else { return }
        // The window's waiting edits go in first, so they merge rather than being overwritten.
        delegate?.flushEdits(to: id)
        guard let pair = docs[id] else { return }
        var note: Note
        do {
            note = try NoteSync.note(shared: pair.shared, personal: pair.personal, device: store.note(id))
            if store.note(id) == nil, role(of: id) != "owner", !NoteSync.hasPersonalValues(pair.personal) {
                note = delegate?.sharedNoteArrives(note) ?? note.moved(to: .active)
            }
        } catch {
            NSLog("Stickler: couldn't read note \(id) from its documents: \(error)")
            return
        }
        seen[id] = [pair.shared.heads(), pair.personal.heads()]
        persist(id)
        guard note != store.note(id) else { return }
        applying = true
        store.save(note)
        applying = false
        delegate?.noteDidArrive(note)
        if connected { Task { await syncImages() } }
    }

    // MARK: Images

    /// Uploads the images this device's notes use that the server doesn't have, and downloads the ones
    /// it's missing. An image the server refuses (too large, storage full) stays here.
    public func syncImages() async {
        let fm = FileManager.default
        let used = Set(store.notes.values.flatMap(\.imageFiles))
        for name in used.subtracting(state.uploaded) {
            let file = imagesDirectory.appendingPathComponent(name)
            if let data = try? Data(contentsOf: file) {
                do {
                    try await server.upload(image: name, data: data)
                    state.uploaded.insert(name)
                } catch { NSLog("Stickler: image \(name) not uploaded: \(error.localizedDescription)") }
            } else if let data = try? await server.image(name) {
                try? fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
                state.uploaded.insert(name)
            }
        }
        saveState()
    }

    // MARK: Disk

    private var stateURL: URL { directory.appendingPathComponent("state.json") }

    private func url(_ id: UUID, personal: Bool) -> URL {
        directory.appendingPathComponent("\(id.uuidString)\(personal ? ".personal" : "").automerge")
    }

    private func persist(_ id: UUID) {
        guard let pair = docs[id] else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try pair.shared.save().write(to: url(id, personal: false), options: .atomic)
            try pair.personal.save().write(to: url(id, personal: true), options: .atomic)
        } catch { NSLog("Stickler: couldn't save note \(id)'s documents: \(error)") }
    }

    private func saveState() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch { NSLog("Stickler: couldn't save sync state: \(error)") }
    }
}

private extension Data {
    var document: Document? { try? Document(self) }
}
