import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.automerge.AmValue
import org.automerge.Cursor
import org.automerge.Document
import org.automerge.ExpandMark
import org.automerge.ObjectId
import org.automerge.ObjectType
import org.automerge.Read
import org.automerge.Transaction

// The same mapping as swift/Sources/spike/Mapping.swift. automerge-java counts text in code points, so every
// offset goes through Offsets.

val rangeMarks = mapOf("bold" to "bold", "italic" to "italic", "strikethrough" to "strikethrough", "highlights" to "highlight")
val locatedKeys = listOf("links", "images", "widgets", "tables", "stamps", "checklist", "anchors", "collapsed")

class Offsets(private val text: String) {
    fun toDoc(utf16: Int): Long = text.codePointCount(0, utf16).toLong()
    fun fromDoc(n: Long): Int = text.offsetByCodePoints(0, n.toInt())
}

// Note → document

fun fill(tx: Transaction, note: JsonObject) {
    val text = note["text"]?.jsonPrimitive?.content ?: ""
    val textId = tx.set(ObjectId.ROOT, "text", ObjectType.TEXT)
    tx.spliceText(textId, 0, 0, text)
    val off = Offsets(text)

    for ((key, name) in rangeMarks) {
        for (r in note[key]?.jsonArray ?: JsonArray(emptyList())) {
            val a = r.jsonArray
            val loc = a[0].jsonPrimitive.int
            val len = a[1].jsonPrimitive.int
            val start = off.toDoc(loc)
            val end = off.toDoc(loc + len)
            if (a.size > 2) tx.mark(textId, start, end, name, a[2].jsonPrimitive.content, ExpandMark.AFTER)
            else tx.mark(textId, start, end, name, true, ExpandMark.AFTER)
        }
    }

    val objects = tx.set(ObjectId.ROOT, "objects", ObjectType.MAP)
    val length = tx.length(textId)
    for (key in locatedKeys) {
        val list = note[key] as? JsonArray ?: continue
        val listId = tx.set(objects, key, ObjectType.LIST)
        list.forEachIndexed { i, item ->
            val fields = (item as? JsonObject)?.toMutableMap() ?: mutableMapOf()
            val loc = (fields.remove("location") ?: item).jsonPrimitive.int
            val element = tx.insert(listId, i.toLong(), ObjectType.MAP)
            val at = off.toDoc(loc)
            if (at >= length) tx.set(element, "at", "end")
            else tx.set(element, "at", tx.makeCursor(textId, at).toBytes())
            for ((k, v) in fields) put(tx, element, k, v)
        }
    }

    val props = tx.set(ObjectId.ROOT, "props", ObjectType.MAP)
    for ((k, v) in note) if (k != "text" && k !in rangeMarks && k !in locatedKeys) put(tx, props, k, v)
}

private fun put(tx: Transaction, obj: ObjectId, key: String, v: JsonElement) {
    when (v) {
        is JsonNull -> tx.setNull(obj, key)
        is JsonPrimitive -> when {
            v.isString -> tx.set(obj, key, v.content)
            v.booleanOrNull != null -> tx.set(obj, key, v.booleanOrNull!!)
            else -> v.content.toLongOrNull()?.let { tx.set(obj, key, org.automerge.NewValue.integer(it)) }
                ?: tx.set(obj, key, v.content.toDouble())
        }
        is JsonArray -> fillObject(tx, tx.set(obj, key, ObjectType.LIST), v)
        is JsonObject -> fillObject(tx, tx.set(obj, key, ObjectType.MAP), v)
    }
}

private fun insert(tx: Transaction, obj: ObjectId, i: Long, v: JsonElement) {
    when (v) {
        is JsonNull -> tx.insertNull(obj, i)
        is JsonPrimitive -> when {
            v.isString -> tx.insert(obj, i, v.content)
            v.booleanOrNull != null -> tx.insert(obj, i, v.booleanOrNull!!)
            else -> v.content.toLongOrNull()?.let { tx.insert(obj, i, org.automerge.NewValue.integer(it)) }
                ?: tx.insert(obj, i, v.content.toDouble())
        }
        is JsonArray -> fillObject(tx, tx.insert(obj, i, ObjectType.LIST), v)
        is JsonObject -> fillObject(tx, tx.insert(obj, i, ObjectType.MAP), v)
    }
}

private fun fillObject(tx: Transaction, obj: ObjectId, v: JsonElement) {
    when (v) {
        is JsonArray -> v.forEachIndexed { i, e -> insert(tx, obj, i.toLong(), e) }
        is JsonObject -> for ((k, e) in v) put(tx, obj, k, e)
        else -> {}
    }
}

// Document → note

fun render(doc: Read): JsonObject {
    val textId = (doc.get(ObjectId.ROOT, "text").get() as AmValue.Text).id
    val text = doc.text(textId).get()
    val off = Offsets(text)
    val note = mutableMapOf<String, JsonElement>("text" to JsonPrimitive(text))

    (doc.get(ObjectId.ROOT, "props").orElse(null) as? AmValue.Map)?.let { props ->
        for (e in doc.mapEntries(props.id).get()) note[e.key] = value(doc, e.value)
    }

    val ranges = mutableMapOf<String, MutableList<JsonArray>>()
    for (m in doc.marks(textId)) {
        val key = rangeMarks.entries.firstOrNull { it.value == m.name }?.key ?: continue
        val loc = off.fromDoc(m.start)
        val len = off.fromDoc(m.end) - loc
        val v = m.value
        val entry = when {
            v is AmValue.Str -> JsonArray(listOf(JsonPrimitive(loc), JsonPrimitive(len), JsonPrimitive(v.value)))
            v is AmValue.Bool && v.value -> JsonArray(listOf(JsonPrimitive(loc), JsonPrimitive(len)))
            else -> continue
        }
        ranges.getOrPut(key) { mutableListOf() }.add(entry)
    }
    for (key in listOf("bold", "italic")) note[key] = JsonArray(emptyList())  // always written, even when empty
    for ((key, list) in ranges) note[key] = JsonArray(list.sortedBy { it[0].jsonPrimitive.int })

    (doc.get(ObjectId.ROOT, "objects").orElse(null) as? AmValue.Map)?.let { objects ->
        for (entry in doc.mapEntries(objects.id).get()) {
            val listId = (entry.value as? AmValue.List)?.id ?: continue
            val out = mutableListOf<JsonElement>()
            for (element in doc.listItems(listId).get()) {
                val e = (element as? AmValue.Map)?.id ?: continue
                val fields = mutableMapOf<String, JsonElement>()
                var location: Int? = null
                for (f in doc.mapEntries(e).get()) {
                    if (f.key == "at") {
                        val v = f.value
                        location = if (v is AmValue.Bytes) off.fromDoc(doc.lookupCursorIndex(textId, Cursor.fromBytes(v.value)))
                        else text.length
                    } else fields[f.key] = value(doc, f.value)
                }
                if (location == null) continue
                if (entry.key == "collapsed") out.add(JsonPrimitive(location))
                else { fields["location"] = JsonPrimitive(location); out.add(JsonObject(fields)) }
            }
            if (out.isNotEmpty()) note[entry.key] = JsonArray(out)
        }
    }
    return JsonObject(note)
}

private fun value(doc: Read, v: AmValue): JsonElement = when (v) {
    is AmValue.Str -> JsonPrimitive(v.value)
    is AmValue.Int -> JsonPrimitive(v.value)
    is AmValue.UInt -> JsonPrimitive(v.value)
    is AmValue.F64 -> JsonPrimitive(v.value)
    is AmValue.Bool -> JsonPrimitive(v.value)
    is AmValue.Null -> JsonNull
    is AmValue.List -> JsonArray(doc.listItems(v.id).get().map { value(doc, it) })
    is AmValue.Map -> JsonObject(doc.mapEntries(v.id).get().associate { it.key to value(doc, it.value) })
    is AmValue.Text -> JsonPrimitive(doc.text(v.id).get())
    else -> error("unexpected value $v")
}

/** The note as the mapping is expected to give it back: range lists sorted by location. */
fun canonical(note: JsonObject): JsonObject = JsonObject(note.mapValues { (k, v) ->
    if (k in rangeMarks) JsonArray(v.jsonArray.sortedBy { it.jsonArray[0].jsonPrimitive.int }) else v
})

fun Document.change(block: (Transaction) -> Unit) {
    val tx = startTransaction()
    block(tx)
    tx.commit()
}
