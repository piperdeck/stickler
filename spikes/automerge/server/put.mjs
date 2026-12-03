// Pushes a small document with the reference JS client, to check the server on its own.
import { Repo } from "@automerge/automerge-repo"
import { BrowserWebSocketClientAdapter } from "@automerge/automerge-repo-network-websocket"
const repo = new Repo({ network: [new BrowserWebSocketClientAdapter(process.argv[2])] })
const handle = repo.create({ text: "hello from JS" })
await new Promise((r) => setTimeout(r, 2000))
console.log(handle.url)
process.exit(0)
