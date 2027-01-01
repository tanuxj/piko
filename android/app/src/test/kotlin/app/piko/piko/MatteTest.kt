package app.piko.piko

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class MatteTest {
    private fun mask(w: Int, h: Int, seed: Int) = ByteArray(w * h) { i -> (if ((i + seed) % w < w / 2) 255 else 0).toByte() }

    @Test fun masksSurviveTheFileRoundTrip() {
        val w = 16; val h = 10
        val masks = listOf(mask(w, h, 0), mask(w, h, 3), mask(w, h, 7))
        val file = File.createTempFile("matte", ".pkm")
        try {
            Matte(w, h, longArrayOf(1000, 1066, 1133), masks.map { Matte.pack(it) }).write(file)
            val back = Matte.read(file)
            assertEquals(w, back.width); assertEquals(h, back.height); assertEquals(3, back.count)
            for (i in masks.indices) assertArrayEquals(masks[i], back.mask(i))
            assertTrue(Matte.pack(masks[0]).size < w * h)
        } finally { file.delete() }
    }

    @Test fun aSampleTimeBlendsTheTwoMasksAroundIt() {
        val m = Matte(2, 2, longArrayOf(100, 200, 400), List(3) { Matte.pack(ByteArray(4)) })
        assertEquals(Triple(0, 0, 0f), m.around(50.0))
        assertEquals(Triple(2, 2, 0f), m.around(900.0))
        val (i, j, f) = m.around(300.0)
        assertEquals(1, i); assertEquals(2, j); assertEquals(.5f, f, 1e-6f)
        assertEquals(Triple(1, 2, 0f), m.around(200.0))
    }

    @Test fun damagedOrForeignFilesAreRefused() {
        val file = File.createTempFile("matte", ".pkm")
        try {
            file.writeBytes(byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8))
            assertThrows(IllegalArgumentException::class.java) { Matte.read(file) }
            assertThrows(IllegalArgumentException::class.java) { Matte.read(File(file.path + ".missing")) }
        } finally { file.delete() }
        assertThrows(IllegalArgumentException::class.java) {
            Matte(2, 2, longArrayOf(200, 100), List(2) { Matte.pack(ByteArray(4)) })
        }
    }

    @Test fun masksAreSmallAndEven() {
        assertEquals(256 to 144, Matte.sizeFor(1920, 1080))
        assertEquals(144 to 256, Matte.sizeFor(1080, 1920))
        assertEquals(256 to 256, Matte.sizeFor(500, 500))
    }

    @Test fun maskTimesAreSourceTimes() {
        // Frame times counted from the clip start (what Transformer gives) …
        assertEquals(2066L, MatteMaker.sourceMs(66_000, 0, 2000))
        // … or already in source time: either way the mask lands at its source ms.
        assertEquals(2066L, MatteMaker.sourceMs(2_066_000, 2_000_000, 2000))
        assertEquals(66L, MatteMaker.sourceMs(66_000, 0, 0))
    }

    @Test fun confidencesBecomeBytes() {
        assertArrayEquals(byteArrayOf(0, 128.toByte(), 255.toByte(), 255.toByte(), 0),
            MatteMaker.toBytes(floatArrayOf(0f, .5f, 1f, 2f, -1f)))
    }

    @Test fun cutoutSettingsAreRead() {
        val c = Cutout.fromMap(mapOf("matte" to "/p/m.pkm", "from" to 0, "to" to 900, "bg" to "color",
            "color" to 0xFFFF8000L, "feather" to .5, "invert" to true)) { File(it) }!!
        assertEquals(Cutout.COLOR, c.background)
        assertEquals(1f, c.r, 1e-6f); assertEquals(128 / 255f, c.g, 1e-6f); assertEquals(0f, c.b, 1e-6f)
        assertTrue(c.invert)
        assertEquals(Cutout.BLUR, Cutout.fromMap(mapOf("matte" to "m", "bg" to "blur")) { File(it) }!!.background)
        assertEquals(Cutout.NONE, Cutout.fromMap(mapOf("matte" to "m")) { File(it) }!!.background)
        assertNull(Cutout.fromMap(null) { File(it) })
        assertNull(Cutout.fromMap(mapOf("bg" to "blur")) { File(it) })
    }

    @Test fun cutoutShaderKeepsItsUniforms() {
        for (u in listOf("uMatteA", "uMatteB", "uMix", "uP", "uColor", "uRes")) assertTrue(u, MatteFx.FRAGMENT.contains(u))
        assertTrue(MatteFx.edge(0f) > 0f && MatteFx.edge(1f) < .5f)
    }
}
