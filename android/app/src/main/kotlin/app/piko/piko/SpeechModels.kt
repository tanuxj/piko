package app.piko.piko

import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipInputStream

/**
 * The offline speech models Piko can use (small Vosk models, Apache 2.0, from alphacephei.com).
 * A model is downloaded once on request, checked against a pinned MD5 and unpacked into app storage;
 * after that, captions are made with no network at all.
 */
object SpeechModels {
    class Model(val id: String, val label: String, val name: String, val md5: String, val bytes: Long) {
        val url get() = "https://alphacephei.com/vosk/models/$name.zip"
    }

    val all = listOf(
        Model("en-us", "English (US)", "vosk-model-small-en-us-0.15", "09ab50ccd62b674cbaa231b825f9c1cb", 41_205_931),
        Model("en-in", "English (India)", "vosk-model-small-en-in-0.4", "62fd085f33c8c5fc01a235030e2a1fe3", 37_573_330),
        Model("hi", "Hindi", "vosk-model-small-hi-0.22", "80f1265262c9a8a515f2707498e1b485", 44_458_845),
        Model("es", "Spanish", "vosk-model-small-es-0.42", "2d5c94f9859a84881a0ef744738ebd31", 39_817_833),
        Model("fr", "French", "vosk-model-small-fr-0.22", "8873b1234503f6edd55f54bfff31cf3e", 42_233_323),
        Model("de", "German", "vosk-model-small-de-0.15", "4f21f92c0897b48287ef8839420608eb", 46_499_967),
        Model("pt", "Portuguese", "vosk-model-small-pt-0.3", "458c69371c5a0b9ab6ee8fa417bf89da", 32_453_112),
        Model("it", "Italian", "vosk-model-small-it-0.22", "fbd8f9c72cbb8c3dfa3e4581bd3585f4", 49_665_141),
        Model("ru", "Russian", "vosk-model-small-ru-0.22", "d1759dc83eb8fd87850129afbd9f4b7b", 46_236_750),
        Model("tr", "Turkish", "vosk-model-small-tr-0.3", "198511631860597639a0ebf779263fcf", 36_855_784),
        Model("nl", "Dutch", "vosk-model-small-nl-0.22", "4582e1f20d6849099da08511f9797017", 40_441_176),
        Model("ja", "Japanese", "vosk-model-small-ja-0.22", "0e3163dd62dfb0d823353718ac3cbf79", 49_704_573),
        Model("ko", "Korean", "vosk-model-small-ko-0.22", "fa8029a173787a159e0e72fe6135f890", 86_914_329),
        Model("cn", "Chinese", "vosk-model-small-cn-0.22", "d1a8e82933dcc7632667c036b0bb3dbb", 43_898_754),
    )

    fun find(id: String) = all.firstOrNull { it.id == id } ?: throw IllegalArgumentException("Unknown language.")

    fun dir(root: File, model: Model) = File(root, "stt/${model.id}")

    /** A finished unpack always has the acoustic model and its config. */
    fun installed(root: File, model: Model): Boolean {
        val d = dir(root, model)
        return File(d, "am").isDirectory && File(d, "conf").isDirectory
    }

    fun delete(root: File, model: Model) {
        dir(root, model).deleteRecursively()
    }

    /** Downloads, verifies and unpacks [model]. Calls [progress] with 0..1 (download is 90%, unpack the rest). */
    fun download(root: File, model: Model, cancel: AtomicBoolean, progress: (Float) -> Unit) {
        val stt = File(root, "stt").apply { mkdirs() }
        val part = File(stt, "${model.id}.zip.part")
        val temp = File(stt, "${model.id}.tmp")
        part.delete()
        temp.deleteRecursively()
        try {
            val connection = URL(model.url).openConnection() as HttpURLConnection
            connection.connectTimeout = 15_000
            connection.readTimeout = 30_000
            try {
                check(connection.responseCode == 200) { "The language pack server answered ${connection.responseCode}." }
                val total = connection.contentLengthLong.takeIf { it > 0 } ?: model.bytes
                val digest = MessageDigest.getInstance("MD5")
                var done = 0L
                connection.inputStream.use { input ->
                    FileOutputStream(part).use { output ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            if (cancel.get()) throw SpeechDecoder.CancelledException()
                            val n = input.read(buffer)
                            if (n < 0) break
                            output.write(buffer, 0, n)
                            digest.update(buffer, 0, n)
                            done += n
                            progress(.9f * (done.toFloat() / total).coerceIn(0f, 1f))
                        }
                    }
                }
                val md5 = digest.digest().joinToString("") { "%02x".format(it) }
                check(md5 == model.md5) { "The downloaded language pack is damaged. Try again." }
            } finally {
                connection.disconnect()
            }
            unzip(part, temp, cancel)
            val top = temp.listFiles()?.singleOrNull { it.isDirectory } ?: temp
            check(File(top, "am").isDirectory) { "The language pack has an unexpected layout." }
            val target = dir(root, model)
            target.deleteRecursively()
            check(top.renameTo(target)) { "Could not save the language pack." }
            progress(1f)
        } finally {
            part.delete()
            temp.deleteRecursively()
        }
    }

    internal fun unzip(zip: File, into: File, cancel: AtomicBoolean) {
        into.mkdirs()
        val root = into.canonicalFile
        ZipInputStream(zip.inputStream().buffered()).use { z ->
            while (true) {
                if (cancel.get()) throw SpeechDecoder.CancelledException()
                val entry = z.nextEntry ?: break
                val out = File(into, entry.name).canonicalFile
                require(out.path == root.path || out.path.startsWith(root.path + File.separator)) { "Unsafe file in the language pack." }
                if (entry.isDirectory) {
                    out.mkdirs()
                } else {
                    out.parentFile?.mkdirs()
                    FileOutputStream(out).use { z.copyTo(it) }
                }
            }
        }
    }
}
