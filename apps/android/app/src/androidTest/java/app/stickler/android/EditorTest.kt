package app.stickler.android

import android.text.Spanned
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.stickler.android.editor.NoteContent
import app.stickler.android.editor.NoteEditText
import app.stickler.android.format.Note
import app.stickler.android.format.int
import app.stickler.android.format.str
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Editor behaviours, on a device: the fixtures come in as assets (see app/build.gradle.kts). */
@RunWith(AndroidJUnit4::class)
class EditorTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private fun fixture(name: String) = Note.load(InstrumentationRegistry.getInstrumentation().context.assets.open(name).reader().readText())!!

    private fun editor(note: Note) = NoteEditText(context).also { Library.init(context); it.load(note) }

    /** Types `text` at the caret, a character at a time. Call on the main thread. */
    private fun type(e: NoteEditText, text: String) {
        for (ch in text) { val at = e.selectionStart; e.text!!.replace(at, e.selectionEnd, ch.toString()) }
    }

    /** As the Mac's unknownKeysSurviveEditing: typing before everything keeps every unknown key, and moves every object. */
    @Test fun unknownKeysSurviveEditing() {
        val note = fixture("unknown.json")
        lateinit var edited: Note
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val e = editor(note)
            e.setSelection(0)
            type(e, "Hi ")
            edited = e.content(note)
        }
        assertTrue(edited.text.startsWith("Hi Future"))
        for (key in listOf("links", "images", "stamps", "tables")) {
            assertEquals(key, note.json[key].toString().let { (note.json.getValue(key) as kotlinx.serialization.json.JsonArray).map { o -> (o as kotlinx.serialization.json.JsonObject).int("location")!! + 3 } },
                (edited.json.getValue(key) as kotlinx.serialization.json.JsonArray).map { o -> (o as kotlinx.serialization.json.JsonObject).int("location") })
        }
        assertEquals(note.json["futureNoteKey"], edited.json["futureNoteKey"])
        assertEquals("fraction", edited.images.first().let { (it["crop"] as kotlinx.serialization.json.JsonObject).str("unit") })
        assertEquals(note.tables.first().minus("location"), edited.tables.first().minus("location"))
        assertEquals(1, edited.anchors.size); assertEquals(1, edited.checklist.size)
    }

    /** Loaded and taken back without an edit, every fixture's content is what it was (objects in text order). */
    @Test fun editorKeepsEveryFixture() {
        for (name in InstrumentationRegistry.getInstrumentation().context.assets.list("")!!.filter { it.endsWith(".json") && !it.endsWith(".saved.json") }) {
            val note = fixture(name)
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                val s = NoteContent.editable(note) { 0 }
                val back = NoteContent.note(note, s as Spanned)
                assertEquals(name, note.text, back.text)
                assertEquals(name, note.bold.sortedBy { it.location }, back.bold)
                assertEquals(name, note.widgets.sortedBy { it.int("location") }, back.widgets)
            }
        }
    }

    @Test fun typingTriggersAndReturnInLists() {
        InstrumentationRegistry.getInstrumentation().runOnMainSync {
            val note = Note.new()
            val e = editor(note)
            type(e, "- milk\nbread\n\n-[eggs")
            assertEquals("• milk\n• bread\n[ ] eggs", e.text.toString())
        }
    }
}
