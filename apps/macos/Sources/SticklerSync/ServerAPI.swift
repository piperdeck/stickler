import Foundation

/// Stickler Server's HTTP API (`format/SyncFormat.md`, "Protocol"), one call per endpoint the Mac uses.
public final class ServerAPI: @unchecked Sendable {
    /// The protocol version this app speaks.
    public static let protocolVersion = 1

    public let base: URL
    public var token: String?
    private let session: URLSession

    public init(base: URL, token: String? = nil, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.session = session
    }

    // MARK: Addresses

    /// The server's address as typed: `notes.example.com`, `host:8443`, `https://host/stickler` or an IP
    /// address. With no scheme it's `https://`. Nil when it isn't an address at all.
    public static func address(_ typed: String) -> URL? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Whether plain HTTP may go to this host: only a private address (spec, "Encrypted and unencrypted connections").
    public static func isPrivate(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".ts.net") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 100 && (64...127).contains(parts[1]))
    }

    // MARK: Models

    public struct Info: Codable, Sendable { public let name: String; public let version: String; public let protocols: [Int]; public let allowsHttp: Bool }

    public struct Profile: Codable, Equatable, Sendable {
        public let username: String
        public let displayName: String
        public let color: String
        public let photo: String?
    }

    public struct Me: Codable, Sendable {
        public let username: String
        public let displayName: String
        public let color: String
        public let photo: String?
        public let admin: Bool
        public let mustChangePassword: Bool
        public let quota: Int?
        public let used: Int
    }

    public struct Device: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public let platform: String
        public let appVersion: String?
        public let lastSeen: String?
        public let current: Bool?
    }

    public struct Share: Codable, Equatable, Sendable {
        public let user: Profile
        public let role: String
    }

    public struct Session: Codable, Sendable { public let token: String; public let device: Device; public let user: Me }

    public struct NoteEntry: Codable, Equatable, Sendable {
        public let id: String
        public let document: String
        public let role: String
        public let personalDocument: String
        public let owner: Profile?
        public var uuid: UUID? { UUID(uuidString: id) }
        public init(id: String, document: String, role: String, personalDocument: String, owner: Profile?) {
            self.id = id; self.document = document; self.role = role; self.personalDocument = personalDocument; self.owner = owner
        }
    }

    /// An error the server answered with, or a failure to reach it, in words to show.
    public struct Failure: Error, LocalizedError, Sendable {
        public let status: Int
        public let code: String
        public let message: String
        public var errorDescription: String? { message }
        public init(status: Int, code: String, message: String) { self.status = status; self.code = code; self.message = message }
    }

    // MARK: Calls

    public func info() async throws -> Info {
        do {
            let info: Info = try await request("GET", "api/info")
            guard info.protocols.contains(Self.protocolVersion) else {
                throw Failure(status: 426, code: "app_too_old", message: "This is a Stickler Server, but it needs a newer version of Stickler.")
            }
            return info
        } catch let failure as Failure where failure.status == 404 || failure.code == "not_json" {
            throw Failure(status: failure.status, code: "no_server", message: "No server at this address.")
        }
    }

    public func signIn(username: String, password: String, deviceName: String, appVersion: String) async throws -> Session {
        try await request("POST", "api/sessions", ["username": username, "password": password, "deviceName": deviceName,
                                                   "platform": "macOS", "appVersion": appVersion, "protocol": Self.protocolVersion])
    }

    public func acceptInvite(code: String, username: String, displayName: String, password: String, deviceName: String, appVersion: String) async throws -> Session {
        let code = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
        return try await request("POST", "api/invites/\(code)/accept", ["username": username, "displayName": displayName, "password": password,
                                                                        "deviceName": deviceName, "platform": "macOS", "appVersion": appVersion,
                                                                        "protocol": Self.protocolVersion])
    }

    public func me() async throws -> Me { try await request("GET", "api/me") }
    public func devices() async throws -> [Device] { try await request("GET", "api/devices") }
    public func signOut() async throws { try await send("DELETE", "api/devices/current") }
    public func renameDevice(_ name: String) async throws { try await send("PATCH", "api/devices/current", ["name": name]) }
    public func signOut(device id: String) async throws { try await send("DELETE", "api/devices/\(id)") }
    public func changePassword(current: String, new: String) async throws { try await send("POST", "api/password", ["current": current, "new": new]) }
    /// Changes the profile: only what's given. `photo` is PNG or JPEG data, or `.some(nil)` to remove it.
    public func updateProfile(displayName: String? = nil, color: String? = nil, photo: Data?? = nil) async throws {
        var body: [String: Any] = [:]
        if let displayName { body["displayName"] = displayName }
        if let color { body["color"] = color }
        if let photo { body["photo"] = photo?.base64EncodedString() ?? NSNull() }
        try await send("PATCH", "api/me", body)
    }
    public func users(matching query: String) async throws -> [Profile] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        return try await request("GET", "api/users?query=\(q)")
    }
    public func shares(of id: UUID) async throws -> [Share] { try await request("GET", "api/notes/\(id.uuidString.lowercased())/shares") }
    /// Shares a note, changes someone's role in it (`editor`, `viewer`), or makes them its owner (`owner`).
    public func share(_ id: UUID, with username: String, role: String) async throws -> [Share] {
        try await request("PUT", "api/notes/\(id.uuidString.lowercased())/shares", ["username": username, "role": role])
    }
    public func unshare(_ id: UUID, from username: String) async throws {
        let name = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        try await send("DELETE", "api/notes/\(id.uuidString.lowercased())/shares/\(name)")
    }
    /// Something at a path the server gave (a profile's `photo`), under the server's address.
    public func data(at path: String) async throws -> Data {
        let root = URL(string: base.absoluteString.hasSuffix("/") ? base.absoluteString : base.absoluteString + "/")!
        guard let url = URL(string: String(path.drop { $0 == "/" }), relativeTo: root) else { throw Failure(status: 0, code: "bad_path", message: "") }
        var req = URLRequest(url: url)
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return try await perform(req).0
    }
    public func notes() async throws -> [NoteEntry] { try await request("GET", "api/notes") }
    public func register(_ id: UUID) async throws -> NoteEntry { try await request("POST", "api/notes", ["id": id.uuidString.lowercased()]) }
    public func delete(_ id: UUID) async throws { try await send("DELETE", "api/notes/\(id.uuidString.lowercased())") }

    /// Uploads an image by its note-format name. False when the server already had it.
    @discardableResult
    public func upload(image name: String, data: Data) async throws -> Bool {
        var req = try urlRequest("PUT", "api/images/\(name)")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        return try await perform(req).1 == 201
    }

    public func image(_ name: String) async throws -> Data { try await perform(urlRequest("GET", "api/images/\(name)")).0 }

    // MARK: Plumbing

    /// A URL under the server's address, which may have a path of its own (`https://host/stickler`).
    public func url(_ path: String) -> URL {
        let parts = path.split(separator: "?", maxSplits: 1)
        let url = base.appendingPathComponent(String(parts[0]))
        guard parts.count == 2, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.percentEncodedQuery = String(parts[1])
        return components.url ?? url
    }

    private func urlRequest(_ method: String, _ path: String, _ body: [String: Any]? = nil) throws -> URLRequest {
        var req = URLRequest(url: url(path))
        req.httpMethod = method
        req.timeoutInterval = 30
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return req
    }

    private func request<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> T {
        let (data, _) = try await perform(urlRequest(method, path, body))
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw Failure(status: 200, code: "not_json", message: "The server answered with something Stickler doesn't understand.")
        }
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws {
        _ = try await perform(urlRequest(method, path, body))
    }

    private func perform(_ req: URLRequest) async throws -> (Data, Int) {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) } catch let error as URLError {
            switch error.code {
            case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
                throw Failure(status: 0, code: "untrusted", message: "The server's certificate isn't trusted.")
            case .appTransportSecurityRequiresSecureConnection:
                throw Failure(status: 0, code: "https_required", message: "This server doesn't accept unencrypted connections.")
            default:
                throw Failure(status: 0, code: "offline", message: "Can't reach this address.")
            }
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let code = json?["error"] as? String ?? (status == 404 ? "not_found" : "http_\(status)")
            let message = json?["message"] as? String ?? (status == 404 ? "No server at this address." : "The server answered with an error (\(status)).")
            throw Failure(status: status, code: code, message: message)
        }
        return (data, status)
    }
}
