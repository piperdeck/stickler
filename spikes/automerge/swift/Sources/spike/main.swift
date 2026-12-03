import Automerge
import AutomergeRepo
import Foundation

// swift run spike roundtrip <fixtures> <out>   every fixture → document → saved bytes → loaded → note, compared
// swift run spike load <fixtures> <out>        the JVM's saved documents, loaded and compared
// swift run spike merge <out>                  a concurrent edit here merged with the JVM's edit of the same note
// swift run spike folds <out>                 a fold saved as a cursor in a personal document; reads the JVM's back
// swift run spike repo-put <ws> <fixture>      a note into a new document on an automerge-repo server; prints its URL
// swift run spike repo-get <ws> <url> <expect> finds that document and checks its text contains <expect>
// swift run spike repo-import|repo-type|repo-format …  the simulations in simulate.sh (see each below)

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok    \(what)" : "  FAIL  \(what)")
    if !ok { failures += 1 }
}

func fixtures(_ dir: String) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
}

func name(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

func compare(_ note: [String: Any], _ fixture: URL, _ label: String) throws {
    let original = try Data(contentsOf: fixture)
    let expected = try writeNote(canonical(parseNote(original)))
    let got = try writeNote(note)
    check(got == expected, "\(label): same bytes as the fixture with ranges sorted")
    if got != expected {
        try got.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(name(fixture)).got.json"))
    }
    if got != original { print("        (differs from the fixture file itself)") }
}

// Helpers for the repo-* simulations (simulate.sh).

func env(_ key: String) -> String? { ProcessInfo.processInfo.environment[key] }

/// Where a word starts (or ends) in the text, counted in unicode scalars as the document counts.
func scalarIndex(_ text: String, of word: String, after: Bool = false) -> Int? {
    guard let r = text.range(of: word) else { return nil }
    return text.unicodeScalars.distance(from: text.unicodeScalars.startIndex, to: after ? r.upperBound : r.lowerBound)
}

/// A repo connected to a server. `.default` reconnects on errors; `reconnectOnError: false` would drop
/// the connection after one message (automerge-repo-swift 0.3.2).
func connect(_ url: String) async throws -> (Repo, WebSocketProvider) {
    let repo = Repo(sharePolicy: SharePolicy.agreeable)
    let ws = WebSocketProvider(.default)
    await repo.addNetworkAdapter(adapter: ws)
    try await ws.connect(to: URL(string: url)!)
    return (repo, ws)
}

func waitForStart() async throws {
    guard let at = env("START_AT").flatMap(Double.init) else { return }
    let wait = at - Date().timeIntervalSince1970
    if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
}

/// Waits until the document hasn't changed for QUIET seconds (default 3).
func waitQuiet(_ doc: Document) async throws {
    let quiet = Double(env("QUIET") ?? "3")!
    var heads = Set<ChangeHash>()
    while true {
        try await Task.sleep(for: .seconds(quiet))
        if doc.heads() == heads { return }
        heads = doc.heads()
    }
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "roundtrip":
    let out = URL(fileURLWithPath: args[3])
    try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    for fixture in try fixtures(args[2]) {
        let data = try Data(contentsOf: fixture)
        print(name(fixture))
        // Not a check: JSONSerialization isn't the Mac's writer (it spells 0.1 as 0.10000000000000001), and
        // legacy.json is in an old form on purpose. The comparisons below use the same writer on both sides.
        if try writeNote(parseNote(data)) != data { print("        (JSONSerialization doesn't rewrite this fixture byte for byte)") }
        let doc = Document(textEncoding: .utf16)
        try fill(doc, from: parseNote(data))
        try compare(render(doc), fixture, "in memory (UTF-16 document)")
        let saved = doc.save()
        try saved.write(to: out.appendingPathComponent("\(name(fixture)).swift.automerge"))
        let loaded = try Document(saved)
        print("        loaded document's text encoding: \(loaded.textEncoding)")
        try compare(render(loaded), fixture, "saved and loaded")
    }

case "load":
    let out = URL(fileURLWithPath: args[3])
    for fixture in try fixtures(args[2]) {
        let file = out.appendingPathComponent("\(name(fixture)).jvm.automerge")
        print(name(fixture))
        try compare(render(Document(Data(contentsOf: file))), fixture, "made by the JVM, loaded here")
    }

case "merge":
    // The JVM loaded objects.swift.automerge and inserted "🎉 " at the start (objects.jvm-edit.automerge).
    // Here: from the same base, delete the first link's U+FFFC and bold "Links", then merge the two.
    let out = URL(fileURLWithPath: args[2])
    let base = try Document(Data(contentsOf: out.appendingPathComponent("objects.swift.automerge")))
    let theirs = try Document(Data(contentsOf: out.appendingPathComponent("objects.jvm-edit.automerge")))
    guard case let .Object(textId, _)? = try base.get(obj: .ROOT, key: "text") else { fatalError() }
    let text = try base.text(obj: textId)
    let off = Offsets(text: text, encoding: base.textEncoding)
    let firstLink = off.toDoc(23)  // "See ￼ for details": the first link chip, per objects.json
    check(Array(text.utf16)[23] == 0xFFFC, "the first link sits on a U+FFFC at 23")
    try base.spliceText(obj: textId, start: UInt64(firstLink), delete: 1)
    try base.mark(obj: textId, start: UInt64(off.toDoc(2)), end: UInt64(off.toDoc(7)), expand: .after, name: "bold", value: .Boolean(true))
    try base.merge(other: theirs)
    let note = try render(base)
    let merged = note["text"] as! String
    check(merged.hasPrefix("🎉 # Links"), "the JVM's insertion is there")
    let u = Array(merged.utf16)
    let links = note["links"] as? [[String: Any]] ?? []
    print("        links now at \(links.map { $0["location"]! }), bold \(note["bold"]!)")
    // Deleting a chip's U+FFFC deletes its mark, so the object goes with it.
    check(links.count == 1 && u[links[0]["location"] as! Int] == 0xFFFC, "the deleted link is gone, the other is on its U+FFFC")
    check((note["bold"] as! [[Any]]).first.map { ($0[0] as! Int) == 5 && ($0[1] as! Int) == 5 } ?? false,
          "bold \"Links\" moved by the 3 UTF-16 units the JVM inserted")
    var everyObject = true
    for key in locatedKeys where key != "links" && key != "collapsed" && key != "anchors" {
        for o in note[key] as? [[String: Any]] ?? [] where u[o["location"] as! Int] != 0xFFFC { everyObject = false }
    }
    check(everyObject, "every other object still lands on its U+FFFC")
    let anchor = (note["anchors"] as? [[String: Any]])?.first?["location"] as? Int
    check(anchor.map { merged[String.Index(utf16Offset: $0, in: merged)...].hasPrefix("## Target heading") } ?? false,
          "the anchor still starts its heading")

case "folds":
    // Folds live in a personal document, as cursors into the shared one's text (spec Q29). Each side writes
    // one for "## Target heading" in objects.swift.automerge and reads the other side's back.
    let out = URL(fileURLWithPath: args[2])
    let shared = try Document(Data(contentsOf: out.appendingPathComponent("objects.swift.automerge")))
    guard case let .Object(textId, _)? = try shared.get(obj: .ROOT, key: "text") else { fatalError() }
    let text = try shared.text(obj: textId)
    let off = Offsets(text: text, encoding: shared.textEncoding)
    let heading = text.utf16.count - "## Target heading".utf16.count
    let mine = try shared.cursor(obj: textId, position: UInt64(off.toDoc(heading)))
    let personal = Document()
    let folds = try personal.putObject(obj: .ROOT, key: "collapsed", ty: .List)
    try personal.insert(obj: folds, index: 0, value: .Bytes(Data(mine.bytes)))
    try personal.save().write(to: out.appendingPathComponent("personal.swift.automerge"))
    // The same checks as the upstream tests (XCTest isn't available without Xcode):
    let reloaded = try Document(shared.save())
    check(try reloaded.position(obj: textId, cursor: Cursor(bytes: mine.bytes)) == UInt64(off.toDoc(heading)),
          "a cursor rebuilt from its bytes finds its place in the document loaded again")
    check((try? reloaded.position(obj: textId, cursor: Cursor(bytes: [0xFF, 0x00]))) == nil, "invalid bytes throw")

    let theirs = out.appendingPathComponent("personal.jvm.automerge")
    if FileManager.default.fileExists(atPath: theirs.path) {
        let loaded = try Document(Data(contentsOf: theirs))
        guard case let .Object(list, _)? = try loaded.get(obj: .ROOT, key: "collapsed"),
              case let .Scalar(.Bytes(bytes))? = try loaded.get(obj: list, index: 0) else { fatalError() }
        let cursor = Cursor(bytes: Array(bytes))
        check(cursor == mine, "the JVM's cursor for the heading has the same bytes as this one")
        check(off.fromDoc(Int(try shared.position(obj: textId, cursor: cursor))) == heading, "the JVM's fold, rebuilt here, finds the heading")
        try shared.spliceText(obj: textId, start: 0, delete: 0, value: "🎉 ")
        let moved = Offsets(text: try shared.text(obj: textId), encoding: shared.textEncoding)
        check(moved.fromDoc(Int(try shared.position(obj: textId, cursor: cursor))) == heading + 3, "and follows it when text goes in above")
    }

case "repo-put":
    let repo = Repo(sharePolicy: SharePolicy.agreeable)
    let ws = WebSocketProvider(.init(reconnectOnError: false))
    await repo.addNetworkAdapter(adapter: ws)
    try await ws.connect(to: URL(string: args[2])!)
    // Filled first and imported whole, as a save would be: filling a repo's document in place sends one
    // sync message per change (137 for objects.json), and the server's copy then never left "loading".
    // An optional 5th argument is the note's UUID, which Stickler Server needs (POST /api/notes first).
    // BURST=1 fills the document in place instead, one change at a time: what stalled the stock server.
    let id = args.count > 4 ? DocumentId(UUID(uuidString: args[4])!) : DocumentId()
    let note = try parseNote(Data(contentsOf: URL(fileURLWithPath: args[3])))
    let burst = ProcessInfo.processInfo.environment["BURST"] != nil
    let doc = Document(textEncoding: .utf16)
    if !burst { try fill(doc, from: note) }
    let handle = try await repo.import(handle: DocHandle(id: id, doc: doc))
    if burst { try fill(handle.doc, from: note) }
    print("repo document's text encoding: \(handle.doc.textEncoding)")
    try await Task.sleep(for: .seconds(3))
    print("automerge:\(handle.id)")
    // Presence would ride on this; whether anyone can receive it is the question.
    if ProcessInfo.processInfo.environment["TRACE"] != nil { await repo.setLogLevel(.network, to: .tracing) }
    await repo.send(count: 1, sessionId: "spike", documentId: handle.id, data: Data("cursor 5".utf8))
    try await Task.sleep(for: .seconds(1))
    await ws.disconnect()

case "repo-get":
    let repo = Repo(sharePolicy: SharePolicy.agreeable)
    let ws = WebSocketProvider(.init(reconnectOnError: false))
    await repo.addNetworkAdapter(adapter: ws)
    try await ws.connect(to: URL(string: args[2])!)
    let id = DocumentId(String(args[3].dropFirst("automerge:".count)))!
    let handle = try await repo.find(id: id)
    try await Task.sleep(for: .seconds(2))
    let text = try render(handle.doc)["text"] as! String
    check(text.contains(args[4]), "the document from the server holds \"\(args[4])\"")
    await ws.disconnect()

case "repo-import":
    // repo-import <ws> <document file> <note UUID>: uploads a document as it is (a fixture from
    // format/fixtures/sync, made by the real mapping) as that note's shared document.
    let (repo, ws) = try await connect(args[2])
    let doc = try Document(Data(contentsOf: URL(fileURLWithPath: args[3])))
    _ = try await repo.import(handle: DocHandle(id: DocumentId(UUID(uuidString: args[4])!), doc: doc))
    try await Task.sleep(for: .seconds(3))
    await ws.disconnect()

case "repo-type":
    // repo-type <ws> <url> <label> <out>: types "[<label>:…]" one character per change, as someone typing
    // would, then saves the document to <out> once nothing has changed for QUIET seconds. Settings:
    //   ANCHOR=word     type right after this word (default "things", which ends the fixture's first line)
    //   START_AT=time   start typing at this Unix time, so several clients type at once
    //   DELAY_MS=n      between characters (default 40)
    //   OFFLINE=a-b     disconnect before character a and reconnect before character b
    //   DELETE=word     delete this word, while offline if OFFLINE is set (otherwise at character DELETE_AT)
    let (repo, ws) = try await connect(args[2])
    let doc = try await repo.find(id: DocumentId(String(args[3].dropFirst("automerge:".count)))!).doc
    guard case let .Object(textId, .Text)? = try doc.get(obj: .ROOT, key: "text") else { fatalError("no text") }
    let anchor = env("ANCHOR") ?? "things"
    // The caret is kept on the character before it (the one just typed), as an editor should keep it: a
    // caret tied to the character after it would interleave two people typing at the same spot.
    var before = try doc.cursor(obj: textId, position: UInt64(scalarIndex(try doc.text(obj: textId), of: anchor, after: true)! - 1))
    try await waitForStart()
    let typed = " [\(args[4]):Swift types here 🎉 one character at a time]"
    let offline = env("OFFLINE")?.split(separator: "-").compactMap { Int($0) }
    let deleteAt = offline?.first ?? Int(env("DELETE_AT") ?? "-1")!
    let started = Date().timeIntervalSince1970
    for (i, ch) in typed.unicodeScalars.enumerated() {
        if let o = offline, i == o[0] { await ws.disconnect(); print("offline at character \(i)") }
        if i == deleteAt, let word = env("DELETE"), let at = scalarIndex(try doc.text(obj: textId), of: word) {
            try doc.spliceText(obj: textId, start: UInt64(at), delete: Int64(word.unicodeScalars.count))
            print("deleted \"\(word)\"")
        }
        if let o = offline, i == o[1] { try await ws.connect(to: URL(string: args[2])!); print("back online at character \(i)") }
        let at = try doc.position(obj: textId, cursor: before) + 1
        try doc.spliceText(obj: textId, start: at, delete: 0, value: String(ch))
        before = try doc.cursor(obj: textId, position: at)
        try await Task.sleep(for: .milliseconds(Int(env("DELAY_MS") ?? "40")!))
    }
    print(String(format: "typed from %.2f to %.2f", started, Date().timeIntervalSince1970))
    try await waitQuiet(doc)
    try doc.save().write(to: URL(fileURLWithPath: args[5]))
    check(try doc.text(obj: textId).contains(typed), "what was typed here is in one piece")
    await ws.disconnect()

case "repo-format":
    // repo-format <ws> <url> <out>: formats the first lines while others type in and around them: bold
    // "Links", highlight "things" green, italic "Links and things", then not "and", strike "See … details".
    // Places are cursors taken before anyone types, so they follow the text as it changes.
    let (repo, ws) = try await connect(args[2])
    let doc = try await repo.find(id: DocumentId(String(args[3].dropFirst("automerge:".count)))!).doc
    guard case let .Object(textId, .Text)? = try doc.get(obj: .ROOT, key: "text") else { fatalError("no text") }
    let text = try doc.text(obj: textId)
    // A word's first character and its last, as cursors; a range ends after the last.
    func word(_ w: String) throws -> (Cursor, Cursor) {
        let s = scalarIndex(text, of: w)!
        return (try doc.cursor(obj: textId, position: UInt64(s)), try doc.cursor(obj: textId, position: UInt64(s + w.unicodeScalars.count - 1)))
    }
    let links = try word("Links"), and = try word("and"), things = try word("things"), see = try word("See"), details = try word("details")
    func mark(_ from: (Cursor, Cursor), _ to: (Cursor, Cursor), _ name: String, _ value: ScalarValue, _ expand: ExpandMark = .after) async throws {
        let start = try doc.position(obj: textId, cursor: from.0), end = try doc.position(obj: textId, cursor: to.1) + 1
        try doc.mark(obj: textId, start: start, end: end, expand: expand, name: name, value: value)
        print("\(name) \(value) on \(start)..<\(end)")
        try await Task.sleep(for: .milliseconds(400))
    }
    try await waitForStart()
    try await Task.sleep(for: .milliseconds(300))
    try await mark(links, links, "bold", .Boolean(true))
    try await mark(things, things, "highlight", .String("green"))
    try await mark(links, things, "italic", .Boolean(true))
    try await mark(and, and, "italic", .Null, .none)
    try await mark(see, details, "strikethrough", .Boolean(true))
    try await waitQuiet(doc)
    try doc.save().write(to: URL(fileURLWithPath: args[4]))
    await ws.disconnect()

default:
    print("usage: spike roundtrip|load|merge|repo-put|repo-get|repo-type …")
    exit(2)
}

print(failures == 0 ? "all passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
