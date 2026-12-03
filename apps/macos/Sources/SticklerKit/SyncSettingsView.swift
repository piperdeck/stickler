import AppKit
import SwiftUI
import SticklerSync

/// Settings ▸ Sync: connecting to Stickler Server, and the connection once there is one (spec, "On a device").
struct SyncSettingsView: View {
    @ObservedObject var session: SyncSession

    var body: some View {
        SettingsPane {
            if let account = session.account {
                ConnectedSection(session: session, account: account)
            } else {
                ConnectSection(session: session)
            }
        }
    }
}

/// Finding a server and signing in (spec, "Connecting").
private struct ConnectSection: View {
    @ObservedObject var session: SyncSession
    @State private var address = ""
    @State private var looking = false
    @State private var found: (url: URL, info: ServerAPI.Info)?
    @State private var problem: String?
    @State private var username = ""
    @State private var password = ""
    @State private var joining = false
    @State private var inviteCode = ""
    @State private var displayName = ""
    @State private var signingIn = false
    @State private var pending: SyncSession.Pending?
    @State private var confirmingHTTP = false

    var body: some View {
        Section {
            LabeledContent("Server") {
                HStack(spacing: 6) {
                    TextField("Server", text: $address, prompt: Text("notes.example.com"))
                        .labelsHidden()
                        .onSubmit(lookUp)
                        .onChange(of: address) { found = nil; problem = nil }
                    Button("Connect", action: lookUp).disabled(address.isEmpty || looking)
                }
            }
            if looking {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Looking for server…").foregroundStyle(.secondary)
                }
            }
            if let problem { Text(problem).foregroundStyle(.red) }
        } header: {
            Text("Stickler Server")
        } footer: {
            Text("Keep your notes on your own Stickler Server, in sync on every device, and share them with others who use it.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let found {
            Section {
                TextField("Username", text: $username)
                SecureField("Password", text: $password)
                Toggle("Have an invite code?", isOn: $joining)
                if joining {
                    TextField("Invite code", text: $inviteCode)
                    TextField("Your name", text: $displayName, prompt: Text("As others will see it"))
                }
                HStack {
                    Spacer()
                    if signingIn { ProgressView().controlSize(.small) }
                    Button(joining ? "Join" : "Sign In") {
                        if found.url.scheme == "http" { confirmingHTTP = true } else { signIn() }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(username.isEmpty || password.isEmpty || signingIn || (joining && inviteCode.isEmpty))
                }
            } header: {
                Text(found.info.name)
            }
            .alert("This connection isn’t encrypted", isPresented: $confirmingHTTP) {
                Button("Connect Anyway", action: signIn)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your password and notes will travel over your network without encryption. Only connect if you trust this network.")
            }
            .alert(firstSyncQuestion, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Sync") { begin(replace: false) }
                Button("Replace This Mac’s Notes with the Server’s") { begin(replace: true) }
                Button("Cancel", role: .cancel) {
                    if let pending { session.cancel(pending) }
                }
            } message: {
                Text("Your notes are copied to a backup folder first. Notes on both are merged, never duplicated.")
            }
        }
    }

    private var firstSyncQuestion: String {
        guard let pending else { return "" }
        func notes(_ n: Int) -> String { n == 1 ? "1 note" : "\(n) notes" }
        return "Upload \(notes(pending.upload)) from this Mac and download \(notes(pending.download)) from the server?"
    }

    private func lookUp() {
        looking = true
        problem = nil
        found = nil
        Task {
            defer { looking = false }
            do { found = try await session.lookUp(address) } catch { problem = error.localizedDescription }
        }
    }

    private func signIn() {
        guard let found else { return }
        signingIn = true
        problem = nil
        Task {
            defer { signingIn = false }
            do {
                let result = try await session.signIn(server: found.url, info: found.info, username: username, password: password,
                                                      invite: joining ? (inviteCode, displayName.isEmpty ? username : displayName) : nil)
                password = ""
                // An empty account has nothing to ask about: straight to uploading.
                if result.serverIsEmpty {
                    pending = result
                    begin(replace: false)
                } else {
                    pending = result
                }
            } catch { problem = error.localizedDescription }
        }
    }

    private func begin(replace: Bool) {
        guard let pending else { return }
        self.pending = nil
        do { try session.begin(pending, replace: replace) } catch {
            problem = "Couldn’t back up your notes first, so nothing was synced: \(error.localizedDescription)"
            session.cancel(pending)
        }
    }
}

/// The connection (spec, "Connected").
private struct ConnectedSection: View {
    @ObservedObject var session: SyncSession
    let account: SyncSession.Account
    @State private var confirmingSignOut = false

    var body: some View {
        Section {
            LabeledContent("Server", value: "\(account.serverName) (\(account.server.host ?? account.server.absoluteString))")
            LabeledContent("Signed in as", value: account.username)
            LabeledContent("This Mac", value: account.deviceName)
            LabeledContent("Status") {
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                    Text(statusText)
                }
            }
            if let lastSynced = session.lastSynced {
                LabeledContent("Last synced") {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(lastSynced.formatted(.relative(presentation: .named)))
                    }
                }
            }
            if let error = session.lastError { Text(error).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Sync Now") { session.syncNow() }
                Button("Sign Out…") { confirmingSignOut = true }
            }
        } header: {
            Text("Stickler Server")
        } footer: {
            Text("Notes on this server can be read by whoever runs it.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert("Sign out of \(account.serverName)?", isPresented: $confirmingSignOut) {
            Button("Sign Out", role: .destructive) { session.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            let shared = session.sharedNoteCount
            Text("Your notes stay on this Mac."
                + (shared > 0 ? " Notes shared with you (\(shared)) will be removed from this Mac." : ""))
        }
    }

    private var statusText: String {
        switch session.status {
        case .connected: "Connected"
        case .connecting: "Connecting…"
        case .offline: "Offline · changes saved here"
        case let .failed(message): message
        }
    }

    private var statusColor: Color {
        switch session.status {
        case .connected: .green
        case .connecting: .yellow
        case .offline: .gray
        case .failed: .red
        }
    }
}
