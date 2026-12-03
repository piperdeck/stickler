import Automerge
import Foundation

// The spike's note ↔ document mapping. The JVM side (jvm/src/Mapping.kt) is the same, line for line.
// Not the real mapping (that's step 2): just enough to exercise text, marks, maps and lists.
//
// root.text     Text, with marks bold/italic/strikethrough (true) and highlight (the color)
// root.objects  {key: {id: {…the object's other fields, end: true if it sits at the very end}}}, for keys with
//               locations. Each object's place is a one-character mark "obj:<id>" on its U+FFFC (or, for
//               anchors, checklist items and folds, on its paragraph's first character): marks move with
//               the text, and deleting the character deletes the mark, so the object goes too.
// root.props    every other note key, as plain Automerge values

let rangeMarks = ["bold": "bold", "italic": "italic", "strikethrough": "strikethrough", "highlights": "highlight"]
let locatedKeys = ["links", "images", "widgets", "tables", "stamps", "checklist", "anchors", "collapsed"]

enum SpikeError: Error { case bad(String) }

let objectMark = "obj:"

func newObjectId() -> String { String(UUID().uuidString.prefix(8)) }

/// UTF-16 offset ↔ the document's own index, whichever text encoding the document was made or loaded with.
struct Offsets {
    let text: String
    let encoding: TextEncoding

    func toDoc(_ utf16: Int) -> Int {
        let i = String.Index(utf16Offset: utf16, in: text)
        switch encoding {
        case .utf16: return utf16
        case .unicodeScalar: return text.unicodeScalars.distance(from: text.startIndex, to: i)
        case .utf8: return text.utf8.distance(from: text.startIndex, to: i)
        case .graphemeCluster: return text.distance(from: text.startIndex, to: i)
        }
    }

    func fromDoc(_ n: Int) -> Int {
        let i: String.Index
        switch encoding {
        case .utf16: return n
        case .unicodeScalar: i = text.unicodeScalars.index(text.startIndex, offsetBy: n)
        case .utf8: i = text.utf8.index(text.startIndex, offsetBy: n)
        case .graphemeCluster: i = text.index(text.startIndex, offsetBy: n)
        }
        return text.utf16.distance(from: text.startIndex, to: i)
    }
}

// MARK: Note → document

func fill(_ doc: Document, from note: [String: Any]) throws {
    let text = note["text"] as? String ?? ""
    let textId = try doc.putObject(obj: .ROOT, key: "text", ty: .Text)
    try doc.spliceText(obj: textId, start: 0, delete: 0, value: text)
    let off = Offsets(text: text, encoding: doc.textEncoding)

    for (key, name) in rangeMarks {
        for range in note[key] as? [[Any]] ?? [] {
            let loc = (range[0] as! NSNumber).intValue, len = (range[1] as! NSNumber).intValue
            let value: ScalarValue = range.count > 2 ? .String(range[2] as! String) : .Boolean(true)
            let start = off.toDoc(loc), end = off.toDoc(loc + len)
            try doc.mark(obj: textId, start: UInt64(start), end: UInt64(end), expand: .after, name: name, value: value)
        }
    }

    let objects = try doc.putObject(obj: .ROOT, key: "objects", ty: .Map)
    let length = Int(doc.length(obj: textId))
    for key in locatedKeys {
        guard let list = note[key] as? [Any] else { continue }
        let mapId = try doc.putObject(obj: objects, key: key, ty: .Map)
        for item in list {
            var fields = item as? [String: Any] ?? [:]
            let loc = (fields.removeValue(forKey: "location") ?? item) as! NSNumber
            let id = newObjectId()
            let element = try doc.putObject(obj: mapId, key: id, ty: .Map)
            let at = off.toDoc(loc.intValue)
            if at >= length {
                try doc.put(obj: element, key: "end", value: .Boolean(true))
            } else {
                try doc.mark(obj: textId, start: UInt64(at), end: UInt64(at + 1), expand: .none, name: objectMark + id, value: .Boolean(true))
            }
            for (k, v) in fields { try put(doc, element, key: k, v) }
        }
    }

    let props = try doc.putObject(obj: .ROOT, key: "props", ty: .Map)
    for (k, v) in note where k != "text" && rangeMarks[k] == nil && !locatedKeys.contains(k) {
        try put(doc, props, key: k, v)
    }
}

private func scalar(_ v: Any) -> ScalarValue? {
    switch v {
    case is NSNull: return .Null
    case let s as String: return .String(s)
    case let n as NSNumber:
        if CFGetTypeID(n) == CFBooleanGetTypeID() { return .Boolean(n.boolValue) }
        let d = n.doubleValue
        return d == d.rounded() && abs(d) < 1e15 ? .Int(Int64(d)) : .F64(d)
    default: return nil
    }
}

private func put(_ doc: Document, _ obj: ObjId, key: String, _ v: Any) throws {
    if let s = scalar(v) { return try doc.put(obj: obj, key: key, value: s) }
    let child = try doc.putObject(obj: obj, key: key, ty: v is [Any] ? .List : .Map)
    try fillObject(doc, child, v)
}

private func insert(_ doc: Document, _ obj: ObjId, index: Int, _ v: Any) throws {
    if let s = scalar(v) { return try doc.insert(obj: obj, index: UInt64(index), value: s) }
    let child = try doc.insertObject(obj: obj, index: UInt64(index), ty: v is [Any] ? .List : .Map)
    try fillObject(doc, child, v)
}

private func fillObject(_ doc: Document, _ obj: ObjId, _ v: Any) throws {
    if let list = v as? [Any] {
        for (i, e) in list.enumerated() { try insert(doc, obj, index: i, e) }
    } else if let map = v as? [String: Any] {
        for (k, e) in map { try put(doc, obj, key: k, e) }
    }
}

// MARK: Document → note

func render(_ doc: Document) throws -> [String: Any] {
    guard case let .Object(textId, .Text)? = try doc.get(obj: .ROOT, key: "text") else { throw SpikeError.bad("no text") }
    let text = try doc.text(obj: textId)
    let off = Offsets(text: text, encoding: doc.textEncoding)
    var note: [String: Any] = ["text": text]

    if case let .Object(props, _)? = try doc.get(obj: .ROOT, key: "props") {
        for (k, v) in try doc.mapEntries(obj: props) { note[k] = try value(doc, v) }
    }

    var ranges: [String: [[Any]]] = [:]
    var places: [String: Int] = [:]  // object ID → UTF-16 location
    for mark in try doc.marks(obj: textId) {
        if mark.name.hasPrefix(objectMark) {
            places[String(mark.name.dropFirst(objectMark.count))] = off.fromDoc(Int(mark.start))
            continue
        }
        guard let key = rangeMarks.first(where: { $0.value == mark.name })?.key else { continue }
        let loc = off.fromDoc(Int(mark.start)), len = off.fromDoc(Int(mark.end)) - loc
        switch mark.value {
        case let .String(color): ranges[key, default: []].append([loc, len, color])
        case .Boolean(true): ranges[key, default: []].append([loc, len])
        default: continue
        }
    }
    for key in ["bold", "italic"] { note[key] = [] }  // always written, even when empty
    for (key, list) in ranges { note[key] = list.sorted { ($0[0] as! Int) < ($1[0] as! Int) } }

    if case let .Object(objects, _)? = try doc.get(obj: .ROOT, key: "objects") {
        let u = Array(text.utf16)
        for (key, mapValue) in try doc.mapEntries(obj: objects) {
            guard case let .Object(mapId, _) = mapValue else { continue }
            var out: [(Int, Any)] = []
            for (id, element) in try doc.mapEntries(obj: mapId) {
                guard case let .Object(e, _) = element else { continue }
                var fields: [String: Any] = [:]
                for (k, v) in try doc.mapEntries(obj: e) where k != "end" { fields[k] = try value(doc, v) }
                let atEnd = try doc.get(obj: e, key: "end") != nil
                // No mark: its character was deleted, so the object was too.
                guard var location = atEnd ? u.count : places[id] else { continue }
                // Not on a U+FFFC: it marks a paragraph, so it's wherever that paragraph now starts.
                if !atEnd && u[location] != 0xFFFC {
                    while location > 0 && u[location - 1] != 0x0A { location -= 1 }
                }
                if key == "collapsed" { out.append((location, location)) } else { fields["location"] = location; out.append((location, fields)) }
            }
            if !out.isEmpty { note[key] = out.sorted { $0.0 < $1.0 }.map(\.1) }
        }
    }
    return note
}

private func value(_ doc: Document, _ v: Value) throws -> Any {
    switch v {
    case let .Scalar(s):
        switch s {
        case let .String(x): return x
        case let .Int(x): return x
        case let .Uint(x): return x
        case let .F64(x): return x
        case let .Boolean(x): return x
        case .Null: return NSNull()
        default: throw SpikeError.bad("unexpected scalar \(s)")
        }
    case let .Object(id, .List):
        return try doc.values(obj: id).map { try value(doc, $0) }
    case let .Object(id, .Map):
        var m: [String: Any] = [:]
        for (k, e) in try doc.mapEntries(obj: id) { m[k] = try value(doc, e) }
        return m
    case let .Object(id, .Text):
        return try doc.text(obj: id)
    }
}

// MARK: JSON

func parseNote(_ data: Data) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: data) as! [String: Any]
}

func writeNote(_ note: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: note, options: [.prettyPrinted, .sortedKeys])
}

/// The note as the mapping is expected to give it back: range lists sorted by location.
func canonical(_ note: [String: Any]) -> [String: Any] {
    var n = note
    for key in rangeMarks.keys {
        if let list = n[key] as? [[Any]] {
            n[key] = list.sorted { ($0[0] as! NSNumber).intValue < ($1[0] as! NSNumber).intValue }
        }
    }
    return n
}
