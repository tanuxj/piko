package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class SpeechModelsTest {
    private fun zip(vararg entries: Pair<String, String>): File {
        val file = Files.createTempFile("pack", ".zip").toFile()
        ZipOutputStream(file.outputStream()).use { z ->
            for ((name, body) in entries) {
                z.putNextEntry(ZipEntry(name))
                z.write(body.toByteArray())
                z.closeEntry()
            }
        }
        return file
    }

    @Test fun registryIsPinnedAndUnique() {
        assertEquals(SpeechModels.all.size, SpeechModels.all.map { it.id }.toSet().size)
        for (m in SpeechModels.all) {
            assertTrue(m.id, Regex("[0-9a-f]{32}").matches(m.md5))
            assertTrue(m.url.startsWith("https://alphacephei.com/vosk/models/vosk-model-small-"))
            assertTrue(m.bytes in 10_000_000..120_000_000)
        }
        assertEquals("English (US)", SpeechModels.find("en-us").label)
    }

    @Test fun unpacksAModelFolder() {
        val dir = Files.createTempDirectory("stt").toFile()
        SpeechModels.unzip(zip("m/am/final.mdl" to "x", "m/conf/model.conf" to "y"), dir, AtomicBoolean(false))
        assertTrue(File(dir, "m/am/final.mdl").isFile)
        assertTrue(File(dir, "m/conf/model.conf").isFile)
    }

    @Test fun refusesFilesThatEscapeTheFolder() {
        val dir = Files.createTempDirectory("stt").toFile()
        val bad = zip("../evil.txt" to "boom")
        var failed = false
        try { SpeechModels.unzip(bad, dir, AtomicBoolean(false)) } catch (e: IllegalArgumentException) { failed = true }
        assertTrue(failed)
        assertFalse(File(dir.parentFile, "evil.txt").exists())
    }

    @Test fun installedNeedsBothFolders() {
        val root = Files.createTempDirectory("root").toFile()
        val model = SpeechModels.find("en-us")
        assertFalse(SpeechModels.installed(root, model))
        File(SpeechModels.dir(root, model), "am").mkdirs()
        assertFalse(SpeechModels.installed(root, model))
        File(SpeechModels.dir(root, model), "conf").mkdirs()
        assertTrue(SpeechModels.installed(root, model))
        SpeechModels.delete(root, model)
        assertFalse(SpeechModels.installed(root, model))
    }
}
