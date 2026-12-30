package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class FxLookTest {
    @Test fun identityLeavesColoursAlone() {
        val o = FxLook.apply("none", .2f, .5f, .9f)
        assertArrayEquals(floatArrayOf(.2f, .5f, .9f), o, 0f)
        for (name in FxLook.NAMES) {
            val z = FxLook.blend(name, 0f, .3f, .6f, .1f)
            assertArrayEquals(name, floatArrayOf(.3f, .6f, .1f), z, 1e-6f)
        }
    }

    @Test fun everyLookStaysInRangeAcrossTheCube() {
        for (name in FxLook.NAMES) for (amount in listOf(.3f, 1f)) {
            val cube = FxLook.cube(name, amount, 9)
            for (r in cube) for (g in r) for (v in g) assertEquals(0xFF, v ushr 24)
            for (i in 0..8) for (j in 0..8) for (k in 0..8) {
                val o = FxLook.blend(name, amount, i / 8f, j / 8f, k / 8f)
                assertTrue("$name ${o.toList()}", o.all { it in -1e-6f..1f + 1e-6f })
            }
        }
    }

    @Test fun monoIsGreyAndKeepsBrightness() {
        val o = FxLook.apply("mono", 1f, 0f, 0f)
        assertEquals(o[0], o[1], 1e-6f); assertEquals(o[1], o[2], 1e-6f)
        assertEquals(.2126f, o[0], 1e-4f)
        assertArrayEquals(floatArrayOf(1f, 1f, 1f), FxLook.apply("mono", 1f, 1f, 1f), 1e-4f)
        assertArrayEquals(floatArrayOf(0f, 0f, 0f), FxLook.apply("mono", 0f, 0f, 0f), 1e-6f)
    }

    @Test fun noirAddsContrast() {
        assertTrue(FxLook.apply("noir", .7f, .7f, .7f)[0] > .7f)
        assertTrue(FxLook.apply("noir", .3f, .3f, .3f)[0] < .3f)
    }

    @Test fun warmAndCoolShiftTheRightChannels() {
        val w = FxLook.apply("warm", .5f, .5f, .5f); assertTrue(w[0] > .5f && w[2] < .5f)
        val c = FxLook.apply("cool", .5f, .5f, .5f); assertTrue(c[0] < .5f && c[2] > .5f)
    }

    @Test fun tealOrangeTintsShadowsTealAndHighlightsOrange() {
        val dark = FxLook.apply("tealOrange", .2f, .2f, .2f); assertTrue(dark[2] > dark[0])
        val bright = FxLook.apply("tealOrange", .8f, .8f, .8f); assertTrue(bright[0] > bright[2])
    }

    @Test fun fadeLiftsBlacksAndVividBoostsSaturation() {
        assertTrue(FxLook.apply("fade", 0f, 0f, 0f)[0] > .05f)
        val base = floatArrayOf(.6f, .4f, .4f)
        val v = FxLook.apply("vivid", base[0], base[1], base[2])
        assertTrue(v[0] - v[1] > base[0] - base[1])
    }

    @Test fun halfStrengthIsHalfway() {
        val full = FxLook.apply("sepia", .5f, .5f, .5f); val half = FxLook.blend("sepia", .5f, .5f, .5f, .5f)
        for (i in 0..2) assertEquals((.5f + full[i]) / 2, half[i], 1e-5f)
    }

    @Test fun cubeIndexesRedGreenBlueInThatOrder() {
        val cube = FxLook.cube("none", 1f, 5)
        val px = cube[4][0][0]
        assertEquals(255, (px shr 16) and 0xFF); assertEquals(0, (px shr 8) and 0xFF); assertEquals(0, px and 0xFF)
        assertEquals(255, cube[0][0][4] and 0xFF)
        assertThrows(IllegalArgumentException::class.java) { FxLook.cube("none", 1f, 1) }
    }

    @Test fun blurAndGrainParametersAreSane() {
        assertEquals(0f, FxLook.blurSigma(0f, 1080), 0f)
        assertEquals(14f, FxLook.blurSigma(1f, 1080), 1e-4f)
        assertEquals(7f, FxLook.blurSigma(1f, 540), 1e-4f)
        assertTrue(FxLook.blurSigma(.001f, 1080) >= .5f)
        assertEquals(0, FxLook.grainFrame(0, 4)); assertEquals(1, FxLook.grainFrame(90_000, 4))
        assertEquals(0, FxLook.grainFrame(4 * 83_333L, 4)); assertEquals(0, FxLook.grainFrame(-5, 4))
        assertTrue(FxLook.grainAlpha(1f) <= 1f)
    }

    @Test fun settingsParseAndRejectBadValues() {
        assertTrue(ClipFx.fromMap(null).isEmpty)
        val fx = ClipFx.fromMap(mapOf("look" to "sepia", "lookAmount" to .5, "grain" to .2, "vignette" to .3, "blur" to .1))
        assertTrue(fx.hasLook && !fx.isEmpty)
        assertFalse(ClipFx.fromMap(mapOf("look" to "sepia", "lookAmount" to 0.0)).hasLook)
        assertThrows(IllegalArgumentException::class.java) { ClipFx.fromMap(mapOf("look" to "lomo")) }
        assertThrows(IllegalArgumentException::class.java) { ClipFx.fromMap(mapOf("grain" to 2.0)) }
        assertThrows(IllegalArgumentException::class.java) { ClipFx.fromMap(mapOf("blur" to Double.NaN)) }
    }
}
