import app.stickler.android.format.AppleJson
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.automerge.AmValue
import org.automerge.Document
import org.automerge.ObjectId
import org.automerge.repo.AutomergeUrl
import org.automerge.repo.Repo
import org.automerge.repo.websocket.WebSocketDialer
import java.io.File
import java.net.URI
import kotlin.system.exitProcess

// roundtrip <fixtures> <out>        every fixture → document → saved bytes → loaded → note, compared
// load <fixtures> <out>             Swift's saved documents, loaded and compared
// edit <out>                        objects.swift.automerge with "🎉 " inserted at the start → objects.jvm-edit.automerge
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
        else -> { println("usage: roundtrip|load|edit|repo-get …"); exitProcess(2) }
    }
    println(if (failures == 0) "all passed" else "$failures failed")
    exitProcess(if (failures == 0) 0 else 1)
}
