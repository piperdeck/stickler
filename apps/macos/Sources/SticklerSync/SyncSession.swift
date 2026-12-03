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
        let api = ServerAPI(base: account.server, token: token)
        let transport = RepoTransport()
        let engine = SyncEngine(store: store, server: api, transport: transport,
                                author: .init(user: account.username, device: account.deviceID),
                                directory: SyncEngine.directory(besideNotesIn: store.directory), imagesDirectory: imagesDirectory)
        engine.delegate = delegate
        engine.start()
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
                if up { self.syncNow() } else {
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
        guard message["type"] as? String == "notice" else { return }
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

    private func stopConnection() {
        live?.close()
        live = nil
        engine?.stop()
        if let transport { Task { await transport.disconnect() } }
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
