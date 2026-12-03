package app.stickler.android.format

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

// What a note shows as its title, preview and search text: the Mac's Note+Display.swift.

/** What a stamp's chip shows. */
fun stampDisplay(date: Instant, kind: String, zone: ZoneId = ZoneId.systemDefault()): String =
    (if (kind == "now") DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT) else DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))
        .withZone(zone).format(date)

fun Note.tags(): List<String> = TagParser.tags(text)

fun Note.hasTag(startingWith: String) = TagParser.key(startingWith).let { q -> tags().any { TagParser.key(it).startsWith(q) } }

/** The text with each link as its title and each stamp as its date, and other objects left out. */
val Note.displayText: String
    get() {
        val replacements = HashMap<Int, String>()
        links.forEach { l -> l.int("location")?.let { replacements[it] = Links.displayTitle(l.str("title") ?: "", l.str("url") ?: "") } }
        (images + widgets + tables).forEach { o -> o.int("location")?.let { replacements[it] = "" } }
        stamps.forEach { s -> s.int("location")?.let { replacements[it] = stampDisplay(parseDate(s.str("date")) ?: Instant.EPOCH, s.str("kind") ?: "now") } }
        checklist.filter { it.str("kind") != "item" }.forEach { c ->
            c.int("location")?.let { replacements[it] = if (c.str("kind") == "done") "Done" else c.str("text") ?: "" }
        }
        if (replacements.isEmpty()) return text
        return buildString {
            text.forEachIndexed { i, ch -> if (ch == '\uFFFC' && i in replacements) append(replacements[i]) else append(ch) }
        }
    }

private fun isOnlyTags(line: String): Boolean {
    val spans = TagParser.spans(line, Span(0, line.length))
    if (spans.isEmpty()) return false
    var rest = line
    for (s in spans.reversed()) rest = rest.removeRange(s.location, s.end)
    return rest.isBlank()
}

/** The custom title if there is one, otherwise the first line with text that isn't only tags. */
val Note.title: String
    get() {
        customTitle.trim().takeIf { it.isNotEmpty() }?.let { return it }
        val lines = LineParser.contentLines(displayText)
        return lines.map { HeadingParser.stripped(it).trim() }.firstOrNull { it.isNotEmpty() && !isOnlyTags(it) }
            ?: lines.map { it.trim() }.firstOrNull { it.isNotEmpty() } ?: ""
    }

/** The lines after the title, for a card's preview. */
val Note.preview: String
    get() {
        val lines = LineParser.contentLines(displayText).map { HeadingParser.stripped(it).trim() }.filter { it.isNotEmpty() }
        val t = title
        val rest = if (customTitle.isBlank()) lines.dropWhile { it != t }.drop(1).ifEmpty { lines.filter { it != t } } else lines
        return rest.joinToString("\n")
    }

/** Whether every word of `terms` is in the note; `#name` matches a tag starting with `name`. */
fun Note.matches(terms: List<String>, markdown: Markdown = Markdown()): Boolean {
    val haystack = (listOf(displayText) + links.mapNotNull { it.str("url") } + tables.map { markdown.table(it) } + stamps.map(markdown::stampText))
        .joinToString("\n")
    return terms.all { term ->
        if (term.length > 1 && term.startsWith("#")) hasTag(term.drop(1))
        else java.text.Normalizer.normalize(haystack, java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
            .contains(java.text.Normalizer.normalize(term, java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}"), ""), ignoreCase = true)
    }
}

val Note.isBlank get() = images.isEmpty() && widgets.isEmpty() && tables.isEmpty() && stamps.isEmpty() && displayText.isBlank()
