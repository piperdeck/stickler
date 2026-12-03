package app.stickler.android

import app.stickler.android.format.Obj
import app.stickler.android.format.Paste
import app.stickler.android.format.StampFormat
import app.stickler.android.format.Styled
import app.stickler.android.format.str
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneOffset

/** Pasted text turned into note content, as the Mac's paste does. */
class PasteTest {
    private fun convert(text: String, first: Paste.FirstLine = Paste.FirstLine.CONVERT): Styled =
        Styled(Paste.sanitize(text)).also { Paste.convert(it, first, inCode = false, stampFormat = StampFormat.ISO) }

    @Test fun highlights() {
        val s = convert("a ==bright== b `==code==`")
        assertEquals("a bright b `==code==`", s.toString())
        assertEquals("yellow", s.attrs[2].highlight)
        assertNull(s.attrs[0].highlight)
    }

    @Test fun linksBecomeChips() {
        val lone = convert("  https://example.com/x  ")
        assertEquals("￼", lone.toString())
        assertEquals("https://example.com/x", lone.attrs[0].obj!!.json.str("url"))
        val md = convert("see [Docs](https://d.io/a) and [x](ftp://no)")
        assertEquals("see ￼ and [x](ftp://no)", md.toString())
        assertEquals("Docs", (md.attrs[4].obj as Obj.Link).json.str("title"))
    }

    @Test fun stampsAndWidgetsAndTables() {
        val s = convert("due [2026-11-19 14:30] or [2026-11-20]\n:sum ↑\n---\n| a | b |\n| --- | :-: |\n| 1 | x\\|y |\nend")
        val objects = s.objects().map { it.second }
        assertEquals(listOf("now", "today"), objects.filterIsInstance<Obj.Stamp>().map { it.json.str("kind") })
        assertEquals(listOf("sum" to "up", "hr" to "down"), objects.filterIsInstance<Obj.Widget>().map { it.json.str("kind") to it.json.str("direction") })
        val table = objects.filterIsInstance<Obj.Table>().single()
        assertEquals("""[["a","b"],["1","x|y"]]""", table.json["cells"].toString())
        assertEquals("due ￼ or ￼\n￼\n￼\n￼\nend", s.toString())
        val date = (objects[0] as Obj.Stamp).json.str("date")!!
        assertEquals(LocalDateTime.of(2026, 11, 19, 14, 30).atZone(java.time.ZoneId.systemDefault()).toInstant().toString().replace(".000", ""), date)
        assertNull(Paste.parseStamp("hello world", StampFormat.ISO))
        assertEquals("today", Paste.parseStamp("2026-01-02", StampFormat.ISO, ZoneOffset.UTC)!!.first)
    }

    @Test fun listsAndQuotes() {
        assertEquals("• one\n\t• two\n[ ] task\n[x] done\n> quote\n\t> deeper\n￼ step",
            convert("- one\n  - two\n- [ ] task\n* [x] done\n> quote\n> > deeper\n1. step").toString())
        // The first line joins the line it's pasted into: converted, stripped or kept as it was.
        assertEquals("one\n• two", convert("- one\n- two", Paste.FirstLine.STRIP).toString())
        assertEquals("- one\n• two", convert("- one\n- two", Paste.FirstLine.KEEP).toString())
        // Code stays as it is.
        assertEquals("```\n- x\n```", convert("```\n- x\n```").toString())
        assertTrue(convert("1. a").objects().single().second is Obj.Widget)
    }
}
