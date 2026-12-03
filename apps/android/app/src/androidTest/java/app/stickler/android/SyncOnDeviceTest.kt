package app.stickler.android

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.stickler.android.format.Note
import app.stickler.android.sync.NoteSync
import org.automerge.Document
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/** Automerge's native library loads on a device, and a note round-trips through its documents there. */
@RunWith(AndroidJUnit4::class)
class SyncOnDeviceTest {
    @Test fun aNoteRoundTripsOnTheDevice() {
        val text = InstrumentationRegistry.getInstrumentation().context.assets.open("objects.json").reader().readText()
        val note = Note.load(text)!!
        val shared = NoteSync.newSharedDocument()
        val personal = NoteSync.newPersonalDocument()
        NoteSync.apply(note, shared, personal)
        val back = NoteSync.note(Document.load(shared.save()), Document.load(personal.save()), note)
        assertEquals(text, back.encode())
    }
}
