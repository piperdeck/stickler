import Foundation
import Security
import SticklerCore

/// This Mac's account on a Stickler Server, and its connection: signing in and out, the engine, and the
/// state Settings ▸ Sync shows (spec, "On a device").
@MainActor public final class SyncSession: ObservableObject {
    public static let shared = SyncSession()

    public struct Account: Codable, Equatable, Sendable {
        public var server: URL
        public var serverName: String
        public var username: String
        public var deviceID: String
        public var deviceName: String
    }

    public enum Status: Equatable, Sendable {
        case connected, connecting, offline
        case failed(String)
    }

    /// A sign-in waiting for the person to say what the first sync should do.
    public struct Pending: Sendable {
        public let account: Account
        let token: String
        public let upload: Int
        public let download: Int
        /// The server account has no notes yet: nothing to ask, just upload.
        public let serverIsEmpty: Bool
    }

    @Published public private(set) var account: Account?
    @Published public private(set) var status: Status = .offline
    @Published public private(set) var lastSynced: Date?
    @Published public private(set) var lastError: String?
    /// The notes on the server, with this person's role in each and its owner, as of the last catch-up.
    @Published public private(set) var notes: [UUID: ServerAPI.NoteEntry] = [:]
    /// Who else is in each note, from `/api/live`.
    @Published public private(set) var peers: [UUID: [Peer]] = [:]
    /// This person's profile, as the server last said it.
    @Published public private(set) var profile: ServerAPI.Profile?
    /// The account as `GET /api/me` last said: the profile, quota and storage used.
    @Published public private(set) var me: ServerAPI.Me?
    /// Notes paused on this Mac (spec, "The sync indicator in a note").
    @Published public private(set) var pausedNotes: Set<UUID> = []
    /// Profile photos fetched so far, by their path.
    @Published public private(set) var photos: [String: Data] = [:]
    private var fetchingPhotos: Set<String> = []
    private var token: String?

    public private(set) var engine: SyncEngine?
    private var store: NoteStore?
    private var imagesDirectory: URL?
    private weak var delegate: SyncEngineDelegate?
    private var transport: RepoTransport?
    private var live: LiveSocket?
    private var catchingUp = false

    private static let accountKey = "syncAccount"
    private static let keychainService = "Stickler Server"

    public static var deviceName: String { Host.current().localizedName ?? "Mac" }
    public static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    /// At launch: picks up where the last run left off, if this Mac is signed in.
    public func configure(store: NoteStore, imagesDirectory: URL, delegate: SyncEngineDelegate) {
        self.store = store
        self.imagesDirectory = imagesDirectory
        self.delegate = delegate
        guard let data = UserDefaults.standard.data(forKey: Self.accountKey),
              let saved = try? JSONDecoder().decode(Account.self, from: data) else { return }
        guard let token = Self.token(for: saved.server) else {
            status = .failed("Signed out. Sign in again to keep syncing.")
            account = saved
            return
        }
        start(saved, token: token)
    }

    // MARK: Signing in

    /// Looks for a server at a typed address (spec, "Connecting", step 3).
    public func lookUp(_ address: String) async throws -> (URL, ServerAPI.Info) {
        guard let url = ServerAPI.address(address) else {
            throw ServerAPI.Failure(status: 0, code: "bad_address", message: "That isn't an address.")
        }
        let insecure = url.scheme?.lowercased() == "http"
        if insecure, !ServerAPI.isPrivate(url) {
            throw ServerAPI.Failure(status: 0, code: "https_required",
                                    message: "Stickler only connects without encryption to a server on your own network.")
        }
        let info = try await ServerAPI(base: url).info()
        if insecure, !info.allowsHttp {
            throw ServerAPI.Failure(status: 403, code: "https_required", message: "This server doesn't accept unencrypted connections.")
        }
        return (url, info)
    }

    /// Signs in (or joins with an invite) and works out what the first sync will do. Nothing changes on
    /// this Mac until `begin(_:replace:)`.
    public func signIn(server: URL, info: ServerAPI.Info, username: String, password: String,
                       invite: (code: String, displayName: String)? = nil) async throws -> Pending {
        let api = ServerAPI(base: server)
        let session = if let invite {
            try await api.acceptInvite(code: invite.code, username: username, displayName: invite.displayName, password: password,
                                       deviceName: Self.deviceName, appVersion: Self.appVersion)
        } else {
            try await api.signIn(username: username, password: password, deviceName: Self.deviceName, appVersion: Self.appVersion)
        }
        api.token = session.token
        let remote = Set(try await api.notes().compactMap(\.uuid))
        let local = Set(store?.notes.keys.map { $0 } ?? [])
        let account = Account(server: server, serverName: info.name, username: session.user.username,
                              deviceID: session.device.id, deviceName: session.device.name)
        return Pending(account: account, token: session.token, upload: local.subtracting(remote).count,
                       download: remote.subtracting(local).count, serverIsEmpty: remote.isEmpty)
    }

    /// The person said no to the first sync: the new device token goes.
    public func cancel(_ pending: Pending) {
        let api = ServerAPI(base: pending.account.server, token: pending.token)
        Task { try? await api.signOut() }
    }

    /// The first sync (spec, "Connecting", steps 6 and 7): backs up the notes, then uploads and downloads.
    /// `replace` starts this Mac afresh with the server's notes.
    public func begin(_ pending: Pending, replace: Bool) throws {
        guard let store else { return }
        try backUp(store.directory)
        if replace { for id in Array(store.notes.keys) { store.delete(id) } }
        Self.setToken(pending.token, for: pending.account.server)
        if let data = try? JSONEncoder().encode(pending.account) { UserDefaults.standard.set(data, forKey: Self.accountKey) }
        start(pending.account, token: pending.token)
    }

    /// Copies the notes folder to `Backups/Notes <date>` beside it.
    private func backUp(_ notes: URL) throws {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let backups = notes.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        guard FileManager.default.fileExists(atPath: notes.path) else { return }
        try FileManager.default.copyItem(at: notes, to: backups.appendingPathComponent("Notes \(formatter.string(from: Date()))"))
    }

    // MARK: Connection

    private func start(_ account: Account, token: String) {
        guard let store, let imagesDirectory else { return }
        self.account = account
        self.token = token
        let api = ServerAPI(base: account.server, token: token)
        let transport = RepoTransport()
        let engine = SyncEngine(store: store, server: api, transport: transport,
                                author: .init(user: account.username, device: account.deviceID),
                                directory: SyncEngine.directory(besideNotesIn: store.directory), imagesDirectory: imagesDirectory)
        engine.delegate = delegate
        engine.start()
        notes = engine.entries
        pausedNotes = engine.pausedNotes
        self.transport = transport
        self.engine = engine
        status = .connecting
        Task {
            do { try await transport.connect(to: account.server, token: token) } catch { lastError = error.localizedDescription }
        }
        let live = LiveSocket(base: account.server, token: token)
        live.onConnected = { [weak self] up in
            MainActor.assumeIsolated {
                guard let self else { return }
                if up {
                    self.syncNow()
                    Task { await self.refreshAccount() }
                    for (note, ranges) in self.here { self.sendPresence(note, ranges) }
                } else {
                    self.peers = [:]
                    self.engine?.disconnected()
                    if case .failed = self.status {} else { self.status = .offline }
                }
            }
        }
        live.onMessage = { [weak self] message in MainActor.assumeIsolated { self?.received(message) } }
        live.open()
        self.live = live
    }

    private func received(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "hello":
            profile = Self.decode(message["user"])
            myDevice = (message["device"] as? [String: Any])?["id"] as? String
            return
        case "presence":
            guard let note = (message["note"] as? String).flatMap(UUID.init(uuidString:)), here[note] != nil, !pausedNotes.contains(note),
                  let user: ServerAPI.Profile = Self.decode(message["user"]),
                  let device = message["device"] as? [String: Any], let id = device["id"] as? String else { return }
            let ranges = (message["ranges"] as? [[Int]] ?? []).compactMap { $0.count == 2 ? NSRange(location: $0[0], length: $0[1]) : nil }
            let peer = Peer(device: id, deviceName: device["name"] as? String ?? "", user: user,
                            isMine: user.username == account?.username, ranges: ranges)
            var list = peers[note] ?? []
            if let i = list.firstIndex(where: { $0.device == id }) { list[i] = peer } else { list.append(peer) }
            peers[note] = list
            return
        case "left":
            guard let note = (message["note"] as? String).flatMap(UUID.init(uuidString:)), let device = message["device"] as? String else { return }
            peers[note]?.removeAll { $0.device == device }
            if peers[note]?.isEmpty == true { peers[note] = nil }
            return
        case "notice": break
        default: return
        }
        switch message["kind"] as? String {
        case "signedOut":
            stopConnection()
            status = .failed("Signed out. Sign in again to keep syncing.")
        case "locked":
            stopConnection()
            status = .failed("Your account is locked.")
        case "deleted", "removed":
            if let id = (message["note"] as? String).flatMap(UUID.init(uuidString:)) { Task { await engine?.remove(id) } }
        default:
            syncNow()
        }
    }

    /// Catches up with the server now (Sync Now, waking, reconnecting).
    public func syncNow() {
        guard let engine, !catchingUp else { return }
        catchingUp = true
        if status != .connected { status = .connecting }
        Task {
            defer { catchingUp = false }
            do {
                try await engine.catchUp()
                notes = engine.entries
                status = .connected
                lastSynced = Date()
                lastError = nil
            } catch let failure as ServerAPI.Failure where failure.code == "signed_out" {
                stopConnection()
                status = .failed("Signed out. Sign in again to keep syncing.")
            } catch {
                lastError = error.localizedDescription
                status = .offline
            }
        }
    }

    private static func decode<T: Decodable>(_ json: Any?) -> T? {
        guard let json, let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Presence

    /// Another device in a note: someone else's, or another of this person's own.
    public struct Peer: Equatable, Sendable {
        public let device: String
        public let deviceName: String
        public let user: ServerAPI.Profile
        public let isMine: Bool
        /// Its cursors and selections, as UTF-16 ranges of the note's saved text.
        public let ranges: [NSRange]
    }

    /// The notes open here, with where this device's cursors are in each.
    private var here: [UUID: [NSRange]] = [:]
    private var myDevice: String?
    private var presenceToSend: Set<UUID> = []

    /// This device is in `note`, with its cursors and selections at `ranges` (UTF-16, in the saved text).
    /// Sent at most every 50 ms.
    public func present(in note: UUID, ranges: [NSRange]) {
        here[note] = ranges
        guard presenceToSend.insert(note).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.presenceToSend.remove(note) != nil, let ranges = self.here[note] else { return }
                self.sendPresence(note, ranges)
            }
        }
    }

    /// This device closed `note`.
    public func leave(_ note: UUID) {
        guard here.removeValue(forKey: note) != nil else { return }
        peers[note] = nil
        if engine?.role(of: note) != nil { live?.send(["type": "leave", "note": note.uuidString]) }
    }

    /// Pauses or resumes syncing `note` on this Mac. While paused, others just see this device leave it.
    public func setPaused(_ paused: Bool, note: UUID) {
        guard let engine, paused != pausedNotes.contains(note) else { return }
        if paused {
            engine.pause(note)
            pausedNotes.insert(note)
            peers[note] = nil
            if engine.role(of: note) != nil { live?.send(["type": "leave", "note": note.uuidString]) }
        } else {
            pausedNotes.remove(note)
            Task {
                await engine.resume(note)
                notes = engine.entries
                if let ranges = here[note] { sendPresence(note, ranges) }
            }
        }
    }

    private func sendPresence(_ note: UUID, _ ranges: [NSRange]) {
        // A note the server doesn't have yet has nobody else in it; a paused one is left.
        guard engine?.role(of: note) != nil, !pausedNotes.contains(note) else { return }
        live?.send(["type": "presence", "note": note.uuidString, "ranges": ranges.prefix(100).map { [$0.location, $0.length] }])
    }

    private func stopConnection() {
        peers = [:]
        live?.close()
        live = nil
        engine?.stop()
        if let transport { Task { await transport.disconnect() } }
    }

    // MARK: The account

    /// The API, signed in as this device.
    public var api: ServerAPI? {
        guard let account, let token else { return nil }
        return ServerAPI(base: account.server, token: token)
    }

    public func refreshAccount() async {
        guard let api, let me = try? await api.me() else { return }
        self.me = me
        profile = ServerAPI.Profile(username: me.username, displayName: me.displayName, color: me.color, photo: me.photo)
    }

    /// Changes the profile (spec, "Connected"): only what's given; `photo` `.some(nil)` removes it.
    public func updateProfile(displayName: String? = nil, color: String? = nil, photo: Data?? = nil) async throws {
        guard let api else { return }
        try await api.updateProfile(displayName: displayName, color: color, photo: photo)
        await refreshAccount()
    }

    public func renameDevice(_ name: String) async throws {
        guard let api, var account else { return }
        try await api.renameDevice(name)
        account.deviceName = name
        self.account = account
        if let data = try? JSONEncoder().encode(account) { UserDefaults.standard.set(data, forKey: Self.accountKey) }
    }

    public func devices() async throws -> [ServerAPI.Device] { try await api?.devices() ?? [] }
    public func signOut(device id: String) async throws { try await api?.signOut(device: id) }
    public func changePassword(current: String, new: String) async throws { try await api?.changePassword(current: current, new: new) }

    /// A profile's photo, once fetched; asks for it the first time.
    public func photo(of profile: ServerAPI.Profile) -> Data? {
        guard let path = profile.photo else { return nil }
        if let data = photos[path] { return data }
        if let api, fetchingPhotos.insert(path).inserted {
            Task { if let data = try? await api.data(at: path) { photos[path] = data } }
        }
        return nil
    }

    // MARK: Signing out

    /// Notes shared with this person, which signing out removes from this Mac.
    public var sharedNoteCount: Int { engine?.notesSharedWithMe.count ?? 0 }

    /// Keeps every note this person owns as a local note, removes the ones shared with them, and
    /// revokes this device's token (spec, "Signing out").
    public func signOut() {
        guard let account else { return }
        let shared = engine?.notesSharedWithMe ?? []
        stopConnection()
        for id in shared { store?.delete(id) }
        engine?.forget()
        if let token = Self.token(for: account.server) {
            let api = ServerAPI(base: account.server, token: token)
            Task { try? await api.signOut() }
        }
        Self.setToken(nil, for: account.server)
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
        engine = nil
        transport = nil
        token = nil
        notes = [:]
        pausedNotes = []
        me = nil
        profile = nil
        self.account = nil
        status = .offline
        lastSynced = nil
        lastError = nil
    }

    // MARK: Keychain

    private static func query(_ server: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService,
         kSecAttrAccount as String: server.absoluteString]
    }

    static func token(for server: URL) -> String? {
        var q = query(server)
        q[kSecReturnData as String] = true
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func setToken(_ token: String?, for server: URL) {
        SecItemDelete(query(server) as CFDictionary)
        guard let token else { return }
        var q = query(server)
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}
