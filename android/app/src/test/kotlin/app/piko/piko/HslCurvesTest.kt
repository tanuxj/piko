package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class HslCurvesTest {
    private fun grade(vararg pairs: Pair<String, List<List<Double>>>) =
        ClipGrade.fromMap(pairs.toMap().mapValues { it.value })

    // Hue of pure green is 1/3 of a turn.
    private val dipAtGreen = listOf(listOf(0.0, .5), listOf(.25, .5), listOf(.333, 0.0), listOf(.42, .5), listOf(1.0, .5))
    private val liftAtGreen = listOf(listOf(0.0, .5), listOf(.25, .5), listOf(.333, 1.0), listOf(.42, .5), listOf(1.0, .5))

    @Test fun flatCurvesAreNeutralAndKeepTheGradeEmpty() {
        assertTrue(ClipGrade().isEmpty)
        val g = ClipGrade()
        val out = g.apply(.2f, .6f, .4f)
        assertEquals(.2f, out[0], 1e-5f); assertEquals(.6f, out[1], 1e-5f); assertEquals(.4f, out[2], 1e-5f)
    }

    @Test fun hueVsSatDesaturatesOnlyTheChosenHue() {
        val g = grade("hueSat" to dipAtGreen)
        assertFalse(g.isEmpty)
        val green = g.apply(0f, 1f, 0f)
        val chroma = green.max() - green.min()
        assertTrue("green should lose most of its colour, chroma=$chroma", chroma < .35f)
        val red = g.apply(1f, 0f, 0f)
        assertEquals(1f, red[0], 1e-3f); assertEquals(0f, red[1], 1e-3f); assertEquals(0f, red[2], 1e-3f)
    }

    @Test fun hueVsSatCanBoostAndGreysAreUntouched() {
        val g = grade("hueSat" to liftAtGreen)
        val muted = g.apply(.4f, .6f, .4f)       // a dull green
        val before = .6f - .4f
        assertTrue(muted[1] - muted[0] > before)
        val grey = g.apply(.5f, .5f, .5f)
        for (v in grey) assertEquals(.5f, v, 1e-5f)
    }

    @Test fun hueVsHueRotatesTheChosenColour() {
        val shiftRedToOrange = listOf(listOf(0.0, .6), listOf(.2, .5), listOf(1.0, .6))
        val g = grade("hueHue" to shiftRedToOrange)
        val out = g.apply(1f, 0f, 0f)
        assertTrue("red should pick up green, got ${out.toList()}", out[1] > .15f)
        assertEquals(1f, out[0], .02f)
        val blue = g.apply(0f, 0f, 1f)
        assertEquals(1f, blue[2], .02f)
    }

    @Test fun hueVsLumBrightensTheChosenColour() {
        val brightGreen = listOf(listOf(0.0, .5), listOf(.25, .5), listOf(.333, 1.0), listOf(.42, .5), listOf(1.0, .5))
        val g = grade("hueLum" to brightGreen)
        val base = ClipGrade().apply(.1f, .5f, .1f)
        val out = g.apply(.1f, .5f, .1f)
        assertTrue(out[0] + out[1] + out[2] > base[0] + base[1] + base[2] + .1f)
    }

    @Test fun lumVsSatActsOnBrightness() {
        val muteBright = listOf(listOf(0.0, .5), listOf(.5, .5), listOf(1.0, 0.0))
        val g = grade("lumSat" to muteBright)
        val dark = g.apply(.2f, .05f, .05f)
        assertEquals(.2f, dark[0], .03f)
        val bright = g.apply(1f, .6f, .6f)
        assertTrue("a bright colour should lose saturation", (bright.max() - bright.min()) < .25f)
    }

    @Test fun hueCurveEndsAreJoinedSoRedDoesNotJump() {
        val mismatched = listOf(listOf(0.0, 1.0), listOf(.5, .5), listOf(1.0, 0.0))
        val g = grade("hueSat" to mismatched)
        val a = g.apply(1f, 0f, .01f)   // hue just under a full turn
        val b = g.apply(1f, .01f, 0f)   // hue just over zero
        assertEquals(a[1] + a[2], b[1] + b[2], .05f)
    }

    @Test fun badCurvesAreRejected() {
        for (curve in listOf(
            listOf(listOf(0.0, .5)),
            listOf(listOf(0.0, 1.5), listOf(1.0, .5)),
            listOf(listOf(-.1, .5), listOf(1.0, .5)),
        )) try { grade("hueSat" to curve); fail("expected a rejection") } catch (_: IllegalArgumentException) {}
    }

    @Test fun hslRoundTripsColours() {
        for (c in listOf(floatArrayOf(.9f, .2f, .3f), floatArrayOf(.1f, .8f, .5f), floatArrayOf(.3f, .3f, .9f))) {
            val hsl = Hsl.fromRgb(c[0], c[1], c[2])!!
            val back = Hsl.toRgb(hsl[0], hsl[1], hsl[2])
            for (i in 0..2) assertEquals(c[i], back[i], 1e-4f)
        }
    }
}
