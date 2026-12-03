import type { IncomingMessage, ServerResponse } from "node:http"

/** A tiny router: routes are tried in order, and `:name` matches one path segment. */
export class HttpError extends Error {
  readonly status: number
  readonly code: string
  readonly extra: object
  constructor(status: number, code: string, message: string, extra: object = {}) {
    super(message)
    this.status = status
    this.code = code
    this.extra = extra
  }
}

export type Ctx = {
  req: IncomingMessage
  res: ServerResponse
  url: URL
  params: Record<string, string>
  ip: string
  https: boolean
}

type Handler<C> = (c: C) => Promise<void> | void
type Route<C> = { method: string; pattern: RegExp; names: string[]; handler: Handler<C> }

export class Router<C extends Ctx> {
  private routes: Route<C>[] = []

  on(method: string, path: string, handler: Handler<C>) {
    const names: string[] = []
    const pattern = new RegExp("^" + path.replace(/:(\w+)/g, (_, n) => (names.push(n), "([^/]+)")) + "/?$")
    this.routes.push({ method, pattern, names, handler })
    return this
  }

  /** The handler for a request, with its params filled in; null if no path matches; 405 if no method does. */
  match(c: C): Handler<C> | null {
    let pathMatched = false
    for (const r of this.routes) {
      const m = r.pattern.exec(c.url.pathname)
      if (!m) continue
      pathMatched = true
      if (r.method !== c.req.method && !(r.method === "GET" && c.req.method === "HEAD")) continue
      r.names.forEach((n, i) => (c.params[n] = decodeURIComponent(m[i + 1])))
      return r.handler
    }
    if (pathMatched) throw new HttpError(405, "method_not_allowed", "That method isn't allowed here.")
    return null
  }
}

export function json(res: ServerResponse, status: number, body: unknown) {
  const text = body === undefined ? "" : JSON.stringify(body)
  res.writeHead(status, { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" })
  res.end(text)
}

export function noContent(res: ServerResponse) {
  res.writeHead(204, { "cache-control": "no-store" }).end()
}

/** The request body, up to `limit` bytes (413 past it). */
export async function body(req: IncomingMessage, limit: number): Promise<Buffer> {
  const declared = Number(req.headers["content-length"])
  if (declared > limit) throw new HttpError(413, "too_large", "That's too large.")
  const parts: Buffer[] = []
  let size = 0
  for await (const chunk of req) {
    size += chunk.length
    if (size > limit) throw new HttpError(413, "too_large", "That's too large.")
    parts.push(chunk)
  }
  return Buffer.concat(parts)
}

export async function jsonBody(req: IncomingMessage, limit = 1024 * 1024): Promise<any> {
  const raw = await body(req, limit)
  if (!raw.length) return {}
  try {
    const v = JSON.parse(raw.toString("utf8"))
    if (v && typeof v === "object" && !Array.isArray(v)) return v
  } catch {}
  throw new HttpError(400, "bad_request", "The request body isn't a JSON object.")
}

export async function formBody(req: IncomingMessage): Promise<Record<string, string>> {
  return Object.fromEntries(new URLSearchParams((await body(req, 64 * 1024)).toString("utf8")))
}

export function str(v: unknown, field: string, max = 200): string {
  if (typeof v !== "string" || !v.trim()) throw new HttpError(400, "bad_request", `“${field}” is missing.`)
  if (v.length > max) throw new HttpError(400, "bad_request", `“${field}” is too long.`)
  return v.trim()
}
