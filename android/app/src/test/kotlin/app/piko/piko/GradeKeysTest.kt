package app.piko.piko

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class GradeKeysTest {
    private fun key(ms: Int, grade: Map<String, Any?>) = mapOf("ms" to ms, "grade" to grade)

    @Test fun keysAreReadInOrderWithTheirLutsResolved() {
        val keys = GradeKeys.read(listOf(
            key(0, mapOf("shadows" to .2)),
            key(1500, mapOf("lut" to "luts/a.cube", "lutIntensity" to .5)),
        )) { "/owned/$it" }
        assertEquals(listOf(0L, 1500L), keys.map { it.first })
        assertEquals(.2f, keys[0].second.shadows, 1e-6f)
        assertEquals("/owned/luts/a.cube", keys[1].second.lutPath)
        assertEquals(.5f, keys[1].second.lutIntensity, 1e-6f)
        assertTrue("no keys", GradeKeys.read(null).isEmpty())
    }

    @Test fun keysOutOfOrderRepeatedNegativeOrTooManyAreRefused() {
        val bad = listOf(
            listOf(key(500, emptyMap()), key(100, emptyMap())),
            listOf(key(500, emptyMap()), key(500, emptyMap())),
            listOf(key(-1, emptyMap())),
            List(GradeKeys.MAX + 1) { key(it * 100, emptyMap()) },
            listOf("not a key"),
            listOf(mapOf("grade" to emptyMap<String, Any?>())),
        )
        for (keys in bad) assertThrows(IllegalArgumentException::class.java) { GradeKeys.read(keys) }
    }

    @Test fun theLookHoldsOutsideTheKeysAndEasesBetweenThem() {
        val times = longArrayOf(1000, 2000, 4000)
        assertEquals(Triple(0, 0, 0f), GradeKeys.segment(times, 0.0))
        assertEquals(Triple(0, 0, 0f), GradeKeys.segment(times, 1000.0))
        assertEquals(Triple(2, 2, 0f), GradeKeys.segment(times, 4000.0))
        assertEquals(Triple(2, 2, 0f), GradeKeys.segment(times, 9000.0))
        val (a, b, half) = GradeKeys.segment(times, 1500.0)
        assertEquals(0, a); assertEquals(1, b)
        assertEquals(.5f, half, 1e-6f)
        // Eased: a quarter of the way in is less than a quarter of the change.
        assertEquals(.15625f, GradeKeys.segment(times, 1250.0).third, 1e-6f)
        // The second segment, on the far key's doorstep and just past the middle key.
        assertEquals(Triple(1, 2, 0f), GradeKeys.segment(times, 2000.0))
        assertEquals(.84375f, GradeKeys.segment(times, 3500.0).third, 1e-6f)
        assertEquals("one key holds", Triple(0, 0, 0f), GradeKeys.segment(longArrayOf(700), 9000.0))
    }

    @Test fun theBlendNeverJumpsAsTheClipPlays() {
        val times = longArrayOf(0, 300, 1300, 1400)
        var last = -1.0
        for (ms in 0..1500 step 5) {
            val (a, b, f) = GradeKeys.segment(times, ms.toDouble())
            assertTrue(f in 0f..1f)
            // One number that runs 0..3 through the keys: key index plus the way to the next.
            val along = a + f.toDouble() * (b - a)
            assertTrue("went back at $ms", along >= last - 1e-9)
            assertTrue("jumped at $ms", along - last < .2 || last < 0)
            last = along
        }
    }

    @Test fun keyedGradesReplaceTheRestingOne() {
        val clock = ClipClock(0, 0, ClipSpeed.NORMAL)
        val keys = listOf(0L to ClipGrade(shadows = .3f), 1000L to ClipGrade(vibrance = .4f))
        val fx = PikoFx.grade(ClipGrade(), PropTracks.NONE, clock, keys)
        assertTrue(fx.single() is GradeKeysFx)
        assertTrue("neutral keys draw nothing",
            PikoFx.grade(ClipGrade(shadows = .5f), PropTracks.NONE, clock, listOf(0L to ClipGrade(), 900L to ClipGrade())).isEmpty())
        assertTrue("no keys, no grade: nothing",
            PikoFx.grade(ClipGrade(), PropTracks.NONE, clock, emptyList()).isEmpty())
    }
}
