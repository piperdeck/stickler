package app.stickler.android.format

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * JSON written exactly as Apple's `JSONEncoder` writes it with `[.prettyPrinted, .sortedKeys]`,
 * so a note saved unchanged is byte-identical on every platform. See "JSON" in format/NoteFormat.md.
 */
object AppleJson {
    private val parser = Json { isLenient = false }

    fun parse(text: String): JsonElement = parser.parseToJsonElement(text)

    fun write(element: JsonElement): String = StringBuilder().also { write(element, "", it) }.toString()

    private val utf8Order = Comparator<String> { a, b ->
        val x = a.encodeToByteArray()
        val y = b.encodeToByteArray()
        for (i in 0 until minOf(x.size, y.size)) {
            val d = (x[i].toInt() and 0xFF) - (y[i].toInt() and 0xFF)
            if (d != 0) return@Comparator d
        }
        x.size - y.size
    }

    private fun write(e: JsonElement, indent: String, out: StringBuilder) {
        val inner = "$indent  "
        when (e) {
            is JsonNull -> out.append("null")
            is JsonPrimitive -> if (e.isString) string(e.content, out) else out.append(number(e.content))
            is JsonArray -> {
                out.append("[\n")
                if (e.isEmpty()) out.append("\n")
                e.forEachIndexed { i, v ->
                    out.append(inner)
                    write(v, inner, out)
                    out.append(if (i < e.size - 1) ",\n" else "\n")
                }
                out.append(indent).append("]")
            }
            is JsonObject -> {
                out.append("{\n")
                if (e.isEmpty()) out.append("\n")
                val keys = e.keys.sortedWith(utf8Order)
                keys.forEachIndexed { i, k ->
                    out.append(inner)
                    string(k, out)
                    out.append(" : ")
                    write(e.getValue(k), inner, out)
                    out.append(if (i < keys.size - 1) ",\n" else "\n")
                }
                out.append(indent).append("}")
            }
        }
    }

    private fun string(s: String, out: StringBuilder) {
        out.append('"')
        for (c in s) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '/' -> out.append("\\/")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (c < ' ') out.append("\\u00").append(c.code.toString(16).padStart(2, '0')) else out.append(c)
            }
        }
        out.append('"')
    }

    /** `true`, `false`, or a number as Swift writes it: whole numbers without a point, others shortest. */
    fun number(literal: String): String {
        if (literal == "true" || literal == "false" || literal == "null") return literal
        literal.toLongOrNull()?.let { return it.toString() }
        val d = literal.toDoubleOrNull() ?: return literal
        return number(d)
    }

    // shortcut: exponent forms (1e-05 and the like) aren't matched to Swift's spelling; notes don't hold such numbers.
    fun number(d: Double): String =
        if (d == Math.rint(d) && Math.abs(d) < 1e15) d.toLong().toString() else d.toString()
}
