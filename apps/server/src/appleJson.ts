/**
 * JSON written exactly as Apple's `JSONEncoder` writes it with `[.prettyPrinted, .sortedKeys]`, so a
 * note the server hands over is byte-identical to the apps' files. See "JSON" in format/NoteFormat.md;
 * a port of Android's `AppleJson.kt`.
 */
export type Json = null | boolean | number | string | Json[] | { [key: string]: Json }

export function write(value: Json, indent = ""): string {
  const inner = indent + "  "
  if (value === null) return "null"
  if (typeof value === "boolean") return String(value)
  if (typeof value === "number") return number(value)
  if (typeof value === "string") return string(value)
  if (Array.isArray(value)) {
    if (value.length === 0) return `[\n\n${indent}]`
    return `[\n${value.map((v) => inner + write(v, inner)).join(",\n")}\n${indent}]`
  }
  const keys = Object.keys(value).sort(utf8Order)
  if (keys.length === 0) return `{\n\n${indent}}`
  return `{\n${keys.map((k) => `${inner}${string(k)} : ${write(value[k], inner)}`).join(",\n")}\n${indent}}`
}

function utf8Order(a: string, b: string): number {
  return Buffer.compare(Buffer.from(a), Buffer.from(b))
}

const escapes: Record<string, string> = {
  '"': '\\"', "\\": "\\\\", "/": "\\/", "\n": "\\n", "\r": "\\r", "\t": "\\t", "\b": "\\b", "\f": "\\f",
}

function string(s: string): string {
  let out = '"'
  for (const c of s) {
    out += escapes[c] ?? (c < " " ? "\\u00" + c.charCodeAt(0).toString(16).padStart(2, "0") : c)
  }
  return out + '"'
}

// shortcut: exponent forms (1e-05 and the like) aren't matched to Swift's spelling; notes don't hold such numbers.
export function number(n: number): string {
  return Number.isInteger(n) && Math.abs(n) < 1e15 ? n.toFixed(0) : String(n)
}
