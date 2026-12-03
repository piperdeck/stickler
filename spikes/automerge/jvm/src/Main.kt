import app.stickler.android.format.AppleJson
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.automerge.AmValue
import org.automerge.Document
import org.automerge.ObjectId
import org.automerge.ObjectType
import org.automerge.repo.AutomergeUrl
import org.automerge.repo.Repo
import org.automerge.repo.websocket.WebSocketDialer
import java.io.File
import java.net.URI
import kotlin.system.exitProcess

// roundtrip <fixtures> <out>        every fixture → document → saved bytes → loaded → note, compared
// load <fixtures> <out>             Swift's saved documents, loaded and compared
// edit <out>                        objects.swift.automerge with "🎉 " inserted at the start → objects.jvm-edit.automerge
// folds <out>                      writes a fold for the heading as a cursor, reads Swift's back (see Swift's "folds")
// repo-get <ws> <url> <fixture>     finds Swift's document on the server, compares it, then appends a line to it

var failures = 0
fun check(ok: Boolean, what: String) {
    println(if (ok) "  ok    $what" else "  FAIL  $what")
    if (!ok) failures++
}

fun fixtures(dir: String) = File(dir).listFiles()!!.filter { it.extension == "json" }.sortedBy { it.path }

fun compare(note: JsonObject, fixture: File, label: String) {
    val original = fixture.readText()
    val expected = AppleJson.write(canonical(AppleJson.parse(original).jsonObject))
    val got = AppleJson.write(note)
    check(got == expected, "$label: same bytes as the fixture with ranges sorted")
    if (got != expected) File(System.getProperty("java.io.tmpdir"), "${fixture.nameWithoutExtension}.jvm-got.json").writeText(got)
    if (got != original) println("        (differs from the fixture file itself)")
}

fun main(args: Array<String>) {
    when (args.getOrNull(0)) {
        "roundtrip" -> {
            val out = File(args[2]).apply { mkdirs() }
            for (fixture in fixtures(args[1])) {
                val data = fixture.readText()
                println(fixture.nameWithoutExtension)
                // Not a check: legacy.json is in an old form on purpose.
                if (AppleJson.write(AppleJson.parse(data)) != data) println("        (AppleJson doesn't rewrite this fixture byte for byte)")
                val doc = Document()
                doc.change { fill(it, AppleJson.parse(data).jsonObject) }
                compare(render(doc), fixture, "in memory")
                val saved = doc.save()
                File(out, "${fixture.nameWithoutExtension}.jvm.automerge").writeBytes(saved)
                compare(render(Document.load(saved)), fixture, "saved and loaded")
            }
        }
        "load" -> for (fixture in fixtures(args[1])) {
            println(fixture.nameWithoutExtension)
            val doc = Document.load(File(args[2], "${fixture.nameWithoutExtension}.swift.automerge").readBytes())
            compare(render(doc), fixture, "made by Swift, loaded here")
        }
        "edit" -> {
            val doc = Document.load(File(args[1], "objects.swift.automerge").readBytes())
            val textId = (doc.get(ObjectId.ROOT, "text").get() as AmValue.Text).id
            doc.change { it.spliceText(textId, 0, 0, "🎉 ") }
            File(args[1], "objects.jvm-edit.automerge").writeBytes(doc.save())
            println("wrote objects.jvm-edit.automerge")
        }
        "folds" -> {
            // The JVM's half of Swift's "folds": write a fold for the heading, read Swift's back.
            val out = File(args[1])
            val shared = Document.load(File(out, "objects.swift.automerge").readBytes())
            val textId = (shared.get(ObjectId.ROOT, "text").get() as AmValue.Text).id
            val text = shared.text(textId).get()
            val off = Offsets(text)
            val heading = text.length - "## Target heading".length
            val mine = shared.makeCursor(textId, off.toDoc(heading))
            val personal = Document()
            personal.change { tx ->
                val folds = tx.set(ObjectId.ROOT, "collapsed", ObjectType.LIST)
                tx.insert(folds, 0, mine.toBytes())
            }
            File(out, "personal.jvm.automerge").writeBytes(personal.save())
            val loaded = Document.load(File(out, "personal.swift.automerge").readBytes())
            val list = (loaded.get(ObjectId.ROOT, "collapsed").get() as AmValue.List).id
            val bytes = (loaded.get(list, 0).get() as AmValue.Bytes).value
            check(bytes.contentEquals(mine.toBytes()), "Swift's cursor for the heading has the same bytes as this one")
            check(off.fromDoc(shared.lookupCursorIndex(textId, org.automerge.Cursor.fromBytes(bytes))) == heading,
                "Swift's fold, rebuilt here, finds the heading")
        }
        "repo-get" -> {
            val repo = Repo.load()
            repo.dial(WebSocketDialer(URI(args[1])))
            val handle = repo.find(AutomergeUrl.parse(args[2])).get().orElse(null)
            check(handle != null, "found Swift's document on the server")
            if (handle != null) {
                // find() can return before the first sync round finishes: wait until the heads stop moving.
                var heads = ""
                while (true) {
                    Thread.sleep(1000)
                    val now = handle.withDocument { d -> d.heads.joinToString { it.toString() } }.get()
                    if (now == heads) break
                    heads = now
                }
                val note = handle.withDocument { render(it) }.get()
                compare(note, File(args[3]), "pushed by Swift, pulled here")
                handle.withDocument { doc ->
                    val textId = (doc.get(ObjectId.ROOT, "text").get() as AmValue.Text).id
                    doc.change { it.spliceText(textId, doc.length(textId), 0, "\nfrom Java ☕") }
                }.get()
                Thread.sleep(3000)
            }
            repo.close()
        }
        "repo-type" -> {
            // repo-type <ws> <url> <label> <out>: as Swift's: types at the end of the first line, one
            // character per change, while another client does the same, then writes the text it ends with.
            val repo = Repo.load()
            repo.dial(WebSocketDialer(URI(args[1])))
            val handle = repo.find(AutomergeUrl.parse(args[2])).get().orElseThrow()
            Thread.sleep(1000)
            // The caret is kept on the character before it (the one just typed), as an editor should keep
            // it: a caret tied to the character after it would interleave two people typing at the same spot.
            val (textId, first) = handle.withDocument { doc ->
                val id = (doc.get(ObjectId.ROOT, "text").get() as AmValue.Text).id
                val text = doc.text(id).get()
                // Both clients start after the same character, the "s" ending the fixture's first line ("# Links and things").
                id to doc.makeCursor(id, text.codePointCount(0, text.indexOf("things") + 6).toLong() - 1)
            }.get()
            var before = first
            val typed = " [${args[3]}:Java types here ☕ 🎉 one character at a time]"
            val started = System.currentTimeMillis() / 1000.0
            typed.codePoints().forEach { cp ->
                before = handle.withDocument { doc ->
                    val at = doc.lookupCursorIndex(textId, before) + 1
                    doc.change { it.spliceText(textId, at, 0, String(Character.toChars(cp))) }
                    doc.makeCursor(textId, at)
                }.get()
                Thread.sleep(40)
            }
            println("typed from %.2f to %.2f".format(started, System.currentTimeMillis() / 1000.0))
            var heads = ""
            while (true) {
                Thread.sleep(3000)
                val now = handle.withDocument { d -> d.heads.joinToString { it.toString() } }.get()
                if (now == heads) break
                heads = now
            }
            val text = handle.withDocument { it.text(textId).get() }.get()
            File(args[4]).writeText(text)
            check(typed in text, "what was typed here is in one piece")
            repo.close()
        }
        else -> { println("usage: roundtrip|load|edit|repo-get|repo-type …"); exitProcess(2) }
    }
    println(if (failures == 0) "all passed" else "$failures failed")
    exitProcess(if (failures == 0) 0 else 1)
}
