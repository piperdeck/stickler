// The smallest automerge-repo sync server: what apps/server will be built around.
import { Repo } from "@automerge/automerge-repo"
import { NodeWSServerAdapter } from "@automerge/automerge-repo-network-websocket"
import { NodeFSStorageAdapter } from "@automerge/automerge-repo-storage-nodefs"
import { WebSocketServer } from "ws"
import { decode } from "cbor-x"

const port = Number(process.env.PORT ?? 3030)
const wss = new WebSocketServer({ port })
// Raw frames, before automerge-repo validates them: shows what a client sent even if the repo drops it.
wss.on("connection", (socket) => socket.on("message", (data) => {
  try { const m = decode(data); if (m.type !== "sync") console.log("raw", m.type, JSON.stringify(Object.keys(m))) } catch (e) { console.log("raw: undecodable") }
}))
const adapter = new NodeWSServerAdapter(wss)
const repo = new Repo({
  network: [adapter],
  storage: new NodeFSStorageAdapter(process.env.DATA ?? ".data"),
  sharePolicy: async () => false, // a sync server doesn't push docs nobody asked for
})
repo.on("document", ({ handle }) =>
  handle.on("ephemeral-message", ({ senderId, message }) => console.log(`ephemeral from ${senderId}:`, message)))
adapter.on("message", (m) => {
  const h = m.documentId && repo.handles[m.documentId]
  let size = ""
  try { size = h ? `server copy: ${Object.keys(h.doc() ?? {}).join(",") || "empty"}` : "" } catch (e) { size = `(${h.state})` }
  console.log("message", m.type, m.documentId ?? "", `${m.data?.byteLength ?? ""}B`, size)
})
process.on("unhandledRejection", (e) => console.log("unhandled:", e.message)) // the spike reports it; a real server must not crash
console.log(`listening on ${port}`)
