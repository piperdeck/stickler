// Reads a document from the server with the reference JS client, to tell a client's bug from a server's.
import { Repo } from "@automerge/automerge-repo"
import { BrowserWebSocketClientAdapter } from "@automerge/automerge-repo-network-websocket"
const repo = new Repo({ network: [new BrowserWebSocketClientAdapter(process.argv[2])] })
const handle = await repo.find(process.argv[3])
const doc = handle.doc()
console.log("keys:", Object.keys(doc), "props:", Object.keys(doc.props ?? {}).length, "objects:", Object.keys(doc.objects ?? {}))
console.log("text starts:", JSON.stringify(String(doc.text).slice(0, 30)))
process.exit(0)
