// node check.ts <scenario> <server note.json> <label=client.automerge>…
// Reads every client's document with the server's own documents → note mapping, and checks that they
// all hold exactly the server's note (text, formatting, objects), that each typist's run is whole, and
// whatever the scenario adds. Used by simulate.sh.
import { createRequire } from "node:module"
import { readFileSync } from "node:fs"
import { note } from "../../apps/server/src/mapping.ts"
import { write } from "../../apps/server/src/appleJson.ts"

const require = createRequire(new URL("../../apps/server/package.json", import.meta.url))
const A = await import(require.resolve("@automerge/automerge"))

const [scenario, serverFile, ...clients] = process.argv.slice(2)
const server = readFileSync(serverFile, "utf8")
const n = JSON.parse(server)
const text: string = n.text
let failures = 0
const check = (ok: unknown, what: string) => {
  console.log(`  ${ok ? "ok  " : "FAIL"}  ${what}`)
  if (!ok) failures++
}

for (const c of clients) {
  const [label, file] = c.split("=")
  check(write(note(A.load(readFileSync(file)), null)) === server, `${label}'s copy is the server's note, byte for byte`)
}

// Everyone who typed has their run in one piece.
for (const label of (process.env.RUNS ?? "").split(",").filter(Boolean)) {
  check(new RegExp(`\\[${label}:(Swift|Java) types here [^\\]]*one character at a time\\]`).test(text), `${label}'s typing is in one piece`)
}

const ranges = (key: string): [number, number, string?][] => n[key] ?? []
const overlaps = (r: [number, number, ...unknown[]], s: number, e: number) => r[0] < e && r[0] + r[1] > s
const lines = text.split("\n")
console.log(`  line 1: ${lines[0]}`)

if (scenario === "offline") {
  const line = lines.find((l) => l.includes("[piper:")) ?? ""
  console.log(`  piper's line: ${line}`)
  check(!text.includes("Bought on"), "the words kim deleted offline are gone")
  check(/^ \[piper:[^\]]*\] ￼ at ￼\.$/.test(line), "what piper typed into them online stays, where they were")
}

if (scenario === "latency") {
  check(!lines[0].includes(" and "), "the word deleted over the slowest link is gone")
}

if (scenario === "format") {
  console.log(`  line 2: ${lines[1]}`)
  const start = text.indexOf("Lin"), end = text.indexOf("ks", start) + 2
  const and = text.indexOf("and ", end), thingsEnd = text.indexOf("things") + 6
  check(ranges("bold").some((r) => r[0] === start && r[0] + r[1] === end), `bold covers all of "Lin…ks", with what alex typed inside it`)
  check(ranges("italic").some((r) => r[0] === start), "italic starts at the start of “Links”")
  check(!ranges("italic").some((r) => overlaps(r, and, and + 3)), "italic was taken off “and”, and nowhere else")
  check(ranges("italic").some((r) => r[0] + r[1] >= thingsEnd), "italic reaches the end of “things”")
  check(!lines[1].includes("for "), "“for ” was deleted")
  const see = text.indexOf("See"), details = text.indexOf("details") + 7
  check(ranges("strikethrough").some((r) => r[0] === see && r[0] + r[1] === details), "strikethrough covers “See … details”, less the deleted word, as one range")
  const target = text.indexOf("Target heading")
  check(ranges("bold").some((r) => r[0] === target && r[1] === 14), "“Target heading” is bold")
  const hl = ranges("highlights").filter((r) => overlaps(r, thingsEnd - 6, thingsEnd)).map((r) => r[2])
  check(hl.length === 1, `“things” has one highlight color (${hl.join(", ")}: the green and purple were set at once)`)
  const kim = text.indexOf("[kim:")
  const kept = (key: string) => ranges(key).some((r) => overlaps(r, kim, kim + 1))
  console.log(`  kim's typing right after “things”: highlighted ${kept("highlights")}, italic ${kept("italic")}`)
}

console.log(failures ? `${failures} failed` : "all passed")
process.exit(failures ? 1 : 0)
