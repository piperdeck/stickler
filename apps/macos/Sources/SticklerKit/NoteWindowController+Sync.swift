import AppKit
import SwiftUI
import SticklerCore
import SticklerSync

/// A note window and Stickler Server: where this Mac's cursors are, others' cursors, and the sync
/// indicator (spec, "The sync indicator in a note" and "Live editing").
extension NoteWindowController {
    /// Tells the others in the note where this Mac's cursor and selection are (as offsets in the saved text).
    func reportPresence() {
        guard let storage = textView.textStorage else { return }
        let ranges = textView.selectedRanges.map(\.rangeValue).map { r in
            let start = NoteDocument.expandedLocation(r.location, in: storage)
            return NSRange(location: start, length: NoteDocument.expandedLocation(NSMaxRange(r), in: storage) - start)
        }
        let id = note.id
        MainActor.assumeIsolated { SyncSession.shared.present(in: id, ranges: ranges) }
    }

    func leaveNote() {
        let id = note.id
        MainActor.assumeIsolated { SyncSession.shared.leave(id) }
        showPeers([])
    }

    /// Shows others' cursors in the note (and saves sooner while there are any; see `scheduleSave`).
    func showPeers(_ peers: [SyncSession.Peer]) {
        let previous = Dictionary(textView.remoteCursorsView.cursors.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        self.peers = peers
        guard let storage = textView.textStorage else { return }
        textView.remoteCursorsView.cursors = peers.map { peer in
            let ranges = peer.ranges.map { r in
                let start = NoteDocument.shownLocation(r.location, in: storage)
                return NSRange(location: start, length: max(0, NoteDocument.shownLocation(NSMaxRange(r), in: storage) - start))
            }
            let old = previous[peer.device]
            return RemoteCursorsView.Cursor(id: peer.device, color: NSColor(hex: peer.user.color),
                                            label: peer.isMine ? peer.deviceName : peer.user.displayName, ranges: ranges,
                                            movedAt: old?.ranges == ranges ? old!.movedAt : Date())
        }
    }

    /// Puts the sync indicator at the bottom right of the note.
    func installSyncIndicator() {
        guard !chrome.subviews.contains(where: { $0 is NSHostingView<NoteSyncIndicator> }) else { return }
        let id = note.id
        let host = MainActor.assumeIsolated { NSHostingView(rootView: NoteSyncIndicator(session: .shared, note: id)) }
        host.translatesAutoresizingMaskIntoConstraints = false
        chrome.addSubview(host)
        NSLayoutConstraint.activate([
            host.trailingAnchor.constraint(equalTo: chrome.trailingAnchor, constant: -6),
            host.bottomAnchor.constraint(equalTo: chrome.bottomAnchor, constant: -4),
        ])
    }
}

/// The indicator at a note's bottom right: a green dot and the badges of whoever else is in the note
/// while online, "Last online …" while offline, or what went wrong. Clicking it lists who's in the note.
struct NoteSyncIndicator: View {
    @ObservedObject var session: SyncSession
    let note: UUID
    @State private var showingPeople = false

    var body: some View {
        if session.account != nil {
            let peers = session.peers[note] ?? []
            Button { showingPeople.toggle() } label: {
                HStack(spacing: 3) {
                    switch session.status {
                    case .connected:
                        ForEach(peers, id: \.device) { PersonBadge(session: session, profile: $0.user, size: 14).help(Self.name($0)) }
                        Circle().fill(Color.green).frame(width: 6, height: 6).padding(.leading, 2)
                    case .connecting:
                        Circle().fill(Color.yellow).frame(width: 6, height: 6)
                    case .offline:
                        if let last = session.lastSynced {
                            TimelineView(.periodic(from: .now, by: 30)) { _ in
                                Text("Last online \(last.formatted(.relative(presentation: .named)))")
                            }
                        } else {
                            Text("Offline")
                        }
                    case let .failed(message):
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(message)
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showingPeople, arrowEdge: .top) { people(peers).padding(12).frame(minWidth: 200) }
        }
    }

    @ViewBuilder private func people(_ peers: [SyncSession.Peer]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch session.status {
            case let .failed(message): Text(message)
            case .offline: Text("Offline. Changes are saved on this Mac and go up when it’s back online.")
            default:
                if peers.isEmpty { Text("Nobody else is in this note.").foregroundStyle(.secondary) }
                ForEach(peers, id: \.device) { peer in
                    HStack(spacing: 8) {
                        PersonBadge(session: session, profile: peer.user, size: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(peer.isMine ? "You" : peer.user.displayName)
                            Text(peer.deviceName).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    static func name(_ peer: SyncSession.Peer) -> String { peer.isMine ? "You, on \(peer.deviceName)" : "\(peer.user.displayName), on \(peer.deviceName)" }
}
