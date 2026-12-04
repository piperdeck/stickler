import * as A from "@automerge/automerge"
import type { Chunk, StorageAdapterInterface, StorageKey } from "@automerge/automerge-repo"
import type { DB } from "./db.ts"

/** automerge-repo's storage, in the `chunks` table. Keys are joined with '/', which IDs never hold. */
export class SqliteStorage implements StorageAdapterInterface {
  private db: DB
  /** Called after a document's changes are saved: every change to every document passes here. */
  onSave: (docId: string) => void = () => {}
  constructor(db: DB) {
    this.db = db
  }

  async load(key: StorageKey): Promise<Uint8Array | undefined> {
    const row = this.db.prepare("SELECT data FROM chunks WHERE key = ?").get(key.join("/")) as { data: Uint8Array } | undefined
    return row?.data
  }

  async save(key: StorageKey, data: Uint8Array): Promise<void> {
    if (!this.db.isOpen) return // a debounced save arriving after shutdown; the repo flushed before it
    this.db.prepare("INSERT INTO chunks (key, doc, data) VALUES (?, ?, ?) ON CONFLICT (key) DO UPDATE SET data = excluded.data")
      .run(key.join("/"), key[0], data)
    if (key[1] === "incremental" || key[1] === "snapshot") this.onSave(key[0])
  }

  async remove(key: StorageKey): Promise<void> {
    this.db.prepare("DELETE FROM chunks WHERE key = ?").run(key.join("/"))
  }

  async loadRange(prefix: StorageKey): Promise<Chunk[]> {
    return this.rows(prefix).map((r) => ({ key: r.key.split("/"), data: r.data }))
  }

  async removeRange(prefix: StorageKey): Promise<void> {
    for (const r of this.rows(prefix)) this.db.prepare("DELETE FROM chunks WHERE key = ?").run(r.key)
  }

  private rows(prefix: StorageKey): { key: string; data: Uint8Array }[] {
    const p = prefix.join("/")
    const rows = this.db.prepare("SELECT key, data FROM chunks WHERE doc = ?").all(prefix[0]) as { key: string; data: Uint8Array }[]
    return rows.filter((r) => r.key === p || r.key.startsWith(p + "/"))
  }
}

/** A document straight from storage, without the repo (for export and the admin panel); null if none. */
export function loadDocument(db: DB, docId: string): A.Doc<any> | null {
  const rows = db.prepare("SELECT key, data FROM chunks WHERE doc = ? ORDER BY key").all(docId) as { key: string; data: Uint8Array }[]
  const parts = rows.filter((r) => /^[^/]+\/(snapshot|incremental)\//.test(r.key))
  if (!parts.length) return null
  let doc = A.init<any>()
  // Snapshots first, then incremental changes; Automerge skips any change it already has.
  for (const r of [...parts].sort((a, b) => Number(b.key.includes("/snapshot/")) - Number(a.key.includes("/snapshot/")))) {
    doc = A.loadIncremental(doc, r.data)
  }
  return doc
}

/** Bytes a document takes in storage. */
export function documentSize(db: DB, docId: string): number {
  return (db.prepare("SELECT COALESCE(SUM(length(data)), 0) AS n FROM chunks WHERE doc = ?").get(docId) as { n: number }).n
}

export function removeDocument(db: DB, docId: string) {
  db.prepare("DELETE FROM chunks WHERE doc = ?").run(docId)
}
