import * as A from "@automerge/automerge"
import { cbor, Repo, type DocumentId, type PeerId } from "@automerge/automerge-repo"
import { WebSocketServerAdapter } from "@automerge/automerge-repo-network-websocket"
import type { WebSocket, WebSocketServer } from "ws"
import type { Device } from "./store.ts"

/**
 * `/api/ws`: automerge-repo's sync protocol. The socket arrives already signed in (its device is on it);
 * each `join` binds the peer ID it names to that device, and every message after that is checked by
 * `access` (in the repo's share config) against the device's user.
 */
export type SyncSocket = WebSocket & { device?: Device }

export type Permission = "none" | "read" | "write"

export class SyncAdapter extends WebSocketServerAdapter {
  /** Each peer ID's device, bound at its `join`. */
  readonly peers = new Map<string, Device>()

  private permission: (device: Device, docId: string) => Permission
  constructor(server: WebSocketServer, permission: (device: Device, docId: string) => Permission) {
    super(server as any)
    this.permission = permission
  }

  override receiveMessage(bytes: Uint8Array, socket: SyncSocket) {
    const device = socket.device
    let message: any
    try {
      message = cbor.decode(bytes)
    } catch {
      return socket.close()
    }
    if (!device || typeof message?.senderId !== "string") return socket.close()
    if (message.type === "join") {
      // A peer ID belongs to the device that first joined with it; nobody else can take it over.
      const holder = this.peers.get(message.senderId)
      if (holder && holder.id !== device.id) return socket.close(4003, "peer ID in use")
      this.peers.set(message.senderId, device)
      // Released when its socket closes, unless a newer socket of the same device holds it by then.
      socket.once("close", () => {
        const current = (this.sockets as Record<string, WebSocket>)[message.senderId]
        if (!current || current === socket) this.peers.delete(message.senderId)
      })
      return super.receiveMessage(bytes, socket as any)
    }
    if (this.peers.get(message.senderId)?.id !== device.id) return socket.close(4003, "unknown peer")
    // Presence goes over /api/live; the repo's other gossip isn't used.
    if (!["request", "sync", "doc-unavailable"].includes(message.type)) return
    if (message.type !== "doc-unavailable" && message.data && this.permission(device, message.documentId) === "read") {
      // A viewer's changes are never applied: the rest of the message (heads, needs) still syncs.
      const sync = A.decodeSyncMessage(message.data)
      if (sync.changes.length) {
        message.data = A.encodeSyncMessage({ ...sync, changes: [] })
        return super.receiveMessage(cbor.encode(message), socket as any)
      }
    }
    super.receiveMessage(bytes, socket as any)
  }

  /** Closes every sync socket of a device (signed out, locked or deleted). */
  disconnectDevice(deviceId: string) {
    for (const [peer, device] of this.peers) {
      if (device.id !== deviceId) continue
      ;(this.sockets as Record<string, WebSocket>)[peer]?.close(4001, "signed out")
      this.peers.delete(peer)
    }
  }
}

export type SyncHooks = {
  permission: (device: Device, docId: string) => Permission
}

/** The repo behind `/api/ws`. Documents idle for `idleMs` are dropped from memory. */
export function createRepo(wss: WebSocketServer, storage: any, hooks: SyncHooks, idleMs = 10 * 60_000) {
  const adapter = new SyncAdapter(wss, hooks.permission)
  const repo = new Repo({
    network: [adapter],
    storage,
    peerId: "stickler-server" as PeerId,
    shareConfig: {
      announce: async () => false,
      access: async (peer, docId) => {
        const device = adapter.peers.get(peer)
        return !!device && !!docId && hooks.permission(device, docId) !== "none"
      },
    },
  })

  const lastUsed = new Map<string, number>()
  adapter.on("message", (m: any) => m.documentId && lastUsed.set(m.documentId, Date.now()))
  const sweep = setInterval(() => {
    const cutoff = Date.now() - idleMs
    for (const docId of Object.keys(repo.handles)) {
      if ((lastUsed.get(docId) ?? 0) > cutoff) continue
      lastUsed.delete(docId)
      repo.removeFromCache(docId as DocumentId).catch(() => {})
    }
  }, Math.min(idleMs, 60_000))
  sweep.unref()
  return { repo, adapter, stop: () => clearInterval(sweep) }
}
