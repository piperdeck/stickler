import Automerge
import AutomergeRepo
import Foundation

/// Documents synced with Stickler Server's `/api/ws` through `automerge-repo-swift`. The repo keeps no
/// storage of its own: the engine writes each document beside its note.
public final class RepoTransport: DocumentTransport, @unchecked Sendable {
    // A document the server doesn't answer for in 30 s isn't coming.
    private let repo = Repo(sharePolicy: .agreeable, maxResolveFetchIterations: 30)
    // Not `reconnectOnError: false`, which drops the connection after one message (spec, "Automerge support").
    private let socket = WebSocketProvider(.default)
    private var added = false

    public init() {}

    /// Opens the socket. The server makes each connection a new peer, so every connection starts a fresh sync.
    public func connect(to base: URL, token: String) async throws {
        if !added {
            await repo.addNetworkAdapter(adapter: socket)
            added = true
        }
        var components = URLComponents(url: base.appendingPathComponent("api/ws"), resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        try await socket.connect(to: request)
    }

    public func disconnect() async { await socket.disconnect() }

    public func add(_ doc: Document, id: String) async throws -> Document {
        guard let docId = DocumentId(id) else { throw ServerAPI.Failure(status: 0, code: "bad_document", message: "Bad document ID \(id)") }
        return try await repo.import(handle: DocHandle(id: docId, doc: doc)).doc
    }

    public func fetch(id: String) async throws -> Document {
        guard let docId = DocumentId(id) else { throw ServerAPI.Failure(status: 0, code: "bad_document", message: "Bad document ID \(id)") }
        return try await repo.find(id: docId).doc
    }

    public func remove(id: String) async {
        guard let docId = DocumentId(id) else { return }
        try? await repo.delete(id: docId)
    }
}
