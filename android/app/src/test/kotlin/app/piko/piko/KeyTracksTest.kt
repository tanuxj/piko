package app.piko.piko

import org.junit.Assert.*
import org.junit.Test

class KeyTracksTest {
    @Test fun everyEasingKeepsItsEndpoints() {
        for (t in Easing.TYPES) {
            val bz = if (t == "bezier") listOf(.25f, .1f, .25f, 1f) else null
            assertEquals(t, 0f, Easing.apply(t, bz, 0f), 1e-4f)
            assertEquals(t, 1f, Easing.apply(t, bz, 1f), 1e-3f)
        }
    }

    @Test fun easingShapes() {
        assertEquals(.5f, Easing.apply("linear", null, .5f), 1e-6f)
        assertEquals(0f, Easing.apply("hold", null, .999f), 0f)
        assertTrue(Easing.apply("easeIn", null, .5f) < .5f)
        assertTrue(Easing.apply("easeOut", null, .5f) > .5f)
        assertEquals(.5f, Easing.apply("easeInOut", null, .5f), 1e-6f)
        assertEquals(.5f, Easing.apply("smooth", null, .5f), 1e-6f)
        assertTrue("overshoot passes 1", (1..99).any { Easing.apply("overshoot", null, it / 100f) > 1.02f })
        assertTrue("elastic passes 1", (1..99).any { Easing.apply("elastic", null, it / 100f) > 1.02f })
        assertTrue("spring passes 1", (1..99).any { Easing.apply("spring", null, it / 100f) > 1.02f })
        assertTrue("bounce stays in range", (0..100).all { Easing.apply("bounce", null, it / 100f) in 0f..1.0001f })
    }

    @Test fun bezierMatchesLinearHandlesAndCssEase() {
        for (i in 0..10) assertEquals(i / 10f, Easing.bezier(listOf(0f, 0f, 1f, 1f), i / 10f), 1e-3f)
        // CSS "ease" cubic-bezier(.25,.1,.25,1) at .5 is about .802
        assertEquals(.802f, Easing.bezier(listOf(.25f, .1f, .25f, 1f), .5f), 5e-3f)
        val mono = (0..100).map { Easing.bezier(listOf(.42f, 0f, .58f, 1f), it / 100f) }
        assertTrue(mono.zipWithNext().all { (a, b) -> b >= a - 1e-4f })
    }

    private fun tracks() = PropTracks(mapOf(
        "x" to listOf(Key(0, -1f), Key(1000, 1f)),
        "opacity" to listOf(Key(500, 0f, "hold"), Key(1500, 1f)),
        "scale" to listOf(Key(0, 1f, "bezier", listOf(.42f, 0f, .58f, 1f)), Key(1000, 2f), Key(2000, 1f))))

    @Test fun interpolatesClampsAndFallsBack() {
        val t = tracks()
        assertEquals(0f, t.at("x", 500.0, 9f), 1e-6f)
        assertEquals(-1f, t.at("x", -50.0, 9f), 1e-6f)
        assertEquals(1f, t.at("x", 5000.0, 9f), 1e-6f)
        assertEquals(7f, t.at("y", 500.0, 7f), 0f)
        assertEquals(0f, t.at("opacity", 1400.0, 1f), 0f)   // hold
        assertEquals(1f, t.at("opacity", 1500.0, 1f), 1e-6f)
        assertEquals(1.5f, t.at("scale", 500.0, 1f), 1e-3f) // symmetric bezier at the midpoint
        assertEquals(1.5f, t.at("scale", 1500.0, 1f), 1e-3f) // linear second segment 2 -> 1
    }

    @Test fun validationRejectsBadTracks() {
        assertThrows(IllegalArgumentException::class.java) { PropTracks(mapOf("nope" to listOf(Key(0, 0f)))) }
        assertThrows(IllegalArgumentException::class.java) { PropTracks(mapOf("x" to listOf(Key(0, 2f)))) }
        assertThrows(IllegalArgumentException::class.java) { PropTracks(mapOf("x" to listOf(Key(10, 0f), Key(10, 1f)))) }
        assertThrows(IllegalArgumentException::class.java) { Key(0, 0f, "bezier", null) }
        assertThrows(IllegalArgumentException::class.java) { Key(0, 0f, "zoomy") }
        assertTrue(AnimProps.isAllowed("fx3.a")); assertFalse(AnimProps.isAllowed("fx9.a"))
    }

    @Test fun parsesTheDartPayload() {
        val t = PropTracks.fromMap(mapOf("x" to listOf(
            mapOf("ms" to 0, "v" to -0.5), mapOf("ms" to 800, "v" to 0.5, "i" to "bezier", "bz" to listOf(.3, 0, .7, 1)))))
        assertEquals(0f, t.at("x", 400.0, 0f), 0.05f)
        assertTrue(PropTracks.fromMap(null).isEmpty)
    }

    @Test fun clockMapsCompositionToSourceTime() {
        val c = ClipClock(2_000_000L, 1000L, ClipSpeed.NORMAL)
        assertEquals(1000.0, c.sourceMs(2_000_000L), 1e-6)
        assertEquals(1500.0, c.sourceMs(2_500_000L), 1e-6)
    }
}
